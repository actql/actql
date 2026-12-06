import {constructRequestDomain, createOrdinarySourceModelMaterials} from './ordinary-source-model-materials.mjs';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {types} from 'node:util';
import {parse} from 'acorn';
import {cleanupRequestInput} from '../local-node/request-preparation-adapter.mjs';
import {snapshotClientRequest} from '../../packages/client-wire/index.mjs';
import {connection, fixture as requestFixture, input, ok} from './request-preparation-parent.fixture.mjs';

// Execute the existing manager method with explicit Core original/phase ports.
// These cases do not supply physical Model/Content construction backing.
const source = readFileSync(new URL('./ordinary-source-managed.mjs', import.meta.url), 'utf8');
const managerHelpers = source.slice(source.indexOf('  function constructEffectMaterials('), source.indexOf('  const view = Object.freeze({'));
const start = source.indexOf('    async fundedPreparation(');
const end = source.indexOf('    issueEffectMaterials(', start);
assert(start >= 0 && end > start);
const method = source.slice(start, end).trim().replace(/,$/u, '');
const fail = code => {throw Object.assign(new Error(code), {code});};

function fixture({infers = [], serializations = [], acquisitions = 0, refusal,
  returned = true, foreign = false, retirementComplete = true} = {}) {
  const parent = {}, input = {}, request = {}, prepared = {}, inventory = {}, selected = {};
  const snapshot = {input: {}, parameters: {}}, calls = [];
  let selectedLive = false, returnFailure = returned === true ? undefined : returned;
  const same = (owner, receipt) => {assert.equal(owner, parent); assert.equal(receipt, input);};
  const moon = {
    clientProgramPrepareRequestNativeComputation(owner, receipt) {same(owner, receipt); calls.push('check');},
    clientProgramFinishRequestComputation(owner, receipt) {same(owner, receipt); calls.push('compile'); return 'effect_free';},
    clientProgramPrepareRequestProgramNormalization(owner, receipt) {same(owner, receipt);},
    clientProgramRequestProgramNormalizationIssueCode() {},
    clientProgramPrepareRequestProgramAuthoringContext(owner, receipt) {same(owner, receipt);return {};},
    clientProgramRequestProgramAuthoringContextIssueCode() {},
    clientProgramBorrowRequestProgramPlanInput(owner, receipt) {same(owner, receipt); calls.push('inventory'); return inventory;},
    clientProgramPreparationBorrowRead(holder) {
      assert(holder === inventory || holder === selected);
      return holder === selected && foreign ? {} : prepared;
    },
    clientProgramAcquisitionCount(actual) {assert.equal(actual, prepared); return acquisitions;},
    clientProgramComposedInferOccurrences(actual) {assert.equal(actual, prepared); calls.push('infer'); return infers;},
    clientProgramSerializationOccurrences(actual) {assert.equal(actual, prepared); calls.push('serialization'); return serializations;},
    clientProgramBorrowRequestModelPlanInput(owner, receipt) {
      same(owner, receipt); calls.push('model'); if (refusal) throw refusal;
      selectedLive = true; return selected;
    },
    clientProgramBorrowRequestContentPlanInput(owner, receipt) {
      same(owner, receipt); calls.push('content'); if (refusal) throw refusal;
      selectedLive = true; return selected;
    },
    clientProgramPreparationBorrowReturn(holder) {
      assert.equal(holder, inventory); assert(selectedLive, 'Select and retain the domain before returning inventory');
      calls.push('return-inventory');
      if (returnFailure !== undefined) throw returnFailure;
      return retirementComplete;
    },
    clientProgramPrepareRequestProgramModuleBody() {calls.push('ordinary-module');},
    clientProgramRequiresQueryTime: () => false,
    clientProgramRequestParametersOriginal: () => undefined,
  };
  const state = {parent, snapshot, context: {runtime: moon}};
  const producer = {receipt: input, request, kind: 'program', body: snapshot, preparation: state};
  const originals = {installation: {sequenceContractOriginal: {moon, admission: {}}}};
  const current = () => {};
  const producerForRequest = actual => {assert.equal(actual, request); return producer;};
  const checked = value => value;
  const checkedRequest = (_moon, value) => value;
  const {modelMaterials} = createOrdinarySourceModelMaterials({
    current, producerForRequest, fail, checked, checkedRequestProgramPreparation: checkedRequest,
    runtimeCore() {assert.fail('A newly funded Request cannot use the recovery runtime');},
  });
  const read = Function('current', 'producerForRequest', 'fail', 'originals', 'checked',
    'checkedRequestProgramPreparation', 'requestPreparationAvailable', 'reportCapacityRefusal', 'types', 'constructRequestDomain', 'modelMaterials',
    `const closing=false,closed=false;const pendingRunRegistrations=new Set();${managerHelpers}return ({${method}});`)(
    current, producerForRequest, fail, originals, checked, checkedRequest, () => true, () => {}, types, constructRequestDomain, modelMaterials);
  return {state, calls, inventory, selected, prepared, moon, parent, input, request,
    read: () => read.fundedPreparation(request),
    clearReturnFailure() {returnFailure = undefined;}};
}

async function withLiveDomainRequest({infers = [], serializations = [], acquisitions = 0, refusal,
  returnFailure, foreign = false, retirementComplete = true}, verify) {
  const original = input(), request = {}, prepared = {}, inventory = {}, selected = {};
  const f = await requestFixture({requestForPrepared(actual) {
    assert.strictEqual(actual, prepared);
    return request;
  }});
  const moon = f.context.runtime, live = new Set(), calls = [];
  f.originals.installation = {sequenceContractOriginal: {moon, admission: {}}};
  const receipt = f.view.beforeSourceSnapshot('program', original, {}, connection);
  const same = (owner, originalReceipt) => {
    assert.strictEqual(owner, f.parent);
    assert.strictEqual(originalReceipt, receipt);
  };
  let stopped = false;
  const finish = moon.clientProgramFinishRequestComputation;
  const abort = moon.clientProgramAbortRequestPreparation;
  moon.clientProgramPrepareRequestNativeComputation = (owner, originalReceipt) => {
    same(owner, originalReceipt);
    calls.push('check');
    return ok(undefined);
  };
  moon.clientProgramFinishRequestComputation = function (...args) {
    calls.push('compile');
    return Reflect.apply(finish, moon, args);
  };
  moon.clientProgramAbortRequestPreparation = function (parent) {
    assert.strictEqual(parent, f.parent);
    if (stopped) return ok(undefined);
    const result = Reflect.apply(abort, moon, [parent]);
    stopped = true;
    return result;
  };
  moon.clientProgramBorrowRequestProgramPlanInput = (owner, originalReceipt) => {
    same(owner, originalReceipt);
    calls.push('inventory');
    live.add(inventory);
    return ok(inventory);
  };
  moon.clientProgramPreparationBorrowRead = holder => {
    assert(live.has(holder));
    return holder === selected && foreign ? {} : prepared;
  };
  moon.clientProgramComposedInferOccurrences = actual => {
    assert.strictEqual(actual, prepared);
    calls.push('infer');
    return ok(infers);
  };
  moon.clientProgramSerializationOccurrences = actual => {
    assert.strictEqual(actual, prepared);
    calls.push('serialization');
    return serializations;
  };
  moon.clientProgramAcquisitionCount = actual => {
    assert.strictEqual(actual, prepared);
    return acquisitions;
  };
  const select = family => (owner, originalReceipt) => {
    same(owner, originalReceipt);
    calls.push(family);
    if (refusal !== undefined) throw refusal;
    live.add(selected);
    return ok(selected);
  };
  moon.clientProgramBorrowRequestModelPlanInput = select('model');
  moon.clientProgramBorrowRequestContentPlanInput = select('content');
  moon.clientProgramPreparationBorrowRetirementStarted = holder => live.has(holder);
  moon.clientProgramPreparationBorrowReturn = holder => {
    assert(live.delete(holder), 'Core consumes each original holder only once');
    if (holder === selected) {
      calls.push('return-selected');
      return ok(true);
    }
    assert.strictEqual(holder, inventory);
    calls.push('return-inventory');
    if (returnFailure !== undefined) throw returnFailure;
    return ok(retirementComplete);
  };
  moon.clientProgramRequestParametersOriginal = () => ok(undefined);
  const body = f.view.captureSourceSnapshot(receipt, {kind: 'program', input: original, parameters: {}}, snapshotClientRequest);
  f.view.bindSourceSnapshot(receipt, body);
  f.view.bindSourceRequest(receipt, body, request);
  try {
    await verify({calls, live, inventory, selected, prepared, moon, request, receipt, parent: f.parent, view: f.view,
      read: () => f.view.fundedPreparation(request),
      clearReturnFailure() {returnFailure = undefined;}});
  } finally {
    f.view.finishSourceProducer(receipt, 'returned');
    assert.equal((await f.view.close()).pending, false);
    assert.equal(live.size, 0, 'Original Request returned every remaining borrower');
  }
}

test('original INFER and Content inventory select their own constructor borrow before ordinary ModuleBody', async () => {
  for (const family of ['model', 'content']) {
    const options = family === 'model' ? {infers: [{}]} : {serializations: [{}], acquisitions: 1};
    await withLiveDomainRequest(options, async f => {
      for (let index = 0; index < 2; index++) assert.strictEqual((await f.read()).prepared, f.prepared);
      assert.deepEqual(f.calls, ['check', 'compile', 'inventory', 'infer', 'serialization', family, 'return-inventory']);
      assert.deepEqual([...f.live], [f.selected]);
    });
  }
});

test('domain selection refuses once and a consumed inventory return keeps its original parent failure', async () => {
  const refusal = new Error('original-domain-refusal');
  await withLiveDomainRequest({infers: [{}], refusal}, async f => {
    await assert.rejects(f.read(), error => error === refusal);
    await assert.rejects(f.read(), error => error === refusal);
    assert.deepEqual([...f.live], [f.inventory]);
    assert.equal(f.calls.filter(value => value === 'model').length, 1);
  });
  const returnFailure = new Error('original-inventory-return');
  await withLiveDomainRequest({serializations: [{}], acquisitions: 1, returnFailure}, async f => {
    await assert.rejects(f.read(), error => error === returnFailure);
    assert.deepEqual([...f.live], [f.selected]);
    f.clearReturnFailure();
    await assert.rejects(f.read(), error => error === returnFailure);
    assert.equal(f.calls.filter(value => value === 'content').length, 1);
  });
});

test('mixed inventory retains the Model constructor borrow and a foreign original still refuses before domain construction', async () => {
  await withLiveDomainRequest({infers: [{}], serializations: [{}]}, async f => {
    assert.strictEqual((await f.read()).prepared, f.prepared);
    assert.deepEqual([...f.live], [f.selected]);
    assert.deepEqual(f.calls, ['check', 'compile', 'inventory', 'infer', 'serialization', 'model', 'return-inventory']);
  });
  await withLiveDomainRequest({infers: [{}], foreign: true}, async f => {
    await assert.rejects(f.read(), {code: 'ForeignInstalledSourceProducer'});
    assert.deepEqual([...f.live], [f.inventory, f.selected]);
    assert(!f.calls.includes('return-inventory'));
  });
});

test('original Request cleanup consumes both borrows once and retries only the retained parent settlement', () => {
  const parent = {}, prepared = {}, inventory = {}, selected = {}, primary = new Error('original-settlement');
  const calls = [], consumed = new Set();
  let retired = 0;
  const state = {parent, holder: selected, inventoryHolder: inventory, prepared,
    compilationKind: 'effect_free', compilationFamily: 'model'};
  const ok = value => ({$tag: 1, _0: value});
  const moon = {
    clientProgramAbortRequestPreparation(owner) {
      assert.equal(owner, parent); calls.push('abort');
      return consumed.size === 2 ? ok() : {$tag: 0, _0: 'retained-original-borrows'};
    },
    clientProgramPreparationBorrowRetirementStarted(holder) {
      assert(holder === inventory || holder === selected); return true;
    },
    clientProgramPreparationBorrowReturn(holder) {
      assert(!consumed.has(holder), 'The original Core consumes each borrower before settlement');
      consumed.add(holder); calls.push(holder === inventory ? 'inventory' : 'selected');
      return holder === inventory ? ok(false) : {$tag: 0, _0: primary};
    },
  };
  state.context = {runtime: moon};
  const retire = actual => {assert.equal(actual, prepared); retired++;};
  assert.throws(() => cleanupRequestInput(state, retire), error => error.cause === primary || error === primary);
  assert.equal(state.inventoryHolder, undefined); assert.equal(state.holder, undefined);
  assert.equal(state.parent, parent); assert.equal(retired, 1);
  cleanupRequestInput(state, retire);
  assert.equal(state.parent, undefined); assert.equal(retired, 1);
  assert.deepEqual(calls, ['abort', 'inventory', 'selected', 'abort']);
});

test('a false original inventory return consumes that borrow while the selected Model owner remains live', async () => {
  await withLiveDomainRequest({infers: [{}], retirementComplete: false}, async f => {
    assert.strictEqual((await f.read()).prepared, f.prepared);
    assert.deepEqual([...f.live], [f.selected]);
    assert.deepEqual(f.calls, ['check', 'compile', 'inventory', 'infer', 'serialization', 'model', 'return-inventory']);
  });
});

async function withModelCompilerRequest(occurrences, exercise) {
  const f = await requestFixture(), moon = f.context.runtime;
  const prepared = {}, inventory = {}, holder = {}, request = {}, contracts = {};
  let holderReturns = 0;
  f.originals.installation = {sequenceContractOriginal: {moon, admission: contracts}};
  moon.clientProgramPrepareRequestNativeComputation = () => ok(undefined);
  moon.clientProgramBorrowRequestProgramPlanInput = () => ok(inventory);
  moon.clientProgramComposedInferOccurrences = () => ok(occurrences);
  moon.clientProgramBorrowRequestModelPlanInput = () => ok(holder);
  moon.clientProgramPreparationBorrowRead = original => {
    assert(original === inventory || original === holder);
    return prepared;
  };
  moon.clientProgramPreparationBorrowReturn = original => {
    assert(original === inventory || original === holder);
    if (original === holder) holderReturns++;
    return ok(original === holder);
  };
  moon.clientProgramPreparationBorrowRetirementStarted = original => {
    assert.strictEqual(original, holder);
    return true;
  };
  moon.clientProgramRequestParametersOriginal = () => ok(undefined);
  moon.clientProgramRequestProgramModuleIssueCode = () => undefined;
  const abort = moon.clientProgramAbortRequestPreparation;
  let aborted = false;
  moon.clientProgramAbortRequestPreparation = function(parent) {
    assert.strictEqual(parent, f.parent);
    if (aborted) return ok(undefined);
    const stopped = Reflect.apply(abort, moon, [parent]);
    aborted = true;
    return stopped;
  };
  const original = input();
  const receipt = f.view.beforeSourceSnapshot('program', original, {}, connection);
  const compile = graph => f.view.prepareModelCompilation(prepared, request, graph);
  const setCompiler = constructor => {
    const method = occurrences.length > 1 ? 'clientProgramPrepareRequestModelsCompilation' : 'clientProgramPrepareRequestModelCompilation';
    moon[method] = function(parent, actualReceipt, graph, admission) {
      assert.strictEqual(this, moon);
      assert.strictEqual(parent, f.parent);
      assert.strictEqual(actualReceipt, receipt);
      assert.strictEqual(admission, contracts);
      return ok(constructor(graph));
    };
  };
  const selectLastGraph = graph => {
    moon.clientProgramPrepareRequestModelGraph = () => ok(graph);
    assert.strictEqual(f.view.prepareModelGraph(prepared, request, occurrences.at(-1), {}), graph);
  };
  try {
    const body = f.view.captureSourceSnapshot(receipt, {kind: 'program', input: original, parameters: {}}, snapshotClientRequest);
    f.view.bindSourceSnapshot(receipt, body);
    f.view.bindSourceRequest(receipt, body, request);
    assert.strictEqual((await f.view.fundedPreparation(request)).prepared, prepared);
    await exercise({moon, compile, setCompiler, selectLastGraph, holderReturns: () => holderReturns});
  } finally {
    f.view.finishSourceProducer(receipt, 'returned');
    assert.equal((await f.view.close()).pending, false);
    assert.equal(holderReturns, 1);
  }
}

test('Request Model compilation retains one original artifact and graph without a second compile', async () => {
  const graph = {}, artifact = {};
  await withModelCompilerRequest([{}], ({compile, setCompiler}) => {
    let compiles = 0;
    setCompiler(original => {
      assert.strictEqual(original, graph);
      compiles++;
      return artifact;
    });
    assert.strictEqual(compile(graph), artifact);
    assert.strictEqual(compile(graph), artifact);
    assert.throws(() => compile({}), {code: 'ForeignInstalledSourceProducer'});
    assert.equal(compiles, 1);
  });
  await withModelCompilerRequest([{}], ({compile, setCompiler, holderReturns}) => {
    const failure = new Error('original-model-compiler');
    let attempts = 0;
    setCompiler(() => {attempts++; throw failure;});
    assert.throws(() => compile(graph), error => error === failure);
    assert.throws(() => compile(graph), error => error === failure);
    assert.equal(attempts, 1);
    assert.equal(holderReturns(), 0);
  });
});


function adoptionFixture(family, failure, {multiple = false} = {}) {
  const parent = {}, input = {}, request = {}, identity = {}, prepared = {}, holder = {};
  const plan = {}, scope = {}, value = {}, graph = multiple ? Object.freeze([{}, {}]) : {}, artifact = {}, original = {}, calls = [];
  const model = {graph, scope: undefined};
  const scopes = multiple ? [scope, {}] : undefined;
  if (multiple) {
    model.scopes = undefined;
    model.components = Object.freeze(graph.map(graph => ({graph, group: model, scope: undefined})));
  }
  const originals = {}, requirements = Object.freeze({attempts: 2});
  const state = {parent, prepared, holder, context: {}, original, compilationFamily: family,
    modelCompilation: artifact, modelGraph: graph};
  const producer = {request, receipt: input, preparation: state, liveRuns: 0};
  const runs = new WeakMap(), liveRuns = new Set();
  const moon = {
    clientProgramPreparationBorrowRead(actual) {assert.equal(actual, holder); return prepared;},
    clientProgramPrepareRequestModelReadScope(p, i, selected) {
      assert.equal(this, moon); assert.equal(p, parent); assert.equal(i, input); assert.equal(selected, plan);
      calls.push('scope'); return scope;
    },
    clientProgramCompleteRequestModelPreparation(p, i, selected) {
      assert.equal(this, moon); assert.equal(p, parent); assert.equal(i, input); assert.equal(selected, plan);
      assert.equal(model.scope, scope, 'The existing caller must retain Scope before completion');
      if (multiple) {
        assert.equal(model.scopes, scopes, 'Keep the same native return before any fallible complete');
        assert(Object.isFrozen(scopes), 'Keep each original Scope slot stable across completion/current callbacks');
        model.components.forEach((member, index) => assert.equal(member.scope, scopes[index]));
      }
      calls.push('complete'); if (failure) throw failure;
    },
    clientProgramAdoptRequestModelPreparation(p, id, originalScope) {
      assert.equal(this, moon); assert.equal(p, parent); assert.equal(id, identity); assert.equal(originalScope, scope);
      calls.push('adopt'); return value;
    },
    clientProgramCompleteRequestContentPreparation(p, i, id, selected) {
      assert.equal(this, moon); assert.equal(p, parent); assert.equal(i, input);
      assert.equal(id, identity); assert.equal(selected, plan); calls.push('complete');
      if (failure) throw failure;
    },
    clientProgramAdoptRequestContentPreparation(p, id) {
      assert.equal(this, moon); assert.equal(p, parent); assert.equal(id, identity); calls.push('adopt'); return value;
    },
  };
  if (multiple) {
    moon.clientProgramPrepareRequestModelsReadScopes = function(p, i, selected) {
      assert.equal(this, moon); assert.equal(p, parent); assert.equal(i, input); assert.equal(selected, plan);
      calls.push('scopes'); return scopes;
    };
    moon.clientProgramAdoptRequestModelsPreparation = function(p, id, originals) {
      assert.equal(this, moon); assert.equal(p, parent); assert.equal(id, identity); assert.equal(originals, scopes);
      calls.push('adopt-all'); return value;
    };
  }
  state.context.runtime = moon;
  const name = family === 'model' ? 'adoptModelPreparation' : 'adoptContentPreparation';
  const a = source.indexOf('    '+name+'('), b = source.indexOf('    adopt'+(family === 'model' ? 'Content' : 'Effect')+'Preparation(', a);
  assert(a >= 0 && b > a);
  const object = Function('current', 'callbacks', 'originals', 'producerForRequest', 'runs', 'liveRuns', 'fail', 'types', 'checked', 'constructRequestDomain',
    `const pendingRunRegistrations=new Set();${managerHelpers}return ({${source.slice(a,b).trim().replace(/,$/u,'')}});`)(() => {},
    {request(actualOriginals, actual) {assert.equal(actualOriginals, originals); assert.equal(actual, prepared); return request;},
      contentRequirements(actualOriginals, actual, selected) {
        assert.equal(actualOriginals, originals); assert.equal(actual, prepared); assert.equal(selected, plan);
        calls.push('requirements'); return requirements;
      }}, originals,
    actual => {assert.equal(actual, request); return producer;}, runs, liveRuns, fail, types, result => result, constructRequestDomain);
  return {state, model, plan, scope, scopes, value, calls, original, requirements, producer, runs, liveRuns, prepared,
    adoptModel: actual => object[name](prepared, identity, plan, actual),
    adopt: () => family === 'model' ? object[name](prepared, identity, plan, model) : object[name](prepared, identity, plan)};
}

test('Model handoff retains the original Scope before completion and adopts the same parent Request', () => {
  const f = adoptionFixture('model'), run = f.adopt();
  assert.equal(run.original, f.original); assert.equal(run.value, f.value); assert.equal(run.model, f.model);
  assert.equal(f.model.scope, f.scope); assert.equal(f.runs.get(f.prepared), run);
  assert(f.liveRuns.has(run)); assert.equal(f.producer.liveRuns, 1);
  assert.deepEqual(f.calls, ['scope', 'complete', 'adopt']);
  assert.equal(f.state.modelCompilation, undefined); assert.equal(f.state.modelPlan, undefined);
  const primary = new Error('original-model-completion'), g = adoptionFixture('model', primary);
  assert.throws(g.adopt, error => error === primary);
  assert.equal(g.model.scope, g.scope); assert.equal(g.state.modelPlan, g.plan);
  assert.throws(g.adopt, error => error === primary);
  assert.deepEqual(g.calls, ['scope', 'complete']); assert.equal(g.producer.liveRuns, 0);
});

test('keyed Content completion and adoption preserve the original parent and selected Plan on failure', () => {
  const f = adoptionFixture('content'), run = f.adopt();
  assert.equal(run.original, f.original); assert.equal(run.value, f.value); assert.equal(run.content, f.plan);
  assert.equal(run.required, f.requirements);
  assert.equal(f.runs.get(f.prepared), run); assert.equal(f.producer.liveRuns, 1);
  assert.deepEqual(f.calls, ['requirements', 'complete', 'adopt']); assert.equal(f.state.contentPlan, undefined);
  const primary = new Error('original-content-completion'), g = adoptionFixture('content', primary);
  assert.throws(g.adopt, error => error === primary);
  assert.equal(g.state.contentPlan, g.plan); assert.throws(g.adopt, error => error === primary);
  assert.deepEqual(g.calls, ['requirements', 'complete']); assert.equal(g.producer.liveRuns, 0);
});

test('Model Scope cannot be acquired for a copied graph or accessor-owned cleanup carrier', () => {
  const f = adoptionFixture('model');
  const proxy = new Proxy(f.model, {get() {assert.fail('Proxy carrier must not be observed');}});
  assert.throws(() => f.adoptModel(proxy), {code: 'ForeignInstalledSourceProducer'});
  assert.throws(() => f.adoptModel({...f.model, graph: {}}), {code: 'ForeignInstalledSourceProducer'});
  const accessor = {graph: f.model.graph, get scope() {assert.fail('Scope accessor must not be observed');}};
  assert.throws(() => f.adoptModel(accessor), {code: 'ForeignInstalledSourceProducer'});
  assert.deepEqual(f.calls, []); assert.equal(f.producer.liveRuns, 0);
});


// Extract the same private constructors and bookkeeping, with explicit native
// and current ports. No Common image or physical admission is supplied here.
function requestManagerMethods(names, ports) {
  const selected = [], helpers = [];
  const visit = node => {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'Property' && node.method && names.includes(node.key?.name)) selected.push(source.slice(node.start, node.end));
    if (node.type === 'FunctionDeclaration' && node.id?.name === 'registerRequestRun') {
      helpers.push(source.slice(node.start, node.end));
    }
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value && typeof value === 'object') visit(value);
    }
  };
  visit(parse(source, {ecmaVersion: 'latest', sourceType: 'module'}));
  assert.equal(selected.length, names.length);
  return Function(...Object.keys(ports), 'constructRequestDomain', `const pendingRunRegistrations = new Set();
    ${helpers.join('\n')} return ({${selected.join(',\n')}});`)(...Object.values(ports), constructRequestDomain);
}

function registrationFixture(family, {full = false} = {}) {
  const prepared = {}, request = {}, identity = {}, parent = {}, input = {}, holder = {}, value = {}, original = {};
  const plan = {}, graph = {}, model = {graph, scope: undefined}, scope = {}, calls = [];
  const state = {prepared, parent, holder, original, compilationKind: 'effect_free',
    compilationFamily: family === 'capture' ? 'pure' : family, acquisitionCount: family === 'capture' ? 1 : 0,
    modelGraph: graph, modelCompilation: {}, context: undefined};
  const producer = {request, receipt: input, preparation: state, liveRuns: 0};
  const runs = new WeakMap(), liveRuns = new Set(Array.from({length: full ? 4096 : 0}, () => ({})));
  let onAdopt, after;
  const nativeAdopt = () => {calls.push('adopt'); if (onAdopt) onAdopt(); return value;};
  const moon = {clientProgramPreparationBorrowRead: h => {assert.equal(h, holder); return prepared;},
    clientProgramRequestProgramModuleIssueCode() {}, clientProgramPrepareRequestCaptureModuleBody() {calls.push('module');},
    clientProgramAdoptRequestCapturePreparation: nativeAdopt, clientProgramAdoptRequestProgramPreparation: nativeAdopt,
    clientProgramPrepareRequestModelReadScope() {calls.push('scope'); return scope;},
    clientProgramCompleteRequestModelPreparation() {calls.push('complete');},
    clientProgramAdoptRequestModelPreparation: nativeAdopt,
    clientProgramCompleteRequestContentPreparation() {calls.push('complete');},
    clientProgramAdoptRequestContentPreparation: nativeAdopt};
  state.context = {runtime: moon};
  const ports = {current: () => {if (after) after();}, fail, types, runs, liveRuns,
    originals: {installation: {sequenceContractOriginal: {moon, admission: {}}}},
    callbacks: {request: () => request, contentRequirements: () => ({attempts: 1})},
    producerForRequest: r => r === request ? producer : undefined,
    checked: v => v, checkedRequestProgramPreparation: (_moon, v) => v,
    reportCapacityRefusal() {},
    originalTimedInvocation: () => undefined};
  const methods = requestManagerMethods(['adoptPreparation', 'adoptCapturePreparation', 'adoptModelPreparation', 'adoptContentPreparation'], ports);
  const invoke = () => family === 'pure' ? methods.adoptPreparation(prepared, request, identity)
    : family === 'capture' ? methods.adoptCapturePreparation(prepared, request, identity, () => {calls.push('plan'); return plan;})
    : family === 'model' ? methods.adoptModelPreparation(prepared, identity, plan, model)
    : methods.adoptContentPreparation(prepared, identity, plan);
  return {invoke, calls, state, producer, prepared, runs, liveRuns, value,
    onAdopt: f => {onAdopt = f;}, after: f => {after = f;}};
}

test('Request registration refuses every full or duplicate original before native adoption', () => {
  for (const family of ['pure', 'capture', 'model', 'content']) {
    const full = registrationFixture(family, {full: true});
    assert.throws(full.invoke, {code: 'ForeignInstalledSourceProducer'});
    assert(!full.calls.includes('adopt')); assert.equal(full.producer.liveRuns, 0);
    const duplicate = registrationFixture(family);
    duplicate.runs.set(duplicate.prepared, {});
    assert.throws(duplicate.invoke, {code: 'ForeignInstalledSourceProducer'});
    assert(!duplicate.calls.includes('adopt')); assert.equal(duplicate.producer.liveRuns, 0);
  }
});

test('Request registration owns the original returned Run before the next fallible current', () => {
  for (const family of ['pure', 'capture', 'model', 'content']) {
    const f = registrationFixture(family);
    f.onAdopt(() => assert.throws(f.invoke, {code: 'ForeignInstalledSourceProducer'}));
    const run = f.invoke();
    assert.equal(run.value, f.value); assert.equal(f.runs.get(f.prepared), run);
    assert(f.liveRuns.has(run)); assert.equal(f.producer.liveRuns, 1);
    assert.equal(f.calls.filter(v => v === 'adopt').length, 1);
    const primary = new Error('original current after adoption');
    f.after(() => {throw primary;}); assert.throws(f.invoke, error => error === primary);
    assert.equal(f.runs.get(f.prepared), run); assert(f.liveRuns.has(run));
  }
});

test('Request Model retains its constructor Plan before adoption current and preserves null or undefined failures', () => {
  for (const primary of [null, undefined]) {
    const prepared = {}, request = {}, parent = {}, input = {}, model = {graph: {}}, plan = {}, compilation = {};
    const state = {prepared, parent, compilationFamily: 'model'}, producer = {preparation: state, receipt: input};
    let object, constructions = 0;
    const view = {prepareModelCompilation: () => compilation,
      adoptModelPreparation() {assert.equal(state.modelPlan, plan); throw primary;}};
    object = requestManagerMethods(['prepareModelRun'], {current() {}, fail, view,
      producerForRequest: () => producer});
    const invoke = () => object.prepareModelRun(prepared, request, {}, model, (p, i, c) => {
      assert.deepEqual([p, i, c], [parent, input, compilation]); assert.equal(state.preparing, true);
      assert.throws(invoke, {code: 'ForeignInstalledSourceProducer'}); constructions++; return plan;
    });
    const capture = f => {let caught = false; try {f();} catch (cause) {caught = true; assert.equal(cause, primary);} assert(caught);};
    capture(invoke); assert.equal(state.modelPlan, plan); assert.equal(state.preparing, false);
    // The constructor body itself is covered separately; this continuation
    // proves that post-constructor adoption failure cannot lose its same Plan.
    assert.equal(constructions, 1);
  }
});

test('Request registration reserves the final live slot across another Request callback and releases only failed reservations', () => {
  for (const nativeFailure of [false, true]) {
    const prepared = [{}, {}], requests = [{}, {}], states = prepared.map(p => ({prepared: p, parent: {}, holder: {},
      compilationFamily: 'pure', acquisitionCount: 0, context: undefined}));
    const producers = states.map((state, i) => ({preparation: state, request: requests[i], liveRuns: 0}));
    const runs = new WeakMap(), liveRuns = new Set(Array.from({length: 4095}, () => ({})));
    let object, adopts = 0;
    const invoke = i => object.adoptPreparation(prepared[i], requests[i], {});
    const moon = {clientProgramAdoptRequestProgramPreparation(parent) {
      adopts++;
      if (parent === states[0].parent) {
        assert.throws(() => invoke(1), {code: 'ForeignInstalledSourceProducer'});
        if (nativeFailure) throw null;
      }
      return {};
    }};
    states.forEach(state => {state.context = {runtime: moon};});
    object = requestManagerMethods(['adoptPreparation'], {current() {}, fail, runs, liveRuns, reportCapacityRefusal() {},
      producerForRequest: request => producers[requests.indexOf(request)], originals: {installation: {}}, checked: v => v});
    if (nativeFailure) {
      let caught = false; try {invoke(0);} catch (cause) {caught = true; assert.equal(cause, null);} assert(caught);
      assert.equal(runs.get(prepared[0]), undefined); assert.equal(producers[0].liveRuns, 0);
    } else {
      const run = invoke(0); assert.equal(runs.get(prepared[0]), run); assert.equal(liveRuns.size, 4096);
      // Simulate the already checked bookkeeping release, not a physical ACK.
      liveRuns.delete(run); runs.delete(prepared[0]); producers[0].liveRuns--;
    }
    assert.equal(invoke(1), runs.get(prepared[1])); assert.equal(liveRuns.size, 4096); assert.equal(adopts, 2);
  }
});

test('Request synchronous constructor helper latches an original null or undefined failure and clears busy once', () => {
  for (const primary of [null, undefined]) {
    const prepared = {}, request = {}, state = {prepared, parent: {}, compilationFamily: 'model'};
    const producer = {preparation: state, receipt: {}}, model = {graph: {}};
    let compiles = 0, constructs = 0;
    const object = requestManagerMethods(['prepareModelRun'], {current() {}, fail, producerForRequest: () => producer,
      view: {prepareModelCompilation() {compiles++; return {};}, adoptModelPreparation() {assert.fail('No adoption after constructor refusal');}}});
    const invoke = () => object.prepareModelRun(prepared, request, {}, model, () => {
      constructs++; assert.equal(state.preparing, true); throw primary;
    });
    for (let i = 0; i < 2; i++) {
      let caught = false; try {invoke();} catch (cause) {caught = true; assert.equal(cause, primary);} assert(caught);
      assert.equal(state.preparing, false); assert.equal(state.preparationFailed, true); assert.equal(state.preparationFailure, primary);
    }
    assert.equal(compiles, 1); assert.equal(constructs, 1);
  }
});

// Actual manager compiler method; explicit Core ports qualify original-array
// forwarding and sticky cleanup, not native Graph/Scope/backing or normal ABI.
test('multiple Model graphs compile once on the same Request with their original ordered inventory', async () => {
  const first = {}, last = {}, graphs = Object.freeze([first, last]), artifact = {};
  await withModelCompilerRequest([{}, {}], ({moon, compile, setCompiler, selectLastGraph}) => {
    selectLastGraph(last);
    let compiles = 0;
    moon.clientProgramPrepareRequestModelCompilation = () => assert.fail('no single graph substitution');
    setCompiler(originals => {
      assert.strictEqual(originals, graphs);
      compiles++;
      return artifact;
    });
    assert.strictEqual(compile(graphs), artifact);
    assert.strictEqual(compile(graphs), artifact);
    assert.throws(() => compile(Object.freeze([first, last])), {code: 'ForeignInstalledSourceProducer'});
    assert.equal(compiles, 1);
  });
});

test('multiple Model compiler refusal stays on the same parent without a replacement compilation', async () => {
  const graphs = Object.freeze([{}, {}]);
  await withModelCompilerRequest([{}, {}], ({compile, setCompiler, selectLastGraph, holderReturns}) => {
    selectLastGraph(graphs[1]);
    let compiles = 0;
    setCompiler(originals => {
      assert.strictEqual(originals, graphs);
      compiles++;
      throw undefined;
    });
    for (let attempt = 0; attempt < 2; attempt++) {
      assert.throws(() => compile(graphs), cause => cause === undefined);
    }
    assert.equal(compiles, 1);
    assert.equal(holderReturns(), 0);
  });
});


test('complete Model handoff retains every original Scope before completion and adopts once', () => {
  const f = adoptionFixture('model', undefined, {multiple: true});
  const run = f.adopt();
  assert.equal(run.model, f.model); assert.equal(run.value, f.value);
  assert.equal(f.model.scopes, f.scopes);
  assert.deepEqual(f.model.components.map(member => member.scope), f.scopes);
  assert.equal(f.runs.get(f.prepared), run); assert.equal(f.producer.liveRuns, 1);
  assert.deepEqual(f.calls, ['scopes', 'complete', 'adopt-all']);
});

async function withLiveModelCompletion(exercise) {
  return withLiveDomainRequest({infers: [{}, {}], acquisitions: 2}, async f => {
    const {view, moon, request, prepared, receipt, parent} = f;
    const graph = Object.freeze([{}, {}]), plan = {}, compilation = {}, scopes = [{}, {}];
    const model = {graph, scope: undefined, scopes: undefined};
    model.components = Object.freeze(graph.map(member => ({graph: member, group: model, scope: undefined})));
    const primary = new Error('original complete Model failure'), calls = [];
    const samePlan = (owner, originalReceipt, selected) => {
      assert.strictEqual(owner, parent);
      assert.strictEqual(originalReceipt, receipt);
      assert.strictEqual(selected, plan);
    };
    moon.clientProgramRequestProgramModuleIssueCode = () => undefined;
    moon.clientProgramPrepareRequestModelsCompilation = (owner, originalReceipt, graphs) => {
      assert.strictEqual(owner, parent);
      assert.strictEqual(originalReceipt, receipt);
      assert.strictEqual(graphs, graph);
      return ok(compilation);
    };
    moon.clientProgramPrepareRequestModelsReadScopes = (...args) => {
      samePlan(...args);
      calls.push('scopes');
      return ok(scopes);
    };
    let observeCompletion;
    moon.clientProgramCompleteRequestModelPreparation = (...args) => {
      samePlan(...args);
      calls.push('complete');
      observeCompletion?.();
      throw primary;
    };
    moon.clientProgramAdoptRequestModelsPreparation = () => assert.fail('A refused completion cannot adopt');
    await f.read();
    assert.strictEqual(view.prepareModelCompilation(prepared, request, graph), compilation);
    await exercise({moon, view, request, prepared, parent, receipt, model, scopes, primary, calls,
      adopt: () => view.adoptModelPreparation(prepared, {}, plan, model),
      onComplete(observer) {observeCompletion = observer;}});
  });
}

test('complete Model handoff keeps all original Scopes and sticky completion failure without adoption', async () => {
  await withLiveModelCompletion(f => {
    assert.throws(f.adopt, error => error === f.primary);
    assert.strictEqual(f.model.scope, f.scopes[0]);
    assert.strictEqual(f.model.scopes, f.scopes);
    f.model.components.forEach((member, index) => assert.strictEqual(member.scope, f.scopes[index]));
    assert.throws(f.adopt, error => error === f.primary);
    assert.deepEqual(f.calls, ['scopes', 'complete']);
  });
});

test('Model Source coordinate projection retains the same checked Direct inventory through adoption without guessing Stage or input', async () => {
  const f = fixture({infers: [{}, {}], acquisitions: 2}); await f.read();
  const producer = {preparation: f.state, receipt: f.input}, coordinates = [[4, 1, 0], [6, 2, 1]];
  let selects = 0;
  f.moon.clientProgramRequestModelDirectSourceCoordinates = function(parent, input) {
    assert.equal(this, f.moon); assert.equal(parent, f.parent); assert.equal(input, f.input); selects++; return coordinates;
  };
  const start = source.indexOf('    modelSourceCoordinates(prepared, request) {'),
    end = source.indexOf('    selectDomainSourceInput(', start);
  assert(start > 0 && end > start);
  const api = Function('current', 'producerForRequest', 'checked', 'fail',
    'return ({'+source.slice(start, end).trim().replace(/,$/u, '')+'});')(
      () => {}, request => {assert.equal(request, f.request); return producer;}, value => value, fail);
  assert.equal(api.modelSourceCoordinates(f.prepared, f.request), coordinates);
  assert(Object.isFrozen(coordinates)); assert(coordinates.every(Object.isFrozen));
  f.state.adopting = true;
  assert.equal(api.modelSourceCoordinates(f.prepared, f.request), coordinates);
  assert.equal(selects, 1);
  assert.throws(() => api.modelSourceCoordinates({}, f.request), {code: 'ForeignInstalledSourceProducer'});
  f.state.prepared = undefined;
  assert.throws(() => api.modelSourceCoordinates(f.prepared, f.request), {code: 'ForeignInstalledSourceProducer'});
});
