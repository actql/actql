import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { inspect, promisify } from 'node:util';

import {readFile} from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';
import {join} from 'node:path';

import {runCapturedStrategy} from '../../../../host-node/entry.mjs';

import {runInstalledStrategy} from '../../../../host-common/strategy.mjs';

import {runtimeCore} from '../../../../host-common/runtime-core.mjs';

import {localStrategyContribution} from
  '../../../../local-node/strategy-bundle.mjs';

import { checked } from '../runtime-result.mjs';
import type {SynchronousResultCheck} from '../../../../host-common/runtime-result.mjs';

import {canonical, hash as canonicalHash} from './typed-catalog.mjs';

import {deltaApplicationScenario, deltaDiffScenario} from
  '../../../../../scripts/fixtures/graph-delta-application.mjs';

type Execution = Awaited<ReturnType<typeof runCapturedStrategy>>;

type DelayedCleanup = {
  status(): {pending: boolean; errors: readonly unknown[]};
  retry(): Promise<{pending: boolean; errors: readonly unknown[]}>;
};

type Progress = Readonly<{complete: boolean; work: bigint; progress: bigint}>;

type LocalOperations = Readonly<{
  advance(quantum: number): unknown;
  advance_finalization(quantum: number): unknown;
  request_cancel(...args: unknown[]): unknown;
  execution_stopped(...args: unknown[]): boolean;
  cleanup_refresh(...args: unknown[]): unknown;
}>;
type LedgerUsage = {
  attempts: bigint;
  heldBytes: bigint;
  holdings: bigint;
  transferredBytes: bigint;
  reservedExecutionBytes: bigint;
  reservedRetentionBytes: bigint;
  reservedTransferBytes: bigint;
};

type FixtureField = {type: string; nullable: boolean; dimensions?: number;
  fields?: Record<string, FixtureField>; items?: FixtureField; max_items?: number};

type RejectedExecution = Execution & {failure: NodeFixtureError};
type NodeFixtureError = Error & {
  code?: string;
  cause?: NodeFixtureError;
  execution?: RejectedExecution;
  primaryFailure?: unknown;
  cleanupHandle?: DelayedCleanup;
  cleanupPending?: boolean;
};

const root = fileURLToPath(new URL('../../../../..', import.meta.url));

async function fusedGraphHostCancellation(operation = 'subgraph') {
  // Prepare a real fused provider separately from the public planner, which
  // selects individual Graph steps. Dispatch plumbing is explicitly a fixture;
  // the bounded execution and Local Host cancellation driver are production.
  const exec = promisify(execFile);
  await exec('moon', ['build', '--target', 'js', '--release',
    'src/connectors_builtin_node', 'src/connectors/duckdb/conformance'], {cwd:root});
  const moon = await import(pathToFileURL(join(root,
    '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js')).href);
  const values = {schema:{node_key:{type:'number',nullable:false}},
    rows:Array.from({length:8}, (_, index)=>({node_key:index+1}))};
  const definition = {name:'N',key:['node_key'],labels:[]};
  const constructor = {version:'actql-graph-constructor/0.1',
    nodes:[{...definition,from:'rows'}],edges:[]};
  // Independently authored definition preimage; no executed Graph supplies
  // expected identity or cancellation progress.
  const domain = canonicalHash({
    constructor:{...constructor,nodes:[{...definition,input_occurrence:0}]},
    producer_definitions:[{producer:{body:{values},dependencies:[]},projection:null}],
    version:'actql-graph-definition/0.1',
  });
  const registry = await readFile(join(root, 'spec/dependencies/aoa-pipeline-registry.json'), 'utf8');
  const aoa = JSON.parse(await readFile(join(root, 'spec/contracts/actql-aoa.json'), 'utf8'));
  const fixture = await import(pathToFileURL(join(root,
    '_build/js/release/build/connectors/duckdb/conformance/conformance.js')).href);
  const consumer = operation === 'subgraph'
    ? {from:'g',subgraph:{nodes:{ids:values.rows.map(({node_key})=>({
        definition:'N',domain,key:[node_key],key_types:[{kind:'number'}],
      }))},edges:'true'},as:'slice'}
    : operation === 'reach'
      ? {from:'g',reach:{start:{where:'true'},direction:'out',max_depth:1},as:'answer'}
      : {from:'g',shortest_path:{source:{where:'true'},target:{where:'true'},
          selection:'each_pair',direction:'out',max_hops:1},as:'answer'};
  assert.ok(['subgraph', 'reach', 'shortest_path'].includes(operation));
  // The shared conformance preparer asserts selected_step=None and count=2,
  // binds the original completed Relation input, and uses the unchanged
  // installed Graph provider. This is not public Program planner evidence.
  const fused = checked(fixture.subgraphCancelCreate(JSON.stringify([{values,as:'rows'}]),
    JSON.stringify([{graph:{...constructor,nodes:[{...definition,from:'prior'}]},as:'g'},
      consumer]), registry,
    JSON.stringify(aoa.execution_contracts['REL.values']),
    JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1'])));
  let progress = 0n, totalWork = 0n, advances = 0, delivered = false;
  // One input binding: eight Begin + one-cell + Commit rows, one exhausted
  // binding, final Begin, two verification polls and Finish = 29. The provider
  // reports only these bridge deltas until it enters its consumer; the Host
  // driver adds no preparation work to this observation. No Graph transform
  // or normalization occurs between this constructor and its consumer.
  const constructorWork = BigInt(values.rows.length * (1 + 1 + 1) + 2 * 1 + 3);
  const abort = new AbortController();
  const operations = {
    input_at: () => undefined,
    advance() {
      const [status, rows, work] = fixture.subgraphCancelAdvance(fused);
      assert.ok(status === 0n || status === 1n,
        `${operation} provider failed before cancellation at total work ${totalWork}, delta ${work}`);
      advances++;
      progress += rows;
      totalWork += work;
      if (!delivered && (operation === 'subgraph' ? progress > 8n : totalWork > constructorWork)) {
        setTimeout(() => { delivered = true; abort.abort(); }, 0);
      }
      return {$tag:1,_0:{complete:status === 1n,progress:rows,work}};
    },
    request_cancel() {
      assert.equal(delivered,true);
      assert.equal(fixture.subgraphCancelStopped(fused),false);
      const accepted = fixture.subgraphCancelRequest(fused);
      assert.equal(fixture.subgraphCancelStopped(fused),false, 'request is not stop acknowledgement');
      assert.equal(fixture.subgraphCancelInputAvailable(fused),true);
      return accepted;
    },
    execution_stopped() { return fixture.subgraphCancelStopped(fused); },
    close() { fixture.subgraphCancelCleanup(fused); },
    cleanup_refresh() { return fixture.subgraphCancelCleanup(fused); },
    settle() { assert.equal(fixture.subgraphCancelStopped(fused),true); return {$tag:1,_0:undefined}; },
    complete() { assert.fail('cancelled fused Graph consumer must not publish'); },
  };
  // Only dispatch/registration plumbing is a fixture. The provider, Host
  // polling loop, timer delivery and failure/cleanup progression are real.
  const runtime = new Proxy(moon,{get(target,name,receiver) {
    if (name === 'strategyModule_local_Registration') return ()=>({});
    if (name === 'strategyHostRegistrationSelectionKey') return ()=>'subgraph-conformance';
    // Task identity is dispatch plumbing in this isolated provider fixture.
    if (name === 'strategyHostTask') return ()=>0;
    if (name === 'strategyModule_local_Dispatch') return ()=>({$tag:1,_0:operations});
    return Reflect.get(target,name,receiver);
  }});
  try {
    await assert.rejects(localStrategyContribution(runtime,undefined,checked as SynchronousResultCheck).run(
      undefined,abort.signal), {name:'AbortError'});
    assert.equal(delivered,true);
    if (operation === 'subgraph') assert(progress > 8n, 'Subgraph progresses after all 8 constructor rows');
    else assert(totalWork > constructorWork, `${operation} performs positive work after all constructor work`);
    assert.equal(fixture.subgraphCancelStopped(fused),true);
    assert.equal(fixture.subgraphCancelInputAvailable(fused),true);
    const settledAdvances = advances;
    assert.equal(fixture.subgraphCancelCleanup(fused),true);
    assert.equal(fixture.subgraphCancelCleanup(fused),true);
    assert.equal(advances,settledAdvances,'cleanup never resumes execution');
    assert.equal(fixture.subgraphCancelInputAvailable(fused),true);
  } finally {
    fixture.subgraphCancelRequest(fused);
    if (!fixture.subgraphCancelStopped(fused)) fixture.subgraphCancelAdvance(fused);
    fixture.subgraphCancelCleanup(fused);
  }
  return {operation, constructorWork: constructorWork.toString(),
    observedWork: totalWork.toString(), advances};
}

test('fused Subgraph stops after construction and positive selection work through the Local Host driver',
  {timeout:30_000}, async () => { await fusedGraphHostCancellation(); });

test('unselected Reach stops after exact constructor work through the Local Host driver',
  {timeout:30_000}, async t => t.diagnostic(JSON.stringify(await fusedGraphHostCancellation('reach'))));
test('unselected Shortest stops after exact constructor work through the Local Host driver',
  {timeout:30_000}, async t => t.diagnostic(JSON.stringify(await fusedGraphHostCancellation('shortest_path'))));

async function deltaHostCancellation(phase: string, diff = false, union = false, subtraction = false) {
  // Use the installed common Program/Plan/provider, not a test-only Delta
  // provider or pre-decoded replacement. Observe real operations as in the
  // existing Host cancellation corpus; the proxy supplies no result/state.
  const moon = await import(pathToFileURL(join(root,
    '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js')).href);
  const fixture = JSON.parse(await readFile(join(root,
    'scripts/fixtures/graph-presence.program.json'), 'utf8'));
  const {unionGraphScenario} = await import('../../../../../scripts/fixtures/graph-union.mjs');
  const {subtractionScenario} = await import('../../../../../scripts/fixtures/graph-subtraction.mjs');
  const {document} = subtraction ? subtractionScenario(fixture, 'empty-right')
    : union ? unionGraphScenario(fixture, 'node_rows', {numeric:true})
    : diff ? deltaDiffScenario(fixture, 'node_rows')
    : deltaApplicationScenario(fixture, 'node_rows');
  const targetTask = union ? 4 : diff || subtraction ? 6 : 5;
  const environmentBody = JSON.parse(await readFile(join(root,
    'spec/local-check-environment.json'), 'utf8'));
  delete environmentBody.evidence_bundle_cid;
  // Match the installed Host's declaration ceilings; do not remove runtime
  // admission or substitute a looser, test-only Graph execution policy.
  Object.assign(environmentBody.host_policy_profile.capacity, {
    max_graph_construction_edges:1000,
    max_graph_construction_input_rows:1000,
    max_graph_construction_nodes:1000,
  });
  const environmentWire = canonical({...environmentBody,
    evidence_bundle_cid:canonicalHash(environmentBody)});
  const lawCid = async (path: string) => canonicalHash(JSON.parse(await readFile(join(root, path), 'utf8')));
  const environment = moon.clientProgramCheckEnvironmentWithGraphProfile(
    environmentWire, JSON.parse(environmentWire).evidence_bundle_cid,
    false, true, true, true, true, false, false,
    await lawCid('spec/contracts/actql-numeric-reduction.json'),
    await lawCid('spec/dependencies/actql-graph-laws.json'));
  assert.ok(environment);
  const preparation = moon.clientProgramPrepareEffectFreeWithParameters(JSON.stringify(document), 'json', environment);
  const prepared = moon.clientProgramPreparationReady(preparation);
  assert.ok(prepared, inspect({code:moon.clientProgramPreparationIssueCode(preparation),
    issue:moon.clientProgramPreparationIssue(preparation)}, {depth:8}));
  assert.ok(checked(moon.clientProgramIssueTaskPlanGraph(prepared)));
  const registry = await readFile(join(root, 'spec/dependencies/aoa-pipeline-registry.json'), 'utf8');
  const aoa = JSON.parse(await readFile(join(root, 'spec/contracts/actql-aoa.json'), 'utf8'));
  const values = JSON.stringify(aoa.execution_contracts['REL.values']);
  const fragment = JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']);
  const ordered = JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
  const installedContracts = checked(moon.clientPrepareInstalledSequenceContracts(
    registry, values, fragment, ordered));
  const setup = moon.clientProgramOpenSourceFreeLocalHost(prepared, installedContracts,
    values, 1n, 0n, 0n, 0n, fragment, ordered);
  assert.ok(setup);
  const abort = new AbortController();
  const starts: number[] = [], deltaPolls: Progress[] = [],
    lifecycle: {name: PropertyKey; result: unknown; delivered: boolean}[] = [];
  let scheduled = false, delivered = false, workAtDelivery;
  const delivery: {usage?: LedgerUsage} = {};
  abort.signal.addEventListener('abort', () => {
    delivered = true;
    workAtDelivery = deltaPolls.reduce((sum, poll) => sum + poll.work, 0n);
    delivery.usage = runtimeCore(moon).usage(setup) as LedgerUsage;
  }, {once:true});
  const observed = new Proxy(moon, {get(target, property, receiver) {
    if (property !== 'strategyModule_local_ManagedStart' &&
        property !== 'strategyModule_local_ManagedStartRetained') return Reflect.get(target, property, receiver);
    return (...args: unknown[]) => {
      const task = target.strategyHostNextTask(setup);
      starts.push(task);
      const operations = checked(target[property](...args)) as LocalOperations;
      return {$tag:1,_0:new Proxy(operations, {get(owner, name, ownerReceiver) {
        if (task !== targetTask || !['advance','request_cancel','execution_stopped','cleanup_refresh'].includes(name as string)) {
          return Reflect.get(owner, name, ownerReceiver);
        }
        if (name === 'advance') return (quantum: number) => {
          // Narrow the real bounded operation's quantum, not its work/state.
          const result = owner.advance(Math.min(quantum, phase === 'conversion' ? 1 : 32));
          const poll = checked(result) as Progress;
          deltaPolls.push(poll);
          // Input conversion/handoff report zero progress. Positive progress
          // is returned only after the bounded application has begun; do not
          // relabel cancellation during conversion as kernel cancellation.
          if (!scheduled && !poll.complete && poll.work > 0n &&
              (phase === 'conversion' || poll.progress > 0n ||
                ((union || subtraction) && deltaPolls.reduce((sum, item) => sum + item.work, 0n) >= 64n))) {
            scheduled = true;
            setTimeout(() => abort.abort(), 0);
          }
          return result;
        };
        return (...args: unknown[]) => {
          const original = name as 'request_cancel' | 'execution_stopped' | 'cleanup_refresh';
          const result = owner[original](...args);
          lifecycle.push({name,result,delivered});
          return result;
        };
      }})};
    };
  }});
  let execution;
  try {
    execution = await runInstalledStrategy({
      setup,
      runtime: {
        core: runtimeCore(moon),
        contributions: [localStrategyContribution(observed, setup, checked as SynchronousResultCheck)],
      },
      control: {
        signal: abort.signal,
      },
    });
    assert.equal(scheduled, true);
    assert.equal(delivered, true);
    // Each completed predecessor retains one original output until Host close.
    // Cancellation must not silently release those live output owners.
    assert.equal(delivery.usage!.holdings, BigInt(targetTask));
    assert(delivery.usage!.heldBytes > 0n);
    assert(workAtDelivery! > 0n, 'cancel is delivered only after actual Delta work');
    if (union || subtraction) assert(workAtDelivery! >= 64n, 'composition advanced before delivered cancellation');
    if (!union && !subtraction && phase !== 'conversion') assert(deltaPolls.some(poll=>poll.progress > 0n),
      'bounded Delta kernel, not merely conversion, made progress before cancellation');
    assert.equal(execution.status, 'host-tasks-failed');
    assert.equal((execution.failure as NodeFixtureError | undefined)?.name, 'AbortError');
    const expectedStarts = Array.from({length:targetTask + 1},(_,task)=>task);
    assert.deepEqual(starts, expectedStarts);
    assert.deepEqual(execution.completed.map(value=>value.task), expectedStarts.slice(0,-1));
    assert(deltaPolls.every(poll=>poll.complete === false), 'no partial Delta output is completed');
    assert(lifecycle.some(event=>event.name === 'request_cancel' && event.delivered));
    assert(lifecycle.some(event=>event.name === 'execution_stopped' && event.result === true && event.delivered));
  } finally {
    if (execution) {
      const usageBeforeClose = execution.usage() as LedgerUsage;
      await execution.close();
      assert.equal(await execution.cleanup(), true);
      assert.equal(usageBeforeClose.holdings, BigInt(targetTask),
        'completed predecessor outputs remain live before close');
      assert(usageBeforeClose.heldBytes > 0n);
      assert.equal(execution.cleanupPending(), false);
      // Holdings counts live original allocations, not historical tasks.
      // Exact starts/completed above retain the independent execution history.
      assert.equal((execution.usage() as LedgerUsage).holdings, 0n);
      assert.equal((execution.usage() as LedgerUsage).heldBytes, 0n);
      assert.equal((execution.usage() as LedgerUsage).reservedRetentionBytes, 0n);
      assert.equal((execution.usage() as LedgerUsage).reservedTransferBytes, 0n);
      assert.equal((execution.usage() as LedgerUsage).reservedExecutionBytes, 0n);
      const settledUsage = execution.usage();
      const settledPollCount = deltaPolls.length;
      await execution.close();
      assert.equal(await execution.cleanup(), true);
      assert.equal(deltaPolls.length, settledPollCount, 'cleanup does not resume Compute');
      assert.deepEqual(starts, Array.from({length:targetTask + 1},(_,task)=>task),
        'cleanup does not start a new task');
      assert.deepEqual(execution.usage(), settledUsage, 'duplicate close does not change resource accounting');
    }
  }
}

test('Delta application stops after positive work through the installed Local Host during input conversion',
  {timeout:30_000}, () => deltaHostCancellation('conversion'));
test('Delta application stops after positive work through the installed Local Host during bounded application',
  {timeout:30_000}, () => deltaHostCancellation('application'));
test('Graph subtraction stops after positive work through the installed Local Host without publishing output',
  {timeout:30_000}, () => deltaHostCancellation('subtraction', false, false, true));

test('Graph union stops after positive work through the installed Local Host without publishing output',
  {timeout:30_000}, () => deltaHostCancellation('union', false, true));

test('Graph diff stops after positive work through the installed Local Host without publishing Delta',
  {timeout:30_000}, () => deltaHostCancellation('diff', true));
