// Real Local driver composition with explicit Run/Content/native ports.
// No Account grant, actual FD, Common Reference or physical STORE is supplied.
// The outcome-shape case also consumes actual Common protocol admission;
// its receipt identifiers and response are fixture DATA, not a physical ACK.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {pathToFileURL} from 'node:url';
import {readFileSync} from 'node:fs';
import {parse, type AnyNode, type Identifier} from 'acorn';
import test from 'node:test';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {createLocalFileStoreDriver,LOCAL_STORE_LIMITS} from './installed-project-file-effects.mjs';

type Input = Parameters<typeof createLocalFileStoreDriver>[0];
type Driver = ReturnType<typeof createLocalFileStoreDriver>['driver'];
type Prepare = Parameters<Driver['prepareRequestChild']>[0];
type Send = Parameters<Driver['send']>[0];
type Recover = Parameters<Driver['recoverRequests']>[0];
type RecoverContent = Parameters<Driver['prepareRecoveredContentChild']>[0];
type Issue = Parameters<ReturnType<typeof createLocalFileStoreDriver>['site']['issueEffectGrant']>[0];
type Prepared = ReturnType<ReturnType<Driver['prepareRequestChild']>['prepare']>;
type Child = ReturnType<Driver['prepareRequestChild']>;
type Fixture = ReturnType<typeof fixture>;
type Installation = Partial<Pick<Input, 'bindingCid' | 'maxRecoveryBytes'>> & {rootPath?: string};
type CleanupFailure = Error & {code: string; cleanupPending: boolean; cleanupHandle: {status: unknown; retry: unknown}};

const cid=(digit: string)=>'sha256:'+digit.repeat(64);
const wire=(value: unknown)=>canonicalJson(value,{dataKeys:true});
function fixture(runBounds: Record<string, number> = {}, countLimits: Partial<Input['limits']> = LOCAL_STORE_LIMITS,
  installation: Installation = {}){
  const run=Object.freeze({}),binding=Object.freeze({});
  const resource=Object.freeze({$actql_ref:'resource',version:'actql-resource-ref/0.1',
    provider_namespace:'local',resource_kind:'file_collection',provider_identity_cid:cid('a'),
    authority_scope_cid:cid('b'),boundary_cid:cid('c'),identity_cid:cid('d')});
  const content=Object.freeze({$actql_ref:'content',identity_cid:cid('e')});
  const value={path:'out.jsonl',content:{...content}};
  const command={command_id:'command:local.local.files.store.v1',contract_cid:cid('f')};
  const member={kind:'command',resource:'files',command:{commandRef:command.command_id,
    commandCid:command.contract_cid}} as Prepare['member'];
  const limits={maxRequestBytes:LOCAL_STORE_LIMITS.maxRequestBytes,
    maxResponseBytes:LOCAL_STORE_LIMITS.maxResponseBytes,maxFileBytes:1024,...countLimits};
  const retainedLimits={...LOCAL_STORE_LIMITS,maxFileBytes:1024,...runBounds};
  let live=true,nativeCalls=0;
  const nativeFilesystem=Object.freeze(Object.fromEntries(['openFileRoot','openFileDirectory',
    'openRootFileWriter','fileRootCurrent','withFileRootWriter','withFileRootPublication','fileRootClose','withFileRootCleanup']
    .map(name=>[name,()=>{nativeCalls++;assert.fail('No native use before approved send');}])));
  const borrowed=Object.freeze({binding,current:()=>live,wire:()=>wire(content)});
  const contentOwner=Object.freeze({consumeContent(){assert.fail('No byte read before approved send');}}) as unknown as Prepare['contentOwner'];
  const unexpectedFileOperation=()=>assert.fail('No writer operation before approved send');
  const moon={clientWriteNodeRootFile:unexpectedFileOperation,clientCloseNodeRootFile:unexpectedFileOperation,
    clientPublishNodeRootFile:unexpectedFileOperation};
  const {driver,site}=createLocalFileStoreDriver({moon,entry:{connection:'local',rootPath:installation.rootPath??'/original/root',
    limits:{maxPathBytes:1024} as Input['entry']['limits']},target:{resourceWire:wire(resource)},command,bindingCid:installation.bindingCid??cid('1'),
    principalId:'reader',authorization:{configurationCid:cid('2')},assertCurrent(){},
    resources:{assertCurrent(original: object){assert.strictEqual(original,run);},limits(original: object){
      assert.strictEqual(original,run);return retainedLimits;}} as unknown as Input['resources'], limits,nativeFilesystem,
    ...(installation.maxRecoveryBytes===undefined?{}:{maxRecoveryBytes:installation.maxRecoveryBytes})});
  const selected=driver.describe({member,runOriginal:run,runInvocationCid:cid('3'),dispatchRequestCid:cid('4')});
  const prepare=(changes: Partial<Prepare> = {})=>driver.prepareRequestChild({member,runOriginal:run,value,
    selector:resource,current:selected,content:name=>{assert.equal(name,'content');return borrowed;},
    contentOwner,...changes});
  return{driver,site,run,member,selected,resource,value,prepare,contentOwner,
    retire(){live=false;},nativeCalls:()=>nativeCalls};
}

test('Local STORE retains original Content borrower and exact input before approval without I/O',async()=>{
  const f=fixture(),child=f.prepare(),prepared=child.prepare();
  f.value.path='changed';f.value.content.identity_cid=cid('9');
  const facts=f.driver.requestFacts(prepared.request);
  assert.equal(facts.value.path,'out.jsonl');assert.equal((facts.value.content as typeof f.value.content).identity_cid,cid('e'));
  assert.deepEqual(facts.target,f.resource);
  f.driver.recheckRequests({member:f.member,entries:[prepared],runOriginal:f.run});
  assert.equal(f.nativeCalls(),0);
  f.retire();
  assert.throws(()=>f.driver.recheckRequests({member:f.member,entries:[prepared],runOriginal:f.run}),
    {code:'OriginalEffectContentUnavailable'});
  assert.equal(await child.release(),true);assert.equal(child.status().pending,false);
  assert.throws(()=>f.driver.requestFacts(prepared.request),{code:'ForeignLocalStoreRequest'});
  await f.site.close();assert.equal(f.nativeCalls(),0);
});

test('Local STORE proves distinct portable targets from every retained request and preserves recovery footprint',async()=>{
  const f=fixture(),children: Child[] = [],entries: Prepared[] = [];
  try{
    for(let index=0;index<17;index++){
      const child=f.prepare({value:{...f.value,path:`nested/Member-${String(index).padStart(2,'0')}.jsonl`}});
      children.push(child);entries.push(child.prepare());
    }
    const footprint=f.driver.footprint({member:f.member,entries});
    assert.equal(footprint.kind,'exact_targets');
    assert.equal(footprint.provider_namespace,'local');
    const expected=Array.from({length:17},(_,index)=>'sha256:'+createHash('sha256')
      .update(`{"basename":"member-${String(index).padStart(2,'0')}.jsonl"}`).digest('hex'));
    assert.deepEqual(footprint.provider_object_identity_cids,expected);
    const saved=f.driver.recoveryEntry({entries});
    const restored=f.driver.recoverRequests({runOriginal:f.run,members:[f.member],
      body:{effects:[{changes:entries.map(()=>({}))}]},
      durable:{connectorRecovery:[{memberIndex:0,...saved}]},runInvocationCid:cid('3'),dispatches:[cid('4')]});
    assert.deepEqual(f.driver.footprint({member:f.member,entries:restored.requests[0].map(request=>({request}))}),footprint);
    assert.equal(f.nativeCalls(),0);
  }finally{for(const child of children)await child.release();await f.site.close();}
});

test('Local STORE conflict domains cannot manufacture independence with root or installation aliases',async()=>{
  const f=fixture(),other=fixture({},LOCAL_STORE_LIMITS,{rootPath:'/aliased/root',bindingCid:cid('9')});
  const children: Child[] = [];
  try{
    const capture=(owner: Fixture,path: string)=>{
      const child=owner.prepare({value:{...owner.value,path}});children.push(child);
      return owner.driver.footprint({member:owner.member,entries:[child.prepare()]});
    };
    const upper=capture(f,'dir/OUT.jsonl'),lower=capture(other,'other/out.jsonl');
    assert.equal(upper.provider_boundary_cid,lower.provider_boundary_cid);
    assert.equal(upper.resource_identity_scheme_cid,lower.resource_identity_scheme_cid);
    assert.deepEqual(upper.provider_object_identity_cids,lower.provider_object_identity_cids);
    for(const name of ['é.jsonl','e\u0301.jsonl','out.','OUT~1.JSON','out:alias','.actql-store-stage']){
      const opaque=capture(other,name);
      assert.equal(opaque.kind,'opaque');
      assert.equal(opaque.provider_boundary_cid,upper.provider_boundary_cid);
      assert.deepEqual(opaque.provider_object_identity_cids,[]);
    }
    const duplicate: Prepared[] = [];
    for(const path of ['one/out.jsonl','two/OUT.jsonl']){
      const child=f.prepare({value:{...f.value,path}});children.push(child);duplicate.push(child.prepare());
    }
    assert.equal(f.driver.footprint({member:f.member,entries:duplicate}).kind,'opaque');
    assert.throws(()=>other.driver.footprint({member:other.member,entries:duplicate}),{code:'ForeignLocalStoreRequest'});
    await children[0].release();
    assert.throws(()=>f.driver.footprint({member:f.member,entries:[{request:{}}]}),{code:'ForeignLocalStoreRequest'});
    assert.equal(f.nativeCalls()+other.nativeCalls(),0);
  }finally{for(const child of children)await child.release();await f.site.close();await other.site.close();}
});

test('Local STORE retained inventory reconstructs 101 rows across 17 definitions before any send',async()=>{
  const f=fixture({maxRows:1717,maxEffects:17},{}),children: Child[] = [],entries: Prepared[] = [];
  try{
    for(let index=0;index<101;index++){
      const child=f.prepare({value:{...f.value,path:`out-${index}.jsonl`}});
      children.push(child);entries.push(child.prepare());
    }
    const saved=f.driver.recoveryEntry({entries});
    const members=Array.from({length:17},(_,memberIndex)=>({...f.member,memberIndex}));
    const restored=f.driver.recoverRequests({runOriginal:f.run,members,
      body:{effects:members.map(()=>({changes:Array.from({length:101},()=>({}))}))},
      durable:{connectorRecovery:members.map(({memberIndex})=>({memberIndex,...saved}))},
      runInvocationCid:cid('3'),dispatches:members.map(()=>cid('4'))});
    assert.equal(restored.requests.length,17);
    for(const requests of restored.requests){
      assert.equal(requests.length,101);
      assert.equal(f.driver.requestFacts(requests[100]).value.path,'out-100.jsonl');
    }
    const narrow=fixture();
    assert.throws(()=>narrow.driver.recoverRequests({runOriginal:narrow.run,members,
      body:{effects:members.map(()=>({changes:[{}]}))},durable:{connectorRecovery:[]}} as unknown as Recover),
      {code:'InvalidLocalStoreRecovery'});
    await narrow.site.close();
    assert.equal(f.nativeCalls(),0);
  }finally{for(const child of children)await child.release();await f.site.close();}
});

test('Local STORE explicit driver count limits narrow larger retained Run inventory before recovery or send',async()=>{
  const f=fixture({maxRows:1717,maxEffects:17},{maxRows:2,maxEffects:2}),children: Child[] = [],entries: Prepared[] = [];
  try{
    for(let index=0;index<3;index++){
      const child=f.prepare({value:{...f.value,path:`policy-${index}.jsonl`}});
      children.push(child);entries.push(child.prepare());
    }
    const saved2=f.driver.recoveryEntry({entries:entries.slice(0,2)}),
      saved3=f.driver.recoveryEntry({entries});
    const member={...f.member,memberIndex:0};
    const recover=(count: number,saved: ReturnType<Driver['recoveryEntry']>,rows: number)=>{
      const members=Array.from({length:count},(_,memberIndex)=>({...member,memberIndex}));
      return f.driver.recoverRequests({runOriginal:f.run,members,
        body:{effects:members.map(()=>({changes:Array.from({length:rows},()=>({}))}))},
        durable:{connectorRecovery:members.map(({memberIndex})=>({memberIndex,...saved}))},
        runInvocationCid:cid('3'),dispatches:members.map(()=>cid('4'))});
    };
    const restored=recover(2,saved2,2);
    assert.equal(restored.requests.length,2);
    assert.equal(restored.requests[0].length,2);
    assert.throws(()=>recover(1,saved3,3),{code:'InvalidLocalStoreRecovery'});
    assert.throws(()=>recover(3,saved2,2),{code:'InvalidLocalStoreRecovery'});
    // Count admission still supplies no Account grant. The accepted two-row
    // prefix reaches the unchanged authorization gate, before any native use.
    for(const request of restored.requests[0])await assert.rejects(
      f.driver.send({member,request,current:restored.currents[0],runOriginal:f.run} as Send),
      {code:'ForeignLocalStoreUse'});
    const recovered={prepared:{},allowed:{},runDefinition:{}};
    let contentConstructed=0;
    assert.throws(()=>f.driver.prepareRecoveredContentChild({recovered,members:[member],
      entries:[entries],memberIndexes:[0],runOriginal:f.run,principalId:'reader',
      control:{adoptCheckedClientEffectSerializationRun:()=>({})},
      contentRun:{prepareRecoveredCommandContent(){contentConstructed++;assert.fail('No third row');}}} as unknown as RecoverContent),
    {code:'LocalStoreRecoveryLimit'});
    assert.equal(contentConstructed,0);
    assert.equal(f.nativeCalls(),0);
  }finally{for(const child of children)await child.release();await f.site.close();}
});

test('Local STORE rejects changed, missing and foreign originals before native acquisition',async()=>{
  const f=fixture();
  for(const changes of [
    {content:()=>({current:()=>false,wire:()=>''})},
    {content:()=>({current:()=>true,wire:()=>'{"foreign":true}'})},
    {value:{path:'../escape',content:f.value.content}},
    {selector:{...f.resource,identity_cid:cid('9')}},
  ]){
    const child=f.prepare(changes as Partial<Prepare>);
    assert.throws(()=>child.prepare());
    assert.equal(await child.release(),true);
  }
  const missing=f.prepare({contentOwner:undefined}),prepared=missing.prepare();
  assert.throws(()=>f.driver.recheckRequests({member:f.member,entries:[prepared],runOriginal:f.run}),
    {code:'OriginalEffectContentUnavailable'});
  assert.throws(()=>f.driver.requestFacts({...prepared.request}),{code:'ForeignLocalStoreRequest'});
  assert.throws(()=>f.driver.recheckRequests({member:f.member,entries:[prepared],runOriginal:{}}));
  await missing.release();await f.site.close();assert.equal(f.nativeCalls(),0);
});

test('Local STORE accepts no structural Account or approval substitute',async()=>{
  const f=fixture();
  assert.throws(()=>f.site.issueEffectGrant({operation:'files.write',resource:'files',
    runInvocationCid:cid('3'),dispatchRequestCid:cid('4'),subjectCid:cid('5'),
    decision:{action:'dispatch',boundary:'effect_commit',subjectCid:cid('5'),basis:'resumed',
      checkpointCid:cid('6'),resolutionCid:cid('7'),
      tuple:{connection:'local',resource:'files',operation:'effect'}} as unknown as Issue['decision']}),{code:'LocalStoreNotAuthorized'});
  assert.equal(f.nativeCalls(),0);await f.site.close();
});

test('Local STORE recovered request connects the retained original Content child before any send',async()=>{
  const f=fixture(),capture=f.prepare(),initial=capture.prepare();
  const saved=f.driver.recoveryEntry({entries:[initial]});
  const member={...f.member,memberIndex:0};
  const restored=f.driver.recoverRequests({
    durable:{connectorRecovery:[{memberIndex:0,...saved}]},
    body:{effects:[{changes:[{}]}]},runOriginal:f.run,members:[member],
    runInvocationCid:cid('3'),dispatches:[cid('4')]});
  const request=restored.requests[0][0],entries=[[{request,requestCid:f.driver.requestCid(request)}]];
  const prepared={},allowed={},definition={},source={},events: string[] = [];
  let pending=true;
  const borrowed={binding:{},current:()=>pending};
  const contentOwner={consumeContent(){assert.fail('No bytes are sent during recovery preparation');}};
  const recovered={prepared,allowed,runDefinition:definition,computation:{
    effectSources:[{memberIndex:0,source}],preview:{},invocation:{},computation:{capturedRun:{}}}};
  const child=f.driver.prepareRecoveredContentChild({recovered,members:[member],entries,memberIndexes:[0],
    control:{adoptCheckedClientEffectSerializationRun(value: unknown,run: unknown){
      assert.strictEqual(value,allowed);assert.strictEqual(run,definition);return{};}},
    store:{},principalId:'reader',runOriginal:f.run,limits:{maxFields:10,maxWork:1000,
      body:{maxBytes:10000,maxNodes:1000,maxDepth:64}},
    contentRun:{prepareRecoveredCommandContent(options: Readonly<Record<string, unknown>>){
      assert.strictEqual(options.prepared,prepared);assert.strictEqual(options.source,source);
      assert.equal(options.row,0);assert.equal(options.inputName,'content');
      assert.equal(options.referenceWire,wire(f.value.content));
      events.push('construct');return{
        async prepare(){events.push('prepare');return{borrow:borrowed,contentOwner} as unknown as Awaited<ReturnType<ReturnType<NonNullable<RecoverContent['contentRun']>['prepareRecoveredCommandContent']>['prepare']>>;},
        async release(){events.push('release');pending=false;return true;},status:()=>({pending})};}}} as unknown as RecoverContent);
  assert.deepEqual(events,[]);assert.equal(child.status().pending,true);
  await child.prepare();assert.deepEqual(events,['construct','prepare']);
  f.driver.recheckRequests({member,entries:entries[0],runOriginal:f.run});
  assert.equal(f.nativeCalls(),0);
  assert.equal(await child.release(),true);assert.equal(child.status().pending,false);
  assert.throws(()=>f.driver.requestFacts(request),{code:'ForeignLocalStoreRequest'});
  assert.throws(()=>child.prepare(),{code:'LocalStoreRecoveryAlreadyAttempted'});
  await capture.release();await f.site.close();assert.equal(f.nativeCalls(),0);
});

test('Local STORE projects a Command outcome admitted by actual Common without a provider action',async()=>{
  const url=process.env.ACTQL_TEST_PROJECT_COMMON_RUNTIME
    ?pathToFileURL(process.env.ACTQL_TEST_PROJECT_COMMON_RUNTIME)
    :new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',import.meta.url);
  const moon=await import(url as unknown as string),hash=(bytes: string | Buffer)=>createHash('sha256').update(bytes).digest('hex');
  const contentCid=(value: unknown)=>'sha256:'+hash(wire(value));
  const f=fixture(),child=f.prepare(),prepared=child.prepare();
  const response={request_cid:prepared.requestCid,path:'out.jsonl',bytes:9,action:'stored'};
  const body=Buffer.from(wire(response));
  const observation={useCid:cid('8'),statusCode:200,body};
  const admitShape=(outcome: unknown)=>{
    // Only protocol/self-CID admission is selected here. No Preview binding,
    // dispatch claim, Ledger commit or external outcome is issued by this DATA.
    const receipt={version:'actql-effect-row-outcome-receipt/0.1',
      effect_preview_cid:cid('2'),effect_member_preview_cid:cid('3'),row_preview_cid:cid('4'),
      dispatch_entry_cid:cid('5'),credential_use_cid:observation.useCid,
      response_physical_sha256:hash(body),response_byte_count:body.length,http_status_code:200,
      typed_outcome:outcome,typed_outcome_cid:contentCid(outcome)};
    return checked(moon.strategyPublicationAdmit('effect_row_outcome_receipt',
      wire({...receipt,receipt_cid:contentCid(receipt)}),131072,10000,64));
  };
  try{
    const expected={state:'applied',result:{}};
    assert(admitShape(expected),'Independent original Command outcome baseline is valid');
    const projected=f.driver.project({request:prepared.request,observation});
    assert.equal(projected.kind,'typed-success-response');
    assert(admitShape(projected.outcome),'The actual adapter outcome must satisfy the unchanged Common schema');
    assert.deepEqual(projected.outcome,expected);
    assert.equal(JSON.parse(body.toString('utf8')).action,'stored',
      'The private physical response marker is distinct from the generic outcome');
    for(const changed of [
      {...response,request_cid:cid('9')},{...response,path:'other.jsonl'},
      {...response,bytes:1025},{...response,extra:true},
    ])assert.deepEqual(f.driver.project({request:prepared.request,
      observation:{...observation,body:Buffer.from(wire(changed))}}),{kind:'unknown'});
    assert.deepEqual(f.driver.project({request:prepared.request,
      observation:{...observation,statusCode:500}}),{kind:'unknown'});
    assert.throws(()=>f.driver.project({request:{...prepared.request},observation}),
      {code:'ForeignLocalStoreRequest'});
    assert.equal(f.nativeCalls(),0);
  }finally{await child.release();await f.site.close();}
});


test('Local STORE aggregate recovery keeps101 admitted records beyond one request ceiling',async()=>{
  const f=fixture({maxRows:101,maxEffects:1},{},{maxRecoveryBytes:1024*1024}),children: Child[] = [],entries: Prepared[] = [];
  try{
    for(let index=0;index<101;index++){
      const child=f.prepare({value:{...f.value,path:'p'.repeat(800)+`-${index}.jsonl`}});
      children.push(child);entries.push(child.prepare());
    }
    const saved=f.driver.recoveryEntry({entries});
    assert(Buffer.byteLength(saved.wire)>LOCAL_STORE_LIMITS.maxRequestBytes);
    assert(Buffer.byteLength(saved.wire)<=1024*1024);
    const decoded=JSON.parse(saved.wire) as {requests: {value: {path: string}}[]};
    assert(decoded.requests.every(record=>Buffer.byteLength(wire(record))<=LOCAL_STORE_LIMITS.maxRequestBytes));
    const restored=f.driver.recoverRequests({runOriginal:f.run,members:[f.member],
      body:{effects:[{changes:entries.map(()=>({}))}]},
      durable:{connectorRecovery:[{memberIndex:0,...saved}]},runInvocationCid:cid('3'),dispatches:[cid('4')]});
    assert.deepEqual(restored.requests[0].map(request=>f.driver.requestFacts(request).value.path),
      decoded.requests.map(record=>record.value.path));
    const oversized=saved.wire.padEnd(1024*1024+1,' '),parse=JSON.parse;
    assert.equal(Buffer.byteLength(oversized),1024*1024+1);
    JSON.parse=()=>assert.fail('Over-limit cold recovery entered JSON.parse');
    try{
      assert.throws(()=>f.driver.recoverRequests({runOriginal:f.run,members:[f.member],
        body:{effects:[{changes:entries.map(()=>({}))}]},
        durable:{connectorRecovery:[{memberIndex:0,...saved,wire:oversized}]},
        runInvocationCid:cid('3'),dispatches:[cid('4')]}),{code:'InvalidLocalStoreRecovery'});
    }finally{JSON.parse=parse;}
    const narrow=fixture({maxRows:101,maxEffects:1},{},{maxRecoveryBytes:4096});
    try{
      assert.throws(()=>narrow.driver.recoverRequests({runOriginal:narrow.run,members:[narrow.member],
        body:{effects:[{changes:entries.map(()=>({}))}]},
        durable:{connectorRecovery:[{memberIndex:0,...saved}]},runInvocationCid:cid('3'),dispatches:[cid('4')]}),
        {code:'InvalidLocalStoreRecovery'});
    }finally{await narrow.site.close();}
    assert.equal(f.nativeCalls(),0);
  }finally{for(const child of children)assert.equal(await child.release(),true);await f.site.close();}
});

test('Local STORE aggregate refusal keeps its admitted prefix and preserves per-request narrowing',async()=>{
  const f=fixture({maxRows:101,maxEffects:1},{},{maxRecoveryBytes:4096}),children: Child[] = [],entries: Prepared[] = [];
  try{
    for(let index=0;index<4;index++){
      const child=f.prepare({value:{...f.value,path:'p'.repeat(800)+`-${index}.jsonl`}});
      children.push(child);entries.push(child.prepare());
    }
    const one=f.driver.recoveryEntry({entries:entries.slice(0,1)});
    assert.equal(JSON.parse(one.wire).requests.length,1);
    assert.throws(()=>f.driver.recoveryEntry({entries}),{code:'LocalStoreRecoveryLimit'});
    for(const [index,entry]of entries.entries())assert.equal(f.driver.requestFacts(entry.request).value.path,
      'p'.repeat(800)+`-${index}.jsonl`);
    assert.throws(()=>f.driver.recoveryEntry({entries:[entries[0],{request:{}}]}),{code:'ForeignLocalStoreRequest'});
    const small=fixture({}, {maxRequestBytes:180}, {maxRecoveryBytes:1024*1024});
    const refused=small.prepare();
    try{assert.throws(()=>refused.prepare(),{code:'InvalidLocalStoreRequest'});}
    finally{assert.equal(await refused.release(),true);await small.site.close();}
    assert.equal(f.nativeCalls(),0);
  }finally{for(const child of children)assert.equal(await child.release(),true);await f.site.close();}
});

test('Local STORE approved send preserves an original undefined failure after confirmed writer close', async () => {
  const source=readFileSync(new URL('./installed-project-file-effects.mjs',import.meta.url),'utf8');
  const tree=parse(source,{ecmaVersion:'latest',sourceType:'module'}),found: AnyNode[] = [];
  const visit=(node: AnyNode)=>{if(!node||typeof node!=='object')return;
    if(node.type==='Property'&&node.method&&(node.key as Identifier).name==='send')found.push(node.value);
    for(const value of Object.values(node)){if(Array.isArray(value))value.forEach(visit);else if(value&&typeof value==='object')visit(value);}};
  visit(tree);assert.equal(found.length,1);
  const proof={},run={},request={},selected={},authorization={proof,useId:'original'};
  const observed={runInvocationCid:cid('1'),dispatchRequestCid:cid('2')};
  const grant={...observed,subjectCid:cid('3'),used:false,decision:{}};
  const original={cid:cid('4'),record:{value:{path:'out',overwrite:false}},borrow:{},contentOwner:{}};
  let closes=0,executions=0;
  const writer={async execute(){executions++;throw undefined;},async close(){closes++;return {pending:false};},
    status:()=>({pending:false}),retry(){assert.fail('no retry');}};
  const send=Function('memberCurrent','description','own','grants','decisionCurrent','prepareLocalStoredContentWrite',
    'nativeFilesystem','entry','randomUUID','limits','runCurrent','cid','wire','fail','writerProfile','moon',
    'return (async function '+source.slice(found[0].start,found[0].end)+');')(
    ()=>{},()=>observed,()=>original,new WeakMap([[proof,grant]]),()=>{},()=>writer,{},
    {rootPath:'/original'},()=> 'temporary',{maxFileBytes:1024,maxResponseBytes:65536},()=>{},
    (value: unknown)=>cid('5'),wire,(code: string)=>{throw Object.assign(new Error(code),{code});},undefined,{});
  let caught=false;try{await send({member:{},request,current:selected,authorization,runOriginal:run});}
  catch(error){caught=true;assert.strictEqual(error,undefined);}
  assert.equal(caught,true);assert.equal(executions,1);assert.equal(closes,1);
  assert.strictEqual((original as {writeChild?: unknown}).writeChild,writer);assert.equal(grant.used,true);
});


test('Local STORE keeps cleanup pending for an undefined close failure without replacing its original primary', async () => {
  const source=readFileSync(new URL('./installed-project-file-effects.mjs',import.meta.url),'utf8');
  const tree=parse(source,{ecmaVersion:'latest',sourceType:'module'}),found: AnyNode[] = [];
  const visit=(node: AnyNode)=>{if(!node||typeof node!=='object')return;
    if(node.type==='Property'&&node.method&&(node.key as Identifier).name==='send')found.push(node.value);
    for(const value of Object.values(node)){if(Array.isArray(value))value.forEach(visit);else if(value&&typeof value==='object')visit(value);}};
  visit(tree);assert.equal(found.length,1);
  const construct=Function('memberCurrent','description','own','grants','decisionCurrent','prepareLocalStoredContentWrite',
    'nativeFilesystem','entry','randomUUID','limits','runCurrent','cid','wire','fail','writerProfile','moon',
    'return (async function '+source.slice(found[0].start,found[0].end)+');');
  for(const primaryFailed of [false,true]){
    const proof={},observed={runInvocationCid:cid('1'),dispatchRequestCid:cid('2')};
    const grant={...observed,subjectCid:cid('3'),used:false,decision:{}};
    const original={cid:cid('4'),record:{value:{path:'out'}},borrow:{},contentOwner:{}};
    let executions=0,closes=0;
    const writer={async execute(){executions++;if(primaryFailed)throw null;return {path:'out',bytes:0};},
      async close(){closes++;throw undefined;},status:()=>({pending:true}),retry(){}};
    const send=construct(()=>{},()=>observed,()=>original,new WeakMap([[proof,grant]]),()=>{},()=>writer,{},
      {rootPath:'/original'},()=> 'temporary',{maxFileBytes:1024,maxResponseBytes:65536},()=>{},
      (value: unknown)=>cid('5'),wire,(code: string)=>{throw Object.assign(new Error(code),{code});},undefined,{});
    await assert.rejects(send({member:{},request:{},current:{},authorization:{proof,useId:'original'},runOriginal:{}}),
      error=>{
        assert.equal((error as CleanupFailure).code,'LocalStoreCleanupPending');assert.equal((error as CleanupFailure).cleanupPending,true);
        assert.strictEqual((error as CleanupFailure).cause,primaryFailed?null:undefined);
        assert.strictEqual((error as CleanupFailure).cleanupHandle.status,writer.status);
        assert.strictEqual((error as CleanupFailure).cleanupHandle.retry,writer.retry);return true;
      });
    assert.equal(executions,1);assert.equal(closes,1);assert.strictEqual((original as {writeChild?: unknown}).writeChild,writer);
    assert.equal(grant.used,true);
  }
});
