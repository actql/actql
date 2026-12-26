import assert from 'node:assert/strict';
import test from 'node:test';
import {openRequestPreparation, cleanupRequestInput} from '../local-node/request-preparation-adapter.mjs';
import resources from './ordinary-node-resource-runtime.cjs';

import type {RequestPreparationState} from '../local-node/request-preparation-adapter.mjs';

type MemorySelection = [bigint | undefined, bigint | undefined];
type Admission = {
  original: object;
  ports: NonNullable<ReturnType<typeof resources.prepareOriginalLocalPreparationPorts>>;
};

test('same original Resource supplier receives the Core pair once and cannot be reopened or resized', () => {
  // Actual Resource supplier/adapter; Core phase results are explicit doubles.
  // Real Common admission and tariff coverage is in the MoonBit components.
  const policy = {}, parent = {}, input = {}, calls: MemorySelection[] = []; let admission!: Admission;
  const ok = (value: unknown) => ({$tag: 1, _0: value});
  const moon = {
    clientLocalResourcePolicyOriginal: () => policy,
    clientLocalPreparationResourceLimits(original: unknown, r?: bigint, e?: bigint) {
      assert.strictEqual(original, policy); calls.push([r, e]); return [100n,100n,100n,1000n,r,e];
    },
    clientProgramPrepareLocalPreparationAdmission(original: object, actual: object) {
      assert.strictEqual(actual, input);
      admission = {original, ports: resources.prepareOriginalLocalPreparationPorts(original, actual)!};
      return ok(admission);
    },
    clientProgramBeginRequestPreparation(actual: Admission, receipt: object, selected: unknown) {
      assert.strictEqual(actual, admission); assert.strictEqual(receipt, input);
      assert.strictEqual(selected, policy); assert.equal(actual.ports.status(0), 0); return ok(parent);
    },
    clientProgramAbortRequestPreparation(actual: unknown) {
      assert.strictEqual(actual, parent);
      assert.equal(admission.ports.report(0,0,0,0n,0n,0n,0n,0n,0n,0n,0,0,0), 0);
      assert.equal(admission.ports.status(2), 0); return ok(undefined);
    },
  };
  const memory = Object.freeze({retainedBytes: 67108864, executionBytes: 134217728});
  // Only the preparation ports this fixture executes are installed.
  const state = {context: Object.freeze({runtime: moon, requestMemory: memory})} as unknown as RequestPreparationState;
  assert.strictEqual(openRequestPreparation(state, input, () => {}, () => false), parent);
  assert.deepEqual(calls, [[67108864n,134217728n]]);
  assert.equal(admission.ports.limit(4), 67108864n);
  assert.equal(admission.ports.limit(5), 134217728n);
  assert.throws(() => openRequestPreparation(state, input, () => {}, () => false),
    {code: 'NodeLocalPreparationAdmissionUnavailable'});
  assert.equal(admission.ports.report(0,0,0,0n,0n,0n,67108865n,0n,0n,67108865n,0,0,0), -42);
  const original = state.original;
  cleanupRequestInput(state);
  assert.equal(resources.ordinaryManagedRunStatus(original!).stopped, true);
  assert.equal(state.original, undefined); assert.equal(calls.length, 1);
});

test('Request memory ingress refuses frozen accessors and proxies before callbacks or supplier entry', () => {
  let touched = 0;
  const memoryAccessor = Object.freeze({get retainedBytes() {touched++; return 1;}, executionBytes: 1});
  const proxy = new Proxy({}, {getOwnPropertyDescriptor() {touched++; throw Error('trap');},
    isExtensible() {touched++; throw Error('trap');}});
  const runtime = {clientLocalResourcePolicyOriginal() {assert.fail('supplier entered');}};
  const contexts = [{runtime, requestMemory: memoryAccessor}, {runtime, requestMemory: proxy},
    {runtime, get requestMemory() {touched++; return undefined;}}];
  for (const context of contexts) assert.throws(() => openRequestPreparation(
    {context} as unknown as RequestPreparationState, {}, () => {}, () => false), {code: 'NodeLocalPreparationAdmissionUnavailable'});
  assert.equal(touched, 0);
});
