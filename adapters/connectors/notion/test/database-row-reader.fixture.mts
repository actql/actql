// Actual ordinary Common RowRun/Site/Account/SQLite/TLS with an explicit
// component capacity. This is not normal installation/metadata funding.
import assert from 'node:assert/strict';
import {createHash,generateKeyPairSync} from 'node:crypto';
import {mkdir,mkdtemp,readFile,writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson,createLocalAuthorizationGate} from '../../../host-node/local-account-config.mjs';
import {createInstalledRowSource,installRowSourceAuthorization,openRowSourceCredentialSite,
  rowSourceCheckEnvironment} from '../../../host-node/installed-row-source.mjs';
import {createNotionDatabaseReaderFactory} from './database-reader.fixture.mjs';
import {NOTION_DATA_SOURCE_READ_OPERATION} from './data-source-read.fixture.mjs';
import {openHttpsExchangeFixture,type Exchange} from '../../../site-node/https-exchange-fixture.mjs';

import type {TestContext} from 'node:test';
import type {CatalogDeclaredSource,CommonCatalogBindings,NotionDeclarationBounds,NotionMetadataBounds} from './catalog-bindings.fixture.mjs';
import type {MetadataFixtureBindings} from './installation-metadata-discovery.fixture.mjs';

type SourceOptions = Parameters<typeof createInstalledRowSource>[0];
type Source = Awaited<ReturnType<typeof createInstalledRowSource>>;
type ContractRegistry = Parameters<Source['prepare']>[0]['registry'];
type FactoryInput = Parameters<typeof createNotionDatabaseReaderFactory>[0];
type OpenSiteOptions = Parameters<typeof openRowSourceCredentialSite>[0];
type RunSite = Extract<Awaited<ReturnType<typeof openRowSourceCredentialSite>>, {issueReadGrant:(...args:never[])=>unknown}>;
type Provider = MetadataFixtureBindings & FactoryInput['moon'];
type Common = SourceOptions['moon'] & CommonCatalogBindings & {
  clientPrepareInstalledSequenceContracts(registry:string,values:string,fragment:string,ordered:string):unknown;
  clientProgramRowSourceProviderCapacity(retained:bigint,execution:bigint):unknown;
  clientProgramPrepareSingleCapturedLocalInstalledLedger(program:unknown,capacity:unknown,transfer:bigint,execution:bigint,
    contracts:unknown,values:string,fragment:string,ordered:string):unknown;
  clientProgramExportSourceCapture(source:unknown,requirement:unknown,binding:string):unknown;
  clientProgramSourceCaptureExportRows(exported:unknown):string[];
  clientProgramMultiCapturedLedgerUsage(ledger:unknown):readonly unknown[];
};
type SourceSnapshotEntry = Readonly<{source_ref:string; source_view_contract_cid:string;carrier_schema_contract_cid:string}>;
type SourceCheckEnvironment = Readonly<{evidence_bundle_cid:string;schema_snapshots:readonly SourceSnapshotEntry[]}>;

const common:Common=await import(new URL(
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',import.meta.url).href);
const provider:Provider=await import(new URL(
  '../../../../_build/js/release/build/connectors/notion/host_node/host_node.js',import.meta.url).href);

const repo=new URL('../../../../',import.meta.url),pending=new Set<object>();
const metadata:NotionMetadataBounds=[16384,1024,20,8,8,128,128],readLimits:NotionDeclarationBounds=[...metadata,256,16,4096,16,100000];
export const databaseReaderLimits=Object.freeze({maxResponseBytes:16384,maxTotalResponseBytes:131072,
  maxRequestBytes:1024,maxTargetBytes:1024,maxPages:4,pageSize:10,maxTotalRows:8,maxNodes:1024,maxDepth:20,
  maxDataSources:8,maxProperties:8,maxIdentityBytes:128,maxNameBytes:128,maxCursorBytes:128,
  maxRowNodes:1024,maxRowDepth:20,maxRowTextBytes:8192,maxColumns:16,maxRowWork:1000000,maxPageWork:1000000,
  maxRowsWireBytes:16384,maxRowsWireNodes:2048,maxRowsWireDepth:20,maxPropertyPages:4,maxPropertyItems:128,
  maxPropertyBytes:65536,maxPropertyNodes:4096,maxPropertyTextBytes:32768,maxPropertyWork:1000000});
const savedLimits=[65536,8192,32] as const,hash=(wire:string|Uint8Array)=>'sha256:'+createHash('sha256').update(wire).digest('hex');
const stamp='2026-10-18T00:00:00.000Z';
function queryPage(id:string,cursor:string|null){
  return JSON.stringify({object:'list',type:'page_or_data_source',page_or_data_source:{},results:[{
    object:'page',id,url:'https://notion.example/'+id,created_time:stamp,last_edited_time:stamp,
    created_by:{object:'user',id:'U1'},last_edited_by:{object:'user',id:'U2'},
    parent:{type:'data_source_id',data_source_id:'s',database_id:'db'},properties:{
      title:{id:'t%3Ax',type:'rich_text',rich_text:[],has_more:true},
      amount:{id:'n',type:'number',number:'EXACT'},enabled:{id:'b',type:'checkbox',checkbox:true},
    }}],has_more:cursor!==null,next_cursor:cursor}).replace('"EXACT"','9007199254740993.25');
}
function propertyPage(text:string,cursor:string|null){return{object:'list',type:'property_item',results:[{
  object:'property_item',id:'t%3Ax',type:'rich_text',rich_text:{type:'text',text:{content:text},plain_text:text}}],
  has_more:cursor!==null,next_cursor:cursor,property_item:{id:'t%3Ax',type:'rich_text',rich_text:{},
    next_url:cursor===null?null:'https://foreign.example/not-followed'}};}
export function databaseSnapshot(){
  const declaration=checked(provider.notionReadDatabaseDeclaration(Buffer.from(JSON.stringify({id:'db',read_contracts:{
    n:[{column:'amount',projection:'value',contract:{type:'decimal',nullable:false,precision:20,scale:2}}],
    't%3Ax':[{column:'title',projection:'value',contract:{type:'string',nullable:false,enum:['ab','cd']}}]}})),...readLimits));
  const database=checked(provider.notionProjectDatabase(Buffer.from(JSON.stringify({object:'database',id:'db',
    data_sources:[{id:'s',name:'tasks'}]})),...metadata));
  const selection=checked(provider.notionSelectReadSource(declaration,database,100000));
  const source=checked(provider.notionProjectSelectedReadSource(selection,Buffer.from(JSON.stringify({object:'data_source',id:'s',
    parent:{type:'database_id',database_id:'db'},properties:{
      title:{id:'t%3Ax',name:'title',type:'rich_text',rich_text:{}},
      amount:{id:'n',name:'amount',type:'number',number:{format:'number'}},
      enabled:{id:'b',name:'enabled',type:'checkbox',checkbox:{}}}})),...metadata));
  const properties=checked(provider.notionBindSelectedReadContracts(selection,source,...readLimits));
  const contracts=checked(provider.notionSourceSystemReadContracts(properties,...readLimits));
  return checked(provider.notionCaptureDatabaseReadSnapshot(selection,source,contracts,...savedLimits)) as object;
}

export async function databaseRowReaderFixture(t:TestContext,{currentAccountFile=false,losePropertyReply=false}={}){
  const parent=join(repo.pathname,'_build','notion-database-row-fixtures');
  await mkdir(parent,{recursive:true});
  const root=await mkdtemp(join(parent,'query-'));
  const credentialPrivateKeyPath=join(root,'credential-authority.key');
  const key=generateKeyPairSync('ed25519').privateKey;
  await writeFile(credentialPrivateKeyPath,key.export({format:'pem',type:'pkcs8'}),{mode:0o600});
  const pages=[queryPage('page1','query cursor'),propertyPage('a','property cursor'),propertyPage('b',null),
    queryPage('page2',null),propertyPage('c','property cursor'),propertyPage('d',null)];
  let beforeResponse: ((request:Exchange)=>unknown) | undefined;
  let resolutions=0;
  const providerHttps=await openHttpsExchangeFixture(t,{
    routes:[{async handle(request){
      await beforeResponse?.(request);
      const body=pages[providerHttps.seen().length-1];
      assert.notEqual(body,undefined);
      return {body};
    }}],
    faults:losePropertyReply?[{method:'GET',kind:'lose-reply'}]:[],
  });
  const state={
    get requests(){return providerHttps.seen();},
    get resolutions(){return resolutions;},
    set beforeResponse(callback:((request:Exchange)=>unknown)|undefined){beforeResponse=callback;},
  };
  const snapshot=databaseSnapshot();
  const resource='tasks',connection='notion:workspace';
  const accountWire=canonicalJson({version:'actql-execution-account-config/0.1',account_id:'database-reader',entries:[{
    entry_id:'database',outcome:'allow',principal:{all:true},connection:{any_of:[connection]},
    resource:{any_of:[resource]},operation:{any_of:['read']},exclusions:[]}]});
  const accountPath=join(root,'database-account.json');await writeFile(accountPath,accountWire,{mode:0o600});
  let authorization:OpenSiteOptions['authorization'] & SourceOptions['authorization'];
  if(currentAccountFile){
    const context=Object.freeze({principal:'operator',contextCid:hash('original-database-account-context')});
    const gate=await createLocalAuthorizationGate({accountConfig:accountPath,principal:'operator',context}),issued=new WeakSet<object>();
    authorization=Object.freeze({...gate,context,issued:(decision:unknown)=>issued.has(decision as object),authorize:async(...args:Parameters<typeof gate.authorize>)=>{
      const decision=await gate.authorize(...args);issued.add(decision);return decision;
    }});
  }else authorization=await installRowSourceAuthorization({root,principalId:'operator',connectorRegistration:'notion',
    accountConfiguration:accountWire});
  const specification=checked(provider.notionDatabaseReadSnapshotRelationSpecification(snapshot,resource,...savedLimits)) as string;
  const declaration=checked(common.clientProgramRowSourceRestoreRelationDeclaration('workspace','notion','notion/0.1',specification,undefined));
  const declared=JSON.parse(common.clientProgramRowSourceDeclarationJson(declaration)) as CatalogDeclaredSource & SourceOptions['declared'];
  const environment=rowSourceCheckEnvironment(await readFile(new URL('spec/local-check-environment.json',repo),'utf8'),declared);
  const runtimeBundleCid=hash(await readFile(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',repo)));
  const site=await openRowSourceCredentialSite({profile:{credentialPrivateKeyPath,
    credentialAuthorityId:'notion-row-site',credentialKeyId:'key',journalRoot:join(root,'ordinary-database-journal'),
    resourceOrigin:providerHttps.origin,namespaceId:'original-database',environment:'fixture',siteKey:'database-site',siteGeneration:1},
    principalId:'operator',authorization,connection,connectorRegistration:'notion',connectorRevision:'notion/0.1',
    runtimeBundleCid,commonMoon:common,ca:providerHttps.ca,resolveSecret:async()=>{resolutions++;return 'notion-fixture-token';},
    admitsApprovalTarget:()=>false}) as RunSite;
  t.after(()=>site.close());
  const capacity=common.clientProgramRowSourceProviderCapacity(1048576n,1048576n);assert.ok(capacity);
  const factory=createNotionDatabaseReaderFactory({moon:provider,snapshot,site,capacity,resource,
    limits:databaseReaderLimits,maxSecretBytes:128});
  const source=await createInstalledRowSource({moon:common,declaration,declared,environmentWire:environment.wire,
    connectorId:'workspace',connectorRegistration:'notion',connectorRevision:'notion/0.1',site,authorization,
    readOperation:NOTION_DATA_SOURCE_READ_OPERATION,
    physicalTarget:(resource:string,fields:readonly string[])=>Object.freeze({resource,fields:Object.freeze([...fields]),snapshotCid:
      checked(provider.notionDatabaseReadSnapshotSourceCid(snapshot))}),
    bindingCid:hash('original-database-test-binding'),
    limits:{maxPages:databaseReaderLimits.maxPages,maxPageBytes:16384,maxPageRows:10,maxCaptureRows:8},
    providerReader:factory});
  t.after(()=>source.close());
  const prepare=async()=>{
    const env=JSON.parse(source.environmentWire) as SourceCheckEnvironment,
      view=env.schema_snapshots.find(x=>x.source_ref===source.sourceReadAccesses[0].sourceRef)!;
    const check=common.clientProgramCheckEnvironment(source.environmentWire,env.evidence_bundle_cid,false,false,true,false,false,false,false);assert.ok(check);
    const publication=JSON.stringify({environmentCid:env.evidence_bundle_cid,aliases:[{name:'notion.tasks',sourceRef:view.source_ref,
      sourceViewContractCid:view.source_view_contract_cid,schemaContractCid:view.carrier_schema_contract_cid}]});
    // Exercise the managed Query path and retain the system fields asserted by the consumer.
    const outcome=common.clientProgramPrepareSourceWithParameters(
      'SELECT id, title, amount, resource, version FROM notion.tasks WHERE TRUE','sql',check,publication,undefined,undefined);
    const preparedProgram=common.clientProgramPreparationReady(outcome);assert.ok(preparedProgram,common.clientProgramPreparationIssueCode(outcome));
    const aoa=JSON.parse(await readFile(new URL('spec/contracts/actql-aoa.json',repo),'utf8'));
    const registry=await readFile(new URL('spec/dependencies/aoa-pipeline-registry.json',repo),'utf8');
    const values=JSON.stringify(aoa.execution_contracts['REL.values']),
      fragment=JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
      ordered=JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
    const contracts=checked(common.clientPrepareInstalledSequenceContracts(registry,values,fragment,ordered)) as ContractRegistry;
    const input={preparedProgram,registry:contracts,values,fragment,ordered};
    const preparedSource=await source.prepare(input),plan=source.ledgerCapacity(preparedSource);
    const ledger=common.clientProgramPrepareSingleCapturedLocalInstalledLedger(preparedProgram,plan.capacity,
      plan.transferBytes,plan.executionBytes,input.registry,input.values,input.fragment,input.ordered);assert.ok(ledger);
    return{...input,preparedSource,ledger};
  };
  const retain=async(value:unknown,ledger:unknown)=>{
    pending.add({value,ledger,source,snapshot,root});
    await writeFile(join(root,'database-row-custody.json'),JSON.stringify({cleanupConfirmed:false,
      sourceCid:checked(provider.notionDatabaseReadSnapshotSourceCid(snapshot)),
      usage:common.clientProgramMultiCapturedLedgerUsage(ledger).map(x=>typeof x==='bigint'?x.toString():x)}),{mode:0o600});
  };
  return{root,state,snapshot,source,site,factory,capacity,prepare,retain,common,provider,accountPath,accountWire};
}
