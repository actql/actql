import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';
import {effectBoundaryFailureData, effectCheckpointTerminalData, graphFailureUsage} from
  './fixtures/packed-infer-preparation-diagnostic.mjs';

type MoonCause = {$tag: number; _0?: MoonCause};
test('Effect baseline failure evidence retains only bounded original callback labels and tags', () => {
  let reads = 0;
  const privateGetter = {get() {reads++; throw new Error('private');}};
  const cause = {$tag: 3, _0: {$tag: 8, _0: {$tag: 1}}};
  Object.defineProperty(cause, 'message', privateGetter);
  const data = effectBoundaryFailureData('effect_start_failed', {
    code: 'MoonBitHostFailure', issueTag: 7, nestedIssueTag: 2, cause,
    ref: 'private', body: 'private', toJSON() {assert.fail('No original serialization');},
  });
  assert.deepEqual(data, {event: 'effect_start_failed', code: 'MoonBitHostFailure',
    issueTag: 7, nestedIssueTag: 2, causeTags: [3, 8, 1]});
  assert(Object.isFrozen(data)); assert(Object.isFrozen(data!.causeTags));
  const accessor = {};
  for (const key of ['code', 'primaryCode', 'issueTag', 'nestedIssueTag', 'cause']) {
    Object.defineProperty(accessor, key, privateGetter);
  }
  assert.deepEqual(effectBoundaryFailureData('effect_start_failed', accessor),
    {event: 'effect_start_failed'});
  const proxy = new Proxy({}, {get() {reads++; throw new Error('private');},
    getOwnPropertyDescriptor() {reads++; throw new Error('private');}});
  assert.deepEqual(effectBoundaryFailureData('effect_start_failed', proxy),
    {event: 'effect_start_failed'});
  assert.deepEqual(effectBoundaryFailureData('effect_settlement_failed', {
    code: 'sha256:' + 'a'.repeat(64), primaryCode: 'x'.repeat(97),
    issueTag: -1, nestedIssueTag: 65536, cause: proxy,
  }), {event: 'effect_settlement_failed'});
  assert.deepEqual(effectBoundaryFailureData('effect_start_failed', {
    code: 'CustomerRecord42', primaryCode: 'PrivateWorkspaceToken42', cause: {$tag: 3},
  }), {event: 'effect_start_failed', causeTags: [3]},
  'Plausible private code labels are omitted while original enum tags remain');
  assert.deepEqual(effectBoundaryFailureData('effect_start_failed', {
    code: 'ForeignInstalledSourceProducer', primaryCode: 'InvalidHostRuntimeResult',
  }), {event: 'effect_start_failed', code: 'ForeignInstalledSourceProducer',
    primaryCode: 'InvalidHostRuntimeResult'});
  assert.equal(effectBoundaryFailureData('unrelated', proxy), undefined);
  let chain: MoonCause | undefined;
  for (let tag = 15; tag >= 0; tag--) chain = {$tag: tag, _0: chain};
  assert.deepEqual(effectBoundaryFailureData('source_resume_failed', {cause: chain})!.causeTags,
    [0, 1, 2, 3, 4, 5, 6, 7]);
  const cycle: MoonCause = {$tag: 4}; cycle._0 = cycle;
  assert.deepEqual(effectBoundaryFailureData('effect_resume_failed', {cause: cycle})!.causeTags, [4]);
  assert.equal(reads, 0);
});

test('Effect capture terminal evidence preserves public failure without waiting or disclosing Run data', () => {
  for (const status of ['failed', 'cancelled', 'needs_reconciliation', 'succeeded']) {
    const data = effectCheckpointTerminalData({status,
      terminal_error: {code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'private'},
      run_id: 'private', input: 'private'});
    assert.deepEqual(data, {status, terminalCode: 'ACTQL_E_UNPUBLISHED_RUN'});
    assert(Object.isFrozen(data));
  }
  for (const status of ['preparing', 'running', 'resuming', 'waiting_checkpoint', 'unknown']) {
    assert.equal(effectCheckpointTerminalData({status}), undefined);
  }
  let reads = 0;
  const state = {status: 'failed', get terminal_error() {reads++; throw new Error('private');}};
  assert.deepEqual(effectCheckpointTerminalData(state), {status: 'failed'});
  assert.deepEqual(effectCheckpointTerminalData({status: 'failed',
    terminal_error: {code: 'PrivateWorkspaceToken42'}}), {status: 'failed'},
  'A plausible caller-selected terminal code is not diagnostic evidence');
  const proxy = new Proxy({}, {getOwnPropertyDescriptor() {reads++; throw new Error('private');}});
  assert.equal(effectCheckpointTerminalData(proxy), undefined);
  assert.equal(reads, 0);
});

test('packed Model recovery diagnostics retain bounded labels without original custody or exception data', () => {
  const source = readFileSync(new URL('./test-packed-salesforce-source.mjs', import.meta.url), 'utf8');
  const start = source.indexOf("  if (name === 'model_resume_failed' || name === 'model_recovery_failed') {");
  const end = source.indexOf("  if (optionalKind && name === 'acquisition_completed') {", start);
  assert(start > 0 && end > start);
  const observe = new Function('name', 'detail', 'resumeFailures', source.slice(start, end));
  const failures: {name: string; code?: string}[] = [];
  const cause = {toJSON() {assert.fail('No original exception serialization');}};
  observe('model_resume_failed', {code: 'InstalledHostPreparationChanged',
    scopeCid: 'private', ref: {run: 'private'}, cause}, failures);
  observe('model_recovery_failed', {code: 'sha256:' + 'a'.repeat(64), cause}, failures);
  assert.deepEqual(failures, [{name: 'model_resume_failed', code: 'InstalledHostPreparationChanged'},
    {name: 'model_recovery_failed'}]);
  const getter = {get code(): never {return assert.fail('No exception getter');}};
  observe('model_resume_failed', getter, failures);
  for (let index = 0; index < 30; index++) observe('model_recovery_failed', {code: 'OriginalRefusal'}, failures);
  assert.equal(failures.length, 16);
  assert.deepEqual(Object.keys(failures[0]).sort(), ['code', 'name']);
  assert.equal(JSON.stringify(failures).includes('private'), false);
});

test('Graph failure separates original Run settlements from installation usage without writing', () => {
  const db = new DatabaseSync(':memory:');
  try {
    db.exec(`CREATE TABLE actql_records(namespace TEXT, body BLOB);
      CREATE TABLE actql_capacity_usage(namespace TEXT PRIMARY KEY, reserved_bytes INTEGER, reserved_objects INTEGER);
      INSERT INTO actql_capacity_usage VALUES ('client_model_resource_cut', 721, 3), ('other', 300, 9);`);
    const insert = db.prepare('INSERT INTO actql_records VALUES (?, ?)');
    for (const id of ['first', 'second']) {
      const body = Buffer.from(JSON.stringify({run_definition_cid: id, private: 'secret'}));
      insert.run('client_model_call_originals', body);
      insert.run('client_model_call_settlements', body);
      insert.run('model_evidence_custody', body);
      if (id === 'first') insert.run('client_model_call_originals', body);
    }
    db.exec('PRAGMA query_only = ON');
    assert.deepEqual(graphFailureUsage(db, 'first'), {
      run: {calls: 2, settlements: 1}, store: {holdings: 2, bytes: 721, objects: 3},
    });
  } finally {db.close();}
});
