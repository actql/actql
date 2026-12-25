import assert from 'node:assert/strict';
import {execFile, spawn} from 'node:child_process';
import {once} from 'node:events';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {join} from 'node:path';
import test from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {RunReference, RunState} from '@actql/sdk';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {unorderedSourceTarget} from '../../../../scripts/fixtures/adopted-http-source-contract.mjs';
import {adoptGmail, assertTerminal, connect, continuation, installedLocalRuntime, list, metadata, resolveInstalled, rows, sdkSql}
  from './gmail-adopted-threads-support.mjs';

const invoke = promisify(execFile);
const deadline = 30_000;

async function within<T>(work: Promise<T>) {
  const signal = AbortSignal.timeout(deadline);
  let stop!: () => void;
  const timeout = new Promise<never>((_, reject) => {
    stop = () => reject(signal.reason);
    signal.addEventListener('abort', stop, {once: true});
  });
  try { return await Promise.race([work, timeout]); }
  finally { signal.removeEventListener('abort', stop); }
}

test('stock Native wait SIGKILL leaves both adopted Gmail Runs intact', async t => {
  const executable = process.env.ACTQL_TEST_STOCK_NATIVE_CLI;
  assert(executable);
  const held = Promise.withResolvers<void>();
  const release = Promise.withResolvers<void>();
  let firstPage = true;
  const {provider, scratch, directory, configuration} = await adoptGmail(t, undefined, async () => {
    if (!firstPage) return;
    firstPage = false;
    held.resolve();
    await release.promise;
  }, installedLocalRuntime);
  t.after(() => scratch.close());
  const requests = () => provider.seen().map(request => unorderedSourceTarget(request.path ?? ''));
  const tls = await fixtureCertificates(scratch.path);
  const priorCAs = getCACertificates('default');
  setDefaultCACertificates([...priorCAs, tls.ca.toString('utf8')]);
  t.after(() => setDefaultCACertificates(priorCAs));
  const token = 'fixture-token';
  const account = await readFile(join(configuration, 'account.json'));
  const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
    await import(pathToFileURL(resolveInstalled('@actql/local-node/http-host')).href);
  const starts: RunReference[] = [];
  const host = await openInstalledRemoteHttpHost({directory, authorization: {
    principal: 'operator', connection: 'cli', realization: 'row-source-acquired',
    currentAccount: principal => principal === 'operator' ? account : undefined,
    observe(event, facts) {
      if (event === 'physical_start_reserved') starts.push(facts.ref);
    },
  }, authenticate: header => header === 'Bearer ' + token ? 'operator' : undefined});
  const siblingArrived = Promise.withResolvers<void>();
  const waitArrived = Promise.withResolvers<void>();
  let submissions = 0;
  const server = createServer({key: tls.key, cert: tls.cert}, (request, response) => {
    if (request.url === '/actql/client/0.1/submit-intent' && ++submissions === 2) {
      siblingArrived.resolve();
    }
    return host.handler(request, response);
  });
  const stock = createServer({key: tls.key, cert: tls.cert, ca: tls.ca,
    requestCert: true, rejectUnauthorized: true}, (request, response) => {
    if (request.url === '/actql/client/0.1/wait') waitArrived.resolve();
    return host.handler(request, response);
  });
  const clients: Awaited<ReturnType<typeof connect>>[] = [];
  const submits: Promise<unknown>[] = [];
  let waiter: ReturnType<typeof spawn> | undefined;
  let waiterExited: Promise<unknown> | undefined;
  try {
    for (const listener of [server, stock]) {
      listener.listen(0, '127.0.0.1');
      await once(listener, 'listening', {signal: AbortSignal.timeout(deadline)});
    }
    await writeFile(join(scratch.path, 'connection.json'), JSON.stringify({mode: 'remote', owner: 'remote',
      durability: 'durable', consentRefs: [], runners: []}), {flag: 'wx'});
    await writeFile(join(scratch.path, 'token.txt'), token + '\n', {flag: 'wx', mode: 0o600});
    const endpoint = (listener: typeof server) => `https://127.0.0.1:${(listener.address() as AddressInfo).port}/`;
    const common = ['--endpoint', endpoint(stock), '--connection-root', scratch.path,
      '--connection-file', 'connection.json', '--token-root', scratch.path, '--token-file', 'token.txt',
      '--http-library', process.env.ACTQL_TEST_STOCK_HTTP_LIBRARY ??
        (process.platform === 'darwin' ? '/usr/lib/libcurl.4.dylib' : 'libcurl.so.4'),
      '--ca', tls.caPath, '--cert', join(scratch.path, 'resource.crt'), '--key', join(scratch.path, 'resource.key')];
    const native = (...args: string[]) => invoke(executable, [...common, ...args],
      {cwd: scratch.path, timeout: deadline, maxBuffer: 64 * 1024});
    await native('connect');
    const options = {mode: 'remote', endpoint: endpoint(server), durability: 'durable', token} as const;
    for (let index = 0; index < 3; index++) clients.push(await connect(options));
    const [firstClient, secondClient, control] = clients;
    const firstSubmission = firstClient.newSubmission({nonce: 'gmail-stock-native-first'});
    const siblingSubmission = secondClient.newSubmission({nonce: 'gmail-stock-native-sibling'});
    function submit(client: typeof firstClient, submissionRef: typeof firstSubmission) {
      const flight = client.startSource(sdkSql, {format: 'sql', submissionRef, signal: AbortSignal.timeout(deadline)});
      submits.push(flight);
      void flight.catch(() => undefined);
      return flight;
    }
    const first = submit(firstClient, firstSubmission);
    await within(Promise.race([held.promise, first.then(() => assert.fail('First Run completed before its held GET'))]));
    const admitted = await control.lookupSubmission(firstSubmission, {signal: AbortSignal.timeout(deadline)});
    assert.equal(admitted.kind, 'ready');
    const original = await control.attach(admitted.admission.ref, {signal: AbortSignal.timeout(deadline)});
    const before = await original.status({signal: AbortSignal.timeout(deadline)});
    assert.equal(before.status, 'running');
    assert.equal(before.result_available, false);
    assert.equal(before.control?.physical_stop, 'unknown');
    const sibling = submit(secondClient, siblingSubmission);
    await within(Promise.race([siblingArrived.promise, sibling.then(() => assert.fail('Sibling completed before arrival'))]));
    assert.deepEqual(requests(), [list]);
    assert.deepEqual(starts, [original.ref]);
    t.diagnostic('Sibling submit reached the same HTTPS Host while the first GET was held');

    await writeFile(join(scratch.path, 'original-run.json'), JSON.stringify(original.ref), {flag: 'wx'});
    const refArgs = ['--ref-file', 'original-run.json'];
    waiter = spawn(executable, [...common, 'wait', ...refArgs], {cwd: scratch.path, stdio: ['ignore', 'ignore', 'pipe']});
    const exited = once(waiter, 'close');
    waiterExited = exited;
    void exited.catch(() => undefined);
    let stderr = '';
    waiter.stderr?.on('data', chunk => { stderr += chunk; });
    await within(Promise.race([waitArrived.promise,
      exited.then(() => assert.fail('Native wait exited before its public request: ' + stderr))]));
    const killedPid = waiter.pid;
    assert(killedPid && killedPid !== process.pid);
    assert(waiter.kill('SIGKILL'));
    assert.deepEqual(await within(exited), [null, 'SIGKILL']);
    const after = await original.status({signal: AbortSignal.timeout(deadline)});
    assert.equal(after.run_id, before.run_id);
    assert.equal(after.status, 'running');
    assert.equal(after.result_available, false);
    assert.equal(after.control?.physical_stop, 'unknown');
    assert.equal(after.control?.cancellation_requested, false);
    assert.deepEqual(requests(), [list]);
    release.resolve();

    const [completed, other] = await within(Promise.all([first, sibling]));
    assert.deepEqual(completed.ref, original.ref);
    assert.notDeepEqual(other.ref, original.ref);
    const scans = [list, metadata, continuation, list, metadata, continuation];
    const terminal = await completed.wait({signal: AbortSignal.timeout(deadline)});
    const otherTerminal = await other.wait({signal: AbortSignal.timeout(deadline)});
    assertTerminal(terminal);
    assertTerminal(otherTerminal);
    assert.equal(terminal.run_id, before.run_id);
    assert.notEqual(otherTerminal.run_id, terminal.run_id);
    for (const run of [completed, other]) {
      assert.deepEqual(await run.result('main').all({signal: AbortSignal.timeout(deadline)}), rows);
    }
    assert.deepEqual(requests(), scans);
    assert.deepEqual(starts, [completed.ref, other.ref]);

    await writeFile(join(scratch.path, 'sibling-run.json'), JSON.stringify(other.ref), {flag: 'wx'});
    const readerPids = new Set<number>();
    for (const [name, expected] of [['original', terminal], ['sibling', otherTerminal]] as const) {
      const selected = ['--ref-file', `${name}-run.json`];
      const cold = JSON.parse((await native('wait', ...selected)).stdout) as {state?: RunState} & RunState;
      const retained = cold.state ?? cold;
      assertTerminal(retained);
      assert.equal(retained.run_id, expected.run_id);
      const reading = native('read', ...selected, '--result-name', 'main', '--attempt-id', `gmail-stock-native-${name}-cold-read`);
      const pid = reading.child.pid;
      assert(pid && pid !== killedPid && pid !== process.pid);
      readerPids.add(pid);
      assert.deepEqual((await reading).stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
      assert.deepEqual(requests(), scans);
      assert.deepEqual(starts, [completed.ref, other.ref]);
    }
    assert.equal(readerPids.size, 2);
    t.diagnostic(JSON.stringify({killedPid, readerPids: [...readerPids],
      runs: [terminal.run_id, otherTerminal.run_id], physicalStop: 'confirmed', requests: scans.length, additionalRequests: 0}));
    scratch.passed();
  } finally {
    release.resolve();
    if (waiter?.exitCode === null && waiter.signalCode === null) waiter.kill('SIGTERM');
    if (waiterExited) await Promise.allSettled([waiterExited]);
    await Promise.allSettled(submits);
    try { for (const client of clients) await client.close(); }
    finally {
      try {
        for (const listener of [server, stock]) {
          listener.closeAllConnections();
          if (listener.listening) await new Promise<void>(resolve => listener.close(() => resolve()));
        }
      } finally { await host.close(); }
    }
  }
});
