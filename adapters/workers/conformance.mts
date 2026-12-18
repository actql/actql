// Test-only preparation and observations. Product Host does not import fixtures.
import {instantiate} from '../../_build/workers/modules/fixture.mjs';
import {checked, type SynchronousResultCheck} from '../host-common/runtime-result.mjs';
import {bindLocalJsHost} from '../host-common/local-js-host.mjs';
import {runAsyncCase} from './async-conformance.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {withScopedStrategy, type ScopedStrategyConsumer, type ScopedStrategyFailure} from '../host-common/scoped-strategy.mjs';
import {installStrategyContributions} from '../connectors-workers/strategy.generated.mjs';

const installFixtureContributions: Parameters<typeof bindLocalJsHost<ReturnType<typeof instantiate>>>[1] =
  (moon, setup, check, context) => installStrategyContributions(moon, setup, check as SynchronousResultCheck, context);

// Exercise actual Local admission with cancellation at Host await boundaries.
export async function cancellationCase(waiting = false) {
  const moon = instantiate({hashSeed: 0});
  const scenario = checked(moon.prepareWorkersScenario(['{"id":3}'],false,100,'id > 2'));
  const setup = moon.workersScenarioHost(scenario), host = bindLocalJsHost(moon, installFixtureContributions);
  const abort = new AbortController();
  const before = host.usage(setup);
  let consumed = 0, prepared = 0, finished = 0, resume: (() => void) | undefined;
  const consume = () => { consumed++; };
  let pending: Promise<void>;
  if (waiting) {
    const wait = new Promise<void>(resolve => { resume = resolve; });
    const entered = Promise.withResolvers<void>();
    const entries = installStrategyContributions(moon,setup,checked as SynchronousResultCheck,{});
    const first: Parameters<typeof withScopedStrategy>[2][number] = entries[0];
    pending = withScopedStrategy(setup,runtimeCore(moon),[
      {...first, beforeNext: async () => { prepared++; entered.resolve(); await wait; },
        finish: async () => { finished++; await first.finish?.(); }},
      {registration:{}, beforeNext: () => { prepared++; },
        run: () => { throw new Error('Unexpected dispatch'); }, finish: () => { finished++; }},
    ],consume,abort.signal);
    await Promise.race([entered.promise, pending.catch(() => undefined)]);
  } else pending = host.withCapturedStrategy(setup,consume,abort.signal);
  abort.abort('cancel before dispatch');
  resume?.();
  let failed = false, cleanupPending = false;
  try { await pending; } catch (error) {
    failed = true;
    cleanupPending = !!(error as ScopedStrategyFailure).cleanupHandle?.status().pending;
  } finally { moon.closeWorkersScenario(scenario); }
  return {before,after:host.usage(setup),consumed,prepared,finished,failed,cleanupPending};
}

type CaseInput = Readonly<{rows: readonly unknown[]; nullable?: boolean; maxRows?: number;
  cancel?: boolean; hashSeed?: number; consumeFailure?: boolean; computeFilter?: string}>;
type Report = Parameters<ScopedStrategyConsumer<unknown>>[0];
type WorkerFailure = ScopedStrategyFailure & {errors?: {cause?: {code?: string; cause?: unknown}}[]};
export async function runCase({rows, nullable = false, maxRows = 100, cancel = false, hashSeed = 0, consumeFailure = false, computeFilter = 'id > 2'}: CaseInput) {
  const fixture = instantiate({hashSeed});
  const host = bindLocalJsHost(fixture, installFixtureContributions);
  const scenario = checked(fixture.prepareWorkersScenario(rows.map(row => JSON.stringify(row)), nullable, maxRows, computeFilter));
  const setup = fixture.workersScenarioHost(scenario);
  const abort = new AbortController();
  if (cancel) abort.abort(new Error('test cancellation'));
  let saved: Report | undefined, outcome, beforeCloseUsage;
  try {
    const result = await host.withCapturedStrategy(setup, async report => {
      saved = report;
      await Promise.resolve();
      if (consumeFailure) return Promise.reject();
      const outputs = [1, 2, 3].map(task => {
        const output = report.output(task);
        if (!output) throw new Error('Missing checked output');
        return {task, rows:fixture.workersOutputRows(output), cid:fixture.workersOutputIdentity(output)};
      });
      return {
        outputs,
        usage: report.usage(),
        explanation: report.explain(),
        executionSites: report.completed.map(item => item.executionSite),
      };
    }, abort.signal);
    let released = false;
    try { saved!.output(1); } catch (error) { released = (error as {code?: string}).code === 'ReleasedStrategy'; }
    outcome = {status:'completed' as const, ...result, released};
  } catch (failure) {
    const error = failure as WorkerFailure;
    let released = !saved;
    if (saved) {
      try { saved.output(1); } catch (failure) { released = (failure as {code?: string}).code === 'ReleasedStrategy'; }
    }
    const runtimeFailure = error.errors?.[0]?.cause;
    const diagnostic = runtimeFailure?.code === 'MoonBitHostFailure'
      ? fixture.workersFailureText(runtimeFailure.cause) : null;
    outcome = {status:'failed' as const, diagnostic, arithmetic:fixture.workersArithmeticFailure(scenario), cleanupPending:!!error.cleanupHandle?.status().pending,
      released};
  } finally {
    try { beforeCloseUsage = host.usage(setup); }
    finally { fixture.closeWorkersScenario(scenario); }
  }
  return {...outcome, beforeCloseUsage, finalUsage:host.usage(setup)};
}

type TestInput = CaseInput & Readonly<{action?: string; waiting?: boolean; mode?: string}>;
type TestBatch = TestInput[] & Readonly<{action?: never; waiting?: never}>;

export default {
  async fetch(request: Request) {
    const path = new URL(request.url).pathname;
    if (path === '/core/resource-aliases') {
      const {environment, environmentCid, sourceRef, viewCid, catalogCid} = await request.json() as {
        environment: string; environmentCid: string; sourceRef: string; viewCid: string; catalogCid: string;
      };
      const fixture = instantiate({hashSeed: 0});
      return Response.json(fixture.workersCheckResourceAliases(environment, environmentCid, sourceRef, viewCid, catalogCid));
    }
    if (path === '/core/control-history') {
      const input = await request.json() as {
        reference: string; history: string; receipt: string; maxNodes: number;
      };
      const wire = instantiate({hashSeed: 0}).workersControlOperationLookup(
        input.reference, input.history, input.receipt, input.maxNodes,
      );
      return new Response(wire, {headers: {'content-type': 'application/json'}});
    }
    if (path === '/core/status' || path === '/core/read') {
      let turns = 0;
      const fixture = instantiate({
        hashSeed: 0,
        scheduleNextTurn(callback) {
          setTimeout(() => {
            turns++;
            callback();
          }, 0);
        },
      });
      const mode = await request.text();
      const body = await (path === '/core/status'
        ? fixture.workersSavedRunStatus(mode)
        : fixture.workersSavedResult(mode));
      return new Response(body, {headers: {'content-type': 'application/json', 'x-test-scheduler-turns': String(turns)}});
    }
    const input = await request.json() as TestInput | TestBatch;
    if (input.action === 'cancel-before-dispatch') {
      const value = await cancellationCase(input.waiting);
      return new Response(JSON.stringify(value,(_,item) => typeof item === 'bigint' ? String(item) : item));
    }
    if (input.action === 'invalid-program') {
      return Response.json(checked(instantiate({hashSeed: 0}).workersRejectInvalidProgram()));
    }
    if (input.action === 'foreign-dispatch') {
      return Response.json(checked(instantiate({hashSeed: 0}).workersForeignDispatch()));
    }
    // Promise.all interleaves two distinct owned Runs in the same isolate.
    const result = input.action === 'async-probe' ? await runAsyncCase(input)
      : Array.isArray(input) ? await Promise.all(input.map(item =>
        item.action === 'async-probe' ? runAsyncCase(item) : runCase(item))) : await runCase(input);
    // Test transport preserves exact Int64 ledger values; never round to Number.
    return new Response(JSON.stringify(result, (_, value) =>
      typeof value === 'bigint' ? value.toString() : value), {
      headers: {'content-type':'application/json'},
    });
  },
};
