// Actual private-map adapter with explicit compiler ports. These counters do
// not install a Source, Journal, physical Model or operational resource issuer.
import assert from 'node:assert/strict';
import test from 'node:test';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {borrowNodeModelFirstWriteRetention, installNodeValuesPlanFirstWrite, matchesNodeValuesFirstWritePlan}
  from './client-values-first-write.mjs';

function fixture({sourceFree = false, missing = false} = {}) {
  const prepared = {}, request = {}, environment = {}, graph = {}, raw = {}, definitionToken = {};
  const restoredPrepared = {}, restoredGraph = {}, restoredRaw = {}, materials = {};
  const restoredGraphs = [restoredGraph, {}], restoredExecutions = [{}, {}];
  const policy = Object.freeze({kind: 'data_policy', cid: sourceFree ? 'legacy-policy' : 'original-source-policy',
    wire: sourceFree ? '{"unknown_provenance":true}' : '{"classification":"internal","original_source":true}'});
  const tuple = value => value === undefined ? undefined : {_0: value.kind, _1: value.cid, _2: value.wire};
  const ok = value => ({$tag: 1, _0: value});
  let issues = 0, restores = 0, strictReads = 0, binds = 0;
  const moon = {
    strategyRemoteManagedOutputEvidenceKind: () => 'fixture',
    strategyPublicationAdmit: () => ok(definitionToken),
    strategyPublicationContractName: () => 'run_definition',
    strategyPublicationContractIdentityField: () => 'run_definition_cid',
    strategyPublicationContractIdentity: () => 'original-run',
    strategyPublicationContractJson: () => '{}',
    strategyRunEvidenceName: () => 'fixture',
    strategyRunEvidenceIdentity: () => 'evidence',
    strategyRunEvidenceJson: () => '{}',
    clientProgramCompileLocalInfer: (owner, selected) => {
      assert.strictEqual(owner, prepared); assert.strictEqual(selected, graph); return ok({});
    },
    clientProgramIssueTaskCompiledRun: () => ok(raw),
    clientProgramBindCompiledInferResultPolicy: (value, cid, wire) => {
      binds++;
      if (sourceFree && (cid !== policy.cid || wire !== policy.wire)) return {$tag: 0, _0: 'InvalidPolicy'};
      return ok(value);
    },
    clientProgramCompiledRunTemplate: () => ({}),
    clientProgramCompiledRunPlan: () => ({}),
    clientProgramCompiledRunPrepared: () => ({}),
    clientProgramCompiledRunAuthorization: () => ({}),
    clientProgramCompiledRunAdmission: () => ({}),
    clientProgramCompiledRunMatches: (value, owner) => value === raw && owner === prepared,
    clientProgramMatchesRequestIdentity: (owner, original) =>
      (owner === prepared || owner === restoredPrepared) && original === request,
    clientProgramCheckCompiledRunDefinition: (value, original) =>
      (value === raw || value === restoredRaw) && original === definitionToken,
    clientProgramCompiledRunSourceFreeResultPolicy: () => sourceFree ? tuple(policy) : undefined,
    clientProgramCompiledRunEvaluationPolicy: () => missing ? undefined : tuple(policy),
    clientProgramAdmitSourceFreeResultPolicyBody: () => { strictReads++; assert.fail('not an alternate policy issuer'); },
    clientProgramIssueInferRunMaterials: (value, original, env, parameters) => {
      issues++;
      assert.strictEqual(value, raw); assert.strictEqual(original, definitionToken);
      assert.strictEqual(env, environment); assert.equal(parameters, '{"threshold":1}');
      return ok('original-materials');
    },
    clientProgramAdmitInferRunMaterials: (wire, cid) => {
      restores++; assert.equal(wire, 'original-materials'); assert.equal(cid, 'original-run'); return ok(materials);
    },
    clientProgramInferRunMaterialsCompiled: value => { assert.strictEqual(value, materials); return ok(restoredRaw); },
    clientProgramInferRunMaterialsPrepared: () => restoredPrepared,
    clientProgramInferRunMaterialsGraph: () => restoredGraph,
  };
  const control = runtimeCore(moon).publicationControl;
  const limits = {maxWireBytes: 10000, maxNodes: 1000, maxDepth: 64};
  const definition = control.admit('run_definition', '{}', limits);
  const compiled = control.prepareCheckedClientCompiledRun(prepared, 'infer', {resultDataPolicy: policy}, graph);
  const evidence = {prepared: compiled.preparedEvidence.wire, authorization: compiled.authorization.wire};
  const capture = () => control.captureOriginalClientInferRun(compiled, prepared, definition, request,
    environment, '{"threshold":1}');
  const original = () => control.originalInferRunAdmissionEvidence(capture(), definition, request, evidence);
  const restore = saved => control.admitStoredClientInferRunOriginal(saved, definition, request, evidence,
    [false, false, true, false, false, false, false], limits);
  return {control, moon, policy, original, capture, restore, definition, request, prepared, compiled,
    raw, definitionToken, restoredPrepared, restoredGraph, restoredGraphs, restoredExecutions, restoredRaw, evidence,
    counts: () => ({issues, restores, strictReads, binds})};
}

test('Source-backed Infer captures and restores the original complete checked policy without source-free admission', () => {
  const f = fixture(), saved = f.original();
  assert.deepEqual(saved.resultPolicyOriginal, f.policy);
  assert.ok(Object.isFrozen(saved.resultPolicyOriginal));
  const restored = f.restore(saved);
  assert.strictEqual(restored.prepared, f.restoredPrepared);
  assert.strictEqual(restored.graph, f.restoredGraph);
  assert.strictEqual(restored.runDefinition, f.definition);
  assert.deepEqual(f.control.compiledInferEvaluationPolicy(restored.compiled), f.policy);
  assert.deepEqual(f.counts(), {issues: 1, restores: 1, strictReads: 0, binds: 2});
});

test('saved Source policy cannot change CID or wire or replace missing original facts with unknown', () => {
  const f = fixture(), saved = f.original();
  for (const policy of [
    {...f.policy, cid: 'foreign-policy'}, {...f.policy, wire: '{"classification":"public"}'},
    {kind: 'data_policy', cid: 'legacy-policy', wire: '{"unknown_provenance":true}'},
  ]) assert.throws(() => f.restore({...saved, resultPolicyOriginal: policy}), /Foreign Client original Infer Result policy/u);
  f.moon.clientProgramCompiledRunEvaluationPolicy = () => undefined;
  assert.throws(() => f.restore(saved), /Foreign Client original Infer Result policy/u);
});

test('missing checked Result policy refuses first admission before materials issuance', () => {
  const f = fixture({missing: true});
  assert.throws(f.capture, /Missing Client original Infer Result policy/u);
  assert.equal(f.counts().issues, 0);
});

test('saved policy uses the closed original shape and existing wire bound before reconstructing materials', () => {
  const f = fixture(), saved = f.original();
  for (const policy of [undefined, null, {}, {...f.policy, extra: true}, {...f.policy, kind: 'egress'},
    {...f.policy, wire: ''}, {...f.policy, wire: 'x'.repeat(10001)}, {...f.policy, cid: 1}]) {
    assert.throws(() => f.restore({...saved, resultPolicyOriginal: policy}), /Invalid Client original Infer Result policy/u);
  }
  assert.equal(f.counts().restores, 0);
});

test('legacy source-free Infer retains the strict binder and identical saved policy', () => {
  const f = fixture({sourceFree: true}), saved = f.original();
  assert.deepEqual(saved.resultPolicyOriginal, f.policy);
  f.restore(saved);
  assert.throws(() => f.restore({...saved, resultPolicyOriginal: {...f.policy, cid: 'replacement'}}),
    {code: 'RunHostResultPolicyRejected'});
});

test('policy projection still refuses copied compilation and foreign original request or evidence', () => {
  const f = fixture(), selected = f.capture();
  assert.throws(() => f.control.compiledInferEvaluationPolicy({...f.compiled}), /Foreign/u);
  assert.throws(() => f.control.originalInferRunAdmissionEvidence({...selected}, f.definition, f.request, f.evidence), /Foreign/u);
  assert.throws(() => f.control.originalInferRunAdmissionEvidence(selected, f.definition, {}, f.evidence), /Foreign/u);
  const saved = f.control.originalInferRunAdmissionEvidence(selected, f.definition, f.request, f.evidence);
  assert.throws(() => f.control.admitStoredClientInferRunOriginal(saved, f.definition, {}, f.evidence,
    [false, false, true, false, false, false, false], {maxWireBytes: 10000, maxNodes: 1000, maxDepth: 64}), /Foreign/u);
});

test('plural saved Infer preserves each opaque graph and execution in a copied ordered inventory', () => {
  const f = fixture();
  f.moon.clientProgramInferRunMaterialsGraphs = () => f.restoredGraphs;
  f.moon.clientProgramCompiledInferOriginals = (raw, prepared) => {
    assert.strictEqual(raw, f.restoredRaw);
    return prepared === f.restoredPrepared
      ? f.restoredGraphs.map((graph, index) => ({_0: graph, _1: f.restoredExecutions[index]}))
      : undefined;
  };
  const restored = f.restore(f.original());
  assert.ok(Object.isFrozen(restored.graph));
  assert.notStrictEqual(restored.graph, f.restoredGraphs);
  assert.deepEqual(restored.graph, f.restoredGraphs);
  const originals = f.control.checkedClientCompiledInferOriginals(
    restored.compiled, f.restoredPrepared, f.definition);
  assert.ok(Object.isFrozen(originals));
  originals.forEach((original, index) => {
    assert.ok(Object.isFrozen(original));
    assert.strictEqual(original.graph, f.restoredGraphs[index]);
    assert.strictEqual(original.execution, f.restoredExecutions[index]);
  });
  f.restoredGraphs.push({});
  assert.equal(restored.graph.length, 2, 'the Core projection cannot mutate retained outer membership');
  assert.equal(originals.length, 2);
  assert.throws(() => f.control.checkedClientCompiledInferOriginals(
    {...restored.compiled}, f.restoredPrepared, f.definition), /Foreign/u);
  assert.throws(() => f.control.checkedClientCompiledInferOriginals(
    restored.compiled, {}, f.definition), /Foreign/u);
});

test('plural original Infer projection refuses absent, boxed and malformed inventories', () => {
  const f = fixture(), restored = f.restore(f.original());
  const tuple = {_0: f.restoredGraphs[0], _1: f.restoredExecutions[0]};
  for (const invalid of [undefined, {$tag: 0}, {$tag: 1, _0: [tuple]},
    [], Array(129).fill(tuple), [{_0: tuple._0}], [{_1: tuple._1}]]) {
    f.moon.clientProgramCompiledInferOriginals = () => invalid;
    assert.throws(() => f.control.checkedClientCompiledInferOriginals(
      restored.compiled, f.restoredPrepared, f.definition),
    /Foreign Client original Infer preparation/u);
  }
});

test('saved Infer rejects missing, empty and oversized graph inventories before retaining a restored owner', () => {
  const f = fixture(), saved = f.original();
  for (const graphs of [undefined, [], [undefined], [null], Array(129).fill({})]) {
    f.moon.clientProgramInferRunMaterialsGraphs = () => graphs;
    assert.throws(() => f.restore(saved), /Foreign Client original Infer materials/u);
  }
});

test('recovered Model Scope forwards the same Request and opaque compiler originals with and without quantity limits', () => {
  const f = fixture(), parent = {}, input = {}, graphs = [{}, {}], bounds = [{}, {}], scopes = [{}, {}];
  const modelR = [10n, 20n], modelE = [3n, 4n], readR = [5n, 6n], readE = [7n, 8n];
  let entered = 0;
  const args = [parent, input, f.request, f.definition, f.prepared, f.compiled,
    graphs, bounds, modelR, modelE, readR, readE, 21, 22, 23];
  const expected = [parent, input, f.request, f.definitionToken, f.prepared, f.raw,
    graphs, bounds, modelR, modelE, readR, readE, 21, 22, 23];
  const assertCall = (actual, quantities = []) => {
    entered++; assert.equal(actual.length, expected.length + quantities.length);
    [...expected, ...quantities].forEach((value, index) => assert.strictEqual(actual[index], value));
    return {$tag: 1, _0: scopes};
  };
  f.moon.clientProgramPrepareRequestModelRecoveryReadScopes = (...actual) => assertCall(actual);
  f.moon.clientProgramPrepareRequestModelRecoveryReadScopesWithQuantities = (...actual) => assertCall(actual, [30n, 40n, 50n]);
  assert.strictEqual(f.control.prepareCheckedClientRequestModelRecoveryReadScopes(...args), scopes);
  assert.strictEqual(f.control.prepareCheckedClientRequestModelRecoveryReadScopes(...args,
    {tokens: 30n, costUnits: 40n, durationMs: 50n}), scopes);
  for (const [index, replacement] of [[5, {...f.compiled}], [4, {}], [3, {...f.definition}]]) {
    const foreign = [...args]; foreign[index] = replacement;
    assert.throws(() => f.control.prepareCheckedClientRequestModelRecoveryReadScopes(...foreign), /Foreign/u);
  }
  assert.equal(entered, 2, 'foreign wrappers never reach a native Scope issuer');
});

test('recovery Host and usage bindings unwrap only the retained Definition and preserve refusal or pending results', () => {
  const f = fixture(), parent = {}, input = {}, sources = [{}, {}], contracts = {}, providers = [{}, {}], dag = {};
  const ledger = {}, coordinates = Object.freeze([[0, 0, 0], [1, 0, 1]]);
  const nativeIssue = Object.freeze({issue: 'OriginalRequestRefused'});
  let open = 0, current = true;
  f.moon.clientProgramOpenRequestModelRecoveryHost = (...actual) => {
    open++;
    [parent, input, f.request, f.definitionToken, f.prepared, sources, contracts, 'values', 'fragment', 'ordered', providers]
      .forEach((value, index) => assert.strictEqual(actual[index], value));
    return open === 1 ? {$tag: 1, _0: undefined} : {$tag: 0, _0: nativeIssue};
  };
  f.moon.clientProgramRequestModelRecoveryUsageIsolated = (...actual) => {
    [parent, input, f.request, f.definitionToken, dag]
      .forEach((value, index) => assert.strictEqual(actual[index], value));
    return current;
  };
  f.moon.clientProgramRequestModelRecoveryLedger = (...actual) => {
    [parent, input, f.request, f.definitionToken]
      .forEach((value, index) => assert.strictEqual(actual[index], value));
    return {$tag: 1, _0: ledger};
  };
  f.moon.clientProgramRequestModelRecoverySourceCoordinates = (...actual) => {
    [parent, input, f.request, f.definitionToken, f.prepared]
      .forEach((value, index) => assert.strictEqual(actual[index], value));
    return {$tag: 1, _0: coordinates};
  };
  const args = [parent, input, f.request, f.definition, f.prepared, sources, contracts, 'values', 'fragment', 'ordered', providers];
  assert.strictEqual(f.control.openCheckedClientRequestModelRecoveryHost(...args), undefined);
  assert.throws(() => f.control.openCheckedClientRequestModelRecoveryHost(...args), error =>
    error.code === 'MoonBitHostFailure' && error.cause === nativeIssue);
  assert.equal(f.control.checkedClientRequestModelRecoveryUsageIsolated(parent, input, f.request, f.definition, dag), true);
  current = false;
  assert.equal(f.control.checkedClientRequestModelRecoveryUsageIsolated(parent, input, f.request, f.definition, dag), false);
  assert.strictEqual(f.control.checkedClientRequestModelRecoveryLedger(parent, input, f.request, f.definition), ledger);
  assert.strictEqual(f.control.checkedClientRequestModelRecoverySourceCoordinates(
    parent, input, f.request, f.definition, f.prepared), coordinates);
  assert.throws(() => f.control.openCheckedClientRequestModelRecoveryHost(...args.map((value, index) =>
    index === 3 ? {...f.definition} : value)), /Foreign/u);
  assert.equal(open, 2);
});

test('recovery material reservation binds the same native Definition used by later ledger and Scope calls', () => {
  const f = fixture(), parent = {}, input = {}, wireAt = () => 'same original material';
  let reservations = 0;
  f.moon.clientProgramReserveRequestModelRecoveryMaterials = (...actual) => {
    reservations++;
    [parent, input, f.request, f.definitionToken, 1, wireAt, 2]
      .forEach((value, index) => assert.strictEqual(actual[index], value));
    assert.notStrictEqual(actual[3], f.definition, 'the JS facade is not the physical original');
    return {$tag: 1, _0: undefined};
  };
  assert.equal(f.control.reserveCheckedClientRequestModelRecoveryMaterials(
    parent, input, f.request, f.definition, 1, wireAt, 2), undefined);
  assert.throws(() => f.control.reserveCheckedClientRequestModelRecoveryMaterials(
    parent, input, f.request, {...f.definition}, 1, wireAt, 2), /Foreign/u);
  assert.equal(reservations, 1);
});

test('installed Infer capture requires the same Request material constructor without standalone fallback', () => {
  const f = fixture(), parent = {}, input = {};
  const original = {}, compilation = {};
  let calls = 0, borrowed = 0;
  f.moon.clientProgramRequestProgramCompilationOriginal = (p, i) => {
    assert.strictEqual(p, parent); assert.strictEqual(i, input);
    borrowed++;
    return compilation;
  };
  f.moon.clientProgramIssueRequestInferRunMaterials = (p, i, request, compiled, definition) => {
    assert.strictEqual(p, parent); assert.strictEqual(i, input);
    assert.strictEqual(request, f.request);
    assert.strictEqual(compiled, f.raw); assert.strictEqual(definition, f.definitionToken);
    calls++; return {$tag: 1, _0: {_0: original, _1: 'original-materials'}};
  };
  const capture = () => f.control.captureOriginalClientInferRun(f.compiled, f.prepared,
    f.definition, f.request, undefined, undefined, {parent, input});
  assert.strictEqual(capture(), original);
  assert.equal(f.control.originalInferRunAdmissionEvidence(original, f.definition, f.request, f.evidence).materialsWire,
    'original-materials');
  assert.throws(() => f.control.originalInferRunAdmissionEvidence({}, f.definition, f.request, f.evidence), /Foreign/u);
  const journalCompilation = (material, prepared = f.prepared, compiled = f.compiled,
    definition = f.definition, request = f.request) =>
    f.control.withNodeValuesFirstWriteOriginals(compiled, definition, f.definition,
      (_compiled, _definition, _retention, borrowed) => borrowed, {material, prepared, request});
  assert.strictEqual(journalCompilation(original), compilation);
  assert.throws(() => journalCompilation({...original}), /Foreign/u);
  assert.throws(() => journalCompilation(original, {}), /Foreign/u);
  assert.throws(() => journalCompilation(original, f.prepared, {...f.compiled}), /Foreign/u);
  assert.throws(() => journalCompilation(original, f.prepared, f.compiled, {...f.definition}), /Foreign/u);
  assert.throws(() => journalCompilation(original, f.prepared, f.compiled, f.definition, {}), /Foreign/u);
  assert.equal(calls, 1);
  assert.equal(borrowed, 1);
  assert.equal(f.counts().issues, 0);
  assert.throws(() => journalCompilation(f.capture()), /Foreign/u);
  assert.equal(borrowed, 1);
  delete f.moon.clientProgramIssueRequestInferRunMaterials;
  assert.throws(capture, /Missing Client original Infer material reservation/u);
  assert.equal(f.counts().issues, 1);
  assert.equal(borrowed, 1);
});

// Exercise the real transport with observable Common and Store callbacks. The
// MoonBit and physical SQLite tests separately keep the actual row contracts.
test('Model first Write receives its held compilation and funds its materials before staging', () => {
  const f = fixture(), parent = {}, inputReceipt = {};
  const material = {}, compilation = {}, staged = {}, managedRun = {};
  const policy = {original: {}, dataPolicyCid: `sha256:${'7'.repeat(64)}`};
  const paidMaterials = {};
  const ok = value => ({$tag: 1, _0: value});
  f.moon.clientProgramIssueRequestInferRunMaterials = () => ok({_0: material, _1: 'original-materials'});
  f.moon.clientProgramRequestProgramCompilationOriginal = () => compilation;
  const original = f.control.captureOriginalClientInferRun(f.compiled, f.prepared,
    f.definition, f.request, undefined, undefined, {parent, input: inputReceipt});
  const startedAt = '2026-11-30T00:00:00.000Z';
  const plan = Object.freeze({kind: 'infer', compiled: f.compiled, runDefinition: f.definition,
    requestIdentity: f.request, createdAt: startedAt, originalInferRun: original});
  let writes = 0, mutations = 0, permits = false, preparations = 0, issues = 0, rebinds = 0;
  const publishedRetention = Object.freeze({identity: 'source-retention', wire: 'source-contract'});
  const body = new Uint8Array([1]);
  const rows = {
    matchExact: () => true,
    insert({namespace, key}, bytes) {
      assert.deepEqual([namespace, key, bytes], ['client_task_run_materials', 'model-original', body]);
      mutations++;
    },
  };
  Object.assign(f.moon, {
    clientProgramAcquisitionCount(prepared) {
      assert.strictEqual(prepared, f.prepared);
      return 2;
    },
    clientProgramPublicationDataPolicyCid(prepared) {
      assert.strictEqual(prepared, f.prepared);
      return f.policy.cid;
    },
    clientProgramIssueNodeValuesInstalledRetention(owner, prepared, request, installed, issuedAt) {
      assert.strictEqual(owner, managedRun);
      assert.strictEqual(prepared, f.prepared);
      assert.strictEqual(request, f.request);
      assert.strictEqual(installed, policy.original);
      assert.equal(issuedAt, startedAt);
      issues++;
      return ok(f.definitionToken);
    },
    clientAdmitNodeValuesOriginal(prepared, compile, artifact, definition, request, _intent, _reference, _scope, started,
      _low, _high, _authenticate, _read, _fund, _current, infer, planView, terminal, capturedTask) {
      assert.strictEqual(prepared, f.prepared);
      assert.strictEqual(compile, f.raw);
      assert.strictEqual(artifact, compilation);
      assert.strictEqual(definition, f.definitionToken);
      assert.strictEqual(request, f.request);
      assert.equal(started, startedAt);
      assert.strictEqual(infer, material);
      assert.deepEqual([planView, terminal, capturedTask], [undefined, undefined, undefined]);
      return ok({});
    },
    clientPrepareNodeModelFirstWriteMaterials(owner, prepared, request, selected, current) {
      assert.strictEqual(owner, managedRun);
      assert.strictEqual(prepared, f.prepared);
      assert.strictEqual(request, f.request);
      assert.strictEqual(selected, material);
      assert.equal(current(), true);
      preparations++;
      return permits ? ok(paidMaterials) : {$tag: 0, _0: 'CapacityExceeded'};
    },
    clientPrepareNodeValuesFirstWrite(_admitted, selected, retention, _binding, _records, _read,
      _header, _fund, current, materials) {
      assert.strictEqual(selected, policy.original);
      assert.strictEqual(retention, f.definitionToken);
      assert.strictEqual(materials, paidMaterials);
      assert.equal(current(), true);
      return ok(staged);
    },
    clientVisitNodeValuesFirstWriteStorage(selected, _guard, mutate) {
      assert.strictEqual(selected, staged);
      return mutate('client_task_run_materials', 'model-original', false, 0, 0, body);
    },
    clientConfirmNodeValuesFirstWrite() { assert.fail('unexpected reconciliation'); },
  });
  const journal = {
    store: {
      writeStamped(consume) { writes++; return consume(rows); },
      read() { assert.fail('unexpected read after a denied initial preparation'); },
    },
    epoch: {},
    withPublisherInstallation(_, consume) { return consume({}, policy); },
  };
  const control = {...f.control,
    rebindAcceptedModelResultRetention(owner, prepared, request, first, effectivePolicy) {
      assert.strictEqual(owner, managedRun);
      assert.strictEqual(prepared, f.prepared);
      assert.strictEqual(request, f.request);
      assert.strictEqual(first, staged);
      assert.equal(effectivePolicy, f.policy.cid);
      rebinds++;
      return publishedRetention;
    }};
  const firstWrite = installNodeValuesPlanFirstWrite(f.moon, journal, control);
  const admission = {prepared: f.prepared, request: f.request, managedRun, installedPolicy: policy,
    maxRecords: 4, submissionObservedAt: 1000n, current: () => true,
    selectPublicationBinding: () => ({}), fundBody: () => true, fundDecode: () => true,
    fundConstruction: () => true};
  assert.throws(() => firstWrite.model({...plan, originalInferRun: {...material}}, admission), /Foreign/u);
  assert.throws(() => firstWrite.model(plan, {...admission, installedPolicy: {...policy}}), /PlanUnavailable/u);
  const actualPolicy = f.moon.clientProgramCompiledRunEvaluationPolicy;
  f.moon.clientProgramCompiledRunEvaluationPolicy = () => ({_0: 'data_policy', _1: policy.dataPolicyCid, _2: '{}'});
  assert.throws(() => firstWrite.model(plan, admission), /FirstWritePolicyMismatch/u);
  f.moon.clientProgramCompiledRunEvaluationPolicy = actualPolicy;
  const actualSourcePolicy = f.moon.clientProgramPublicationDataPolicyCid;
  f.moon.clientProgramPublicationDataPolicyCid = () => undefined;
  assert.throws(() => firstWrite.model(plan, admission), /FirstWritePolicyMismatch/u);
  f.moon.clientProgramPublicationDataPolicyCid = actualSourcePolicy;
  assert.deepEqual([writes, issues, preparations], [0, 0, 0]);
  const denied = Object.freeze({...plan});
  let capacityFailure;
  assert.throws(() => firstWrite.model(denied, admission), error => {
    capacityFailure = error;
    return error.code === 'MoonBitHostFailure' && error.cause === 'CapacityExceeded';
  });
  assert.throws(() => borrowNodeModelFirstWriteRetention(denied, managedRun, f.prepared, f.request), /PlanUnavailable/u);
  assert.deepEqual([writes, mutations, issues, preparations], [0, 0, 1, 1]);
  permits = true;
  assert.throws(() => firstWrite.model(denied, admission), error => error === capacityFailure);
  assert.deepEqual([writes, mutations, issues, preparations], [0, 0, 1, 1]);
  const borrow = (owner = managedRun, prepared = f.prepared, request = f.request) =>
    borrowNodeModelFirstWriteRetention(plan, owner, prepared, request);
  const accepted = firstWrite.model(plan, admission);
  assert.strictEqual(accepted, staged);
  assert.equal(matchesNodeValuesFirstWritePlan(accepted, plan, f.request), true);
  assert.equal(matchesNodeValuesFirstWritePlan(accepted, {...plan}, f.request), false);
  assert.equal(rebinds, 0);
  assert.equal(borrow().dataPolicyCid, f.policy.cid);
  assert.strictEqual(borrow().forPublication(), publishedRetention);
  assert.strictEqual(borrow().forPublication(), publishedRetention);
  assert.equal(rebinds, 1);
  assert.throws(() => borrow({}, f.prepared, f.request), /PlanUnavailable/u);
  assert.throws(() => borrow(managedRun, {}, f.request), /PlanUnavailable/u);
  assert.throws(() => borrow(managedRun, f.prepared, {}), /PlanUnavailable/u);
  assert.throws(() => firstWrite.model(plan, admission), /PlanUnavailable/u);
  assert.deepEqual([writes, mutations, issues, preparations], [1, 1, 2, 2]);
});
