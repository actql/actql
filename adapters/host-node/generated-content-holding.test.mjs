// Actual compiled common generation/issuance and actual physical Store. This
// is a component integration test, not public Program dispatch or Model/Effect
// acceptance. Empty input needs no caller-supplied fake completion or values.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {issueStoredGeneratedContent} from './generated-content-holding.mjs';
import {retainCapturedContent} from './captured-content-holding.mjs';
import {createGeneratedContentFixture, generatedContentFixtureControl as control}
  from './fixtures/generated-content.fixture.mjs';
import {interceptContentDirectorySync, observeHoldingDirectorySync, openCombinedWorkspaceContent}
  from './fixtures/workspace-combined-content-store.fixture.mjs';

const token = byte => `sha256:${byte.repeat(64)}`;
const hash = bytes => `sha256:${createHash('sha256').update(bytes).digest('hex')}`;
const limits = {maxBytes: 4096, maxNodes: 100, maxDepth: 8, maxTextUnits: 4096};
const runtime = runtimeCore(moon);
const environmentWire = (await readFile(new URL('../../spec/local-check-environment.json',
  import.meta.url), 'utf8')).trim();
const environment = moon.clientProgramCheckEnvironment(environmentWire,
  JSON.parse(environmentWire).evidence_bundle_cid,
  false, false, true, false, false, false, false);
assert.ok(environment);

const setup = createGeneratedContentFixture;
test('saved generated Content reopens exact physical custody in a separate process', async t => {
  const value = await setup(t);
  await value.store.commitPhysicalHolding(value.holding, [value.physical.prepared]);
  const descriptor = {configuration: value.configuration, wire: value.description.wire,
    binding: value.binding, holding: value.holding, limits};
  const path = join(value.configuration.directory, 'recovery-test.json');
  await writeFile(path, JSON.stringify(descriptor), {flag: 'wx'});
  await value.store.close();
  const {stdout} = await promisify(execFile)(process.execPath,
    [new URL('./fixtures/stored-generated-content-recovery.fixture.mjs', import.meta.url).pathname, path],
    {timeout: 30000, maxBuffer: 65536});
  const recovered = JSON.parse(stdout);
  assert.deepEqual(recovered.description, value.description);
  assert.equal(recovered.bytes, 'id\n');
  assert.equal(recovered.checks, 1);
  assert.equal(recovered.storedBytes, 3);
  // Another process reopening the same immutable holding has the same Ref and
  // does not prepare/upload another object. This is component recovery only.
  const second = await promisify(execFile)(process.execPath,
    [new URL('./fixtures/stored-generated-content-recovery.fixture.mjs', import.meta.url).pathname, path],
    {timeout: 30000, maxBuffer: 65536});
  assert.deepEqual(JSON.parse(second.stdout), recovered);
});

test('saved generated Content uses current authority and cannot redirect its holding', async t => {
  const value = await setup(t);
  await value.store.commitPhysicalHolding(value.holding, [value.physical.prepared]);
  const candidate = control.recoveryCandidate(value.description.wire, value.binding, limits);
  assert.deepEqual(control.inspect(candidate), value.description);
  assert.ok(await value.issue({candidate}));
  value.revoke();
  await assert.rejects(value.issue({candidate}), {code: 'MoonBitHostFailure'});
  await assert.rejects(value.issue({candidate, holdingCid: hash('other generation')}),
    {code: 'GeneratedContentHoldingMismatch'});
  for (const field of ['content_store_cid', 'workspace_scope_cid',
    'effective_data_policy_cid', 'availability_evidence_cid', 'issuer_contract_cid']) {
    assert.throws(() => control.recoveryCandidate(value.description.wire,
      {...value.binding, [field]: token('7')}, limits), {code: 'MoonBitHostFailure'});
  }
  assert.equal(value.store.status().storedBytes, 3);
  await value.store.retirePhysicalHolding(value.holding.holding_cid);
  assert.equal(value.store.status().storedBytes, 0);
  await assert.rejects(value.issue({candidate}), {code: 'GeneratedContentHoldingMismatch'});
});

test('generated Content is issued only after exact physical custody is durable', async t => {
  const value = await setup(t);
  await assert.rejects(value.issue(), {code: 'GeneratedContentHoldingMismatch'});
  assert.equal(value.authorityChecks(), 0);
  assert.equal(value.physical.prepared.status().pending, true);
  await value.store.commitPhysicalHolding(value.holding, [value.physical.prepared]);
  assert.ok(await value.issue());
  assert.equal(value.authorityChecks(), 1);
  const chunks = [];
  await value.store.consumePhysicalHolding(value.holding.holding_cid, 0,
    chunk => chunks.push(Buffer.from(chunk)));
  assert.equal(Buffer.concat(chunks).toString(), 'id\n');
  value.revoke();
  await assert.rejects(value.issue(), {code: 'MoonBitHostFailure'});
  assert.equal(value.store.status().storedBytes, 3);
  value.invalidate();
  await assert.rejects(value.issue(), {code: 'GeneratedContentHoldingUnavailable'});
  await value.store.retirePhysicalHolding(value.holding.holding_cid);
  assert.equal(value.store.status().storedBytes, 0);
});

test('generated Content rejects wrong scope policy and holding without discarding custody', async t => {
  const value = await setup(t);
  await value.store.commitPhysicalHolding(value.holding, [value.physical.prepared]);
  for (const overrides of [
    {workspaceScopeCid: token('7')}, {effectiveDataPolicyCid: token('7')},
    {holdingCid: hash('another holding')},
  ]) {
    await assert.rejects(value.issue(overrides), error =>
      ['GeneratedContentBindingMismatch', 'GeneratedContentHoldingMismatch'].includes(error.code));
    assert.equal(value.authorityChecks(), 0);
    assert.equal(value.store.status().storedBytes, 3);
  }
  assert.throws(() => control.inspect({}), /Foreign Content candidate/u);
  assert.throws(() => control.candidate(value.encoder,
    {...value.binding, extra: true}, limits), {code: 'MoonBitHostFailure'});
  assert.throws(() => control.candidate(value.encoder,
    {...value.binding, expires_at: null}, limits), {code: 'MoonBitHostFailure'});
  await value.store.retirePhysicalHolding(value.holding.holding_cid);
});

test('generated Content reconciles a lost holding commit response before issuance', async t => {
  const value = await setup(t);
  let lost = 0;
  observeHoldingDirectorySync(t, value.configuration.directory, () => {
    if (lost !== 0) return;
    lost++;
    throw Object.assign(new Error('lost holding durability response'), {code: 'EIO'});
  });
  await assert.rejects(value.store.commitPhysicalHolding(value.holding,
    [value.physical.prepared]), {code: 'EIO'});
  assert.equal(lost, 1);
  assert.equal(value.physical.prepared.status().pending, true);
  assert.equal(value.authorityChecks(), 0);
  assert.ok(await value.issue());
  assert.equal(value.physical.prepared.status().pending, false);
  assert.equal(value.store.status().objectCount, 1);
  await value.store.retirePhysicalHolding(value.holding.holding_cid);
  assert.equal(value.store.status().storedBytes, 0);
});

test('combined Content retains the shared payload and retries the final directory sync', async t => {
  const value = await setup(t);
  const {holding} = value;
  await value.store.commitPhysicalHolding(holding, [value.physical.prepared]);
  const shared = {...holding, holding_cid: hash('separate holding of the same bytes')};
  await value.store.commitPhysicalHolding(shared, [], [holding.holding_cid]);
  await value.store.close();
  const store = await openCombinedWorkspaceContent(value.configuration);
  try {
    const object = join(value.configuration.directory, 'publication', 'objects', holding.objects[0].cid.slice(7));
    const usage = store.status();
    assert.deepEqual(usage, {closed: false, storedBytes: 3, objectCount: 1});

    const failure = Object.assign(new Error('failed final object directory sync'), {code: 'EIO'});
    let attempts = 0;
    interceptContentDirectorySync(t, value.configuration.directory, 'objects', async sync => {
      attempts++;
      if (attempts === 1) throw failure;
      await sync();
    });
    assert.equal((await store.retirePhysicalHolding(holding.holding_cid)).deleted, true);
    assert.equal(attempts, 0, 'the first holding cannot unlink shared content');
    assert.deepEqual(await store.inspectPhysicalHolding(shared.holding_cid), shared);
    assert.deepEqual(await readFile(object), Buffer.from('id\n'));
    assert.deepEqual(store.status(), usage);

    const retired = await store.retirePhysicalHolding(shared.holding_cid);
    assert.deepEqual(retired.record, shared);
    assert.equal(retired.deleted, false);
    assert.deepEqual(retired.cleanup.status(), {pending: true, errors: [failure]});
    assert.equal(attempts, 1);
    await assert.rejects(readFile(object), {code: 'ENOENT'});
    assert.deepEqual(store.status(), usage, 'capacity is still held before the directory ACK');
    await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});

    assert.equal((await retired.cleanup.retry()).pending, false);
    assert.equal(attempts, 2);
    assert.equal((await retired.cleanup.retry()).pending, false);
    assert.equal(attempts, 2);
    assert.equal(await store.inspectPhysicalHolding(shared.holding_cid), undefined);
    assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  } finally {
    try {
      await store.retirePhysicalHolding(holding.holding_cid);
      await store.retirePhysicalHolding(shared.holding_cid);
    } finally { await store.close(); }
  }
});

test('generated Content failure reports consumed work and cannot issue a candidate', async t => {
  const value = await setup(t);
  try {
    const encoder = control.encoder(value.barrier, {maxRows: 1, maxBytes: 2,
      maxValueNodes: 100, maxValueDepth: 8, maxFrames: 20});
    let work = 0;
    await assert.rejects(control.writeInput(value.bindInput(encoder), 64,
      delta => { work += delta; return true; }, undefined, {append: () => assert.fail('incomplete output')}),
    {code: 'GeneratedContentEncodingFailed'});
    assert.ok(work > 0 && work <= 64);
    assert.throws(() => control.candidate(encoder, value.binding, limits),
      {code: 'MoonBitHostFailure'});
    assert.equal(value.authorityChecks(), 0);
    // The failing encoder does not refund another generation's prepared bytes
    // or turn its provisional candidate into an issued reference.
    assert.equal(value.physical.prepared.status().pending, true);
    assert.equal(value.store.status().storedBytes, 3);
  } finally {
    await value.physical.prepared.release();
  }
  assert.equal(value.store.status().storedBytes, 0);
});

test('generated Content rechecks holding authority after awaited Store confirmation', async t => {
  const value = await setup(t);
  await value.store.commitPhysicalHolding(value.holding, [value.physical.prepared]);
  observeHoldingDirectorySync(t, value.configuration.directory, value.invalidate);
  await assert.rejects(value.issue(), {code: 'GeneratedContentHoldingUnavailable'});
  assert.equal(value.authorityChecks(), 0);
  assert.equal(value.store.status().storedBytes, 3);
  await value.store.retirePhysicalHolding(value.holding.holding_cid);
  assert.equal(value.store.status().storedBytes, 0);
});

test('generated Content does not hand off an issued value after its issuer callback retires availability', async t => {
  const value = await setup(t);
  await value.store.commitPhysicalHolding(value.holding, [value.physical.prepared]);
  let checks = 0;
  await assert.rejects(value.issue({authorize() {
    checks++;
    value.invalidate();
    return true;
  }}), {code: 'GeneratedContentHoldingUnavailable'});
  assert.equal(checks, 1);
  // Issuance is not retirement or permission to discard the original bytes.
  assert.equal(value.store.status().storedBytes, 3);
  assert.equal(value.physical.prepared.status().pending, false);
  assert.deepEqual(await value.store.inspectPhysicalHolding(value.holding.holding_cid), value.holding);
  await value.store.retirePhysicalHolding(value.holding.holding_cid);
  assert.equal(value.store.status().storedBytes, 0);
});

test('stored Content retains the exact confirmed holding and issued original without a byte loan', async t => {
  const value = await setup(t);
  await value.store.commitPhysicalHolding(value.holding, [value.physical.prepared]);
  let observed, original;
  const store = {...value.store, async inspectPhysicalHolding(cid) {
    observed = await value.store.inspectPhysicalHolding(cid);
    return observed;
  }};
  const issued = await value.issue({store, retainOriginal(next) { original = next; }});
  assert.ok(Object.isFrozen(original));
  assert.deepEqual(Object.keys(original), ['candidate', 'issued', 'holding',
    'storeAuthorityCid', 'workspaceScopeCid', 'effectiveDataPolicyCid']);
  assert.strictEqual(original.candidate, value.candidate);
  assert.strictEqual(original.issued, issued);
  assert.strictEqual(original.holding, observed, 'do not reconstruct the confirmed observation');
  assert.deepEqual(original.holding, value.holding);
  assert.equal(original.storeAuthorityCid, value.description.storeCid);
  assert.equal(original.workspaceScopeCid, value.description.workspaceScopeCid);
  assert.equal(original.effectiveDataPolicyCid, value.description.effectiveDataPolicyCid);
  assert.equal(value.store.status().storedBytes, 3);
  assert.equal(value.store.status().objectCount, 1);
});

test('stored Content original receiver is fenced after callback and retains the original failure', async t => {
  const value = await setup(t);
  await value.store.commitPhysicalHolding(value.holding, [value.physical.prepared]);
  const primary = new Error('original receiver failed');
  await assert.rejects(value.issue({retainOriginal() { throw primary; }}),
    error => error === primary);
  assert.equal(value.store.status().storedBytes, 3);
  let observed;
  await assert.rejects(value.issue({retainOriginal(original) {
    observed = original;
    value.invalidate();
  }}), {code: 'GeneratedContentHoldingUnavailable'});
  assert.ok(observed.issued);
  assert.equal(value.store.status().storedBytes, 3);
  assert.equal(value.physical.prepared.status().pending, false);
  assert.deepEqual(await value.store.inspectPhysicalHolding(value.holding.holding_cid),
    observed.holding);
});

test('stored Content rejects an invalid original receiver before acquisition or issuance', async t => {
  const value = await setup(t);
  let reads = 0;
  const store = {...value.store, async inspectPhysicalHolding() { reads++; }};
  await assert.rejects(value.issue({store, retainOriginal: {}}),
    {name: 'TypeError', message: 'InvalidContentOriginalReceiver'});
  assert.equal(reads, 0);
  assert.equal(value.authorityChecks(), 0);
  assert.equal(value.physical.prepared.status().pending, true);
  await value.physical.prepared.release();
});

test('physical capture retains its confirmed holding original before the issued value escapes', async t => {
  const value = await setup(t);
  // This is the real byte writer/Store and common issued candidate, not a
  // genuine Source admission or a new capture-phase funding receipt.
  await value.physical.prepared.release();
  const custody = {};
  let original;
  const retained = await retainCapturedContent({store: value.store, control,
    candidate: value.candidate, bytes: Buffer.from('id\n'),
    holdingCid: value.holding.holding_cid,
    workspaceScopeCid: value.description.workspaceScopeCid,
    effectiveDataPolicyCid: value.description.effectiveDataPolicyCid,
    retainCustody(handles) { Object.assign(custody, handles); },
    available: () => true, authorize: () => true, limits,
    retainOriginal(next) { original = next; }});
  assert.strictEqual(original.issued, retained.value);
  assert.strictEqual(original.candidate, value.candidate);
  assert.deepEqual(original.holding, retained.holding);
  assert.notStrictEqual(original.holding, retained.holding,
    'retain the parsed confirmed Store observation, not the pre-commit proposal');
  assert.strictEqual(custody.holding, retained.holding);
  assert.equal(custody.prepared.status().pending, false);
  assert.equal(value.store.status().storedBytes, 3);
});
