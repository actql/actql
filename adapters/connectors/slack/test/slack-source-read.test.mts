import assert from 'node:assert/strict';
import test from 'node:test';
import {pathToFileURL} from 'node:url';
import {readFileSync} from 'node:fs';
import {types as nodeTypes} from 'node:util';
import {parse, type Node} from 'acorn';
import {loadInstalledSlackSource} from '../host/installed-slack-source.mjs';
import {prepareSlackSourceReadSequence} from '../site/slack-source-read.mjs';
import {createInstalledHostServices,retainInstalledHostServiceInstallation} from '../../../host-node/installed-host-services.mjs';
import {installedJsonSourceReaderProfileLimitNames} from '../../../host-node/installed-credential-source-reader.mjs';

type SourceOptions = Parameters<typeof prepareSlackSourceReadSequence>[0];
type Context = Parameters<ReturnType<typeof prepareSlackSourceReadSequence>['read']>[0];
type MutableContext = {-readonly [Key in keyof Context]: Context[Key]};
type Request = ReturnType<Parameters<Context['readChild']>[0]['prepare']>['request'];
type Row = Readonly<{id: string; name: string; channel?: string; ts?: string; text?: string;
  kind?: string | null; user?: string | null; reply_count?: string | null}>;
type Respond = (request: Request, index: number) => unknown;
type ImplementationInput = Readonly<{
  limits: Readonly<Record<string, number>>;
  readSequenceConstruction: Readonly<{
    capacity: unknown;
    originalLimits: unknown;
    maxRequestBytes: number;
    sequences: unknown;
  }>;
}>;
type HostMoon = NonNullable<Parameters<typeof createInstalledHostServices>[0]['moon']>;
type SourceLoadOptions = NonNullable<Parameters<typeof loadInstalledSlackSource>[1]>;
type SourceMoon = NonNullable<SourceLoadOptions['moon']>;


const provider=await import((process.env.ACTQL_SLACK_PROVIDER_MODULE===undefined
  ?new URL('../../../../_build/js/release/build/connectors/slack/host_node/host_node.js',import.meta.url)
  :pathToFileURL(process.env.ACTQL_SLACK_PROVIDER_MODULE)).href);
const limits=Object.freeze({maxResponseBytes:8192,maxTotalResponseBytes:65536,maxNodes:512,maxDepth:16,
  maxRows:10,maxTotalRows:20,maxPages:8,pageSize:10,maxCursorBytes:128,maxIdentityBytes:128,
  maxTargetBytes:1024,maxValueNodes:100,maxValueTextBytes:4096,maxRowsWireBytes:8192,
  maxRowsWireNodes:200,maxRowsWireDepth:8});
const identity={ok:true,team_id:'T-original',user_id:'U-bot',bot_id:'B-original'};
const page=(field: string,rows: readonly unknown[],cursor: string | null=null)=>({ok:true,[field]:rows,has_more:false,response_metadata:{next_cursor:cursor}});
// Actual Catalog originals, explicit pure IO/charge/current ports only. This
// component does not claim Host, Account, Resource or physical retirement.
function fixture(resource: SourceOptions['resource'],respond: Respond,overrides: Partial<SourceOptions['limits']>={}){
  const requests: (Request & {operation: string})[]=[],rows: Row[]=[];let charged=false,charges=0,consumed=0;
  const apply: Context['project']=(fn,receiver,args)=>Reflect.apply(fn,receiver,args);
  const sequence=prepareSlackSourceReadSequence({moon:provider,workspaceId:'T-original',resource,
    names:['id'],limits:{...limits,...overrides}},apply);
  const context: MutableContext={project:apply,async readPages(prepare){
    while(true){
      const page=await this.readChild(prepare());
      if(page.rowsWire!==undefined){
        const decoded=JSON.parse(page.rowsWire) as readonly unknown[];
        assert.equal(page.rowCount,decoded.length);
        await this.consumePage(decoded);
      }
      else if(!page.done)await this.consumeObservation();
      if(page.done)return;
    }
  },async readChild(original){
    assert.equal(charged,false,'each original charge must be consumed before another request');
    const selected=original.prepare();requests.push({operation:original.operation,...selected.request});
    const response=await respond(selected.request,requests.length);
    charged=true;charges++;
    return selected.project({accepted:true,statusCode:200,body:Buffer.from(JSON.stringify(response))});
  },async consumeObservation(){assert.equal(charged,true);charged=false;consumed++;},
  async consumePage(value){assert.equal(charged,true);charged=false;consumed++;rows.push(...value as readonly Row[]);}};
  return{sequence,context,requests,rows,charges:()=>charges,consumed:()=>consumed};
}

test('managed Slack users authenticates the original workspace before paged complete rows',async()=>{
  const f=fixture('users',(request,index)=>index===1?identity:index===2
    ?page('members',[{id:'U1',name:'one'}],'opaque+/= cursor'):page('members',[{id:'U2',name:'two'}]));
  await f.sequence.read(f.context);
  assert.deepEqual(f.rows.map(row=>[row.id,row.name]),[['U1','one'],['U2','two']]);
  assert.equal(Object.keys(f.rows[0]).length,8,'the checked Program receives the complete original schema');
  assert.deepEqual(f.requests.map(value=>[value.operation,value.method,value.path]),[
    ['slack:workspace:identity','POST','/api/auth.test'],['slack:users:list','GET','/api/users.list'],
    ['slack:users:list','GET','/api/users.list']]);
  assert.deepEqual(f.requests[2].query,[['limit','10'],['cursor','opaque+/= cursor']]);
  assert.equal(f.consumed(),3);assert.equal(f.sequence.retire(),true);
  await assert.rejects(f.sequence.read(f.context),{code:'InstalledSlackReaderAlreadyStarted'});
});

test('managed Slack channels preserves the selected complete conversation schema',async()=>{
  const f=fixture('channels',request=>request.path==='/api/auth.test'?identity:
    page('channels',[{id:'C1',name:'general',is_private:false,is_archived:false}]));
  await f.sequence.read(f.context);
  assert.deepEqual(f.rows.map(row=>[row.id,row.name]),[['C1','general']]);
  assert.equal(Object.keys(f.rows[0]).length,8);
  assert.deepEqual(f.requests[1].query,[['types','public_channel,private_channel'],['exclude_archived','false'],['limit','10']]);
  assert.equal(f.sequence.retire(),true);
});

test('managed Slack conversations publishes the returned kinds with one fixed four-type request sequence',async()=>{
  const f=fixture('conversations',(_,index)=>index===1?identity:index===2
    ?page('channels',[{id:'D1',is_im:true,user:'U1'}],'opaque+/= cursor')
    :page('channels',[{id:'C1',is_channel:true,is_private:false}]));
  await f.sequence.read(f.context);
  const {rows}=f;
  assert.deepEqual(rows.map(({id,kind,user})=>[id,kind,user]),[
    ['D1','im','U1'],['C1','public_channel',null],
  ]);
  assert.equal(Object.keys(rows[0]).length,10);
  const query=[['types','public_channel,private_channel,mpim,im'],['exclude_archived','false'],['limit','10']];
  assert.deepEqual(f.requests.map(request=>[request.path,request.query]),[
    ['/api/auth.test',[]],['/api/conversations.list',query],
    ['/api/conversations.list',[...query,['cursor','opaque+/= cursor']]],
  ]);
  assert.equal(f.sequence.retire(),true);
});

test('managed Slack channel and conversation lists surface Slack missing_scope without retrying',async()=>{
  for(const resource of ['channels','conversations','messages'] as const){
    const f=fixture(resource,(_,index)=>index===1?identity:{ok:false,error:'missing_scope'});
    await assert.rejects(f.sequence.read(f.context),{code:'SlackConversationListMissingScope'});
    assert.deepEqual(f.requests.map(({path})=>path),['/api/auth.test','/api/conversations.list']);
    assert.equal(Object.fromEntries(f.requests[1].query).types,
      resource==='channels'?'public_channel,private_channel':'public_channel,private_channel,mpim,im');
    assert.deepEqual(f.rows,[]);
    assert.equal(f.sequence.retire(),true);
  }
});

test('managed Slack conversations charge the observed DM IDs within the text bound',async()=>{
  const respond: Respond=(_,index)=>index===1?identity:page('channels',[{id:'D1',is_im:true,user:'U1'}]);
  const exact=fixture('conversations',respond,{maxValueTextBytes:4});
  await exact.sequence.read(exact.context);
  assert.deepEqual(exact.rows.map(({id,kind,user})=>({id,kind,user})),[{id:'D1',kind:'im',user:'U1'}]);
  assert.equal(exact.requests.length,2);
  assert.equal(exact.sequence.retire(),true);

  const short=fixture('conversations',respond,{maxValueTextBytes:3});
  await assert.rejects(short.sequence.read(short.context),{code:'MoonBitHostFailure'});
  assert.deepEqual(short.rows,[]);
  assert.equal(short.requests.length,2);
  assert.equal(short.sequence.retire(),true);
});

test('managed Slack messages keeps original channel history reply and nanosecond coalescence',async()=>{
  const f=fixture('messages',request=>{
    const query=Object.fromEntries(request.query);
    if(request.path==='/api/auth.test')return identity;
    if(request.path==='/api/conversations.list')return page('channels',[
      {id:'C1',is_im:false,is_mpim:false},{id:'D1',is_im:true,is_mpim:false}]);
    if(request.path==='/api/conversations.history')return page('messages',query.channel==='C1'
      ?[{type:'message',ts:'1.000001',text:'parent',reply_count:1}]
      :[{type:'message',ts:'3.000000001',text:'direct'}]);
    assert.equal(request.path,'/api/conversations.replies');
    assert.equal(query.channel,'C1');
    return page('messages',[{type:'message',ts:'1.000001',thread_ts:'1.000001',text:'parent',reply_count:1},
      {type:'message',ts:'2.000001',thread_ts:'1.000001',text:'child'}]);
  });
  await f.sequence.read(f.context);
  assert.deepEqual(f.rows.map(row=>[row.channel,row.ts,row.text]),[
    ['C1','1.000001','parent'],['C1','2.000001','child'],['D1','3.000000001','direct']]);
  assert.equal(f.requests.length,7);assert.equal(f.charges(),7);assert.equal(f.consumed(),7);
  assert.equal(f.requests[1].query[0][1],'public_channel,private_channel,mpim,im');
  assert.equal(f.sequence.retire(),true);
});

test('managed Slack reads replies only for potential threads in mixed history',async()=>{
  const joined={type:'message',subtype:'channel_join',ts:'1.000001',text:'joined'};
  const left={type:'message',subtype:'channel_leave',ts:'2.000001',text:'left'};
  const parent={type:'message',ts:'3.000001',text:'parent',reply_count:1};
  const ordinary={type:'message',ts:'5.000001',text:'ordinary'};
  const retained={type:'message',ts:'6.000001',thread_ts:'6.000001',text:'retained parent'};
  const f=fixture('messages',request=>{
    if(request.path==='/api/auth.test')return identity;
    if(request.path==='/api/conversations.list')return page('channels',[{id:'C1',is_im:false,is_mpim:false}]);
    if(request.path==='/api/conversations.history')return page('messages',[joined,left,parent,ordinary,retained]);
    assert.equal(request.path,'/api/conversations.replies');
    const {ts}=Object.fromEntries(request.query);
    if(ts===retained.ts)return page('messages',[retained]);
    if(ts!==parent.ts)return {ok:false,error:'thread_not_found'};
    return page('messages',[{...parent,thread_ts:parent.ts},
      {type:'message',ts:'4.000001',thread_ts:parent.ts,text:'child'}]);
  },{maxNodes:1024});
  await f.sequence.read(f.context);
  assert.deepEqual(f.rows.map(row=>[row.ts,row.text,row.reply_count]),[
    [joined.ts,'joined',null],[left.ts,'left',null],[parent.ts,'parent','1'],
    [ordinary.ts,'ordinary','0'],[retained.ts,'retained parent',null],['4.000001','child',null]]);
  const replies=f.requests.filter(request=>request.path==='/api/conversations.replies');
  assert.deepEqual(replies.map(request=>Object.fromEntries(request.query).ts),[parent.ts,retained.ts]);
  assert.equal(f.requests.length,6);
  assert.equal(f.charges(),6);
  assert.equal(f.consumed(),6);
  assert.equal(f.sequence.retire(),true);
});

test('managed Slack refuses a foreign workspace and repeated cursor without another request',async()=>{
  const foreign=fixture('users',()=>({...identity,team_id:'T-foreign'}));
  await assert.rejects(foreign.sequence.read(foreign.context),{code:'ForeignSlackWorkspace'});
  assert.equal(foreign.requests.length,1);assert.equal(foreign.sequence.retire(),true);
  const repeat=fixture('users',(request,index)=>index===1?identity:page('members',[{id:'U'+index}],'repeat'));
  await assert.rejects(repeat.sequence.read(repeat.context),{code:'SlackUserListRepeatedCursor'});
  assert.deepEqual(repeat.rows.map(row=>row.id),['U2']);
  assert.equal(repeat.requests.length,3);assert.equal(repeat.charges(),3);assert.equal(repeat.consumed(),2);
  assert.equal(repeat.sequence.retire(),true);
});

test('managed Slack list ceilings keep the original requests, charged responses and delivered rows',async()=>{
  for(const [resource,field,name,id,listTarget] of [
    ['users','members','User','U1','/api/users.list'],
    ['channels','channels','Channel','C1','/api/conversations.list'],
  ] as const){
    const cases=[
      {rows:[{id}],cursor:'next',maxPages:1,maxTotalRows:1,code:`Slack${name}ListPageLimit`,delivered:[]},
      {rows:[{id}],cursor:'next',maxPages:2,maxTotalRows:1,code:`Slack${name}ListRowLimit`,delivered:[id]},
      {rows:[{id},{id:id+'-extra'}],cursor:null,maxPages:2,maxTotalRows:1,code:`Slack${name}ListRowLimit`,delivered:[]},
      {rows:[{id}],cursor:null,maxPages:1,maxTotalRows:1,code:undefined,delivered:[id]},
    ];
    for(const entry of cases){
      const f=fixture(resource,(_,index)=>index===1?identity:page(field,entry.rows,entry.cursor),
        {maxPages:entry.maxPages,maxTotalRows:entry.maxTotalRows});
      const reading=f.sequence.read(f.context);
      if(entry.code===undefined)await reading;
      else await assert.rejects(reading,{code:entry.code});
      assert.deepEqual(f.requests.map(request=>[request.method,request.path,request.body]),[
        ['POST','/api/auth.test','{}'],['GET',listTarget,undefined],
      ]);
      assert.deepEqual(f.requests[1].query,resource==='users'?[['limit','1']]:[
        ['types','public_channel,private_channel'],['exclude_archived','false'],['limit','1'],
      ]);
      assert.equal(f.charges(),2);
      assert.equal(f.consumed(),1+entry.delivered.length);
      assert.deepEqual(f.rows.map(row=>row.id),entry.delivered);
      assert.equal(f.sequence.retire(),true);
    }
  }
});

test('managed Slack messages stops on a repeated channel-list cursor before reading history',async()=>{
  const f=fixture('messages',(request,index)=>{
    if(index===1)return identity;
    assert.equal(request.path,'/api/conversations.list');
    return page('channels',[{id:'C'+index}],'repeated');
  });
  await assert.rejects(f.sequence.read(f.context),{code:'SlackChannelListRepeatedCursor'});
  assert.deepEqual(f.requests.map(request=>Object.fromEntries(request.query).cursor),[undefined,undefined,'repeated']);
  assert.deepEqual(f.rows,[]);
  assert.equal(f.charges(),3);assert.equal(f.consumed(),2);
  assert.equal(f.sequence.retire(),true);
});

test('managed Slack keeps a pending response borrower and the original messages exchange bound',async()=>{
  let release!: (value: typeof identity) => void,entered!: () => void;
  const waiting=new Promise<void>(resolve=>{entered=resolve;});
  const f=fixture('users',()=>new Promise<typeof identity>(resolve=>{release=resolve;entered();}));
  const running=f.sequence.read(f.context);await waiting;
  assert.equal(f.sequence.retire(),false);release(identity);
  // Only the untouched data response is supplied after the pending identity.
  f.context.readChild=async original=>{
    const selected=original.prepare();return selected.project({accepted:true,statusCode:200,
      body:Buffer.from(JSON.stringify(page('members',[])))});
  };
  f.context.consumePage=async rows=>{assert.deepEqual(rows,[]);};
  await running;assert.equal(f.sequence.retire(),true);
  const bounded=fixture('messages',request=>request.path==='/api/auth.test'?identity:page('channels',[
    {id:'C1',is_im:false,is_mpim:false}]),{maxPages:2});
  await assert.rejects(bounded.sequence.read(bounded.context),{code:'InstalledSlackMessagesRequestLimit'});
  assert.equal(bounded.requests.length,2);assert.equal(bounded.sequence.retire(),true);
});

test('generic Source service retains the complete original Slack construction without dispatch or a second quote',async()=>{
  const f=await sourceConstruction(),installation=Object.freeze({registration:'not-a-dispatch-key'});
  const moon={clientProgramInstalledSourceReaderPolicy:()=>[65536,100000,100],
    clientProgramInstalledJsonSourceReaderProfile:()=>installedJsonSourceReaderProfileLimitNames.map(()=>100000),
    clientProgramInstalledJsonSourceReaderCapacity(){assert.fail('Generic pages must not replace the original complete recipe');}};
  const services=createInstalledHostServices({root:'/UNOPENED',principalId:'component',moon: moon as unknown as HostMoon,assertCurrent(){}});
  retainInstalledHostServiceInstallation(services,installation,'sha256:'+'a'.repeat(64));
  services.sourceReaderImplementationProfile({installation,metadataResponses:1,originUnits:20});
  const selection={installation,columnCount:11,limits:f.input.limits,readSequenceConstruction:f.input.readSequenceConstruction};
  const selected=services.sourceReaderImplementation(selection);
  assert.equal(selected.capacity,f.capacity);assert.equal(f.quotes.length,1);
  assert.equal(services.sourceReaderImplementation({...selection,limits:{...f.input.limits}}),selected);
  assert.throws(()=>services.sourceReaderImplementation({...selection,
    readSequenceConstruction:Object.freeze({...f.input.readSequenceConstruction,
      originalLimits:Object.freeze({...f.selectedLimits,maxCaBytes:16385})})}),{code:'InstalledSourceReaderSelectionChanged'});
  assert.equal(f.quotes.length,1);
});

test('actual Slack RowRun grants keep identity channels history and replies separately bounded before reentry',async()=>{
  const source=readFileSync(new URL('../../../host-node/installed-row-source-acquisition.mjs',import.meta.url),'utf8');
  let arrow: string | undefined;
  const visit=(input: unknown)=>{
    if(!input||typeof input!=='object')return;
    const node=input as Node & {key?: {name?: string}; value: Node};
    if(node.type==='Property'&&node.key?.name==='authorizeReadChild'&&node.value.type==='ArrowFunctionExpression'){
      assert.equal(arrow,undefined);arrow=source.slice(node.value.start,node.value.end);
    }
    for(const value of Object.values(node))if(Array.isArray(value))value.forEach(visit);
    else if(value&&typeof value==='object')visit(value);
  };
  visit(parse(source,{ecmaVersion:'latest',sourceType:'module'}));assert(arrow);
  const root={},decision={},grants=new Map<string, object>(),events: {operation: string; maxUses: number}[]=[];
  let reenter: (() => Promise<void>) | undefined;
  const selected={operation:'slack:messages:history',maxUses:2,children:[
    {operation:'slack:workspace:identity',maxUses:2},{operation:'slack:channels:list',maxUses:1},
    {operation:'slack:messages:replies',maxUses:2}]};
  const site={issueReadGrant(input: {decision: object; resource: string; operation: string; maxUses: number}){assert.equal(this,site);assert.equal(input.decision,decision);
    assert.equal(input.resource,'messages');events.push(input);const grant={};grants.set(input.operation,grant);return grant;}};
  const ports={readerDemand:{responses:7,sequences:{messages:selected}},operation:selected.operation,nodeTypes,
    fail:(code: string)=>{throw Object.assign(new Error(code),{code});},
    currentRead:async()=>{await reenter?.();return decision;},prepared:{},access:{},signal:undefined,
    owner:{resource:'messages'},site,runInvocationCid:'original-run',dispatchRequestCid:'original-dispatch',grant:root,
    directReadIdentity:undefined,nonce:'request',text:(value: unknown)=>typeof value==='string'&&value.length>0};
  const authorize=Function(...Object.keys(ports),'let readChildIndex=0,rootReadUses=0,propertyOccurrences=0;'+
    'const readChildOriginals=new WeakMap(),readChildGrants=new Map(),readChildUses=new Map();return '+arrow+';')(...Object.values(ports)) as
    (operation: string, index: number, original: object) => Promise<{originalAuthorization: unknown}>;
  const first={};reenter=async()=>{reenter=undefined;
    await assert.rejects(authorize('slack:workspace:identity',0,first),{code:'InvalidInstalledSourceReadChild'});};
  assert.equal((await authorize('slack:workspace:identity',0,first)).originalAuthorization,grants.get('slack:workspace:identity'));
  await authorize('slack:channels:list',1,{});
  await assert.rejects(authorize('slack:channels:list',2,{}),{code:'InstalledSourceReadChildUseLimit'});
  assert.equal((await authorize('slack:messages:history',2,{})).originalAuthorization,root);
  await authorize('slack:messages:replies',3,{});
  await authorize('slack:workspace:identity',4,{});
  await assert.rejects(authorize('slack:workspace:identity',5,{}),{code:'InstalledSourceReadChildUseLimit'});
  await authorize('slack:messages:history',5,{});await authorize('slack:messages:replies',6,{});
  await assert.rejects(authorize('slack:messages:history',7,{}),{code:'InvalidInstalledSourceReadChild'});
  assert.deepEqual(events.map(value=>[value.operation,value.maxUses]),[
    ['slack:workspace:identity',2],['slack:channels:list',1],['slack:messages:replies',2]]);
});


async function sourceConstruction(){
  const capacity={},installation={},quotes: unknown[][]=[],stop=new Error('Original implementation boundary');
  let input!: ImplementationInput;
  const selectedLimits=Object.freeze({...limits,maxDeclarationBytes:4096,maxDeclarationNodes:1000,maxSecretBytes:128,maxCaBytes:16384});
  const profile={version:'actql-installed-slack-source/0.1',connectorId:'original-slack',workspaceId:'T-original',
    siteProfilePath:'/UNOPENED/site.json',accountConfigurationWire:'{}',limits:selectedLimits};
  const site={version:'actql-installed-slack-site/0.1',apiOrigin:'https://slack.invalid',
    credentialAuthorityId:'authority',credentialKeyId:'key',credentialPrivateKeyPath:'/UNOPENED/key',
    environment:'fixture',journalRoot:'/UNOPENED/journal',namespaceId:'fixture',siteGeneration:1,siteKey:'slack'};
  const sourceInitialization=Object.freeze({prepareDeclaration(){assert.fail('No declaration beyond implementation boundary');}});
  const moon={clientProgramInstalledStreamedSequenceReaderQuote(...args: unknown[]){
    assert.equal(this,moon);quotes.push(args);return ()=>capacity;
  },clientProgramInstalledSlackSourceReaderCapacity(){assert.fail('No messages quote before selecting messages');}};
  const services={sourceReaderImplementationProfile(){assert.equal(this,services);
    return Object.fromEntries(installedJsonSourceReaderProfileLimitNames.map(name=>[name,100000]));},
    sourceReaderImplementation(value: ImplementationInput){assert.equal(this,services);input=value;throw stop;},
    openRowSite(){assert.fail('No physical Site in this Source constructor scope');},
    createSourceReader(){assert.fail('No reader beyond implementation boundary');}};
  const declarationProvider={
    slackListDeclarations(){assert.equal(this,declarationProvider);return provider.slackListDeclarations();},
    slackListColumnNames(resource: string){
      assert.equal(this,declarationProvider);return provider.slackListColumnNames(resource);
    },
    slackMessageColumnNames(){assert.equal(this,declarationProvider);return Array(11).fill('original');},
    slackListSchemaWire(){assert.fail('No schema before implementation');},
    slackListRelationFactsWire(){assert.fail('No facts before implementation');},
    slackMessageSchemaWire(){assert.fail('No schema before implementation');},
    slackMessageRelationFactsWire(){assert.fail('No facts before implementation');},
  };
  const configurationReader={readJson(path: string){assert.equal(this,configurationReader);assert.equal(path,profile.siteProfilePath);return site;},
    readText(){assert.fail('No CA selected');}};
  await assert.rejects(loadInstalledSlackSource(profile,{moon: moon as unknown as SourceMoon,providerMoon:declarationProvider,installation,sourceInitialization,
    installationServices:services,configurationReader,resolveSecret(){assert.fail('No secret in constructor scope');}}),cause=>cause===stop);
  return{capacity,quotes,input,selectedLimits};
}

test('Slack Source hands its complete original capacity and all operation occurrences to the generic service',async()=>{
  const f=await sourceConstruction();
  assert.deepEqual(f.quotes,[[[8192,65536,512,16,10,20,9,10,128,128,1024,100,4096,8192,200,8],1,128,2]]);
  assert.equal(f.input.readSequenceConstruction.capacity,f.capacity);
  assert.deepEqual(f.input.readSequenceConstruction.originalLimits,f.selectedLimits);
  assert.equal(f.input.readSequenceConstruction.maxRequestBytes,2);
  assert.deepEqual(f.input.readSequenceConstruction.sequences,{
    users:{operation:'slack:users:list',maxUses:8,children:[{operation:'slack:workspace:identity',maxUses:1}]},
    channels:{operation:'slack:channels:list',maxUses:8,children:[{operation:'slack:workspace:identity',maxUses:1}]},
    conversations:{operation:'slack:channels:list',maxUses:8,children:[{operation:'slack:workspace:identity',maxUses:1}]},
    messages:{operation:'slack:messages:history',maxUses:8,children:[
      {operation:'slack:workspace:identity',maxUses:8},{operation:'slack:channels:list',maxUses:8},{operation:'slack:messages:replies',maxUses:8}]},
  });
});
