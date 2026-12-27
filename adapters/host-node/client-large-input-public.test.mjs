import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import assert from 'node:assert/strict';
import {before,test} from 'node:test';
import {mkdtemp,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {setTimeout as delay} from 'node:timers/promises';
import {join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {verifyLocalSourceRuntime,assertSourceRuntimeReceiptCurrent} from '../../scripts/verify-local-source-runtime.mjs';
import {registerPublicNestResult} from './client-public-nest.fixture.mjs';
import {registerLocalConcurrentSubmission} from './client-concurrent-submission.fixture.mjs';

const root=fileURLToPath(new URL('../../',import.meta.url));
let open,coherence;
before(async()=>{
  coherence=await verifyLocalSourceRuntime(root);
  ({open}=await import('../../packages/node/index.mjs'));
});
registerPublicNestResult(() => open);
registerLocalConcurrentSubmission(new URL('../../packages/node/index.mjs', import.meta.url).href, adoptValuesHost);
function fixture(width,count){
 const fields=Array.from({length:width},(_,i)=>`v${i}`);
 const rows=Array.from({length:count},(_,r)=>Object.fromEntries(fields.map((name,c)=>[name,r+c])));
 return {rows,program:{version:'actql/0.1',id:'static-limit-acceptance',stages:[{id:'main',inputs:{},steps:[{as:'v',values:{schema:Object.fromEntries(fields.map(name=>[name,{type:'number',nullable:false}])),rows}}],results:{rows:{from:'v',fields}}}],results:{answer0:{from:{stage:'main',result:'rows'}}}}};
}
for(const [width,count] of [[1,1],[100,99],[100,100],[101,1]]){
 test(`ordinary public Values ${width}x${count} publishes exact rows and closes`,async()=>{
  const {program,rows}=fixture(width,count);
  if(width===100&&count===99)assert.equal(Buffer.byteLength(JSON.stringify(program)),98034);
  const directory=await mkdtemp(join(tmpdir(),'actql-public-input-'));
  let db=await open({stateDir:directory});
  let completed=false;
  try{
   const run=await db.start(program);
   const observed=await run.wait({signal:AbortSignal.timeout(60000)});
   assert.equal(observed.status,'succeeded',JSON.stringify(observed));
   assert.deepEqual(await run.result('answer0').all(),rows);
   console.log(JSON.stringify({width,count,readbackRows:rows.length,status:observed}));
   // Publication may precede physical cleanup; Host close is the lifecycle barrier.
   const ref=run.ref;
   await db.close();db=undefined;
   db=await open({stateDir:directory});
   const restored=await db.attach(ref);
   const final=await restored.status();
   assert.equal(final.control.physical_stop,'confirmed',JSON.stringify(final));
   assert.deepEqual(await restored.result('answer0').all(),rows);
   completed=true;
  }finally{
   if(db)await db.close();
   assertSourceRuntimeReceiptCurrent(coherence);
   // Keep failing evidence; successful tests leave no persistent user data.
   if(completed)await rm(directory,{recursive:true,force:true});
  }
 });
}

test('ordinary public Values refuses a submission beyond the configured Request budget before starting', async () => {
 const scratch = await mkdtemp(join(tmpdir(), 'actql-public-input-budget-'));
 const directory = join(scratch, 'host');
 const {program} = fixture(100, 1500);
 let starts = 0;
 await adoptValuesHost(directory, {resultNames: ['answer0'],
  requestMemory: {retainedBytes: 512 * 1024 * 1024, executionBytes: 64 * 1024 * 1024}});
 const db = await open({stateDir: directory, installation: {
  authorization: {observe(operation) {if (operation === 'physical_start_reserved') starts++;}},
 }});
 let completed = false;
 try {
  const submissionRef = db.newSubmission();
  await assert.rejects(db.start(program, {submissionRef}), error => {
   assert.equal(error.code, 'SubmissionUnknown');
   assert.equal(error.cause?.code, 'ClientRequestTooLarge');
   return true;
  });
  assert.equal((await db.lookupSubmission(submissionRef)).kind, 'unresolvable');
  assert.equal(starts, 0);
  completed = true;
 } finally {
  await db.close();
  assertSourceRuntimeReceiptCurrent(coherence);
  if (completed) await rm(scratch, {recursive: true, force: true});
 }
});

test('Node Local JOIN uses byte capacity and honors authored output bounds', async () => {
 const directory = await mkdtemp(join(tmpdir(), 'actql-relation-capacity-'));
 const {createHostObservationConnection} = await import('@actql/local-node/observation');
 const observation = createHostObservationConnection({deliver() {}});
 const db = await open({stateDir: directory, installation: {observation}});
 let completed = false;
 try {
  const {relationCountCapacityProgram, relationExecutionByteCapacityProgram} =
   await import('../../scripts/fixtures/relation-count-capacity.mjs');
  const start = program => db.startSource(JSON.stringify(program), {format: 'json'});
  const small = await start(relationCountCapacityProgram(1));
  assert.equal((await small.wait({signal: AbortSignal.timeout(60000)})).status, 'succeeded');
  assert.deepEqual(await small.result('answer').all(), [{payload: 'x'}]);
  const runs = [{run: small, failure: undefined}];
  const rejections = [
   [relationExecutionByteCapacityProgram(), 'ACTQL_E_EXECUTION_LIMIT',
    /^Budget exceeded:.*dimension=execution_bytes;.*policy=536870912; unit=logical_bytes;/u],
   [relationCountCapacityProgram(1, 1000), 'ACTQL_E_UNPUBLISHED_RUN', /cause=rows\.row_limit\./u],
  ];
  for (const [program, code, message] of rejections) {
   const attempted = await start(program);
   const state = await attempted.wait({signal: AbortSignal.timeout(60000)});
   assert.equal(state.status, 'failed');
   assert.equal(state.result_available, false);
   assert.equal(state.terminal_error?.code, code);
   assert.match(state.terminal_error.message, message);
   runs.push({run: attempted, failure: state.terminal_error});
  }
  // A terminal result can be published while its physical release still runs.
  const signal = AbortSignal.timeout(60000);
  for (const {run, failure} of runs) {
   let status = await run.status({signal});
   while (status.control.physical_stop !== 'confirmed') {
    await delay(10, undefined, {signal});
    status = await run.status({signal});
   }
   assert.deepEqual(status.terminal_error, failure);
  }
  completed = true;
 } finally {
  await db.close();
  assertSourceRuntimeReceiptCurrent(coherence);
  if (completed) await rm(directory, {recursive: true, force: true});
 }
});

test('Node Local equal-key JOIN publishes 10,000 rows and reaches its 50,000th match', async () => {
 const directory = await mkdtemp(join(tmpdir(), 'actql-equality-capacity-'));
 const {assertRelationEqualityRows, relationEqualityCapacityProgram} =
  await import('../../scripts/fixtures/relation-count-capacity.mjs');
 const db = await open({stateDir: directory});
 let completed = false;
 try {
  for (const count of [10000, 50000]) {
   const run = await db.startSource(JSON.stringify(relationEqualityCapacityProgram(count)), {format: 'json'});
   const status = await run.wait({signal: AbortSignal.timeout(60000)});
   assert.equal(status.status, 'succeeded', JSON.stringify(status));
   assertRelationEqualityRows(await run.result('answer').all(), count);
  }
  completed = true;
 } finally {
  await db.close();
  assertSourceRuntimeReceiptCurrent(coherence);
  if (completed) await rm(directory, {recursive: true, force: true});
 }
});
