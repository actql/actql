import {constructRequestDomain} from './ordinary-source-model-materials.mjs';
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
const fail = code => {throw Object.assign(new Error(code), {code});};

async function withLiveDomainRequest({infers = [], serializations = [], acquisitions = 0, refusal,
  returnFailure, foreign = false, retirementComplete = true}, verify) {
  const original = input(), request = {}, prepared = {}, inventory = {}, selected = {};
  const f = await requestFixture({requestForPrepared(actual) {
    assert.strictEqual(actual, prepared);
    return request;
  }});
  const moon = f.context.runtime, live = new Set(), calls = [];
  f.originals.installation = {sequenceContractOriginal: {moon, admission: {}, contracts: {values: "", expression: "", ordered: ""}}};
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
      get original() {return f.original;},
      read: () => f.view.fundedPreparation(request),
      clearReturnFailure() {returnFailure = undefined;}});
  } finally {
    f.view.finishSourceProducer(receipt, 'returned');
    assert.equal((await f.view.close()).pending, false);
    assert.equal(live.size, 0, 'Original Request returned every remaining borrower');
  }
}

function assertModelSourceSelection(f, selected) {
  const coordinates = [[0, 0, 0]];
  let projections = 0;
  f.moon.clientProgramRequestModelDirectSourceCoordinates = (parent, receipt) => {
    assert.strictEqual(parent, f.parent);
    assert.strictEqual(receipt, f.receipt);
    projections++;
    return ok(coordinates);
  };
  assert.strictEqual(f.view.modelSourceCoordinates(f.prepared, f.request), selected ? coordinates : undefined);
  assert.equal(projections, selected ? 1 : 0);
}

test('original INFER and Content inventory select their own constructor borrow before ordinary ModuleBody', async () => {
  for (const family of ['model', 'content']) {
    const options = family === 'model' ? {infers: [{}]} : {serializations: [{}], acquisitions: 1};
    await withLiveDomainRequest(options, async f => {
      for (let index = 0; index < 2; index++) assert.strictEqual((await f.read()).prepared, f.prepared);
      assert.deepEqual(f.calls, ['check', 'compile', 'inventory', 'infer', 'serialization', family, 'return-inventory']);
      assert.deepEqual([...f.live], [f.selected]);
      assertModelSourceSelection(f, family === 'model');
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
    assertModelSourceSelection(f, true);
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
    assert.strictEqual((await f.read()).prepared, f.prepared);
    assertModelSourceSelection(f, true);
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


function contentAdoptionFixture(failure) {
  const parent = {}, input = {}, request = {}, identity = {}, prepared = {}, holder = {};
  const plan = {}, value = {}, original = {}, calls = [];
  const originals = {}, requirements = Object.freeze({attempts: 2});
  const state = {parent, prepared, holder, context: {}, original, compilationFamily: 'content'};
  const producer = {request, receipt: input, preparation: state, liveRuns: 0};
  const runs = new WeakMap(), liveRuns = new Set();
  const moon = {
    clientProgramPreparationBorrowRead(actual) {assert.equal(actual, holder); return prepared;},
    clientProgramCompleteRequestContentPreparation(p, i, id, selected) {
      assert.equal(this, moon); assert.equal(p, parent); assert.equal(i, input);
      assert.equal(id, identity); assert.equal(selected, plan); calls.push('complete');
      if (failure) throw failure;
    },
    clientProgramAdoptRequestContentPreparation(p, id) {
      assert.equal(this, moon); assert.equal(p, parent); assert.equal(id, identity); calls.push('adopt'); return value;
    },
  };
  state.context.runtime = moon;
  const a = source.indexOf('    adoptContentPreparation('), b = source.indexOf('    adoptEffectPreparation(', a);
  assert(a >= 0 && b > a);
  const object = Function('current', 'callbacks', 'originals', 'producerForRequest', 'runs', 'liveRuns', 'fail', 'types', 'checked', 'constructRequestDomain',
    `const pendingRunRegistrations=new Set();${managerHelpers}return ({${source.slice(a,b).trim().replace(/,$/u,'')}});`)(() => {},
    {request(actualOriginals, actual) {assert.equal(actualOriginals, originals); assert.equal(actual, prepared); return request;},
      contentRequirements(actualOriginals, actual, selected) {
        assert.equal(actualOriginals, originals); assert.equal(actual, prepared); assert.equal(selected, plan);
        calls.push('requirements'); return requirements;
      }}, originals,
    actual => {assert.equal(actual, request); return producer;}, runs, liveRuns, fail, types, result => result, constructRequestDomain);
  return {state, plan, value, calls, original, requirements, producer, runs, liveRuns, prepared,
    adopt: () => object.adoptContentPreparation(prepared, identity, plan)};
}

test('keyed Content completion and adoption preserve the original parent and selected Plan on failure', () => {
  const f = contentAdoptionFixture(), run = f.adopt();
  assert.equal(run.original, f.original); assert.equal(run.value, f.value); assert.equal(run.content, f.plan);
  assert.equal(run.required, f.requirements);
  assert.equal(f.runs.get(f.prepared), run); assert.equal(f.producer.liveRuns, 1);
  assert.deepEqual(f.calls, ['requirements', 'complete', 'adopt']); assert.equal(f.state.contentPlan, undefined);
  const primary = new Error('original-content-completion'), g = contentAdoptionFixture(primary);
  assert.throws(g.adopt, error => error === primary);
  assert.equal(g.state.contentPlan, g.plan); assert.throws(g.adopt, error => error === primary);
  assert.deepEqual(g.calls, ['requirements', 'complete']); assert.equal(g.producer.liveRuns, 0);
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
    clientProgramRequestProgramModuleIssueCode() {},
    clientProgramPrepareAndAdoptRequestCapture(_parent, _input, _prepared, _request, _admission,
      _values, _fragment, _ordered, _retained, _timed, readInventory, _invoke, current) {
      assert.equal(readInventory(), plan);
      current();
      calls.push('module');
      return nativeAdopt();
    },
    clientProgramAdoptRequestProgramPreparation: nativeAdopt,
    clientProgramPrepareRequestModelReadScope() {calls.push('scope'); return scope;},
    clientProgramCompleteRequestModelPreparation() {calls.push('complete');},
    clientProgramAdoptRequestModelPreparation: nativeAdopt,
    clientProgramCompleteRequestContentPreparation() {calls.push('complete');},
    clientProgramAdoptRequestContentPreparation: nativeAdopt};
  state.context = {runtime: moon};
  const ports = {current: () => {if (after) after();}, fail, types, runs, liveRuns,
    originals: {installation: {sequenceContractOriginal: {moon, admission: {}, contracts: {values: "", expression: "", ordered: ""}}}},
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

test('Request synchronous constructor preserves null or undefined failure and rejects reentry', async () => {
  for (const primary of [null, undefined]) {
    await withLiveDomainRequest({infers: [{}]}, async f => {
      const model = {graph: {}, scope: undefined}, compilation = {};
      let compiles = 0, constructs = 0;
      f.moon.clientProgramRequestProgramModuleIssueCode = () => undefined;
      f.moon.clientProgramPrepareRequestModelCompilation = (parent, receipt, graph) => {
        assert.strictEqual(parent, f.parent);
        assert.strictEqual(receipt, f.receipt);
        assert.strictEqual(graph, model.graph);
        compiles++;
        return ok(compilation);
      };
      f.moon.clientProgramPrepareRequestModelReadScope = () => assert.fail('No Scope after constructor refusal');
      f.moon.clientProgramAdoptRequestModelPreparation = () => assert.fail('No adoption after constructor refusal');
      await f.read();
      const invoke = () => f.view.prepareModelRun(f.prepared, f.request, {}, model, (parent, receipt, original) => {
        assert.strictEqual(parent, f.parent);
        assert.strictEqual(receipt, f.receipt);
        assert.strictEqual(original, compilation);
        constructs++;
        assert.throws(invoke, {code: 'ForeignInstalledSourceProducer'});
        throw primary;
      });
      assert.throws(invoke, cause => cause === primary);
      assert.throws(invoke, cause => cause === primary);
      assert.equal(compiles, 1);
      assert.equal(constructs, 1);
      assert.throws(() => f.view.publicationPreparation(f.prepared), {code: 'NodeManagedRunAdmissionUnavailable'});
    });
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


test('complete Model handoff retains every original Scope before completion and adopts once', async () => {
  await withLiveModelCompletion(f => {
    f.onComplete(() => {
      assert.strictEqual(f.model.scopes, f.scopes);
      assert(Object.isFrozen(f.scopes));
      f.model.components.forEach((member, index) => assert.strictEqual(member.scope, f.scopes[index]));
    });
    const run = f.adopt();
    assert.strictEqual(run.model, f.model);
    assert.strictEqual(run.value, f.value);
    assert.strictEqual(run.original, f.original);
    assert.strictEqual(run.request, f.request);
    assert.strictEqual(f.view.publicationPreparation(f.prepared), f.value);
    assert.throws(f.adopt, {code: 'ForeignInstalledSourceProducer'});
    assert.throws(() => f.view.prepareModelCompilation(f.prepared, f.request, f.model.graph),
      {code: 'ForeignInstalledSourceProducer'});
    assert.deepEqual(f.calls, ['scopes', 'complete', 'adopt-all']);
  }, {accept: true});
});

async function withLiveModelCompletion(exercise, {accept = false, single = false} = {}) {
  return withLiveDomainRequest(single ? {infers: [{}]} : {infers: [{}, {}], acquisitions: 2}, async f => {
    const {view, moon, request, prepared, receipt, parent} = f;
    const graph = single ? {} : Object.freeze([{}, {}]), plan = {}, compilation = {};
    const scopes = single ? [{}] : [{}, {}];
    const model = {graph, scope: undefined};
    if (!single) {
      model.scopes = undefined;
      model.components = Object.freeze(graph.map(member => ({graph: member, group: model, scope: undefined})));
    }
    const primary = new Error('original complete Model failure'), calls = [];
    const identity = {}, value = {};
    const samePlan = (owner, originalReceipt, selected) => {
      assert.strictEqual(owner, parent);
      assert.strictEqual(originalReceipt, receipt);
      assert.strictEqual(selected, plan);
    };
    moon.clientProgramRequestProgramModuleIssueCode = () => undefined;
    moon[single ? 'clientProgramPrepareRequestModelCompilation' : 'clientProgramPrepareRequestModelsCompilation'] =
      function (owner, originalReceipt, originalGraph) {
        assert.strictEqual(this, moon);
        assert.strictEqual(owner, parent);
        assert.strictEqual(originalReceipt, receipt);
        assert.strictEqual(originalGraph, graph);
        return ok(compilation);
      };
    moon[single ? 'clientProgramPrepareRequestModelReadScope' : 'clientProgramPrepareRequestModelsReadScopes'] =
      function (...args) {
        assert.strictEqual(this, moon);
        samePlan(...args);
        calls.push(single ? 'scope' : 'scopes');
        return ok(single ? scopes[0] : scopes);
      };
    let observeCompletion;
    moon.clientProgramCompleteRequestModelPreparation = function (...args) {
      assert.strictEqual(this, moon);
      samePlan(...args);
      calls.push('complete');
      observeCompletion?.();
      if (!accept) throw primary;
      return ok(undefined);
    };
    moon[single ? 'clientProgramAdoptRequestModelPreparation' : 'clientProgramAdoptRequestModelsPreparation'] =
      function (owner, selected, originals) {
        assert(accept, 'A refused completion cannot adopt');
        assert.strictEqual(this, moon);
        assert.strictEqual(owner, parent);
        assert.strictEqual(selected, identity);
        assert.strictEqual(originals, single ? scopes[0] : scopes);
        calls.push(single ? 'adopt' : 'adopt-all');
        return ok(value);
      };
    await f.read();
    assert.strictEqual(view.prepareModelCompilation(prepared, request, graph), compilation);
    let adopted = false;
    try {
      await exercise({moon, view, request, prepared, parent, receipt, model, scopes, primary, calls,
        original: f.original, value,
        adopt(candidate = model, selectedPlan = plan) {
          const run = view.adoptModelPreparation(prepared, identity, selectedPlan, candidate);
          adopted = true;
          return run;
        },
        onComplete(observer) {observeCompletion = observer;}});
    } finally {
      if (adopted) {
        view.severPreparation(prepared, f.original);
        moon.clientProgramAbortRequestPreparation(parent);
        view.retireSeveredPreparation(f.original);
      }
    }
  });
}

test('Model handoff retains the original Scope before completion and adopts the same parent Request', async () => {
  await withLiveModelCompletion(f => {
    f.onComplete(() => assert.strictEqual(f.model.scope, f.scopes[0]));
    const run = f.adopt();
    assert.strictEqual(run.original, f.original);
    assert.strictEqual(run.value, f.value);
    assert.strictEqual(run.model, f.model);
    assert.strictEqual(run.request, f.request);
    assert.strictEqual(f.view.publicationPreparation(f.prepared), f.value);
    assert.throws(() => f.view.prepareModelCompilation(f.prepared, f.request, f.model.graph),
      {code: 'ForeignInstalledSourceProducer'});
    assert.deepEqual(f.calls, ['scope', 'complete', 'adopt']);
  }, {single: true, accept: true});
  await withLiveModelCompletion(f => {
    f.onComplete(() => assert.strictEqual(f.model.scope, f.scopes[0]));
    assert.throws(f.adopt, error => error === f.primary);
    assert.strictEqual(f.model.scope, f.scopes[0]);
    assert.throws(f.adopt, error => error === f.primary);
    assert.throws(() => f.view.publicationPreparation(f.prepared), {code: 'NodeManagedRunAdmissionUnavailable'});
    assert.deepEqual(f.calls, ['scope', 'complete']);
  }, {single: true});
});

test('Model Scope cannot be acquired for a copied graph or accessor-owned cleanup carrier', async () => {
  await withLiveModelCompletion(f => {
    const proxy = new Proxy(f.model, {get() {assert.fail('Proxy carrier must not be observed');}});
    const accessor = {graph: f.model.graph, get scope() {assert.fail('Scope accessor must not be observed');}};
    for (const candidate of [proxy, {...f.model, graph: [...f.model.graph]}, accessor]) {
      assert.throws(() => f.adopt(candidate), {code: 'ForeignInstalledSourceProducer'});
    }
    assert.deepEqual(f.calls, []);
    assert.equal(f.model.scope, undefined);
    assert.throws(() => f.view.publicationPreparation(f.prepared), {code: 'NodeManagedRunAdmissionUnavailable'});

    assert.throws(f.adopt, error => error === f.primary);
    assert.deepEqual(f.calls, ['scopes', 'complete']);
  });
});

test('complete Model handoff keeps all original Scopes and sticky completion failure without adoption', async () => {
  await withLiveModelCompletion(f => {
    assert.throws(f.adopt, error => error === f.primary);
    assert.strictEqual(f.model.scope, f.scopes[0]);
    assert.strictEqual(f.model.scopes, f.scopes);
    f.model.components.forEach((member, index) => assert.strictEqual(member.scope, f.scopes[index]));
    assert.throws(() => f.adopt(f.model, {}), error => error === f.primary);
    assert.deepEqual(f.calls, ['scopes', 'complete']);
  });
});

test('Model Source coordinate projection retains the same checked Direct inventory through adoption without guessing Stage or input', async () => {
  await withLiveModelCompletion(f => {
    const coordinates = [[4, 1, 0], [6, 2, 1]];
    let selects = 0, completions = 0;
    f.moon.clientProgramRequestModelDirectSourceCoordinates = function (parent, receipt) {
      assert.strictEqual(this, f.moon);
      assert.strictEqual(parent, f.parent);
      assert.strictEqual(receipt, f.receipt);
      selects++;
      return ok(coordinates);
    };
    const project = (prepared = f.prepared) => f.view.modelSourceCoordinates(prepared, f.request);
    assert.strictEqual(project(), coordinates);
    assert(Object.isFrozen(coordinates));
    assert(coordinates.every(Object.isFrozen));
    assert.throws(() => project({}), {code: 'ForeignInstalledSourceProducer'});
    f.onComplete(() => {
      completions++;
      assert.strictEqual(project(), coordinates);
      assert.throws(() => project({}), {code: 'ForeignInstalledSourceProducer'});
    });
    assert.throws(f.adopt, error => error === f.primary);
    assert.throws(() => project(), error => error === f.primary);
    assert.deepEqual([selects, completions], [1, 1]);
  });
});
