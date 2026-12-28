import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {basename, dirname, join} from 'node:path';
import test from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {connect} from '@actql/node';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {savedDeliveryRecords, savedReadAdmissions} from './fixtures/read-opening-journal.mjs';

test('HTTPS finishes an admitted Result after revocation and denies its next read', {timeout: 30000}, async t => {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'current-result-delivery-', label: t.name});
  const directory = join(scratch.path, 'host');
  const runtime = fileURLToPath(new URL('./_build/local-runtime/', import.meta.resolve('@actql/local-node/http-host')));
  const adopter = process.env.ACTQL_TEST_VALUES_HOST_ADOPTER ??
    fileURLToPath(new URL('./fixtures/adopted-values-host.mjs', import.meta.url));
  execFileSync(process.execPath, [adopter, directory, JSON.stringify({configuredHttps: true, resultNames: ['answer'],
    resultFormats: ['jsonl'], valuesMaxRows: 128, resultBytes: 262144, delegateResult: true}), runtime],
  {timeout: 15000, stdio: 'pipe'});

  const retainedAccount = JSON.parse(await readFile(join(directory, 'source/account.json'), 'utf8')) as {
    entries: Array<{entry_id: string; outcome: string; resource: unknown}>;
  };
  const resultRule = retainedAccount.entries.find(entry => entry.entry_id === 'result-main-read');
  assert(resultRule);
  assert.deepEqual(resultRule.resource, {any_of: ['result/answer']});
  assert.equal(resultRule.outcome, 'delegate');
  const accountWith = (outcome: 'allow' | 'deny') => Buffer.from(JSON.stringify({...retainedAccount,
    entries: retainedAccount.entries.map(entry => entry === resultRule ? {...entry, outcome} : entry)}));
  const allowed = accountWith('allow'), denied = accountWith('deny');
  let currentAccount = allowed;
  let physicalStarts = 0, readerOpens = 0;
  const originalOpen = fs.openSync;
  t.mock.method(fs, 'openSync', (...args: Parameters<typeof originalOpen>) => {
    const descriptor = originalOpen(...args);
    const [name, flags] = args;
    if (typeof name === 'string' && dirname(name) === join(directory, 'results') && basename(name).startsWith('payload-') &&
        typeof flags === 'number' && (flags & (fs.constants.O_WRONLY | fs.constants.O_RDWR)) === 0) readerOpens++;
    return descriptor;
  });
  syncBuiltinESMExports();
  const trust = getCACertificates('default');
  t.after(() => {
    t.mock.restoreAll();
    syncBuiltinESMExports();
    setDefaultCACertificates(trust);
    scratch.close();
  });
  const certificates = await fixtureCertificates(scratch.path);
  setDefaultCACertificates([...trust, certificates.ca.toString('utf8')]);
  const host = await openInstalledRemoteHttpHost({directory,
    authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
      currentAccount: principal => principal === 'operator' ? currentAccount : undefined,
      observe(name) {if (name === 'physical_start_reserved') physicalStarts++;}},
    authenticate: token => token === 'Bearer fixture-token' ? 'operator' : undefined});

  let originalRead = true;
  let writesAfterRevocation = 0;
  const server = createServer({key: certificates.key, cert: certificates.cert}, (request, response) => {
    if (originalRead && request.url?.endsWith('/read')) {
      originalRead = false;
      const write = response.write.bind(response);
      response.write = (chunk: string | Uint8Array, ...arguments_: unknown[]) => {
        const bytes = typeof chunk === 'string' ? Buffer.from(chunk) : chunk;
        if (bytes.length === 1 && bytes[0] === 0x1e) return Reflect.apply(write, response, [chunk, ...arguments_]);
        if (currentAccount === denied) {
          writesAfterRevocation++;
          return Reflect.apply(write, response, [chunk, ...arguments_]);
        }
        // Use the writer's real ACK so at least one later payload reaches the original lease under the changed Account.
        const acknowledge = arguments_.at(-1);
        assert(typeof acknowledge === 'function');
        return Reflect.apply(write, response, [chunk, ...arguments_.slice(0, -1), (error?: Error | null) => {
          if (!error) currentAccount = denied;
          acknowledge(error);
        }]);
      };
    }
    void host.handler(request, response);
  });

  let client: Awaited<ReturnType<typeof connect>> | undefined;
  try {
    await new Promise<void>((resolve, reject) => server.once('error', reject).listen(0, '127.0.0.1', resolve));
    const address = server.address();
    assert(address !== null && typeof address === 'object');
    const endpoint = `https://127.0.0.1:${address.port}/`;
    client = await connect({mode: 'remote', durability: 'durable', token: 'fixture-token', endpoint});

    const note = 'q'.repeat(600);
    const ids = Array.from({length: 112}, (_, index) => ({id: index + 1}));
    const expectedRows = ids.map(({id}) => ({id, note}));
    const expectedBody = expectedRows.map(row => JSON.stringify(row) + '\n').join('');
    const program = {version: 'actql/0.1', id: 'current-result-delivery', stages: [{id: 'source', inputs: {},
      steps: [{values: {schema: {id: {type: 'number', nullable: false}}, rows: ids}, as: 'selected'},
        {derive: {note: {literal: note}}, as: 'with_note'}],
      results: {rows: {from: 'with_note', fields: ['id', 'note']}}}],
      results: {answer: {from: {stage: 'source', result: 'rows'}}}};
    const run = await client.start(program, {submissionRef: client.newSubmission({nonce: 'current-result-delivery'})});
    const state = await run.wait({signal: AbortSignal.timeout(10000)});
    assert.equal(state.status, 'succeeded');
    const originalStarts = physicalStarts;
    const journal = join(directory, 'state/client.sqlite3');
    assert.equal(readerOpens, 0);
    assert.equal(savedReadAdmissions(journal).rows.length, 0);
    const read = (attemptId: string) => fetch(new URL('actql/client/0.1/read', endpoint), {method: 'POST',
      headers: {'content-type': 'application/json', authorization: 'Bearer fixture-token'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', consentRefs: [], runners: []},
        ref: run.ref, resultName: 'answer', attemptId, format: 'jsonl'}),
      signal: AbortSignal.timeout(10000)});

    const attemptId = 'current-result-original';
    const original = await read(attemptId);
    assert.equal(original.status, 200);
    assert.equal(await original.text(), expectedBody + '\x1e');
    assert(writesAfterRevocation > 0);
    const admitted = savedReadAdmissions(journal);
    const records = savedDeliveryRecords(journal);
    assert.equal(admitted.rows.length, 1);
    assert.equal(admitted.rows[0].usage.use_count, 1);
    assert.equal((await run.status()).run_id, state.run_id);

    const refused = await read('current-result-next-read');
    assert.equal(refused.status, 403);
    assert.deepEqual(await refused.json(), {code: 'ResultAccessDenied'});
    assert.deepEqual(savedReadAdmissions(journal), admitted);
    assert.deepEqual(savedDeliveryRecords(journal), records);
    assert.equal(physicalStarts, originalStarts);
    assert.equal(readerOpens, 1);

    currentAccount = allowed;
    const delivered = await run.result('answer').deliveryAttempt(attemptId);
    assert(delivered.kind === 'found' && delivered.record?.state === 'succeeded' && delivered.hostReleaseReceipt);
    assert.equal(delivered.hostReleaseReceipt.delivered_byte_count, Buffer.byteLength(expectedBody));
    assert.equal(delivered.hostReleaseReceipt.delivered_sha256, createHash('sha256').update(expectedBody).digest('hex'));
    assert.equal(readerOpens, 1);
    assert.equal(physicalStarts, originalStarts);
  } finally {
    try {await client?.close();}
    finally {
      server.closeAllConnections();
      try {
        if (server.listening) await new Promise<void>((resolve, reject) =>
          server.close(error => error ? reject(error) : resolve()));
      } finally {await host.close();}
    }
  }
  scratch.passed();
});
