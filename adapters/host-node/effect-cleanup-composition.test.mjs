import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import {parse} from 'acorn';
import {assertEffectTargetReadBinding, effectTargetReadContinuation,
  isEffectTargetReadRefusal} from './effect-target-read-continuation.mjs';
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

async function readOwner(gates) {
  return effectTargetReadContinuation({
    checkpoints: {async inspectEffectTargetApprovals() { return []; },
      async effectTargetAuthorization({target}) { return gates[target.index]; }},
    runId: 'cleanup-run', runDefinitionCid: cid('a'), unitId: 'effect',
    declaredResults: ['answer'], principalId: 'owner', submission: {},
    inventory: gates.map((_, index) => ({
      readTuple: {connection: 'crm', resource: `Record${index}`, operation: 'read'},
      physicalBinding: {version: 'cleanup-fixture/0.1', member: index}})),
  });
}

for (const failed of [0, 1, 2]) {
  test(`target-read cleanup retries only failed synchronous gate ${failed}`, async () => {
    const closes = [0, 0, 0];
    const failure = new Error('GateCloseUnavailable');
    const owner = await readOwner(closes.map((_, index) => ({close() {
      closes[index]++;
      if (index === failed && closes[index] === 1) throw failure;
    }})));
    assert.throws(() => owner.close(), error => error === failure);
    assert.deepEqual(closes, [1, 1, 1], 'a failed gate does not skip its siblings');
    await assert.rejects(owner.prepare(), {code: 'EffectTargetReadOwnerClosed'});
    assert.equal(owner.cleanupPending(), true);
    assert.equal(owner.cleanup(), true);
    assert.equal(owner.cleanupPending(), false);
    assert.equal(owner.close(), true);
    assert.deepEqual(closes, closes.map((_, index) => index === failed ? 2 : 1));
  });
}

test('target-read cleanup preserves an existing gate cleanup owner after revocation', async () => {
  let pending = true, closes = 0, cleanups = 0;
  const owner = await readOwner([{close() { closes++; return false; },
    cleanup() { cleanups++; return !pending; }, cleanupPending: () => pending}]);
  assert.equal(owner.close(), false);
  assert.equal(owner.cleanupPending(), true);
  assert.equal(owner.cleanup(), false);
  pending = false;
  assert.equal(owner.cleanup(), true);
  assert.equal(owner.cleanup(), true);
  assert.equal(owner.close(), true);
  assert.equal(closes, 1);
  assert.equal(cleanups, 2);
});


for (const kind of ['mutable', 'frozen', 'primitive', 'refusal', 'earlier',
  'readonly_handle', 'readonly_pending', 'accessor', 'inherited']) {
  test(`partial target owner construction retains ${kind} failure and unfinished children`, async () => {
    let primary = new Error('FourthTargetUnavailable');
    const hasEarlier = ['earlier', 'readonly_handle', 'readonly_pending', 'accessor', 'inherited'].includes(kind);
    let earlierPending = hasEarlier, earlierRetries = 0;
    if (kind === 'primitive') primary = 'FourthTargetUnavailable';
    if (kind === 'refusal') {
      try { assertEffectTargetReadBinding({}); } catch (error) { primary = error; }
    }
    if (hasEarlier) Object.assign(primary, {cleanupPending: true,
      cleanupHandle: {status: () => ({pending: earlierPending}), async retry() {
        if (++earlierRetries === 1) throw new Error('EarlierCleanupUnavailable');
        earlierPending = false;
      }}});
    if (kind === 'readonly_handle') Object.defineProperty(primary, 'cleanupHandle', {writable: false});
    if (kind === 'readonly_pending') Object.defineProperty(primary, 'cleanupPending', {writable: false});
    if (kind === 'inherited') {
      const handle = primary.cleanupHandle;
      delete primary.cleanupHandle;
      delete primary.cleanupPending;
      Object.setPrototypeOf(primary, Object.create(Error.prototype, {
        cleanupHandle: {value: handle}, cleanupPending: {value: true}}));
    }
    if (kind === 'accessor') {
      const handle = primary.cleanupHandle;
      Object.defineProperty(primary, 'cleanupHandle', {get: () => handle});
    }
    if (['frozen', 'refusal', 'earlier'].includes(kind)) Object.freeze(primary);
    const closes = [0, 0, 0];
    let builds = 0, failure;
    try {
      await effectTargetReadContinuation({
        checkpoints: {async inspectEffectTargetApprovals() { return []; },
          async effectTargetAuthorization() {
            const index = builds++;
            if (index === 3) throw primary;
            return {close() {
              if (++closes[index] === 1 && index === 1) throw new Error('CloseUnavailable');
            }};
          }},
        runId: 'cleanup-run', runDefinitionCid: cid('a'), unitId: 'effect',
        declaredResults: ['answer'], principalId: 'owner', submission: {},
        inventory: [0, 1, 2, 3].map(index => ({
          readTuple: {connection: 'crm', resource: `Record${index}`, operation: 'read'},
          physicalBinding: {version: 'cleanup-fixture/0.1', member: index}})),
      });
      assert.fail('The construction failure must be retained');
    } catch (error) { failure = error; }
    if (['mutable', 'inherited'].includes(kind)) assert.equal(failure, primary);
    else {
      assert.equal(failure.primaryFailure, primary);
      assert.equal(failure.cause, primary);
    }
    assert.equal(isEffectTargetReadRefusal(failure), kind === 'refusal');
    assert.equal(failure.cleanupPending, true);
    assert.equal(failure.cleanupHandle.status().pending, true);
    assert.deepEqual(closes, [1, 1, 1], 'all acquired siblings are attempted');
    assert.equal((await failure.cleanupHandle.retry()).pending, hasEarlier);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(failure.cleanupPending, false);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.deepEqual(closes, [1, 2, 1]);
    assert.equal(earlierRetries, hasEarlier ? 2 : 0);
    assert.equal(builds, 4, 'cleanup does not reopen authorization');
  });
}
