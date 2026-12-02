import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {mkdir, mkdtemp, readdir} from 'node:fs/promises';
import test from 'node:test';
import {canonicalText} from './check-canonical-json.mjs';
import {checked, type SynchronousResultCheck} from '../adapters/host-common/runtime-result.mjs';
import {runCapturedStrategy} from '../adapters/host-node/entry.mjs';
import {runtimeCore} from '../adapters/host-common/runtime-core.mjs';
import {runInstalledStrategy} from '../adapters/host-common/strategy.mjs';
import {localStrategyContribution} from '../adapters/local-node/strategy-bundle.mjs';
import {installLocalSnapshotStore} from '../adapters/local-node/retained-store.mjs';
import {createLocalRetainedStore} from '../adapters/store-local/files.mjs';

type GraphRuntime = Parameters<typeof localStrategyContribution>[0] & Record<string, (...args: unknown[]) => unknown> & {
  clientProgramTaskCompilationPlanWire(compilation: unknown): string;
  strategyHostNextTask(setup: object): number;
};
const runtimePath = '../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
const moon: GraphRuntime = await import(runtimePath);

type GraphElement = {name: string; from: string; key: string[]; labels: object[]};
type GraphEndpoint = {definition: string; key: string[]};
type GraphSelection = {
  version: string;
  nodes: GraphElement[];
  edges: (GraphElement & {source: GraphEndpoint; target: GraphEndpoint})[];
};
type ProgramStep = Record<string, unknown>;
type FixtureProgram = {
  version: string;
  id: string;
  stages: [{id: string; inputs: object;
    steps: [ProgramStep, ProgramStep, ProgramStep & {graph: GraphSelection}, ...ProgramStep[]];
    results: Record<string, {from: string; fields: string[]}>}];
  results: Record<string, {from: {stage: string; result: string}}>;
};
type GraphOperations = {
  advance(quantum: number): unknown;
  cumulative_provider_work(): unknown;
  carrier_material(): unknown;
  prepare_carrier_snapshot(released: unknown): unknown;
};
type GraphSnapshot = {
  finish(): unknown;
  advance_save(quantum: number): unknown;
  advance_reload(quantum: number): unknown;
};
type WorkPoll = {work: bigint; complete: boolean};
type RetainedStore = Awaited<ReturnType<typeof createLocalRetainedStore>>;

const read = (path: string) => JSON.parse(readFileSync(path, 'utf8'));
const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonicalText(value)).digest('hex');
const installedAoA = read('spec/contracts/actql-aoa.json');
const installedSequenceContracts = checked(moon.clientPrepareInstalledSequenceContracts(
  JSON.stringify(read(installedAoA.pipeline_registry_file)),
  JSON.stringify(installedAoA.execution_contracts['REL.values']),
  JSON.stringify(installedAoA.execution_contracts['ACTQL.expression_fragment/0.1']),
  JSON.stringify(installedAoA.execution_contracts['REL.derive.ordered'])));
const {evidence_bundle_cid: ignored, ...base} = read('spec/local-check-environment.json');
void ignored;
base.host_policy_profile = {...base.host_policy_profile,
  capacity: {...base.host_policy_profile.capacity,
    max_graph_construction_edges: 1000, max_graph_construction_input_rows: 1000,
    max_graph_construction_nodes: 1000}};
const environment = canonicalText({...base, evidence_bundle_cid: cid(base)});
const numericCid = cid(read('spec/contracts/actql-numeric-reduction.json'));
const lawCid = 'sha256:6a6da6032f71b2b5e629ece1155c98e9dc92fd16e7b204a5f4925e2d74453e34';
const args = [environment, cid(base), false, false, true, true, false, false, false, numericCid];
const owner = moon.clientProgramCheckEnvironmentWithGraphProfile(...args, lawCid);
assert.ok(owner);

// Independently authored constructor/rows. Expected parallel keys are not
// captured from a product run or a second compilation of this Program.
const program: FixtureProgram = {version: 'actql/0.1', id: 'graph-surface', stages: [{
  id: 'source', inputs: {}, steps: [
    {values: {schema: {id: {type: 'number', nullable: false}}, rows: [{id: 1}]}, as: 'nodes'},
    {values: {schema: {key: {type: 'number', nullable: false}, src: {type: 'number', nullable: false}, dst: {type: 'number', nullable: false}},
      rows: [{key: 10, src: 1, dst: 1}, {key: 11, src: 1, dst: 1}]}, as: 'edges'},
    {graph: {version: 'actql-graph-constructor/0.1',
      nodes: [{name: 'N', from: 'nodes', key: ['id'], labels: [{name: 'Node', properties: {mode: 'all_columns'}}]}],
      edges: [{name: 'E', from: 'edges', key: ['key'], source: {definition: 'N', key: ['src']}, target: {definition: 'N', key: ['dst']},
        labels: [{name: 'R', properties: {mode: 'all_columns'}}]}]}, as: 'g'},
    {match_edges: {definition: 'E', label: 'R', where: 'key > 0', fields: ['key']}, as: 'matched'},
  ], results: {out: {from: 'matched', fields: ['key']}}}],
results: {answer: {from: {stage: 'source', result: 'out'}}}};
const prepare = (environmentOwner: unknown) => moon.clientProgramPrepareEffectFreeWithParameters(
  canonicalText(program), 'json', environmentOwner, undefined);

test('installed keyed profile requires its exact pin and is not selected by the legacy SGA flag', () => {
  assert.equal(moon.clientProgramCheckEnvironmentWithGraphProfile(...args, 'sha256:' + '0'.repeat(64)), undefined);
  assert.equal(moon.clientProgramCheckEnvironmentWithGraphProfile(...args.slice(0, -1), 'sha256:' + '0'.repeat(64), lawCid), undefined);
  const legacy = moon.clientProgramCheckEnvironmentWithNumericProfile(...args);
  assert.ok(legacy);
  const rejected = prepare(legacy);
  assert.equal(moon.clientProgramPreparationReady(rejected), undefined);
  assert.equal(moon.clientProgramPreparationIssueCode(rejected), 'check_unsupported');
  assert.ok(moon.clientProgramPreparationReady(prepare(owner)));
});

test('installed JS bridge issues the same four-task Plan with typed Graph handoff and exact definition bindings', () => {
  const ready = moon.clientProgramPreparationReady(prepare(owner));
  assert.ok(ready);
  assert.equal(moon.clientProgramTaskCount(ready), 4);
  const compilation = checked(moon.clientProgramCompileLocalTasks(ready));
  const graph = JSON.parse(moon.clientProgramTaskCompilationPlanWire(compilation));
  assert.equal(graph.nodes.length, 4);
  const construct = graph.nodes[2].pipeline.steps[0];
  assert.equal(construct.op, 'BRIDGE.rows.to_graph');
  assert.deepEqual(construct.in, ['input_0', 'input_1']);
  assert.deepEqual(construct.params.nodes, [{definition: 'N', input: 0, keys: [0], properties: [0]}]);
  assert.deepEqual(construct.params.edges, [{element: {definition: 'E', input: 1, keys: [1], properties: [0, 1, 2]}, source: [2], target: [0]}]);
  assert.equal(construct.params.contract.version, 'actql-graph-contract/0.1');
  const graphEdges = graph.data_edges.filter((edge: {carrier: string}) => edge.carrier === 'graph');
  assert.equal(graphEdges.length, 1);
  assert.deepEqual(graphEdges[0].from, {node_id: 'task_2', port: construct.id});
  assert.deepEqual(graphEdges[0].to, {node_id: 'task_3', port: 'input_0'});
  assert.equal(graphEdges[0].contract_cid, cid(construct.params.contract));
  assert.equal(graph.nodes[3].input_contracts.input_0, graphEdges[0].contract_cid);
  assert.equal(graph.nodes[3].pipeline.steps[0].params.definition, 'E');
  assert.equal(graph.root_refs[0].name, 'answer');
});

test('existing installed Local providers execute the keyed constructor and MATCH without a fused fallback', async () => {
  const ready = moon.clientProgramPreparationReady(prepare(owner));
  const aoa = read('spec/contracts/actql-aoa.json');
  const setup = moon.clientProgramOpenSourceFreeLocalHost(ready,
    installedSequenceContracts, JSON.stringify(aoa.execution_contracts['REL.values']),
    1n, 0n, 0n, 0n, JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
    JSON.stringify(aoa.execution_contracts['REL.derive.ordered']));
  assert.ok(setup, 'the existing Local owner admits all four exact selected tasks');
  const execution = await runCapturedStrategy(setup);
  try {
    assert.equal(execution.status, 'host-tasks-completed');
    assert.deepEqual(execution.resultInventory.map(result => result.name), ['answer']);
    // Independent count: both differently keyed self-loop edges survive MATCH.
    assert.equal(execution.completed.length, 4);
    assert.equal(execution.completed[3].outputRows, 2);
  } finally {
    await execution.close();
    assert.equal(execution.cleanupPending(), false);
  }
});

for (const boundary of ['success','cleanup-failure','snapshot-cancel','factory-throw','factory-reject']) {
  test(`common driver snapshot handoff charges deltas once and retains custody: ${boundary}`, async () => {
    const ready = moon.clientProgramPreparationReady(prepare(owner));
    const aoa = read('spec/contracts/actql-aoa.json');
    const setup = moon.clientProgramOpenSourceFreeLocalHost(ready,
      installedSequenceContracts,JSON.stringify(aoa.execution_contracts['REL.values']),
      1n,0n,0n,0n,JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
      JSON.stringify(aoa.execution_contracts['REL.derive.ordered']));
    assert.ok(setup);
    assert.equal(moon.strategyHostConfigureManagedIdentity(setup,true,false,false,false),true);
    const parent = new URL('../_build/graph-driver-snapshot/', import.meta.url);
    await mkdir(parent,{recursive:true});
    const directory = await mkdtemp(fileURLToPath(new URL('case-',parent)));
    const controller = new AbortController();
    let graphOperations: GraphOperations | undefined, baseline: bigint | undefined, total = 0n, saveCalls = 0, reloadCalls = 0, leases = 0;
    let source: unknown, restored: unknown, store: RetainedStore | undefined, failedCleanup = false, afterGraphCompute = false, consumerStarted = false;
    const factoryFailure = new Error('DriverSnapshotFactoryBeforeAllocation');
    const factoryRejected = boundary === 'factory-throw' || boundary === 'factory-reject';
    const configuration = installLocalSnapshotStore((_key, bytes, frame) => {
      leases++;
      if (boundary === 'factory-throw') throw factoryFailure;
      if (boundary === 'factory-reject') return Promise.reject(factoryFailure);
      return createLocalRetainedStore({parentDirectory:directory,
        capacityBytes:bytes,maxFrameBytes:frame,maxEntries:1}).then(acquired => {
        store = acquired;
        return {...store, async cleanup() {
          if (boundary === 'cleanup-failure' && !failedCleanup) {
            failedCleanup = true; throw new Error('InjectedDriverSnapshotCleanup');
          }
          return store!.cleanup();
        }};
      });
    });
    const observed = new Proxy(moon,{get(target,name,receiver) {
      if (name !== 'strategyModule_local_ManagedStart') return Reflect.get(target,name,receiver);
      return (active: object) => {
        const task = target.strategyHostNextTask(setup);
        const result = target.strategyModule_local_ManagedStart(active);
        if (task === 3) consumerStarted = true;
        if (task !== 2) return result;
        graphOperations = checked(result) as GraphOperations;
        const wrapper = new Proxy(graphOperations,{get(operations,member,opReceiver) {
          if (member === 'advance') return (quantum: number) => {
            if (baseline !== undefined) afterGraphCompute = true;
            return operations.advance(quantum);
          };
          if (member !== 'prepare_carrier_snapshot') return Reflect.get(operations,member,opReceiver);
          return (released: unknown) => {
            baseline = checked(operations.cumulative_provider_work()) as bigint;
            source = operations.carrier_material();
            const snapshot = checked(operations.prepare_carrier_snapshot(released)) as GraphSnapshot;
            assert.ok(snapshot);
            return {$tag:1,_0:new Proxy(snapshot,{get(operation,action,actionReceiver) {
              if (action === 'finish') return () => {
                const result = operation.finish();
                restored = operations.carrier_material();
                assert.notEqual(restored,source);
                return result;
              };
              if (!['advance_save','advance_reload'].includes(action as string)) return Reflect.get(operation,action,actionReceiver);
              return (quantum: number) => {
                const result = operation[action as 'advance_save' | 'advance_reload'](quantum);
                const observation = checked(result) as WorkPoll;
                total += observation.work;
                assert.equal(checked(operations.cumulative_provider_work()),baseline! + total);
                if (action === 'advance_save') {
                  saveCalls++;
                  if (boundary === 'snapshot-cancel') controller.abort(new Error('DriverSnapshotCancelled'));
                } else reloadCalls++;
                return result;
              };
            }})};
          };
        }});
        return {$tag:1,_0:wrapper};
      };
    }});
    const execution = await runInstalledStrategy({
      setup,
      runtime: {
        core: runtimeCore(moon),
        contributions: [localStrategyContribution(observed,setup,checked as SynchronousResultCheck,configuration)],
      },
      control: {
        signal: controller.signal,
      },
    });
    assert.equal(leases,1);
    if (factoryRejected) {
      // The common settlement returns the original reason unchanged when no
      // cleanup obligation remains; only pending cleanup needs a wrapper.
      assert.equal(execution.failure,factoryFailure);
      assert.equal(store,undefined);
      assert.equal(saveCalls,0); assert.equal(reloadCalls,0); assert.equal(total,0n);
    } else {
      assert(saveCalls > 0); assert(total > 0n);
    }
    assert.equal(afterGraphCompute,false);
    assert.equal(execution.status,boundary === 'success' ? 'host-tasks-completed' : 'host-tasks-failed');
    assert.equal(consumerStarted,boundary === 'success');
    assert.equal(restored !== undefined,boundary === 'success');
    if (boundary === 'success') assert(reloadCalls > 0);
    if (boundary === 'snapshot-cancel') assert.equal(reloadCalls,0);
    await execution.close();
    await execution.cleanup(); await execution.cleanup();
    assert.equal(execution.cleanupPending(),false);
    assert.equal(checked(graphOperations!.cumulative_provider_work()),baseline! + total);
    if (store !== undefined) assert.equal(store.status().reservedBytes,0);
    assert.deepEqual(await readdir(directory),[]);
  });
}

test('keyed constructor Host in-flight cancellation never publishes partial Graph and closes custody', async () => {
  const ready = moon.clientProgramPreparationReady(prepare(owner));
  const aoa = read('spec/contracts/actql-aoa.json');
  const setup = moon.clientProgramOpenSourceFreeLocalHost(ready,
    installedSequenceContracts, JSON.stringify(aoa.execution_contracts['REL.values']),
    1n, 0n, 0n, 0n, JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
    JSON.stringify(aoa.execution_contracts['REL.derive.ordered']));
  assert.ok(setup);
  assert.equal(moon.strategyHostConfigureManagedIdentity(setup,true,false,false,false),true);
  const cancellation = new AbortController();
  let graphStarted = false, sawPositiveWork = false, graphCompleted = false;
  let starts = 0;
  const observedRuntime = new Proxy(moon,{get(target,name,receiver) {
    if (name !== 'strategyModule_local_ManagedStart') return Reflect.get(target,name,receiver);
    return (configuration: object) => {
      const task = target.strategyHostNextTask(setup);
      starts++;
      const result = target.strategyModule_local_ManagedStart(configuration);
      if (task !== 2) return result;
      graphStarted = true;
      const operations = checked(result) as GraphOperations;
      const observed = new Proxy(operations,{get(operation,member,operationReceiver) {
        if (member !== 'advance') return Reflect.get(operation,member,operationReceiver);
        return () => {
          const polled = operation.advance(1);
          const observation = checked(polled) as WorkPoll;
          graphCompleted ||= observation.complete;
          if (!sawPositiveWork && !observation.complete && observation.work > 0n) {
            sawPositiveWork = true;
            // A real timer is delivered by the existing Host yield; no sleep
            // or replacement stop owner can make cancellation appear complete.
            setTimeout(()=>cancellation.abort(),0);
          }
          return polled;
        };
      }});
      // Representation of Result::Ok from the pinned MoonBit compiler.
      return {$tag:1,_0:observed};
    };
  }});
  const execution = await runInstalledStrategy({
    setup,
    runtime: {
      core: runtimeCore(moon),
      contributions: [localStrategyContribution(observedRuntime,setup,checked as SynchronousResultCheck)],
    },
    control: {
      signal: cancellation.signal,
    },
  });
  try {
    assert.equal(graphStarted,true);
    assert.equal(sawPositiveWork,true);
    assert.equal(cancellation.signal.aborted,true);
    assert.equal(graphCompleted,false);
    assert.equal(starts,3); // Only the two VALUES and the constructor start.
    assert.equal(execution.status,'host-tasks-failed');
    assert.equal((execution.failure as Error | undefined)?.name,'AbortError');
    assert.deepEqual(execution.completed.map(value=>value.task),[0,1]);
  } finally {
    await execution.close();
    assert.equal(execution.cleanupPending(),false);
    await execution.close();
    assert.equal(execution.cleanupPending(),false);
  }
});

// All variants use the same admitted current constructor and existing Host.
// These are execution/custody checks, not refusals standing in for execution.
for (const scenario of [
  {operation:'node_rows', name: 'node_rows Host in-flight cancellation reclaims private Relation without publishing'},
  {operation:'edge_rows', name: 'edge_rows Host in-flight cancellation reclaims private Relation without publishing'},
]) {
  const rowsOperation = scenario.operation;
  test(scenario.name, async () => {
    const value = structuredClone(program);
    value.stages[0].steps[0] = {values: {
      schema: {person_key: {type:'number', nullable:false}},
      rows: [{person_key:1}],
    }, as:'nodes'};
    value.stages[0].steps[2].graph.nodes[0]!.key = ['person_key'];
    value.stages[0].steps[2].graph.nodes[0]!.labels = [];
    value.stages[0].steps[2].graph.edges[0]!.labels = [];
    value.stages[0].steps[3] = {from:'g', [rowsOperation]:true, as:'matched'};
    value.stages[0].results.out.fields = ['id'];
    const ready = moon.clientProgramPreparationReady(
      moon.clientProgramPrepareEffectFreeWithParameters(canonicalText(value),'json',owner,undefined));
    assert.ok(ready);
    const aoa = read('spec/contracts/actql-aoa.json');
    const setup = moon.clientProgramOpenSourceFreeLocalHost(ready,
      installedSequenceContracts, JSON.stringify(aoa.execution_contracts['REL.values']),
      1n,0n,0n,0n,JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
      JSON.stringify(aoa.execution_contracts['REL.derive.ordered']));
    assert.ok(setup);
    assert.equal(moon.strategyHostConfigureManagedIdentity(setup,true,false,false,false),true);
    const controller = new AbortController();
    let sawWork = false, completed = false, starts = 0;
    const observed = new Proxy(moon,{get(target,name,receiver) {
      if (name !== 'strategyModule_local_ManagedStart') return Reflect.get(target,name,receiver);
      return (configuration: object) => {
        const task = target.strategyHostNextTask(setup);
        starts++;
        const result = target.strategyModule_local_ManagedStart(configuration);
        if (task !== 3) return result;
        const operations = checked(result) as GraphOperations;
        return {$tag:1,_0:new Proxy(operations,{get(operation,member,operationReceiver) {
          if (member !== 'advance') return Reflect.get(operation,member,operationReceiver);
          return () => {
            const result = operation.advance(1);
            const observation = checked(result) as WorkPoll;
            completed ||= observation.complete;
            if (!sawWork && !observation.complete && observation.work > 0n) {
              sawWork = true;
              // Deliver cancellation at the existing Host's actual yield.
              setTimeout(() => controller.abort(),0);
            }
            return result;
          };
        }})};
      };
    }});
    const execution = await runInstalledStrategy({
      setup,
      runtime: {
        core: runtimeCore(moon),
        contributions: [localStrategyContribution(observed,setup,checked as SynchronousResultCheck)],
      },
      control: {
        signal: controller.signal,
      },
    });
    try {
      assert.equal(sawWork,true);
      assert.equal(controller.signal.aborted,true);
      assert.equal(completed,false);
      assert.equal(starts,4);
      assert.equal(execution.status,'host-tasks-failed');
      assert.equal((execution.failure as Error | undefined)?.name,'AbortError');
      assert.deepEqual(execution.completed.map(result => result.task),[0,1,2]);
    } finally {
      await execution.close();
      await execution.cleanup(); await execution.close();
      assert.equal(execution.cleanupPending(),false);
    }
  });
}

for (const scenario of [
  {name: 'current-match-nodes-literal', op:'match_nodes', where:'true', field:'id', expected:1},
  {name: 'current-match-nodes-predicate', op:'match_nodes', where:'id > 0', field:'id', expected:1},
  {name: 'current-match-edges-literal', op:'match_edges', where:'true', field:'key', expected:2},
  {name: 'current-match-edges-predicate', op:'match_edges', where:'key > 0', field:'key', expected:2},
  {name: 'current-trail', op:'traverse', field:'hop_count', expected:2},
  {name: 'current-traverse-nodes', op:'traverse', field:'depth', emit:'nodes', expected:1},
]) {
  for (const cancel of [false,true,'relation']) {
    test(`current MATCH Host keeps two consumers or cancels private work: ${scenario.name}/${cancel}`, async () => {
      const value=structuredClone(program);
      const match={from:'g', [scenario.op]:{
        definition:scenario.op==='match_nodes' ? 'N' : 'E',
        where:scenario.where, fields:[scenario.field],
      }, as:'matched'};
      if(scenario.op==='traverse'){
        value.stages[0].steps.splice(3,1,
          {from:'g',match_nodes:{definition:'N',bindings:{identity:'element'},where:'true',fields:['element']},as:'seeds'},
          {from:'g',traverse:{start:{from:'seeds',id:'element'},direction:'out',min_hops:2,max_hops:2,path_mode:'trail',emit:scenario.emit ?? 'paths'},as:'matched'});
      }else value.stages[0].steps[3]=match;
      value.stages[0].steps.push(
        {from:'matched', filter:{literal:true}, as:'left'},
        {from:'matched', select:[scenario.field], as:'right'},
      );
      value.stages[0].results={
        left:{from:'left',fields:[scenario.field]},
        right:{from:'right',fields:[scenario.field]},
      };
      value.results={
        left:{from:{stage:'source',result:'left'}},
        right:{from:{stage:'source',result:'right'}},
      };
      const ready=moon.clientProgramPreparationReady(
        moon.clientProgramPrepareEffectFreeWithParameters(canonicalText(value),'json',owner,undefined));
      assert.ok(ready);
      const compilation=checked(moon.clientProgramCompileLocalTasks(ready));
      const plan=JSON.parse(moon.clientProgramTaskCompilationPlanWire(compilation));
      const matchTask=plan.nodes.findIndex((node: {pipeline: {steps: readonly {op: string}[]}})=>node.pipeline.steps.some(step=>
        step.op=== `SGA.${scenario.op}`));
      assert(matchTask>=0,'the formal Plan must select the current MATCH provider');
      const aoa=read('spec/contracts/actql-aoa.json');
      const setup=moon.clientProgramOpenSourceFreeLocalHost(ready,
        installedSequenceContracts,JSON.stringify(aoa.execution_contracts['REL.values']),
        1n,0n,0n,0n,JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
        JSON.stringify(aoa.execution_contracts['REL.derive.ordered']));
      assert.ok(setup);
      assert.equal(moon.strategyHostConfigureManagedIdentity(setup,true,false,false,false),true);
      const controller=new AbortController();
      let sawPrivateWork=false, matchCompleted=false;
      const targetTask=cancel==='relation' ? matchTask+1 : matchTask;
      const started: number[]=[];
      const observed=new Proxy(moon,{get(target,name,receiver){
        if(name!=='strategyModule_local_ManagedStart')return Reflect.get(target,name,receiver);
        return (configuration: object) =>{
          const task=target.strategyHostNextTask(setup);
          started.push(task);
          const result=target.strategyModule_local_ManagedStart(configuration);
          if(task!==matchTask && task!==targetTask)return result;
          const operations=checked(result) as GraphOperations;
          // Result::Ok uses the pinned MoonBit compiler's JS representation.
          return {$tag:1,_0:new Proxy(operations,{get(operation,member,opReceiver){
            if(member!=='advance')return Reflect.get(operation,member,opReceiver);
            return ()=>{
              const polled=operation.advance(1);
              const report=checked(polled) as WorkPoll;
              if(task===matchTask)matchCompleted ||= report.complete;
              if(task===targetTask && !report.complete && report.work>0n && !sawPrivateWork){
                sawPrivateWork=true;
                // Abort at this observed private-work boundary; a later timer can
                // run after the tiny fixture has already published its output.
                if(cancel)controller.abort();
              }
              return polled;
            };
          }})};
        };
      }});
      const execution=await runInstalledStrategy({
        setup,
        runtime: {
          core: runtimeCore(moon),
          contributions: [localStrategyContribution(observed,setup,checked as SynchronousResultCheck)],
        },
        control: {
          signal: controller.signal,
        },
      });
      try{
        assert.equal(sawPrivateWork,true);
        if(cancel){
          assert.equal(controller.signal.aborted,true);
          assert.equal(matchCompleted,cancel==='relation');
          assert.equal(execution.status,'host-tasks-failed');
          assert.equal((execution.failure as Error | undefined)?.name,'AbortError');
          assert(started.every(task=>task<=targetTask),'no later Relation consumer may start');
        }else{
          assert.equal(execution.status,'host-tasks-completed');
          assert.equal(matchCompleted,true);
          assert.deepEqual(execution.resultInventory.map(result=>result.name),['left','right']);
          assert.equal(execution.completed.at(-1)!.outputRows,scenario.expected);
          assert.equal(execution.completed.at(-2)!.outputRows,scenario.expected);
        }
      }finally{
        await execution.close();
        await execution.cleanup();
        await execution.close();
        assert.equal(execution.cleanupPending(),false);
        for(const field of ['heldBytes','reservedExecutionBytes','reservedRetentionBytes','reservedTransferBytes'] as const)
          assert.equal((execution.usage() as Partial<Record<typeof field, bigint>>)[field],0n,field);
      }
    });
  }
}
