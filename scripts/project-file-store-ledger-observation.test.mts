// Tests the test oracle against independent SQLite facts, not a product Run.
import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {mkdtemp, mkdir, readFile, rm, writeFile} from 'node:fs/promises';
import {createCipheriv, createHash} from 'node:crypto';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteCombinedFormat} from '../adapters/store-local/local-sqlite-format.generated.mjs';
import {observeProjectFileStoreLedger, observeProjectFileStoreAttempts,
  observeProjectFileStoreGeneratedContent, observeProjectFileStoreSourceAcquisitions, projectFileStoreAttemptDelta}
  from './fixtures/project-file-store-ledger-observation.mjs';

const files = [{path: 'one.jsonl', body: '{"id":1}\n'}];
const ref = {namespaceId: 'namespace', authorityScopeCid: 'sha256:' + '1'.repeat(64), runDefinitionCid: 'definition'};
const stateRecord = 'scope';
const responseNamespace = 'client_effect_response_bytes';
const contentSha256 = createHash('sha256').update(files[0].body).digest('hex');
const response = (path: string) => Buffer.from(JSON.stringify({
  receipt_cid: 'operation', version: 'actql-local-effect-operation-receipt/0.1',
  backend_kind: 'local_file_store', operation_kind: 'command',
  run_definition_cid: ref.runDefinitionCid, canonical_request_cid: 'request', dispatch_entry_cid: 'dispatch',
  effect_preview_cid: 'preview', effect_member_preview_cid: 'member', row_preview_cid: 'row',
  publication_status: 'acknowledged', relative_path: path, overwrite: false,
  content_cid: 'sha256:' + contentSha256, content_byte_count: 9, content_ref_cid: 'content-ref',
  replacement_generation: {device: '1', inode: '2', size: '9'},
  replacement_byte_count: 9, replacement_physical_sha256: contentSha256, typed_outcome_cid: 'outcome',
}));

function writeMaterials(db: DatabaseSync, sourceOriginal: string) {
  const material = Buffer.from(sourceOriginal);
  db.prepare(`INSERT INTO actql_records VALUES ('client_task_run_materials', 'part-0', 0, ?)
    ON CONFLICT(namespace, record_key) DO UPDATE SET body = excluded.body`).run(material);
  const owner = Buffer.from(JSON.stringify({
    request: JSON.stringify({authority_scope_cid: ref.authorityScopeCid}),
    run_definition: JSON.stringify({run_definition_cid: ref.runDefinitionCid, scope_id: ref.namespaceId}),
    physical_start_claimed: true,
    effect_material_originals: JSON.stringify({
      run_definition_cid: ref.runDefinitionCid, request_scope_cid: stateRecord,
      materials_part_count: '1', materials_byte_count: String(material.length), materials_cid: cid(material),
    }),
  }));
  db.prepare(`INSERT INTO actql_records VALUES ('client_runs', ?, 0, ?)
    ON CONFLICT(namespace, record_key) DO UPDATE SET body = excluded.body`).run(stateRecord, owner);
}

async function fixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'file-store-oracle-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const state = join(root, 'state'); await mkdir(state);
  const path = join(state, 'client.sqlite3');
  const db = new DatabaseSync(path);
  try {
    for (const entry of localSqliteCombinedFormat.catalog) db.exec(entry.ddl);
    writeMaterials(db, 'source-1');
    const insert = db.prepare('INSERT INTO actql_records VALUES (?, ?, 0, ?)');
    const entry = (key: string, fields: object) => insert.run(
      'client_effect_ledger_entries', key, Buffer.from(JSON.stringify(fields)));
    entry('prepared', {state: 'prepared'});
    entry('dispatch', {state: 'dispatching', self_cid: 'dispatch',
      logical_item_locator_cid: 'locator', canonical_request_cid: 'request'});
    entry('terminal', {state: 'applied', attempt_sequence: 1, prior_entry_cid: 'dispatch',
      logical_item_locator_cid: 'locator', canonical_request_cid: 'request',
      effect_preview_cid: 'preview', outcome_receipt_cid: 'receipt'});
    const bytes = response('one.jsonl');
    const digest = createHash('sha256').update(bytes).digest('hex');
    insert.run('client_effect_response_meta', 'dispatch', bytes);
    insert.run(responseNamespace, 'dispatch', Buffer.alloc(0));
    insert.run('client_effect_row_receipt', 'receipt', Buffer.from(JSON.stringify({
      receipt_cid: 'receipt', version: 'actql-effect-row-outcome-receipt/0.1',
      typed_outcome: {state: 'applied', result: {}}, typed_outcome_cid: 'outcome',
      dispatch_entry_cid: 'dispatch', effect_preview_cid: 'preview', effect_member_preview_cid: 'member',
      row_preview_cid: 'row', response_kind: 'local_operation', local_operation_receipt_cid: 'operation',
      response_byte_count: bytes.length, response_physical_sha256: digest,
    })));
    return {root, path};
  } finally {db.close();}
}

test('read-only oracle retains every receipt and excludes permitted Saved read audit', async t => {
  const {root, path} = await fixture(t), before = await readFile(path);
  const observed = await observeProjectFileStoreLedger(root, files);
  assert.equal(observed.successfulStores, 1); assert.equal(observed.receipts.length, 1);
  assert.equal(observed.memberPreviews, 1); assert.deepEqual(await readFile(path), before);
  const attempts = observeProjectFileStoreAttempts(root, ref);
  const db = new DatabaseSync(path);
  db.prepare("INSERT INTO actql_records VALUES ('delivery_record', 'saved-read', 0, ?)")
    .run(Buffer.from('saved read'));
  db.close();
  assert.deepEqual(observeProjectFileStoreAttempts(root, ref), attempts);
  assert.deepEqual(await observeProjectFileStoreLedger(root, files), observed);
});

test('oracle rejects a duplicate dispatch even with an unchanged successful head', async t => {
  const {root, path} = await fixture(t), db = new DatabaseSync(path);
  db.prepare("INSERT INTO actql_records VALUES ('client_effect_ledger_entries', 'extra-dispatch', 0, ?)")
    .run(Buffer.from('{"state":"dispatching"}'));
  db.close();
  await assert.rejects(observeProjectFileStoreLedger(root, files));
});

test('oracle rejects wrong destination receipt and pre-approval write', async t => {
  const {root, path} = await fixture(t);
  await assert.rejects(observeProjectFileStoreLedger(root, files, {beforeApproval: true}));
  const original = await observeProjectFileStoreLedger(root, files);
  const db = new DatabaseSync(path);
  try {
    const bytes = response('foreign.jsonl'), digest = createHash('sha256').update(bytes).digest('hex');
    const receipt = original.receipts[0].receipt;
    db.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'client_effect_response_meta'")
      .run(bytes);
    db.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'client_effect_row_receipt'")
      .run(Buffer.from(JSON.stringify({...receipt, response_byte_count: bytes.length, response_physical_sha256: digest})));
  } finally {db.close();}
  await assert.rejects(observeProjectFileStoreLedger(root, files));
});

test('Saved original snapshot detects new Source and refuses any Model attempt', async t => {
  const {root, path} = await fixture(t), before = observeProjectFileStoreAttempts(root, ref);
  const db = new DatabaseSync(path);
  try {
    writeMaterials(db, 'another-source-attempt');
    assert.notDeepEqual(observeProjectFileStoreAttempts(root, ref), before);
    for (const namespace of ['client_model_call_scopes', 'client_model_call_originals', 'client_model_call_settlements']) {
      db.prepare("INSERT INTO actql_records VALUES (?, 'unexpected', 0, ?)")
        .run(namespace, Buffer.from('unexpected'));
      assert.throws(() => observeProjectFileStoreAttempts(root, ref));
      db.prepare("DELETE FROM actql_records WHERE namespace = ?").run(namespace);
    }
  } finally {db.close();}
});

test('STORE phase deltas count sealed Source holdings and original execution attempts separately', async t => {
  const {root, path} = await fixture(t);
  const db = new DatabaseSync(path);
  const contentCid = 'sha256:' + contentSha256;
  const insertContent = (key: string, issuerKind: 'connector_capture' | 'content_derivation') => {
    const wire = JSON.stringify({$actql_ref: 'content', version: 'actql-content-ref/0.1',
      metadata: {content_cid: contentCid, issuer_evidence: {
        issuer_kind: issuerKind, content_cid: contentCid, workspace_scope_cid: ref.authorityScopeCid,
      }}});
    db.prepare("INSERT INTO actql_records VALUES ('captured_content', ?, 1, ?)").run(key,
      Buffer.from(JSON.stringify(['actql-native-captured-content-custody/0.1', key, wire, 'sealed', '1', '2', '9'])));
  };
  try {
    insertContent('source-1', 'connector_capture');
    const before = observeProjectFileStoreAttempts(root, ref);
    insertContent('result-1', 'content_derivation');
    const approved = observeProjectFileStoreAttempts(root, ref);
    assert.deepEqual(approved, before);
    assert.deepEqual(observeProjectFileStoreGeneratedContent(root, ref), [contentCid]);
    const decision = db.prepare("INSERT INTO actql_records VALUES ('client_run_execution_decisions', ?, 0, ?)");
    insertContent('source-2', 'connector_capture');
    decision.run(stateRecord + ':0:1', Buffer.from('another execution attempt'));
    const after = observeProjectFileStoreAttempts(root, ref);
    assert.deepEqual(projectFileStoreAttemptDelta(approved, after), {
      acquisitions: 2, executionAttempts: 1, physicalStarts: 1,
      additionalAttempts: 1, additionalExecutionAttempts: 1, additionalStarts: 0,
    });
    db.prepare("UPDATE actql_records SET body = CAST(json_set(CAST(body AS TEXT), '$.physical_start_claimed', json('false')) AS BLOB) " +
      "WHERE namespace = 'client_runs'").run();
    assert.equal(projectFileStoreAttemptDelta(observeProjectFileStoreAttempts(root, ref), after).additionalStarts, 1);
  } finally {db.close();}
});

const canonical = (value: unknown): string => value === null || typeof value !== 'object'
  ? JSON.stringify(value) : Array.isArray(value)
    ? '[' + value.map(canonical).join(',') + ']'
    : '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}';
const cid = (text: string | Uint8Array) => 'sha256:' + createHash('sha256').update(text).digest('hex');
const originalCid = 'sha256:' + 'a'.repeat(64);
const attempt = () => ({call_slot_cid: originalCid, semantic_request_cid: originalCid,
  batch_index: 0, page_index: 0, network_attempt: 1, outcome: 'captured',
  raw_response_artifact_cid: originalCid});
const receipt = () => ({version: 'actql-lookup-attempt-receipt/0.1',
  state: 'succeeded', self_cid: originalCid, attempts: [attempt()]});

// Independently encrypted observation facts only. This never opens a product
// Host, issues a semantic receipt, grants authority or claims physical I/O.
async function capturedFixture(t: TestContext, bodies: readonly unknown[] = [receipt()], {badTag = false, other = 'original'} = {}) {
  const root = await mkdtemp(join(tmpdir(), 'file-source-evidence-oracle-'));
  t.after(() => rm(root, {recursive: true}));
  const selected = {runDefinitionCid: 'sha256:' + '1'.repeat(64)};
  const storeAuthority = 'sha256:' + '2'.repeat(64), capturedRunCid = 'sha256:' + '3'.repeat(64);
  const recordCid = cid(canonical({run_definition_cid: selected.runDefinitionCid,
    store_authority_cid: storeAuthority, version: 'actql-effect-computation-record/0.1'}));
  const entries = bodies.map(body => ({kind: 'acquisition_attempt_receipt', cid: originalCid, body}));
  // Keep a nonreceipt dependency too: the observer must return the entire
  // authenticated inventory, even when receipt/attempt counts stay unchanged.
  entries.push({kind: 'request_values', cid: 'sha256:' + '4'.repeat(64), body: {other}});
  const record = {version: 'actql-completed-effectful-capture/0.1', store_authority_cid: storeAuthority,
    run_definition: JSON.stringify({run_definition_cid: selected.runDefinitionCid}),
    captured_run: JSON.stringify({captured_run_cid: capturedRunCid,
      effect_context: {effect_dependency_inventory: entries}})};
  const key = Buffer.alloc(32, 7), nonce = Buffer.alloc(12, 9);
  const cipher = createCipheriv('aes-256-gcm', key, nonce);
  cipher.setAAD(Buffer.from('actql-private-publication-evidence/0.1\0effect_capture\0' + capturedRunCid));
  const ciphertext = Buffer.concat([cipher.update(JSON.stringify(record)), cipher.final()]);
  const tag = cipher.getAuthTag(); if (badTag) tag[0] ^= 1;
  const envelope = Buffer.from(JSON.stringify({version: 'actql-private-publication-evidence/0.1',
    nonce: nonce.toString('base64'), tag: tag.toString('base64'), ciphertext: ciphertext.toString('base64')}));
  const objectCid = cid(envelope);
  for (const directory of ['publication/objects', 'publication/physical-holdings', 'checkpoints']) {
    await mkdir(join(root, directory), {recursive: true});
  }
  const files: [string, string | Buffer][] = [
    ['publication/store.json', JSON.stringify({store_authority_cid: storeAuthority})],
    ['checkpoints/private-evidence.key', key],
    ['publication/objects/' + objectCid.slice(7), envelope],
    ['publication/physical-holdings/' + recordCid.slice(7) + '.json', JSON.stringify({
      holding_cid: recordCid, namespace: 'publication-private', manifest_cid: capturedRunCid,
      objects: [{cid: objectCid, byte_count: envelope.length}]} )],
  ];
  for (const [path, bytes] of files) await writeFile(join(root, path), bytes);
  const snapshot = async () => Promise.all(files.map(async ([path]) => [path, cid(await readFile(join(root, path)))]));
  return {root, ref: selected, snapshot, capturedRunCid};
}

test('File Source oracle reads authenticated actual attempt records and freezes the complete snapshot', async t => {
  const f = await capturedFixture(t), before = await f.snapshot();
  const observed = await observeProjectFileStoreSourceAcquisitions(f.root, f.ref, 65536);
  assert.equal(observed.summary.receipts, 1); assert.equal(observed.summary.attempts, 1);
  assert.equal(observed.summary.capturedRunCid, f.capturedRunCid);
  assert.match(observed.summary.snapshotCid, /^sha256:[0-9a-f]{64}$/u);
  assert.equal(observed.snapshot.entries.length, 2);
  assert.equal(observed.snapshot.entries.find(entry => entry.kind === 'request_values')!.wire, '{"other":"original"}');
  assert.throws(() => { observed.snapshot.entries[0].wire = '{}'; }, TypeError);
  assert.deepEqual(await observeProjectFileStoreSourceAcquisitions(f.root, f.ref, 65536), observed);
  assert.deepEqual(await f.snapshot(), before);
  const changed = await capturedFixture(t, [receipt()], {other: 'changed'});
  const next = await observeProjectFileStoreSourceAcquisitions(changed.root, changed.ref, 65536);
  assert.equal(next.summary.attempts, observed.summary.attempts);
  assert.notEqual(next.summary.snapshotCid, observed.summary.snapshotCid);
  assert.notDeepEqual(next.snapshot, observed.snapshot);
});

test('File Source oracle allows a source-free capture without inventing an attempt', async t => {
  const f = await capturedFixture(t, []);
  const observed = await observeProjectFileStoreSourceAcquisitions(f.root, f.ref, 65536);
  assert.equal(observed.summary.receipts, 0); assert.equal(observed.summary.attempts, 0);
  assert.equal(observed.snapshot.entries.length, 1);
});

test('File Source oracle rejects malformed succeeded receipts and noncaptured attempts', async t => {
  const values = [
    {...receipt(), version: 'foreign'}, {...receipt(), state: 'unknown'},
    {...receipt(), self_cid: 'sha256:' + 'b'.repeat(64)}, {...receipt(), attempts: null},
    {...receipt(), attempts: [{...attempt(), outcome: 'dispatched'}]},
    {...receipt(), attempts: [{...attempt(), call_slot_cid: 'foreign'}]},
    {...receipt(), attempts: [{...attempt(), batch_index: -1}]},
    {...receipt(), attempts: [{...attempt(), page_index: 0.5}]},
    {...receipt(), attempts: [{...attempt(), network_attempt: 0}]},
    {...receipt(), attempts: [{...attempt(), runtime_error_cid: originalCid}]},
  ];
  for (const body of values) {
    const f = await capturedFixture(t, [body]), before = await f.snapshot();
    await assert.rejects(observeProjectFileStoreSourceAcquisitions(f.root, f.ref, 65536));
    assert.deepEqual(await f.snapshot(), before);
  }
});

test('File Source oracle refuses foreign, oversized and unauthenticated captures without mutation', async t => {
  const f = await capturedFixture(t), before = await f.snapshot();
  await assert.rejects(observeProjectFileStoreSourceAcquisitions(f.root,
    {runDefinitionCid: 'sha256:' + 'f'.repeat(64)}, 65536));
  await assert.rejects(observeProjectFileStoreSourceAcquisitions(f.root, f.ref, 8));
  assert.deepEqual(await f.snapshot(), before);
  const tampered = await capturedFixture(t, [receipt()], {badTag: true}), original = await tampered.snapshot();
  await assert.rejects(observeProjectFileStoreSourceAcquisitions(tampered.root, tampered.ref, 65536));
  assert.deepEqual(await tampered.snapshot(), original);
});
