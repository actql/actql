import assert from 'node:assert/strict';
import test from 'node:test';
import './effective-memory-projection.test.mjs';
import {snapshotRequestMemory, localResourceResultReadLimits} from './installed-host-policy.mjs';
import {openRequestPreparation, cleanupRequestInput} from '../local-node/request-preparation-adapter.mjs';
import resources from './ordinary-node-resource-runtime.cjs';

import type {RequestPreparationState} from '../local-node/request-preparation-adapter.mjs';

type ResourcePort = Parameters<typeof localResourceResultReadLimits>[0]['clientLocalPreparationResourceLimits'];
type ResourceArgs = Parameters<ResourcePort>;
type MemorySelection = [bigint | undefined, bigint | undefined];
type Admission = {
  original: object;
  ports: NonNullable<ReturnType<typeof resources.prepareOriginalLocalPreparationPorts>>;
};

test('selected memory reaches collection limits on initial and equal Saved configuration', () => {
  const memory = {retainedBytes: 67108864, executionBytes: 134217728};
  const policy = {}, calls: MemorySelection[] = [];
  const moon = {clientLocalResourcePolicyOriginal: () => policy,
    clientLocalPreparationResourceLimits(original: ResourceArgs[0], r?: bigint, e?: bigint) {
      assert.strictEqual(original, policy); calls.push([r, e]);
      return [1n, 1n, 1n, 20000000n, r ?? 536870912n, e ?? 536870912n];
    }, clientLocalResourcePolicyRowCeiling: () => 1000000};
  const first = localResourceResultReadLimits(moon, memory);
  assert.deepEqual(localResourceResultReadLimits(moon, {...memory}), first);
  assert.equal(first.maxRetainedValueBytes, 67108864);
  assert.equal(first.maxRowRetainedValueBytes, memory.retainedBytes);
  assert.equal(first.maxBatchRetainedValueBytes, 10485760);
  assert.equal(localResourceResultReadLimits(moon).maxRetainedValueBytes, 536870912);
  assert.deepEqual(calls, [[67108864n,134217728n], [67108864n,134217728n], [undefined,undefined]]);
});

test('row and batch limits retain the finite Common selection independently of wire framing', () => {
  const original = {};
  let retained = 64n * 1024n * 1024n;
  const moon = {
    clientLocalResourcePolicyOriginal: () => original,
    clientLocalPreparationResourceLimits(policy: ResourceArgs[0]) {
      assert.strictEqual(policy, original);
      return [1n, 1n, 1n, 65536n, retained, retained];
    },
    clientLocalResourcePolicyRowCeiling: () => 20,
  };
  const wide = localResourceResultReadLimits(moon);
  assert.equal(wide.maxRowRetainedValueBytes, 64 * 1024 * 1024);
  assert.equal(wide.maxRowWireBytes, 65536);
  assert.equal(wide.maxBatchRetainedValueBytes, 10 * 1024 * 1024);
  retained = 512n * 1024n;
  const tight = localResourceResultReadLimits(moon);
  assert.equal(tight.maxRowRetainedValueBytes, 512 * 1024);
  assert.equal(tight.maxRowWireBytes, 65536);
  assert.equal(tight.maxBatchRetainedValueBytes, 512 * 1024);
});

test('memory snapshot rejects partial and inexact representation without inventing Core positivity rules', () => {
  for (const value of [null, [], {}, {retainedBytes: 1},
    {retainedBytes: 1, executionBytes: '2'}, {retainedBytes: NaN, executionBytes: 2},
    {retainedBytes: Number.MAX_SAFE_INTEGER + 1, executionBytes: 2},
    {retainedBytes: -0, executionBytes: 2}, {retainedBytes: 1, executionBytes: 2, extra: 3}]) {
    assert.throws(() => snapshotRequestMemory(value), {code: 'InvalidInstalledRequestMemory'});
  }
  // The actual Common projection, not this representation bridge, rejects zero/negative limits.
  assert.deepEqual(snapshotRequestMemory({retainedBytes: 0, executionBytes: -1}),
    {retainedBytes: 0, executionBytes: -1});
});

test('same original Resource supplier receives the Core pair once and cannot be reopened or resized', () => {
  // Actual Resource supplier/adapter; Core phase results are explicit doubles.
  // Real Common admission and tariff coverage is in the MoonBit components.
  const policy = {}, parent = {}, input = {}, calls: MemorySelection[] = []; let admission!: Admission;
  const ok = (value: unknown) => ({$tag: 1, _0: value});
  const moon = {
    clientLocalResourcePolicyOriginal: () => policy,
    clientLocalPreparationResourceLimits(original: ResourceArgs[0], r?: bigint, e?: bigint) {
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
  const memory = snapshotRequestMemory({retainedBytes: 67108864, executionBytes: 134217728});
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
