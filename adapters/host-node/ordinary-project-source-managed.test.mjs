import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, open, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import * as sources from './ordinary-source-managed.mjs';
import resource from './ordinary-node-resource-runtime.cjs';
import {snapshotClientRequest} from '../../packages/client-wire/index.mjs';

// Explicit Host/preparation and managed-limit ports. Physical FileHandles are
// real, but this is not Common, a public Host or Source permission evidence.
async function fixture() {
  assert.equal(typeof sources.prepareOrdinaryProjectSourceManagedInstallation, 'function');
  const directory = await mkdtemp(join(tmpdir(), 'actql-project-source-custody-'));
  await writeFile(join(directory, 'original'), 'original');
  const originals = {}, prepared = {}, request = {}, identity = {}, declaration = {}, parent = {}, holder = {}, managed = {}, plan = {};
  const coordinates = [[0, 0, 0], [0, 1, 0]];
  const bundle = Object.freeze({sources: Object.freeze([{declaration}])});
  const ok = value => ({$tag: 1, _0: value});
  let valid = true, original, ports, retiring = false, returned = false;
  let validations = 0, metadataReads = 0, selectionCounts;
  const current = () => {if (!valid) throw new Error('OriginalProjectSourceChanged');};
  const policy = {};
  // Core phase/body results are explicit ports, as the former legacy Run
  // fixture was. The real ordinary Root and real FileHandles remain actual.
  // This does not qualify a compiled Common, Ledger tariff or public Host.
  const moon = {
    clientLocalResourcePolicyOriginal: () => policy,
    clientProgramRequestPreparationControl: () => [1024n, 0n],
    clientLocalPreparationResourceLimits: () => [100n, 10n, 10n, 10000n, 10000n, 10000n],
    clientProgramPrepareLocalPreparationAdmission(value, receipt) {
      original = value; ports = resource.prepareOriginalLocalPreparationPorts(value, receipt);
      return ok({});
    },
    clientProgramBeginRequestPreparation() {assert.equal(ports.status(0), 0); return ok(parent);},
    clientProgramReserveRequestSnapshot: () => ok(),
    clientProgramAbortRequestPreparation() {return ok();},
    clientProgramPrepareRequestNativeComputation: () => ok(),
    clientProgramPrepareRequestSourceComputation: () => ok(),
    clientProgramFinishRequestComputation: () => ok('effect_free'),
    clientProgramPrepareRequestProgramNormalization: () => ok(),
    clientProgramRequestProgramNormalizationIssueCode() {},
    clientProgramPrepareRequestProgramAuthoringContext: () => ok({}),
    clientProgramRequestProgramAuthoringContextIssueCode() {},
    clientProgramPrepareRequestPolicySubjects: () => assert.fail('No verifier selected'),
    clientProgramReadRequestPolicySubject: () => assert.fail('No verifier selected'),
    clientProgramBindRequestPolicySubject: () => assert.fail('No verifier selected'),
    clientProgramFinishRequestPolicySubjects: () => assert.fail('No verifier selected'),
    clientProgramPrepareRequestProgramModuleBody: () => assert.fail('No source-free module'),
    clientProgramRequestProgramModuleIssueCode() {},
    clientProgramBorrowRequestProgramPlanInput: () => ok(holder),
    clientProgramPreparationBorrowRead: value => {assert.strictEqual(value, holder); return prepared;},
    clientProgramComposedInferOccurrences: () => ok([]),
    clientProgramSerializationOccurrences: () => [],
    clientProgramAcquisitionCount: () => coordinates.length,
    clientProgramRequestParametersOriginal: () => ok(undefined),
    clientProgramAdoptRequestProgramPreparation: () => assert.fail('No source-free adoption'),
    clientProgramPrepareAndAdoptRequestCapture(_parent, _receipt, _prepared, _request, _admission,
      _values, _fragment, _ordered, _retained, _timed, readInventory, _invoke, current) {
      assert.equal(readInventory(), plan);
      current();
      return ok(managed);
    },
    clientProgramInstalledManagedSourceOccurrence(value, owner, intent, slot) {
      assert.strictEqual(value, managed); assert.strictEqual(owner, prepared);
      assert.strictEqual(intent, identity);
      if (!coordinates[slot]) throw Object.assign(new Error('OriginalPlanSlotUnavailable'),
        {code: 'OriginalPlanSlotUnavailable'});
      const [stage, input, task] = coordinates[slot];
      selectionCounts = {validations, metadataReads};
      return ok({_0: stage, _1: input, _2: task});
    },
    clientProgramPreparationBorrowRetirementStarted: () => retiring,
    clientProgramPreparationBorrowReturn(value) {
      assert.strictEqual(value, holder); assert(retiring); assert(!returned); returned = true; return ok(true);
    },
  };
  const context = Object.freeze({runtime: moon, preparedEnvironment: {}, retainedRelationOutput: true});
  originals.installation = {sequenceContractOriginal: {moon, admission: {}, contracts: {values: "", expression: "", ordered: ""}}};
  const view = await sources.prepareOrdinaryProjectSourceManagedInstallation(originals, {
    validator(value) {validations++; assert.strictEqual(value, originals); current();},
    retainedValidator(value) {assert.strictEqual(value, originals); current();},
    async prepare() {}, read: () => {metadataReads++; return bundle;},
    request(value, owner) {assert.strictEqual(owner, prepared); return request;},
    preparationContext: () => context, retireInitialPreparation() {},
  });
  assert.equal(view.prepareRun, undefined, 'Project Sources cannot create a detached ordinary Root');
  const connection = Object.freeze({mode: 'local', owner: 'local',
    consentRefs: Object.freeze([]), runners: Object.freeze([])});
  const program = {version: 'actql/0.1', id: 'original-project-source', stages: [{id: 'scan',
    inputs: {remote: {connector: 'fixture', resource: 'records'},
      other: {connector: 'fixture', resource: 'records'}},
    steps: [{filter: 'true'}, {select: ['id'], as: 'rows'}],
    results: {rows: {from: 'rows', fields: ['id']}}}],
    results: {rows: {from: {stage: 'scan', result: 'rows'}}}};
  const receipt = view.beforeSourceSnapshot('program', program, {}, connection);
  const body = view.captureSourceSnapshot(receipt, {kind: 'program', input: program}, snapshotClientRequest);
  view.bindSourceSnapshot(receipt, body); view.bindSourceRequest(receipt, body, request);
  await view.fundedPreparation(request, undefined);
  const adopted = view.adoptCapturePreparation(prepared, request, identity, () => plan);
  assert.strictEqual(adopted.original, original); assert.strictEqual(adopted.value, managed);
  return {view, prepared, declaration, original, ports, directory, managed, identity,
    assertNoValidationAfterSelection() {assert.deepEqual({validations, metadataReads}, selectionCounts);},
    child(index = 0, changes = {}) {
      const [stage, input, computeTask] = coordinates[index] ?? [0, 0, 0];
      return view.prepareRead(prepared, declaration, managed,
        {stage, input, task: index, computeTask, ...changes}, identity);
    },
    finish() {view.finishSourceProducer(receipt, 'returned');
      assert.equal(ports.report(0, 0, 0, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0, 0, 0), 0);},
    sever() {retiring = true; view.severPreparation(prepared, original); assert(returned);},
    retired() {view.retireSeveredPreparation(original);},
    invalidate() {valid = false;}};
}

test('Project Source retains a real reader before current refusal and closes with the captured original receiver', async () => {
  const f = await fixture(), child = f.child();
  assert.equal(child.readOriginalBytes, undefined, 'Local files do not borrow Mock document reads');
  const file = await open(join(f.directory, 'original'), 'r');
  let closed = false, calls = 0;
  const actual = {status() {assert.strictEqual(this, actual); return {pending: !closed};},
    async close() {assert.strictEqual(this, actual); calls++; await file.close(); closed = true;
      return {pending: false};}};
  f.invalidate();
  assert.throws(() => child.retainChild(actual), /OriginalProjectSourceChanged/u);
  actual.close = () => assert.fail('Replacement close is not the acquired reader');
  f.finish();
  assert.equal(f.ports.status(2), -42);
  assert.equal((await child.close()).pending, false);
  assert.equal(calls, 1); assert.equal(file.fd, -1);
  f.sever(); assert.equal(f.ports.status(2), 0); f.retired();
  assert.equal((await f.view.close()).pending, false);
});

test('Project Source distinguishes same-declaration occurrences and preserves pending child custody', async () => {
  const f = await fixture(), first = f.child(0), second = f.child(1);
  assert.throws(() => f.child(0), {code: 'InstalledSourcePreparationMismatch'});
  const file = await open(join(f.directory, 'original'), 'r');
  let ready = false, firstClosed = false, closeCalls = 0, secondClosed = false;
  const actual = {status: () => ({pending: !firstClosed}), async close() {
    closeCalls++;
    if (!ready) return {pending: true};
    await file.close(); firstClosed = true; return {pending: false};}};
  first.retainChild(actual);
  second.retainChild({status: () => ({pending: !secondClosed}),
    close() {secondClosed = true; return {pending: false};}});
  f.finish();
  assert.equal((await f.view.close()).pending, true);
  assert.equal(secondClosed, true, 'A pending sibling does not suppress independent cleanup');
  assert.equal(f.ports.status(2), -42); assert.notEqual(file.fd, -1);
  ready = true;
  assert.equal((await first.close()).pending, false);
  assert.equal(closeCalls, 2); assert.equal(file.fd, -1);
  f.sever(); assert.equal(f.ports.status(2), 0); f.retired();
  assert.equal((await f.view.close()).pending, false);
});

test('Project Source uses the retained Plan coordinates and refuses swapped or foreign originals before a child', async () => {
  const f = await fixture();
  for (const changed of [{stage: 1}, {input: 0}, {task: 0}, {computeTask: 1}]) {
    assert.throws(() => f.child(1, changed), {code: 'InstalledSourcePreparationMismatch'});
  }
  assert.throws(() => f.child(2), {code: 'OriginalPlanSlotUnavailable'});
  assert.throws(() => f.view.prepareRead({}, f.declaration, f.managed,
    {stage: 0, input: 1, task: 1, computeTask: 0}, f.identity));
  assert.throws(() => f.view.prepareRead(f.prepared, {}, f.managed,
    {stage: 0, input: 1, task: 1, computeTask: 0}, f.identity), {code: 'InstalledSourcePreparationMismatch'});
  assert.throws(() => f.view.prepareRead(f.prepared, f.declaration, {},
    {stage: 0, input: 1, task: 1, computeTask: 0}, f.identity), {code: 'InstalledSourcePreparationMismatch'});
  assert.throws(() => f.view.prepareRead(f.prepared, f.declaration, f.managed,
    {stage: 0, input: 1, task: 1, computeTask: 0}, {}));
  const child = f.child(1);
  f.assertNoValidationAfterSelection();
  let closed = false;
  child.retainChild({status: () => ({pending: !closed}),
    close() {closed = true; return {pending: false};}});
  f.finish();
  assert.equal((await child.close()).pending, false);
  f.sever(); assert.equal(f.ports.status(2), 0); f.retired();
  assert.equal((await f.view.close()).pending, false);
});

test('Project Source retries only an unobserved original getter and never replaces a retained child', async () => {
  const f = await fixture(), child = f.child();
  const original = new Error('UnobservedReaderCloseGetter');
  let gets = 0, closes = 0, closed = false;
  const close = function () {assert.strictEqual(this, actual); closes++; closed = true; return {pending: false};};
  const actual = {get close() {if (++gets === 1) throw original; return close;},
    status() {assert.strictEqual(this, actual); return {pending: !closed};}};
  assert.throws(() => child.retainChild(actual), cause => cause === original);
  assert.throws(() => child.retainChild({close, status: () => ({pending: false})}),
    {code: 'InstalledSourcePreparationMismatch'});
  f.finish();
  assert.equal(f.ports.status(2), -42);
  assert.equal((await child.close()).pending, false);
  assert.equal(gets, 2); assert.equal(closes, 1);
  f.sever(); assert.equal(f.ports.status(2), 0); f.retired();
  assert.equal((await f.view.close()).pending, false);
});

// Execute the real Host's quote projection with explicit Core/Project ports.
// Actual Core compilation and the integrated Host remain separate checks.
test('Project Source retirement fences new children while original physical cleanup remains live', async () => {
  const f = await fixture(), child = f.child();
  let closed = false;
  child.retainChild({status: () => ({pending: !closed}),
    close() {closed = true; return {pending: false};}});
  f.finish(); f.sever();
  assert.throws(() => f.child(1), {code: 'InstalledSourcePreparationMismatch'});
  assert.equal(f.ports.status(2), -42);
  assert.equal((await child.close()).pending, false);
  assert.equal(f.ports.status(2), 0); f.retired();
  assert.equal((await f.view.close()).pending, false);
});
