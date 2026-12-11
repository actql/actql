import assert from 'node:assert/strict';
import test, {before} from 'node:test';
import {registerHooks} from 'node:module';
import {createHash} from 'node:crypto';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import ts from 'typescript';
import {verifyLocalSourceRuntime, assertSourceRuntimeReceiptCurrent} from '../../scripts/verify-local-source-runtime.mjs';
const root=fileURLToPath(new URL('../../',import.meta.url));
const hookKey=Symbol.for('actql.test.validation-close');
// Keep the barrier on the typed Core handle. The held advance uses a smaller
// test budget so the real validation is still in progress at the barrier.
function instrumentValidation(source) {
 const script=ts.createSourceFile('runtime-publication-validation-control.mjs',source,ts.ScriptTarget.Latest,true);
 const points=new Map([
  ['clientProgramAdvanceValidation',{method:'afterAdvance',wait:'await '}],
  ['clientProgramCancelValidation',{method:'afterCancel',wait:''}],
 ]);
 const edits=[];
 function visit(node) {
  if(ts.isCallExpression(node)&&ts.isPropertyAccessExpression(node.expression)) {
   const name=node.expression.name.text;
   if(points.has(name)) {
    const point=points.get(name);
    points.delete(name);
    const handle=node.arguments[0];
    assert(ts.isIdentifier(handle),`typed validation handle for ${name}`);
    let statement=node.parent;
    while(!ts.isStatement(statement))statement=statement.parent;
    const args=[handle.text];
    if(point.method==='afterAdvance') {
     assert(ts.isVariableStatement(statement),'typed validation advance progress statement');
     const [progress]=statement.declarationList.declarations;
     assert(progress&&ts.isIdentifier(progress.name),'typed validation advance progress binding');
     args.push(progress.name.text);
     const quantum=node.arguments[1];
     assert(ts.isIdentifier(quantum),'typed validation quantum binding');
     edits.push([quantum.getStart(script),quantum.end,
      `(requireCurrent === undefined ? ${quantum.text} : globalThis[Symbol.for('actql.test.validation-close')].advanceQuantum(${quantum.text}))`]);
    }
    edits.push([statement.end,statement.end,`
if (requireCurrent !== undefined) ${point.wait}globalThis[Symbol.for('actql.test.validation-close')].${point.method}(${args.join(', ')});`]);
   }
  }
  ts.forEachChild(node,visit);
 }
 visit(script);
 assert.deepEqual([...points.keys()],[],'typed validation advance and cancellation');
 for(const [start,end,text] of edits.sort(([left],[right])=>right-left)) {
  source=source.slice(0,start)+text+source.slice(end);
 }
 return source;
}

let open,coherence,loader;
before(async()=>{
 coherence=await verifyLocalSourceRuntime(root);
 const target=new URL('../../packages/local-node/adapters/host-common/runtime-publication-validation-control.mjs',import.meta.url).href;
 loader=registerHooks({load(url,context,next){
  const loaded=next(url,context);if(url!==target)return loaded;
  const original=String(loaded.source);
  const source=instrumentValidation(original);
  console.log(JSON.stringify({testInstrumentation:'validation-close-negative',path:target,originalSha256:createHash('sha256').update(original).digest('hex'),instrumentedSha256:createHash('sha256').update(source).digest('hex')}));
  return {...loaded,source};
 }});
 ({open}=await import('../../packages/node/index.mjs'));
});

// Instrumented public publication pauses the actual validator after a
// nonfinal step. Its currentness checks, reservations and verdict stay live.
test('ordinary Local close waits for Store-held retained validator cancellation', {timeout:60000}, async()=>{
 const stateDir=await mkdtemp(join(tmpdir(),'actql-validation-close-'));
 let db=await open({stateDir}),success=false,release,reached,selected,selectedProgress,bindingQuantum,armed=true;
 const held=new Promise(resolve=>{release=resolve;});
 const barrier=new Promise(resolve=>{reached=resolve;});
 const events=[];
 globalThis[hookKey]={
  advanceQuantum(quantum){if(!armed)return quantum;bindingQuantum=quantum;return 1;},
  async afterAdvance(validation,progress){
   if(armed){armed=false;selected=validation;selectedProgress=progress;events.push('held');reached();await held;}
  },
  afterCancel(validation){if(validation===selected)events.push('cancelled');},
 };
 try{
  const count=1000;
  const program={version:'actql/0.1',id:'validation-close',stages:[{id:'main',inputs:{},steps:[{as:'v',values:{schema:{x:{type:'number',nullable:false}},rows:Array.from({length:count},(_,x)=>({x}))}}],results:{rows:{from:'v',fields:['x']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}};
  const expected=Array.from({length:count},(_,x)=>({x}));
  const run=await db.start(program),ref=run.ref;
  const waiting=run.wait({signal:AbortSignal.timeout(30000)}).then(value=>({value}),error=>({error}));
  await Promise.race([barrier,new Promise((_,reject)=>{const signal=AbortSignal.timeout(30000);signal.addEventListener('abort',()=>reject(new Error('Store-held retained validation barrier not reached')),{once:true});})]);
  console.log(JSON.stringify({validationBeforeClose:{bindingQuantum,budget:1,complete:selectedProgress[0],work:selectedProgress[1]}}));
  assert.equal(selectedProgress[0],false,'close must interrupt a nonfinal validation advance');
  assert.ok(selectedProgress[1]>0,'the original checker must have consumed work before close');
  let closed=false;
  const closing=db.close().then(()=>{closed=true;events.push('closed');return {};},error=>({error}));
  await Promise.resolve();await Promise.resolve();assert.equal(closed,false);
  assert.deepEqual(events,['held']);release();
  const closeOutcome=await closing;
  if(closeOutcome.error)assert.match(closeOutcome.error.code??closeOutcome.error.message,/CleanupPending|cleanup/i);
  await waiting;
  await db.close();db=undefined;
  assert.ok(events.includes('cancelled'),'the original typed checker finally must run');
  if(events.includes('closed'))assert.ok(events.indexOf('cancelled')<events.indexOf('closed'));
  // Resolve the original current-version state rather than inventing success or
  // absence. A committed Run must remain fully readable after reopen.
  db=await open({stateDir});
  const restored=await db.attach(ref),status=await restored.status();
  assert.equal(status.control.physical_stop,'confirmed');
  if(status.status==='succeeded')assert.deepEqual(await restored.result('answer').all(),expected);
  else assert.ok(['failed','cancelled'].includes(status.status),JSON.stringify(status));
  const subsequent=await db.start(program);
  assert.equal((await subsequent.wait({signal:AbortSignal.timeout(30000)})).status,'succeeded');
  assert.deepEqual(await subsequent.result('answer').all(),expected);
  await db.close();db=undefined;success=true;
 }finally{
  release();
  try{if(db)await db.close();}finally{delete globalThis[hookKey];loader?.deregister();}
  assertSourceRuntimeReceiptCurrent(coherence);
  if(success)await rm(stateDir,{recursive:true,force:true});
 }
});
