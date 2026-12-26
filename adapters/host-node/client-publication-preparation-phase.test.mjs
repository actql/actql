import test from 'node:test';
import assert from 'node:assert/strict';
import {createPublicationValidationControls} from '../host-common/runtime-publication-validation-control.mjs';

test('typed validation always cancels its tracked continuation after finish or failed start',async()=>{
  const program = {}, captured = {}, handle = {}, seen = [];
  const bindingQuantum = 37;
  const limits = {maxWireBytes: 8192, maxNodes: 32, maxDepth: 8};
  const ok = value => ({$tag: 1, _0: value});
  let failure;
  const control = createPublicationValidationControls({
    strategyPublicationWorkQuantum: () => bindingQuantum,
    clientProgramPrepareChainValidation(original) {
      assert.equal(original, program);
      return ok(handle);
    },
    clientProgramStartValidation(value) {
      assert.equal(value, handle);
      if (failure) throw failure;
      seen.push('start');
      return ok(value);
    },
    clientProgramAdvanceValidation(value, quantum) {
      assert.equal(value, handle);
      assert.equal(quantum, bindingQuantum);
      return ok([true, 1]);
    },
    clientProgramFinishValidation(value) {
      assert.equal(value, handle);
      seen.push('finish');
      return ok(undefined);
    },
    clientProgramCancelValidation(value) {
      assert.equal(value, handle);
      seen.push('cancel');
    },
  }, {
    capturedComputationPreparations: new WeakMap([[captured, {program}]]),
    token: value => value,
    issuanceLimits: value => value,
  });
  const run = () => control.effectFreeChainValid({}, {}, [], [], {}, {}, captured, limits);
  assert.equal(await run(), true);
  assert.deepEqual(seen, ['start', 'finish', 'cancel']);
  failure = new Error('foreign');
  await assert.rejects(run(), error => error === failure);
  assert.deepEqual(seen, ['start', 'finish', 'cancel', 'cancel']);
});

test('Store publication validation rechecks currentness after each yield and cancels before rejection', async () => {
  const handle = {}, events = [];
  const bindingQuantum = 53;
  const closed = new Error('Store closed');
  const ok = value => ({$tag: 1, _0: value});
  let advances = 0, current = true;
  const control = createPublicationValidationControls({
    strategyPublicationWorkQuantum: () => bindingQuantum,
    clientStoreBeginOriginalCommitValidation() {
      events.push('begin');
      return ok(handle);
    },
    clientStoreAdvanceOriginalValidation(value, quantum) {
      assert.strictEqual(value, handle);
      assert.equal(quantum, bindingQuantum);
      events.push('advance');
      if (++advances === 2) setImmediate(() => {current = false;});
      return ok([advances > 2, 1]);
    },
    clientStoreFinishOriginalValidation() {assert.fail('closed Store cannot finish validation');},
    clientStoreCancelOriginalValidation(value) {
      assert.strictEqual(value, handle);
      events.push('cancel');
    },
  }, {
    capturedComputationPreparations: new WeakMap(),
    token: value => value,
  });
  const validating = control.effectFreeStoredCommitValid({}, {}, [], [], [], [], [], [], {}, {}, {}, {}, {}, {}, () => {
    events.push('current');
    if (!current) throw closed;
  });
  await assert.rejects(validating, error => error === closed);
  assert.deepEqual(events, ['current', 'begin', 'current', 'advance', 'current', 'advance', 'current', 'cancel']);
});
