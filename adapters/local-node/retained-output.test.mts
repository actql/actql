import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdir, mkdtemp, readdir} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
import {localStrategyContribution} from './strategy-bundle.mjs';
import {installLocalRetainedStore} from './retained-store.mjs';
import type {LeasedOutputBody, LocalStoreLease} from './retained-store.mjs';
import {checked, type SynchronousResultCheck} from '../host-common/runtime-result.mjs';
import type {ManagedFailure} from '../host-common/managed-failure.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {runInstalledStrategy} from '../host-common/strategy.mjs';
import {createInProcessExecutionSite, executionSiteStatus,
  prepareExecutionSitePolicy} from '../host-common/execution-sites.mjs';
import {createLocalRetainedStore} from '../store-local/files.mjs';
import * as portableRuntime from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';


type LocalBindings = Parameters<typeof localStrategyContribution>[0];
type CompletedRun = Extract<Awaited<ReturnType<ReturnType<typeof localStrategyContribution>['run']>>, {close: unknown}>;
type CheckedFailure = ManagedFailure & {primaryFailure?: Error};
type FixtureOptions = {
  seal?: () => Promise<unknown>; cleanup?: () => Promise<unknown>; steps?: number;
  lease?: LocalStoreLease | Promise<LocalStoreLease>; requireDisposedRefresh?: boolean; exportSteps?: number;
  onExportAdvance?: () => unknown; preparationSteps?: number;
  onExportPrepare?: () => unknown; preparationPoll?: unknown;
};
const ok = <Value,>(value?: Value) => ({$tag: 1, _0: value});
function fixture({seal = async () => {}, cleanup = async () => {}, steps = 1,
  lease, requireDisposedRefresh = false, exportSteps = 0, onExportAdvance,
  preparationSteps = 0, onExportPrepare, preparationPoll}: FixtureOptions = {}) {
  const events: (string | [string, unknown])[] = [], material = {}, input = {};
  let releaseCheck!: () => boolean, closed = false, clean = false, bound = false, allocated = false, index = 0;
  let advanced = 0, stopRequested = false, stopped = false, disposed = false;
  const configuration = installLocalRetainedStore((key, bytes, frame) => {
    assert.equal(key, 'task-2'); assert.equal(bytes, 100); assert.equal(frame, 64);
    assert.equal(typeof releaseCheck, 'function');
    events.push('lease'); allocated = true;
    if (lease) return lease;
    return {
      status: () => ({reservedBytes: clean ? 0 : 100, cleanupPending: closed && !clean}),
      reserve: value => {
        assert.equal(value, 100);
        return {
          start: async () => {events.push('start');},
          append: async text => {events.push(['append', text]);},
          seal: async identity => {
            events.push(['seal', identity]); await seal();
            // The in-memory seal double supplies the exercised custody methods.
            // The real Store control below observes retained body identity.
            return {available: () => !closed, close() {closed = true;}, consume: async () => {}} as unknown as LeasedOutputBody;
          },
        };
      },
      close() {closed = true; events.push('store-close');},
      async cleanup() {events.push('cleanup'); await cleanup(); clean = true;},
    };
  });
  const output = {
    key: 'task-2', limits: {wire: {max_bytes: 100}, max_batch_bytes: 64},
    install: (check: () => boolean) => {events.push('install'); releaseCheck = check; return ok();},
    begin: () => {events.push('begin'); return ok();},
    prepare: () => {
      events.push('export-prepare');
      onExportPrepare?.();
      return ok(preparationPoll ?? (preparationSteps-- > 0
        ? {_0: false, _1: 1} : {_0: true, _1: 0}));
    },
    next: () => ok(index++ === 0 ? '[{"n":1}' : undefined),
    advance: () => {
      events.push('export-advance');
      onExportAdvance?.();
      if (exportSteps-- > 0) return ok({batch: undefined, complete: false, steps: 1});
      return ok(index++ === 0
        ? {batch: '[{"n":1}', complete: false, steps: 1}
        : {batch: undefined, complete: true, steps: 0});
    },
    finish: () => ok({cid: `sha256:${createHash('sha256').update('[{"n":1}]').digest('hex')}`,
      bytes: 9, rows: 1, tail: ']',
      bind: (available: () => boolean) => {
        assert.equal(available(), true); events.push('bind'); bound = true;
        return ok({material, readable: (read: unknown) => read === input});
      },
    }),
    refresh: () => {
      if (requireDisposedRefresh) assert.equal(disposed, true,
        'common cleanup refresh requires the execution owner to be closed');
      events.push('refresh'); return ok(releaseCheck());
    },
  };
  const operations = {
    inputs: [], input_at: () => undefined, output,
    // Bounded computation: `steps` advances, each yielding to the Host.
    advance: (quantum: number) => {
      if (stopRequested) {
        stopped = true; events.push('stopped');
        return {$tag: 0, _0: new Error('Stopped')};
      }
      events.push('advance');
      advanced++;
      return ok({complete: advanced >= steps, progress: 1n, work: BigInt(Math.min(quantum, 1))});
    },
    request_cancel: () => {events.push('request-cancel'); stopRequested = true; return true;},
    execution_stopped: () => stopped,
    settle: () => {events.push('settle'); return ok();},
    complete: () => {assert(bound); events.push('complete'); return ok();},
    guard_usage: () => [0, 0, 0],
    close: () => {
      if (!disposed) events.push('task-close');
      disposed = true;
    },
    cleanup_refresh: () => true,
  };
  const moon = {...portableRuntime,
    strategyModule_local_Registration: () => ({}),
    strategyHostRegistrationSelectionKey: () => 'local-test',
    strategyModule_local_NextCarrierPath: () => false,
    // This fixture exercises the materializing writer and its physical ACKs,
    // without installing the separate managed snapshot entry.
    strategyModule_local_ManagedStartRetained: undefined,
    strategyHostNextTask: () => 2,
    strategyHostTask: (value: unknown) => value,
    strategyHostManagedProducers: () => [],
    strategyHostManagedInputCount: () => 0,
    strategyModule_local_Dispatch: () => {events.push('reserved'); return ok(operations);}};
  const entry = localStrategyContribution(moon as unknown as LocalBindings, {}, checked as SynchronousResultCheck, configuration);
  return {entry, events, configuration, allocated: () => allocated, released: () => releaseCheck?.()};
}

test('successful retained output closes its execution before cleanup refresh', async () => {
  const f = fixture({requireDisposedRefresh: true});
  const result = await f.entry.run({}) as CompletedRun;
  await result.close();
  assert(f.events.indexOf('task-close') < f.events.indexOf('refresh'));
  assert.equal(f.events.filter(event => event === 'advance').length, 1);
  assert.equal(f.events.filter(event => event === 'task-close').length, 1);
  assert.equal(f.released(), true);
});

test('Local output yields a pending row to cancellation without append or publication', async () => {
  const controller = new AbortController();
  let scheduled = false;
  const f = fixture({exportSteps: 100, onExportAdvance() {
    if (!scheduled) {
      scheduled = true;
      setTimeout(() => controller.abort(new Error('ExportCancelled')), 0);
    }
  }});
  let failure!: CheckedFailure;
  await assert.rejects(f.entry.run({}, controller.signal), error => {
    failure = error as CheckedFailure;
    return (error as Error).message === 'ExportCancelled' || ((error as Error).cause as Error | undefined)?.message === 'ExportCancelled';
  });
  assert.equal(f.events.filter(event => event === 'export-advance').length, 1);
  assert.equal(f.events.filter(event => Array.isArray(event) && event[0] === 'append').length, 0);
  assert.equal(f.events.includes('bind'), false);
  assert.equal(f.events.includes('complete'), false);
  assert.equal(f.events.includes('stopped'), true);
  assert.equal(f.events.includes('task-close'), true);
  assert.equal(f.released(), false,
    'the retained holding remains until physical Store cleanup is confirmed');
  assert.equal(failure.cleanupPending, true);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.equal(f.events.filter(event => event === 'task-close').length, 1);
  assert.equal(f.released(), true);
  assert.equal(f.events.filter(event => event === 'advance').length, 1);
});

test('Local output cancels during metadata preparation before Store acquisition', async () => {
  const controller = new AbortController();
  const reason = new Error('PreparationCancelled');
  const f = fixture({preparationSteps: 100,
    onExportPrepare() { setTimeout(() => controller.abort(reason), 0); }});
  await assert.rejects(f.entry.run({}, controller.signal), error =>
    error === reason || (error as CheckedFailure).primaryFailure === reason);
  assert.equal(f.events.filter(event => event === 'export-prepare').length, 1);
  assert.equal(f.events.includes('lease'), false);
  assert.equal(f.events.includes('export-advance'), false);
  assert.equal(f.events.includes('complete'), false);
  assert.equal(f.events.includes('stopped'), true);
  assert.equal(f.events.filter(event => event === 'task-close').length, 1);
  assert.equal(f.released(), true);
});

test('Local output rejects malformed preparation progress before Store acquisition', async () => {
  for (const preparationPoll of [[true, 0], {}, {_0: 1, _1: 1},
    {_0: false, _1: 0}, {_0: false, _1: 65}, {_0: true, _1: -1},
    {_0: false, _1: 0.5}]) {
    const f = fixture({preparationPoll});
    await assert.rejects(f.entry.run({}), error =>
      (error as Error).message === 'InvalidLocalOutputPreparation' ||
      (error as CheckedFailure).primaryFailure?.message === 'InvalidLocalOutputPreparation');
    assert.equal(f.events.includes('lease'), false);
    assert.equal(f.events.includes('export-advance'), false);
    assert.equal(f.events.includes('complete'), false);
    assert.equal(f.events.includes('stopped'), true);
    assert.equal(f.events.filter(event => event === 'task-close').length, 1);
    assert.equal(f.released(), true);
  }
});

test('Local output seals exact content before completion and retains cleanup until physical confirmation', async () => {
  let allowCleanup = false;
  const f = fixture({cleanup: async () => {if (!allowCleanup) throw Error('busy');}});
  assert.equal(f.allocated(), false);
  const result = await f.entry.run({}) as CompletedRun;
  assert.equal((result.diagnostic as typeof result.diagnostic & {outputRepresentation: string}).outputRepresentation, 'retained-file');
  assert(f.events.indexOf('bind') < f.events.indexOf('complete'));
  assert(f.events.indexOf('install') < f.events.indexOf('lease'));
  let failure!: CheckedFailure;
  await assert.rejects(result.close(), error => {failure = error as CheckedFailure; return true;});
  assert.equal(failure.cleanupPending, true,
    'Site holding release must recognize the retained cleanup authority');
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.equal(f.released(), false);
  allowCleanup = true;
  await failure.cleanupHandle.retry();
  assert.equal(f.released(), true);
  assert.equal(failure.cleanupHandle.status().pending, false);
});

test('physical Local output recovery releases Site holdings and permits full capacity reuse', async () => {
  const parent = fileURLToPath(new URL('../../_build/cleanup-regressions/', import.meta.url));
  await mkdir(parent, {recursive: true});
  const directory = await mkdtemp(join(parent, 'local-output-'));
  const site = createInProcessExecutionSite({key: 'local-output-reuse',
    generation: 1, runtimeRevision: 'test/1', maxRetainedBytes: 100n,
    maxExecutionBytes: 0n});
  for (const failCleanup of ['before', 'after', 'before-frozen', 'after-frozen', undefined]) {
    const before = failCleanup?.startsWith('before') ?? false;
    const frozen = failCleanup?.endsWith('frozen') ?? false;
    const store = await createLocalRetainedStore({parentDirectory: directory,
      capacityBytes: 100, maxFrameBytes: 64, maxEntries: 1});
    let injected: string | false | undefined = failCleanup, retries = 0;
    const lease = {
      status: store.status, reserve: store.reserve, close: store.close,
      async cleanup() {
        retries++;
        if (injected && before) {
          injected = false;
          const error = new Error('LocalCleanupInjected');
          throw frozen ? Object.freeze(error) : error;
        }
        const result = await store.cleanup();
        if (injected && !before) {
          injected = false;
          const error = new Error('LocalCleanupInjected');
          throw frozen ? Object.freeze(error) : error;
        }
        return result;
      },
    };
    const f = fixture({lease});
    const core = {
      siteControl: runtimeCore(portableRuntime).siteControl,
      count: () => 2, next: () => ({index: 1}), task: (task: {index: number}) => task.index,
      registration: () => f.entry.registration, taskCapacity: () => [100n, 0n],
      completed: () => f.events.includes('complete'),
      finished: () => f.events.includes('complete'),
      stop() {}, closeOutputs() {}, output: () => undefined,
      usage: () => ({}), explain: () => ({}),
    };
    const report = await runInstalledStrategy({
      setup: {},
      runtime: {
        core,
        contributions: [f.entry],
        sitePolicy: prepareExecutionSitePolicy({sites: [site]}),
      },
    });
    assert.equal(report.status, 'host-tasks-completed', (report.failure as Error | undefined)?.stack);
    assert.equal(executionSiteStatus(site).holdings, 1);
    assert.equal(executionSiteStatus(site).heldBytes, 100n);
    if (failCleanup) {
      await assert.rejects(report.close!() as Promise<void>, error => {
        const primary = before ? (error as CheckedFailure).primaryFailure : (error as CheckedFailure).primaryFailure ?? (error as Error);
        assert.equal(primary?.message, 'LocalCleanupInjected');
        if (before) {
          assert.equal((error as CheckedFailure).cleanupHandle.status().pending, true);
          assert.equal(typeof (error as CheckedFailure).cleanupHandle.retry, 'function');
        }
        return true;
      });
      const physicallyPending = before;
      assert.equal(report.cleanupPending(), physicallyPending);
      assert.equal(executionSiteStatus(site).holdings, physicallyPending ? 1 : 0);
      assert.equal(executionSiteStatus(site).heldBytes, physicallyPending ? 100n : 0n);
      assert.equal(store.status().reservedBytes, physicallyPending ? 9 : 0);
    } else await report.close();
    assert.equal(await report.cleanup(), true);
    assert.equal(report.cleanupPending(), false);
    assert.equal(executionSiteStatus(site).holdings, 0);
    assert.equal(executionSiteStatus(site).heldBytes, 0n);
    assert.equal(store.status().reservedBytes, 0);
    assert.deepEqual(await readdir(directory), []);
    assert.equal(f.events.filter(event => event === 'advance').length, 1);
    assert.equal(f.events.filter(event => event === 'task-close').length, 1);
    assert.equal(retries, before ? 2 : 1);
  }
});

test('retained Store without its snapshot entry excludes managed offers', async () => {
  const f = fixture();
  assert.equal(await f.entry.prepareNext(new Map()), undefined);
  assert.equal(f.allocated(), false);
});

test('cancel during Local storage seal waits for the started work and never publishes', async () => {
  let release!: () => void, entered!: () => void;
  const arrived = new Promise<void>(resolve => {entered = resolve;});
  const gate = new Promise<void>(resolve => {release = resolve;});
  const f = fixture({seal: async () => {entered(); await gate;}});
  const controller = new AbortController();
  const work = f.entry.run({}, controller.signal);
  await arrived;
  controller.abort();
  assert.equal(f.events.includes('task-close'), false);
  release();
  let failure!: CheckedFailure;
  await assert.rejects(work, error => {failure = error as CheckedFailure; return (error as Error).name === 'AbortError';});
  assert.equal(f.events.includes('complete'), false);
  assert.equal(f.events.includes('bind'), false);
  assert.equal(f.released(), false);
  assert.equal(f.events.includes('settle'), false);
  await failure.cleanupHandle.retry();
  assert.equal(f.released(), true);
  assert.equal(f.events.includes('settle'), true);
});

test('cancel during asynchronous Store acquisition never reserves or publishes',
  async () => {
    let resolveLease!: (lease: LocalStoreLease) => void;
    const lease = new Promise<LocalStoreLease>(resolve => { resolveLease = resolve; });
    const controller = new AbortController();
    let closed = false, cleaned = false, reserves = 0;
    const store = {
      status: () => ({reservedBytes: cleaned ? 0 : 100,
        cleanupPending: closed && !cleaned}),
      reserve() { reserves++; throw new Error('UnexpectedStoreReservation'); },
      close() { closed = true; },
      async cleanup() { cleaned = true; },
    };
    const f = fixture({lease});
    const work = f.entry.run({}, controller.signal);
    await new Promise(resolve => setImmediate(resolve));
    assert.ok(f.events.includes('lease'));
    controller.abort();
    resolveLease(store);
    let failure!: CheckedFailure;
    await assert.rejects(work, error => {
      failure = error as CheckedFailure;
      return (error as Error).name === 'AbortError';
    });
    assert.equal(reserves, 0);
    assert.equal(f.events.includes('complete'), false);
    await failure.cleanupHandle.retry();
    assert.equal(cleaned, true);
    assert.equal(f.released(), true);
  });

test('reasonless Store rejection remains failed and copied Local wiring is not accepted', async () => {
  const f = fixture({seal: () => Promise.reject()});
  let failure!: CheckedFailure;
  await assert.rejects(f.entry.run({}), error => {failure = error as CheckedFailure; return true;});
  assert.equal(f.events.includes('complete'), false);
  assert.equal(failure.cleanupHandle.status().pending, true);
  await failure.cleanupHandle.retry();
  assert.equal(failure.cleanupHandle.status().pending, false);
  assert.throws(() => localStrategyContribution({} as LocalBindings, {}, checked as SynchronousResultCheck, {...f.configuration}), /InvalidLocalStoreConfiguration/);
});

test('abort between bounded Local advances stops computation before any Store write', async () => {
  const controller = new AbortController();
  const f = fixture({steps: 1000});
  const work = f.entry.run({}, controller.signal);
  // The computation yields to the event loop between quanta.
  while (f.events.filter(event => event === 'advance').length < 3) {
    await new Promise(resolve => setTimeout(resolve, 0));
  }
  controller.abort();
  let failure!: CheckedFailure;
  await assert.rejects(work, error => {failure = error as CheckedFailure; return (error as Error).name === 'AbortError';});
  assert(f.events.filter(event => event === 'advance').length < 1000);
  assert(f.events.indexOf('request-cancel') > 0);
  // One final advance reports the actual stop before settlement.
  assert(f.events.indexOf('stopped') > f.events.indexOf('request-cancel'));
  assert.equal(f.allocated(), false);
  assert.equal(f.events.includes('lease'), false);
  assert.equal(f.events.includes('complete'), false);
  await failure.cleanupHandle?.retry();
});
