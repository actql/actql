import assert from 'node:assert/strict';
import test from 'node:test';
import {createInferOriginalReadControls} from '../host-common/runtime-infer-original-read-control.mjs';
import {createModelPreparationControls} from '../host-common/runtime-model-preparation-control.mjs';

const ok = value => ({$tag: 1, _0: value});
const same = (actual, expected) => {assert.equal(actual.length, expected.length); actual.forEach((value, i) => assert.equal(value, expected[i]));};

test('actual Effect Model control unwraps only its original compiled holder and definition token', () => {
  const prepared = {}, compiled = Object.freeze({kind: 'infer'}), native = {}, compilation = {},
    definition = {}, definitionToken = {}, occurrence = {}, graph = {}, demand = {};
  const originals = new WeakMap([[compiled, native]]); let calls = 0;
  const moon = {clientProgramInstalledEffectModelDemandPrepare(...actual) {
    same(actual, [prepared, native, compilation, definitionToken, occurrence, graph]); calls++; return ok(demand);
  }};
  const control = createModelPreparationControls(moon, {
    compiledRunTokens: originals,
    serializationPlanTokens: new WeakMap(),
    token(value) {assert.strictEqual(value, definition); return definitionToken;},
    compiledRunResult: () => assert.fail('Model demand does not recompile an original'),
    currentControl: () => assert.fail('Model demand does not select a replacement control'),
  });
  const prepare = value => control.prepareCheckedClientEffectModelDemand(prepared, value,
    compilation, definition, occurrence, graph);
  assert.strictEqual(prepare(compiled), demand);
  assert.throws(() => prepare({...compiled}), /Foreign Client compiled Infer preparation/);
  assert.throws(() => prepare(native), /Foreign Client compiled Infer preparation/);
  assert.equal(calls, 1);
});

test('plural restored Effect facade forwards only its same opaque output inventory and native compilation/Definition', () => {
  const compiled = Object.freeze({kind: 'infer'}), native = {}, definition = {}, nativeDefinition = {}, parent = {}, bound = {};
  const outputs = [{}, {}], graphs = [{}, {}], sources = [{}], host = {};
  let calls = 0;
  const moon = {clientProgramInstalledEffectManagedRestoredModelsHostOpen(...actual) {
    assert.strictEqual(this, moon); same(actual, [parent, bound, sources, outputs, native, nativeDefinition, graphs]); calls++; return ok(host);
  }};
  const control = createInferOriginalReadControls(moon, {
    compiledRunTokens: new WeakMap([[compiled, native]]),
    modelOriginalDocumentTokens: new WeakMap(),
    token(value) {assert.strictEqual(value, definition); return nativeDefinition;},
    evidenceToken: () => assert.fail('restored Host open does not take an evidence token'),
    inspectEvidence: () => assert.fail('restored Host open does not project evidence'),
    issuanceLimits: () => assert.fail('restored Host open does not accept issuance limits'),
  });
  const open = value => control.openCheckedClientInstalledRestoredModelsEffectHost(value, definition,
    parent, bound, sources, outputs, graphs);
  assert.strictEqual(open(compiled), host);
  assert.throws(() => open({...compiled}), /Foreign Client compiled Infer preparation/u);
  assert.throws(() => open(native), /Foreign Client compiled Infer preparation/u);
  assert.equal(calls, 1);
});
