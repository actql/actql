import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import {prepareSourceNodeClient} from './fixtures/source-node-client.mjs';

const {open, connect} = await prepareSourceNodeClient({duckdb: false});
const {openInstalledRemoteHttpHost} = await import('../../packages/local-node/http-host.mjs');

function program({aliases=2, distinct=false, empty=false}={}) {
  const stageResults = distinct ? {
    keys:{from:'v',fields:['k']}, values:{from:'v',fields:['v']},
  } : {rows:{from:'v',fields:['k','v']}};
  return {version:'actql/0.1',id:'root-alias-routing',stages:[{id:'main',inputs:{},
    steps:[{as:'v',values:{schema:{k:{type:'number',nullable:false},v:{type:'number',nullable:true}},
      rows:empty?[]:[{k:1,v:2},{k:3,v:null}]}}],results:stageResults}],
    results:distinct?{keys:{from:{stage:'main',result:'keys'}},values:{from:{stage:'main',result:'values'}}}:
      Object.fromEntries(Array.from({length:aliases},(_,i)=>['answer'+i,{from:{stage:'main',result:'rows'}}]))};
}
async function fixture(body) {
  const root=await mkdtemp(join(tmpdir(),'actql-root-alias-'));
  const stateDir=join(root,'host');
  await adoptValuesHost(stateDir, {resultNames:['answer0','answer1','keys','values']});
  let db=await open({stateDir});
  try {await body(db,async()=>{await db.close();db=await open({stateDir});return db;});}
  finally {await db.close();await rm(root,{recursive:true,force:true});}
}
test('single-task root aliases use the general compiler while singleton stays usable',async()=>{
  await fixture(async db=>{
    for(const aliases of [1,2]) {
      const run=await db.start(program({aliases}));
      assert.equal((await run.wait()).status,'succeeded');
      for(let i=0;i<aliases;i++) assert.deepEqual(await run.result('answer'+i).all(),[{k:1,v:2},{k:3,v:null}]);
    }
  });
});
test('distinct Results from one task retain their own projections including empty rows',async()=>{
  await fixture(async db=>{
    for(const empty of [false,true]) {
      const run=await db.start(program({distinct:true,empty}));
      assert.equal((await run.wait()).status,'succeeded');
      assert.deepEqual(await run.result('keys').all(),empty?[]:[{k:1},{k:3}]);
      assert.deepEqual(await run.result('values').all(),empty?[]:[{v:2},{v:null}]);
    }
  });
});
test('alias Run reopens and original submission lookup returns the same retained Run',async()=>{
  await fixture(async(db,reopen)=>{
    const submissionRef=db.newSubmission({nonce:'root-alias-original'});
    const run=await db.start(program(),{submissionRef,attemptId:'root-alias-first'});
    assert.equal((await run.wait()).status,'succeeded');
    const ref=run.ref;
    db=await reopen();
    const attached=await db.attach(ref);
    assert.equal((await attached.wait()).status,'succeeded');
    assert.deepEqual(await attached.result('answer0').all(),await attached.result('answer1').all());
    const first=await db.lookupSubmission(submissionRef),second=await db.lookupSubmission(submissionRef);
    assert.deepEqual(first,second);
    assert.equal(first.kind,'ready');
    assert.deepEqual(first.admission.ref,ref);
  });
});

test('lost multi-result submit reply is looked up without resubmitting the Run',async()=>{
  const root=await mkdtemp(join(tmpdir(),'actql-alias-lost-reply-'));
  const stateDir=join(root,'host');
  const trust=getCACertificates('default');
  let starts=0,submits=0,loseReply=true,client,host,server;
  try {
    const accountPath=await adoptValuesHost(stateDir, {configuredHttps:true, resultNames:['answer0','answer1']});
    const account=await readFile(accountPath);
    host=await openInstalledRemoteHttpHost({directory:stateDir,
      authenticate:header=>header==='Bearer fixture-token'?'operator':undefined,
      authorization:{
        principal:'operator', connection:'cli', realization:'source-free-values',
        currentAccount:principal=>principal==='operator'?account:undefined,
        observe(name){if(name==='physical_start_reserved')starts++;},
      }});
    const {key,cert,ca}=await fixtureCertificates(root);
    setDefaultCACertificates([...trust,ca.toString('utf8')]);
    server=createServer({key,cert},(request,response)=>{
      if(request.url.endsWith('/submit-intent')) {
        submits++;
        if(loseReply) {loseReply=false;response.end=()=>{response.destroy();return response;};}
      }
      return host.handler(request,response);
    });
    await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
    client=await connect({mode:'remote',endpoint:`https://127.0.0.1:${server.address().port}/`,token:'fixture-token',durability:'durable'});
    const submissionRef=client.newSubmission({nonce:'lost-alias-original'});
    await assert.rejects(client.start(program(),{submissionRef,attemptId:'lost-alias-first'}),
      error=>error.code==='SubmissionUnknown');
    const lookup=await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind,'ready');
    const run=await client.attach(lookup.admission.ref);
    assert.equal((await run.wait()).status,'succeeded');
    assert.deepEqual(await run.result('answer0').all(),await run.result('answer1').all());
    assert.deepEqual(await client.lookupSubmission(submissionRef),lookup);
    assert.equal(submits,1,'lookup must not retry physical submission');
    assert.equal(starts,1,'reply loss must not claim a second execution for the aliased Result');
  } finally {
    await client?.close();
    if(server){server.closeAllConnections();await new Promise(resolve=>server.close(resolve));}
    await host?.close();
    setDefaultCACertificates(trust);
    await rm(root,{recursive:true,force:true});
  }
});
