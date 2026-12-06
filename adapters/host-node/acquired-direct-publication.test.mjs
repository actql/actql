import test from 'node:test';
import assert from 'node:assert/strict';
import {createEffectArtifactControls} from '../host-common/runtime-effect-artifact-control.mjs';
import {createEffectPreparationControls} from '../host-common/runtime-effect-preparation-control.mjs';
import {acquiredEffectPublicationPlan, acquiredMultiEffectPublicationPlan,
  localContractLimits} from './local-values-plan.mjs';

const limits = {maxWireBytes: 16384, maxNodes: 1024, maxDepth: 20};

function fixture({mixed = false, refusal, typed = true, managed = false, content = false} = {}) {
  const calls = [], sourcePlan = {}, sourceObjects = [{}, {}], managedRun = {}, sourceHost = {};
  const originals = sourceObjects.map(() => ({}));
  const sources = sourceObjects.slice(0, mixed ? 2 : 1).map((source, index) => ({
    ...(typed ? {sourceEvidence: originals[index]} : {}), sourceEvidenceWire: `original-source-${index}`,
    captured: {identity: {index}, logicalInput: {}, occurrence: {stage: index, input: 0, task: index},
      ...(index === 0 ? {inputKind: 'whole-input', wholeCapacity: {}} : {requirement: {}}),
      capture: {source: () => source}, checkedSource: {sourceDataPolicyCid: `policy-${index}`}},
  }));
  const contentOriginal = content ? {compiled: {}, generation: {}} : undefined;
  const owner = {}, retention = {wire: '{"effective_data_policy_cid":"joined"}'};
  const acquired = {moon: {
    clientProgramEffectPublicationDataPolicyCid: () => 'joined',
    clientProgramEffectCapturedSourceMatches: () => true,
    strategyRunEvidenceJson: () => '{}',
    clientProgramEffectDefinitionCid: () => 'definition',
    clientProgramEffectCompilationResultNames: () => ['result'],
    clientProgramEffectCompilationResultTransformation(compilation, prepared, index) {
      assert.strictEqual(compilation, acquired.compilation);
      assert.strictEqual(prepared, acquired.prepared);
      assert.equal(index, 0);
      calls.push('plan');
      return {$tag: 1, _0: undefined};
    },
    clientProgramCapturedSourceLogicalCid: identity => `logical-${identity.index}`,
    clientProgramCapturedSourceSchemaCid: identity => `schema-${identity.index}`,
    clientProgramCapturedSourceDependencyBodies: () => ({_0: '{}', _1: '{}'}),
    clientProgramEffectPublicationPolicyBodies: () => ({$tag: 1, _0: []}),
  }, prepared: {}, requestIdentity: {}, compilation: {}, admission: {}, definition: {},
  runDefinition: {identity: 'run-definition',
    wire: '{"created_at":"2026-11-11T00:00:00Z","valid_until":"2026-11-12T00:00:00Z"}'},
  compiledPlan: {identity: 'compiled'}, authorityScopeCid: 'scope',
  namespaceId: 'namespace', storeAuthorityCid: 'store', now: () => '2026-11-11T00:00:00Z'};
  acquired.selectRetention = () => ({availableUntil: '2026-11-12T00:00:00Z',
    deleteBy: '2026-11-12T01:00:00Z', extensionCeilingAt: '2026-11-12T01:00:00Z',
    metadataDeleteBy: '2026-11-18T00:00:00Z'});
  acquired.control = {
    seal(name, wire, bounds) {
      assert.equal(name, 'result_retention_policy');
      assert.equal(JSON.parse(wire).effective_data_policy_cid, 'joined');
      assert.strictEqual(bounds, localContractLimits);
      return retention;
    },
    sealRunEvidence: (name, wire) => ({name, wire}),
    issueInstalledEffectInitialRetention(parent, prepared, request, plan) {
      assert.strictEqual(parent, managedRun); assert.strictEqual(prepared, acquired.prepared);
      assert.strictEqual(request, acquired.requestIdentity); assert.strictEqual(plan, sourcePlan);
      return retention;
    },
    admitRunEvidence(name, wire, bounds) {
      assert.equal(name, 'source_evidence'); assert.strictEqual(bounds, localContractLimits);
      calls.push('admit'); return originals[Number(wire.at(-1))];
    },
    issueCheckedClientEffectCapturedInvocation() { assert.fail('Whole never enters the Query-only caller'); },
    issueCheckedClientEffectMultiCapturedInvocation() { assert.fail('Whole never becomes a Query requirement'); },
    issueCheckedInstalledEffectDirectSourcesInvocation(plan, prepared, request, compilation,
      admission, definition, actual, evidence, context, bounds) {
      assert.strictEqual(plan, sourcePlan); assert.strictEqual(prepared, acquired.prepared);
      assert.strictEqual(request, acquired.requestIdentity); assert.strictEqual(compilation, acquired.compilation);
      assert.strictEqual(admission, acquired.admission); assert.strictEqual(definition, acquired.definition);
      for (let index = 0; index < actual.length; index++) {
        assert.strictEqual(actual[index].captured, sources[index].captured);
        assert.strictEqual(evidence[index], originals[index]);
      }
      assert.equal(context.dataPolicyCid, 'joined'); assert.strictEqual(bounds, localContractLimits);
      calls.push('original-invocation');
      if (refusal !== undefined) throw refusal;
      return {observation: {}, invocation: {}, owner};
    },
    issueCheckedWholeEffectSourceUnit(plan, prepared, request, slot, source, identity,
      capacity, input, evidence, scope, originalRetention, bounds) {
      assert.strictEqual(plan, sourcePlan); assert.strictEqual(request, acquired.requestIdentity);
      assert.equal(slot, 0); assert.strictEqual(source, sourceObjects[0]);
      assert.strictEqual(identity, sources[0].captured.identity);
      assert.strictEqual(capacity, sources[0].captured.wholeCapacity);
      assert.strictEqual(input, sources[0].captured.logicalInput);
      assert.strictEqual(evidence, originals[0]); assert.strictEqual(originalRetention, retention);
      assert.strictEqual(bounds, localContractLimits); calls.push('whole-unit');
      return {catalogBodies: []};
    },
    issueCheckedInstalledEffectContentInvocation(parent, prepared, request, plan, host,
      compilation, admission, definition, compiled, generation, bounds) {
      assert.strictEqual(parent, managedRun); assert.strictEqual(prepared, acquired.prepared);
      assert.strictEqual(request, acquired.requestIdentity); assert.strictEqual(plan, sourcePlan);
      assert.strictEqual(host, sourceHost); assert.strictEqual(compilation, acquired.compilation);
      assert.strictEqual(admission, acquired.admission); assert.strictEqual(definition, acquired.definition);
      assert.strictEqual(compiled, contentOriginal.compiled); assert.strictEqual(generation, contentOriginal.generation);
      assert.strictEqual(bounds, localContractLimits); calls.push('content-invocation');
      return {observation: {wire: '{"data_policy_cid":"joined"}'}, invocation: {}, owner};
    },
    rebindInstalledEffectResultRetention(run, prepared, request, plan, originalRetention, policy, bounds) {
      assert.strictEqual(run, managed ? managedRun : undefined);
      assert.strictEqual(prepared, acquired.prepared); assert.strictEqual(request, acquired.requestIdentity);
      assert.strictEqual(plan, sourcePlan); assert.strictEqual(originalRetention, retention);
      assert.equal(policy, sources[1].captured.checkedSource.sourceDataPolicyCid);
      assert.strictEqual(bounds, localContractLimits); calls.push('query-retention'); return {};
    },
    issueCheckedAcquiredEffectEvidence(...args) {
      assert.strictEqual(args[3], sources[1].captured.requirement);
      assert.strictEqual(args[5], originals[1]); calls.push('query-unit');
      return {catalogBodies: []};
    },
  };
  if (managed) {
    const direct = acquired.control.issueCheckedInstalledEffectDirectSourcesInvocation;
    acquired.control.issueCheckedInstalledEffectDirectSourcesInvocation = () => assert.fail('managed caller must bind its actual Run');
    acquired.control.issueCheckedOriginalEffectDirectSourcesInvocation = (parent, prepared, request, plan,
      host, ...rest) => {
      assert.strictEqual(parent, managedRun); assert.strictEqual(host, sourceHost);
      return direct(plan, prepared, request, ...rest);
    };
  }
  const invoke = () => mixed ? acquiredMultiEffectPublicationPlan({acquired, sources,
    sourcePlan, ...(managed ? {managedRun, sourceHost} : {}), captureStartedAt: 'start', captureCompletedAt: 'end'})
    : acquiredEffectPublicationPlan({acquired, ...sources[0], sourcePlan,
      ...(contentOriginal === undefined ? {} : {content: contentOriginal}),
      ...(managed ? {managedRun, sourceHost} : {}), captureStartedAt: 'start', captureCompletedAt: 'end'});
  return {invoke, calls, owner, sources, acquired, sourcePlan};
}

test('single Whole Effect uses its original invocation and Whole Unit ports', () => {
  const f = fixture(), plan = f.invoke();
  assert.strictEqual(plan.invocationOwner, f.owner);
  assert.deepEqual(f.calls, ['original-invocation', 'plan', 'whole-unit']);
  assert.equal(Object.hasOwn(f.sources[0].captured, 'requirement'), false);
});

test('managed Whole Content publication keeps its original Whole producer without a Query requirement', () => {
  const f = fixture({managed: true, content: true});
  Object.defineProperty(f.sources[0].captured, 'requirement', {
    get() {assert.fail('Whole Content must not read a Query requirement');},
  });
  const plan = f.invoke();
  assert.strictEqual(plan.invocationOwner, f.owner);
  assert.deepEqual(f.calls, ['content-invocation', 'admit', 'plan', 'whole-unit']);
});

test('Whole Content missing its original capacity refuses before an invocation or evidence', () => {
  const f = fixture({managed: true, content: true});
  delete f.sources[0].captured.wholeCapacity;
  assert.throws(f.invoke, /InvalidAcquiredEffectPublication/);
  assert.deepEqual(f.calls, []);
});

test('managed Direct publication binds its same Run and actual retained Host before producer evidence', () => {
  const f = fixture({mixed: true, managed: true}), plan = f.invoke();
  assert.strictEqual(plan.invocationOwner, f.owner);
  assert.deepEqual(f.calls, ['original-invocation', 'plan', 'whole-unit', 'query-retention', 'query-unit']);
});

test('managed issuer refusal never falls back to the unbound legacy port', () => {
  const primary = new Error('OriginalBindingRefused'), f = fixture({managed: true, refusal: primary});
  assert.throws(f.invoke, value => value === primary);
  assert.deepEqual(f.calls, ['original-invocation']);
});

test('wire-only single Whole Effect admits its Source evidence exactly once', () => {
  const f = fixture({typed: false}), plan = f.invoke();
  assert.strictEqual(plan.invocationOwner, f.owner);
  assert.deepEqual(f.calls, ['admit', 'original-invocation', 'plan', 'whole-unit']);
});

test('mixed Effect preserves Query and Whole originals at their respective Unit ports', () => {
  const f = fixture({mixed: true}), plan = f.invoke();
  assert.strictEqual(plan.invocationOwner, f.owner);
  assert.deepEqual(f.calls, ['original-invocation', 'plan', 'whole-unit', 'query-retention', 'query-unit']);
  assert.equal(plan.localEvidenceContext.acquiredEvidenceByUnit.length, 2);
});

test('an original invocation refusal does not fall back or issue producer evidence', () => {
  const original = new Error('OriginalCapturedSourceRefused'), f = fixture({mixed: true, refusal: original});
  assert.throws(f.invoke, error => error === original);
  assert.deepEqual(f.calls, ['original-invocation']);
});

test('direct invocation forwarding preserves the same namespace originals without wire emission', () => {
  const originals = Array.from({length: 11}, (_, index) => ({index}));
  const [plan, prepared, request, compilation, admission, definition,
    capture, identity, input, evidence, invocation] = originals;
  const observation = {}, context = {authorityScopeCid: 'scope', dataPolicyCid: 'policy',
    captureStartedAt: 'start', captureCompletedAt: 'end'};
  let calls = 0, reads = 0;
  const sourcePublication = {};
  const moon = {clientProgramPrepareInstalledEffectDirectSourcesPublication(...args) {
    calls++;
    assert.deepEqual(args, [plan, prepared, request, compilation, admission, definition,
      [capture], [identity], [evidence], [input], 'scope', 'policy', 'start', 'end',
      limits.maxWireBytes, limits.maxNodes, limits.maxDepth]);
    assert.strictEqual(args[6][0], capture);
    assert.strictEqual(args[8][0], evidence);
    return {$tag: 1, _0: sourcePublication};
  }, clientProgramEffectDirectSourcesPublicationInvocation(actual) {
    assert.strictEqual(actual, sourcePublication); return invocation;
  }, clientProgramEffectDirectSourcesPublicationObservation(actual) {
    assert.strictEqual(actual, sourcePublication); return observation;
  }};
  const controls = createEffectPreparationControls(moon, {
    issuanceLimits(actual, label) {
      assert.strictEqual(actual, limits);
      assert.equal(label, 'Client original Effect Sources Invocation');
      return actual;
    },
    admissionToken: value => value.original,
    evidenceToken: value => value.original,
    inspectEvidence: original => ({original}),
    inspect: original => ({original}),
  });
  const returned = controls.issueCheckedInstalledEffectDirectSourcesInvocation(
    plan, prepared, request, compilation, {original: admission}, definition,
    [{captured: {capture: {source() { reads++; return capture; }}, identity, logicalInput: input}}],
    [{original: evidence, get wire() { assert.fail('do not emit admitted original evidence'); }}], context, limits);
  assert.strictEqual(returned.owner, invocation);
  assert.strictEqual(returned.sourcePublication, sourcePublication);
  assert.strictEqual(returned.observation.original, observation);
  assert.equal(calls, 1); assert.equal(reads, 1);
});


test('combined Source preparation stays nominal and forwards only the actual Result export receipt', () => {
  const publication = {}, retention = {}, prepared = {}, invocation = {}, artifact = {};
  const owner = {}, inputs = {}, exported = {}, definition = {}, receipt = {}, context = {};
  const exactContext = Array.from({length: 4}, () => ({})), calls = [];
  const moon = {clientProgramPrepareCombinedEffectSourceUnit(actual, unit, policy, ...bounds) {
    assert.strictEqual(actual, publication); assert.equal(unit, 0); assert.strictEqual(policy, retention);
    assert.deepEqual(bounds, [limits.maxWireBytes, limits.maxNodes, limits.maxDepth]); calls.push('prepare');
    return {$tag: 1, _0: prepared};
  }, clientProgramCombinedEffectSourceUnitInvocation(actual) {assert.strictEqual(actual, prepared); return invocation;},
    clientProgramCombinedEffectSourceUnitDependencyBodies: () => [],
    clientProgramCombinedEffectSourceUnitCatalogBodies: () => ({$tag: 1, _0: []}),
    clientProgramIssueCombinedSourceEffectLocalResultArtifact(...args) {
      const expected = [owner, inputs, exported, prepared, definition, receipt, ...exactContext,
        limits.maxWireBytes, limits.maxNodes, limits.maxDepth];
      assert.equal(args.length, expected.length);
      expected.forEach((value, index) => assert.strictEqual(args[index], value));
      calls.push('artifact');
      return {$tag: 1, _0: artifact};
    }};
  const dependencyPorts = {
    issuanceLimits(actual) {
      assert.strictEqual(actual, limits);
      return actual;
    },
    token: value => value,
    localEffectDependencyTokens: new WeakMap(),
  };
  const preparation = createEffectPreparationControls(moon, dependencyPorts);
  const {effectDependencyControls} = createEffectArtifactControls(moon, {
    ...dependencyPorts,
    localEffectContext(actual) {
      assert.strictEqual(actual, context);
      return exactContext;
    },
    inspectLocalEffectArtifact: value => value,
  });
  const dependency = preparation.prepareCombinedEffectSourceUnit(publication, 0, retention, limits);
  assert.deepEqual(calls, ['prepare'], 'semantic preparation alone issues no Result Artifact');
  assert.throws(() => effectDependencyControls.issueDependentLocalEffectResultArtifact(owner, inputs, exported,
    {...dependency}, definition, receipt, retention, context, limits), /Foreign local Effect dependency evidence/u);
  assert.strictEqual(effectDependencyControls.issueDependentLocalEffectResultArtifact(owner, inputs, exported,
    dependency, definition, receipt, retention, context, limits), artifact);
  assert.deepEqual(calls, ['prepare', 'artifact']);
});
