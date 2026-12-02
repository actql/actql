import assert from 'node:assert/strict';
import test from 'node:test';
import {acquiredEffectPublicationPlan, acquiredMultiEffectPublicationPlan} from './local-values-plan.mjs';
import {runtimePair} from '../host-common/compiler-binding.generated.mjs';
import {readFileSync} from 'node:fs';
import {installPreparedProjectMockSources} from '../local-node/installed-project-mock.mjs';
import {createInstalledHostServices, retireInstalledSourceInitialization} from './installed-host-services.mjs';
import * as clockRuntime from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore as clockRuntimeCore} from '../host-common/runtime-core.mjs';

const {selectLocalNodePublicationClock} = clockRuntimeCore(clockRuntime).publicationControl;

test('imported Mock profile forwards its same Host record and refuses retired current before hooks', async () => {
  // Explicit typed Resource/Environment ports delimit this adapter component.
  // They do not establish actual Ledger admission or semantic Core validation.
  const ok = value => ({$tag: 1, _0: value});
  const input = {}, unit = {}, capacity = {}, initial = {}, prepared = {}, request = {}, value = {};
  const compiled = {}, runDefinition = {}, scope = {}, selection = {graph: {}};
  let hooks = 0, failCurrent, mutateCurrent, managed;
  const current = () => {hooks++;mutateCurrent?.();if (failCurrent !== undefined) throw failCurrent;};
  const moon = {
    clientProgramInstalledSourceConstructionCapacity: () => ok({}),
    clientProgramComposeInstalledSourceConstructionCapacity: (quote, providers) => ok({quote, providers}),
    clientProgramInstalledSourceRetainedConstructionCapacity: quote => ok(quote),
    clientProgramTakeHostInitializationSourceCapacity(actual) {assert.strictEqual(actual, initial);return ok({_0: input, _1: unit});},
    clientProgramContinueInstalledSourceMaterial: () => ok(capacity),
    clientProgramRetireInstalledSourceMaterial: () => ok(true),
    clientProgramCheckEnvironmentWireConstructionCapacity: () => ({}),
    clientProgramReadCheckEnvironmentWire: () => ({}),
    clientProgramCheckEnvironmentFromWireConstructionCapacity: () => ({}),
    clientProgramCheckEnvironmentFromWire: () => ({}),
    clientProgramAcquisitionCount: () => 0,
    clientProgramRowSourceRestoreRelationDeclaration() {assert.fail('No declaration restoration');},
    clientProgramRowSourceDeclarationJson() {assert.fail('No declaration projection');},
    clientProgramInstalledManagedRunCheck(actual, p, r) {
      assert.strictEqual(actual, value);assert.strictEqual(p, prepared);assert.strictEqual(r, request);return ok();
    },
  };
  for (const name of ['ReserveInstalledSourceConstruction', 'ReconcileInstalledSourceConstruction',
    'CompleteInstalledSourceMaterial', 'BorrowInstalledSourceMaterial', 'BorrowedInstalledSourceEnvironment',
    'ReturnInstalledSourceMaterial', 'AbortUncontinuedSourceMaterial', 'BeginInstalledSourceIo',
    'ChargeInstalledSourceIo', 'MarkInstalledSourceIoTransferUncertain',
    'FinishInstalledSourceIoAfterCleanup']) moon['clientProgram' + name] = () => ok();
  const services = createInstalledHostServices({root: '/component/mock-retention', principalId: 'component',
    moon, initialPreparation: initial, assertCurrent: current});
  const wire = readFileSync(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8').trimEnd();
  const declaration = {}, original = {
    declaration, wire: 'explicit-declaration', catalogue: {connection: 'fixture', queryAliases: []},
    fileBindings: [], physical: [],
    sourcePrepared: {declaration, wire: 'explicit-declaration', declared: {views: []}, environment: {wire}},
    sourceMember: {async load() {return {environmentWire: wire, connectorBindings: [], close() {}};}},
  };
  const bundle = {sources: [original], dataPath: '/component/mock-data', catalog: {fileReadDeclarations: []}};
  const control = {}, plan = {compiled, runDefinition};
  const profile = await installPreparedProjectMockSources({moon, installationServices: services,
    mockPreparation: {originalsForRuntime(runtime) {assert.strictEqual(runtime, moon);return bundle;}},
    sourceManaged: {assertCurrent: current, prepareRead() {assert.fail('No Source acquisition');}},
    baseEnvironmentWire: wire, authorizationFor: async () => ({}), readAsset() {assert.fail('No data read');},
    prepareManagedSourceRun() {assert.fail('No Source Run');},
    prepareManagedModelRun(p, r, model) {
      assert.strictEqual(p, prepared);assert.strictEqual(r, request);
      model.scope = scope;model.component = {bindOriginal() {}};model.budget = {};
      managed = {runtime: moon, prepared, request, value, model, original: {}, closed: false};
      return managed;
    },
  }).catch(error => {throw error.primaryFailure ?? error;});
  assert.strictEqual(profile.prepareManagedMockModelRun(prepared, request, control, plan, selection), value);
  const view = profile.modelPreparation(prepared, plan);
  assert.strictEqual(view.managedPublication, managed);
  assert.strictEqual(view.scope, scope);assert.strictEqual(view.selection, selection);
  view.assertRuntimeCurrent();
  const baseline = hooks;
  managed.closed = true;
  assert.throws(() => view.assertRuntimeCurrent(), {code: 'ForeignInstalledModelPreparation'});
  assert.equal(hooks, baseline);
  managed.closed = false;managed.failure = undefined;failCurrent = Error('LaterCurrentMustNotReplacePrimary');
  let caught = false;
  try {view.assertRuntimeCurrent();} catch (cause) {caught = true;assert.strictEqual(cause, undefined);}
  assert.equal(caught, true);assert.equal(hooks, baseline);
  delete managed.failure;failCurrent = undefined;
  const originalScope = managed.model.scope;managed.model.scope = {};
  assert.throws(() => view.assertRuntimeCurrent(), {code: 'ForeignInstalledModelPreparation'});
  assert.equal(hooks, baseline);managed.model.scope = originalScope;
  failCurrent = Error('OriginalMockInstallationChanged');
  assert.throws(() => view.assertRuntimeCurrent(), error => error === failCurrent);
  failCurrent = undefined;mutateCurrent = () => {managed.model.scope = {};};
  assert.throws(() => view.assertRuntimeCurrent(), {code: 'ForeignInstalledModelPreparation'});
  mutateCurrent = undefined;managed.model.scope = originalScope;managed.closed = true;
  managed.model.scopeFinished = true;
  // Simulate only the already checked Host payload-sever continuation. No
  // physical/SDK/FD cleanup or close ACK is inferred from this component port.
  Reflect.apply(managed.model.releaseAliases, managed.model, []);
  assert.equal(managed.model.closed, true);assert.strictEqual(managed.model.scope, undefined);
  const afterRelease = hooks;
  assert.throws(() => view.assertRuntimeCurrent(), {code: 'ForeignInstalledModelPreparation'});
  assert.equal(hooks, afterRelease);
  await profile.close();
  assert.equal(retireInstalledSourceInitialization(services), true);
});
test('actual terminal Content and INFER publication borrow the same managed record and preserve current after growth', async () => {
  const {serializationTaskPublicationPlan, inferTaskPublicationPlan} = await import('./local-values-plan.mjs');
  for (const kind of ['serialization', 'infer']) {
    const prepared = {}, request = {}, owner = {}, compiled = {}, binding = {}, retention = {}, events = [];
    let mutate, lost, releases = 0;
    const currentFailure = Error('OriginalRuntimeRetiredDuringRetention');
    const moon = {clientProgramDefinitionCid: () => cid('3'), clientProgramResultCount: () => 1,
      clientProgramReleaseInferInvocationBinding(actual) {assert.strictEqual(actual, binding); releases++; return true;}};
    const managed = {runtime: moon, prepared, request, value: owner, closed: false};
    const admitted = {kind, compiled, requestIdentity: request, admission: {}, compiledPlan: {identity: cid('4')},
      runDefinition: {identity: cid('5')}, createdAt: '2026-11-19T00:00:00.000Z'};
    const issued = {observation: {wire: JSON.stringify({data_policy_cid: cid('6'), captured_input_artifact_cids: []})},
      invocation: {}, binding};
    const control = {
      selectLocalNodePublicationClock,
      checkClientCompiledRunOwner(value, program) {assert.strictEqual(value, compiled); assert.strictEqual(program, prepared);},
      issueCheckedClientSerializationInvocation: () => issued,
      checkedClientSerializationRecoveryBindings: () => [{name: 'content_input_artifact', wire: '{"logical_relation_cid":"original-input"}'}],
      issueProgramInitialRetention(value, program, originalRequest, policy) {
        assert.strictEqual(value, owner); assert.strictEqual(program, prepared); assert.strictEqual(originalRequest, request);
        assert.equal(policy, cid('6')); events.push('grow'); mutate?.(); return retention;
      },
      seal() {assert.fail('selected managed publication cannot use JS retention assembly');},
      preparedClientNormalizationEvidence: () => ({}), preparedClientAuthoringContextEvidence: () => ({}),
      compiledRunResultTransformation: () => undefined,
    };
    const options = {moon, control, preparedProgram: prepared, admitted, generation: {},
      operation: {bindIssuedInvocation: () => issued}, issuance: {}, modelEvidence: [], managedPublication: managed,
      assertCurrent() {events.push('current'); if (lost) throw currentFailure;},
      now: () => '2026-11-19T00:00:00.000Z'};
    const invoke = changed => (kind === 'serialization' ? serializationTaskPublicationPlan : inferTaskPublicationPlan)({...options, ...changed});
    const value = invoke();
    assert.strictEqual((kind === 'infer' ? value.plan : value).results[0].retention, retention);
    assert.deepEqual(events, ['current', 'grow', 'current']);
    events.length = 0; mutate = () => {managed.value = {};};
    assert.throws(() => invoke(), /OriginalProgramRetentionOwnerRequired/);
    assert.deepEqual(events, ['current', 'grow']);
    managed.value = owner; events.length = 0; mutate = () => {lost = true;};
    assert.throws(() => invoke(), error => error === currentFailure);
    assert.deepEqual(events, ['current', 'grow', 'current']);
    lost = false; events.length = 0; mutate = () => {managed.failure = undefined;};
    let caught = false;
    try { invoke(); } catch (cause) {caught = true; assert.strictEqual(cause, undefined);}
    assert.equal(caught, true); assert.deepEqual(events, ['current', 'grow']);
    delete managed.failure; mutate = undefined; events.length = 0;
    managed.closed = true;
    assert.throws(() => invoke(), /OriginalProgramRetentionOwnerRequired/);
    assert.deepEqual(events, []); managed.closed = false;
    assert.throws(() => invoke({assertCurrent: undefined}), /OriginalProgramRetentionCurrentRequired/);
    assert.deepEqual(events, []);
    if (kind === 'infer') assert.equal(releases, 3, 'each failed original binding follows its existing release path');
  }
});
test('actual Values and Tasks initial-retention callers forward only their same managed original', async () => {
  const {sourceFreeValuesPlan, sourceFreeTaskPlan, localOutputLimits} = await import('./local-values-plan.mjs');
  const {resultOutputLimitFields} = await import('../host-common/result-output-limits.mjs');
  for (const [kind, create] of [['values', sourceFreeValuesPlan], ['tasks', sourceFreeTaskPlan]]) {
    const prepared = {}, request = {}, owner = {}, foreign = {};
    const retention = {}, initial = [], invocation = {};
    const compiled = {admission: {}, compiledPlan: {identity: cid('4')},
      preparedEvidence: {wire: 'prepared'}, authorization: {wire: 'authorization'}, kind};
    const control = {
      selectLocalNodePublicationClock,
      prepareCheckedClientCompiledRun(actual, actualKind) {
        assert.strictEqual(actual, prepared); assert.equal(actualKind, kind); return compiled;
      },
      defineCheckedClientCompiledRun(actual) {
        assert.strictEqual(actual, compiled);
        return {identity: cid('5'), wire: '{"created_at":"2026-11-18T00:00:00.000Z"}'};
      },
      issueCheckedClientCompiledInvocation(actual, definition, policy, limits, actualOwner, actualPrepared) {
        assert.strictEqual(actual, compiled); assert.strictEqual(actualOwner, owner);
        assert.strictEqual(actualPrepared, prepared); return {observation: {}, invocation};
      },
      issueProgramInitialRetention(actualOwner, actualPrepared, actualRequest, policy, selected, contracts) {
        assert.strictEqual(actualOwner, owner); assert.strictEqual(actualPrepared, prepared);
        assert.strictEqual(actualRequest, request); assert.equal(contracts.length, 3);
        assert.equal(selected.availableUntil, '2026-11-18T01:00:00.000Z');
        assert.equal(selected.deleteBy, '2026-11-18T02:00:00.000Z');
        assert.equal(selected.metadataDeleteBy, '2026-11-25T00:00:00.000Z');
        initial.push(selected); return retention;
      },
      seal() { assert.fail('managed constructor cannot fall back to JS seal'); },
      preparedClientNormalizationEvidence: () => ({}),
      preparedClientAuthoringContextEvidence: () => ({}),
      captureOriginalClientRunPlan: () => ({}),
    };
    const moon = {clientProgramDefinitionCid: () => cid('6'), clientProgramResultCount: () => 0,
      clientProgramInstalledManagedPublicationLimits(actualOwner, actualPrepared) {
        assert.strictEqual(actualOwner, owner); assert.strictEqual(actualPrepared, prepared);
        return resultOutputLimitFields.map(name => localOutputLimits[name]);
      }};
    const options = {moon, control, preparedProgram: prepared, requestIdentity: request,
      publicationOriginal: {kind: 'installed_run', value: owner}, publicationPreparation: owner,
      authorityScopeCid: cid('1'), namespaceId: 'fixture', storeAuthorityCid: cid('2'),
      now: () => '2026-11-18T00:00:00.000Z'};
    create(options); assert.equal(initial.length, 1);
    for (const value of [undefined, foreign]) {
      // The invocation port must preserve the bad tuple, then the selected
      // initial caller refuses it instead of silently choosing legacy seal.
      control.issueCheckedClientCompiledInvocation = () => ({observation: {}, invocation});
      assert.throws(() => create({...options, publicationPreparation: value}),
        /OriginalProgramRetentionOwnerRequired/);
      assert.equal(initial.length, 1);
    }
    assert.throws(() => create({...options, publicationOriginal: undefined}),
      /OriginalProgramRetentionOwnerRequired/);
    assert.equal(initial.length, 1);
  }
});

test('runtime Program retention consumes the original clock and Effect retains its selected fields', async () => {
  const {runtimeCore} = await import('../host-common/runtime-core.mjs');
  const owner = {}, prepared = {}, request = {}, plan = {}, token = {}, clock = {}, calls = [];
  const contracts = [{cid: cid('1')}, {cid: cid('2')}, {cid: cid('3')}];
  const selection = Object.freeze({availableUntil: '2026-11-18T01:00:00.000Z',
    deleteBy: '2026-11-18T02:00:00.000Z', extensionCeilingAt: '2026-11-22T03:00:00.000Z',
    metadataDeleteBy: '2026-11-25T00:00:00.000Z',
    retentionContractCid: cid('1'), metadataRetentionPolicyCid: cid('2'), clockContractCid: cid('3')});
  const limits = {maxWireBytes: 10000, maxNodes: 1000, maxDepth: 32};
  const expected = [cid('1'), cid('5'), selection.availableUntil, selection.deleteBy,
    selection.extensionCeilingAt, cid('2'), selection.metadataDeleteBy, cid('3'), 10000, 1000, 32];
  const moon = {strategyRemoteManagedOutputEvidenceKind: () => 'fixture',
    strategyPublicationContractName: () => 'result_retention_policy',
    strategyPublicationContractIdentityField: () => 'effective_retention_policy_cid',
    strategyPublicationContractIdentity: () => cid('7'), strategyPublicationContractJson: () => '{}',
    clientProgramIssueProgramInitialRetention(...args) { calls.push(args); return ok(token); },
    clientProgramIssueInstalledEffectInitialRetention(...args) { calls.push(args); return ok(token); }};
  const control = runtimeCore(moon).publicationControl;
  const originalSelection = Object.freeze({...selection, original: clock});
  control.issueProgramInitialRetention(owner, prepared, request, cid('5'), originalSelection, contracts, limits);
  control.issueInstalledEffectInitialRetention(owner, prepared, request, plan, cid('5'), selection, limits);
  assert.deepEqual(calls, [
    [owner, prepared, request, cid('1'), cid('5'), clock, cid('2'), cid('3'), 10000, 1000, 32],
    [owner, prepared, request, plan, ...expected],
  ]);
  assert.throws(() => control.issueProgramInitialRetention(owner, prepared, request,
    cid('5'), selection, contracts, limits), /OriginalProgramRetentionClockRequired/);
  assert.throws(() => control.issueProgramInitialRetention(undefined, prepared, request,
    cid('5'), originalSelection, contracts, limits), /OriginalProgramRetentionOwnerRequired/);
  assert.throws(() => control.issueInstalledEffectInitialRetention(owner, prepared, request,
    undefined, cid('5'), selection, limits), /OriginalEffectRetentionOwnerRequired/);
  assert.equal(calls.length, 2);
});

// Existing pinned Result ABI at explicit fixture ports; no nominal original
// is reconstructed here. Core original/Resource laws have their own tests.
const ok = value => ({$tag: 1, _0: value});
const cid = digit => `sha256:${digit.repeat(64)}`;
function fixture({multi, primary} = {}) {
  const managedRun = {}, sourcePlan = {}, sourceHost = {}, prepared = {}, request = {};
  const retention = Object.freeze({identity: cid('7'),
    get wire() {assert.fail('the actual original retention must not be parsed in JS');}});
  const initial = [], rebound = [], issued = [];
  const sources = Array.from({length: multi ? 2 : 1}, (_, index) => {
    const originalSource = {}, identity = {}, requirement = {}, logicalInput = {};
    return {sourceEvidence: {}, sourceEvidenceWire: 'evidence', captured: {
      inputKind: 'query', occurrence: {stage: index}, identity, requirement, logicalInput,
      checkedSource: {sourceDataPolicyCid: cid(String(index + 5)), sourceRef: `source-${index}`,
        sourceContractCid: cid('1')}, capture: {source: () => originalSource},
    }};
  });
  const moon = {
    clientProgramEffectCapturedSourceMatches: () => true,
    clientProgramCapturedSourceDependencyBodies: () => runtimePair('{}', '{}'),
    clientProgramCapturedSourceLogicalCid: () => cid('2'),
    clientProgramCapturedSourceSchemaCid: () => cid('3'),
    clientProgramEffectPublicationDataPolicyCid: () => cid('9'),
    clientProgramEffectDefinitionCid: () => cid('4'),
    // Result production is outside these explicit caller-port controls.
    clientProgramEffectCompilationResultNames: () => [],
    clientProgramEffectPublicationPolicyBodies: () => ok([]),
    strategyRunEvidenceJson: () => '{}',
  };
  const sourceRetentions = sources.map(() => ({}));
  const invocation = {observation: {wire: JSON.stringify({data_policy_cid: cid('9')})}, invocation: {}, owner: {}};
  const control = {
    selectLocalNodePublicationClock,
    issueInstalledEffectInitialRetention(run, owner, originalRequest, plan, policy, selection, limits) {
      assert.strictEqual(run, managedRun); assert.strictEqual(owner, prepared);
      assert.strictEqual(originalRequest, request); assert.strictEqual(plan, sourcePlan);
      assert.equal(initial.length, 0, 'only one initial retention on this owner');
      initial.push({available_until: selection.availableUntil, delete_by: selection.deleteBy,
        extension_ceiling_at: selection.metadataDeleteBy, metadata_delete_by: selection.metadataDeleteBy});
      return retention;
    },
    seal(name, wire) {
      assert.equal(name, 'result_retention_policy');
      initial.push(JSON.parse(wire));
      assert.fail('selected owner must never fall back to the JS retention serializer');
      return retention;
    },
    sealRunEvidence: () => ({}),
    admitRunEvidence: () => ({}),
    issueCheckedInstalledEffectContentInvocation: () => invocation,
    issueCheckedInstalledEffectMultiCapturedInvocation: () => invocation,
    rebindInstalledEffectResultRetention(run, owner, originalRequest, plan, actualRetention, policy, limits) {
      assert.strictEqual(run, managedRun); assert.strictEqual(owner, prepared);
      assert.strictEqual(originalRequest, request); assert.strictEqual(plan, sourcePlan);
      assert.strictEqual(actualRetention, retention);
      assert.deepEqual(limits, {maxWireBytes: 1000000, maxNodes: 100000, maxDepth: 64});
      const index = rebound.length;
      assert.equal(policy, sources[index].captured.checkedSource.sourceDataPolicyCid);
      rebound.push(policy);
      if (primary) throw primary;
      return sourceRetentions[index];
    },
    issueCheckedAcquiredEffectEvidence(...args) {
      const index = issued.length;
      assert.strictEqual(args[8], sourceRetentions[index]);
      assert.strictEqual(args[11], retention);
      assert.equal(args[7], sources[index].captured.checkedSource.sourceDataPolicyCid);
      issued.push(args[8]);
      return {invocation: {}, catalogBodies: []};
    },
  };
  const acquired = {moon, control, prepared, requestIdentity: request, compilation: {}, admission: {},
    definition: {}, compiledPlan: {identity: cid('8')}, authorityScopeCid: cid('1'),
    namespaceId: 'local', storeAuthorityCid: cid('2'), now: () => '2026-11-18T00:00:00.000Z',
    runDefinition: {wire: '{"created_at":"2026-11-18T00:00:00.000Z","valid_until":"2026-11-18T03:00:00.000Z"}'}};
  acquired.selectRetention = () => Object.freeze({availableUntil: '2026-11-18T03:00:00.000Z',
    deleteBy: '2026-11-18T04:00:00.000Z', metadataDeleteBy: '2026-11-25T00:00:00.000Z',
    retentionContractCid: cid('1'), metadataRetentionPolicyCid: cid('2'), clockContractCid: cid('3')});
  const common = {acquired, managedRun, sourcePlan, sourceHost,
    captureStartedAt: '2026-11-18T00:00:00.000Z', captureCompletedAt: '2026-11-18T00:01:00.000Z'};
  return {acquired, managedRun, sourcePlan, sourceHost, sources, invocation, initial, rebound, issued, sourceRetentions, retention, invoke: () => multi
    ? acquiredMultiEffectPublicationPlan({...common, sources})
    : acquiredEffectPublicationPlan({...common, ...sources[0], content: {compiled: {}, generation: {}}})};
}

for (const multi of [false, true]) test(`actual ${multi ? 'multi-Source' : 'Content Source'} caller rebinds its same original without JSON reconstruction`, () => {
  const f = fixture({multi}), result = f.invoke();
  assert.strictEqual(result.effectInputRetention, f.retention);
  assert.deepEqual(f.issued, f.sourceRetentions);
  assert.equal(f.rebound.length, multi ? 2 : 1);
  assert.equal(f.initial[0].available_until, '2026-11-18T03:00:00.000Z');
  assert.equal(f.initial[0].delete_by, '2026-11-18T04:00:00.000Z');
  assert.equal(f.initial[0].extension_ceiling_at, '2026-11-25T00:00:00.000Z');
  assert.equal(f.initial[0].metadata_delete_by, '2026-11-25T00:00:00.000Z');
  const primary = new Error('OriginalRetentionReservationRefused'), failed = fixture({multi, primary});
  assert.throws(failed.invoke, error => error === primary);
  assert.equal(failed.rebound.length, 1);
  assert.deepEqual(failed.issued, []);
});

test('actual runtime retention projection preserves the original token and rejects a foreign control', async () => {
  const {runtimeCore} = await import('../host-common/runtime-core.mjs');
  const original = {}, changed = {}, run = {}, prepared = {}, request = {}, plan = {};
  let returned = original, refusal, calls = 0;
  const limits = Object.freeze({maxWireBytes: 10000, maxNodes: 1000, maxDepth: 32});
  const moon = {
    strategyRemoteManagedOutputEvidenceKind: () => 'unused explicit fixture metadata',
    strategyPublicationSeal: () => ok(original),
    strategyPublicationContractName: () => 'result_retention_policy',
    strategyPublicationContractIdentityField: () => 'effective_retention_policy_cid',
    strategyPublicationContractIdentity: token => token === original ? cid('5') : cid('6'),
    strategyPublicationContractJson: () => '{}',
    clientProgramRebindInstalledEffectResultRetention(...args) {
      calls++;
      assert.deepEqual(args, [run, prepared, request, plan, original, cid('6'), 10000, 1000, 32]);
      if (refusal) throw refusal;
      return ok(returned);
    },
  };
  const control = runtimeCore(moon).publicationControl;
  const retention = control.seal('result_retention_policy', '{}', limits);
  assert.strictEqual(control.rebindInstalledEffectResultRetention(
    run, prepared, request, plan, retention, cid('6'), limits), retention);
  returned = changed;
  const projected = control.rebindInstalledEffectResultRetention(run, prepared, request, plan, retention, cid('6'), limits);
  assert.equal(projected.identity, cid('6'));
  const beforeMissing = calls;
  for (const index of [0, 1, 2, 3]) {
    const args = [run, prepared, request, plan, retention, cid('6'), limits];
    args[index] = undefined;
    assert.throws(() => control.rebindInstalledEffectResultRetention(...args),
      /OriginalEffectRetentionPreparationRequired/);
  }
  assert.equal(calls, beforeMissing);
  const foreign = runtimeCore({...moon}).publicationControl;
  assert.throws(() => foreign.rebindInstalledEffectResultRetention(
    run, prepared, request, plan, retention, cid('6'), limits), /Foreign publication contract/);
  refusal = new Error('OriginalRetentionGrowRefused');
  assert.throws(() => control.rebindInstalledEffectResultRetention(
    run, prepared, request, plan, retention, cid('6'), limits), error => error === refusal);
});


test('actual plural initial Source-unit caller reuses its original retention at final publication', async () => {
  const {prepareAcquiredEffectSourceUnits} = await import('./local-values-plan.mjs');
  const f = fixture({multi: true}), inputs = {}, unit = {invocation: {}, catalogBodies: []};
  for (const source of f.sources) source.captured.occurrence.stage = 0;
  let preparedUnits = 0;
  f.acquired.control.prepareCheckedInstalledEffectSourceUnits = (plan, prepared, request) => {
    assert.strictEqual(plan, f.sourcePlan); assert.strictEqual(prepared, f.acquired.prepared);
    assert.strictEqual(request, f.acquired.requestIdentity); return inputs;
  };
  f.acquired.control.prepareInstalledEffectModelSourceUnit = (owner, plan, request, actualInputs, index, retention) => {
    assert.strictEqual(owner, f.managedRun); assert.strictEqual(plan, f.sourcePlan);
    assert.strictEqual(request, f.acquired.requestIdentity); assert.strictEqual(actualInputs, inputs);
    assert.equal(index, 0); assert.strictEqual(retention, f.retention); preparedUnits++; return unit;
  };
  const originals = prepareAcquiredEffectSourceUnits({acquired: f.acquired, sources: f.sources,
    managedRun: f.managedRun, sourcePlan: f.sourcePlan, modelUnits: [1]});
  assert.strictEqual(originals.retention, f.retention); assert.equal(preparedUnits, 1);
  f.acquired.control.bindCheckedInstalledEffectModelInvocation = () => f.invocation;
  const result = acquiredMultiEffectPublicationPlan({acquired: f.acquired, sources: f.sources,
    managedRun: f.managedRun, sourcePlan: f.sourcePlan, sourceHost: f.sourceHost,
    sourceUnitsOriginal: originals, issuedModel: {}, modelOriginals: [{unit: 1}]});
  assert.strictEqual(result.effectInputRetention, f.retention);
  assert.strictEqual(result.localEvidenceContext.originalUnitResults, originals.byUnit);
  assert.strictEqual(result.localEvidenceContext.acquiredEvidenceByUnit[0], unit);
  assert.equal(preparedUnits, 1); assert.equal(f.initial.length, 1);
});
