// This consumer is emitted and copied outside checkout. Imports resolve the
// exact installed public packages through the existing release installer.
import assert from 'node:assert/strict';
import {open as openSink, readFile, writeFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {open} from '@actql/node';
import type {RunReference} from '@actql/node';
import type {WireDeliveryAttemptLookup, WireSubmissionRef} from '@actql/client-wire';

type Case = Readonly<{id: string; format: 'aql-text'; text: string;
  expected: {status: 'succeeded'; resultName: string; rows: readonly Record<string, string | number | boolean | null>[];
    columns?: readonly unknown[]}}>;
type Delivery = Extract<WireDeliveryAttemptLookup, {kind: 'found'}>;
type Original = Readonly<{pid: number; fixtureSha256: string; submission: WireSubmissionRef;
  ref: RunReference; delivery: Delivery}>;

const [phase, stateDir, fixturePath, originalPath] = process.argv.slice(2);
assert(phase === 'run' || phase === 'saved');
assert(stateDir && fixturePath && originalPath);
const fixtureBytes = await readFile(fixturePath);
const fixture = JSON.parse(fixtureBytes.toString('utf8')) as Case;
const fixtureSha256 = createHash('sha256').update(fixtureBytes).digest('hex');
const original = phase === 'saved' ? JSON.parse(await readFile(originalPath, 'utf8')) as Original : undefined;
if (original) {
  assert.notEqual(original.pid, process.pid);
  assert.equal(original.fixtureSha256, fixtureSha256);
}
const client = await open({stateDir, durability: 'durable'});
let primary: unknown;
try {
  const submission = original?.submission ?? client.newSubmission();
  const execution = original ? await client.attach(original.ref)
    : await client.startSource(fixture.text, {format: fixture.format, submissionRef: submission});
  if (original) {
    const observed = await client.lookupSubmission(original.submission);
    assert.equal(observed.kind, 'ready');
    assert.deepEqual(observed.admission.ref, original.ref);
    assert.deepEqual(execution.ref, original.ref);
  }
  const state = await (phase === 'run' ? execution.wait() : execution.status());
  assert.equal(state.status, fixture.expected.status);
  const result = execution.result(fixture.expected.resultName);
  assert.equal(result.ref.resultName, fixture.expected.resultName);
  const description = fixture.expected.columns === undefined ? undefined : await result.describe();
  if (description) {
    assert.deepEqual(description.ref, execution.ref);
    assert.equal(description.resultName, fixture.expected.resultName);
    assert.deepEqual(description.columns, fixture.expected.columns);
  }
  if (original) assert.deepEqual(await result.deliveryAttempt(original.delivery.attempt.attempt_id), original.delivery);
  const reader = result.rows({maxRows: fixture.expected.rows.length});
  const sinkPath = originalPath + '.' + phase + '.jsonl';
  const sink = await openSink(sinkPath, 'wx', 0o600);
  const rows = [];
  try {
    for await (const row of reader) {
      await sink.writeFile(JSON.stringify(row) + '\n');
      rows.push(row);
    }
    assert.deepEqual(rows, fixture.expected.rows);
    assert.equal(reader.state(), 'complete');
    await sink.sync();
  } finally {await sink.close();}
  const bytes = await readFile(sinkPath);
  const digest = createHash('sha256').update(bytes).digest('hex');
  const delivery = await result.deliveryAttempt(reader.attemptId);
  assert(delivery.kind === 'found');
  const {attempt, record, hostReleaseReceipt} = delivery;
  assert.equal(attempt.attempt_id, reader.attemptId);
  assert.equal(attempt.result_name, fixture.expected.resultName);
  assert.equal(attempt.run_definition_cid, execution.ref.runDefinitionCid);
  assert(record && hostReleaseReceipt);
  assert.equal(record.state, 'succeeded');
  assert.equal(record.confirmed_byte_count, bytes.length);
  assert.equal(hostReleaseReceipt.delivered_byte_count, bytes.length);
  assert.equal(hostReleaseReceipt.delivered_sha256, digest);
  if (!original) await writeFile(originalPath, JSON.stringify({pid: process.pid, fixtureSha256,
    submission, ref: execution.ref, delivery}), {flag: 'wx', mode: 0o600});
  console.log(JSON.stringify({stage: 'observed', phase, runtime: 'node', pid: process.pid,
    fixtureSha256, caseId: fixture.id, ref: execution.ref, status: state.status, resultName: result.ref.resultName,
    rows, readerComplete: true, delivery, originalDeliveryRecovered: !!original,
    ...(description ? {description} : {}),
    submissionCalls: phase === 'run' ? 1 : 0}));
} catch (error) {primary = error;}
try {await client.close();}
catch (closeFailure) {
  console.error(JSON.stringify({stage: 'close-failed', code: (closeFailure as {code?: string})?.code ?? 'Unknown'}));
  if (primary === undefined) throw closeFailure;
}
if (primary !== undefined) throw primary;
console.log(JSON.stringify({stage: 'closed', pid: process.pid, clientCloseReturned: true, hostCloseReturned: true}));
process.stdin.setEncoding('utf8');
let acknowledgement = '';
for await (const chunk of process.stdin) acknowledgement += chunk;
assert.equal(acknowledgement.trim(), 'observed');
console.log(JSON.stringify({stage: 'close-observation-ack', pid: process.pid}));
