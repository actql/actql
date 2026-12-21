// One Explorer action sends two identical Gateway requests and loses the reply.
import assert from 'node:assert/strict';
import {once} from 'node:events';
import {mkdtemp, realpath} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import type {AddressInfo} from 'node:net';
import {join, sep} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {connect, type Client, type RunReference} from '@actql/node';
import {openInstalledRemoteHttpHost, type LocalRunObserver} from '@actql/local-node/http-host';
import {createExplorerBrowserSource} from '@actql/explorer/browser-source';
import {startExplorer} from '@actql/explorer/launcher';
import type {CancellationObservation, OriginalCancellation} from '@actql/explorer-ui/cancellation';

const require = createRequire(import.meta.url);
const modules = await realpath('node_modules');
for (const name of ['@actql/node', '@actql/local-node/http-host',
  '@actql/explorer/launcher', '@actql/explorer/browser-source']) {
  assert((await realpath(require.resolve(name))).startsWith(modules + sep));
}
const [setup] = process.argv.slice(2);
assert(setup, 'The Explorer stop case needs the checkout GitHub Peer and Native adopter');
const {openExplorerStopProvider}: typeof import('./packed-explorer-stop-provider.mjs') =
  await import(pathToFileURL(setup).href);
const packageDirectory = fileURLToPath(new URL('.', import.meta.resolve('@actql/local-node')));

const program = JSON.stringify({version: 'actql/0.1', id: 'explorer-read', stages: [
  {id: 'acquire', inputs: {remote: {connector: 'gh-hello', resource: 'issues'}},
    steps: [{filter: "state = 'open'", as: 'open'}, {select: ['number'], as: 'captured'}],
    results: {r: {from: 'captured', fields: ['number']}}},
  {id: 'compute', inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
    steps: [{from: 'x', group: {by: [], aggregates: {issue_count: {fn: 'count'}}}, as: 'out'}],
    results: {r: {from: 'out', fields: ['issue_count']}}},
], results: {main: {from: {stage: 'compute', result: 'r'}}}});

type Transport = 'local' | 'https';
type Peer = Awaited<ReturnType<typeof openExplorerStopProvider>>;
type ClientOwner = {client: Client; close: () => Promise<void>};

async function openClient(transport: Transport, peer: Peer, observe?: LocalRunObserver): Promise<ClientOwner> {
  const {directory, resolveSecret, principal, account, tls} = peer;
  if (transport === 'local') {
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, resolveSourceSecret: resolveSecret,
        ...(observe === undefined ? {} : {authorization: {observe}})}});
    return {client, close: () => client.close()};
  }
  const host = await openInstalledRemoteHttpHost({directory, resolveSourceSecret: resolveSecret,
    authenticate: header => header === 'Bearer explorer-stop-token' ? principal : undefined,
    authorization: {principal, connection: 'cli', realization: 'row-source-acquired',
      currentAccount: subject => subject === principal ? account : undefined,
      ...(observe === undefined ? {} : {observe})}});
  const server = createServer({key: tls.key, cert: tls.cert}, host.handler);
  const close = async () => {
    try {
      if (server.listening) {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) =>
          server.close(error => error ? reject(error) : resolve()));
      }
    } finally {await host.close();}
  };
  try {
    await once(server.listen(0, '127.0.0.1'), 'listening');
    const client = await connect({mode: 'remote',
      endpoint: 'https://127.0.0.1:' + (server.address() as AddressInfo).port,
      token: 'explorer-stop-token', durability: 'durable'});
    return {client, async close() {try {await client.close();} finally {await close();}}};
  } catch (error) {
    await close();
    throw error;
  }
}

async function checkStop(workTransport: Transport, controlTransport: Transport) {
  const root = await mkdtemp(join(process.cwd(), 'explorer-stop-' + workTransport + '-'));
  const peer = await openExplorerStopProvider(root, packageDirectory);
  const priorCa = getCACertificates('default');
  setDefaultCACertificates([...priorCa, peer.tls.ca.toString('utf8')]);
  const started = Promise.withResolvers<RunReference>();
  const starts: RunReference[] = [], cleanups: RunReference[] = [];
  const signal = AbortSignal.timeout(20_000);
  let worker: ClientOwner | undefined, control: ClientOwner | undefined, cold: ClientOwner | undefined;
  let submission: ReturnType<Client['startSource']> | undefined;
  let gateway: Awaited<ReturnType<typeof startExplorer>> | undefined;
  let browser: ReturnType<typeof createExplorerBrowserSource> | undefined;
  try {
    worker = await openClient(workTransport, peer, (name, {ref}) => {
      if (name === 'physical_start_reserved') {
        starts.push(ref);
        started.resolve(ref);
      } else {
        cleanups.push(ref);
      }
    });
    control = await openClient(controlTransport, peer);
    const submissionRef = worker.client.newSubmission({nonce: 'explorer-original-stop-run'});
    submission = worker.client.startSource(program, {format: 'json', submissionRef, signal});
    void submission.catch(() => {});
    const [ref] = await Promise.race([
      Promise.all([started.promise, peer.held]),
      delay(10_000, undefined, {signal, ref: false}).then(() => assert.fail('The original Source never reached the Peer')),
    ]);
    const retained = await worker.client.lookupSubmission(submissionRef, {signal});
    assert(retained.kind === 'ready');
    assert.deepEqual(retained.admission.ref, ref);
    const workRun = await worker.client.attach(ref, {signal});
    const run = await control.client.attach(ref, {signal});
    const before = await workRun.status({signal});
    assert.equal(before.status, 'running');
    assert.equal(before.control?.physical_stop, 'unknown');
    assert.equal(before.result_available, false);
    assert(before.control);
    assert.deepEqual(starts, [ref]);
    assert.deepEqual(cleanups, []);
    assert.equal(peer.reads().length, 1);

    const original: OriginalCancellation = {
      cancelRef: {...ref, cancelId: 'explorer-original-stop', expectedRevision: before.control.revision},
      attemptRef: {operation: 'cancel', attemptId: 'explorer-original-stop-attempt'},
    };
    const activeGateway = await startExplorer({client: control.client, allowCancellation: true});
    gateway = activeGateway;
    let cookie: string | undefined, appRequests = 0, transports = 0, lookups = 0;
    let first: CancellationObservation | undefined;
    let transportCheckError: unknown;
    const source = createExplorerBrowserSource({origin: activeGateway.origin, async fetch(input, init) {
      const headers = new Headers(init?.headers);
      headers.set('origin', activeGateway.origin);
      if (cookie) headers.set('cookie', cookie);
      const pathname = new URL(String(input)).pathname;
      const send = async () => {
        if (pathname === '/api/control/cancel') transports++;
        return fetch(input, {...init, headers});
      };
      const response = await send();
      const entered = response.headers.get('set-cookie');
      if (entered) cookie = entered.split(';', 1)[0];
      if (pathname === '/api/control/lookup-cancellation') lookups++;
      if (pathname !== '/api/control/cancel') return response;

      appRequests++;
      try {
        assert.deepEqual(JSON.parse(String(init?.body)), original);
        assert.equal(response.status, 200);
        first = (await response.json() as {data: typeof first}).data;
        assert(first?.state === 'observed' && first.outcome.kind === 'accepted');
        assert.deepEqual(first.original, original);
        assert.deepEqual(first.outcome.attemptRef, original.attemptRef);
        assert.equal(first.outcome.cancellation.revision, original.cancelRef.expectedRevision + 1);
        const accepted = await run.status({signal});
        assert.deepEqual(accepted.control, {revision: first.outcome.cancellation.revision,
          cancellation_requested: true, physical_stop: 'unknown'});

        const replay = await send();
        assert.equal(replay.status, 200);
        const repeated = (await replay.json() as {data: typeof first}).data;
        assert(repeated?.state === 'observed' && (repeated.outcome.kind === 'accepted' ||
          repeated.outcome.kind === 'already_satisfied'));
        assert.deepEqual(repeated.original, original);
        assert.deepEqual(repeated.outcome.attemptRef, original.attemptRef);
        assert.deepEqual(repeated.outcome.cancellation, first.outcome.cancellation);
        assert.deepEqual(await run.status({signal}), accepted);
      } catch (error) {
        transportCheckError = error;
        throw error;
      }
      throw new Error('Test adapter discarded the accepted Gateway reply');
    }});
    browser = source;
    assert.equal((await source.connect(activeGateway.issueBootstrap().bootstrap)).cancellation, true);
    const lost = await source.cancel(original);
    assert.ifError(transportCheckError);
    assert.deepEqual(lost, {state: 'unknown', original});
    assert(first?.state === 'observed' && first.outcome.kind === 'accepted');
    const found = {kind: 'found', cancellation: first.outcome.cancellation};
    activeGateway.invalidateScope();
    source.close();
    await source.connect(activeGateway.issueBootstrap().bootstrap);
    assert.deepEqual(await source.lookupCancellation(original.cancelRef), found);

    const pending = await workRun.status({signal});
    assert.equal(pending.status, 'running');
    assert.deepEqual(pending.control, {revision: first.outcome.cancellation.revision,
      cancellation_requested: true, physical_stop: 'unknown'});
    assert.equal(pending.result_available, false);
    assert.equal(peer.reads().length, 1);
    assert.deepEqual(cleanups, []);

    peer.release();
    assert.deepEqual((await submission).ref, ref);
    const stopped = await run.wait({signal});
    assert.equal(stopped.status, 'cancelled');
    assert.deepEqual(stopped.control, {revision: first.outcome.cancellation.revision + 1,
      cancellation_requested: true, physical_stop: 'confirmed'});
    assert.equal(stopped.result_available, false);
    assert.deepEqual(cleanups, [ref]);
    assert.deepEqual(await source.lookupCancellation(original.cancelRef), found);
    assert.deepEqual(await run.status({signal}), stopped);
    assert.deepEqual({appRequests, transports, lookups}, {appRequests: 1, transports: 2, lookups: 2});

    source.close();
    browser = undefined;
    await activeGateway.close();
    gateway = undefined;
    await worker.close();
    worker = undefined;
    await control.close();
    control = undefined;
    const successStarts: RunReference[] = [], successCleanups: RunReference[] = [];
    cold = await openClient(controlTransport, peer, (name, {ref: observed}) => {
      (name === 'physical_start_reserved' ? successStarts : successCleanups).push(observed);
    });
    const restored = await cold.client.attach(ref, {signal});
    assert.deepEqual(restored.ref, ref);
    assert.deepEqual(await restored.lookupCancellation(original.cancelRef, {signal}), found);
    assert.deepEqual(await restored.status({signal}), stopped);
    assert.deepEqual(starts, [ref]);
    assert.deepEqual(cleanups, [ref]);
    assert.equal(peer.reads().length, 1);
    assert.deepEqual(successStarts, []);
    assert.deepEqual(successCleanups, []);
    const cancellation = {workTransport, controlTransport, appRequests, transports, lookups, browserReply: lost.state,
      physicalStarts: starts.length, physicalCleanups: cleanups.length, providerReads: peer.reads().length,
      acceptedRevision: first.outcome.cancellation.revision, pendingPhysicalStop: pending.control?.physical_stop,
      physicalRevision: stopped.control?.revision, physicalStop: stopped.control?.physical_stop,
      resultAvailable: stopped.result_available, coldLookup: true};

    // The same plan's dependent Compute creates a field the Peer never sent.
    // This second Run proves the positive path without changing the stopped Run.
    const successSignal = AbortSignal.timeout(15_000);
    const success = await cold.client.startSource(program, {format: 'json', signal: successSignal,
      submissionRef: cold.client.newSubmission({nonce: 'explorer-successful-source-run'})});
    assert.notDeepEqual(success.ref, ref);
    assert.equal((await success.wait({signal: successSignal})).status, 'succeeded');
    const rows = await success.result('main').all({signal: successSignal});
    assert.deepEqual(rows, [{issue_count: 1}]);
    await cold.close();
    cold = undefined;
    assert.deepEqual(successStarts, [success.ref]);
    assert.deepEqual(successCleanups, [success.ref]);
    assert.equal(peer.reads().length, cancellation.providerReads + 1);
    return {...cancellation, success: {transport: controlTransport, rows,
      physicalStarts: successStarts.length, physicalCleanups: successCleanups.length,
      providerReads: peer.reads().length - cancellation.providerReads}};
  } finally {
    peer.release();
    await Promise.allSettled([submission]);
    browser?.close();
    try {
      const closed = await Promise.allSettled([gateway?.close(), cold?.close(), worker?.close(), control?.close()]);
      const failures = closed.flatMap(outcome => outcome.status === 'rejected' ? [outcome.reason] : []);
      if (failures.length > 0) throw new AggregateError(failures, 'Explorer stop fixture cleanup failed');
    } finally {
      setDefaultCACertificates(priorCa);
      await peer.close();
    }
  }
}

const report = [await checkStop('local', 'https'), await checkStop('https', 'local')];
console.log('INSTALLED_EXPLORER_STOP:', JSON.stringify({report, firstGatewayClose: true, firstHostClose: true}));
