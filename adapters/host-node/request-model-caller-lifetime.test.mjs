import {configuredPreparationOwner} from './test-configured-preparation-owner.mjs';
import assert from 'node:assert/strict';
import {createContentInferenceControls} from '../host-common/runtime-content-inference-control.mjs';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {parse} from 'acorn';
import {installLocalPreparationRegistry} from './local-preparation-registry.mjs';
import {finishInstalledEffectModelScope} from './installed-effect-managed-run.mjs';
import {sourceFreeModelPreparation, sourceFreeModelsPreparation} from './installed-infer-model-preparation.mjs';
import {finishNodeInferOriginalReadScopes, retireNodeInferOriginalRead} from './infer-operation.mjs';
import {clientNodeManagedRunInventory, clientNodeReuseManagedPlan, clientNodeRetainInstalledModelBudget, clientNodeRetireManagedComputePlan}
  from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

// Run the original Local caller and cleanup with explicit Host/Core ports.
// These observations are not a Common issuer, backing proof or physical ACK.
const source = readFileSync(new URL('../local-node/installed-project-mock.mjs', import.meta.url), 'utf8');
const moduleBody = parse(source, {ecmaVersion: 'latest', sourceType: 'module'}).body;
const outer = moduleBody
  .find(node => node.declaration?.id?.name === 'installPreparedProjectMockSources').declaration;
const names = ['sameRun', 'prepareManagedMockModelRun', 'modelPreparation', 'retireModelRead',
  'retireRunRecord', 'closeRead', 'closePhysicalRead', 'closeSource', 'close'];
const slices = outer.body.body.filter(node => node.type === 'FunctionDeclaration' && names.includes(node.id.name) ||
  node.type === 'VariableDeclaration' && names.includes(node.declarations[0].id.name))
  .map(node => source.slice(node.start, node.end)).join('\n');

function fixture({callback = true, refuse, missingScope = false} = {}) {
  const prepared = {}, request = {}, compiled = {}, runDefinition = {}, graph = {}, occurrence = {};
  const original = {}, value = {}, scope = {}, read = {}, calls = [], records = new Map();
  const sourceReady = [true, true], sources = [], closedSources = new Set();
  const primary = new Error('original-current');
  let currentFailure, finish = true, settleFailure, readIssued = false, readSettled = false;
  const fail = code => {throw Object.assign(new Error(code), {code});};
  const control = {
    prepareCheckedClientInferOriginalRead(c, d, g, s) {
      assert.deepEqual([c, d, g, s], [compiled, runDefinition, graph, scope]);
      calls.push('read'); readIssued = true; return read;
    },
    stopCheckedClientInferOriginalReadPreparation(c, d, g, s, r) {
      assert.deepEqual([c, d, g, s, r], [compiled, runDefinition, graph, scope, read]);
      calls.push('stop-read');
    },
    settleCheckedClientInferOriginalReadPreparation(c, d, g, r, complete) {
      assert.deepEqual([c, d, g, r, complete], [compiled, runDefinition, graph, read, true]);
      calls.push('settle-read'); if (settleFailure) throw settleFailure;
      assert(!readSettled); readSettled = true;
    },
    finishCheckedClientInferOriginalReadScope(c, d, g, s, complete) {
      assert.deepEqual([c, d, g, s, complete], [compiled, runDefinition, graph, scope, true]);
      calls.push('scope'); return finish && (!readIssued || readSettled);
    },
  };
  const current = () => {if (currentFailure) throw currentFailure;};
  const moon = {
    clientProgramInstalledManagedRunCheck(v, p, r) {
      assert.deepEqual([v, p, r], [value, prepared, request]); calls.push('check');
    },
    clientProgramInstalledSourceReadRetire: () => {calls.push('source-core-retire');},
    clientProgramInstalledManagedRunRetire: () => assert.fail('Local child cannot retire its Request parent'),
    clientProgramAcquisitionCount: () => 2,
  };
  let model, release;
  const prepareRequestModel = !callback ? undefined : (p, r, actual) => {
    assert.equal(p, prepared); assert.equal(r, request);
    assert.equal(records.get(prepared).model, actual, 'Retain carrier before the Host can issue Scope');
    model = actual; release = actual.releaseAliases; calls.push('host');
    assert.equal(model.control, control); assert.equal(model.scope, undefined);
    if (!missingScope) model.scope = scope;
    model.budget = {readRetainedBytes: 3n, readExecutionBytes: 4n,
      modelRetainedBytes: 5n, modelExecutionBytes: 6n};
    if (refuse) throw refuse;
    return {original, value};
  };
  const api = Function('current', 'records', 'fail', 'checked', 'moon', 'sources', 'closedSources',
    'retireNodeInferOriginalRead', 'prepareRequestModel',
    `let closing=false;const effectRuns=new WeakMap(),effectReads=new Set();${slices};return {prepareManagedMockModelRun,modelPreparation,close};`)(
    current, records, fail, value => value, moon, sources, closedSources, retireNodeInferOriginalRead, prepareRequestModel);
  sources.push(...[0, 1].map(index => ({close: async () => {
    for (const record of records.values()) for (const read of record.reads) {
      if (read?.source === index && !read.closed) {
        const result = await Reflect.apply(read.close, read.raw, []);
        if (result.pending) fail('InstalledMockSourceCleanupPending');
        read.closed = true;
      }
    }
  }})));
  const plan = {compiled, runDefinition}, selection = {graph, occurrence};
  return {api, calls, records, prepared, request, control, plan, selection, scope, original, value, primary, sourceReady,
    begin: () => api.prepareManagedMockModelRun(prepared, request, control, plan, selection),
    preparation: () => api.modelPreparation(prepared, plan),
    get model() {return model;},
    get release() {return release;},
    attachSources() {records.get(prepared).reads = [0, 1].map(source => ({source, closed: false,
      raw: {source}, close() {calls.push('source'+this.source); return {pending: !sourceReady[this.source]};}}));},
    setFinish: value => {finish = value;}, setSettleFailure: value => {settleFailure = value;},
    loseCurrent: () => {currentFailure = primary;}};
}

test('Local Model retains the exact Request carrier before the actual Host constructor and never issues a standalone Run', () => {
  const f = fixture(); f.begin(); const record = f.records.get(f.prepared);
  assert.equal(record.original, f.original); assert.equal(record.value, f.value);
  assert.equal(record.model.scope, f.scope); assert.equal(record.requestOwned, true);
  f.begin(); assert.equal(f.calls.filter(value => value === 'host').length, 1);
  assert.throws(() => f.api.prepareManagedMockModelRun(f.prepared, {}, f.control, f.plan, f.selection),
    {code: 'ForeignInstalledModelPreparation'});
  assert.throws(() => f.api.prepareManagedMockModelRun(f.prepared, f.request, {}, f.plan, f.selection),
    {code: 'ForeignInstalledModelPreparation'});
  f.loseCurrent(); assert.throws(f.begin, error => error === f.primary);
  const g = fixture({callback: false});
  assert.throws(g.begin, {code: 'InstalledMockModelOperationalAdmissionUnavailable'});
  assert.equal(g.records.size, 0);
});

test('Local Model pending Sources and original read settlement retain the same parent until Scope cleanup', async () => {
  const f = fixture(); f.begin(); f.attachSources();
  const model = f.model, preparation = f.preparation(); preparation.retain(); preparation.prepareRead();
  const originalRead = model.read;
  f.sourceReady[0] = false;
  await assert.rejects(preparation.retire(), {code: 'InstalledMockSourceCleanupPending'});
  assert(!f.calls.includes('stop-read'));
  assert(!f.calls.includes('settle-read')); assert.equal(model.scope, f.scope);
  assert.throws(() => Reflect.apply(f.release, model, []), {code: 'InstalledMockModelCleanupPending'});
  f.sourceReady[0] = true; const primary = new Error('original-read-settlement'); f.setSettleFailure(primary);
  await assert.rejects(preparation.retire(), error => error === primary);
  assert.deepEqual(f.calls.slice(-2), ['stop-read', 'settle-read']);
  assert.strictEqual(model.read, originalRead); assert(!f.calls.includes('scope'));
  f.setSettleFailure(undefined); f.setFinish(false);
  assert.equal(await preparation.retire(), false); assert.equal(model.read, undefined);
  assert.deepEqual(f.calls.slice(-3), ['stop-read', 'settle-read', 'scope']);
  assert.equal(model.scopeFinished, undefined); assert.equal(f.records.get(f.prepared).value, f.value);
  f.setFinish(true); assert.equal(await preparation.retire(), true);
  assert.equal(model.scopeFinished, true); assert.equal(model.closed, true);
  assert.equal(f.records.get(f.prepared).original, f.original);
  assert.equal(await preparation.retire(), true);
  assert.equal(f.calls.filter(value => value === 'scope').length, 2);
  // This is the existing Host's later alias-retirement continuation; the
  // component does not manufacture its Core payload-sever witness.
  Reflect.apply(f.release, model, []);
  assert.equal(f.records.size, 0); assert.equal(model.scope, undefined);
  Reflect.apply(f.release, model, []);
  assert.throws(() => Reflect.apply(f.release, {}, []), {code: 'ForeignInstalledModelPreparation'});
});

test('Local Model constructor failure keeps its issued Scope and original failure for the same cleanup', async () => {
  const primary = new Error('original-completion-refusal'), f = fixture({refuse: primary});
  assert.throws(f.begin, error => error === primary); const model = f.model;
  assert.equal(model.scope, f.scope); assert.equal(f.records.get(f.prepared).failure, primary);
  assert.throws(f.begin, error => error === primary);
  assert.equal(f.calls.filter(value => value === 'host').length, 1);
  f.setFinish(false); await assert.rejects(f.api.close(), {message: 'InstalledMockSourceCleanupPending'});
  assert.equal(model.scope, f.scope);
  f.setFinish(true); await f.api.close();
  assert.equal(model.scopeFinished, true); assert.equal(model.scope, f.scope);
  Reflect.apply(f.release, model, []); assert.equal(model.scope, undefined);
});

test('Model Source prepare forwards its original adopted Run and Request and rechecks current after the actual await', async () => {
  const push = outer.body.body.find(node => node.type === 'TryStatement').block.body
    .find(node => node.type === 'ForOfStatement').body.body
    .filter(node => node.type === 'ExpressionStatement')
    .find(node => node.expression?.callee?.object?.name === 'sources' && node.expression.callee.property.name === 'push');
  const object = push.expression.arguments[0].arguments[0];
  const method = object.properties.find(node => node.key?.name === 'prepare'); assert(method);
  for (const requestOwned of [true, false]) for (const expire of [true, false]) {
    const prepared = {}, result = {}, run = {requestOwned, value: {}, request: {}};
    const facts = {preparedProgram: prepared, occurrence: {stage: 1, input: 0, task: 1}};
    const primary = new Error('original-after-prepare-current'), preparedReads = new WeakMap();
    let resolve, forwarded, current = true;
    const adapter = {prepare(value) {forwarded = value; return new Promise(done => {resolve = done;});}};
    const holder = Function('adapter', 'sameRun', 'preparedReads', 'effectRuns', 'fail',
      `return ({${source.slice(method.start, method.end)}});`)(adapter,
      value => {assert.equal(value, prepared); if (!current) throw primary; return run;}, preparedReads, new WeakMap(),
      code => {throw Object.assign(new Error(code), {code});});
    const pending = holder.prepare(facts);
    if (requestOwned) {
      assert.notEqual(forwarded, facts); assert.equal(forwarded.managedRun, run.value);
      assert.equal(forwarded.requestIdentity, run.request); assert.equal(forwarded.occurrence, facts.occurrence);
      assert.equal(Object.hasOwn(facts, 'managedRun'), false);
    } else assert.equal(forwarded, facts);
    if (expire) current = false;
    resolve(result);
    if (expire) {
      await assert.rejects(pending, error => error === primary); assert.equal(preparedReads.has(result), false);
    } else {
      assert.equal(await pending, result); assert.equal(preparedReads.get(result), run);
    }
  }
});

test('Mock Effect reader consumes the same planned original and retires physical bytes separately', async () => {
  const properties = new Map();
  const readFunctions = [];
  const walk = node => {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'FunctionDeclaration' && ['readOriginal', 'projectOriginal'].includes(node.id?.name)) {
      readFunctions.push(source.slice(node.start, node.end));
    }
    if (node.type === 'Property' && ['prepareSourceRead', 'readPages', 'closeSourceRead'].includes(node.key?.name)) {
      properties.set(node.key.name, node);
    }
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(walk); else if (value && typeof value === 'object') walk(value);
    }
  };
  walk(outer); assert.equal(properties.size, 3); assert.equal(readFunctions.length, 2);
  const prepared = {}, request = {}, parent = {}, nativeRead = {}, declaration = {}, raw = {},
    row = {}, acquisition = {}, charge = {}, bytes = Buffer.from('original document'),
    document = {}, projection = {}, physical = {declaration, resource: 'source.users',
      itemsPath: [], keyPath: ['id'], primaryIdentity: 'id', writableFields: []};
  const run = {preparationKind: 'effect-plan', prepared, request, value: parent};
  const originalReads = new WeakMap(), effectReads = new Set();
  const limits = moduleBody.filter(node => node.type === 'VariableDeclaration' &&
    node.declarations.some(({id}) => ['mockSourcePageLimits', 'mockSourceDocumentLimits'].includes(id.name)));
  assert.equal(limits.length, 2);
  const limitDeclarations = limits.map(node => source.slice(node.start, node.end)).join('\n');
  let reads = 0, closes = 0, retires = 0, pending = true;
  raw.readOriginalBytes = () => {reads++; return bytes;};
  raw.close = () => {closes++; return {pending};};
  const moon = {clientProgramEffectAcquisitionCount: p => {assert.strictEqual(p, prepared); return 1;},
    clientProgramInstalledManagedRunSourceRead() {assert.fail('no second Source original');},
    clientProgramInstalledSourceReadRetire(value) {assert.strictEqual(value, nativeRead); retires++;},
    clientProgramRelationAdmitDocument(actualBytes, wire, nodes, depth, rows, retained) {
      same([actualBytes, wire, nodes, depth, retained], [bytes, 1048576, 4096, 32, 16777216]);
      assert.equal(rows, nodes, 'Document row allowance follows the admitted node budget');
      return document;
    },
    clientProgramRelationProjectTargetDocument(original, selected, resource, items, key, identity, preparedKey, writable) {
      same([original, selected, resource, items, key, writable],
        [document, declaration, physical.resource, physical.itemsPath, physical.keyPath, physical.writableFields]);
      assert.equal(identity, physical.primaryIdentity);
      assert.equal(preparedKey, undefined);
      return projection;
    },
    clientProgramRelationAcceptChargedDocument(r, c, a, selected, bound) {
      same([r, c, a, selected, bound], [row, charge, acquisition, projection, 16777216]);
    }};
  const sourceManaged = {assertCurrent() {}, prepareRead(p, d, original, occurrence) {
    same([p, d, original], [prepared, declaration, parent]);
    assert.deepEqual(occurrence, {stage: 0, input: 0, task: 0}); return raw;
  }};
  const fail = code => {throw Object.assign(new Error(code), {code});};
  const closeFunctions = outer.body.body.filter(node => node.type === 'FunctionDeclaration' &&
    ['closeRead', 'closePhysicalRead', 'releaseEffectSourceAliases'].includes(node.id.name)).map(node => source.slice(node.start, node.end)).join('\n');
  const same = (actual, expected) => actual.forEach((value, i) => assert.strictEqual(value, expected[i]));
  const ports = {moon, sourceManaged, originalReads, effectReads,
    effectRuns: new WeakMap([[prepared, new WeakRef(run)]]), declaration, index: 0,
    original: {fileBindings: [], physical: [physical]},
    bundle: {sources: [{declaration, physical: [physical]}, {declaration, physical: []}]},
    current() {sourceManaged.assertCurrent();}, checked: value => value, fail,
    sameRun(p) {assert.strictEqual(p, prepared); return run;}};
  const code = [...properties.values()].map(node => source.slice(node.start, node.end)).join(',');
  const api = Function(...Object.keys(ports), limitDeclarations + '\n' + closeFunctions + '\n' + readFunctions.join('\n') +
    ';return {callbacks:{' + code + '},closeRead};')(...Object.values(ports));
  assert.strictEqual(api.callbacks.prepareSourceRead({checkedOwner: prepared, effectful: true, declaration,
    occurrence: {stage: 0, input: 0, task: 0}, managedRun: parent, originalRead: nativeRead}), nativeRead);
  assert.equal(effectReads.size, 1);
  await api.callbacks.readPages({resource: physical.resource,
    rowRun: {originalRead: nativeRead, run: row, acquisition},
    chargePage: value => {assert.strictEqual(value, bytes); return charge;}, verifyRead: async () => {}});
  assert.strictEqual(run.mockSourceReads[0].document, document);
  assert.strictEqual(run.mockSourceReads[0].projections.get(physical), projection);
  await assert.rejects(api.callbacks.closeSourceRead(nativeRead), {code: 'InstalledMockSourceCleanupPending'});
  assert.equal(retires, 0); assert.equal(reads, 1); assert.equal(run.mockSourceReads[0].closed, false);
  pending = false; assert.equal((await api.callbacks.closeSourceRead(nativeRead)).pending, false);
  assert.equal(retires, 0); await api.closeRead(run.mockSourceReads[0]);
  assert.equal(retires, 1); assert.equal(reads, 1); assert.equal(closes, 2);
  assert.equal(run.mockSourceReads[0].raw, undefined); assert.equal(run.mockSourceReads[0].observedBytes, undefined);
});
function sourceFreePreparationFixture({readFailure, captured = false} = {}) {
  const prepared = {}, selected = {graph: {}}, plan = {compiled: {}, runDefinition: {}}, scope = {}, read = {};
  const calls = [], host = {}, publication = {};
  const component = Object.freeze({provider: {}, bindOriginal() {return component;}});
  let finished = false;
  const captureSource = {}, capturedInput = {capture: {source: () => captureSource}}, sourceLedger = {};
  const moon = {clientProgramAcquisitionCount: p => {assert.equal(p, prepared); return captured ? 1 : 0;},
    clientProgramOpenInstalledManagedCaptureHost(...args) {
      assert.deepEqual(args, [managed.value, prepared, managed.request, [captureSource]]);
      calls.push('original captured Host'); return {$tag: 1, _0: host};
    },
    clientProgramOpenInstalledManagedSourceFreeComposedInferHost(...args) {
      assert.deepEqual(args, [managed.value, prepared, managed.request, 'registry', 'values', 'fragment', 'ordered', ['provider']]);
      calls.push('original Host'); return {$tag: 1, _0: host};
    }};
  const control = {
    prepareCheckedClientInferOriginalRead(...args) {
      assert.deepEqual(args, [plan.compiled, plan.runDefinition, selected.graph, scope, model.budget]);
      calls.push('original read'); if (readFailure) throw readFailure; return read;
    },
    stopCheckedClientInferOriginalReadPreparation(...args) {
      assert.deepEqual(args, [plan.compiled, plan.runDefinition, selected.graph, scope, read]);
    },
    settleCheckedClientInferOriginalReadPreparation(...args) {
      assert.deepEqual(args, [plan.compiled, plan.runDefinition, selected.graph, read, true]);
      calls.push('settle');
    },
    finishCheckedClientInferOriginalReadScope(...args) {
      assert.deepEqual(args, [plan.compiled, plan.runDefinition, selected.graph, scope, true]);
      calls.push('finish'); return finished;
    }};
  const managed = {runtime: moon, prepared, value: {}, request: {}}, model = {
    prepared, selection: selected, graph: selected.graph, control, ...plan, scope, managed, component,
    budget: {readRetainedBytes: 41n, readExecutionBytes: 42n, modelRetainedBytes: 43n, modelExecutionBytes: 44n},
    publicationCapacity: () => publication};
  managed.model = model;
  const acquired = !captured ? undefined : {captured: capturedInput, ledger: sourceLedger, managedRun: managed.value};
  if (captured) model.sourceLedger = sourceLedger;
  const make = () => sourceFreeModelPreparation(moon, control, prepared, plan, selected, model, acquired);
  return {make, model, managed, selected, scope, read, host, publication, component, calls,
    acquired,
    finish: () => {finished = true;}};
}

test('configured source-free Model uses its original Run and defers its one read until the component consumes it', async () => {
  const f = sourceFreePreparationFixture(), original = f.make();
  assert.equal(original.selection, f.selected); assert.equal(original.scope, f.scope);
  assert.strictEqual(original.component, f.component);
  assert.throws(original.prepareRead, /InvalidInstalledRequestModelPreparation/);
  original.retain(); assert.throws(original.retain, /InvalidInstalledRequestModelPreparation/);
  assert.equal(original.openSourceFreeHost('registry', 'values', 'fragment', 'ordered', ['provider']), f.host);
  assert.throws(() => original.openSourceFreeHost(), /InvalidInstalledRequestModelPreparation/);
  assert.deepEqual(f.calls, ['original Host']);
  const admitted = original.prepareRead();
  assert.equal(admitted.read, f.read); assert.equal(admitted.scope, f.scope);
  assert.equal(admitted.publicationCapacity(), f.publication);
  assert.throws(original.prepareRead, /InvalidInstalledRequestModelPreparation/);
  assert.equal(await original.retire(), false);
  assert.equal(f.model.closed, undefined); assert.equal(f.model.read, undefined);
  f.finish(); assert.equal(await original.retire(), true); assert.equal(await original.retire(), true);
  assert.deepEqual(f.calls, ['original Host', 'original read', 'settle', 'finish', 'finish']);
  assert.throws(admitted.publicationCapacity, /InvalidInstalledRequestModelPreparation/);
});

test('configured acquired Model consumes its same captured input and original Run ledger without a replacement read', async () => {
  const f = sourceFreePreparationFixture({captured: true}), original = f.make();
  original.retain();
  assert.throws(() => original.openSourceFreeHost(), /InvalidInstalledRequestModelPreparation/);
  assert.throws(() => original.openCapturedHost([{...f.acquired.captured}]), /InstalledComposedInferHostUnavailable/);
  assert.equal(original.openCapturedHost([f.acquired.captured]), f.host);
  assert.throws(() => original.openCapturedHost([f.acquired.captured]), /InstalledComposedInferHostUnavailable/);
  assert.equal(original.prepareRead().read, f.read);
  assert.deepEqual(f.calls, ['original captured Host', 'original read']);
  assert.equal(await original.retire(), false); f.finish(); assert.equal(await original.retire(), true);
  const changed = sourceFreePreparationFixture({captured: true}), held = changed.make();
  changed.acquired.ledger = {};
  assert.throws(held.retain, /InvalidInstalledRequestModelPreparation/);
});

test('configured source-free Model keeps a refused original read and rejects a substituted managed Run', async () => {
  const failure = new Error('original read refusal'), f = sourceFreePreparationFixture({readFailure: failure});
  const original = f.make(); original.retain();
  assert.throws(original.prepareRead, cause => cause === failure);
  assert.throws(original.prepareRead, cause => cause === failure);
  assert.deepEqual(f.calls, ['original read']);
  assert.equal(await original.retire(), false); f.finish(); assert.equal(await original.retire(), true);
  const changed = sourceFreePreparationFixture(), live = changed.make();
  changed.model.managed = {...changed.managed};
  assert.throws(live.retain, /InvalidInstalledRequestModelPreparation/);
  await assert.rejects(live.retire(), /InvalidInstalledRequestModelPreparation/);
  assert.deepEqual(changed.calls, []);
});

// Exercise the actual facade -> Host -> manager path. A facade carries no
// native owner; only the existing runtime-core WeakMap can supply that original.





function sourceFreeGroupFixture({captured = false} = {}) {
  const prepared={}, plan={compiled:{},runDefinition:{}}, scopes=Object.freeze([{},{}]), reads=[{},{}], calls=[], publication={}, host={};
  const selected={components:Object.freeze([{graph:{},occurrence:{}},{graph:{},occurrence:{}}])};
  selected.graph=Object.freeze(selected.components.map(value=>value.graph));
  const model={prepared, selection:selected, graph:selected.graph, scopes, scope:scopes[0],...plan};
  let finish=false;
  const moon={clientProgramAcquisitionCount:p=>{assert.equal(p,prepared);return captured ? 2 : 0;},
    clientProgramOpenInstalledManagedSourceFreeComposedInferHost(...args) {
      assert.deepEqual(args,[managed.value,prepared,managed.request,'registry','values','fragment','ordered',
        model.components.map(member=>member.component.provider)]);
      calls.push('one original Host'); return {$tag: 1, _0: host};
    },clientProgramOpenInstalledManagedCaptureHost(...args) {
      assert.deepEqual(args,[managed.value,prepared,managed.request,['source0','source1']]);
      calls.push('one captured original Host'); return {$tag: 1, _0: host};
    }};
  const control={prepareCheckedClientInferOriginalRead(compiled,definition,graph,scope,budget) {
    const index=selected.graph.indexOf(graph);assert(index>=0);assert.equal(compiled,plan.compiled);assert.equal(definition,plan.runDefinition);
    assert.equal(scope,scopes[index]);assert.equal(budget,model.components[index].budget);calls.push('read'+index);return reads[index];
  },stopCheckedClientInferOriginalReadPreparation(compiled,definition,graph,scope,read) {
    const index=selected.graph.indexOf(graph);assert(index>=0);
    assert.deepEqual([compiled,definition,scope,read],[plan.compiled,plan.runDefinition,scopes[index],reads[index]]);
  },settleCheckedClientInferOriginalReadPreparation(compiled,definition,graph,read,confirmed) {
    const index=selected.graph.indexOf(graph);assert(index>=0);
    assert.deepEqual([compiled,definition,read,confirmed],[plan.compiled,plan.runDefinition,reads[index],true]);
    calls.push('retire'+index);
  },finishCheckedClientInferOriginalReadScope(compiled,definition,graph,scope,complete) {
    const index=selected.graph.indexOf(graph);assert(index>=0);assert.equal(scope,scopes[index]);assert.equal(complete,true);
    assert.equal(compiled,plan.compiled);assert.equal(definition,plan.runDefinition);calls.push('finish'+index);return finish;
  }};
  const managed={runtime:moon,prepared,request:{},value:{},model};model.control=control;model.managed=managed;
  model.components=Object.freeze(selected.components.map((selection,index)=>({prepared,selection,graph:selection.graph,
    control,...plan,group:model,managed,scope:scopes[index],read:undefined,
    budget:{readRetainedBytes:7n,readExecutionBytes:5n,modelRetainedBytes:100n,modelExecutionBytes:200n},
    publicationCapacity:()=>publication,component:Object.freeze({provider:{},bindOriginal(){}})})));
  const acquired = captured ? {managedRun: managed.value, ledger: {}} : undefined;
  if (captured) model.sourceLedger = acquired.ledger;
  return {model,selected,plan,reads,calls,host,publication,make:()=>sourceFreeModelsPreparation(moon,control,prepared,plan,selected,model,acquired,captured ? {} : undefined),
    finish:()=>{finish=true;}};
}

test('complete source-free Model caller binds original child reads and reaches all children before parent retirement', async()=>{
  const f=sourceFreeGroupFixture(), original=f.make(); original.retain();
  assert.equal(original.openSourceFreeHost('registry','values','fragment','ordered',
    f.model.components.map(member=>member.component.provider)),f.host);
  const second=original.components[1].prepareRead(), first=original.components[0].prepareRead();
  assert.equal(second.read,f.reads[1]);assert.equal(first.read,f.reads[0]);
  assert.equal(await original.retire(),false);
  assert.deepEqual(f.calls,['one original Host','read1','read0','retire0','retire1','finish0','finish1','finish0']);
  assert.equal(f.model.closed,undefined);assert(f.model.components.every(member=>member.read===undefined));
  f.finish();assert.equal(await original.retire(),true);assert.equal(await original.retire(),true);
  assert(f.model.components.every(member=>member.scopeFinished===true));
  assert.throws(first.publicationCapacity,/InvalidInstalledRequestModelPreparation/);
});

test('complete source-free Model caller refuses a replaced original component group before read or Host entry',()=>{
  const f=sourceFreeGroupFixture(), original=f.make();
  f.model.components=Object.freeze([...f.model.components].reverse());
  assert.throws(original.retain,/InvalidInstalledRequestModelPreparation/);
  assert.deepEqual(f.calls,[]);
});

test('grouped retirement retains each exact runtime borrow while a sibling Scope is pending', () => {
  const graphs = Object.freeze([{}, {}]);
  const scopes = Object.freeze([{}, {}]);
  const borrows = [{}, {}];
  const settled = [false, false];
  const returned = [];
  let siblingReady = false;
  const model = {graph: graphs, scopes, scope: scopes[0], compiled: {}, runDefinition: {}, control: {
    finishCheckedClientInferOriginalReadScope(compiled, definition, graph, scope, physicalCleanup) {
      const index = scopes.indexOf(scope);
      assert.equal(compiled, model.compiled);
      assert.equal(definition, model.runDefinition);
      assert.equal(graph, graphs[index]);
      assert.equal(physicalCleanup, true);
      if (index === 0 || siblingReady) settled[index] = true;
      return settled.every(Boolean);
    },
  }};
  model.components = Object.freeze(scopes.map((scope, index) => ({group: model, scope,
    control: model.control, graph: graphs[index], compiled: model.compiled,
    runDefinition: model.runDefinition, runtimeBorrow: borrows[index], selection: {
      finishTrustedRuntimeScope(actualScope, borrow, compiled, definition, graph) {
        assert.equal(actualScope, scope);
        assert.equal(borrow, borrows[index]);
        if (!model.control.finishCheckedClientInferOriginalReadScope(compiled, definition, graph, actualScope, true)) return false;
        returned.push(index);
        return true;
      },
    }})));
  assert.equal(finishNodeInferOriginalReadScopes(model), false);
  assert.deepEqual(returned, []);
  assert.deepEqual(model.components.map(member => member.runtimeBorrow), borrows);

  siblingReady = true;
  assert.equal(finishNodeInferOriginalReadScopes(model), true);
  assert.deepEqual(returned, [1, 0]);
  assert(model.components.every(member => member.runtimeBorrow === undefined && member.scopeFinished));
});

test('complete captured Model caller opens the same original Host and all reads without a sourcefree or Ledger fallback', async () => {
  const f = sourceFreeGroupFixture({captured: true}), original = f.make();
  assert.equal(original.openSourceFreeHost, undefined); assert(original.preparationHolder);
  original.retain();
  const captures = [0, 1].map(index => ({capture: {source() {f.calls.push('source'+index); return 'source'+index;}}}));
  assert.equal(original.openCapturedHost(captures), f.host);
  original.components[1].prepareRead(); original.components[0].prepareRead();
  assert.deepEqual(f.calls.slice(0, 5), ['source0', 'source1', 'one captured original Host', 'read1', 'read0']);
  f.finish(); assert.equal(await original.retire(), true);
  assert(f.model.components.every(member => member.scopeFinished));
});
