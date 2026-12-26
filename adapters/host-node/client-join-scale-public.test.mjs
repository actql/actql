import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {before,test} from 'node:test';
import {mkdtemp,rm} from 'node:fs/promises';
import {readFileSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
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

test('durable Local reopens a saved result with 100000 rows and 20 columns in a new process', async () => {
 const directory = await mkdtemp(join(tmpdir(), 'actql-public-captured-result-'));
 const installation = {mode: 'local', owner: 'local', durability: 'durable', installation: {directory}};
 const fields = Array.from({length: 20}, (_, index) => `c${index}`);
 const expected = Object.fromEntries(fields.map(field => [field, 1]));
 const program = capturedResultProgram(1000, fields);
 let client;
 let completed = false;
 try {
  client = await connect(installation);
  const run = await client.startSource(JSON.stringify(program), {format: 'json'});
  const saved = await run.wait({signal: AbortSignal.timeout(120000)});
  assert.equal(saved.status, 'succeeded');
  await client.close();
  client = undefined;
  const child = await promisify(execFile)(process.execPath, ['--input-type=module', '-e', `
    import assert from 'node:assert/strict';
    const [module, options, reference, row] = process.argv.slice(1);
    const {connect} = await import(module);
    const client = await connect(JSON.parse(options));
    try {
      const run = await client.attach(JSON.parse(reference));
      const expected = JSON.parse(row);
      let count = 0;
      for await (const value of run.result('answer').rows()) {
        assert.deepEqual(value, expected);
        count++;
      }
      console.log(JSON.stringify({pid: process.pid, ref: run.ref, status: await run.status(), count}));
    } finally {
      await client.close();
    }
  `, pathToFileURL(join(root, 'packages/node/index.mjs')).href, JSON.stringify(installation),
   JSON.stringify(run.ref), JSON.stringify(expected)], {timeout: 120000});
  const reopened = JSON.parse(child.stdout);
  assert.notEqual(reopened.pid, process.pid);
  assert.deepEqual(reopened.ref, run.ref);
  assert.equal(reopened.status.run_id, saved.run_id);
  assert.equal(reopened.status.status, saved.status);
  assert.equal(reopened.status.revision, saved.revision);
  assert.deepEqual(reopened.status.control, saved.control);
  assert.equal(reopened.status.result_available, true);
  assert.equal(reopened.count, 100000);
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
  const scratch = await mkdtemp(join(tmpdir(), 'actql-public-publication-capacity-'));
  const directory = join(scratch, 'host');
  await adoptValuesHost(directory, {resultNames: ['answer'], requestMemory: {retainedBytes, executionBytes: 512 * 1024 * 1024}});
  const installation = {mode: 'local', owner: 'local', durability: 'durable', installation: {directory}};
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
    assert.equal(status.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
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
   if (completed) await rm(scratch, {recursive: true, force: true});
   else console.error(JSON.stringify({failedPublicationCapacityStateDir: directory}));
  }
 });
}

function equalityJoinProgram({count, width, cardinality, duplicate = false, last = false, leftKeys = 100}) {
 const keys = (as, size) => ({
  as, values: {schema: {a: type}, rows: Array.from({length: size}, (_, a) => ({a: duplicate ? 0 : a}))},
 });
 const dimensions = [
  keys('keys', leftKeys),
  ...(leftKeys === 100 ? [] : [keys('right_keys', 100)]),
  {as: 'numbers', values: {schema: {b: type}, rows: Array.from({length: count / 100}, (_, b) => ({b: duplicate ? 0 : b}))}},
 ];
 const extras = Array.from({length: width - 2}, (_, index) => `v${index}`);
 const fields = ['a', 'b', ...extras];
 const expand = (as, from) => ({as, from, cross_join: {
  with: 'numbers',
  select: {a: 'left.a', b: 'right.b', ...Object.fromEntries(extras.map(key => [key, 'right.b']))},
 }});
 const steps = [...dimensions, expand('l', 'keys'), expand('r', leftKeys === 100 ? 'keys' : 'right_keys'),
  {as: 'matched', from: 'l', join: {
  with: 'r', kind: 'inner', on: [{left: 'a', right: 'a'}, {left: 'b', right: 'b'}],
  ...(cardinality ? {cardinality} : {}),
  select: Object.fromEntries(fields.map(key => [key, `left.${key}`])),
 }}];
 if (last) steps.push({as: 'last', from: 'matched', take: {offset: count / 100 * leftKeys - 1, count: 1}});
 return {version: 'actql/0.1', id: 'equality-join-capacity', stages: [{
  id: 'main', inputs: {}, steps, results: {rows: {from: last ? 'last' : 'matched', fields}},
 }], results: {answer: {from: {stage: 'main', result: 'rows'}}}};
}

async function withEqualityJoin(t, options, inspect, installation) {
 const scratch = await mkdtemp(join(tmpdir(), 'actql-equality-join-capacity-'));
 const stateDir = join(scratch, 'host');
 if (installation) await adoptValuesHost(stateDir, {resultNames: ['answer'], ...installation});
 let client;
 let complete = false;
 t.after(async () => {
  if (!complete) t.diagnostic(JSON.stringify({failedEqualityJoinStateDir: stateDir, ...options}));
  try {
   if (client) await client.close();
  } finally {
   assertCurrent(coherence);
  }
  if (complete) await rm(scratch, {recursive: true, force: true});
 });
 client = await open({stateDir, installation: {authorization: {observe(name, detail) {
  if (name === 'dispatch_failed') t.diagnostic(JSON.stringify({name, detail}));
 }}}});
 const run = await client.start(equalityJoinProgram(options));
 const state = await run.wait({signal: AbortSignal.timeout(120000)});
 await inspect(run, state);
 complete = true;
}

for (const [count, width, cardinality, last, leftKeys = 100] of [
 [10000, 2, 'one_to_one', false],
 [10000, 15, 'one_to_one', false],
 [10000, 15, undefined, false],
 [50000, 2, 'one_to_one', true],
 // The prior Cartesian quote for these two known inputs exceeds Int32.
 [100000, 2, 'one_to_one', true, 30],
]) {
 const inputs = leftKeys === 100 ? `${count} rows` : `${count / 100 * leftKeys} and ${count} input rows`;
 test(`Local equality JOIN admits ${inputs} of width ${width} (${cardinality ?? 'no uniqueness assertion'})`, async t => {
  await withEqualityJoin(t, {count, width, cardinality, last, leftKeys}, async (run, state) => {
   assert.equal(state.status, 'succeeded', JSON.stringify(state));
   if (last) {
    assert.deepEqual(await run.result('answer').all(), [{a: leftKeys - 1, b: count / 100 - 1}]);
    return;
   }
   const seen = new Set();
   for await (const row of run.result('answer').rows()) {
    const {a, b, ...values} = row;
    assert.ok(Number.isInteger(a) && a >= 0 && a < 100);
    assert.ok(Number.isInteger(b) && b >= 0 && b < count / 100);
    assert.equal(Object.keys(values).length, width - 2);
    assert.ok(Object.values(values).every(value => value === b));
    assert.equal(seen.has(a * (count / 100) + b), false);
    seen.add(a * (count / 100) + b);
   }
   assert.equal(seen.size, count);
  });
 });
}

test('Local equality JOIN still rejects duplicate keys under a one-to-one assertion', async t => {
 await withEqualityJoin(t, {count: 100, width: 2, cardinality: 'one_to_one', duplicate: true}, async (run, state) => {
  assert.equal(state.status, 'failed');
  assert.equal(state.result_available, false);
  assert.match(JSON.stringify(state.terminal_error), /duplicate|unique/iu);
  await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
 });
});

test('Local equality JOIN refuses excessive many-to-many output during execution', async t => {
 const retainedBytes = 96 * 1024 * 1024;
 await withEqualityJoin(t, {count: 1000, width: 2, duplicate: true}, async (run, state) => {
  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.result_available, false);
  assert.equal(state.control.physical_stop, 'confirmed');
  assert.equal(state.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
  const budget = /^Budget exceeded: phase=local_managed_advance; dimension=retained_bytes; requested_delta=(\d+); remaining=(\d+); policy=(\d+); unit=logical_bytes;/u.exec(state.terminal_error.message);
  assert.ok(budget, state.terminal_error.message);
  assert.ok(Number(budget[1]) > Number(budget[2]));
  assert.equal(Number(budget[3]), retainedBytes);
  await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
 }, {requestMemory: {retainedBytes, executionBytes: 512 * 1024 * 1024}});
});
