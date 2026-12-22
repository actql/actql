import test from 'node:test';
import assert from 'node:assert/strict';
import {localStrategyContribution} from './strategy-bundle.mjs';
import {withLocalExecutionPauseHandler} from './retained-store.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {runInstalledStrategy} from '../host-common/strategy.mjs';
import {createExecutionSiteControlFixture} from '../host-common/execution-site-control.fixture.mjs';
import {claimInferIoNotification, createInferIoNotification} from '../host-node/infer-io-notification.mjs';
import type {ExecutionSiteHostCleanup} from '../host-common/execution-sites.mjs';
import type {SynchronousResultCheck} from '../host-common/runtime-result.mjs';
import type {ManagedFailure} from '../host-common/managed-failure.mjs';

type LocalBindings = Parameters<typeof localStrategyContribution>[0];
type PauseHandler = Parameters<typeof withLocalExecutionPauseHandler>[1];
type PreparedResult = Awaited<ReturnType<ReturnType<typeof localStrategyContribution>['runPrepared']>>;
type Paused = Extract<PreparedResult, {checkpoint: object}> & Pick<ManagedFailure, 'cleanupHandle'>;
const runtimePath = '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
const runtime = await import(runtimePath) as LocalBindings & {
  strategyHostOpenCleanup(): ExecutionSiteHostCleanup;
};

const ok = (value?: unknown) => ({$tag: 1, _0: value});
const pause = (waiting: boolean, settlement?: number) => ({complete: false, waiting, settlement, progress: 0n, work: 0n});
const tick = () => new Promise<void>(resolve => setTimeout(resolve, 0));
function fixture(first: unknown, handler?: PauseHandler, observeStopped?: () => boolean) {
  const setup = {}, registration = {}, task = {index: 1};
  let advances = 0, completed = 0, stopped = false, cancelled = false;
  let reclaim = true, closed = 0;
  const operations = {
    advance() {
      advances++;
      if (cancelled) { stopped = true; return {$tag: 0, _0: new Error('Stopped')}; }
      return ok(advances === 1 ? first : {complete: true, progress: 1n, work: 1n});
    },
    request_cancel() { cancelled = true; return true; },
    execution_stopped: () => observeStopped === undefined ? stopped : observeStopped(),
    settle: () => ok(),
    complete() { completed++; stopped = true; return ok(); },
    close() { closed++; },
    cleanup_refresh: () => stopped && reclaim,
    guard_usage: () => [],
  };
  const entry = localStrategyContribution({...runtime,
    strategyModule_local_Registration: () => registration,
    strategyHostRegistrationSelectionKey: () => 'local-pause',
    strategyHostTask: () => 1,
    strategyHostNextTask: () => -1,
    strategyHostManagedProducers: () => [],
    strategyModule_local_Dispatch: () => ok({...operations, input_at: () => undefined}),
    strategyModule_local_ManagedStart: () => ok({...operations, inputs: []}),
  }, setup, checked as SynchronousResultCheck, handler === undefined ? undefined
    : withLocalExecutionPauseHandler(undefined, handler));
  return {entry, setup, registration, task,
    prepared: {task: 1, inputs: [], configuration: {}},
    advances: () => advances, completed: () => completed,
    stopped: () => stopped, closed: () => closed,
    reclaim: (value: boolean) => { reclaim = value; }};
}

test('Local waits for authority and Store custody without polling or replay', async () => {
  for (const waiting of [true, false]) {
    let resume!: () => void;
    const ready = new Promise<void>(resolve => { resume = resolve; });
    const f = fixture(pause(waiting, waiting ? undefined : 2), async observation => {
      assert.equal(observation.status, waiting ? 'waiting' : 'settling');
      assert.equal(observation.slot, waiting ? undefined : 2);
      assert.equal(observation.task, 1);
      await ready;
      return {action: 'resume'};
    });
    const running = f.entry.run(f.task);
    await tick();
    await tick();
    assert.equal(f.advances(), 1);
    assert.equal(f.completed(), 0);
    resume();
    await running;
    assert.equal(f.advances(), 2);
    assert.equal(f.completed(), 1);
  }
});

test('Local waits for the original physical notification without another advance', async () => {
  const notification = createInferIoNotification();
  const wake = claimInferIoNotification(notification);
  const f = fixture({...pause(false), await_io: true}, async observation => {
    assert.equal(observation.status, 'await_io');
    assert.equal(observation.task, 1);
    assert.equal(observation.slot, undefined);
    const ticket = wake.arm();
    try { await ticket.promise; }
    finally { ticket.dispose(); }
    return {action: 'resume'};
  });
  const running = f.entry.run(f.task);
  await tick();
  await tick();
  assert.equal(f.advances(), 1);
  assert.equal(f.completed(), 0);
  assert.equal(notification.notify(), true);
  await running;
  assert.equal(f.advances(), 2);
  assert.equal(f.completed(), 1);
  wake.close();
});

test('Local cannot convert a physical I/O pause to a checkpoint', async () => {
  const f = fixture({...pause(false), await_io: true},
    () => ({action: 'waiting_checkpoint', checkpoint: {persisted: true}}));
  await assert.rejects(f.entry.run(f.task), {message: 'InvalidLocalExecutionPauseDecision'});
  assert.equal(f.completed(), 0);
  assert.equal(f.stopped(), true);
});

test('abort at the physical I/O pause stops the same execution without completing it', async () => {
  const controller = new AbortController();
  const notification = createInferIoNotification();
  const wake = claimInferIoNotification(notification);
  controller.signal.addEventListener('abort', notification.notify, {once: true});
  const f = fixture({...pause(false), await_io: true}, async observation => {
    assert.equal(observation.status, 'await_io');
    const ticket = wake.arm();
    try { await ticket.promise; }
    finally { ticket.dispose(); }
    return {action: 'resume'};
  });
  const running = f.entry.run(f.task, controller.signal);
  await tick();
  assert.equal(f.advances(), 1);
  controller.abort();
  await assert.rejects(running, {name: 'AbortError'});
  assert.equal(f.completed(), 0);
  assert.equal(f.stopped(), true);
  wake.close();
});

test('Local checkpoint pause skips success and keeps the original cleanup owner', async () => {
  const checkpoint = Object.freeze({persisted: true});
  const f = fixture(pause(true), () => ({action: 'waiting_checkpoint', checkpoint}));
  f.reclaim(false);
  const result = await f.entry.runPrepared(f.prepared) as Paused;
  assert.equal(result.status, 'waiting_checkpoint');
  assert.equal(result.checkpoint, checkpoint);
  assert.equal(f.completed(), 0);
  assert.equal(f.stopped(), true);
  assert.equal(f.advances(), 2, 'one pause plus one physical stop observation');
  assert.equal(result.cleanupPending, true);
  assert.equal(result.cleanupHandle.status().pending, true);
  f.reclaim(true);
  await result.cleanupHandle.retry();
  assert.equal(result.cleanupHandle.status().pending, false);
  assert.equal(f.advances(), 2, 'cleanup never resumes Compute');
});

test('strategy returns durable Waiting and prevents every later task and publication', async () => {
  const checkpoint = Object.freeze({persisted: true});
  const f = fixture(pause(true), () => ({action: 'waiting_checkpoint', checkpoint}));
  f.reclaim(false);
  let stops = 0, dispatches = 0;
  const core = {
    siteControl: {...createExecutionSiteControlFixture(), openHostCleanup: runtime.strategyHostOpenCleanup},
    count: () => 3,
    next: () => { dispatches++; return f.task; },
    task: () => 1, taskCapacity: () => [0n, 0n],
    registration: () => f.registration,
    completed: () => false, finished: () => false,
    stop() { stops++; }, closeOutputs() {}, output: () => undefined,
    usage: () => ({}), explain: () => ({}),
  };
  const result = await runInstalledStrategy({setup: f.setup, runtime: {core, contributions: [f.entry]}});
  assert.equal(result.status, 'host-tasks-waiting');
  assert.equal(result.checkpoint, checkpoint);
  assert.equal(result.failure, undefined);
  assert.deepEqual(result.completed, []);
  assert.equal(dispatches, 1);
  assert.equal(stops, 1);
  assert.equal(result.cleanupPending(), true);
  await result.close();
  f.reclaim(true);
  assert.equal(await result.cleanup(), true);
  assert.equal(result.cleanupPending(), false);
  assert.equal(f.completed(), 0);
  await assert.rejects(result.publishEffectFreeRun({}, {}), /ReleasedStrategy/);
});

test('abort during settlement keeps Store ownership until its awaited callback settles', async () => {
  let release!: () => void;
  const pending = new Promise<void>(resolve => { release = resolve; });
  const controller = new AbortController();
  const f = fixture(pause(false, 0), async () => { await pending; return {action: 'resume'}; });
  let returned = false;
  const running = f.entry.run(f.task, controller.signal).finally(() => { returned = true; });
  await tick();
  controller.abort();
  await tick();
  assert.equal(returned, false);
  assert.equal(f.stopped(), true);
  assert.equal(f.completed(), 0);
  release();
  await assert.rejects(running, {name: 'AbortError'});
  assert.equal(f.completed(), 0);
});

test('ordinary zero-work Continue remains invalid and explicit pause requires a handler', async () => {
  for (const [observation, expected] of [
    [{complete: false, progress: 0n, work: 0n}, /InvalidLocalManagedAdvance/],
    [pause(true), /MissingLocalExecutionPauseHandler/],
  ] as const) {
    const f = fixture(observation);
    await assert.rejects(f.entry.run(f.task), expected);
    assert.equal(f.completed(), 0);
    assert.equal(f.stopped(), true);
  }
});

test('a failed stop observation preserves the primary error and original cleanup custody', async () => {
  for (const prepared of [false, true]) {
    const secondary = new Error('Stop observation unavailable');
    const f = fixture(pause(true), undefined, () => { throw secondary; });
    f.reclaim(false);
    let failure!: ManagedFailure;
    await assert.rejects(prepared ? f.entry.runPrepared(f.prepared) : f.entry.run(f.task), error => {
      failure = error as ManagedFailure;
      assert.notStrictEqual(error, secondary);
      assert.equal((failure.primaryFailure as Error | undefined)?.message ?? failure.message, 'MissingLocalExecutionPauseHandler');
      assert.equal(failure.cleanupPending, true);
      assert.equal(failure.cleanupHandle.status().pending, true);
      return true;
    });
    assert.equal(f.completed(), 0);
    assert.equal(f.stopped(), true);
    const advances = f.advances();
    f.reclaim(true);
    await failure.cleanupHandle.retry();
    assert.equal(failure.cleanupHandle.status().pending, false);
    assert.equal(f.advances(), advances, 'Cleanup never resumes Compute');
    assert.equal(f.completed(), 0);
  }
});
