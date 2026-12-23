import assert from 'node:assert/strict';
import test from 'node:test';
import {sourceFreeModelPreparation, sourceFreeModelsPreparation} from './installed-infer-model-preparation.mjs';
import {finishNodeInferOriginalReadScopes} from './infer-operation.mjs';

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
