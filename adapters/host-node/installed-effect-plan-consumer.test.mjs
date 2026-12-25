import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createInstalledRowEffectRecoveryBacking} from './installed-row-effect-recovery-backing.mjs';
import {createInstalledRowEffectPhysicalRoute} from './installed-row-effect-physical-route.mjs';
import {createInstalledRowEffectRecovery} from './installed-row-effect-recovery.mjs';
import test from 'node:test';
import {createInstalledRowEffectRunLimits} from './installed-row-effect-run-controls.mjs';
import {createInstalledRowSourceAcquisition} from './installed-row-source-acquisition.mjs';
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import {prepareInstalledEffectManagedPlanRun, readInstalledEffectManagedPlanRun}
  from './installed-effect-managed-run.mjs';
import {selectAcquiredEffectSources, selectAcquiredEffectPlanInputs} from './acquired-effect-sources.mjs';
import {localContractLimits, openSourceFreeEffectComputation as openSourceFree} from './local-values-plan.mjs';
import {prepareInstalledRowCaptureChild} from './installed-row-capture-cleanup.mjs';
import {prepareInstalledEffectRequestChild} from './installed-effect-plan.mjs';
import {runtimeField, runtimeTupleFromFields} from '../host-common/compiler-binding.generated.mjs';
import {assertRestoredModelRunSelection, originalModelPlanReplayRefusal,
  prepareRestoredModelEffectRequest, runWithRestoredModelInput} from './installed-model-originals.mjs';
import {createEffectPreviewControls} from '../host-common/runtime-effect-preview-control.mjs';
import {createLocalSigningOriginalReader} from './local-checkpoint-answer.mjs';
import {checked as checkedRuntime} from '../host-common/runtime-result.mjs';
import {installUpdateTargetOriginals} from './installed-update-originals.mjs';
import {originalUpdateTargetSelectionsCid, updateTargetSelectionMatchesRun}
  from './update-target-original-shape.mjs';
import {definition as retainedRunDefinition} from './fixtures/original-plan-journal.mjs';

// Original runtime/admission ports are explicit. These tests exercise the real
// Node owner/consumers, not actual Common funding, vendor work or normal support.
const ok = value => ({$tag: 1, _0: value});
const checked = result => {if (result.$tag !== 1) throw result._0; return result._0;};

test('Effect source coordinates refuse missing, foreign, duplicate and malformed originals before adapter selection', () => {
  const prepared = {}, request = {}, original = new Error('Original coordinate refusal');
  for (const get of [undefined, () => ok([[0, 0, 0, 0], [0, 1, 0, 0]]),
    () => ok([[0, 0, 0, 0], [0, 0, 1, 0]]), () => ok([[0, 0, 0, 0], [0, -1, 1, 0]])]) {
    const moon = {clientProgramEffectAcquisitionCount: () => 2,
      clientProgramEffectDirectSourceCoordinates: get,
      clientProgramSelectInstalledEffectSourceInput() {assert.fail('invalid coordinates cannot select an adapter');}};
    assert.throws(() => selectAcquiredEffectSources({moon, preparedEffect: prepared, requestIdentity: request}),
      /(?:InstalledEffectSourceCoordinatesUnavailable|InvalidInstalledEffectSourceCoordinates)/);
  }
  assert.throws(() => selectAcquiredEffectSources({preparedEffect: prepared, requestIdentity: request, moon: {
    clientProgramEffectAcquisitionCount: () => 1, clientProgramEffectDirectSourceCoordinates: () => ({$tag: 0, _0: original}),
  }}), error => error.code === 'MoonBitHostFailure' && error.cause === original);
});

test('Effect Plan source inputs follow original checked occurrence order without a second Query preparation', () => {
  const prepared = {}, request = {}, selections = [{}, {}], declarations = [{}, {}], providers = [{}, {}];
  const calls = [];
  const sources = [0, 1].map(index => Object.freeze({admitsSource: ref => ref === `source-${index}`,
    managedEffectPlanSelection() {
      assert.strictEqual(this, sources[index]); calls.push(`original-${index}`);
      return Object.freeze({declaration: declarations[index], provider: providers[index],
        transferBytes: BigInt(20 + index), executionBytes: BigInt(10 + index)});
    }}));
  const moon = {clientProgramEffectAcquisitionCount: () => 2,
    clientProgramEffectDirectSourceCoordinates: () => ({$tag: 1, _0: [[0, 0, 0, 0], [1, 0, 1, 1]]}),
    clientProgramSelectInstalledEffectSourceInput(p, identity, stage, input) {
      assert.strictEqual(this, moon); assert.strictEqual(p, prepared); assert.strictEqual(identity, request);
      assert.equal(input, 0); calls.push(`select-${stage}`); return ok(selections[stage]);
    }, clientProgramSelectedSourceInputKind: () => 'query',
    clientProgramSelectedSourceInputRef: selected => `source-${1 - selections.indexOf(selected)}`,
    clientProgramEffectPrepareLocalQueryRequirement() {assert.fail('the Plan constructs its requirement once');}};
  const input = selectAcquiredEffectPlanInputs({moon, preparedEffect: prepared, requestIdentity: request,
    sourceProfile: {sources}, queryContract: 'original-query', evidenceContract: 'original-evidence'});
  assert.deepEqual(calls, ['select-0', 'original-1', 'select-1', 'original-0']);
  assert.strictEqual(input.declarations[0], declarations[1]); assert.strictEqual(input.declarations[1], declarations[0]);
  assert.strictEqual(input.providers[0], providers[1]); assert.strictEqual(input.providers[1], providers[0]);
  assert.deepEqual(input.transferBytes, [21n, 20n]); assert.deepEqual(input.executionBytes, [11n, 10n]);
  assert(Object.isFrozen(input)); assert(Object.isFrozen(input.declarations)); assert(Object.isFrozen(input.providers));
});

test('Effect preadmission selects the checked Source without preparing its Query requirement', () => {
  const prepared = {}, request = {}, original = {}, adapter = {
    admitsSource: ref => ref === 'original-source', prepare() {}, open() {},
  };
  let selections = 0;
  const moon = {clientProgramEffectAcquisitionCount: () => 1,
    clientProgramEffectDirectSourceCoordinates: () => ({$tag: 1, _0: [[0, 0, 0, 0]]}),
    clientProgramSelectInstalledEffectSourceInput(p, identity, stage, input) {
      same([p, identity, stage, input], [prepared, request, 0, 0]); selections++; return ok(original);
    }, clientProgramSelectedSourceInputKind: value => {assert.strictEqual(value, original); return 'query';},
    clientProgramSelectedSourceInputRef: value => {assert.strictEqual(value, original); return 'original-source';},
    clientProgramEffectPrepareLocalQueryRequirement() {assert.fail('one retained Plan owns Query preparation');}};
  const same = (actual, expected) => actual.forEach((value, index) => assert.strictEqual(value, expected[index]));
  const selected = selectAcquiredEffectSources({moon, preparedEffect: prepared,
    requestIdentity: request, sourceProfile: adapter});
  assert.strictEqual(selected[0].adapter, adapter); assert.equal(selections, 1);
});

test('Effect native Source inputs retain complete physical bounds and each original mixed occurrence', () => {
  const prepared = {}, request = {}, declaration = {}, provider = {}, rowInput = {}, nativeInput = {};
  const contracts = Object.freeze(['original-query', 'original-evidence']);
  const receive = Object.freeze({});
  const native = Object.freeze({sourceRef: 'source:native', schema: 'main', table: 'records', contracts, receive});
  const originals = [Object.freeze({nativeSource: native, transferBytes: 37n, executionBytes: 109n}),
    Object.freeze({declaration, provider, transferBytes: 19n, executionBytes: 23n})];
  const calls = [];
  const sources = originals.map((original, index) => Object.freeze({
    admitsSource: ref => ref === ['source:native', 'source:row'][index],
    managedEffectPlanSelection() {assert.strictEqual(this, sources[index]); return original;},
  }));
  const moon = {
    clientProgramEffectAcquisitionCount: () => 2,
    clientProgramEffectDirectSourceCoordinates: () => ({$tag: 1, _0: [[0, 0, 0, 0], [1, 0, 1, 1]]}),
    clientProgramSelectInstalledEffectSourceInput(p, r, task, input) {
      assert.strictEqual(p, prepared); assert.strictEqual(r, request); assert.equal(input, 0);
      calls.push(`select-${task}`); return ok(task);
    },
    clientProgramSelectedSourceInputKind: () => 'query',
    clientProgramSelectedSourceInputRef: task => ['source:row', 'source:native'][task],
    clientProgramInstalledEffectRowSourceInputPrepare(d, p) {
      assert.strictEqual(this, moon); assert.strictEqual(d, declaration); assert.strictEqual(p, provider);
      calls.push('row-input'); return ok(rowInput);
    },
    clientProgramInstalledEffectDuckDBSourceInputPrepare(ref, schema, table, ...bodies) {
      assert.strictEqual(this, moon); assert.deepEqual([ref, schema, table], [native.sourceRef, native.schema, native.table]);
      assert.deepEqual(bodies.slice(0, 2), contracts);
      assert.equal(bodies.length, 3); assert.strictEqual(bodies[2], receive);
      calls.push('native-input'); return ok(nativeInput);
    },
    clientProgramEffectPrepareLocalQueryRequirement() {assert.fail('the same Plan constructs each Query once');},
    clientProgramPrepareDuckDBCaptureCapacity() {assert.fail('selecting inputs constructs no capture');},
  };
  const result = selectAcquiredEffectPlanInputs({moon, preparedEffect: prepared, requestIdentity: request,
    sourceProfile: {sources}, queryContract: 'row-query', evidenceContract: 'row-evidence'});
  assert.deepEqual(calls, ['select-0', 'select-1', 'row-input', 'native-input']);
  assert.strictEqual(result.inputs[0], rowInput); assert.strictEqual(result.inputs[1], nativeInput);
  assert.deepEqual(result.transferBytes, [19n, 37n]); assert.deepEqual(result.executionBytes, [23n, 109n]);
  assert.equal(result.declarations, undefined); assert.equal(result.providers, undefined);
  assert(Object.isFrozen(result)); assert(Object.isFrozen(result.inputs));
});

test('Effect native Source selection refuses foreign or incomplete originals without row fallback', () => {
  const contracts = Object.freeze(['query', 'evidence']);
  const receive = Object.freeze({});
  const native = Object.freeze({sourceRef: 'source:native', schema: 'main', table: 'records', contracts, receive});
  let original = Object.freeze({nativeSource: native, transferBytes: 31n, executionBytes: 71n}), constructs = 0;
  const source = {admitsSource: ref => ref === 'source:native', managedEffectPlanSelection: () => original};
  const moon = {clientProgramEffectAcquisitionCount: () => 1,
    clientProgramEffectDirectSourceCoordinates: () => ({$tag: 1, _0: [[0, 0, 0, 0]]}),
    clientProgramSelectInstalledEffectSourceInput: () => ok({}), clientProgramSelectedSourceInputKind: () => 'query',
    clientProgramSelectedSourceInputRef: () => 'source:native',
    clientProgramInstalledEffectDuckDBSourceInputPrepare() {constructs++; throw refusal;},
    clientProgramInstalledEffectRowSourceInputPrepare() {assert.fail('no row declaration substitute');}};
  const options = {moon, preparedEffect: {}, requestIdentity: {}, sourceProfile: source};
  const refusal = new Error('original-native-input-refusal');
  assert.throws(() => selectAcquiredEffectPlanInputs(options), error => error === refusal);
  for (const change of [
    {nativeSource: Object.freeze({...native, sourceRef: 'source:foreign'})},
    {nativeSource: Object.freeze({...native, contracts: Object.freeze(contracts.slice(0, 1))})},
    {nativeSource: Object.freeze({...native, contracts: Object.freeze([...contracts, 'retired-receipt'])})},
    {nativeSource: {...native}}, {nativeSource: Object.freeze({...native, receive: undefined})},
    {declaration: {}}, {provider: {}}, {executionBytes: -1n},
  ]) {
    original = Object.freeze({nativeSource: native, transferBytes: 31n, executionBytes: 71n, ...change});
    assert.throws(() => selectAcquiredEffectPlanInputs(options), /InstalledSourceCapacityUnavailable/);
  }
  assert.equal(constructs, 1);
  original = Object.freeze({nativeSource: native, transferBytes: 31n, executionBytes: 71n});
  delete moon.clientProgramInstalledEffectDuckDBSourceInputPrepare;
  assert.throws(() => selectAcquiredEffectPlanInputs(options), /InstalledEffectPlanRuntimeUnavailable/);
});

function fixture() {
  const prepared = {}, request = {}, plan = {}, parent = {}, original = {};
  const facts = Object.freeze({prepared, identity: request, compilation: {}, allowed: {}, definition: {},
    queryTimePreparation: undefined, modelCompiled: undefined});
  const runs = new WeakMap(), liveRuns = new Set(), calls = [];
  const inputs = Object.freeze({}), sourceProfile = {};
  let current = true, checkCallback = () => {}, selected = plan;
  const failure = new Error('original-current');
  const runtime = {
    clientProgramInstalledEffectOperationControlConstructionBegin() {return {$tag:1,_0:undefined};},
    clientProgramInstalledEffectOperationControlConstructionComplete() {return {$tag:1,_0:undefined};},
    clientProgramInstalledEffectOperationControlsRetain() {return ok(plan);},
    clientProgramInstalledManagedRunRetire() {}, clientProgramNodeEffectManagedPlanCleanup() {},
    clientProgramInstalledEffectManagedRunCheck(value, p, r) {
      assert.strictEqual(this, runtime); assert.strictEqual(value, parent);
      assert.strictEqual(p, prepared); assert.strictEqual(r, request); return ok();
    },
    // The bound Core getter now owns currentness; keep the same original
    // callback fixture inside that port rather than a duplicate check call.
    clientProgramInstalledEffectManagedOperationPlan(value, p, r) {
      assert.strictEqual(this, runtime); assert.strictEqual(value, parent);
      assert.strictEqual(p, prepared); assert.strictEqual(r, request); checkCallback(); return ok(plan);
    },
  };
  const requestInput = {};
  const manager = {adoptEffectPreparation(p, input, identity, scope) {
    assert.strictEqual(this, manager); assert.strictEqual(p, prepared); assert.strictEqual(input, requestInput);
    assert.strictEqual(identity, request); assert.strictEqual(scope, plan);
    assert.strictEqual(runs.get(p).operationPlan, scope, 'retain before original completion/adoption');
    calls.push('adopt-request'); return {original, value: parent, operationPlan: plan};
  }};
  const selection = Object.freeze({prepareManagedPlan(f, i) {
    assert.strictEqual(this, selection); assert.strictEqual(f, facts); assert.strictEqual(i, inputs);
    assert(liveRuns.has(runs.get(prepared)), 'retain partial selection before callback');
    calls.push('select'); if (selected instanceof Error) throw selected; return selected;
  }});
  const options = {runs, liveRuns, runtime, manager, prepared, request, requestInput, selection, facts, inputs,
    sourceProfile, checked, assertCurrent() {if (!current) throw failure;}};
  return {options, calls, plan, parent, facts, runs, liveRuns, prepared, request, runtime,
    setCheck(fn) {checkCallback = fn;}, setSelected(value) {selected = value;},
    revoke() {current = false;}, failure};
}

test('Effect plan is retained before Request adoption and remains the same execution scope', () => {
  const f = fixture();
  assert.strictEqual(prepareInstalledEffectManagedPlanRun(f.options), f.parent);
  assert.strictEqual(prepareInstalledEffectManagedPlanRun(f.options), f.parent);
  assert.deepEqual(f.calls, ['select', 'adopt-request']);
  const run = readInstalledEffectManagedPlanRun(f.options);
  assert.strictEqual(run.operationPlan, f.plan); assert.strictEqual(run.value, f.parent);
  assert.throws(() => prepareInstalledEffectManagedPlanRun({...f.options, request: {}}),
    {code: 'ForeignInstalledEffectManagedRun'});
  assert.throws(() => prepareInstalledEffectManagedPlanRun({...f.options,
    facts: {...f.facts, definition: {}}}), {code: 'ForeignInstalledEffectManagedRun'});
});

test('Effect original callbacks cannot replace a parent, record a new failure or retire its live record', () => {
  for (const change of ['parent', 'failure', 'retired']) {
    const f = fixture(); prepareInstalledEffectManagedPlanRun(f.options);
    const failure = new Error('original-callback-failure');
    f.setCheck(() => {
      const run = f.runs.get(f.prepared);
      if (change === 'parent') run.value = {};
      if (change === 'failure') run.failure = failure;
      if (change === 'retired') f.liveRuns.delete(run);
    });
    assert.throws(() => readInstalledEffectManagedPlanRun(f.options), error =>
      change === 'failure' ? error === failure : error.code === 'ForeignInstalledEffectManagedRun');
  }
});

test('missing or failed selected Effect inventory cannot retry under a scalar quote or another original', () => {
  for (const missing of [false, true]) {
    const f = fixture(), failure = new Error('original-plan-construction');
    f.setSelected(failure);
    const options = missing ? {...f.options, selection: {}} : f.options;
    let first;
    assert.throws(() => prepareInstalledEffectManagedPlanRun(options), error => {
      first = error; return missing ? error.code === 'InstalledEffectOperationDemandUnavailable' : error === failure;
    });
    assert.throws(() => prepareInstalledEffectManagedPlanRun(options), error => error === first);
    assert.equal(f.calls.includes('quote'), false);
    assert.equal(f.calls.includes('admit'), false);
  }
});

test('Effect failed original Request adoption cannot retry through independent admission', () => {
  const f = fixture(), failure = new Error('original-begin-failed');
  f.options.manager.adoptEffectPreparation = () => {throw failure;};
  assert.throws(() => prepareInstalledEffectManagedPlanRun(f.options), error => error === failure);
  const run = f.runs.get(f.prepared);
  assert.equal(run.admission, undefined); assert.equal(run.cleanup, undefined);
  assert.throws(() => prepareInstalledEffectManagedPlanRun(f.options), error => error === failure);
  assert.deepEqual(f.calls, ['select']);
});

test('source-free Effect open consumes its original planned parent without old Host constructors', () => {
  const managedRun = {}, prepared = {}, identity = {}, owner = {}, host = {}, calls = [];
  const moon = {clientProgramInstalledEffectManagedRunCheck(parent, p, request) {
    assert.strictEqual(parent, managedRun); assert.strictEqual(p, prepared); assert.strictEqual(request, identity);
    calls.push('current'); return ok();
  }, clientProgramInstalledEffectManagedHostOpen(parent, bound, sources) {
    assert.strictEqual(parent, managedRun); assert.strictEqual(bound, owner); assert.deepEqual(sources, []);
    calls.push('same-plan-open'); return ok(host);
  }};
  assert.strictEqual(openSourceFree({moon, managedRun, facts: {prepared, identity, owner}}), host);
  assert.deepEqual(calls, ['current', 'same-plan-open']);
  assert.throws(() => openSourceFree({moon, facts: {prepared, identity, owner}}), /InstalledEffectPlanUnavailable/);
});

test('an original planned Resource read never substitutes for the provider Credential grant', async () => {
  for (const mode of ['planned-provider', 'ordinary-provider', 'local-original']) {
    const prepared = {}, preparedSource = {checkedSource: {requirementCid: 'original-requirement'}},
      acquisition = {}, access = {}, originalRead = {};
    const occurrence = {stage: 0, input: 0, task: 0};
    const originalGrant = {}, scope = {}, decision = {action: 'dispatch'};
    const beforeRead = new Error('stop-before-any-page');
    let grants = 0, closed = 0, reads = 0, transports = 0;
    const provider = mode !== 'local-original';
    const providerCapacity = {};
    const transport = Object.freeze({transferBytes: 3n, executionBytes: 2n});
    const owner = {checkedOwner: prepared, effectful: true, access, occurrence, acquisition,
      resource: 'records', originalRead: mode === 'ordinary-provider' ? undefined : originalRead,
      managedRun: mode === 'planned-provider' ? {} : undefined};
    const preparations = new WeakMap([[preparedSource, owner]]);
    const read = async options => {
      reads++;
      if (provider) {
        assert.equal(typeof options.authorizationFor, 'function');
        const authorized = await options.authorizationFor(0);
        assert.strictEqual(authorized.grant, originalGrant); assert.strictEqual(authorized.scope, scope);
        assert.equal(authorized.useId, options.rowRun.requestId + '-read-0');
      } else assert.equal(options.authorizationFor, undefined);
      throw beforeRead;
    };
    const moon = {clientProgramRowSourceColumns: () => ['id'],
      clientProgramRowSourceRequestWire: () => ok('{}'), clientProgramRowSourceBegin: () => ok(),
      clientProgramRowSourceIsListing: () => false};
    const site = {connection: 'original-connection', issueReadGrant(options) {
      assert.equal(options.operation, 'original-read'); assert.strictEqual(options.decision, decision);
      assert.equal(options.resource, 'records'); grants++;
      return {grant: originalGrant, scope};
    }};
    const {open} = createInstalledRowSourceAcquisition({preparations, originalReader: provider ? {capacity: providerCapacity, prepare() {}, receiver: {}} : undefined,
      captureCapacity: () => ({}), currentRead: async () => decision, site, moon,
      cid: () => 'original-binding', preparingSourceReads: new Set(),
      resourceTransport(resource) {assert.equal(resource, owner.resource); transports++; return transport;},
      limits: {maxPages: 1, maxPageBytes: 1, maxPageRows: 1, maxCaptureRows: 1},
      startInstalledRowRun(original) {
        assert.strictEqual(original.acquisition, acquisition);
        assert.deepEqual(original.capacity, provider ? {...transport, provider: providerCapacity} : transport);
        assert.strictEqual(original.capacity.provider, provider ? providerCapacity : undefined);
        return {run: {}, readProvider: ({options}) => read(options),
          closeAfterFailure(actual) {assert.equal(actual.started, true); closed++;}};
      },
      operationBindings: new Map([['records', 'original-read']]), readPages: read, grantBeforeBegin: false,
      text: value => typeof value === 'string' && value.length > 0});
    await assert.rejects(open({preparedEffect: prepared, preparedSource, sourceAccess: access,
      occurrence, ledger: {}}), error => error.cause === beforeRead && error.outcome === 'stopped');
    assert.equal(grants, provider ? 1 : 0); assert.equal(reads, 1); assert.equal(closed, 1);
    assert.equal(transports, 1);
  }
});


// Execute the original recovered Row Effect and its actual physical-route
// guard/retirement. Credential/Core/provider ports are explicit, never a new
// Common Plan, Resource grant or ordinary Saved acceptance.

function recoveredPhysicalFixture({managed = true, pending = false, failPrepare = false, prepareFailure, reenter, closeDuringRetain = false, storedResponse} = {}) {
  const prepared = {}, request = {}, value = {}, operationPlan = {}, preview = {}, computation = {}, storedResults = {},
    definition = {identity: 'original-definition'}, compilation = {}, allowed = {}, invocation = {}, invocationOriginal = {}, requestScope = {};
  const events = [], child = {}, originalCurrent = {}, current = {}, entry = {request: {}}, member = {memberIndex: 0};
  const keyWire = '"original-row"', keys = Object.freeze([Object.freeze([Object.freeze({correlationWire: keyWire})])]);
  const body = {invocation_cid: 'original-invocation', run_identity_cid: 'original-run',
    authoring_context: {authoring_context_cid: 'original-authoring'}, effects: [{capability_evidence_cid: 'original-capability', changes: [{target_row_identity: 'original-row'}]}]};
  const owner = {managedPlanRecipe: {credentialOperations: [{}],
    captureConstruction: {operationIndex: 0}, recoveryConstruction: {operationIndex: 1},
    memberOperations: [{operation: 'capture'}, {operation: 'recovery-input'}]}, owned: {}};
  const run = {prepared, request, value, operationPlan, definitionOriginal: {definition, compilation, allowed}, closed: false, controlConstruction: (receiver, method, args) => Reflect.apply(method, receiver, args)};
  const previewWire = JSON.stringify(body), token = {}, protocol = {retains: 0, constructions: 0, keys: 0, retired: false};
  let constructing = false;
  run.controlConstruction.parsePreview = (wire, retain) => {
    assert.equal(wire, previewWire); assert.equal(retain, true); return body;
  };
  run.controlConstruction.retainRecoveredInputs = (control, allowed, originalDefinition, originalInvocation, originalPreview) => {
    assert.strictEqual(originalDefinition, definition);
    assert.strictEqual(allowed, run.definitionOriginal.allowed);
    assert.strictEqual(originalInvocation, invocation);
    assert.strictEqual(originalPreview, preview);
    assert.equal(protocol.retains, 0, 'inventory precedes recovered request retention');
  };
  let supplied, retained, stage, routeOptions, allowClose = !pending;
  const journalRecovery = {
    prepare(_original, originalKeys) {
      assert.strictEqual(originalKeys, keys);
      events.push('read claims');
      return {members: [{claims: []}], has_saved_dispatches: storedResponse !== undefined};
    },
    dispatch() {return () => assert.fail('No dispatch starts in this fixture');},
    async recover(_original, _authorize, _recorded, project) {
      events.push('stored-await'); await storedResponse;
      await project(0, 0, {useCid: 'original use', statusCode: 200, body: new Uint8Array()});
      events.push('settle');
    },
  };
  const moon = {clientRequestRelation: (left, right) => left === right ? 1 : 2,
    clientProgramInstalledEffectManagedPlanShape(selected) {
      assert.strictEqual(this, moon); assert.strictEqual(selected, operationPlan);
      return runtimeTupleFromFields({0: 1, 1: 1, 2: 1});
    },
    strategyPublicationContractIdentity: original => original.identity,
    clientProgramInstalledEffectManagedOperationPlan(parent, p, identity) {
      assert.strictEqual(this, moon); assert.strictEqual(parent, value);
      assert.strictEqual(p, prepared); assert.strictEqual(identity, request); return ok(operationPlan);
    },
    clientProgramInstalledEffectRecoveredPreviewKeys(parent, p, identity, plan,
      originalAllowed, originalDefinition, originalInvocation, admitted, scope, ...limits) {
      assert.strictEqual(this, moon); assert.strictEqual(parent, value); assert.strictEqual(p, prepared);
      assert.strictEqual(identity, request); assert.strictEqual(plan, operationPlan);
      assert.strictEqual(originalAllowed, allowed); assert.strictEqual(originalDefinition, definition);
      assert.strictEqual(originalInvocation, invocationOriginal); assert.strictEqual(admitted, originalCurrent);
      assert.strictEqual(scope, requestScope); assert.deepEqual(limits, [1, 1, 1, 4096, 64, 8]);
      assert.equal(protocol.keys++, 0, 'the same original funds recovered keys once before reading its Journal claims');
      assert.equal(protocol.retains, 0); assert.equal(retained, undefined);
      assert.equal(keys[0][0].correlationWire, JSON.stringify(body.effects[0].changes[0].target_row_identity));
      return ok(keys);
    },
    clientProgramInstalledEffectOperationConstructionRetain(parent, p, identity, plan, index, perRow, slot, row, operation) {
      assert.strictEqual(this, moon); assert.strictEqual(parent, value); assert.strictEqual(p, prepared);
      assert.strictEqual(identity, request); assert.strictEqual(plan, operationPlan);
      assert.deepEqual([index, perRow, slot, row, operation], [0, false, 1, 0, 'recovery-input']);
      assert.equal(protocol.retains++, 0, 'the original recovery constructor is retained once'); return ok(token);
    },
    clientProgramInstalledEffectOperationConstructionBegin(original) {
      assert.strictEqual(this, moon); assert.strictEqual(original, token);
      assert.equal(constructing, false); assert.equal(protocol.retired, false);
      constructing = true; return ok();
    },
    clientProgramInstalledEffectOperationConstructionComplete(original) {
      assert.strictEqual(this, moon); assert.strictEqual(original, token); assert(constructing);
      assert.equal(protocol.constructions, 1); constructing = false; return ok();
    },
    clientProgramInstalledEffectOperationRetire(original, acknowledgement) {
      assert.strictEqual(this, moon); assert.strictEqual(original, token); assert.equal(acknowledgement, true);
      assert.equal(run.recoveredRequestInput.borrowers, 0);
      assert.equal(run.recoveredRequestInput.result, undefined, 'body aliases retire before constructor backing');
      protocol.retired = true; return ok(true);
    }};
  run.runtime = moon; run.readPlan = moon.clientProgramInstalledEffectManagedOperationPlan;
  const fail = code => {throw Object.assign(new Error(code), {code});};
  const ownerOf = original => {assert.strictEqual(original, member); return owner;};
  const recipeOf = original => ownerOf(original).managedPlanRecipe;
  const realRoute = createInstalledRowEffectPhysicalRoute({ownerOf, recipeOf, fail});
  const control = {effectComputationPreviewWire: () => previewWire,
    effectComputationPreviewLedgerIdentity: () => originalCurrent,
    effectComputationPreviewSemanticCid: () => 'original-preview'};
  // Execute the real Common wrapper with explicit native ports. The fixture's
  // key DATA tests forwarding, not Common admission or physical authority.
  const unavailable = () => assert.fail('No independent Preview issuance or evidence lookup');
  const {effectPreviewControls} = createEffectPreviewControls(moon, {
    computationPreviewTokens: new WeakMap([[preview, originalCurrent]]),
    computationPreviewWires: new WeakMap(), issuanceLimits: unavailable,
    evidenceToken: unavailable, inspectEvidence: unavailable, inspectSourceAdvance: unavailable,
    token(original) {assert.strictEqual(original, invocation); return invocationOriginal;},
  });
  control.recoverInstalledEffectPreviewKeys = effectPreviewControls.recoverInstalledEffectPreviewKeys;
  const limits = {preview: {}, key: {maxBytes: 4096, maxNodes: 64, maxDepth: 8}, maxRows: 1, maxWork: 1, maxFrontierWork: 1};
  const runLimits = createInstalledRowEffectRunLimits({limits, moon,
    readManagedShape: moon.clientProgramInstalledEffectManagedPlanShape, owners: [owner], fail});
  const ports = {moon, localContractLimits: {}, singular: undefined, ROUTING_VERSION: 'original-version',
    text: value => typeof value === 'string' && value.length > 0, selectionChanged: () => assert.fail('No target selection'),
    recoveredMembers: () => [member], ownerOf, bindRunResources() {}, selectionFence: () => () => {},
    memberDispatch: () => 'original-dispatch', limits, runLimits,
    effect: {recoveredPreviewKeys(admitted, scope) {
      assert.equal(managed, false); assert.strictEqual(admitted, originalCurrent); assert.strictEqual(scope, requestScope); return keys;
    }, admitPreviewIdentity(wire, runIdentity, authoring, scope, recoveredKeys) {
      assert.equal(wire, previewWire); assert.equal(runIdentity, body.run_identity_cid);
      assert.equal(authoring, body.authoring_context.authoring_context_cid);
      assert.strictEqual(scope, requestScope); assert.strictEqual(recoveredKeys, keys);
      return {};
    }},
    admitCapability: () => ({identity: 'original-capability'}), orderedSourceIndexes: () => [0],
    physicalRoute(options) {routeOptions = options; return realRoute(options);},
    owners: [owner], scopes: () => [{}], fail,
    prepareCredentialOperation(options) {
      supplied = options; events.push('operation');
      assert.strictEqual(options.managedEffect, run);
      assert.equal(options.phase, 'write'); assert.equal(options.rowIndex, 0);
      assert.strictEqual(options.member, member);
      let retired = false;
      const original = {async prepare() {events.push('prepare'); if (failPrepare) throw prepareFailure; return child;},
        async release() {
          events.push('release'); if (reenter) await reenter(retained);
          if (!allowClose || !options.retireRequestAliases()) return false;
          retired = true; return true;
        }, retry() {return this.release();}, status: () => ({pending: !retired})};
      return prepareInstalledRowCaptureChild({children: options.requestChildren,
        create: () => original, assertCurrent: () => {}, signal: undefined});
    }};
  const originalEntries = Object.freeze({entries: Object.freeze([Object.freeze([entry])]),
    currents: Object.freeze([current])});
  const entryPorts = {moon, recipeOf, ownerOf, fail, prepareInstalledEffectRequestChild,
    sameValue: (left, right) => left === right,
    recoveredEntries(facts) {
      assert.equal(facts.previewWire, previewWire);
      assert.strictEqual(facts.members[0], member);
      if (managed) {assert.strictEqual(facts.body, body); assert(constructing);}
      assert.equal(protocol.constructions++, 0, 'no duplicate recovery body construction');
      return originalEntries;
    },
    validateRecoveredEntries(facts, entries) {
      assert.strictEqual(facts.body, body); assert.strictEqual(entries, originalEntries.entries);
    }};
  ports.prepareRecoveredEntries = createInstalledRowEffectRecoveryBacking(entryPorts);
  const prepare = createInstalledRowEffectRecovery(ports);
  const facts = {moon, journalRecovery, control, store: {}, recovered: {prepared, runDefinition: definition, requestIdentity: request, requestScope,
    computation: {computation, preview, storedResults, invocation}}, continuation: {version: 'original-version',
    program_id: 'original-program', stage_id: 'original-stage', members: [{dispatch_request_cid: 'original-dispatch'}]},
    managedEffect: managed ? run : undefined, retainRecoveryOwner(value) {retained = value; if (closeDuringRetain) void value.cleanup();}};
  return {facts, run, child, events, entry, current, protocol, get owner() {return retained;},
    get options() {return supplied;}, get closed() {return retained?.cleanupPending() === false;},
    begin() {stage = prepare(facts); return stage;},
    operate() {return routeOptions.physicalOperations({member, rowIndex: 0, phase: 'write', operation: 'original-write', assertCurrent() {}});},
    allowClose() {allowClose = true;}, stage: () => stage};
}

test('recovered Effect physical route retains the same original operation child under its existing cleanup owner', async () => {
  const f = recoveredPhysicalFixture(); f.begin();
  assert.equal(f.run.recoveredRequestInput.borrowers, 1);
  assert.strictEqual(await f.operate(), f.child);
  assert.equal(f.owner.cleanupPending(), true);
  assert.equal(f.closed, false);
  assert.equal(await f.owner.cleanup(), true);
  assert.equal(f.closed, true);
  assert.equal(f.run.recoveredRequestInput.borrowers, 0);
  assert.equal(f.protocol.retains, 1); assert.equal(f.protocol.constructions, 1);
  assert.equal(f.protocol.retired, false, 'stage cleanup keeps the same hot request backing');
  assert.equal(f.run.recoveredRequestInput.retire(), true);
  assert.equal(f.protocol.retired, true);
  assert.deepEqual(f.events, ['read claims', 'operation', 'prepare', 'release']);
});


test('recovered Effect pending child keeps its owner and original retry until actual retirement', async () => {
  const f = recoveredPhysicalFixture({pending: true}); f.begin(); await f.operate();
  assert.equal(await f.owner.cleanup(), false); assert.equal(f.owner.cleanupPending(), true);
  assert.equal(f.closed, false);
  f.allowClose(); assert.equal(await f.stage().dispose(), true);
  assert.equal(f.owner.cleanupPending(), false);
  assert.deepEqual(f.events, ['read claims', 'operation', 'prepare', 'release', 'release']);
  const eventCount = f.events.length;
  assert.equal(await f.owner.cleanup(), true);
  assert.equal(f.events.length, eventCount);
  await assert.rejects(async () => f.operate(), {code: 'InstalledRowEffectRouteRetired'});
});

test('recovered Effect cleanup observes reentry as pending instead of deadlocking or closing its parent early', async () => {
  const observations = [];
  const f = recoveredPhysicalFixture({reenter: async owner => observations.push(await owner.cleanup())});
  f.begin(); await f.operate();
  assert.equal(await f.owner.cleanup(), true); assert.deepEqual(observations, [false]);
  assert.deepEqual(f.events, ['read claims', 'operation', 'prepare', 'release']);
});

test('recovered Effect failed child preparation preserves undefined and retains its original cleanup', async () => {
  const f = recoveredPhysicalFixture({failPrepare: true, prepareFailure: undefined, pending: true}); f.begin();
  let thrown = false;
  try {await f.operate();} catch (error) {thrown = true; assert.strictEqual(error, undefined);}
  assert.equal(thrown, true); assert.equal(f.options.requestChildren.length, 2,
    'the same cleanup bag retains one input borrow and the failed physical child');
  assert.equal(await f.owner.cleanup(), false); assert.equal(f.closed, false);
  f.allowClose(); assert.equal(await f.owner.cleanup(), true);
  assert.equal(f.events.filter(event => event === 'operation').length, 1);
});

test('recovered Effect refuses missing or foreign managed originals without a legacy physical substitute', async () => {
  const missing = recoveredPhysicalFixture({managed: false});
  assert.throws(() => missing.begin(), {code: 'InstalledEffectPhysicalPlanUnavailable'});
  assert.equal(missing.events.includes('operation'), false);
  assert.equal(await missing.owner.cleanup(), true);
  const foreign = recoveredPhysicalFixture(); foreign.run.request = {};
  assert.throws(() => foreign.begin(), {code: 'ForeignInstalledEffectManagedRun'});
  assert.deepEqual(foreign.events, []);
});

test('recovered Effect retains its Owner before a reentrant constructor cleanup and remains closeable', async () => {
  const f = recoveredPhysicalFixture({closeDuringRetain: true});
  assert.throws(() => f.begin(), {code: 'InstalledRowEffectRouteRetired'});
  assert.equal(f.closed, false); assert.equal(f.owner.cleanupPending(), true);
  assert.equal(await f.owner.cleanup(), true);
  assert.deepEqual(f.events, ['read claims']);
});

test('recovered Effect stored-response projection keeps its owner until the same await settles', async () => {
  let finish;
  const gate = new Promise(resolve => {finish = resolve;}), f = recoveredPhysicalFixture({storedResponse: gate});
  const stage = f.begin(), work = stage.apply.reconcileStoredResponses({members: [{claims: [{}]}], preview: {}});
  assert.equal(f.events.includes('stored-await'), true);
  assert.equal(await f.owner.cleanup(), false); assert.equal(f.closed, false);
  finish(); await assert.rejects(work, {code: 'InstalledRowEffectRouteRetired'});
  assert.equal(f.events.includes('settle'), false);
  assert.equal(await f.owner.cleanup(), true); assert.equal(f.closed, true);
});


test('recovered Effect binds its existing managed Plan to the same saved Definition before reading Journal claims', async () => {
  for (const original of [undefined, {identity: 'foreign-definition'}]) {
    const f = recoveredPhysicalFixture(); f.run.definitionOriginal = {definition: original};
    assert.throws(() => f.begin(), {code: 'ForeignInstalledEffectManagedRun'});
    assert.deepEqual(f.events, []);
  }
  const f = recoveredPhysicalFixture(); f.begin();
  assert.equal(await f.owner.cleanup(), true);
  assert.deepEqual(f.events, ['read claims']);
});


function installedOriginalCompilerFixture({available = true, refusal} = {}) {
  const prepared = {}, compilation = {}, allowed = {}, identity = {}, definition = {};
  const materials = {}, original = {materialsWire: 'original-materials', installations: []};
  const runDefinition = {identity: 'original-definition', wire: 'original-run-wire'};
  const selectionCid = 'original-selection', originalSelection = {}, foreignPrepared = {};
  const evidence = {
    prepared: 'saved-prepared',
    authorization: 'saved-authorization',
    updateTargetRunOriginal: original,
  };
  const calls = [], counts = {current: 0};
  const unexpectedProjection = () => assert.fail('Retained Prepared materials must not be encoded again');
  const moon = {
    clientProgramAdmitEffectRunMaterials(wire, run, ...args) {
      assert.deepEqual([wire, run], [original.materialsWire, runDefinition.identity]);
      assert.strictEqual(args.at(-1), identity);
      calls.push('wire-only');
      return ok(materials);
    },
    clientProgramEffectRunMaterialsPrepared(value) {assert.strictEqual(value, materials); return prepared;},
    clientProgramEffectRunMaterialsCompilation(value) {assert.strictEqual(value, materials); return compilation;},
    clientProgramEffectRunMaterialsAllowed(value) {assert.strictEqual(value, materials); return allowed;},
    clientProgramEffectRunMaterialsDefinition(value) {assert.strictEqual(value, materials); return definition;},
    clientProgramEffectRunMaterialsTargetSelections(value) {assert.strictEqual(value, materials); return ok([]);},
    clientProgramEffectTargetSelectionOriginal: () => [originalSelection],
    clientProgramEffectTargetSelectionMatchesPrepared(value, owner) {
      return value === originalSelection && (owner === prepared || owner === foreignPrepared);
    },
    clientProgramEffectTargetSelectionWire: () => '[]',
    clientProgramEffectTargetSelectionCid: () => selectionCid,
    clientProgramEffectTargetSelectionMatchesRun(value, owner, run) {
      return value === originalSelection && owner === prepared && run === definition;
    },
    clientProgramEffectTargetRunSelectionCid(wire) {
      assert.equal(wire, runDefinition.wire);
      return ok([selectionCid]);
    },
    clientProgramEffectTargetRunOriginalShape(wire, sameEvidence) {
      assert.deepEqual(JSON.parse(wire), original);
      if (sameEvidence.length !== 0) assert.deepEqual(sameEvidence, [evidence.prepared, evidence.authorization]);
      return true;
    },
    clientProgramEffectTargetInstallationsShape(wire) {
      assert.deepEqual(JSON.parse(wire), original.installations);
      return true;
    },
    clientProgramEffectTargetSelectionCurrentData(value, owner, installations, observations) {
      assert.strictEqual(value, originalSelection);
      assert.strictEqual(owner, prepared);
      assert.deepEqual(installations, []);
      assert.deepEqual(JSON.parse(observations), []);
      counts.current++;
      return true;
    },
    clientProgramEffectTargetInstallationsDataEqual(observed, saved) {
      assert.deepEqual([observed, saved], [[], []]);
      return true;
    },
    clientProgramEffectCompilationCompiledPlanWire: unexpectedProjection,
    clientProgramIssueEffectPreparedOriginal: unexpectedProjection,
  };
  if (available) moon.clientProgramAdmitEffectRunMaterialsWithCompilation = function(wire, run, actualCompilation, request, ...features) {
    assert.strictEqual(this, moon);
    assert.strictEqual(actualCompilation, compilation);
    assert.strictEqual(request, identity);
    assert.equal(wire, original.materialsWire);
    assert.equal(run, runDefinition.identity);
    assert.deepEqual(features, [false, true, true, true, true, false, false]);
    calls.push('same-original');
    if (refusal !== undefined) throw refusal;
    return ok(materials);
  };
  const install = ({issueMaterials, admitMaterials} = {}) =>
    installUpdateTargetOriginals({moon, control: {admit: unexpectedProjection},
      limits: localContractLimits, issueMaterials, admitMaterials});
  const owner = install();
  const validate = (actualPrepared = prepared) =>
    owner.validateRun({prepared: actualPrepared, compilation, evidence, runDefinition, identity});
  return {owner, install, moon, prepared, compilation, allowed, definition, identity, runDefinition,
    materials, materialsWire: original.materialsWire,
    selectionCid, calls, counts, foreignPrepared, validate};
}

test('installed original Run validation binds its same compiler once and never rechecks through the wire-only codec', () => {
  const f = installedOriginalCompilerFixture();
  f.moon.clientProgramAdmitEffectRunMaterialsWithCompilation = () => assert.fail('No changed implementation lookup');
  f.moon.clientProgramAdmitEffectRunMaterials = () => assert.fail('No duplicate check or compiler');
  const validated = f.validate();
  assert.equal(originalUpdateTargetSelectionsCid(validated.updateTargetSelections, f.moon), f.selectionCid);
  assert.deepEqual(f.calls, ['same-original']);
});

test('installed original Run validation refuses a missing typed binding and preserves refusal without compiler fallback', () => {
  const missing = installedOriginalCompilerFixture({available: false});
  assert.throws(missing.validate, {code: 'InstalledEffectOriginalSelectionChanged'});
  assert.deepEqual(missing.calls, []);
  const refusal = new Error('OriginalBoundMaterialsRefused'), f = installedOriginalCompilerFixture({refusal});
  assert.throws(f.validate, error => error === refusal);
  assert.deepEqual(f.calls, ['same-original']);
});

test('independent wire-only material restoration remains on its existing declared codec', () => {
  const f = installedOriginalCompilerFixture({available: false});
  const restored = f.owner.restoreEffectMaterials('original-materials', f.runDefinition, f.identity);
  assert.strictEqual(restored.prepared, f.prepared);
  assert.strictEqual(restored.compilation, f.compilation);
  assert.deepEqual(f.calls, ['wire-only']);
});

// Core already admitted the complete wire against this original compiler.
// The caller must preserve the exact returned pair without encoding it twice.
test('bound original Effect validation does not re-encode its Prepared materials', () => {
  const f = installedOriginalCompilerFixture();
  const validated = f.validate();
  assert(updateTargetSelectionMatchesRun(validated.updateTargetSelections, f.prepared, f.definition));
  assert.deepEqual(f.calls, ['same-original']);
  assert.equal(f.counts.current, 1, 'one original selection/current binding at the same boundary');
  validated.assertUpdateSelectionCurrent();
  assert.equal(f.counts.current, 2);
  assert.deepEqual(f.calls, ['same-original']);
});

test('bound original Effect validation rejects a foreign Prepared despite equal selection DATA', () => {
  const f = installedOriginalCompilerFixture();
  assert.throws(() => f.validate(f.foreignPrepared), {code: 'InstalledEffectOriginalSelectionChanged'});
  assert.equal(f.counts.current, 1);
});

test('retained Plan lookup keeps partial failure and fences original retirement without a new selection', async () => {
  const runtime = await import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const digest = value => `sha256:${createHash('sha256').update(canonicalValueJson(value)).digest('hex')}`;
  const bounds = [65536, 8192, 64];
  const definition = checkedRuntime(runtime.strategyPublicationAdmit(
    retainedRunDefinition.name, retainedRunDefinition.wire, ...bounds));
  const intent = runtime.clientSubmittedIntent(JSON.stringify({
    kind: 'aql', input: {format: 'sql', text: 'SELECT 1'}, parameters: null,
  }), ...bounds);
  assert.ok(intent);
  const authority = digest('authority'), program = digest('program'), parameters = digest('parameters');
  const requestId = 'retained-effect-plan', input = runtime.clientSubmittedIntentCid(intent);
  const request = runtime.clientRequestAdmitRecord(authority, requestId, program, parameters, input,
    digest({version: 'actql-logical-request/0.1', authority_scope_cid: authority, caller_request_id: requestId}),
    digest({version: 'actql-logical-request-intent/0.1', caller_input_intent_cid: input,
      parameter_values_cid: parameters, program_definition_cid: program}));
  assert.ok(request);

  // The restoration runs against checked request and Run Definition handles.
  // Supply the journal material and physical operations directly to that owner.
  const materialCid = digest('retained-material'), prepared = {};
  const original = {request, definition, intent,
    materials: {materials_cid: materialCid, submission_reference: 'original-reference'}};
  const run = {preparationKind: 'effect-plan', runtime, request, prepared,
    definitionOriginal: {definition, allowed: {}, compilation: {}}, closed: false};
  const live = new Set([run]);
  let retireDuringRead = false, reads = 0, materialReads = 0, newSelections = 0;
  const unexpectedSelection = () => { newSelections++; assert.fail('must not prepare a new selection'); };
  const ports = {
    runtime, live_runs: () => live.values(),
    describe_definition(actual) { assert.strictEqual(actual, definition); return retainedRunDefinition; },
    check_live(actual) {
      assert.strictEqual(actual, run);
      reads++;
      if (retireDuringRead) { run.closed = true; live.delete(run); }
      return run;
    },
    has_live: actual => live.has(actual),
    read_live_material(actual) {
      assert.strictEqual(actual, prepared);
      materialReads++;
      return {cid: materialCid, materials: original.materials};
    },
    assert_current() {}, assert_not_aborted() {}, query_time_required: () => false,
    acquisition_count: () => 1,
    compiler_available: true, retain_input: unexpectedSelection, prepare: unexpectedSelection,
  };
  const restore = () => runtime.clientRestoreNodeApprovedEffect(original, 'approved', false, undefined, undefined, ports);
  assert.strictEqual((await restore()).managed, run);
  assert.equal(reads, 1);
  assert.equal(materialReads, 1);

  for (const retainedFailure of [undefined, new Error('partial preparation failure')]) {
    run.failure = retainedFailure;
    await restore().then(() => assert.fail('the original failure was lost'),
      cause => assert.strictEqual(cause, retainedFailure));
  }
  assert.equal(reads, 1);
  delete run.failure;
  retireDuringRead = true;
  await assert.rejects(restore, {code: 'ForeignInstalledEffectManagedRun'});
  assert.equal(reads, 2);
  assert.equal(materialReads, 1);
  assert.equal(newSelections, 0);
});

test('Local signing original uses the same restored parent and keeps its borrow through consumption', async () => {
  const managed = {}, original = {}, materials = {}, requestIdentity = {}, invocation = {}, preview = {};
  const runDefinition = {wire: 'original-definition'}, retained = {runDefinition, revision: 2, cancellationRequested: false};
  const recovered = {materials, requestIdentity, originalSubmittedIntent: {referenceWire: 'original-reference', assertCurrent() {}},
    computation: {preview, invocation}, assertUpdateSelectionCurrent() {}};
  const calls = [], recoveries = new Set(); let consuming = false, stale;
  const ports = {namespaceId: 'namespace', authorityScopeCid: 'authority', moon: {}, control: {
    effectComputationPreviewSemanticCid: value => {assert.strictEqual(value, preview); return 'preview-cid';}},
    journal: {lookupRunDefinition: () => retained},
    restoreEffectManagedPreparation: async () => {calls.push('same-parent'); return {managedEffect: managed, original};},
    recoverEffectCapture(ref, signal, parent, retain, binding, signing) {
      assert.strictEqual(parent, managed); assert.strictEqual(binding, original); assert.equal(signing, true);
      calls.push('capture'); return recovered;
    },
    localSigningRecoveries: recoveries, assertCurrent() {},
    clientOperationError: code => Object.assign(new Error(code), {code}),
    async releaseLocalSigningRecovery(value) {assert.strictEqual(value, recovered); assert.equal(consuming, false); calls.push('release-original'); recoveries.delete(value);}};
  const loadRunOriginal = createLocalSigningOriginalReader(ports);
  const result = await loadRunOriginal({runDefinitionCid: 'original-run', requiredArtifact: {cid: 'preview-cid'}}, undefined, async frame => {
    assert(recoveries.has(recovered)); assert.strictEqual(frame.materials, materials); assert.strictEqual(frame.requestIdentity, requestIdentity);
    assert.strictEqual(frame.invocation, invocation); stale = frame.assertCurrent; frame.assertCurrent();
    consuming = true; await Promise.resolve(); assert(recoveries.has(recovered)); consuming = false; calls.push('consume'); return 'signed';
  });
  assert.equal(result, 'signed'); assert.deepEqual(calls, ['same-parent', 'capture', 'consume', 'release-original']);
  assert.equal(recoveries.size, 0); assert.throws(stale, {code: 'LocalSigningOriginalConflict'});
});




function freshModelEffectResumeFixture(options = {}) {
  const savedOriginal = Object.freeze({preparedWire: 'saved-prepared-wire'});
  const snapshot = Object.freeze({requestId: 'original-request', updateTargetPreparedOriginal: savedOriginal});
  const prepared = {}, identity = {}, intent = {}, facts = {}, freshOriginal = {};
  const ref = {runDefinitionCid: 'original-definition', namespaceId: 'original-scope',
    authorityScopeCid: 'original-authority'};
  const accepted = {ref}, calls = [];
  const moon = {}, inferSelections = new Map();
  if (options.modelBinding !== undefined) {
    const occurrence = {}, taskCid = 'same-original-task';
    const {providerBindingCid, preflightFailure} = options.modelBinding;
    accepted.runAdmissionEvidence = {modelOriginalRunWire: 'saved-model-original',
      modelPlanBindings: {bindings: [{task: 0, stage: 1, step: 2, taskCid, providerBindingCid: 'saved-provider'}]}};
    inferSelections.set(prepared, {occurrence, providerBinding: {identity: providerBindingCid},
      currentProvider() {calls.push('model-provider-current');return true;},
      structuredPreflightRefusal: preflightFailure,
      assertTrustedRuntime() {calls.push('model-preflight');}});
    moon.clientProgramInferOccurrenceCoordinates = original => {
      assert.strictEqual(original, occurrence);
      return runtimeTupleFromFields({0: 0, 1: 1, 2: 2});
    };
    moon.clientProgramInferOccurrenceModelTaskCid = original => {
      assert.strictEqual(original, occurrence);return taskCid;
    };
  }
  const current = {requestId: snapshot.requestId, requestIdentity: identity, ref,
    runDefinition: {}, runAdmissionEvidence: {updateTargetRunOriginal: {materialsWire: 'complete-saved-material'}}};
  const prepareSubmit = async submission => {
    assert.equal(submission.updateTargetPreparedOriginal.preparedWire, savedOriginal.preparedWire);
    submission.preparedProgram = prepared; calls.push('fresh-prepare'); return prepared;
  };
  prepareSubmit.assertSubmittedIntent = (value, original) => {
    assert.strictEqual(value, prepared); assert.strictEqual(original, intent); calls.push('same-intent');
  };
  const effectRun = {capturePreparedOriginal(value, oldProjection) {
    assert.strictEqual(value, prepared);
    if (oldProjection !== undefined) throw Object.assign(new Error('InstalledEffectOriginalSelectionChanged'),
      {code: 'InstalledEffectOriginalSelectionChanged'});
    calls.push('fresh-funded-capture'); return freshOriginal;
  }, async restoreComputation(value) {
    assert.strictEqual(value, accepted); calls.push('full-original-material-current');
    if (Object.hasOwn(options, 'failure')) throw options.failure;
    return facts;
  }};
  const resume = () => runWithRestoredModelInput(async retainInput => {
    const request = {...snapshot};
    await prepareRestoredModelEffectRequest(request,
      {intent, assertCurrent() {calls.push('intent-current');}},
      current.runAdmissionEvidence.updateTargetRunOriginal.materialsWire, {
        retain(submission, original, wire) {
          assert.strictEqual(submission.updateTargetPreparedOriginal, savedOriginal);
          assert.strictEqual(original, intent);assert.equal(wire, 'complete-saved-material');
          calls.push('fund-original-input');return {finish: outcome => calls.push('finish-' + outcome)};
        },
        retainInput, prepare: prepareSubmit, assertIntent: prepareSubmit.assertSubmittedIntent,
        attach(submission, value) {
          assert.strictEqual(value, prepared);assert.strictEqual(submission.preparedProgram, prepared);
          calls.push('adopt', 'attach');
        },
      });
    assertRestoredModelRunSelection(moon, ref,
      options.wrongRun ? {ref: {runDefinitionCid: 'foreign-definition'}} : accepted,
      () => inferSelections.get(request.preparedProgram));
    assert.strictEqual(effectRun.capturePreparedOriginal(request.preparedProgram,
      request.updateTargetPreparedOriginal), freshOriginal);
    calls.push('same-run-admission');
    assert.strictEqual(await effectRun.restoreComputation(accepted), facts);
    calls.push('execute-original');
    return {status: 'waiting_checkpoint'};
  });
  return {resume, calls, snapshot, savedOriginal, ref};
}

test('cold Model Effect resume captures its fresh funded pair while retaining the complete saved original', async () => {
  const f = freshModelEffectResumeFixture();
  assert.deepEqual(await f.resume(), {status: 'waiting_checkpoint'});
  assert.strictEqual(f.snapshot.updateTargetPreparedOriginal, f.savedOriginal);
  assert.equal(f.calls.filter(value => value === 'fresh-funded-capture').length, 1);
  assert(f.calls.indexOf('same-intent') < f.calls.indexOf('fresh-funded-capture'));
  assert(f.calls.indexOf('full-original-material-current') < f.calls.indexOf('execute-original'));
  assert.equal(f.calls.at(-1), 'finish-returned');
});

test('cold Model Effect resume keeps full material refusal primary and cleans the same fresh input', async () => {
  for (const failure of [new Error('OriginalFullMaterialMismatch'), undefined]) {
    const f = freshModelEffectResumeFixture({failure}); let rejected = false;
    try {await f.resume();} catch (cause) {rejected = true; assert.strictEqual(cause, failure);}
    assert(rejected); assert(!f.calls.includes('execute-original'));
    assert.equal(f.calls.at(-1), 'finish-failed');
    assert.strictEqual(f.snapshot.updateTargetPreparedOriginal, f.savedOriginal);
  }
});

test('cold Model Effect resume refuses a different original Run before capture or execution', async () => {
  const f = freshModelEffectResumeFixture({wrongRun: true});
  await assert.rejects(f.resume(), {message: 'ModelResumeRunDefinitionMismatch'});
  assert(!f.calls.includes('fresh-funded-capture')); assert(!f.calls.includes('execute-original'));
  assert.equal(f.calls.at(-1), 'finish-failed');
  assert.strictEqual(f.snapshot.updateTargetPreparedOriginal, f.savedOriginal);
});

test('cold Model Effect checks the original provider before preflight, capture or execution', async () => {
  const preflightFailure = new Error('OriginalModelPreflightRefusal');
  const changed = freshModelEffectResumeFixture({modelBinding: {providerBindingCid: 'different-provider', preflightFailure}});
  await assert.rejects(changed.resume(), error =>
    error.code === 'ClientModelProviderSelectionChanged' &&
    originalModelPlanReplayRefusal(error, changed.ref) === 'model_provider_selection');
  assert(changed.calls.includes('model-provider-current'));
  assert(!changed.calls.includes('model-preflight'));
  assert(!changed.calls.includes('fresh-funded-capture'));
  assert(!changed.calls.includes('execute-original'));
  assert.equal(changed.calls.at(-1), 'finish-failed');

  const matching = freshModelEffectResumeFixture({modelBinding: {providerBindingCid: 'saved-provider', preflightFailure}});
  await assert.rejects(matching.resume(), error => error === preflightFailure);
  assert(matching.calls.indexOf('model-provider-current') < matching.calls.indexOf('model-preflight'));
  assert(!matching.calls.includes('fresh-funded-capture'));
  assert(!matching.calls.includes('execute-original'));
  assert.equal(matching.calls.at(-1), 'finish-failed');
});

test('target material inverse is admitted once before the original Request is adopted', () => {
  const f = installedOriginalCompilerFixture(), events = [];
  const {prepared, allowed, definition, identity, compilation, runDefinition, materialsWire} = f;
  let reservedInstallations;
  const owner = f.install({
    issueMaterials(facts) {
      assert.strictEqual(facts.prepared, prepared);
      assert.strictEqual(facts.allowed, allowed);
      assert.strictEqual(facts.definition, definition);
      assert.strictEqual(facts.identity, identity);
      events.push('issue');
      return materialsWire;
    },
    admitMaterials(facts) {
      assert.equal(facts.wire, materialsWire);
      assert.equal(facts.runDefinitionCid, runDefinition.identity);
      assert.strictEqual(facts.identity, identity);
      assert.strictEqual(facts.compilation, compilation);
      assert.strictEqual(facts.prepared, prepared);
      events.push('inverse');
      return f.materials;
    },
  });
  const actual = owner.captureRun({prepared, allowed, definition, identity, compilation, runDefinition},
    (actualPrepared, wire, installations) => {
      assert.strictEqual(actualPrepared, prepared);
      assert.equal(wire, materialsWire);
      reservedInstallations = installations;
      events.push('reserve');
    });
  assert.deepEqual(events, ['issue', 'reserve', 'inverse']);
  assert.equal(actual.materialsWire, materialsWire);
  assert.strictEqual(actual.installations, reservedInstallations);
  assert(Object.isFrozen(actual));
  assert(Object.isFrozen(actual.installations));
  assert.deepEqual(f.calls, []);
});
