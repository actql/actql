import assert from 'node:assert/strict';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {setImmediate as scheduleImmediate, setTimeout as scheduleTimeout} from 'node:timers';
import {createCapturedPublicationControls} from './runtime-captured-publication-control.mjs';
import {createPublicationValidationControls} from './runtime-publication-validation-control.mjs';

type CaptureBindings = Parameters<typeof createCapturedPublicationControls>[0];
type CapturePorts = Parameters<typeof createCapturedPublicationControls>[1];
type ValidationBindings = Parameters<typeof createPublicationValidationControls>[0];
type ValidationPorts = Parameters<typeof createPublicationValidationControls>[1];
type TimerCounts = {yields: number; timers: number};
type TimerOptions = {onYield?: (count: number) => void; immediate?: boolean};
type YieldFixtureOptions = TimerOptions & {
  pending?: number; advance?: (count: number) => unknown;
  finish?: () => unknown; inspect?: (value: unknown) => unknown;
};


// Keep the same scheduling and cancellation observations at the exported
// controls. Only the Common calls selected by these cases are supplied here.
const limits = {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64};
const ok = (value: unknown) => ({$tag: 1, _0: value});
const identity = <Value,>(value: Value) => value;

async function observeYields<Value>(t: TestContext, counts: TimerCounts,
  {onYield, immediate}: TimerOptions, run: () => Value | PromiseLike<Value>) {
  const timeout = t.mock.method(globalThis, 'setTimeout', (callback: () => void, delay: number) => {
    counts.timers++;
    assert.equal(delay, 0);
    assert(!immediate, 'A bounded serialization yield must not start a delay timer');
    return scheduleTimeout(callback, delay);
  });
  const descriptor = Object.getOwnPropertyDescriptor(globalThis, 'setImmediate')!;
  let turn;
  try {
    if (immediate) {
      turn = t.mock.method(globalThis, 'setImmediate', (callback: () => void) => {
        counts.yields++;
        return scheduleImmediate(() => {
          onYield?.(counts.yields);
          callback();
        });
      });
    } else {
      Object.defineProperty(globalThis, 'setImmediate', {...descriptor, value: undefined});
    }
    return await run();
  } finally {
    if (immediate) turn?.mock.restore();
    else Object.defineProperty(globalThis, 'setImmediate', descriptor);
    timeout.mock.restore();
  }
}

function fixture(t: TestContext, {pending = 3, advance, finish, inspect = identity,
  onYield, immediate = true}: YieldFixtureOptions = {}) {
  const preparation = Object.freeze({original: 'preparation'});
  const result = Object.freeze({original: 'captured'});
  const counts = {advance: 0, finish: 0, cancel: 0, yields: 0, timers: 0};
  const moon = {
    strategyPublicationEvidenceWorkspace: identity,
    strategyPublicationWorkQuantum: () => 4096,
    strategyBeginOriginalEffectFreeCapturedRun(
      prepare: Parameters<CaptureBindings['strategyBeginOriginalEffectFreeCapturedRun']>[0],
    ) {
      const build = (count: number, at: (index: number) => unknown) =>
        Array.from({length: count}, (_, index) => at(index));
      return prepare(() => preparation, build, build, build, build, build);
    },
    strategyCapturedRunPreparationLimits(value: unknown) {
      assert.strictEqual(value, preparation);
      return ok([limits.maxWireBytes, limits.maxNodes, limits.maxDepth]);
    },
    strategyCapturedRunAdvance(value: unknown, quantum: number) {
      assert.strictEqual(this, moon);
      assert.strictEqual(value, preparation);
      assert.equal(quantum, 4096);
      counts.advance++;
      return ok(advance ? advance(counts.advance) : counts.advance > pending);
    },
    strategyCapturedRunFinishRetained(value: unknown) {
      assert.strictEqual(this, moon);
      assert.strictEqual(value, preparation);
      counts.finish++;
      return ok(finish ? finish() : result);
    },
    strategyCapturedRunCancel(value: unknown) {
      assert.strictEqual(this, moon);
      assert.strictEqual(value, preparation);
      counts.cancel++;
    },
  };
  const {effectFreeCaptureControls} = createCapturedPublicationControls(moon as unknown as CaptureBindings, {
    capturedComputationPreparations: new WeakMap(), token: identity,
    evidenceToken: identity, snapshotToken: identity, sourceAdvanceToken: identity,
    contentCaptures: () => [],
    buildContentCaptures: (build: Parameters<CapturePorts['buildContentCaptures']>[0]) =>
      build(0, () => assert.fail('no Content generations')),
    captureContractLimits: identity, inspect,
  } as unknown as CapturePorts);
  const capture = (signal?: AbortSignal) => observeYields(t, counts, {onYield, immediate}, () =>
    effectFreeCaptureControls.issueEffectFreeCapturedRun({runDefinition: undefined, invocation: undefined,
      definitions: [], artifacts: [], manifest: undefined, receipt: undefined},
      {snapshots: [], authoringContext: undefined, pendingSourceStateAdvances: [], modelEvidence: []}, limits, signal));
  const validate = (advance: ValidationBindings['strategyEffectFreeChainCheckAdvance'],
    finish: ValidationBindings['strategyEffectFreeChainCheckFinish'],
    cancel: ValidationBindings['strategyEffectFreeChainCheckCancel'], signal?: AbortSignal) => {
    const {effectFreeChainValid} = createPublicationValidationControls({
      strategyPublicationEvidenceWorkspace: identity,
      strategyPublicationWorkQuantum: () => 4096,
      strategyBeginEffectFreeChainCheck: (prepare: Parameters<ValidationBindings['strategyBeginEffectFreeChainCheck']>[0]) => prepare(() => preparation,
        (count, at) => Array.from({length: count}, (_, index) => at(index))),
      strategyEffectFreeChainCheckAdvance: advance,
      strategyEffectFreeChainCheckFinish: finish,
      strategyEffectFreeChainCheckCancel: cancel,
    } as unknown as ValidationBindings, {capturedComputationPreparations: new WeakMap(), token: identity,
      issuanceLimits: identity} as unknown as ValidationPorts);
    return observeYields(t, counts, {onYield, immediate}, () =>
      effectFreeChainValid({}, {}, [], [], {}, {}, {}, limits, signal));
  };
  return {preparation, result, counts, capture, validate};
}

test('captured issuance yields by event-loop turns without delay timers',async t=>{
  let anotherTurn=false;setImmediate(()=>{anotherTurn=true;});
  const f=fixture(t, {advance:n=>{if(n>1)assert(anotherTurn,'Other queued turns must run between bounded quanta');return n===4;}});
  assert.strictEqual(await f.capture(),f.result);
  assert.deepEqual(f.counts,{advance:4,finish:1,cancel:0,yields:3,timers:0});
});

test('publication validation yields by event-loop turns without delay timers',async t=>{
  const f=fixture(t);let steps=0,finished=0,cancelled=0;
  assert.strictEqual(await f.validate((value,quantum)=>{
    assert.strictEqual(value,f.preparation);assert.equal(quantum,4096);return ++steps===4?1:0;
  },value=>{assert.strictEqual(value,f.preparation);finished++;return true;},value=>{assert.strictEqual(value,f.preparation);cancelled++;}),true);
  assert.equal(steps,4);assert.equal(finished,1);assert.equal(cancelled,1);assert.equal(f.counts.yields,3);assert.equal(f.counts.timers,0);
});

test('already complete captured issuance does not yield or cancel',async t=>{
  const f=fixture(t, {pending:0});assert.strictEqual(await f.capture(),f.result);
  assert.deepEqual(f.counts,{advance:1,finish:1,cancel:0,yields:0,timers:0});
});

test('captured issuance abort after a yielded turn retains original reason and cancels once',async t=>{
  const abort=new AbortController(),reason=new Error('original stop');
  const f=fixture(t, {onYield:()=>abort.abort(reason)});
  await assert.rejects(f.capture(abort.signal),error=>error===reason);
  assert.deepEqual(f.counts,{advance:1,finish:0,cancel:1,yields:1,timers:0});
});

test('captured issuance advance and inspection failures cancel the same preparation',async t=>{
  const reason=new Error('original failure');
  for(const options of[{advance:()=>{throw reason;}},{pending:0,inspect:()=>{throw reason;}}]){
    const f=fixture(t, options);await assert.rejects(f.capture(),error=>error===reason);assert.equal(f.counts.cancel,1);
  }
});

test('publication refusal and invalid progress cancel without a yield or finish',async t=>{
  for(const progress of[-1,2]){const f=fixture(t);let cancellations=0;
    const run=f.validate(()=>progress,()=>assert.fail('No finish for non-success'),value=>{assert.strictEqual(value,f.preparation);cancellations++;});
    if(progress===-1)assert.strictEqual(await run,false);else await assert.rejects(run,/Invalid publication validation progress/);
    assert.equal(cancellations,1);assert.equal(f.counts.yields,0);assert.equal(f.counts.timers,0);
  }
});

test('publication abort after a yielded turn cancels once without another quantum',async t=>{
  const abort=new AbortController(),reason=new Error('original validation stop');
  const f=fixture(t, {onYield:()=>abort.abort(reason)});let steps=0,cancellations=0;
  await assert.rejects(f.validate(()=>{steps++;return 0;},()=>assert.fail('No finish after abort'),()=>{cancellations++;},abort.signal),error=>error===reason);
  assert.equal(steps,1);assert.equal(cancellations,1);assert.equal(f.counts.yields,1);assert.equal(f.counts.timers,0);
});

test('publication finish failure preserves its original error and cancellation',async t=>{
  const f=fixture(t),reason=new Error('original finish failure');let cancelled=0;
  await assert.rejects(f.validate(()=>1,()=>{throw reason;},()=>{cancelled++;}),error=>error===reason);
  assert.equal(cancelled,1);assert.equal(f.counts.yields,0);
});

test('embeddings without setImmediate retain the existing asynchronous timer fallback',async t=>{
  const f=fixture(t, {pending:1,immediate:false});
  assert.strictEqual(await f.capture(),f.result);
  let steps=0,cancelled=0;
  assert.strictEqual(await f.validate(()=>++steps===2?1:0,()=>true,()=>{cancelled++;}),true);
  assert.equal(f.counts.yields,0);assert.equal(f.counts.timers,2);assert.equal(cancelled,1);
});

test('Program publication registers replay from the original export and issued artifact', async () => {
  const publication = Object.freeze({original: 'publication'});
  const output = Object.freeze({original: 'output'});
  const artifact = Object.freeze({name: 'result_artifact'});
  const artifactToken = Object.freeze({original: 'artifact'});
  const opaqueSnapshot = Object.freeze({original: 'snapshot'});
  const snapshot = Object.freeze({kind: 'captured-result-snapshot' as const});
  let registrations = 0;
  const moon = {
    clientProgramRegisterReplayedSnapshot(actualPublication: unknown, actualOutput: unknown, actualArtifact: unknown) {
      assert.strictEqual(actualPublication, publication);
      assert.strictEqual(actualOutput, output);
      assert.strictEqual(actualArtifact, artifactToken);
      registrations++;
      return ok(opaqueSnapshot);
    },
  };
  const {snapshotControls} = createCapturedPublicationControls(moon as unknown as CaptureBindings, {
    token(value) {
      assert.strictEqual(value, artifact);
      return artifactToken;
    },
    inspectSnapshot(value) {
      assert.strictEqual(value, opaqueSnapshot);
      return snapshot;
    },
  } as CapturePorts);
  const outputLimits = {maxLogicalWireBytes: limits.maxWireBytes,
    maxLogicalWireNodes: limits.maxNodes, maxLogicalWireDepth: limits.maxDepth};
  const abort = new AbortController();
  const reason = new Error('Result replay stopped');
  abort.abort(reason);
  await assert.rejects(snapshotControls.admitCompletedResultSnapshot(output, outputLimits,
    abort.signal, publication, artifact), error => error === reason);
  assert.equal(registrations, 0);
  assert.strictEqual(await snapshotControls.admitCompletedResultSnapshot(output, outputLimits,
    undefined, publication, artifact), snapshot);
  assert.equal(registrations, 1);
});
