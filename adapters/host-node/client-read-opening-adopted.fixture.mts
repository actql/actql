import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import {readFile, writeFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {basename, dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {mock} from 'node:test';
import {isDeepStrictEqual} from 'node:util';
import {connect} from '../../packages/node/index.mjs';
import {withPackedAdoptedHost} from '../../scripts/fixtures/packed-adopted-source-free.mjs';
import {holdDeliveryTerminator, type AdoptedReadInput} from './fixtures/installed-read-observation.mjs';
import {readDeliveryRecords, savedDeliveryRecords, savedReadAdmissions} from './fixtures/read-opening-journal.mjs';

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
let onPayloadReturn: (() => void) | undefined;
const payloadDescriptors = new Set<number>();
const openSync = fs.openSync;
mock.method(fs, 'openSync', (...args: Parameters<typeof openSync>) => {
  const descriptor = openSync(...args);
  const [path, flags] = args;
  if (typeof path === 'string' && dirname(path) === results && basename(path).startsWith('payload-') &&
      typeof flags === 'number' && (flags & (fs.constants.O_WRONLY | fs.constants.O_RDWR)) === 0) {
    readers++;
    if (onPayloadReturn) payloadDescriptors.add(descriptor);
  }
  return descriptor;
});
const closeSync = fs.closeSync;
mock.method(fs, 'closeSync', (descriptor: number) => {
  closeSync(descriptor);
  if (payloadDescriptors.delete(descriptor)) onPayloadReturn?.();
});
syncBuiltinESMExports();
const counters = (lost = 0) => ({lost, readers, physicalStarts});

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
        const before = attempts();
        const saved = records();
        const first = await result.deliveryAttempt(request.attemptId);
        const replays = [];
        if (request.replayFormats) {
          assert(options.mode === 'remote');
          const url = new URL('actql/client/0.1/read', options.endpoint);
          for (const format of ['jsonl', 'csv']) {
            const response = await fetch(url, {
              method: 'POST', headers: {'content-type': 'application/json', authorization: 'Bearer fixture-token'},
              body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', consentRefs: [], runners: []},
                ref: run.ref, resultName: 'answer', attemptId: request.attemptId, format}),
              signal: AbortSignal.timeout(10000),
            });
            replays.push({format, status: response.status, body: response.ok ? await response.text() : await response.json()});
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
      if (request.observeCompletion) {
        const reader = result.rows();
        const attemptKey = hash(reader.attemptId);
        let pending: ReturnType<typeof records> | undefined;
        let baseline: ReturnType<typeof attempts> | undefined;
        onPayloadReturn = () => {
          assert.equal(pending, undefined);
          pending = records();
          baseline = attempts();
        };
        let writes = 0;
        let staged: ReturnType<typeof records> | undefined;
        const exec = DatabaseSync.prototype.exec;
        // Observe the selected transaction before the real COMMIT returns.
        const journalPort = mock.method(DatabaseSync.prototype, 'exec', function (this: DatabaseSync, sql: string) {
          if (sql === 'COMMIT' && this.location('main') === journal && this.prepare(`SELECT 1
            FROM actql_records AS member JOIN actql_records AS head
              ON head.namespace = 'delivery_record_head' AND head.record_key = CAST(member.body AS TEXT)
            WHERE member.namespace = 'delivery_attempt' AND member.record_key = ?
              AND head.revision = 1 AND json_extract(CAST(head.body AS TEXT), '$.state') = 'succeeded'`).get(attemptKey)) {
            assert(pending, 'the payload descriptor returned before terminal publication');
            writes++;
            staged = readDeliveryRecords(this);
          }
          return exec.call(this, sql);
        });
        const terminal = holdDeliveryTerminator(request.entrance);
        const iterator = reader[Symbol.asyncIterator]();
        try {
          assert.deepEqual(await iterator.next(), {done: false, value: {id: 1}});
          assert.deepEqual(await iterator.next(), {done: false, value: {id: 2}});
          assert.equal(reader.state(), 'prefix');
          await terminal.reached;
          assert(pending, 'the physical payload returns before the terminator');
          const streaming = await result.deliveryAttempt(reader.attemptId);
          assert(streaming.kind === 'found');
          assert.equal(streaming.attempt.attempt_id, reader.attemptId);
          assert.equal(streaming.record?.state, 'streaming');
          assert.equal(streaming.hostReleaseReceipt, null);
          assert.deepEqual(records(), pending);
          terminal.release();
          assert.deepEqual(await iterator.next(), {done: true, value: undefined});
        } finally {
          terminal.restore();
          onPayloadReturn = undefined;
          journalPort.mock.restore();
        }
        assert.equal(reader.state(), 'complete');
        const beforeTerminal = pending;
        assert(beforeTerminal && baseline);
        assert.equal(writes, 1, 'one COMMIT advances the original terminal record');
        const kept = records();
        assert.deepEqual(kept, staged);
        const [original] = baseline.rows;
        assert.equal(baseline.rows.length, 1);
        assert.equal(baseline.definitions, 1);
        assert.equal(original.attempt.attempt_id, reader.attemptId);
        assert.equal(original.grant.max_uses, 1);
        assert.equal(original.usage.use_count, 1);
        assert.deepEqual(original.usage.delivery_attempt_cids, [original.attempt.delivery_attempt_cid]);
        const headKey = JSON.stringify(['delivery_record_head', original.attempt.delivery_attempt_cid]);
        const streaming = beforeTerminal.get(headKey);
        assert(typeof streaming?.body === 'string');
        const prior = JSON.parse(Buffer.from(streaming.body, 'hex').toString());
        assert.equal(streaming.revision, 0);
        assert.equal(prior.state, 'streaming');
        assert.equal(prior.sequence, 0);
        assert.equal(prior.result_delivery_receipt_cid, undefined);
        assert.equal(prior.delivery_attempt_cid, original.attempt.delivery_attempt_cid);

        const observed = await result.deliveryAttempt(reader.attemptId);
        assert(observed.kind === 'found' && observed.record && observed.hostReleaseReceipt);
        assert.deepEqual(observed.attempt, original.attempt);
        assert.equal(observed.record.state, 'succeeded');
        assert.equal(observed.record.sequence, 1);
        assert.equal(observed.record.prior_record_cid, prior.delivery_record_cid);
        const receipt = observed.hostReleaseReceipt;
        const delivered = '{"id":1}\n{"id":2}\n';
        assert.equal(receipt.delivered_byte_count, Buffer.byteLength(delivered));
        assert.equal(receipt.delivered_sha256, hash(delivered));
        assert.equal(observed.record.result_delivery_receipt_cid, receipt.result_delivery_receipt_cid);
        const recordKey = JSON.stringify(['publication_contract', observed.record.delivery_record_cid]);
        const receiptKey = JSON.stringify(['publication_contract', receipt.result_delivery_receipt_cid]);
        const receiptRow = kept.get(receiptKey);
        assert(typeof receiptRow?.body === 'string');
        assert.equal(receiptRow.revision, 0);
        assert.deepEqual(JSON.parse(Buffer.from(receiptRow.body, 'hex').toString()), receipt);
        assert.deepEqual([...kept.keys()].filter(key => !beforeTerminal.has(key)).sort(), [recordKey, receiptKey].sort());
        assert.deepEqual([...beforeTerminal.keys()]
          .filter(key => !isDeepStrictEqual(beforeTerminal.get(key), kept.get(key))), [headKey]);
        assert.equal(kept.get(headKey)?.revision, 1);
        assert.equal(kept.get(headKey)?.body, kept.get(recordKey)?.body);
        assert.deepEqual(await result.deliveryAttempt(reader.attemptId), observed);
        assert.deepEqual(attempts(), baseline);
        assert.deepEqual(records(), kept);
        assert.equal((await run.status()).status, 'succeeded');
        await writeFile(request.output, JSON.stringify({ref: run.ref, attemptId: reader.attemptId, observed,
          admissions: baseline, records: [...kept.values()], counters: counters()}));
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
  mock.restoreAll();
  syncBuiltinESMExports();
}
