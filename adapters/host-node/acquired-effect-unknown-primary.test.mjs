import assert from 'node:assert/strict';
import test from 'node:test';
import {dispatchFailureSnapshot} from './client-dispatch-diagnostic.mjs';

test('dispatch copies only inert typed primary diagnostic DATA without invoking failure getters',()=>{
  const data=Object.freeze({code:'MoonBitHostFailure',phase:'original_model_acquired_effect_evidence',
    kind:'invocation.foreign_captured_input',task:4,unit:2,step:5});
  const primary=Object.assign(new Error('private original'),{code:'MoonBitHostFailure',primaryDiagnostic:data});
  assert.deepEqual(dispatchFailureSnapshot(primary).primaryDiagnostic,data);
  const accessor=Object.defineProperty(new Error('original'),'primaryDiagnostic',{
    get(){assert.fail('Optional DATA must not invoke an accessor');}});
  assert.equal(dispatchFailureSnapshot(accessor).primaryDiagnostic,undefined);
  const invalid=Object.assign(new Error('original'),{primaryDiagnostic:{...data,kind:'private payload value'}});
  assert.equal(dispatchFailureSnapshot(invalid).primaryDiagnostic,undefined);
  const missing=Object.assign(new Error('original'),{primaryDiagnostic:{...data,task:undefined}});
  assert.equal(dispatchFailureSnapshot(missing).primaryDiagnostic,undefined);
  assert.equal(primary.code,'MoonBitHostFailure');assert.strictEqual(primary.primaryDiagnostic,data);
});


test('dispatch admits only explicit Source Unit export phase with inert real occurrence DATA', () => {
  const data = {code: 'MoonBitHostFailure', phase: 'original_effect_source_unit_result_export',
    kind: 'export.completed.unavailable', task: 4, unit: 2, step: 5};
  const primary = Object.assign(new Error('private'), {primaryDiagnostic: data});
  assert.deepEqual(dispatchFailureSnapshot(primary).primaryDiagnostic, data);
  for (const invalid of [{...data, phase: 'arbitrary_new_phase'}, {...data, task: -1},
    {...data, unit: 2147483648}, {...data, step: undefined}, {...data, kind: 'private payload'}]) {
    assert.equal(dispatchFailureSnapshot({primaryDiagnostic: invalid}).primaryDiagnostic, undefined);
  }
  const accessor = Object.defineProperty({...data}, 'unit', {get() {assert.fail('No getter invocation');}});
  assert.equal(dispatchFailureSnapshot({primaryDiagnostic: accessor}).primaryDiagnostic, undefined);
  const cleanup = Object.assign(new Error('cleanup'), {primaryFailure: primary});
  assert.deepEqual(dispatchFailureSnapshot(cleanup).primaryDiagnostic, data);
  assert.strictEqual(cleanup.primaryFailure, primary);
});


test('dispatch admits only explicit Source Unit artifact phase with inert real occurrence DATA', () => {
  const data = {code: 'MoonBitHostFailure', phase: 'original_effect_source_unit_artifact',
    kind: 'run.foreign_original', task: 4, unit: 2, step: 5};
  const primary = Object.assign(new Error('private'), {primaryDiagnostic: data});
  assert.deepEqual(dispatchFailureSnapshot(primary).primaryDiagnostic, data);
  for (const invalid of [{...data, phase: 'arbitrary_new_phase'}, {...data, task: -1},
    {...data, unit: 2147483648}, {...data, step: undefined}, {...data, kind: 'private payload'}]) {
    assert.equal(dispatchFailureSnapshot({primaryDiagnostic: invalid}).primaryDiagnostic, undefined);
  }
  const accessor = Object.defineProperty({...data}, 'unit', {get() {assert.fail('No getter invocation');}});
  assert.equal(dispatchFailureSnapshot({primaryDiagnostic: accessor}).primaryDiagnostic, undefined);
  const cleanup = Object.assign(new Error('cleanup'), {primaryFailure: primary});
  assert.deepEqual(dispatchFailureSnapshot(cleanup).primaryDiagnostic, data);
  assert.strictEqual(cleanup.primaryFailure, primary);
});

test('dispatch admits only explicit Model component phase with inert real occurrence DATA', () => {
  const data = {code: 'MoonBitHostFailure', phase: 'original_infer_component',
    kind: 'call_scope.foreign_input', task: 4, unit: 2, step: 5};
  const primary = Object.assign(new Error('private'), {primaryDiagnostic: data});
  assert.deepEqual(dispatchFailureSnapshot(primary).primaryDiagnostic, data);
  for (const invalid of [{...data, phase: 'arbitrary_new_phase'}, {...data, task: -1},
    {...data, unit: 2147483648}, {...data, step: undefined}, {...data, kind: 'private payload'}]) {
    assert.equal(dispatchFailureSnapshot({primaryDiagnostic: invalid}).primaryDiagnostic, undefined);
  }
  const accessor = Object.defineProperty({...data}, 'unit', {get() {assert.fail('No getter invocation');}});
  assert.equal(dispatchFailureSnapshot({primaryDiagnostic: accessor}).primaryDiagnostic, undefined);
  const cleanup = Object.assign(new Error('cleanup'), {primaryFailure: primary});
  assert.deepEqual(dispatchFailureSnapshot(cleanup).primaryDiagnostic, data);
  assert.strictEqual(cleanup.primaryFailure, primary);
});
