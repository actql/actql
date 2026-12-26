import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import {readFile, writeFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {basename, dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {mock} from 'node:test';
import {connect} from '../../packages/node/index.mjs';
import {withPackedAdoptedHost} from '../../scripts/fixtures/packed-adopted-source-free.mjs';
import type {WireRunRef} from '../../packages/client-wire/index.js';
import {type AdoptedReadInput} from './fixtures/installed-read-observation.mjs';
import {savedDeliveryRecords, savedReadAdmissions} from './fixtures/read-opening-journal.mjs';

type Request = AdoptedReadInput & {directory: string; output: string};
const request = JSON.parse(process.argv[2]) as Request;
const directory = join(request.directory, 'host');
const journal = join(directory, 'state/client.sqlite3');
const results = join(directory, 'results');
const attempts = () => savedReadAdmissions(journal,
  request.ref !== undefined && request.missingGrant ? request.damagedAttemptId : undefined);
const records = () => savedDeliveryRecords(journal);
const authorities = getCACertificates('default');
const hash = (data: string) => createHash('sha256').update(data).digest('hex');
let physicalStarts = 0, readers = 0;
if (!request.publicReceipt) {
  const openSync = fs.openSync;
  mock.method(fs, 'openSync', (...args: Parameters<typeof openSync>) => {
    const descriptor = openSync(...args);
    const [path, flags] = args;
    if (typeof path === 'string' && dirname(path) === results && basename(path).startsWith('payload-') &&
        typeof flags === 'number' && (flags & (fs.constants.O_WRONLY | fs.constants.O_RDWR)) === 0) {
      readers++;
    }
    return descriptor;
  });
  syncBuiltinESMExports();
}
const counters = (lost = 0) => ({lost, readers, physicalStarts});

async function readAttempt(endpoint: string, ref: WireRunRef, attemptId: string, format: 'jsonl' | 'csv') {
  const response = await fetch(new URL('actql/client/0.1/read', endpoint), {
    method: 'POST', headers: {'content-type': 'application/json', authorization: 'Bearer fixture-token'},
    body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', consentRefs: [], runners: []},
      ref, resultName: 'answer', attemptId, format}),
    signal: AbortSignal.timeout(10000),
  });
  return {format, status: response.status, body: response.ok ? await response.text() : await response.json()};
}

const ingress = request.entrance === 'local' ? {mode: 'local' as const} : {
  mode: 'remote' as const,
  tls: {
    key: await readFile(join(request.directory, 'resource.key')),
    cert: await readFile(join(request.directory, 'resource.crt')),
  },
};
if (ingress.mode === 'remote') setDefaultCACertificates([...authorities,
  await readFile(join(request.directory, 'ca.crt'), 'utf8')]);

try {
  await withPackedAdoptedHost({...ingress, directory, realization: 'source-free-values',
    observe(name) {if (name === 'physical_start_reserved') physicalStarts++;}}, async options => {
    const client = await connect(options);
    try {
      if (request.ref !== undefined) {
        const run = await client.attach(request.ref);
        assert.deepEqual(run.ref, request.ref);
        const status = (await run.status()).status;
        const result = run.result('answer');
        if (request.publicReceipt) {
          const first = await result.deliveryAttempt(request.attemptId);
          const second = await result.deliveryAttempt(request.attemptId);
          await writeFile(request.output, JSON.stringify({pid: process.pid, ref: run.ref,
            status, first, second, physicalStarts}));
          return;
        }
        const before = attempts();
        const saved = records();
        const first = await result.deliveryAttempt(request.attemptId);
        const replays = [];
        if (request.replayFormats) {
          assert(options.mode === 'remote');
          for (const format of ['jsonl', 'csv'] as const) {
            replays.push(await readAttempt(options.endpoint, run.ref, request.attemptId, format));
            assert.deepEqual(records(), saved);
          }
        }
        let refused;
        if (request.damagedAttemptId !== undefined) {
          assert.notEqual(request.damagedAttemptId, request.attemptId);
          await assert.rejects(result.deliveryAttempt(request.damagedAttemptId), (error: {code?: string}) => {
            refused = error.code;
            return refused === 'ClientHostFailure';
          });
        }
        const second = await result.deliveryAttempt(request.attemptId);
        assert.deepEqual(attempts(), before);
        assert.deepEqual(records(), saved);
        await writeFile(request.output, JSON.stringify({ref: run.ref, status, first, second, refused,
          ...(request.replayFormats ? {replays} : {}), admissions: before, records: [...saved.values()], counters: counters()}));
        return;
      }

      const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
      const submissionRef = client.newSubmission({nonce: 'delivery-opening-original'});
      const run = await client.start(program, {submissionRef});
      assert.equal((await run.wait()).status, 'succeeded');
      const result = run.result('answer');
      if (request.publicReceipt) {
        const reader = result.rows();
        assert.deepEqual(await Array.fromAsync(reader), [{id: 1}, {id: 2}]);
        assert.equal(reader.state(), 'complete');
        const observed = await result.deliveryAttempt(reader.attemptId);
        assert(observed.kind === 'found' && observed.record && observed.hostReleaseReceipt);
        assert.equal(observed.attempt.attempt_id, reader.attemptId);
        assert.equal(observed.record.delivery_attempt_cid, observed.attempt.delivery_attempt_cid);
        assert.equal(observed.record.state, 'succeeded');
        assert.equal(observed.record.sequence, 1);
        assert.equal(typeof observed.record.prior_record_cid, 'string');
        const receipt = observed.hostReleaseReceipt;
        const delivered = '{"id":1}\n{"id":2}\n';
        assert.equal(receipt.delivered_byte_count, Buffer.byteLength(delivered));
        assert.equal(receipt.delivered_sha256, hash(delivered));
        assert.equal(observed.record.result_delivery_receipt_cid, receipt.result_delivery_receipt_cid);
        assert.deepEqual(await result.deliveryAttempt(reader.attemptId), observed);
        assert.equal((await run.status()).status, 'succeeded');
        await writeFile(request.output, JSON.stringify({pid: process.pid, ref: run.ref,
          attemptId: reader.attemptId, observed, physicalStarts}));
        return;
      }

      if (request.concurrentAttempt) {
        assert(options.mode === 'remote');
        const attemptId = 'competing-original-readers';
        const replies = await Promise.all([
          readAttempt(options.endpoint, run.ref, attemptId, 'jsonl'),
          readAttempt(options.endpoint, run.ref, attemptId, 'jsonl'),
        ]);
        const observed = await result.deliveryAttempt(attemptId);
        await writeFile(request.output, JSON.stringify({pid: process.pid, ref: run.ref, attemptId, replies, observed,
          admissions: attempts(), records: [...records().values()], counters: counters()}));
        return;
      }

      const deliveries: Array<Extract<Awaited<ReturnType<typeof result.deliveryAttempt>>, {kind: 'found'}>> = [];
      for (let index = 0; index < (request.completedAttempts ?? 1); index++) {
        const reader = result.rows();
        assert.deepEqual(await Array.fromAsync(reader), [{id: 1}, {id: 2}]);
        const original = await result.deliveryAttempt(reader.attemptId);
        assert(original.kind === 'found' && original.record?.state === 'succeeded' && original.hostReleaseReceipt);
        deliveries.push(original);
      }
      const baseline = attempts();
      assert.equal(baseline.definitions, 1);
      assert.equal(baseline.rows.length, deliveries.length);
      for (const {attempt, grant, usage} of baseline.rows) {
        assert.equal(grant.max_uses, 1);
        assert.equal(usage.use_count, 1);
        assert.deepEqual(usage.delivery_attempt_cids, [attempt.delivery_attempt_cid]);
      }
      if (request.exitAfterStartCommit) {
        const reader = result.rows();
        const key = hash(reader.attemptId);
        const exec = DatabaseSync.prototype.exec;
        // Stop at the original physical COMMIT of the selected START. The
        // SDK has received no rows or terminal acknowledgement at this point.
        const stopAtStart = mock.method(DatabaseSync.prototype, 'exec', function (this: DatabaseSync, sql: string) {
          if (sql !== 'COMMIT' || this.location('main') !== journal ||
              this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'delivery_attempt' AND record_key = ?")
                .get(key) === undefined) return exec.call(this, sql);
          exec.call(this, sql);
          const admissions = attempts();
          const selected = admissions.rows.find(row => row.attempt.attempt_id === reader.attemptId);
          assert(selected);
          assert.equal(selected.grant.max_uses, 1);
          assert.equal(selected.usage.use_count, 1);
          assert.deepEqual(selected.usage.delivery_attempt_cids, [selected.attempt.delivery_attempt_cid]);
          const committed = records();
          const head = committed.get(JSON.stringify(['delivery_record_head', selected.attempt.delivery_attempt_cid]));
          assert(typeof head?.body === 'string');
          assert.equal(head.revision, 0);
          const originalRecord = JSON.parse(Buffer.from(head.body, 'hex').toString());
          fs.writeFileSync(request.output, JSON.stringify({ref: run.ref, attemptId: reader.attemptId, admissions,
            records: [...committed.values()], originalRecord, baseline: deliveries[0],
            observed: {kind: 'found', attempt: selected.attempt, record: originalRecord, hostReleaseReceipt: null},
            counters: counters(1)}));
          process.exit(19);
        });
        try { await Array.fromAsync(reader); }
        finally { stopAtStart.mock.restore(); }
        assert.fail('the original delivery START committed without stopping the child');
      }
      await writeFile(request.output, JSON.stringify({ref: run.ref, deliveries,
        admissions: baseline, counters: counters()}));
    } finally { await client.close(); }
  });
} finally {
  setDefaultCACertificates(authorities);
  if (!request.publicReceipt) {
    mock.restoreAll();
    syncBuiltinESMExports();
  }
}
