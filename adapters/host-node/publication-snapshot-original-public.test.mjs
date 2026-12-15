import assert from 'node:assert/strict';
import test, {before} from 'node:test';
import {registerHooks} from 'node:module';
import {createHash} from 'node:crypto';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {verifyLocalSourceRuntime, assertSourceRuntimeReceiptCurrent} from '../../scripts/verify-local-source-runtime.mjs';
import {checked} from '../host-common/runtime-result.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));
const hookName = 'actql.test.snapshot-original';
const hookKey = Symbol.for(hookName);
let open, coherence, loader;

before(async () => {
  coherence = await verifyLocalSourceRuntime(root);
  const target = new URL('../../packages/local-node/adapters/host-common/runtime-captured-publication-control.mjs', import.meta.url);
  const original = new URL(target);
  original.searchParams.set('original', 'publication-owner-test');
  loader = registerHooks({load(url, context, next) {
    const loaded = next(url, context);
    if (url !== target.href) return loaded;

    const source = `
      import {createCapturedPublicationControls as original} from ${JSON.stringify(original.href)};
      export function createCapturedPublicationControls(moon, ports) {
        const controls = original(moon, ports);
        const admit = controls.snapshotControls.admitCompletedResultSnapshot;
        return {...controls, snapshotControls: {...controls.snapshotControls,
          admitCompletedResultSnapshot(output, limits, signal, publication, artifact) {
            return globalThis[Symbol.for(${JSON.stringify(hookName)})].admit(
              moon, admit, output, limits, signal, publication, artifact);
          },
        }};
      }
    `;
    console.log(JSON.stringify({testInstrumentation: 'snapshot-original-negative', path: target.href,
      originalSha256: createHash('sha256').update(loaded.source).digest('hex'),
      instrumentedSha256: createHash('sha256').update(source).digest('hex')}));
    return {...loaded, source};
  }});
  ({open} = await import('../../packages/node/index.mjs'));
});

// Actual Core originals from two simultaneous public submissions. The loader
// inserts only a test-owned scheduling/fault boundary; it cannot fabricate a
// successful issuer or alter original guards. This is an instrumented negative
// regression, separate from the unmodified public acceptance suite.
test('two live equal-CID outputs cannot cross original publication owners', {timeout:60000}, async()=>{
 const stateDir=await mkdtemp(join(tmpdir(),'actql-snapshot-original-'));
 let db=await open({stateDir}),success=false,first,releaseFirst;
 const held=new Promise(resolve=>{releaseFirst=resolve;});let calls=0,foreignRejected=0;
 globalThis[hookKey] = {
   async admit(moon, admit, output, limits, signal, publication, artifact) {
     calls++;
     assert.ok(publication, 'the public Run must reach managed snapshot registration');
     assert.ok(artifact, 'registration receives the artifact issued by the completed output');
     const schema = checked(moon.strategyHostOutputExportResultSchemaCid(output));
     const relation = checked(moon.strategyHostOutputExportLogicalRelationCid(output));
     if (first === undefined) {
       const admitted = admit(output, limits, signal, publication, artifact);
       first = {publication, output, artifact, schema, relation, admitted};
       const snapshot = await admitted;
       await held;
       return snapshot;
     }
     try {
       await first.admitted;
       assert.notEqual(publication, first.publication);
       assert.notEqual(output, first.output);
       assert.equal(schema, first.schema);
       assert.equal(relation, first.relation);
       await assert.rejects(admit(first.output, limits, signal, publication, first.artifact),
         {code: 'MoonBitHostFailure'}, 'equal schema and relation CIDs do not grant original Run authority');
       foreignRejected++;
       // The refusal must leave this owner's original Result occurrence available.
       return await admit(output, limits, signal, publication, artifact);
     } finally {
       releaseFirst();
     }
   },
 };
 try{
  const count=1000;
  const program={version:'actql/0.1',id:'snapshot-original',stages:[{id:'main',inputs:{},steps:[{as:'v',values:{schema:{x:{type:'number',nullable:false}},rows:Array.from({length:count},(_,x)=>({x}))}}],results:{rows:{from:'v',fields:['x']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}};
  const runs=await Promise.all([db.start(program),db.start(program)]);
  const outcomes=await Promise.all(runs.map(run=>run.wait({signal:AbortSignal.timeout(30000)})));
  assert.deepEqual(outcomes.map(value=>value.status),['succeeded','succeeded']);
  assert.equal(calls,2);assert.equal(foreignRejected,1);
  for(const run of runs)assert.deepEqual(await run.result('answer').all(),Array.from({length:count},(_,x)=>({x})));
  await db.close();db=undefined;success=true;
 }finally{
  releaseFirst();
  try{if(db)await db.close();}finally{delete globalThis[hookKey];loader?.deregister();}
  assertSourceRuntimeReceiptCurrent(coherence);
  if(success)await rm(stateDir,{recursive:true,force:true});
 }
});
