import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {mkdir, mkdtemp, readFile, rename, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath, pathToFileURL} from 'node:url';

const [mode, selection, rawConsumer, root, expectedSha, rawReceipts] = process.argv.slice(2);
assert(['run', 'prepare', 'sdk', 'cold'].includes(mode));
assert(['jn2', 'jn4'].includes(selection));
const consumer = resolve(rawConsumer);
const load = path => import(pathToFileURL(path).href);
const packageDir = (...parts) => join(consumer, 'node_modules', ...parts);
const cliPackage = packageDir('actql');
const nativeRoot = packageDir('@actql', 'cli-linux-x64-gnu');
const localRoot = packageDir('@actql', 'local-node');
const signer = /^sha256:[0-9a-f]{64}$/;
const rows = 100_000;
const joinCase = selection === 'jn2';
const wideText = 'x'.repeat(210);
const expectedRow = i => joinCase
  ? {u:String(i), a:String(2*i+1), b:String(3*i+2)}
  : {id:String(i), payload:wideText};
const oracle = joinCase ? {
  inputBytes:[1233339,1251859],
  inputSha:['eba2e68cbc90785d69a430e791a22b91a536b4dea0e359588565cd82f2fc1118',
    '6843d3312a46513ffa33353521b9339983b5950defde491c6a3240ede06b8e73'],
  rowsSha:'54583a8c9e2fdc550e7b15da7f925a27f5de3ab24626dcc360df246717c6642b',
} : {
  inputBytes:[21688901],
  inputSha:['fae335e54af39ec486b30d0a03abf6e9095950c7a7a9236f140417dc4c021095'],
  rowsSha:'228bca5107573f370662902a627fc658e5817487e263e98498f6f909b5a2c16e',
};
const sql = joinCase
  ? 'SELECT l.u AS u, l.a AS a, r.b AS b FROM local.records AS l JOIN local.lookup_rows AS r ON l.u = r.u ORDER BY l.u\n'
  : 'SELECT id, payload FROM local.records ORDER BY id\n';
const json = value => JSON.stringify(value) + '\n';
const sha = value => createHash('sha256').update(value).digest('hex');
const emit = (phase, data={}) => console.log(JSON.stringify({
  case:selection, phase, time:new Date().toISOString(), pid:process.pid, ...data,
}));
const body = async name => JSON.parse(await readFile(name, 'utf8'));
function assertRows(result) {
  assert.equal(result.length, rows);
  const digest = createHash('sha256');
  for (let index=0; index<rows; index++) {
    const expected = expectedRow(index);
    assert.equal(Object.keys(result[index]).length, Object.keys(expected).length, 'Result width');
    const row = Object.fromEntries(Object.keys(expected).map(key => [key, String(result[index][key])]));
    assert.deepEqual(row, expected, 'Result row and order at ' + index);
    digest.update(json(row));
  }
  assert.equal(digest.digest('hex'), oracle.rowsSha);
}
function stateFields(state) {
  return {runId:state.run_id, revision:state.control?.revision ?? state.revision, status:state.status,
    physicalStop:state.control?.physical_stop};
}
function confirmed(state) {
  assert.equal(state.status, 'succeeded');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.match(state.run_id, signer);
}
function readRecords(project, action) {
  const db = new DatabaseSync(join(project,'.actql/state/client.sqlite3'), {readOnly:true});
  try { return action(db); } finally { db.close(); }
}
function binding(project, ref) {
  assert.match(ref.runDefinitionCid, signer);
  return readRecords(project, db => {
    const matches = db.prepare("SELECT record_key,body FROM actql_records WHERE namespace='publication_contract'").all()
      .map(({record_key,body})=>({record_key,...JSON.parse(Buffer.from(body).toString('utf8'))}))
      .filter(row=>row.version==='actql-durable-result-binding/0.1' && row.run_definition_cid===ref.runDefinitionCid);
    assert.equal(matches.length,1,'One durable binding for main');
    const [x] = matches;
    const identity = {bindingCid:x.record_key, logicalResultCid:x.logical_result_cid,
      resultDefinitionCid:x.result_definition_cid, materialGenerationCid:x.material_generation_cid};
    for (const id of Object.values(identity)) assert.match(id,signer);
    return identity;
  });
}
function activity(project) {
  return readRecords(project, db => db.prepare(
    "SELECT namespace,record_key,revision,body FROM actql_records WHERE namespace IN ('client_run_execution_decisions','public_index','publication_contract') OR namespace LIKE 'credential_%' ORDER BY namespace,record_key")
    .all().map(({namespace,record_key,revision,body})=>[namespace,record_key,revision,sha(body)]));
}
function authenticCohort() {
  assert.equal(process.platform,'linux');
  assert.equal(process.arch,'x64');
  assert.equal(process.version,'v22.22.0');
  assert.match(expectedSha,/^[a-f0-9]{40}$/);
  const receiptDir = resolve(rawReceipts);
  const receipts=JSON.parse(readFileSync(join(receiptDir,'official-digests.json'),'utf8'));
  assert.equal(receipts.sha,expectedSha);
  const readArtifactExact = (filename, member, installed) => {
    const name = Object.keys(receipts.packageDigests).filter(name=>filename.test(name));
    assert.equal(name.length,1);
    const tar = join(receiptDir,'tarballs',name[0]);
    assert.equal(sha(readFileSync(tar)),receipts.packageDigests[name[0]]);
    const original = execFileSync('tar',['-xOf',tar,'package/'+member],{timeout:30_000,maxBuffer:130*1024*1024});
    assert.equal(sha(readFileSync(installed)),sha(original));
    return sha(original);
  };
  const binarySha=readArtifactExact(/^actql-cli-linux-x64-gnu-[0-9]/,'bin/actql-native-client',join(nativeRoot,'bin/actql-native-client'));
  const abi = '_build/js/release/build/client_values_host_abi/client_values_host_abi.js';
  const abiSha=readArtifactExact(/^actql-local-node-[0-9]/,abi,join(localRoot,abi));
  const cliEntrySha=readArtifactExact(/^actql-[0-9]/,'bin/actql.mjs',join(cliPackage,'bin/actql.mjs'));
  const nodeEntrySha=readArtifactExact(/^actql-node-[0-9]/,'index.mjs',packageDir('@actql','node','index.mjs'));
  const sdkRuntime='internal/client-observation.generated.mjs';
  const sdkRuntimeSha=readArtifactExact(/^actql-sdk-[0-9]/,sdkRuntime,packageDir('@actql','sdk',sdkRuntime));
  emit('cohort',{sha:expectedSha, workflowRun:receipts.run, binarySha, abiSha, cliEntrySha, nodeEntrySha, sdkRuntimeSha});
  return binarySha;
}
async function worker() {
  const project = resolve(root);
  let starts=0, credentials=0;
  const signal = AbortSignal.timeout(150_000);
  const require = createRequire(join(consumer,'package.json'));
  const {connect} = await load(require.resolve('@actql/node'));
  const client = await connect({mode:'local',durability:'durable',installation:{
    directory:join(project,'.actql'),
    resolveSourceSecret(){credentials++;throw new Error('Unexpected Project CSV credential');},
    authorization:{observe(event){if(event==='physical_start_reserved') starts++;}},
  }});
  try {
    if(mode==='sdk') {
      const verdict=(await client.check(sql,{kind:'text',format:'sql',scope:'bound_input'})).report.verdict;
      emit('sdk-check',{verdict});
      assert.equal(verdict,'verified');
      const submissionRef=client.newSubmission({nonce:selection+'-sdk-default'});
      await writeFile(join(project,'sdk-submission.json'),json({submissionRef,producerPid:process.pid}),{flag:'wx'});
      const run=await client.startSource(sql,{format:'sql',submissionRef,signal});
      const terminal=await run.wait({until:'terminal',signal});
      emit('sdk-terminal',{state:stateFields(terminal),starts,credentials});
      confirmed(terminal);
      assertRows(await run.result('main').all({signal}));
      assert.equal(credentials,0);
      await writeFile(join(project,'sdk-success.json'),json({
        entry:'sdk', producerPid:process.pid, submissionRef, ref:run.ref, state:stateFields(terminal),
      }),{flag:'wx'});
    } else {
      for(const origin of await body(join(project,'replay.json'))){
        assert.notEqual(process.pid,origin.producerPid);
        const lookup=await client.lookupSubmission(origin.submissionRef,{signal});
        assert.equal(lookup.kind,'ready');
        assert.deepEqual(lookup.admission.ref,origin.ref);
        const run=await client.attach(origin.ref,{signal});
        assert.deepEqual(run.ref,origin.ref);
        assert.deepEqual(stateFields(await run.status({signal})),origin.state);
        assertRows(await run.result('main').all({signal}));
        assert.equal(starts,0);
        assert.equal(credentials,0);
        emit('cold-result',{entry:origin.entry, producerPid:origin.producerPid, rows,
          rowsSha:oracle.rowsSha, state:origin.state, starts, credentials,
          identity:binding(project,run.ref)});
      }
    }
  } finally {
    await client.close();
    emit(mode+'-close',{starts, credentials});
  }
}
async function run() {
  const binarySha=authenticCohort();
  const native = await body(join(nativeRoot,'artifact.json'));
  const sdk = await body(join(localRoot,'_build/local-runtime/artifact.json'));
  for(const artifact of [native,sdk]) {
    assert.equal(artifact.sourceSha,expectedSha);
    assert.equal(artifact.platform,'linux-x64-gnu');
    assert.equal(artifact.binarySha256,binarySha);
  }
  assert.equal(native.localRuntime.sha256,sdk.localRuntime.sha256);
  const project = await mkdtemp(join(resolve(root),selection+'-project-'));
  const config = join(project,'actql.config.json');
  const directory = join(project,'.actql');
  const tables = joinCase
    ? {records:{path:'records.csv',columns:{u:'int64',a:'int64'},key:['u']},
        lookup_rows:{path:'lookup.csv',columns:{u:'int64',b:'int64'},key:['u']}}
    : {records:{path:'records.csv',columns:{id:'int64',payload:'string'},key:['id']}};
  const home=join(project,'home');
  await mkdir(home,{mode:0o700});
  await mkdir(join(project,'data'),{mode:0o700});
  const values = Array.from({length:rows},(_,index)=>expectedRow(index));
  const csv = joinCase
    ? ['u,a\n'+values.map(row=>[row.u,row.a].join(',')).join('\n')+'\n',
      'u,b\n'+values.map(row=>[row.u,row.b].join(',')).join('\n')+'\n']
    : ['id,payload\n'+values.map(row=>[row.id,row.payload].join(',')).join('\n')+'\n'];
  const sources = Object.values(tables).map(t=>join(project,'data',t.path));
  assert.deepEqual(csv.map(str=>Buffer.byteLength(str)),oracle.inputBytes);
  assert.deepEqual(csv.map(sha),oracle.inputSha);
  await Promise.all([...sources.map((path,index)=>writeFile(path,csv[index])),
    writeFile(join(project,'query.sql'),sql),
    writeFile(config,json({version:'actql-config/0.1',connectors:'./connectors.json',
      model_tasks:'./model-tasks.json',state_dir:'./.actql'})),
    writeFile(join(project,'connectors.json'),json({version:'actql-connectors/0.1',
      connections:{local:{connector:'local',root:'./data',tables}}})),
    writeFile(join(project,'model-tasks.json'),json({version:'actql-model-tasks/0.1',tasks:{},providers:{}})),
  ]);
  const {projectInitialAdoptionArguments} = await load(join(cliPackage,'lib/project-scaffold.mjs'));
  const {installedLocalRuntimeEnvironment} = await load(join(cliPackage,'lib/local-runtime.mjs'));
  const runtime = installedLocalRuntimeEnvironment({root:nativeRoot, metadata:native.localRuntime,
    expected:{sourceSha:expectedSha,platform:native.platform,localRuntimeSha256:native.localRuntime.sha256},
    platformFacts:{glibc:process.report.getReport().header.glibcVersionRuntime},environment:{}});
  const env={...process.env,HOME:home,...runtime};
  const local=['--mode','local','--config',config,'--state-dir',directory];
  const prefix=[join(cliPackage,'bin/actql.mjs')];
  const cli = (phase,args) => {
    const start=performance.now();
    const result=spawnSync(process.execPath,[...prefix,...args],{
      cwd:project,env,timeout:120_000,encoding:'utf8',maxBuffer:32*1024*1024,
    });
    emit(phase,{childPid:result.pid,elapsedMs:Math.round(performance.now()-start),status:result.status,
      signal:result.signal,error:result.error?.code,stderr:result.stderr?.trim().slice(0,2000)});
    assert.equal(result.status,0,phase);
    return result;
  };
  const child = (entry) => execFileSync(process.execPath,
    ['--experimental-sqlite',fileURLToPath(import.meta.url),entry,selection,consumer,project],{
      cwd:project,env,timeout:180_000,stdio:'inherit',
    });
  emit('fixture',{project,rows,...oracle});
  if(mode==='prepare') return;
  if(mode==='prepare') return;
  if(mode==='prepare') return;
  cli('adopt',[...projectInitialAdoptionArguments({configuration:config,stateDirectory:directory}),'--json']);
  const originals=[];
  const failures=[];
  try {
    const check=JSON.parse(cli('cli-check',[...local,'check','--format','sql','--program-file','query.sql','--json']).stdout);
    assert.equal(check.report.verdict,'verified');
    const nonce=selection+'-native-default';
    const submissionRef=JSON.parse(cli('cli-reference',[...local,'new-submission','--request-id',nonce]).stdout);
    await writeFile(join(project,'cli-submission.json'),json(submissionRef),{flag:'wx'});
    const submitted=cli('cli-run',[...local,'run','--format','sql','--program-file','query.sql','--json',
      '--submission-ref-file','cli-submission.json','--operation-attempt-id',nonce]);
    const state=JSON.parse(submitted.stdout);
    emit('cli-terminal',{state:stateFields(state)});
    confirmed(state);
    const lookup=JSON.parse(cli('cli-lookup',[...local,'lookup-submission','--submission-ref-file','cli-submission.json']).stdout);
    assert.equal(lookup.phase,'ready');
    const initial=cli('cli-result',[...local,'result',state.run_id,'--result','main','--format','jsonl']);
    assertRows(initial.stdout.trimEnd().split('\n').map(line=>JSON.parse(line)));
    originals.push({entry:'cli',producerPid:submitted.pid,submissionRef,ref:lookup.ref,state:stateFields(state)});
  } catch(error) { failures.push(error);emit('cli-blocked',{error:String(error)}); }
  try {
    child('sdk');
    originals.push(await body(join(project,'sdk-success.json')));
  } catch(error) { failures.push(error);emit('sdk-blocked',{error:String(error)}); }
  if(originals.length){
    const ids=originals.map(origin=>binding(project,origin.ref));
    if(ids.length===2) assert.equal(ids[0].logicalResultCid,ids[1].logicalResultCid);
    emit('published',{states:originals.map(({entry,state})=>({entry,state})),identities:ids,rows,rowsSha:oracle.rowsSha});
    const before=activity(project);
    const held=[];
    try {
      for(const source of sources){
        await rename(source,source+'.withheld');
        held.push(source);
      }
      await writeFile(join(project,'replay.json'),json(originals),{flag:'wx'});
      child('cold');
      assert.deepEqual(activity(project),before);
      assert.deepEqual(originals.map(origin=>binding(project,origin.ref)),ids);
    } finally {
      for(const source of held) await rename(source+'.withheld',source);
    }
  }
  if(failures.length) throw new AggregateError(failures,'File scale publication did not complete');
  emit('verified',{origins:originals.map(o=>o.entry), rows, rowsSha:oracle.rowsSha});
}

if(mode==='run' || mode==='prepare') await run();
else await worker();
