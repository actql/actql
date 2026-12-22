import assert from 'node:assert/strict';
import test from 'node:test';
import {checkNodeEntryCleanupBoundary} from './fixtures/node-entry-cleanup.fixture.mjs';
import {readFileSync} from 'node:fs';
import {parse} from 'acorn';
import {createEffectUnitResultControls} from '../host-common/runtime-effect-unit-result-control.mjs';
import {acquiredMultiEffectPublicationPlan, prepareAcquiredEffectSourceUnits, localContractLimits} from './local-values-plan.mjs';

// Execute the original coordinators with explicit nominal/physical ports.
// These controls qualify the JS handoff, not Common execution or a close ACK.
function composedSourceFunction(path, name, ports) {
  const text = readFileSync(new URL(path, import.meta.url), 'utf8');
  const node = parse(text, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .map(node => node.declaration ?? node)
    .find(node => node.type === 'FunctionDeclaration' && node.id.name === name);
  assert(node);
  return Function(...Object.keys(ports), `return (${text.slice(node.start, node.end)});`)(...Object.values(ports));
}

test('internal composed entry preserves the original fifth cleanup envelope without public Result mode', async () => {
  await checkNodeEntryCleanupBoundary({publicResult: false});
});

// Actual Effect publication consumer; stop at its existing plan constructor.
// Logical dependency identity is a set, while each acquired Source occurrence
// and its admitted evidence remain distinct inputs to the original invocation.
const publicationPortOk = value => ({$tag: 1, _0: value});

function useEffectPublicationPorts(acquired, retention) {
  acquired.runDefinition.identity = 'original-run';
  acquired.now = () => '2026-11-11T00:00:00.000Z';
  acquired.moon.clientProgramEffectCompilationResultTransformation = () => publicationPortOk(undefined);
  acquired.moon.clientProgramEffectPublicationPolicyBodies = () => publicationPortOk([]);
  acquired.control.sealRunEvidence = (kind, wire) => ({kind, wire});
  acquired.control.selectLocalNodePublicationClock = () => ({
    availableUntil: '2026-11-11T01:00:00.000Z',
    deleteBy: '2026-11-11T02:00:00.000Z',
    metadataDeleteBy: '2026-11-11T03:00:00.000Z',
    extensionCeilingAt: '2026-11-11T02:00:00.000Z',
  });
  acquired.control.seal = kind => {
    assert.equal(kind, 'result_retention_policy');
    return retention;
  };
}

test('actual multi-Source Effect publication keeps all Source originals but unique logical Result dependencies', () => {
  const logical = 'sha256:' + 'a'.repeat(64), retention = {};
  const sources = [0, 1, 2].map(slot => ({captured: {identity: {slot},
    occurrence: {stage: slot, input: 0, task: slot}, capture: {source: () => ({slot})},
    checkedSource: {sourceDataPolicyCid: 'original-source-policy'}, requirement: {}, logicalInput: {}},
    sourceEvidence: {slot}}));
  const acquired = {prepared: {}, compilation: {}, admission: {}, definition: {},
    runDefinition: {wire: '{"created_at":"2026-11-11T00:00:00.000Z"}'}, compiledPlan: {identity: 'original-plan'}};
  const units = [];
  let invocations = 0;
  acquired.moon = {clientProgramEffectPublicationDataPolicyCid: () => 'original-policy',
    clientProgramEffectDefinitionCid: () => 'original-definition',
    clientProgramEffectCompilationResultNames: () => ['answer'],
    clientProgramCapturedSourceLogicalCid(identity) {assert(sources.some(source => source.captured.identity === identity)); return logical;},
    clientProgramCapturedSourceSchemaCid: () => 'original-schema',
    clientProgramCapturedSourceDependencyBodies: identity => ({_0: 'rows-' + identity.slot, _1: 'schema'})};
  acquired.control = {
    issueCheckedClientEffectMultiCapturedInvocation(prepared, compilation, admission, definition, actual) {
      assert.strictEqual(prepared, acquired.prepared); assert.strictEqual(compilation, acquired.compilation);
      assert.strictEqual(admission, acquired.admission); assert.strictEqual(definition, acquired.definition);
      assert.strictEqual(actual, sources); invocations++;
      return {observation: {}, invocation: {}};
    },
    rebindInstalledEffectResultRetention(_run, _prepared, _request, _sourcePlan, actual, policy) {
      assert.strictEqual(actual, retention);
      assert.equal(policy, 'original-source-policy');
      return retention;
    },
    issueCheckedAcquiredEffectEvidence(_prepared, _source, identity, requirement, logicalInput,
      original, _scope, _policy, sourceRetention, _limits, unit, runRetention) {
      const expected = sources[unit];
      assert.strictEqual(identity, expected.captured.identity);
      assert.strictEqual(requirement, expected.captured.requirement);
      assert.strictEqual(logicalInput, expected.captured.logicalInput);
      assert.strictEqual(original, expected.sourceEvidence);
      assert.strictEqual(sourceRetention, retention);
      assert.strictEqual(runRetention, retention);
      units.push(unit);
      return {catalogBodies: []};
    },
  };
  useEffectPublicationPorts(acquired, retention);
  const plan = acquiredMultiEffectPublicationPlan({acquired, sources});
  assert.equal(invocations, 1);
  assert.deepEqual(units, [0, 1, 2]);
  assert.deepEqual(plan.results[0].evidenceContext.inputRelationCids, [logical]);
  assert.equal(plan.receiptEvidence.sourceEvidence.length, sources.length);
  for (const [index, original] of sources.entries()) {
    assert.strictEqual(plan.receiptEvidence.sourceEvidence[index], original.sourceEvidence);
  }
});

// Execute the actual publication consumer with explicit same-Owner metadata
// ports. This does not execute a JOIN or supply a completed Artifact; that
// boundary is covered by the Core completed-producer fixture and normal Host.
for (const units of [[0, 0], [0, 0, 2]]) {
  test('multi-Source Effect publication groups originals by checked Unit ' + units.join(','), () => {
    const sourcePlan = {}, sourcePublication = {}, retention = {wire: '{}'}, combined = {invocation: {}, catalogBodies: []};
    const singles = new Map(), calls = [];
    const sources = units.map((stage, slot) => ({captured: {inputKind: 'whole-input',
      occurrence: {stage, input: slot < 2 ? slot : 0, task: slot, computeTask: stage},
      identity: {slot}, capture: {source: () => ({slot})}, wholeCapacity: {}, logicalInput: {}}, sourceEvidence: {slot}}));
    const acquired = {prepared: {}, requestIdentity: {}, compilation: {}, admission: {}, definition: {},
      runDefinition: {wire: '{"created_at":"2026-11-11T00:00:00.000Z"}'}, compiledPlan: {identity: 'original-plan'}};
    const moon = acquired.moon = {clientProgramEffectPublicationDataPolicyCid: () => 'original-policy',
      clientProgramEffectDefinitionCid: () => 'original-definition', clientProgramEffectCompilationResultNames: () => ['joined'],
      clientProgramCapturedSourceLogicalCid: identity => 'logical-' + identity.slot,
      clientProgramCapturedSourceSchemaCid: () => 'original-schema',
      clientProgramCapturedSourceDependencyBodies: identity => ({_0: 'rows-' + identity.slot, _1: 'original-schema-body'})};
    acquired.control = {issueCheckedInstalledEffectDirectSourcesInvocation(plan, prepared, request, compilation, admission, definition, actual, evidence) {
      assert.strictEqual(plan, sourcePlan); assert.strictEqual(prepared, acquired.prepared); assert.strictEqual(request, acquired.requestIdentity);
      assert.strictEqual(actual, sources); assert.equal(evidence.length, sources.length); calls.push('full-invocation');
      return {observation: {}, invocation: {}, owner: {}, sourcePublication};
    }, prepareCombinedEffectSourceUnit(original, unit, policy) {
      assert.strictEqual(original, sourcePublication); assert.equal(unit, 0); assert.strictEqual(policy, retention);
      calls.push('combined-0'); return combined;
    }, issueCheckedWholeEffectSourceUnit(plan, prepared, request, slot) {
      assert.equal(units[slot], 2, 'a contribution to the joined Unit must never enter the single-producer issuer');
      calls.push('single-2'); const value = {catalogBodies: []}; singles.set(2, value); return value;
    }};
    useEffectPublicationPorts(acquired, retention);
    const plan = acquiredMultiEffectPublicationPlan({acquired, sources, sourcePlan});
    assert.strictEqual(plan.effectInputRetention, retention);
    assert.equal(plan.receiptEvidence.sourceEvidence.length, sources.length);
    for (const [index, source] of sources.entries()) {
      assert.strictEqual(plan.receiptEvidence.sourceEvidence[index], source.sourceEvidence);
    }
    assert.deepEqual(calls, units.length === 2 ? ['full-invocation', 'combined-0'] : ['full-invocation', 'combined-0', 'single-2']);
    assert.strictEqual(plan.localEvidenceContext.acquiredEvidenceByUnit[0], combined);
    assert.equal(plan.localEvidenceContext.acquiredEvidenceByUnit[1], undefined);
    if (units.length === 3) assert.strictEqual(plan.localEvidenceContext.acquiredEvidenceByUnit[2], singles.get(2));
    assert.equal(plan.localEvidenceContext.acquisitionDependencies.length, sources.length * 2);
  });
}

// A final Model observation does not erase an upstream Unit's original Source
// context. These explicit ports exercise the actual consumer, not a provider.
test('combined upstream Source Unit publication remains available when later Models exist', () => {
  const managedRun = {}, sourcePlan = {}, sourceHost = {}, issuedModel = {}, unitInputs = {}, retention = {wire: '{}'}, combined = {catalogBodies: []};
  const retentionSelection = Object.freeze({availableUntil:'available',deleteBy:'delete',metadataDeleteBy:'metadata'});
  const sources = [0, 1].map(slot => ({captured: {inputKind: 'whole-input',
    occurrence: {stage: 0}, identity: {slot}, capture: {source: () => ({slot})}, logicalInput: {}},
    sourceEvidence: {slot}}));
  const model = {unit: 1}, calls = [];
  const acquired = {prepared: {}, requestIdentity: {}, compilation: {}, admission: {}, definition: {},
    runDefinition: {wire: '{"created_at":"2026-11-12T00:00:00.000Z"}'}, compiledPlan: {identity: 'same-plan'},
    selectRetention() {assert.strictEqual(this,acquired);return retentionSelection;}};
  acquired.moon = {clientProgramEffectPublicationDataPolicyCid: () => 'original-policy',
    clientProgramEffectDefinitionCid: () => 'original-definition', clientProgramEffectCompilationResultNames: () => ['joined'],
    clientProgramCapturedSourceLogicalCid: identity => 'logical-' + identity.slot,
    clientProgramCapturedSourceSchemaCid: () => 'original-schema',
    clientProgramCapturedSourceDependencyBodies: identity => ({_0: 'rows-' + identity.slot, _1: 'schema'})};
  acquired.control = {
    issueInstalledEffectInitialRetention(parent, prepared, request, plan, policy, selection, limits) {
      assert.strictEqual(this,acquired.control);
      assert.strictEqual(parent,managedRun);assert.strictEqual(prepared,acquired.prepared);
      assert.strictEqual(request,acquired.requestIdentity);assert.strictEqual(plan,sourcePlan);
      assert.equal(policy,'original-policy');assert.strictEqual(selection,retentionSelection);
      assert.strictEqual(limits,localContractLimits);calls.push('initial-retention');return retention;
    },
    bindCheckedInstalledEffectModelInvocation(parent, prepared, request, plan, host,
      compilation, admission, definition, issued) {
      assert.strictEqual(parent, managedRun); assert.strictEqual(prepared, acquired.prepared);
      assert.strictEqual(request, acquired.requestIdentity); assert.strictEqual(plan, sourcePlan); assert.strictEqual(host, sourceHost);
      assert.strictEqual(compilation, acquired.compilation); assert.strictEqual(admission, acquired.admission);
      assert.strictEqual(definition, acquired.definition); assert.strictEqual(issued, issuedModel);
      calls.push('complete-model'); return {observation: {}, invocation: {}, owner: {}};
    }, checkedClientEffectInferInvocation() {calls.push('complete-model'); return {
    observation: {}, invocation: {}, owner: {}};},
    issueCheckedInstalledEffectDirectSourcesInvocation() {assert.fail('no Source-only whole-Run observation');},
    prepareCheckedInstalledEffectSourceUnits(plan, prepared, request, compilation, admission, definition, actual, evidence) {
      assert.strictEqual(plan, sourcePlan); assert.strictEqual(prepared, acquired.prepared);
      assert.strictEqual(request, acquired.requestIdentity); assert.strictEqual(actual, sources);
      assert.equal(evidence.length, 2); calls.push('original-source-units'); return unitInputs;
    }, prepareInstalledEffectModelSourceUnit(actualRun, actualPlan, request, original, unit, policy) {
      assert.strictEqual(actualRun, managedRun); assert.strictEqual(actualPlan, sourcePlan);
      assert.strictEqual(request, acquired.requestIdentity);
      assert.strictEqual(original, unitInputs); assert.equal(unit, 0); assert.strictEqual(policy, retention);
      calls.push('combined-0'); return combined;
    }};
  useEffectPublicationPorts(acquired, retention);
  acquired.control.seal = () => assert.fail('the original retention must reach publication');
  const plan = acquiredMultiEffectPublicationPlan({acquired, sources, sourcePlan, managedRun, sourceHost,
    issuedModel, modelOriginals: [model]});
  assert.strictEqual(plan.effectInputRetention, retention);
  assert.deepEqual(calls, ['complete-model', 'original-source-units', 'initial-retention', 'combined-0']);
  assert.strictEqual(plan.localEvidenceContext.acquiredEvidenceByUnit[0], combined);
  assert.strictEqual(plan.localEvidenceContext.modelOriginalByUnit[1], model);
  assert.equal(plan.localEvidenceContext.acquisitionDependencies.length, 4);
  assert.throws(() => acquiredMultiEffectPublicationPlan({acquired, sources, issuedModel: {}, modelOriginals: [model]}),
    /WholeEffectProducerUnitOriginalRequired/u);
});


test('upstream Source Unit preparation retains original bodies before Models and final publication reuses them', () => {
  const managedRun = {}, sourcePlan = {}, sourceHost = {}, issuedModel = {}, request = {}, inputs = {}, retention = {wire: '{}'}, combined = {catalogBodies: []};
  const retentionSelection = Object.freeze({availableUntil:'available',deleteBy:'delete',metadataDeleteBy:'metadata'});
  const sources = [0, 1].map(slot => ({captured: {inputKind: 'whole-input', occurrence: {stage: 0},
    identity: {slot}, capture: {source: () => ({slot})}, logicalInput: {}}, sourceEvidence: {slot}}));
  const calls = [];
  const moon = {clientProgramEffectPublicationDataPolicyCid: () => 'original-policy',
    clientProgramEffectDefinitionCid: () => 'original-definition', clientProgramEffectCompilationResultNames: () => ['joined'],
    clientProgramCapturedSourceLogicalCid: identity => 'logical-' + identity.slot,
    clientProgramCapturedSourceSchemaCid: () => 'schema',
    clientProgramCapturedSourceDependencyBodies: identity => ['rows-' + identity.slot, 'schema'],
    clientProgramEffectPublicationPolicyBodies: () => ({ok: []})};
  const acquired = {moon, prepared: {}, requestIdentity: request, compilation: {}, admission: {}, definition: {},
    runDefinition: {wire: '{"created_at":"2026-11-12T00:00:00.000Z"}'}, compiledPlan: {identity: 'same-plan'},
    selectRetention() {assert.strictEqual(this,acquired);return retentionSelection;}};
  acquired.control = {
    issueInstalledEffectInitialRetention(run, prepared, actualRequest, plan, policy, selection, limits) {
      assert.strictEqual(this,acquired.control);
      assert.strictEqual(run,managedRun);assert.strictEqual(prepared,acquired.prepared);
      assert.strictEqual(actualRequest,request);assert.strictEqual(plan,sourcePlan);
      assert.equal(policy,'original-policy');assert.strictEqual(selection,retentionSelection);
      assert.strictEqual(limits,localContractLimits);calls.push('retention');return retention;
    },
    prepareCheckedInstalledEffectSourceUnits(plan, prepared, actualRequest, compilation, admission, definition, actualSources) {
      assert.strictEqual(plan, sourcePlan); assert.strictEqual(prepared, acquired.prepared); assert.strictEqual(actualRequest, request);
      assert.strictEqual(actualSources, sources); calls.push('source-inputs'); return inputs;
    },
    prepareInstalledEffectModelSourceUnit(run, plan, actualRequest, actualInputs, unit, policy) {
      assert.strictEqual(run, managedRun); assert.strictEqual(plan, sourcePlan); assert.strictEqual(actualRequest, request);
      assert.strictEqual(actualInputs, inputs); assert.equal(unit, 0); assert.strictEqual(policy, retention);
      calls.push('before-model-unit'); return combined;
    },
    checkedClientEffectInferInvocation() {assert.fail('managed Model cannot use unbound issuer');},
    bindCheckedInstalledEffectModelInvocation(parent, prepared, actualRequest, plan, host,
      compilation, admission, definition, issued) {
      assert.strictEqual(parent, managedRun); assert.strictEqual(prepared, acquired.prepared);
      assert.strictEqual(actualRequest, request); assert.strictEqual(plan, sourcePlan); assert.strictEqual(host, sourceHost);
      assert.strictEqual(compilation, acquired.compilation); assert.strictEqual(admission, acquired.admission);
      assert.strictEqual(definition, acquired.definition); assert.strictEqual(issued, issuedModel);
      calls.push('completed-models'); return {observation: {}, invocation: {}, owner: {}};
    },
  };
  const original = prepareAcquiredEffectSourceUnits({acquired, sources, sourcePlan, managedRun, modelUnits: [1, 2]});
  assert.deepEqual(calls, ['retention', 'source-inputs', 'before-model-unit']);
  assert.strictEqual(original.byUnit.get(0).value, combined);
  const publish = composedSourceFunction('./local-values-plan.mjs', 'acquiredMultiEffectPublicationPlan', {
    limits: {}, runtimeField: (value, index) => value[index], runtimeOptionalField: (value, index) => value[index], checked: value => value.ok,
    buildLocalPublicationPlan(options) {assert.strictEqual(options.originalRetention, retention); return {plan: {}, retention, retentionDependencies: []};},
  });
  const final = publish({acquired, sources, sourcePlan, managedRun, sourceHost, sourceUnitsOriginal: original,
    issuedModel, modelOriginals: [{unit: 1}, {unit: 2}]});
  assert.strictEqual(final.localEvidenceContext.acquiredEvidenceByUnit[0], combined);
  assert.deepEqual(calls, ['retention', 'source-inputs', 'before-model-unit', 'completed-models']);
  assert.throws(() => publish({acquired, sources: sources.slice(), sourcePlan, managedRun, sourceHost, sourceUnitsOriginal: original,
    issuedModel, modelOriginals: [{unit: 1}, {unit: 2}]}), /ForeignEffectSourceUnitOriginal/u);
});

const acceptedRuntimeResult = value => ({$tag: 1, _0: value});

// Original runtime facade with explicit nominal Core ports. These are source
// handoff/retirement controls, not Common ABI, provider or physical-close proof.
function originalUnitResultFacadeFixture({managed = false, gate, rowCount = 1, failure, projectKind, artifactFailure, projectArtifactKind, coordinates = {_0: 4, _1: 2, _2: 5}} = {}) {
  const run = {}, plan = {}, request = {}, captured = {}, dependency = {invocation: {}}, source = {}, admission = {}, definition = Object.freeze({identity: 'same-definition', wire: 'same-wire'});
  const pins = {}, exported = {}, receipt = {}, artifact = {}, manifest = {}, events = [];
  const originalDefinition = Object.freeze({identity: 'same-definition', wire: 'same-wire'});
  let definitionReads = 0;
  const artifactFailedResult = {$tag: 0, _0: artifactFailure};
  const failedResult = {$tag: 0, _0: failure}, occurrence = {};
  const dependencies = new WeakMap([[dependency, {kind: 'combined_source', issued: source, unit: 0}]]);
  const artifacts = new WeakMap(), manifests = new WeakMap();
  let release = false;
  const moon = {
    clientProgramPinInstalledEffectModelUnitResults(actualRun, actualPlan, actualRequest, actualCaptured, unit) {
      assert.strictEqual(actualRun, run); assert.strictEqual(actualPlan, plan); assert.strictEqual(actualRequest, request);
      assert.strictEqual(actualCaptured, captured); assert.equal(unit, 0); events.push('pin'); return acceptedRuntimeResult(pins);
    }, clientProgramEffectModelUnitResultCount: actual => {assert.strictEqual(actual, pins); return 1;},
    clientProgramEffectModelUnitResultRequiresManagedExport(actual, index) {
      assert.strictEqual(actual, pins); assert.equal(index, 0); return managed;
    },
    clientProgramPrepareInstalledEffectModelUnitResultExport(actualRun, actualPlan, actualRequest, actualCaptured, actualPins, index) {
      assert.strictEqual(actualRun, run); assert.strictEqual(actualPlan, plan); assert.strictEqual(actualRequest, request);
      assert.strictEqual(actualCaptured, captured); assert.strictEqual(actualPins, pins); assert.equal(index, 0);
      events.push('export'); return failure === undefined ? acceptedRuntimeResult(exported) : failedResult;
    }, clientProgramEffectModelUnitExportReceipt(actual) {assert.strictEqual(actual, exported); events.push('receipt'); return acceptedRuntimeResult(receipt);},
    clientProgramPrepareInstalledEffectModelSourceUnitArtifact(actualRun, actualPlan, actualRequest, actualPins, actualExport, actualSource, actualReceipt, actualAdmission, actualDefinition) {
      assert.strictEqual(actualRun, run); assert.strictEqual(actualPlan, plan); assert.strictEqual(actualRequest, request);
      assert.strictEqual(actualPins, pins); assert.strictEqual(actualExport, exported); assert.strictEqual(actualSource, source);
      assert.strictEqual(actualReceipt, receipt); assert.strictEqual(actualAdmission, admission); assert.strictEqual(actualDefinition, originalDefinition);
      events.push('artifact'); return artifactFailure === undefined ? acceptedRuntimeResult(artifact) : artifactFailedResult;
    }, clientProgramEffectModelUnitResultName: () => 'joined',
    clientProgramPrepareInstalledEffectModelUnitManifest(actualRun, actualPlan, actualRequest, invocation, actualArtifacts) {
      assert.strictEqual(actualRun, run); assert.strictEqual(actualPlan, plan); assert.strictEqual(actualRequest, request);
      assert.strictEqual(invocation, dependency.invocation); assert.deepEqual(actualArtifacts, [artifact]); events.push('manifest'); return acceptedRuntimeResult(manifest);
    }, clientProgramLocalEffectResultManifestCid: () => 'original-manifest', clientProgramLocalEffectResultManifestJson: () => '{}',
    clientProgramEffectLocalResultExportPreparation: actual => {assert.strictEqual(actual, exported); return exported;},
    clientProgramEffectInputExportCancelPreparation: actual => {assert.strictEqual(actual, exported); events.push('retire-export');},
    clientProgramEffectInputExportReleaseReceipt: actual => {assert.strictEqual(actual, receipt); events.push('retire-receipt');},
    clientProgramReleaseEffectModelUnitResults(actual) {assert.strictEqual(actual, pins); events.push('release-pin'); return release;},
    clientProgramBindInferResultArtifactInput(active, index, actualArtifact, actualManifest) {
      assert.equal(index, 0); assert.strictEqual(actualArtifact, artifact); assert.strictEqual(actualManifest, manifest); events.push('bind'); return acceptedRuntimeResult(undefined);
    },
  };
  const importing = {}, completed = {}, material = {};
  moon.clientProgramEffectModelUnitResultTask = actual => {assert.strictEqual(actual, pins); return 3;};
  moon.clientProgramBeginInstalledEffectModelUnitManagedExport = (r, p, q, c, actualPins, index, actualOutput, actualMaterial) => {
    assert.strictEqual(r, run); assert.strictEqual(p, plan); assert.strictEqual(q, request); assert.strictEqual(c, captured);
    assert.strictEqual(actualPins, pins); assert.equal(index, 0); assert.strictEqual(actualOutput, completed);
    assert.strictEqual(actualMaterial, material); events.push('import'); return acceptedRuntimeResult(importing);
  };
  moon.clientProgramEffectManagedInputAppend = (actual, row) => {
    assert.strictEqual(actual, importing); assert.equal(row, '{"left":"A","right":"B"}');
    events.push('append'); return acceptedRuntimeResult(undefined);
  };
  moon.clientProgramEffectManagedInputFinish = actual => {
    assert.strictEqual(actual, importing); events.push('finish-import'); return acceptedRuntimeResult({});
  };
  moon.clientProgramEffectModelUnitManagedExportOwner = (actual, index, imported) => {
    assert.strictEqual(actual, pins); assert.equal(index, 0); assert.strictEqual(imported, importing);
    events.push('managed-owner'); return acceptedRuntimeResult(exported);
  };
  moon.clientProgramEffectManagedInputCancel = actual => {assert.strictEqual(actual, importing); events.push('retire-import');};
  const physicalSource = task => {
    assert.equal(task, 3);
    return {completed, material, async withRows(emit, signal, commit) {
      assert.strictEqual(retained.imports[0], importing, 'retain original before the physical callback');
      events.push('physical-read');
      if (gate !== undefined) await gate;
      for (let row = 0; row < rowCount; row++) await emit('{"left":"A","right":"B"}');
      return commit();
    }};
  };
  if (projectArtifactKind !== undefined) moon.clientProgramEffectModelUnitResultArtifactIssueKind = result => {
    assert.strictEqual(result, artifactFailedResult); return projectArtifactKind();
  };
  if (projectKind !== undefined) moon.clientProgramEffectModelUnitResultExportIssueKind = result => {
    assert.strictEqual(result, failedResult); events.push('project-kind'); return projectKind();
  };
  moon.clientProgramInferOccurrenceCoordinates = actual => {
    assert.strictEqual(actual, occurrence); events.push('consumer-coordinates'); return coordinates;
  };
  const ports = {issuanceLimits() {},
    token(value) {if (value !== definition) throw new TypeError('Foreign publication contract'); definitionReads++; return originalDefinition;},
    localEffectDependencyTokens: dependencies, localEffectArtifactTokens: artifacts, localEffectManifestTokens: manifests,
    admissionToken: value => {assert.strictEqual(value, admission); return admission;},
    inspectLocalEffectArtifact: actual => {const value = Object.freeze({}); artifacts.set(value, actual); return value;}};
  const {prepareOriginalEffectSourceUnitResults: prepare, retireOriginalEffectUnitResults: retire,
    bindInferOriginalResultArtifact: bind} = createEffectUnitResultControls(moon, ports);
  const retained = {pins: undefined, exports: [], receipts: [], artifacts: [], manifest: undefined};
  return {events, pins, retained, retire, bind, definition, originalDefinition, definitionReads: () => definitionReads, release() {release = true;},
    prepare(current = () => {}, retainedCurrent = current, suppliedDefinition = definition) {return prepare(run, plan, request, captured, dependency, admission, suppliedDefinition, {}, retained, current, undefined, occurrence, physicalSource, undefined, retainedCurrent);}};
}

test('original upstream Result facade retains every issued original before the next fallible boundary', async () => {
  const f = originalUnitResultFacadeFixture();
  assert.strictEqual(await f.prepare(), f.retained);
  assert.deepEqual(f.events, ['pin', 'export', 'receipt', 'artifact', 'manifest']);
  f.bind({}, 0, f.retained.artifacts[0].artifact, f.retained.manifest);
  assert.throws(() => f.bind({}, 0, {...f.retained.artifacts[0].artifact}, f.retained.manifest), /ForeignInferResultArtifact/u);
  assert.equal(f.retire(f.retained), false);
  assert.strictEqual(f.retained.pins, f.pins, 'pending original pin remains with this same record');
  f.release(); assert.equal(f.retire(f.retained), true);
  assert.equal(f.retained.pins, undefined); assert.equal(f.retained.artifacts.length, 0);
});

test('original Source Unit export failure retains same cause and pins with actual consumer diagnostic', async () => {
  const cause = Object.assign(new Error('private message'), {code: 'MoonBitHostFailure', cause: {privateBody: true}});
  const f = originalUnitResultFacadeFixture({failure: cause, projectKind: () => 'export.completed.unavailable'});
  await assert.rejects(f.prepare(), actual => {
    assert.equal(actual.code, 'MoonBitHostFailure');
    assert.strictEqual(actual.cause, cause);
    assert.deepEqual(actual.primaryDiagnostic, {code: 'MoonBitHostFailure',
      phase: 'original_effect_source_unit_result_export', kind: 'export.completed.unavailable', task: 4, unit: 2, step: 5});
    assert(Object.isFrozen(actual.primaryDiagnostic));
    return true;
  });
  assert.deepEqual(f.events, ['pin', 'export', 'project-kind', 'consumer-coordinates']);
  assert.strictEqual(f.retained.pins, f.pins);
  assert.deepEqual(f.retained.exports, []);
  assert.equal(f.retire(f.retained), false);
  f.release(); assert.equal(f.retire(f.retained), true);
});

test('optional Source Unit export diagnostic never masks primary failure or invents occurrence', async () => {
  for (const mode of ['missing-projector', 'throwing-projector', 'missing-kind', 'invalid-task', 'invalid-unit', 'invalid-step']) {
    const cause = Object.assign(new Error('original'), {code: 'MoonBitHostFailure'});
    const coordinates = {_0: 4, _1: 2, _2: 5};
    if (mode === 'invalid-task') coordinates._0 = -1;
    if (mode === 'invalid-unit') coordinates._1 = 0.5;
    if (mode === 'invalid-step') coordinates._2 = 2147483648;
    const projectKind = mode === 'missing-projector' ? undefined : () => {
      if (mode === 'throwing-projector') throw new Error('optional');
      return mode === 'missing-kind' ? undefined : 'export.completed.unavailable';
    };
    const f = originalUnitResultFacadeFixture({failure: cause, projectKind, coordinates});
    await assert.rejects(f.prepare(), actual => {
      assert.equal(actual.code, 'MoonBitHostFailure');
      assert.strictEqual(actual.cause, cause);
      assert.equal(Object.hasOwn(actual, 'primaryDiagnostic'), false);
      return true;
    });
    assert.strictEqual(f.retained.pins, f.pins);
    assert.deepEqual(f.retained.exports, []);
    assert.equal(f.retire(f.retained), false);
  }
});

test('original upstream Result facade preserves partial custody when current throws undefined after pinning', async () => {
  const f = originalUnitResultFacadeFixture(); let calls = 0, failed = false, cause;
  try {await f.prepare(() => {if (++calls === 2) throw undefined;});} catch (error) {failed = true; cause = error;}
  assert.equal(failed, true); assert.strictEqual(cause, undefined);
  assert.deepEqual(f.events, ['pin']); assert.strictEqual(f.retained.pins, f.pins);
  assert.equal(f.retire(f.retained), false);
  f.release(); assert.equal(f.retire(f.retained), true);
  assert.equal(f.retained.pins, undefined);
});


// Execute the actual preconsumer control method with explicit nominal ports.
// The original output/scan/proof stand for Core handles, not fabricated normal
// execution, installed ABI, Source/Model work or physical cleanup evidence.
function earlierModelUnitFacadeFixture({lookupBodies = [], lookupFailure, refuseLookup = false} = {}) {
  const run = {}, plan = {}, request = {}, held = {}, compiled = {kind: 'infer'},
    rawCompiled = {}, definition = {}, graph = {}, retention = {}, scan = {}, receipt = {},
    proof = {}, acquired = {}, invocation = {}, dependencies = new WeakMap(), events = [];
  const retained = {pins: undefined, exports: [], receipts: [], artifacts: [], manifest: undefined};
  const quote = (r, e) => ({_0: BigInt(r), _1: BigInt(e)});
  const moon = {
    clientProgramPreconsumerModelUnitIdentityStartCapacity(h, c, d, g) {
      assert.strictEqual(h, held); assert.strictEqual(c, rawCompiled);
      assert.strictEqual(d, definition); assert.strictEqual(g, graph); return quote(3, 4);
    },
    clientProgramPreconsumerModelUnitIdentityStart() {events.push('start'); return acceptedRuntimeResult(scan);},
    clientProgramInferModelIdentityNextCapacity(actual) {assert.strictEqual(actual, scan); return quote(5, 6);},
    clientProgramInferModelIdentityAdvance(actual, quantum, r, e) {
      assert.strictEqual(actual, scan); assert.equal(quantum, 256); assert.equal(r, 5n); assert.equal(e, 6n);
      events.push('advance'); return acceptedRuntimeResult({_0: true});
    },
    clientProgramInferModelIdentityFinish(actual) {assert.strictEqual(actual, scan); events.push('receipt'); return acceptedRuntimeResult(receipt);},
    clientProgramPreconsumerModelUnitObservationCapacity(h, c, d, g, original) {
      assert.strictEqual(original, receipt); assert.strictEqual(h, held); return quote(7, 8);
    },
    clientProgramPrepareInstalledEffectModelUnitEvidence(r, p, q, h, c, d, g, original, originalRetention) {
      assert.strictEqual(r, run); assert.strictEqual(p, plan); assert.strictEqual(q, request); assert.strictEqual(h, held);
      assert.strictEqual(c, rawCompiled); assert.strictEqual(d, definition); assert.strictEqual(g, graph);
      assert.strictEqual(original, receipt); assert.strictEqual(originalRetention, retention);
      events.push('metadata'); return acceptedRuntimeResult(proof);
    },
    clientProgramPreconsumerModelUnitAcquiredEvidence(original) {assert.strictEqual(original, proof); return acceptedRuntimeResult(acquired);},
    clientProgramPreconsumerModelUnitDependencyBodies(original) {
      assert.strictEqual(original, proof);
      return acceptedRuntimeResult([{_0: 'local_model_observation', _1: 'model', _2: 'original-model'}]);
    },
    clientProgramOriginalModelAcquiredEffectSources: () => [],
    clientProgramOriginalModelAcquiredLookupDependencyBodies(original) {
      assert.strictEqual(original, acquired); events.push('lookup-bodies');
      if (refuseLookup) throw lookupFailure;
      return acceptedRuntimeResult(lookupBodies);
    },
    clientProgramOriginalModelAcquiredScopeImportBodies: () => [{_0: 'result_import_observation', _1: 'input', _2: 'original-input'}],
    clientProgramOriginalModelAcquiredEffectScope: () => 'original-scope',
    clientProgramEffectInputExportLogicalCid: () => 'outcome', clientProgramEffectInputExportSchemaCid: () => 'schema',
    clientProgramInferModelIdentityBody(actual, original) {assert.strictEqual(actual, scan); assert.strictEqual(original, receipt); return 'original-outcomes';},
    clientProgramEffectInputExportSchemaWire: () => 'original-schema',
    clientProgramOriginalModelAcquiredEffectInvocation: () => invocation,
    clientProgramInferModelIdentityReceiptCancel(original) {assert.strictEqual(original, receipt); events.push('retire-receipt');},
    clientProgramInferModelIdentityCancel(original) {assert.strictEqual(original, scan); events.push('retire-scan'); return false;},
  };
  const {prepareOriginalEffectModelUnitEvidence: prepare, retireOriginalEffectUnitResults: retire} =
    createEffectUnitResultControls(moon, {issuanceLimits() {}, compiledRunTokens: new WeakMap([[compiled, rawCompiled]]),
      token: value => value, localEffectDependencyTokens: dependencies});
  const growth = [];
  const operation = {growOriginalPublicationCapacity(r, e) {growth.push([r, e]); events.push('grow');}};
  return {events, scan, receipt, proof, invocation, retained, dependencies, growth, retire,
    prepare(current = () => {}) {return prepare(run, plan, request, held, compiled, definition,
      graph, 1, retention, [], operation, {maxWireBytes: 16384}, retained, current, 10n, 20n);}};
}

test('earlier Model facade backs and retains original scan receipt and semantic body before its later Unit', () => {
  const f = earlierModelUnitFacadeFixture(), value = f.prepare();
  assert.strictEqual(value.invocation, f.invocation);
  assert.strictEqual(f.retained.modelScan, f.scan); assert.strictEqual(f.retained.modelReceipt, f.receipt);
  assert.strictEqual(f.retained.modelOriginal, f.proof);
  assert.deepEqual(f.growth, [[13n, 24n], [15n, 26n], [22n, 34n]]);
  assert.strictEqual(f.dependencies.get(value).original, f.proof);
  assert.equal(f.dependencies.get(value).kind, 'preconsumer_model');
  assert(value.bodies.some(body => body.kind === 'relation_value' && body.wire === 'original-outcomes'));
  assert(value.bodies.some(body => body.kind === 'result_import_observation' && body.wire === 'original-input'));
  assert.equal(f.retire(f.retained), true);
  assert.deepEqual(f.events.slice(-2), ['retire-receipt', 'retire-scan']);
  assert.equal(f.retained.modelOriginal, undefined);
});

test('earlier Model facade forwards its retained keyed dependency closure before the later Unit', () => {
  const lookupBodies = Object.freeze([
    Object.freeze({_0: 'request_key_set', _1: 'keys', _2: '{"keys":"original"}'}),
    Object.freeze({_0: 'acquisition_relation', _1: 'lookup-relation', _2: '{"lookup":"original"}'}),
    Object.freeze({_0: 'lookup_evidence', _1: 'lookup-observation', _2: '{"observation":"original"}'}),
    Object.freeze({_0: 'source_contract', _1: 'lookup-source', _2: '{"source":"original"}'}),
    Object.freeze({_0: 'request_schema', _1: 'lookup-request', _2: '{"request":"original"}'}),
  ]);
  const f = earlierModelUnitFacadeFixture({lookupBodies}), value = f.prepare();
  assert.equal(f.events.filter(event => event === 'lookup-bodies').length, 1);
  for (const original of lookupBodies) {
    assert.deepEqual(value.bodies.find(body => body.cid === original._1),
      {kind: original._0, cid: original._1, wire: original._2});
  }
  assert.deepEqual(value.catalogBodies, lookupBodies.slice(3).map(original =>
    ({kind: original._0, cid: original._1, wire: original._2})));
  assert.strictEqual(f.dependencies.get(value).original, f.proof);
  assert.strictEqual(f.retained.modelReceipt, f.receipt);
  assert.equal(f.retire(f.retained), true);
});

test('earlier Model keyed closure refusal retains its original partials and first thrown failure', () => {
  for (const lookupFailure of [new Error('OriginalLookupClosureUnavailable'), undefined]) {
    const f = earlierModelUnitFacadeFixture({lookupFailure, refuseLookup: true});
    let failed = false, primary;
    try { f.prepare(); } catch (error) { failed = true; primary = error; }
    assert.equal(failed, true); assert.strictEqual(primary, lookupFailure);
    assert.equal(f.events.filter(event => event === 'lookup-bodies').length, 1);
    assert.strictEqual(f.retained.modelScan, f.scan);
    assert.strictEqual(f.retained.modelReceipt, f.receipt);
    assert.strictEqual(f.retained.modelOriginal, f.proof);
    assert.equal(f.retire(f.retained), true);
    assert.deepEqual(f.events.slice(-2), ['retire-receipt', 'retire-scan']);
    assert.equal(f.retained.modelOriginal, undefined);
  }
});

test('earlier Model facade keeps the same partial scan and receipt when current throws undefined', () => {
  const f = earlierModelUnitFacadeFixture(); let failed = false, cause;
  try { f.prepare(() => {if (f.retained.modelReceipt !== undefined) throw undefined;}); }
  catch (error) {failed = true; cause = error;}
  assert.equal(failed, true); assert.strictEqual(cause, undefined);
  assert.strictEqual(f.retained.modelScan, f.scan); assert.strictEqual(f.retained.modelReceipt, f.receipt);
  assert.equal(f.retained.modelOriginal, undefined); assert.equal(f.events.includes('metadata'), false);
  assert.equal(f.retire(f.retained), true);
  assert.deepEqual(f.events.slice(-2), ['retire-receipt', 'retire-scan']);
});


test('original managed Unit Result awaits the same physical bridge before artifact and retains it through cleanup', async () => {
  let release;
  const gate = new Promise(resolve => {release = resolve;});
  const f = originalUnitResultFacadeFixture({managed: true, gate});
  const pending = f.prepare();
  assert.deepEqual(f.events, ['pin', 'import', 'physical-read']);
  assert.equal(f.retained.artifacts.length, 0);
  release();
  assert.strictEqual(await pending, f.retained);
  assert.deepEqual(f.events, ['pin', 'import', 'physical-read', 'append', 'finish-import', 'managed-owner', 'receipt', 'artifact', 'manifest']);
  assert.equal(f.events.includes('export'), false, 'resident never enters the cell-only exporter');
  f.release(); assert.equal(f.retire(f.retained), true);
  assert.deepEqual(f.events.slice(-4), ['retire-export', 'retire-import', 'retire-receipt', 'release-pin']);
});

test('original managed Unit Result cancellation after physical await retains original bridge and no artifact', async () => {
  let release, retired = false;
  const gate = new Promise(resolve => {release = resolve;});
  const f = originalUnitResultFacadeFixture({managed: true, gate});
  const cause = new Error('cancelled-original');
  const pending = f.prepare(() => {if (retired) throw cause;});
  retired = true; release();
  await assert.rejects(pending, actual => actual === cause);
  assert.equal(f.retained.imports.length, 1);
  assert.equal(f.retained.artifacts.length, 0);
  assert.equal(f.events.includes('append'), false);
  f.release(); assert.equal(f.retire(f.retained), true);
});


test('original managed Unit full-current count is independent of row count and revocation blocks artifact', async () => {
  let expected;
  for (const rowCount of [1, 64]) {
    let full = 0, local = 0;
    const f = originalUnitResultFacadeFixture({managed: true, rowCount});
    await f.prepare(() => {full++;}, () => {local++;});
    expected ??= full;
    assert.equal(full, expected, 'no per-row full selection or Journal recheck');
    assert.equal(local, 2 * rowCount);
  }
  let revoked = false;
  const cause = new Error('OriginalCurrentLost');
  const f = originalUnitResultFacadeFixture({managed: true});
  await assert.rejects(f.prepare(() => {if (revoked) throw cause;}, () => {revoked = true;}), actual => actual === cause);
  assert.equal(f.retained.artifacts.length, 0);
});


test('original Source Unit artifact unwraps the same Plan definition holder and refuses equal copied admissions', async () => {
  const f = originalUnitResultFacadeFixture();
  assert.notStrictEqual(f.definition, f.originalDefinition);
  assert.deepEqual(f.definition, f.originalDefinition);
  await f.prepare();
  assert.equal(f.definitionReads(), 1);
  assert.equal(f.retained.artifacts.length, 1);
  for (const kind of ['copied', 'separate-raw']) {
    const original = originalUnitResultFacadeFixture();
    const supplied = kind === 'copied' ? {...original.definition} : {...original.originalDefinition};
    await assert.rejects(original.prepare(undefined, undefined, supplied), /Foreign publication contract/);
    assert.equal(original.retained.artifacts.length, 0);
    assert.equal(original.events.includes('artifact'), false);
  }
});

test('Source Unit artifact typed failure preserves same primary and partial original receipt', async () => {
  const cause = Object.assign(new Error('private error body'), {code: 'MoonBitHostFailure'});
  const f = originalUnitResultFacadeFixture({artifactFailure: cause,
    projectArtifactKind: () => 'run.foreign_original'});
  await assert.rejects(f.prepare(), actual => {
    assert.equal(actual.code, 'MoonBitHostFailure');
    assert.strictEqual(actual.cause, cause);
    assert.deepEqual(actual.primaryDiagnostic, {code: 'MoonBitHostFailure',
      phase: 'original_effect_source_unit_artifact', kind: 'run.foreign_original', task: 4, unit: 2, step: 5});
    return true;
  });
  assert.equal(f.retained.exports.length, 1);
  assert.equal(f.retained.receipts.length, 1);
  assert.equal(f.retained.artifacts.length, 0);
  f.release(); assert.equal(f.retire(f.retained), true);
});
