import assert from 'node:assert/strict';
import {before,test} from 'node:test';
import {mkdtemp,rm} from 'node:fs/promises';
import {readFileSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
const root=resolve(process.env.ACTQL_CORE??fileURLToPath(new URL('../../',import.meta.url)));
let open,connect,coherence,assertCurrent;
before(async()=>{
 const verifier=await import(pathToFileURL(join(root,'scripts/verify-local-source-runtime.mjs')));
 assertCurrent=verifier.assertSourceRuntimeReceiptCurrent;
 coherence=process.env.COHERENCE_RECEIPT?JSON.parse(readFileSync(process.env.COHERENCE_RECEIPT,'utf8')):await verifier.verifyLocalSourceRuntime(root);
 assert.equal(resolve(coherence.root),root);assertCurrent(coherence);
 ({open,connect}=await import(pathToFileURL(join(root,'packages/node/index.mjs'))));
});
const type={type:'number',nullable:false};
function fixture(n,duplicate=false,composed=false,unguarded=false){
 const left=Array.from({length:n},(_,i)=>({k:duplicate?Math.floor(i/2):i,v:i+1}));
 const right=Array.from({length:n},(_,i)=>({k:duplicate?Math.floor(i/2):i,v:i*2+3}));
 const steps=[{as:'l',values:{schema:{k:type,v:type},rows:left}}, {as:'r',values:{schema:{k:type,v:type},rows:right}},
  {as:'j',from:'l',join:{with:'r',kind:'inner',on:[{left:'k',right:'k'}],max_output_rows:duplicate?2*n:n,select:{k:'left.k',lv:'left.v',rv:'right.v'}}}];
 if(unguarded)delete steps[2].join.max_output_rows;
 const index=new Map();for(const r of right){const bucket=index.get(r.k)??[];bucket.push(r);index.set(r.k,bucket);}
 let expected=[];for(const l of left)for(const r of index.get(l.k)??[])expected.push({k:l.k,lv:l.v,rv:r.v});
 if(composed){steps.push({as:'f',from:'j',filter:'k % 3 = 0'},{as:'d',from:'f',derive:{g:'k % 7',total:'lv + rv'}},{as:'a',from:'d',group:{by:['g'],aggregates:{n:{fn:'count'},s:{fn:'sum',field:'total'}}}},{as:'o',from:'a',sort:[{field:'s',dir:'desc',nulls:'last'},{field:'g',dir:'asc',nulls:'last'}]});
 const groups=new Map();for(const row of expected)if(row.k%3===0){const g=row.k%7;const a=groups.get(g)??{g,n:0,s:0};a.n++;a.s+=row.lv+row.rv;groups.set(g,a);}expected=[...groups.values()].sort((a,b)=>b.s-a.s||a.g-b.g);
 } else {steps.push({as:'o',from:'j',sort:[{field:'k',dir:'asc',nulls:'last'},{field:'lv',dir:'asc',nulls:'last'},{field:'rv',dir:'asc',nulls:'last'}]});expected.sort((a,b)=>a.k-b.k||a.lv-b.lv||a.rv-b.rv);}
 return {expected,program:{version:'actql/0.1',id:'join-scale',stages:[{id:'main',inputs:{},steps,results:{rows:{from:'o',fields:Object.keys(expected[0]??{k:0,lv:0,rv:0})}}}],results:{answer:{from:{stage:'main',result:'rows'}}}}};
}

for(const [count,duplicate,composed] of [[51,false,false],[1000,false,false],[1000,true,true]]){
 test(`ordinary public JOIN ${count}x${count} duplicate=${duplicate} composed=${composed} streams exact rows and reopens`,async()=>{
  const {program,expected}=fixture(count,duplicate,composed);
  const directory=await mkdtemp(join(tmpdir(),'actql-public-join-scale-'));let db,completed=false;
  async function compareRows(result){let index=0;for await(const row of result.rows()){assert.ok(index<expected.length);assert.deepEqual(row,expected[index],`row ${index}`);index++;}assert.equal(index,expected.length);}
  try{
   db=await open({stateDir:directory});const run=await db.start(program);
   const observed=await run.wait({signal:AbortSignal.timeout(120000)});assert.equal(observed.status,'succeeded',JSON.stringify(observed));
   await compareRows(run.result('answer'));const ref=run.ref;
   await db.close();db=undefined;db=await open({stateDir:directory});const restored=await db.attach(ref);
   assert.equal((await restored.status()).control.physical_stop,'confirmed');await compareRows(restored.result('answer'));completed=true;
  }finally{if(db)await db.close();assertCurrent(coherence);if(completed)await rm(directory,{recursive:true,force:true});else console.error(JSON.stringify({failedJoinStateDir:directory,count,duplicate,composed}));}
 });
}

function capturedResultProgram(rightRows, fields) {
 const values = (as, name, count) => ({
  as, values: {schema: {[name]: type}, rows: Array.from({length: count}, () => ({[name]: 1}))},
 });
 return {version: 'actql/0.1', id: 'captured-result-read', stages: [{
  id: 'main', inputs: {}, steps: [
   values('left_rows', 'x', 100),
   values('right_rows', 'y', rightRows),
   {as: 'joined', from: 'left_rows', cross_join: {with: 'right_rows', select: Object.fromEntries(fields.map(name => [name, 'left.x']))}},
  ],
  results: {rows: {from: 'joined', fields}},
 }], results: {answer: {from: {stage: 'main', result: 'rows'}}}};
}

test('durable Local waits for and reopens a saved 100000-row captured result', async () => {
 const directory = await mkdtemp(join(tmpdir(), 'actql-public-captured-result-'));
 const installation = {mode: 'local', owner: 'local', durability: 'durable', installation: {directory}};
 const program = capturedResultProgram(1000, ['x']);
 let client;
 let completed = false;
 try {
  client = await connect(installation);
  const run = await client.startSource(JSON.stringify(program), {format: 'json'});
  assert.equal((await run.wait({signal: AbortSignal.timeout(120000)})).status, 'succeeded');
  await client.close();
  client = await connect(installation);
  const reopened = await client.attach(run.ref);
  assert.deepEqual(reopened.ref, run.ref);
  assert.equal((await reopened.wait({signal: AbortSignal.timeout(120000)})).status, 'succeeded');
  let count = 0;
  for await (const row of reopened.result('answer').rows()) {
   assert.deepEqual(row, {x: 1});
   count++;
  }
  assert.equal(count, 100000);
  completed = true;
 } finally {
  if (client) await client.close();
  assertCurrent(coherence);
  if (completed) await rm(directory, {recursive: true, force: true});
  else console.error(JSON.stringify({failedCapturedResultStateDir: directory}));
 }
});

function retainedPublication(directory) {
 const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
 const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
 try {
  return {
   records: journal.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
     WHERE namespace IN ('public_index', 'committed_result', 'publication_payload',
       'publication_payload_allocation', 'publication_contract', 'result_schema')
     ORDER BY namespace, record_key`).all(),
   reservations: journal.prepare(`SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity
     WHERE namespace = 'publication_payload' ORDER BY reservation_key`).all(),
  };
 } finally {
  journal.close();
 }
}

for (const {retainedBytes, succeeds} of [
 {retainedBytes: 96 * 1024 * 1024, succeeds: true},
 {retainedBytes: 72 * 1024 * 1024, succeeds: false},
]) {
 test(succeeds ? 'durable Local reopens a Result within the retained capacity after sealed publication'
  : 'durable Local retains a real retained-capacity refusal after reopening', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-public-publication-capacity-'));
  const installation = {mode: 'local', owner: 'local', durability: 'durable',
   installation: {directory, requestMemory: {retainedBytes, executionBytes: 512 * 1024 * 1024}}};
  const fields = Array.from({length: 15}, (_, index) => `c${index}`);
  // Hold the wide intermediate before publishing a small, reopenable Result.
  const program = capturedResultProgram(900, fields);
  const stage = program.stages[0];
  stage.steps.push({as: 'counted', from: 'joined', group: {by: [], aggregates: {n: {fn: 'count'}}}});
  stage.results.rows = {from: 'counted', fields: ['n']};
  let client;
  let completed = false;
  let siblingRef;
  let siblingPublication;
  try {
   client = await connect(installation);
   if (!succeeds) {
    const sibling = await client.startSource("SELECT 'retained' AS label |> RESULT answer", {format: 'aql'});
    assert.equal((await sibling.wait({signal: AbortSignal.timeout(120000)})).status, 'succeeded');
    siblingRef = sibling.ref;
    siblingPublication = retainedPublication(directory);
    assert.equal(siblingPublication.records.filter(row => row.namespace === 'public_index').length, 1);
    assert.equal(siblingPublication.reservations.length, 1);
   }
   const run = await client.startSource(JSON.stringify(program), {format: 'json'});
   const status = await run.wait({signal: AbortSignal.timeout(120000)});
   assert.equal(status.status, succeeds ? 'succeeded' : 'failed');
   assert.equal(status.result_available, succeeds);
   if (!succeeds) assert.deepEqual(retainedPublication(directory), siblingPublication);
   const ref = run.ref;
   await client.close();
   client = undefined;
   client = await connect(installation);
   const restored = await client.attach(ref);
   assert.deepEqual(restored.ref, ref);
   if (succeeds) {
    assert.deepEqual(await restored.result('answer').all(), [{n: 90000}]);
   } else {
    assert.equal(status.control.physical_stop, 'confirmed');
    assert.equal(status.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
    const refusal = /dimension=retained_bytes; requested_delta=(\d+); remaining=(\d+); policy=(\d+);/u
     .exec(status.terminal_error.message);
    assert.ok(refusal, status.terminal_error.message);
    const [, requested, available, limit] = refusal;
    assert.ok(Number(requested) > Number(available));
    assert.equal(Number(limit), retainedBytes);
    assert.deepEqual(await restored.status(), status);
    assert.deepEqual(retainedPublication(directory), siblingPublication);
    await assert.rejects(restored.result('answer').all(), {code: 'ResultUnavailable'});
    const preserved = await client.attach(siblingRef);
    assert.deepEqual(await preserved.result('answer').all(), [{label: 'retained'}]);
   }
   completed = true;
  } finally {
   if (client) await client.close();
   assertCurrent(coherence);
   if (completed) await rm(directory, {recursive: true, force: true});
   else console.error(JSON.stringify({failedPublicationCapacityStateDir: directory}));
  }
 });
}
