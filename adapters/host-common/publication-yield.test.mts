import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {setImmediate as scheduleImmediate, setTimeout as scheduleTimeout} from 'node:timers';
import {parse} from 'acorn';
import {createCapturedPublicationControls} from './runtime-captured-publication-control.mjs';
import {createPublicationValidationControls} from './runtime-publication-validation-control.mjs';
import {publishCompletedEffectFreeRun} from './completed-run-publication.mjs';
import {publishEffectFreeRun, RunPublicationError} from './run-publication.mjs';
import {retainFirstAndLatestCleanupError} from './managed-failure.mjs';
import {checkedLocalManagedAdvance} from '../local-node/managed-advance-diagnostic.mjs';
import {prepareLocalCarrierSnapshot} from '../local-node/carrier-snapshot.mjs';
import type {SynchronousResultCheck} from './runtime-result.mjs';
import type {LeasedOutputBody, LocalStoreLease, withLocalExecutionPauseHandler} from '../local-node/retained-store.mjs';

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
type Publication = Parameters<typeof publishEffectFreeRun>[0];
type Control = Publication['control'];
type Store = Publication['store'];
type Mutable<Value> = {-readonly [Key in keyof Value]: Value[Key]};
type PublicationFailure = Omit<RunPublicationError, 'cleanupHandle'> & {
  cleanupHandle: {status(): {pending: boolean}; retry(): Promise<{pending: boolean}>};
};


// Keep the same scheduling and cancellation observations at the exported
// controls. Only the Common calls selected by these cases are supplied here.
const limits = {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64};
const ok = (value: unknown) => ({$tag: 1, _0: value});
const identity = <Value,>(value: Value) => value;
const checked = identity as SynchronousResultCheck;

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
      assert.equal(quantum, 256);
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
    assert.strictEqual(value,f.preparation);assert.equal(quantum,256);return ++steps===4?1:0;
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

function snapshotFixture(t: TestContext,
  {pending = 3, advance, finish, inspect = identity, onYield, immediate = true}: YieldFixtureOptions = {}) {
  const publication=Object.freeze({original:'publication'}),output=Object.freeze({original:'output'});
  const snapshot=Object.freeze({original:'snapshot'}),result=Object.freeze({original:'snapshot result'});
  const counts={begin:0,advance:0,finish:0,cancel:0,yields:0,timers:0};
  const moon={
    clientProgramBeginSnapshot(actualPublication: unknown, actualOutput: unknown) {
      assert.strictEqual(this,moon);assert.strictEqual(actualPublication,publication);
      assert.strictEqual(actualOutput,output);counts.begin++;return ok(snapshot);
    },
    clientProgramAdvanceSnapshot(value: unknown, quantum: number) {
      assert.strictEqual(this,moon);assert.strictEqual(value,snapshot);assert.equal(quantum,256);
      counts.advance++;return ok(advance ? advance(counts.advance) : [counts.advance > pending, 256]);
    },
    clientProgramFinishSnapshot(value: unknown) {
      assert.strictEqual(this,moon);assert.strictEqual(value,snapshot);counts.finish++;
      return ok(finish ? finish() : result);
    },
    clientProgramCancelSnapshot(value: unknown) {
      assert.strictEqual(this,moon);assert.strictEqual(value,snapshot);counts.cancel++;
    },
  };
  const {snapshotControls} = createCapturedPublicationControls(moon as unknown as CaptureBindings, {
    inspectSnapshot: inspect,
  } as unknown as CapturePorts);
  return {counts, result,
    run: (signal?: AbortSignal) => observeYields(t, counts, {onYield, immediate}, () =>
      snapshotControls.admitCompletedResultSnapshot(output, {maxLogicalWireBytes: limits.maxWireBytes,
        maxLogicalWireNodes: limits.maxNodes, maxLogicalWireDepth: limits.maxDepth}, signal, publication))};
}

test('Program snapshot yields bounded quanta by event-loop turns without delay timers',async t=>{
  let anotherTurn=false;setImmediate(()=>{anotherTurn=true;});
  const f=snapshotFixture(t, {advance:n=>{
    if(n>1)assert(anotherTurn,'A queued Host turn must run before the next snapshot quantum');
    return [n===4,256];
  }});
  assert.strictEqual(await f.run(),f.result);
  assert.deepEqual(f.counts,{begin:1,advance:4,finish:1,cancel:0,yields:3,timers:0});
});

test('Program snapshot preserves long finite polling without accumulating delay timers',async t=>{
  const f=snapshotFixture(t, {pending:2036});assert.strictEqual(await f.run(),f.result);
  assert.deepEqual(f.counts,{begin:1,advance:2037,finish:1,cancel:0,yields:2036,timers:0});
});

test('Program snapshot abort after a yielded turn cancels the same original once',async t=>{
  const abort=new AbortController(),reason=new Error('original snapshot stop');
  const f=snapshotFixture(t, {onYield:()=>abort.abort(reason)});
  await assert.rejects(f.run(abort.signal),error=>error===reason);
  assert.deepEqual(f.counts,{begin:1,advance:1,finish:0,cancel:1,yields:1,timers:0});
});

test('Program snapshot keeps original advance finish and inspection failures',async t=>{
  const reason=new Error('original snapshot failure');
  for(const options of [{advance:()=>{throw reason;}},
    {pending:0,finish:()=>{throw reason;}},{pending:0,inspect:()=>{throw reason;}}]) {
    const f=snapshotFixture(t, options);await assert.rejects(f.run(),error=>error===reason);
    assert.equal(f.counts.cancel,1);assert.equal(f.counts.yields,0);assert.equal(f.counts.timers,0);
  }
});

test('Program snapshot refuses malformed progress before another quantum or finish',async t=>{
  for(const progress of [[],[1,256],[false,-1],[false,0.5],[true,NaN]]) {
    const f=snapshotFixture(t, {advance:()=>progress});
    await assert.rejects(f.run(),/Invalid original snapshot progress/);
    assert.deepEqual(f.counts,{begin:1,advance:1,finish:0,cancel:1,yields:0,timers:0});
  }
});

test('Program snapshot already complete does not yield or cancel',async t=>{
  const f=snapshotFixture(t, {pending:0});assert.strictEqual(await f.run(),f.result);
  assert.deepEqual(f.counts,{begin:1,advance:1,finish:1,cancel:0,yields:0,timers:0});
});

test('Program snapshot keeps the asynchronous timer fallback without setImmediate',async t=>{
  const f=snapshotFixture(t, {pending:2,immediate:false});assert.strictEqual(await f.run(),f.result);
  assert.deepEqual(f.counts,{begin:1,advance:3,finish:1,cancel:0,yields:0,timers:2});
});

// The private Local run/finalization turns retain their precise timer and
// pause observations here. Carrier snapshot cases use the exported transport.
function localDeclarations(path: string, names: readonly string[]) {
  const text = readFileSync(new URL(path, import.meta.url), 'utf8');
  const selected = [];
  for (const node of parse(text, {ecmaVersion:'latest',sourceType:'module'}).body) {
    if (node.type === 'VariableDeclaration' &&
        node.declarations.some(item => item.id.type === 'Identifier' && names.includes(item.id.name)) ||
        node.type === 'FunctionDeclaration' && node.id !== null && names.includes(node.id.name)) {
      selected.push(text.slice(node.start, node.end));
    }
  }
  assert.equal(selected.length, names.length);
  return selected.join('\n');
}
const managedLocalSource = localDeclarations('../local-node/strategy-bundle.mjs', [
  'yieldToHost', 'managedWorkQuantum', 'managedFinalizationQuantum',
  'validateManagedAdvance', 'stopBoundedExecution',
  'runManagedExecution', 'runManagedFinalization',
]);
type LocalOperations = {
  advance(quantum: number): unknown;
  prepare_finalization?(...args: unknown[]): unknown;
  advance_finalization?(quantum: number): unknown;
  request_cancel?(): unknown;
  execution_stopped?(): boolean;
};
type PauseHandler = Parameters<typeof withLocalExecutionPauseHandler>[1];
type LocalTurns = {
  runManagedExecution(operations: LocalOperations, checked: SynchronousResultCheck,
    signal?: AbortSignal, faultInjection?: undefined, task?: number, handlePause?: PauseHandler): Promise<void>;
  runManagedFinalization(operations: LocalOperations, checked: SynchronousResultCheck,
    signal?: AbortSignal, payload?: string, storageBytes?: number, available?: () => boolean): Promise<void>;
};
function localLoops({immediate = true, onYield}: Omit<TimerOptions, 'onYield'> & {onYield?: () => void} = {}) {
  const counts = {yields:0,timers:0};
  const timer = (callback: () => void, delay: number) => {
    counts.timers++; assert.equal(delay,0);
    assert(!immediate,'A cooperative Local turn must not start a delay timer');
    return setTimeout(callback,delay);
  };
  const turn = immediate ? (callback: () => void) => {
    counts.yields++;
    return setImmediate(() => {onYield?.();callback();});
  } : undefined;
  const managed = new Function('setTimeout','setImmediate','checkedLocalManagedAdvance',managedLocalSource +
    ';return {runManagedExecution,runManagedFinalization};')(timer,turn,checkedLocalManagedAdvance) as LocalTurns;
  return {...managed, counts};
}

test('Local execution and finalization yield fixed quanta without delay timers',async()=>{
  const f=localLoops(); let advanced=0,finalized=0,otherTurn=false;
  setImmediate(()=>{otherTurn=true;});
  const operations={
    advance(quantum: number){assert.strictEqual(this,operations);assert.equal(quantum,256);
      if(advanced>0)assert(otherTurn);return{complete:++advanced===3,progress:BigInt(advanced),work:1n};},
    prepare_finalization(...args: unknown[]){assert.deepEqual(args,['payload',3,available]);},
    advance_finalization(quantum: number){assert.strictEqual(this,operations);assert.equal(quantum,32);
      return{complete:++finalized===3,progress:BigInt(finalized),work:1n};},
  };
  const available=()=>true;
  await f.runManagedExecution(operations,checked);
  await f.runManagedFinalization(operations,checked,undefined,'payload',3,available);
  assert.equal(advanced,3);assert.equal(finalized,3);
  assert.deepEqual(f.counts,{yields:4,timers:0});
});

test('Local physical waiting and settlement await the original port without cooperative polling',async()=>{
  for(const paused of[{waiting:true},{settlement:0}]){
    const f = localLoops();
    let advances = 0, release!: (value: {action: 'resume'}) => void, entered!: () => void;
    const ready=new Promise<void>(resolve=>{entered=resolve;});
    const operations={advance(){return ++advances===1
      ?{complete:false,progress:0n,work:0n,...paused}
      :{complete:true,progress:1n,work:1n};}};
    const flight=f.runManagedExecution(operations,checked,undefined,undefined,7,
      packet=>{assert.equal(packet.task,7);entered();return new Promise(resolve=>{release=resolve;});});
    await ready;await new Promise(resolve=>setImmediate(resolve));
    assert.equal(advances,1);assert.deepEqual(f.counts,{yields:0,timers:0});
    release({action:'resume'});await flight;assert.equal(advances,2);
  }
});

test('Local execution and finalization retain abort reason and bounded stop after a turn',async()=>{
  for(const finalization of[false,true]){
    const controller=new AbortController(),reason=new Error('original Local stop');
    const f=localLoops({onYield:()=>controller.abort(reason)});
    let advanced=0,cancelled=0,stopped=false;
    const operations={
      advance(quantum: number){advanced++;assert.equal(quantum,cancelled?1:256);
        if(cancelled)stopped=true;return{complete:false,progress:1n,work:1n};},
      request_cancel(){cancelled++;},execution_stopped:()=>stopped,
      prepare_finalization(){},
      advance_finalization(quantum: number){assert.equal(quantum,32);advanced++;return{complete:false,progress:1n,work:1n};},
    };
    const flight=finalization
      ?f.runManagedFinalization(operations,checked,controller.signal)
      :f.runManagedExecution(operations,checked,controller.signal);
    await assert.rejects(flight,error=>error===reason);
    assert.equal(cancelled,1);assert.equal(advanced,2);assert(stopped);
    assert.deepEqual(f.counts,{yields:1,timers:0});
  }
});

function localSnapshotFixture({signal, cleanupFailure}: {signal?: AbortSignal; cleanupFailure?: Error} = {}) {
  const events: string[] = [],content={cid:'sha256:'+'a'.repeat(64),bytes:3};
  let saves = 0, reloads = 0, released!: () => boolean;
  const body: LeasedOutputBody = {...content,available:()=>true,close(){events.push('body-close');},
    async consume(consume){events.push('read');await consume(new TextEncoder().encode('abc'));events.push('read-end');}};
  const store: LocalStoreLease = {reserve(bytes){assert.equal(bytes,16);return{
    async start(){events.push('start');},async append(part){events.push('append:'+part);},
    async seal(actual){assert.strictEqual(actual,content);events.push('seal');return body;},
  };},close(){events.push('store-close');},
    async cleanup(){events.push('cleanup');if(cleanupFailure)throw cleanupFailure;},
    status:()=>({reservedBytes:0,cleanupPending:false}),
  };
  const operation={key:'original-task',maximum_bytes:16,maximum_frame_bytes:16,
    advance_save(quantum: number){assert.equal(quantum,32);return{complete:++saves===3,progress:BigInt(saves),work:1n};},
    take_output:()=>['a','b','c'][saves-1],content:()=>content,
    release_source(cid: string){assert.equal(cid,content.cid);events.push('release-source');},
    begin_reload(text: string, available: () => boolean){assert.equal(text,'abc');assert(available());assert(events.includes('read-end'));events.push('reload');},
    advance_reload(quantum: number){assert.equal(quantum,32);return{complete:++reloads===3,progress:BigInt(reloads),work:1n};},
    finish(){assert(released());assert(events.includes('cleanup'));events.push('finish');},
  };
  const owner=prepareLocalCarrierSnapshot({prepare_carrier_snapshot(check){released=check;return operation;}},
    async()=>store,checked,signal);
  return{owner,events,get saves(){return saves;},get reloads(){return reloads;}};
}

test('Local snapshot yields during save and reload while retaining read-end and cleanup ordering', async t => {
  const counts = {yields: 0, timers: 0};
  const s = localSnapshotFixture();
  const result = await observeYields(t, counts, {immediate: true}, s.owner.roundtrip);
  assert(result);
  assert.equal(result.restored,true);assert.equal(result.temporaryBodyReclaimed,true);
  assert.equal(s.saves,3);assert.equal(s.reloads,3);
  assert.deepEqual(counts, {yields: 4, timers: 0});
  assert(s.events.indexOf('seal')<s.events.indexOf('release-source'));
  assert(s.events.indexOf('read-end')<s.events.indexOf('reload'));
  assert(s.events.indexOf('cleanup')<s.events.indexOf('finish'));
  assert.deepEqual(s.owner.cleanupHandle.status(),{pending:false});
});

test('Local snapshot cancellation at a yielded turn retains its original cleanup duty', async t => {
  const controller = new AbortController(), reason = new Error('original snapshot stop');
  const counts = {yields: 0, timers: 0};
  const s = localSnapshotFixture({signal: controller.signal});
  const run = observeYields(t, counts, {immediate: true, onYield: () => controller.abort(reason)}, s.owner.roundtrip);
  await assert.rejects(run, error => error === reason);
  assert.equal(s.saves,1);assert.equal(s.reloads,0);
  assert(!s.events.includes('seal'));assert(!s.events.includes('finish'));
  assert.deepEqual(s.owner.cleanupHandle.status(),{pending:true});
  assert.deepEqual(await s.owner.cleanupHandle.retry(),{pending:false});
  assert.deepEqual(counts, {yields: 1, timers: 0});
});

test('Local snapshot cleanup failure after reload is not acknowledged by scheduling',async()=>{
  const reason = new Error('original cleanup failure');
  const s = localSnapshotFixture({cleanupFailure: reason});
  await assert.rejects(s.owner.roundtrip(),error=>error===reason);
  assert.equal(s.reloads,3);assert(!s.events.includes('finish'));
  assert.deepEqual(s.owner.cleanupHandle.status(),{pending:true});
});

test('Local loops retain the asynchronous timer fallback outside immediate-capable embeddings', async t => {
  const f=localLoops({immediate:false});let steps=0;
  await f.runManagedExecution({advance:()=>({complete:++steps===2,progress:BigInt(steps),work:1n})},checked);
  const {owner} = localSnapshotFixture();
  await observeYields(t, f.counts, {immediate: false}, owner.roundtrip);
  assert.deepEqual(f.counts,{yields:0,timers:5});
});

// Execute the actual publication entry/Unknown cleanup and completed caller
// with explicit semantic and payload ports. These counters establish managed
// alias transfer, not a new Common issuer, physical ACK or normal Host result.
type ExtractedLifetime = {
  uncertainFailure(primary: unknown, reconciliation: unknown, recordFailure: unknown,
    control: Pick<Control, 'publicationUnknownRetryAction'>,
    reconcile: () => Promise<{outcome: 'uncommitted'}>, retire: () => void): PublicationFailure;
};
function publicationLifetimeLoops() {
  const text = readFileSync(new URL('./run-publication.mjs', import.meta.url), 'utf8');
  const names = new Set(['RunPublicationError', 'member', 'fail', 'cleanupState', 'uncertainFailure']);
  const declarations = parse(text, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .map(node => node.type === 'ExportNamedDeclaration' ? node.declaration : node)
    .filter(node => node != null && (
      (node.type === 'FunctionDeclaration' || node.type === 'ClassDeclaration') && node.id != null && names.has(node.id.name) ||
      node.type === 'VariableDeclaration' && node.declarations.some(item => item.id.type === 'Identifier' && names.has(item.id.name))))
    .map(node => text.slice(node!.start, node!.end)).join('\n');
  return new Function('retainFirstAndLatestCleanupError', declarations +
    '\nreturn {uncertainFailure};')(
      retainFirstAndLatestCleanupError) as ExtractedLifetime;
}

test('publication caller forwards its original Index to the existing Store commit', async () => {
  const f = publicationCommitCallerFixture();
  const {store, evidence} = f.options;
  const handles = Object.freeze([Object.freeze({})]);
  const commit = store.commitIndex;
  let calls = 0;
  store.commitIndex = function (...args) {
    calls++;
    const [wire, inventory, selected, original, prepared] = args;
    assert.strictEqual(this, store);
    assert.equal(wire, f.index.wire);
    assert.strictEqual(original, f.index);
    assert.deepEqual(inventory, [evidence.runDefinition.identity, f.request.identity, f.attempt.identity]);
    assert.deepEqual(selected, evidence);
    assert.strictEqual(selected.capturedRun, evidence.capturedRun);
    assert.strictEqual(prepared[0], handles[0]);
    return Reflect.apply(commit, this, args);
  };
  const run = publishEffectFreeRun({...f.options, preparedHandles: handles});
  await f.committing;
  f.acknowledge();
  const result = await run;
  assert.strictEqual(result.index, f.index);
  assert.equal(result.committed, true);
  assert.equal(calls, 1);
});

function publicationCommitCallerFixture({committed = true, differentIndex = false} = {}) {
  // Exercise the complete actual caller with explicit semantic/Store ports.
  // These ports do not establish a Common verdict or physical durability ACK.
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const contract = (name: string, digit: string, body = {}) => Object.freeze({name,
    identityField: name + '_cid', identity: cid(digit),
    wire: JSON.stringify({...body, [name + '_cid']: cid(digit)})});
  const original = contract('run_definition', '1');
  const request = contract('publication_request', '2');
  const attempt = contract('publication_attempt', '3');
  const index = contract('public_index_entry', '4', {publication_attempt_cid: attempt.identity});
  const selected = differentIndex
    ? contract('public_index_entry', '5', {publication_attempt_cid: attempt.identity}) : index;
  const record = contract('publication_record', '6');
  const setup: ReturnType<Control['publicationSetupAction']>[] = ['check_existing_commit', 'check_initial_active', 'persist_contracts', 'enter_attempt_progress'];
  const progress: ReturnType<Control['publicationAttemptAction']>[] = ['issue_index', 'commit_index'];
  const reads: {identity: string; name: string}[] = [], events: string[] = [];
  let acknowledge!: () => void;
  const ack = new Promise<void>(resolve => {acknowledge = resolve;});
  let entered!: () => void;
  const committing = new Promise<void>(resolve => {entered = resolve;});
  const control: Mutable<Control> = {
    issuePublicationRequest: () => request, issuePublicationAttempt: () => attempt,
    issuePublicIndexEntry: () => index, issuePublicationRecord: () => assert.fail('No append needed in this fixture'),
    publicationSetupAction: () => setup.shift()!, publicationAttemptAction: () => progress.shift()!,
    publicationCancellationAction: () => assert.fail('No cancellation'),
    committedPublicationFinalizationAction: () => 'finished',
    supersededPublicationFinalizationAction: () => assert.fail('Same original attempt'),
    publicationCommitFailureAction: () => assert.fail('No commit failure in success fixture'),
    publicationUnknownRetryAction: () => assert.fail('No retry'),
    effectFreeChainValid: () => true, effectFreeCommitValid: () => true,
    admit: () => assert.fail('No caller-side re-admission'),
    retireCapturedComputation(value: unknown) {assert.strictEqual(value, original);events.push('retire');},
  };
  const store: Mutable<Store> = {
    putPublicationContract: async () => {}, putOriginalPublicationContracts: async () => {},
    createAttempt: async () => {}, latestRecordContract: async () => record,
    appendRecord: async () => assert.fail('No append needed'),
    inspectCommittedIndex: async () => undefined, confirmCommittedIndex: async () => undefined,
    validateCommittedEvidence: async () => assert.fail('No existing commit'),
    retireUncommittedPublication: async () => assert.fail('Same original attempt'),
    async commitIndex(wire, _inventory, _evidence, originalIndex) {
      assert.equal(wire, index.wire);assert.strictEqual(originalIndex, index);
      events.push('commit');entered();await ack;events.push('ack');
      return {entry: JSON.parse(selected.wire), committed, idempotent: !committed};
    },
    async readPublicationContract(identity, name) {
      reads.push({identity, name});
      if (name === 'public_index_entry') {assert.equal(identity, selected.identity);return selected;}
      assert.equal(name, 'publication_attempt');assert.equal(identity, attempt.identity);return attempt;
    },
  };
  const evidence = {runDefinition: original, invocation: original,
    definitions: [original], artifacts: [original], derivations: [], orderings: [],
    retentions: [], durableBindings: [original], manifest: original, receipt: original, capturedRun: original};
  const options: Mutable<Publication> & {store: Mutable<Store>; control: Mutable<Control>} = {store, control, evidence,
    request: {namespaceId: 'namespace', authorityScopeCid: cid('7'),
      publicationPolicyCid: cid('8'), publicationTargetCid: cid('9'), requestedAt: 'original-time'},
    attempt: {attemptId: 'original-attempt', fenceCid: cid('a'),
      externalIdempotencyKey: undefined, startedAt: 'original-time'},
    limits: {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64},
    now: () => 'original-time', signal: undefined};
  return {options, index, selected, request, attempt, reads, events, committing, acknowledge};
}

function publicationCommitLookupFixture(primary: Error, observeLookup: () => void) {
  const f = publicationCommitCallerFixture(), {control, store, evidence} = f.options;
  const index = Object.freeze({...f.index, wire: JSON.stringify({...JSON.parse(f.index.wire),
    publication_request_cid: f.request.identity})});
  const calls = {commits: 0, lookups: 0, validations: 0};
  control.issuePublicIndexEntry = () => index;
  control.publicationCommitFailureAction = (attempted, failed, found) => {
    if (!attempted) return 'reconcile_commit';
    if (failed) return 'return_unknown';
    assert(found, 'The fixture confirms the same original Index after reconciliation');
    return 'adopt_committed_index';
  };
  store.commitIndex = async (_wire, _inventory, _evidence, original) => {
    assert.strictEqual(original, index);
    calls.commits++;
    throw primary;
  };
  store.confirmCommittedIndex = async () => {
    if (calls.commits === 0) return undefined;
    calls.lookups++;
    observeLookup();
    return {public_index_entry_cid: index.identity};
  };
  store.readPublicationContract = async (identity, name) => {
    const contracts = {public_index_entry: index, publication_request: f.request, publication_attempt: f.attempt};
    const original = contracts[name as keyof typeof contracts];
    assert.equal(identity, original.identity);
    return original;
  };
  store.validateCommittedEvidence = async (actual, original) => {
    assert.strictEqual(actual, index);
    assert.strictEqual(original, evidence);
    calls.validations++;
    return true;
  };
  return {index, calls, publish: () => publishEffectFreeRun(f.options)};
}

test('publication original commit lookup retains captured cleanup methods and receiver', async () => {
  let pending = true, retries = 0;
  let release!: () => void, entered!: () => void;
  const ready = new Promise<void>(resolve => {entered = resolve;});
  const gate = new Promise<void>(resolve => {release = resolve;});
  const cleanup = {
    status() {assert.strictEqual(this, cleanup); return {pending};},
    async retry() {assert.strictEqual(this, cleanup); retries++; entered(); await gate; pending = false;},
  };
  const primary = Object.assign(new Error('original'), {code: 'PublicationMetadataCommitOutcomeUnknown',
    outcome: 'unknown', cleanupPending: true, cleanupHandle: cleanup});
  const f = publicationCommitLookupFixture(primary, () => assert.equal(pending, false));
  const flight = f.publish();
  await Promise.race([ready, flight.then(() => assert.fail('Publication returned before original cleanup'))]);
  assert.equal(f.calls.lookups, 0);
  cleanup.status = cleanup.retry = () => assert.fail('replacement cleanup method');
  release();
  const published = await flight;
  assert.equal(published.state, 'succeeded');
  assert.strictEqual(published.index, f.index);
  assert.equal(retries, 1);
  assert.deepEqual(f.calls, {commits: 1, lookups: 1, validations: 1});
});

test('publication original commit lookup keeps unresolved storage failure and actual lookup errors', async () => {
  for (const mode of ['throw', 'pending', 'confirmed']) {
    let pending = true, retries = 0;
    const primary = Object.assign(new Error('original'), {code: 'PublicationMetadataCommitOutcomeUnknown',
      outcome: 'unknown', cleanupPending: true, cleanupHandle: {
        status: () => ({pending}), async retry() {
          retries++;
          if (mode === 'throw') throw new Error('original confirmation still unknown');
          if (mode === 'confirmed') pending = false;
        },
      }});
    const changed = new Error('actual selected commit differs');
    const f = publicationCommitLookupFixture(primary, () => {throw changed;});
    await assert.rejects(f.publish(), error => {
      assert(error instanceof RunPublicationError);
      assert.equal(error.code, 'RunPublicationUnknown');
      assert.strictEqual(error.primaryFailure, primary);
      assert.strictEqual(error.reconciliationFailure, mode === 'confirmed' ? changed : primary);
      assert.equal(error.cleanupHandle?.status().pending, true);
      return true;
    });
    assert.equal(retries, 1);
    assert.deepEqual(f.calls, {commits: 1, lookups: mode === 'confirmed' ? 1 : 0, validations: 0});
  }
});

test('publication original commit lookup leaves generic and legacy failures on the full lookup path', async () => {
  for (const properties of [{code: 'EIO', outcome: 'unknown'},
    {code: 'PublicationMetadataCommitOutcomeUnknown'}, {}]) {
    let cleanupReads = 0;
    const primary = Object.assign(new Error('original'), properties, {cleanupPending: true});
    Object.defineProperty(primary, 'cleanupHandle', {get() {cleanupReads++; return undefined;}});
    const f = publicationCommitLookupFixture(primary, () => assert.equal(cleanupReads, 0));
    const published = await f.publish();
    assert.equal(published.state, 'succeeded');
    assert.strictEqual(published.index, f.index);
    assert.equal(cleanupReads, 0);
    assert.deepEqual(f.calls, {commits: 1, lookups: 1, validations: 1});
  }
});

test('publication original commit caller confirms once before real reconciliation and validation', async () => {
  const f = publicationCommitCallerFixture(), {store, control, evidence} = f.options;
  const request = f.request, originalAttempt = f.attempt;
  const index = Object.freeze({...f.index, wire: JSON.stringify({...JSON.parse(f.index.wire),
    publication_request_cid: request.identity})});
  let commits = 0, retries = 0, pending = true, validations = 0;
  const cleanup = {
    status: () => ({pending}),
    async retry() {assert.strictEqual(this, cleanup); retries++; pending = false;},
  };
  const primary = Object.assign(new Error('original native Index uncertainty'), {
    code: 'PublicationMetadataCommitOutcomeUnknown', outcome: 'unknown',
    cleanupPending: true, cleanupHandle: cleanup,
  });
  control.issuePublicIndexEntry = () => index;
  control.publicationCommitFailureAction = (attempted, failed, found) => {
    if (!attempted) return 'reconcile_commit';
    assert.equal(failed, false); assert.equal(found, true); return 'adopt_committed_index';
  };
  store.commitIndex = async (_wire, _inventory, _evidence, original) => {
    assert.strictEqual(original, index); commits++; throw primary;
  };
  store.confirmCommittedIndex = async () => {
    if (!commits) return undefined;
    assert.equal(pending, false, 'lookup follows the SAME original storage confirmation');
    return {public_index_entry_cid: index.identity};
  };
  store.readPublicationContract = async (identity, name) => {
    const contracts = {public_index_entry: index, publication_request: request,
      publication_attempt: originalAttempt};
    const original = contracts[name as keyof typeof contracts];
    assert.equal(identity, original.identity); return original;
  };
  store.validateCommittedEvidence = async (actual, original) => {
    assert.strictEqual(actual, index); assert.strictEqual(original, evidence); validations++; return true;
  };
  const publication = await publishEffectFreeRun(f.options);
  assert.equal(publication.state, 'succeeded'); assert.strictEqual(publication.index, index);
  assert.equal(commits, 1); assert.equal(retries, 1); assert.equal(validations, 1);
  assert.deepEqual(f.events, ['retire']);
});

test('publication caller retains only its newly acknowledged original Index', async () => {
  const f = publicationCommitCallerFixture();
  const operation = publishEffectFreeRun(f.options);
  await f.committing;
  assert.deepEqual(f.events, ['commit']);assert.deepEqual(f.reads, []);
  f.acknowledge();
  const result = await operation;
  assert.strictEqual(result.index, f.index);
  assert.equal(result.state, 'succeeded');assert.equal(result.committed, true);
  assert.deepEqual(f.reads, [{identity: f.attempt.identity, name: 'publication_attempt'}],
    'successful own-Index ACK does not require another same-input Index reader');
  assert.deepEqual(f.events, ['commit', 'ack', 'retire']);
});

test('publication caller still reads an idempotent or different committed Index', async () => {
  for (const settings of [{committed: false}, {differentIndex: true}]) {
    const f = publicationCommitCallerFixture(settings);
    const operation = publishEffectFreeRun(f.options);await f.committing;f.acknowledge();
    const result = await operation;
    assert.strictEqual(result.index, f.selected);
    assert.deepEqual(f.reads, [{identity: f.selected.identity, name: 'public_index_entry'},
      {identity: f.attempt.identity, name: 'publication_attempt'}]);
  }
});

test('publication computation lifetime captures the original retirement and waits for terminal success', async () => {
  const f = publicationCommitCallerFixture();
  const {control, evidence} = f.options;
  let retired = 0;
  control.retireCapturedComputation = function (value) {
    assert.strictEqual(this, control);
    assert.strictEqual(value, evidence.capturedRun);
    retired++;
  };
  const pending = publishEffectFreeRun(f.options);
  await f.committing;
  assert.equal(retired, 0);
  control.retireCapturedComputation = () => assert.fail('replacement retirement used');
  f.acknowledge();
  assert.equal((await pending).state, 'succeeded');
  assert.equal(retired, 1);
});

test('publication computation lifetime retires on the original terminal failure and accepts legacy absence', async () => {
  for (const primary of [new Error('original terminal failure'), null]) {
    const f = publicationCommitCallerFixture();
    f.options.control.effectFreeChainValid = () => { throw primary; };
    let caught = false;
    try { await publishEffectFreeRun(f.options); }
    catch (error) { caught = true; assert.strictEqual(error, primary); }
    assert(caught);
    assert.deepEqual(f.events, ['retire']);
  }
  const f = publicationCommitCallerFixture();
  const control = {...f.options.control};
  delete control.retireCapturedComputation;
  const pending = publishEffectFreeRun({...f.options, control});
  await f.committing;
  f.acknowledge();
  assert.equal((await pending).state, 'succeeded');
  assert.deepEqual(f.events, ['commit', 'ack']);
});

async function unknownPublicationCleanupFixture(primary: Error,
  reconcile: () => Promise<void>, retire: () => void) {
  const f = publicationCommitCallerFixture(), {control, store, evidence} = f.options;
  let commits = 0;
  control.publicationCommitFailureAction = () => 'return_unknown';
  control.publicationUnknownRetryAction = (resolved, pending, available, attempted) => {
    if (!resolved) return 'reconcile';
    if (pending && available && !attempted) return 'retry_upstream_cleanup';
    return 'finished';
  };
  control.retireCapturedComputation = function (original) {
    assert.strictEqual(this, control);
    assert.strictEqual(original, evidence.capturedRun);
    retire();
  };
  store.commitIndex = async (_wire, _inventory, _evidence, index) => {
    assert.strictEqual(index, f.index);
    assert.equal(++commits, 1);
    throw primary;
  };
  store.confirmCommittedIndex = async () => {
    if (commits !== 0) await reconcile();
    return undefined;
  };
  let error: PublicationFailure | undefined;
  await assert.rejects(publishEffectFreeRun(f.options), (failure: unknown) => {
    assert(failure instanceof RunPublicationError);
    assert.equal(failure.code, 'RunPublicationUnknown');
    assert.strictEqual(failure.primaryFailure, primary);
    assert(failure.cleanupHandle);
    error = failure as PublicationFailure;
    return true;
  });
  assert(error);
  assert.equal(commits, 1);
  return error;
}

test('publication computation lifetime stays with failed or pending Unknown and retires after same-owner settlement', async () => {
  let pending = true, failed = true, retired = 0, reconciliations = 0;
  let finish!: () => void;
  let gate = Promise.resolve();
  const primary = Object.assign(new Error('original Unknown'), {cleanupPending: true,
    cleanupHandle: {status: () => ({pending}), async retry() {}}});
  const refusal = new Error('same original reconciliation refused');
  const error = await unknownPublicationCleanupFixture(primary, async () => {
    reconciliations++; await gate;
    if (failed) throw refusal;
  }, () => {retired++;});
  assert.equal(reconciliations, 0);
  assert.equal(error.cleanupHandle.status().pending, true); assert.equal(retired, 0);
  await assert.rejects(error.cleanupHandle.retry(), reason => reason === refusal);
  assert.equal(retired, 0);
  failed = false;
  gate = new Promise<void>(resolve => {finish = resolve;});
  const first = error.cleanupHandle.retry(), again = error.cleanupHandle.retry();
  finish();
  const observations = await Promise.all([first, again]);
  assert.strictEqual(first, again, 'same original reconciliation remains single-flight');
  assert.equal(reconciliations, 2); assert(observations.every(value => value.pending));
  assert.equal(retired, 0, 'finished retry is not proof that the upstream child settled');
  pending = false;
  assert.equal((await error.cleanupHandle.retry()).pending, false);
  assert.equal(retired, 1);
  await error.cleanupHandle.retry(); assert.equal(retired, 1);
});

test('publication computation lifetime preserves a terminal failure when managed retirement also fails', async () => {
  const primary = new Error('original publication refusal'), cleanup = new Error('original cancel refused');
  const f = publicationCommitCallerFixture();
  let attempts = 0;
  f.options.control.effectFreeChainValid = () => { throw primary; };
  f.options.control.retireCapturedComputation = () => { attempts++; throw cleanup; };
  await assert.rejects(publishEffectFreeRun(f.options), error => {
    const failure = error as PublicationFailure;
    return failure.code === 'RunPublicationRetirementFailed' &&
      failure.primaryFailure === primary && failure.cleanupError === cleanup;
  });
  assert.equal(attempts, 1, 'no blind cancellation retry on the terminal path');
});

test('publication computation lifetime retries only failed managed retirement after original Unknown resolution', async () => {
  const loops = publicationLifetimeLoops(), refused = new Error('original cancel refused');
  let attempts = 0, reconciliations = 0;
  const control = {publicationUnknownRetryAction: (resolved: boolean) => resolved ? 'finished' : 'reconcile'};
  const error = loops.uncertainFailure(new Error('original Unknown'), undefined, undefined, control,
    async () => {reconciliations++; return {outcome: 'uncommitted'};},
    () => {if (++attempts === 1) throw refused;});
  await assert.rejects(error.cleanupHandle.retry(), reason => reason === refused);
  assert.equal(error.cleanupHandle.status().pending, true);
  assert.equal((await error.cleanupHandle.retry()).pending, false);
  assert.equal(reconciliations, 1); assert.equal(attempts, 2);
  await error.cleanupHandle.retry(); assert.equal(attempts, 2);
});

test('publication computation lifetime transfers through the actual Unknown return and commit validation', async () => {
  const f = publicationCommitCallerFixture();
  const {control, store, evidence} = f.options;
  const index = Object.freeze({...f.index, wire: JSON.stringify({...JSON.parse(f.index.wire),
    publication_request_cid: f.request.identity})});
  const primary = new Error('original commit reply unavailable');
  let commits = 0, initialReads = 0, retired = 0, reads = 0, validations = 0, finalized = 0;
  control.issuePublicIndexEntry = () => index;
  control.publicationCommitFailureAction = () => 'return_unknown';
  control.publicationUnknownRetryAction = resolved => resolved ? 'finished' : 'reconcile';
  control.retireCapturedComputation = function (value) {
    assert.strictEqual(this, control);
    assert.strictEqual(value, evidence.capturedRun);
    retired++;
  };
  control.committedPublicationFinalizationAction = () => {
    assert.equal(retired, 0);
    finalized++;
    return 'finished';
  };
  store.commitIndex = async (_wire, _inventory, _evidence, original) => {
    assert.strictEqual(original, index);
    commits++;
    throw primary;
  };
  store.confirmCommittedIndex = async () => {
    assert.equal(retired, 0);
    if (commits === 0) { initialReads++; return undefined; }
    reads++;
    return {public_index_entry_cid: index.identity};
  };
  store.readPublicationContract = async (identity, name) => {
    const contracts = {public_index_entry: index, publication_request: f.request,
      publication_attempt: f.attempt};
    const original = contracts[name as keyof typeof contracts];
    assert.equal(identity, original.identity);
    return original;
  };
  store.validateCommittedEvidence = async (actual, original) => {
    assert.strictEqual(actual, index);
    assert.strictEqual(original, evidence);
    assert.equal(retired, 0);
    validations++;
    return true;
  };
  let failure: PublicationFailure | undefined;
  await assert.rejects(publishEffectFreeRun(f.options), error => {
    failure = error as PublicationFailure;
    return failure.code === 'RunPublicationUnknown' && failure.primaryFailure === primary;
  });
  assert(failure);
  assert.equal(commits, 1);
  assert.equal(initialReads, 1);
  assert.deepEqual({retired, reads, validations, finalized}, {retired: 0, reads: 0, validations: 0, finalized: 0});
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.equal(failure.publicationResult?.state, 'succeeded');
  assert.strictEqual(failure.publicationResult?.attempt, f.attempt);
  assert.deepEqual({retired, reads, validations, finalized}, {retired: 1, reads: 1, validations: 1, finalized: 1});
  assert.equal(commits, 1);
});

test('publication computation lifetime latches retry before synchronous original reconciliation reentry', async () => {
  const loops = publicationLifetimeLoops();
  let error: PublicationFailure, nested: ReturnType<PublicationFailure['cleanupHandle']['retry']> | undefined;
  let entered = false, reconciliations = 0, retired = 0;
  const control = {publicationUnknownRetryAction: (resolved: boolean) => resolved ? 'finished' : 'reconcile'};
  error = loops.uncertainFailure(new Error('original Unknown'), undefined, undefined, control, async () => {
    reconciliations++;
    if (!entered) {entered = true; nested = error.cleanupHandle.retry();}
    return Object.freeze({outcome: 'uncommitted'});
  }, () => {retired++;});
  const original = error.cleanupHandle.retry();
  assert.equal((await original).pending, false);
  assert.strictEqual(nested, original);
  assert.equal(reconciliations, 1); assert.equal(retired, 1);
});

test('publication computation lifetime retires capture cancelled before publication entry without replacing payload cleanup', async () => {
  const original = Object.freeze({name: 'contract', identity: 'fixture', wire: '{}'});
  const occurrence = {name: 'result', task: 1, definitionContract: original};
  const captured = Object.freeze({original: 'captured'});
  for (const retirementFailure of [undefined, new Error('original capture cancellation refused')]) {
    const controller = new AbortController(), reason = new Error('original stop after capture');
    let retired = 0, released = 0;
    const prepared = {
      status: () => ({pending: released === 0}),
      async release() {assert.equal(retired, 1); released++;},
    };
    const execution = {
      status: 'host-tasks-completed',
      resultInventory: [occurrence],
      publicationInventory: {occurrences: [occurrence]},
      async storePublicationResult() {
        return {occurrence: {...occurrence, definition: original}, prepared,
          publication: {artifact: original, derivation: original, ordering: original,
            durableBinding: original, snapshot: original}};
      },
    };
    const control = {
      issueResultManifest: () => original,
      issueEffectFreeRunReceipt: () => original,
      async issueEffectFreeCapturedRun() {controller.abort(reason); return captured;},
      retireCapturedComputation(value: unknown) {
        assert.strictEqual(this, control);
        assert.strictEqual(value, captured);
        retired++;
        if (retirementFailure !== undefined) throw retirementFailure;
      },
      publicationPreparedReleaseAction(index: number, count: number, checked: boolean, pending: boolean, attempted: boolean) {
        assert.equal(count, 1);
        if (index < 0) return 'finished';
        if (!checked) return 'inspect';
        return pending && !attempted ? 'release' : 'advance';
      },
      publicationCleanupOwnerAction() {assert.fail('released payload has no pending cleanup');},
    };
    await assert.rejects(publishCompletedEffectFreeRun({
      execution, store: {}, control, admission: original, runDefinition: original,
      invocation: original, observation: original, normalizationJournal: original,
      authoringContext: original, results: [{retention: original, evidenceContext: {}}],
      captureEvidence: {pendingSourceStateAdvances: [], modelEvidence: []},
      receiptEvidence: {bindings: [], sourceEvidence: [], modelEvidence: [], barrierAttemptReceiptCids: []},
      request: {}, attempt: {}, outputLimits: {}, contractLimits: {},
      now: () => assert.fail('cancelled capture entered publication'), signal: controller.signal,
    } as unknown as Parameters<typeof publishCompletedEffectFreeRun>[0]), error => {
      if (retirementFailure === undefined) return error === reason;
      const failure = error as PublicationFailure;
      return failure.code === 'CompletedRunCaptureRetirementFailed' &&
        failure.primaryFailure === reason && failure.cleanupError === retirementFailure;
    });
    assert.equal(retired, 1);
    assert.equal(released, 1);
  }
});

test('publication snapshots the original nominal holder inventory before asynchronous commit', async()=>{
 const {publishEffectFreeRun}=await import('./run-publication.mjs');
 const f=publicationCommitCallerFixture(), original=Object.freeze({}), replacement=Object.freeze({});
 const handles=[original];f.options.preparedHandles=handles;
 const commit=f.options.store.commitIndex;
 let selected;
 f.options.store.commitIndex=function(...args){selected=args[4];return Reflect.apply(commit,this,args);};
 const operation=publishEffectFreeRun(f.options);
 handles[0]=replacement;f.options.preparedHandles=[replacement];
 await f.committing;
 assert.deepEqual(selected,[original]);assert(Object.isFrozen(selected));
 f.acknowledge();await operation;
});
