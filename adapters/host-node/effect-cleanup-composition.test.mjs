import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import {parse} from 'acorn';
import {clientPublishCompletedEffect} from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

const cid = digit => `sha256:${digit.repeat(64)}`;

// Execute the exact completed-publication caller and recognizer with explicit
// owner/Store ports. This is a source-boundary fixture, not a Common issuer,
// physical COMMIT confirmation, or ordinary installed Host acceptance.
function publicationFailureFixture() {
  const source = readFileSync(new URL('../host-common/completed-run-publication.mjs', import.meta.url), 'utf8');
  const ast = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const declaration = name => {
    const node = ast.body.map(item => item.declaration ?? item)
      .find(item => item.type === 'FunctionDeclaration' && item.id.name === name);
    assert.ok(node, name);
    return source.slice(node.start, node.end);
  };
  const completedResultOwners = new WeakMap(), completedEffectfulOwners = new WeakMap();
  const execution = {}, storedResults = {}, control = {}, computation = {}, preview = {};
  const captureHolding = {holding_cid: cid('2')}, binding = {};
  let observedCapture = captureHolding;
  let failure, pending = true, confirms = 0, publications = 0, prepares = 0;
  const captureReads = [], recordReads = [], commits = [];
  const original = Object.assign(new Error('OriginalPublicationCommitUnknown'), {
    cleanupPending: true, outcome: 'unknown',
    cleanupHandle: Object.freeze({status: () => ({pending}), async retry() {
      confirms++; pending = false; return {pending};
    }}),
  });
  const store = {
    async inspectPhysicalHolding(holdingCid) {captureReads.push(holdingCid); return observedCapture;},
    async confirmPrivateEvidence(originalBinding) {recordReads.push(originalBinding); return binding;},
  };
  const options = {execution, store, storedResults, control, computation, preview,
    ledger: {}, issuedSet: {}, request: {}, attempt: {}, contractLimits: {}, now() {}, signal: undefined};
  const owner = {execution, store, control, capturePublished: false,
    retainCapture: true, releaseComplete: false, captureRecordOwner: {binding}};
  completedResultOwners.set(storedResults, owner);
  completedEffectfulOwners.set(computation, {...options, captureHolding});
  const ports = {completedResultOwners, completedEffectfulOwners,
    exactKeys: () => true, fail: assert.fail,
    prepareCompletedEffectfulPublication: () => {
      if (failure !== undefined) throw failure;
      return {};
    },
    preparePrivatePublicationHolding() {
      prepares++;
      return {async commit() {commits.push(this);}};
    },
    releaseCompletedRunPreparedPayloads: () => assert.fail('No successful publication'),
    publishEffectfulRun: async () => {publications++; throw original;}};
  control.effectPrivateEvidenceBinding = () => binding;
  control.publishCompletedEffect = clientPublishCompletedEffect;
  const construct = compileFunction(`${declaration('publishCompletedEffectfulRun')}\n` +
    `${declaration('isCompletedEffectfulPublicationCleanupFailure')}\n` +
    'return {publishCompletedEffectfulRun,isCompletedEffectfulPublicationCleanupFailure};', [],
  {contextExtensions: [ports]});
  return {...construct(), options, owner, original, confirms: () => confirms,
    publications: () => publications, prepares: () => prepares, captureReads, recordReads, commits,
    captureHolding, binding, replaceCapture(value) {observedCapture = value;},
    rejectPreparation(error) {failure = error;}};
}

test('completed Effect publication preserves its exact pending failure instead of entering interrupted completion', async () => {
  const f = publicationFailureFixture();
  await assert.rejects(f.publishCompletedEffectfulRun(f.options), error => error === f.original);
  assert.equal(f.isCompletedEffectfulPublicationCleanupFailure(f.options, f.original), true);
  assert.equal(f.isCompletedEffectfulPublicationCleanupFailure(f.options,
    Object.assign(new Error(f.original.message), {cleanupPending: true,
      cleanupHandle: f.original.cleanupHandle})), false);
  assert.equal(f.isCompletedEffectfulPublicationCleanupFailure({...f.options, computation: {}}, f.original), false);
  assert.equal(f.isCompletedEffectfulPublicationCleanupFailure({...f.options, store: {}}, f.original), false);
  f.owner.releaseComplete = true;
  assert.equal(f.isCompletedEffectfulPublicationCleanupFailure(f.options, f.original), false);
  f.owner.releaseComplete = false;
  assert.equal(f.publications(), 1);
  assert.equal(f.confirms(), 0, 'Classification cannot confirm storage or retry publication');
  assert.equal(f.original.cleanupHandle.status().pending, true);
  await f.original.cleanupHandle.retry();
  assert.equal(f.confirms(), 1);
  assert.equal(f.publications(), 1, 'Original cleanup never invokes the publication caller again');
});

test('completed publication failure recognition keeps preparation and foreign failures separate', async () => {
  const f = publicationFailureFixture(), failure = new Error('PreparationUnavailable');
  f.rejectPreparation(failure);
  await assert.rejects(f.publishCompletedEffectfulRun(f.options), error => error === failure);
  assert.equal(f.isCompletedEffectfulPublicationCleanupFailure(f.options, failure), false);
  assert.equal(f.isCompletedEffectfulPublicationCleanupFailure(f.options, f.original), false);
  assert.equal(f.publications(), 0);
});

test('completed Effect publication retains one private holding across successive publication failures', async () => {
  const f = publicationFailureFixture();
  await assert.rejects(f.publishCompletedEffectfulRun(f.options), error => error === f.original);
  const originalHolding = f.owner.privateEffectOwner;
  await assert.rejects(f.publishCompletedEffectfulRun(f.options), error => error === f.original);
  assert.equal(f.owner.privateEffectOwner, originalHolding);
  assert.equal(f.prepares(), 1);
  assert.deepEqual(f.captureReads, [f.captureHolding.holding_cid, f.captureHolding.holding_cid]);
  assert.deepEqual(f.recordReads, [f.binding, f.binding]);
  assert.deepEqual(f.commits, [originalHolding, originalHolding]);
  assert.equal(f.publications(), 2);
});

test('completed Effect publication refuses a changed capture before preparing the private holding', async () => {
  const f = publicationFailureFixture();
  f.replaceCapture({...f.captureHolding, unexpected: true});
  await assert.rejects(f.publishCompletedEffectfulRun(f.options),
    {code: 'CompletedEffectfulCaptureUnavailable'});
  assert.deepEqual(f.captureReads, [f.captureHolding.holding_cid]);
  assert.equal(f.recordReads.length, 0);
  assert.equal(f.prepares(), 0);
  assert.equal(f.publications(), 0);
});

test('completed publication retains its existing exact post-publication cleanup recognition', () => {
  const f = publicationFailureFixture();
  f.owner.capturePublished = true;
  f.owner.retainCapture = false;
  f.owner.cleanupFailure = f.original;
  assert.equal(f.isCompletedEffectfulPublicationCleanupFailure(f.options, f.original), true);
  assert.equal(f.isCompletedEffectfulPublicationCleanupFailure(f.options, new Error(f.original.message)), false);
});
test('Effect-only completed inventory retains the existing release owner without public payloads', async () => {
  const {storeCompletedRunResultSet, releaseCompletedRunPreparedPayloads} =
    await import('../host-common/completed-run-publication.mjs');
  let exports = 0, retirements = 0;
  const execution = {status: 'host-tasks-completed', resultInventory: [],
    publicationInventory: {occurrences: []},
    storePublicationResult() { exports++; assert.fail('No hidden public Relation'); }};
  const moon = await import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const {runtimeCore} = await import('../host-common/runtime-core.mjs');
  const control = runtimeCore(moon).publicationControl;
  const runDefinition = {name: 'run_definition', identity: cid('1'), wire: '{}'};
  const options = {execution, control,
    runDefinition, invocation: {name: 'run_invocation', identity: cid('2'), wire: '{}'},
    results: [], contractLimits: {}, outputLimits: {}};
  const storedResults = await storeCompletedRunResultSet({...options, store: {
    async retireEffectCaptureCustody(definition) {
      assert.equal(definition.identity, runDefinition.identity); retirements++;
    }}});
  assert.deepEqual(storedResults, {results: [], definitions: [], artifacts: []});
  assert.equal(await releaseCompletedRunPreparedPayloads(storedResults, control), true);
  assert.equal(await releaseCompletedRunPreparedPayloads(storedResults, control), false);
  assert.equal(exports, 0);
  assert.equal(retirements, 1);
  const missingRetirement = await storeCompletedRunResultSet({...options, store: {}});
  for (const attempt of [1, 2]) {
    await assert.rejects(releaseCompletedRunPreparedPayloads(missingRetirement, control),
      {code: 'InvalidCompletedRunResultSetOwner'}, `missing custody retirement on attempt ${attempt}`);
  }
});
