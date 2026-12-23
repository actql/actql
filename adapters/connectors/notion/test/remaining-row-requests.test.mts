import {fixtureHttpCredential} from '../../../host-common/fixtures/credential-http.fixture.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {parse} from 'acorn';
import {checked} from '../../../host-common/runtime-result.mjs';
import {ownInvocationContext,ownInvocationAuthorization,invocationBindingsMatch,invokeScopedCredentialOperation}
  from '../../../host-common/owned-invocation-context.mjs';
import {requestTarget} from '../../../host-common/http-exchange.mjs';

import type {Node as SyntaxNode} from 'acorn';
import type {ownRequestHeaders} from '../../../host-common/http-exchange.mjs';
import type {createNotionDataSourceReader} from '../site/data-source-read.mjs';
import type {NotionCatalogBindings,NotionDeclarationBounds,NotionMetadataBounds} from './catalog-bindings.fixture.mjs';
import type {NotionPropertyFixtureBindings,NotionFixtureCause} from './property-item-read.fixture.mjs';

type QueryOptions = Parameters<typeof createNotionDataSourceReader>[0];
type ProbeReader = ReturnType<typeof createNotionDataSourceReader>;
type Provider = NotionPropertyFixtureBindings & NotionCatalogBindings;
type ProbeOptions = Pick<QueryOptions,'chargeResponse'|'consumePage'|'consumeObservation'> & {
  moon:Provider;credential:{binding:object;control:object};
  initialAuthorization:unknown;limits:QueryOptions['limits'];
  current(operation:Parameters<QueryOptions['current']>[0]):unknown;
  authorizationFor(input:{operation:string;index:number}):unknown;
};
type Request = Readonly<{method:string;path:string;headers:ReturnType<typeof ownRequestHeaders>;body?:string}>;
type TransportInput = Readonly<{currentBeforeSend():unknown;operations:ReadonlyMap<string,Request>}>;
type Transport = (input:TransportInput)=>Promise<Readonly<{accepted:boolean;statusCode:number;body:Buffer}>>;

// Execute the actual caller declarations with only HTTPS replaced by an
// explicit transport port. Common provider methods are the original compiled
// namespace; these cases are not normal Host/Account/RowRun acceptance.
const provider:Provider=await import(process.env.ACTQL_TEST_NOTION_URL??
  new URL('../../../../_build/js/release/build/connectors/notion/host_node/host_node.js',import.meta.url).href);
const queryOperation='notion:data-sources:query';
function caller(file:string,name:string,transport:Transport):(options:ProbeOptions)=>ProbeReader{
  const text=readFileSync(new URL('../site/'+file,import.meta.url),'utf8');
  const declarations=parse(text,{ecmaVersion:'latest',sourceType:'module'}).body.flatMap(node=>{
    const value=(node as typeof node & {declaration?:SyntaxNode}).declaration??node;
    return ['VariableDeclaration','FunctionDeclaration','ClassDeclaration'].includes(value.type)?[text.slice(value.start,value.end)]:[];
  }).join('\n');
  return Function('checked','ownInvocationContext','ownInvocationAuthorization','invocationBindingsMatch',
    'invokeScopedCredentialOperation','callHttpsCredentialResource','requestTarget',
    'createNotionPropertyReader','NOTION_PROPERTY_READ_OPERATION','NOTION_PROPERTY_READ_API_VERSION',
    declarations+'\nreturn '+name+';')(checked,ownInvocationContext,ownInvocationAuthorization,
      invocationBindingsMatch,invokeScopedCredentialOperation,transport,requestTarget,
      ()=>assert.fail('complete scalar rows require no property child'),'notion:pages:property:read','2026-03-11');
}
const bounds=Object.freeze({maxResponseBytes:16384,maxTotalResponseBytes:131072,maxRequestBytes:1024,maxTargetBytes:1024,
  maxPages:4,pageSize:2,maxTotalRows:3,maxRows:2,maxNodes:1024,maxDepth:20,maxDataSources:8,maxProperties:8,
  maxIdentityBytes:128,maxNameBytes:128,maxCursorBytes:128,maxRowNodes:256,maxRowDepth:16,maxRowTextBytes:4096,
  maxColumns:16,maxRowWork:1000000,maxPageWork:1000000,maxRowsWireBytes:16384,maxRowsWireNodes:2048,maxRowsWireDepth:20,
  maxPropertyPages:4,maxPropertyItems:128,maxPropertyBytes:65536,maxPropertyNodes:4096,maxPropertyTextBytes:32768,
  maxPropertyWork:1000000,maxValueNodes:100,maxValueTextBytes:4096});
const cursor='original /+é cursor';
const queryPage=(ids:readonly string[],next:string|null)=>({object:'list',type:'page_or_data_source',page_or_data_source:{},results:ids.map(id=>({
  object:'page',id,parent:{type:'data_source_id',data_source_id:'s'},properties:{
    amount:{id:'n',type:'number',number:123.25},enabled:{id:'b',type:'checkbox',checkbox:true}}})),has_more:next!==null,next_cursor:next});
function queryOriginals(){
  const metadata:NotionMetadataBounds=[16384,1024,20,8,8,128,128],declarationLimits:NotionDeclarationBounds=[...metadata,256,16,4096,16,100000];
  const database=checked(provider.notionProjectDatabase(Buffer.from('{"object":"database","id":"db","data_sources":[{"id":"s","name":"tasks"}]}'),...metadata));
  const source=checked(provider.notionProjectDataSource(database,0,Buffer.from('{"object":"data_source","id":"s","parent":{"type":"database_id","database_id":"db"},"properties":{"amount":{"id":"n","name":"amount","type":"number","number":{"format":"number"}},"enabled":{"id":"b","name":"enabled","type":"checkbox","checkbox":{}}}}'),...metadata));
  const declaration=checked(provider.notionReadDatabaseDeclaration(Buffer.from('{"id":"db","read_contracts":{"n":[{"column":"amount","projection":"value","contract":{"type":"decimal","nullable":false,"precision":20,"scale":2}}]}}'),...declarationLimits));
  const readContracts=checked(provider.notionBindDataSourceReadContracts(declaration,source,...declarationLimits));
  return{declaration,source,readContracts};
}
function fixture({maxTotalRows=3,pages,loseCurrentAfterPage=false}:
  {maxTotalRows?:number;pages?:readonly unknown[];loseCurrentAfterPage?:boolean}={}){
  const operation=queryOperation,requests:Request[]=[],
    grants:{operation:string;index:number}[]=[],charges:{body:ArrayBufferView}[]=[],rows:unknown[]=[];
  const bodies=(pages??[queryPage(['one','two'],cursor),queryPage(['three'],null)])
    .map(page=>Buffer.from(JSON.stringify(page)));
  const scope=Object.freeze({operation}),cause=new Error('same original current refusal');let current=true;
  const verify=async (selected:string)=>{assert.equal(selected,operation);if(!current)throw cause;};
  const transport:Transport=async input=>{
    await input.currentBeforeSend();const request=input.operations.get(operation);assert(request);
    requests.push(request);assert(requests.length<=bodies.length);
    return{accepted:true,statusCode:200,body:bodies[requests.length-1]};
  };
  const create=caller('data-source-read.mjs','createNotionDataSourceReader',transport);
  const reader=create({moon:provider,...queryOriginals(),
    initialAuthorization:{grant:{},scope,useId:'original'},credential:{...fixtureHttpCredential,binding:{}},limits:{...bounds,maxTotalRows},
    current:verify,authorizationFor(input){grants.push(input);return{grant:{},scope,useId:'page-'+input.index};},
    chargeResponse(body){assert.equal(body,bodies[requests.length-1]);const charge=Object.freeze({body});charges.push(charge);return charge;},
    consumeObservation(){assert.fail('no property response in scalar fixture');},
    consumePage(page,{charge}){assert.equal(charge,charges.at(-1));rows.push(...page);if(loseCurrentAfterPage)current=false;}});
  return{reader,requests,grants,charges,rows,cause,loseCurrent(){current=false;}};
}
test('Notion query requests only remaining rows on the unchanged original cursor',async()=>{
  const f=fixture(),result=await f.reader.read();
  assert.equal(result.pages,2);assert.equal(result.rowCount,3);assert.equal(f.grants.length,2);assert.equal(f.charges.length,2);
  assert.deepEqual(f.requests.map(request=>JSON.parse(request.body!)),[{page_size:2},{page_size:1,start_cursor:cursor}]);
  assert.ok(f.requests.every(request=>request.method==='POST'&&request.headers.some(([k,v])=>k==='notion-version'&&v==='2026-03-11')));
  assert.equal(f.rows.length,3);assert.equal(f.reader.observe().cleanupConfirmed,false);
});
test('Notion query exhausted remainder refuses before another indexed authorization or send',async()=>{
  const f=fixture({maxTotalRows:2});
  await assert.rejects(f.reader.read(),(error:NotionFixtureCause)=>error.cause?.code==='NotionDataSourceRowLimit');
  assert.equal(f.grants.length,1);assert.equal(f.requests.length,1);assert.equal(f.charges.length,1);
  assert.equal(f.rows.length,2,'the retained prefix is not a complete Source');
  assert.equal(f.reader.observe().phase,'failed');assert.equal(f.reader.observe().cleanupConfirmed,false);
});

test('Notion query over-return remains refused without truncating or delivering the last page',async()=>{
  const f=fixture({pages:[queryPage(['one','two'],cursor),queryPage(['three','four'],null)]});
  await assert.rejects(f.reader.read(),(error:NotionFixtureCause)=>error.cause?.code==='NotionDataSourceRowLimit');
  assert.equal(f.requests.length,2);assert.equal(f.grants.length,2);assert.equal(f.charges.length,2);
  assert.equal(f.rows.length,2,'only the earlier full page is retained');assert.equal(f.reader.observe().cleanupConfirmed,false);
});
test('Notion query original current refusal prevents another authorization or remaining-row request',async()=>{
  for(const maxTotalRows of [3,2]){
    const f=fixture({loseCurrentAfterPage:true,maxTotalRows});
    await assert.rejects(f.reader.read(),(error:NotionFixtureCause)=>error.cause===f.cause);
    assert.equal(f.requests.length,1);assert.equal(f.grants.length,1);assert.equal(f.charges.length,1);
    assert.equal(f.rows.length,2);assert.equal(f.reader.observe().cleanupConfirmed,false);
  }
});
