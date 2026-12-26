import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';
import {join} from 'node:path';

import {localStrategyContribution} from
  '../../../../local-node/strategy-bundle.mjs';

import { checked } from '../runtime-result.mjs';
import type {SynchronousResultCheck} from '../../../../host-common/runtime-result.mjs';

import {hash as canonicalHash} from './typed-catalog.mjs';

const root = fileURLToPath(new URL('../../../../..', import.meta.url));

async function fusedGraphHostCancellation(operation = 'subgraph') {
  // Prepare a real fused provider separately from the public planner, which
  // selects individual Graph steps. Dispatch plumbing is explicitly a fixture;
  // the bounded execution and Local Host cancellation driver are production.
  const moon = await import(pathToFileURL(join(root,
    '_build/js/release/build/client_values_host_abi/client_values_host_abi.js')).href);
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
