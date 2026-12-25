// Trusted installed RowRun caller only. Catalog owns the saved schema and
// pending property originals; the existing Site owns each operation's grant.
// The RowRun supplies capacity; this reader retires its own response workspace.
import {types} from 'node:util';
import {checked} from '../../../host-common/runtime-result.mjs';
import {ownInvocationAuthorization,invocationBindingsMatch} from '../../../host-common/owned-invocation-context.mjs';
import {openHttpsCredentialBinding,closeHttpsCredentialBinding} from '../../../site-node/https-credential-resource.mjs';
import {createNotionDataSourceReader,NOTION_DATA_SOURCE_READ_OPERATION as queryOperation} from './data-source-read.fixture.mjs';
import {NOTION_PROPERTY_READ_OPERATION as propertyOperation} from './property-item-reader.fixture.mjs';
import type {NotionReadPhase,NotionReadScope} from './property-item-reader.fixture.mjs';
import type {openRowSourceCredentialSite} from '../../../host-node/installed-row-source.mjs';

type QueryOptions = Parameters<typeof createNotionDataSourceReader>[0];
type QueryReader = ReturnType<typeof createNotionDataSourceReader>;
type QueryBindings = NonNullable<QueryOptions['moon']>;
type Site = Extract<Awaited<ReturnType<typeof openRowSourceCredentialSite>>, {issueReadGrant:(...args:never[])=>unknown}>;
type OpenBindingOptions = Parameters<typeof openHttpsCredentialBinding>[0];
type RunAuthority = Extract<OpenBindingOptions,{control:{kind?:never}}>;
type Credential = Omit<RunAuthority,'scope'|'maxSecretBytes'>;
type Authorization = ReturnType<typeof ownInvocationAuthorization>;
type Scope = NotionReadScope & Readonly<{runInvocationCid?:unknown;dispatchRequestCid?:unknown}>;
type Operation = typeof queryOperation | typeof propertyOperation;
type Binding = ReturnType<typeof openHttpsCredentialBinding>;
type SnapshotBindings = Readonly<{
  notionDatabaseReadSnapshotDeclaration(snapshot:unknown):unknown;
  notionDatabaseReadSnapshotSource(snapshot:unknown):unknown;
  notionDatabaseReadSnapshotContracts(snapshot:unknown):unknown;
}>;
type FactoryInput = Readonly<{moon:QueryBindings & SnapshotBindings;snapshot:unknown;
  site:Readonly<{credential:Credential;issueReadGrant:Site['issueReadGrant']}>;
  capacity:unknown;resource:string;limits:QueryOptions['limits'];maxSecretBytes:number}>;
type ReaderOptions = Readonly<{
  rowRun:Readonly<{acquisition:unknown;run:unknown;requestId:unknown;runInvocationCid:unknown;dispatchRequestCid:unknown}>;
  resource:string;operation:string;signal?:AbortSignal;
  verifyRead():unknown;
  authorizationFor(index:number):unknown;
  chargePage:QueryOptions['chargeResponse'];
  consumeObservation:QueryOptions['consumeObservation'];
  consumePage:QueryOptions['consumePage'];
}>;
type Coordinates = Readonly<{pageId:unknown;propertyId:unknown}>;
type PropertyRecord = {original:Readonly<{request:unknown;column:number;coordinates:Coordinates;ordinal:number}>;
  authorization:Authorization|undefined};

const fail:(code:string)=>never=code=>{throw Object.assign(new Error(code),{code});};
const positive=(value:number)=>Number.isSafeInteger(value)&&value>0&&value<=2147483647;
const text=(value:unknown):value is string=>typeof value==='string'&&value.length>0&&value.isWellFormed();
function data<Data extends object,Key extends keyof Data>(value:Data,name:Key):Data[Key]{
  if(value===null||typeof value!=='object'||types.isProxy(value))fail('InvalidNotionDatabaseReader');
  const d=Object.getOwnPropertyDescriptor(value,name);
  if(!d||!Object.hasOwn(d,'value'))fail('InvalidNotionDatabaseReader');
  return d.value;
}
function methods<Data extends object,Key extends keyof Data>(value:Data,names:readonly Key[]):Pick<Data,Key>{
  return Object.freeze(Object.fromEntries(names.map(name=>{
    const fn=data(value,name);if(typeof fn!=='function')fail('InvalidNotionDatabaseReader');
    return[name,fn];
  }))) as Pick<Data,Key>;
}

// A normal trusted installation must supply the same-runtime capacity and
// authenticate its saved snapshot before selecting this factory. A snapshot's
// public CID/decoded body does not perform either operational admission.
export function createNotionDatabaseReaderFactory({moon,snapshot,site,capacity,resource,limits,maxSecretBytes}:FactoryInput){
  if(capacity===undefined||capacity===null)fail('NotionReaderCapacityUnavailable');
  if(!text(resource)||!positive(maxSecretBytes))fail('InvalidNotionDatabaseReader');
  const bounded=Object.freeze({...limits});
  if(!positive(bounded.maxTotalRows)||!positive(bounded.maxColumns)||
      !positive(bounded.maxPropertyPages)||!positive(bounded.maxRowsWireBytes)||
      !positive(bounded.maxRowsWireNodes)||!positive(bounded.maxRowsWireDepth))fail('InvalidNotionDatabaseReader');
  const maxProperties=bounded.maxTotalRows*bounded.maxColumns;
  if(!Number.isSafeInteger(maxProperties)||maxProperties>2147483647)fail('InvalidNotionDatabaseReader');
  const names=['notionDatabaseReadSnapshotDeclaration','notionDatabaseReadSnapshotSource',
    'notionDatabaseReadSnapshotContracts',
    'notionPropertyRequestMatchesBinding','notionPropertyRequestJson',
    'notionDataSourceReadMatches','notionDataSourceMetadataJson','notionDataSourceReadSchemaJson',
    'notionProjectQueryPage','notionQueryPageMetadataJson','notionStartReadRow','notionReadRowPendingJson',
    'notionStartColumnPropertyRequest','notionCompleteReadRowProperty','notionReadPageRowsJson',
    'notionProjectPropertyItemPage','notionPropertyItemPageComplete','notionNextPropertyRequest','notionCompletedPropertyJson'] as const;
  const ports=methods(moon,names),call=(name:typeof names[number],...args:unknown[]):unknown=>Reflect.apply(ports[name]!,moon,args);
  const provider=Object.freeze(Object.fromEntries(names.map(name=>[name,(...args:unknown[])=>call(name,...args)]))) as QueryBindings;
  const declaration=checked(call('notionDatabaseReadSnapshotDeclaration',snapshot));
  const source=checked(call('notionDatabaseReadSnapshotSource',snapshot));
  const readContracts=checked(call('notionDatabaseReadSnapshotContracts',snapshot));
  if(call('notionDataSourceReadMatches',readContracts,declaration,source)!==true)fail('ForeignNotionDatabaseSnapshot');
  const sitePorts=methods(site,['issueReadGrant']),credential=data(site,'credential');
  if((data(credential,'control') as {kind?:unknown})?.kind==='installation-metadata')fail('ForeignNotionDatabaseCredential');
  const preparations=new WeakSet<object>();
  const factory=Object.freeze({capacity,prepare(options:ReaderOptions){
    if(this!==factory)fail('ForeignNotionDatabaseReaderFactory');
    const owner=data(options,'rowRun'),acquisition=data(owner,'acquisition');
    if(acquisition===null||typeof acquisition!=='object'||preparations.has(acquisition))fail('NotionDatabaseReaderAlreadyPrepared');
    if(data(options,'resource')!==resource||data(options,'operation')!==queryOperation)fail('ForeignNotionDatabaseReader');
    const run=data(owner,'run'),requestId=data(owner,'requestId'),runInvocationCid=data(owner,'runInvocationCid'),
      dispatchRequestCid=data(owner,'dispatchRequestCid');
    if(!run||!text(requestId)||!text(runInvocationCid)||!text(dispatchRequestCid))fail('InvalidNotionDatabaseReader');
    const callbacks=methods(options,['verifyRead','authorizationFor','chargePage','consumeObservation','consumePage']);
    const invoke=(name:keyof typeof callbacks,...args:unknown[]):unknown=>Reflect.apply(callbacks[name],options,args);
    let stop:AbortController|undefined=new AbortController();
    const originalSignal=data(options,'signal');
    let signal:AbortSignal|undefined=originalSignal===undefined?stop.signal:AbortSignal.any([originalSignal,stop.signal]);
    // One original factory invocation per acquisition; failure never reopens it.
    preparations.add(acquisition);
    let phase:NotionReadPhase='ready',child:QueryReader|undefined,binding:Binding|undefined,transportClosed=false,
      transportFailure:{cause:unknown}|undefined,primary:{cause:unknown}|undefined;
    let stopped=false,readPending=false,retired=false;
    let completedChild:ReturnType<QueryReader['observe']>|undefined,completedOccurrences=0;
    const properties=new Map<string,PropertyRecord>();
    const closeTransport=()=>{
      if(binding!==undefined&&!transportClosed){
        try{transportClosed=closeHttpsCredentialBinding(binding)==='closed';}
        catch(cause){transportFailure??={cause};throw cause;}
      }
    };
    const verify=async (operation:Operation)=>{
      if(operation!==queryOperation&&operation!==propertyOperation)fail('ForeignNotionDatabaseOperation');
      signal!.throwIfAborted();const decision=await invoke('verifyRead');signal!.throwIfAborted();return decision;
    };
    const coordinates=(request:unknown):Coordinates=>{
      const wire=checked(call('notionPropertyRequestJson',request,bounded.maxRowsWireBytes,
        bounded.maxRowsWireNodes,bounded.maxRowsWireDepth));
      const value=JSON.parse(wire as string) as Coordinates;
      return Object.freeze({pageId:value.pageId,propertyId:value.propertyId});
    };
    let initial:Authorization|undefined;
    const retireWorkspace=()=>{
      if(retired||!stopped||readPending||phase!=='succeeded'||!transportClosed||transportFailure!==undefined)return;
      // The managed reader never returns the raw result. Its child owns the
      // response bytes, nested projections and consumed tickets. The separate
      // captured relation already belongs to the RowRun.
      completedChild=child?.observe();
      completedOccurrences=properties.size;
      properties.clear();
      child=undefined;binding=undefined;initial=undefined;stop=undefined;signal=undefined;
      retired=true;
    };
    const selectedProperty=async (selected:Parameters<NonNullable<QueryOptions['propertyAuthorizationFor']>>[0])=>{
      if(selected.declaration!==declaration||selected.source!==source||selected.readContracts!==readContracts||
          selected.operation!==propertyOperation||!Number.isSafeInteger(selected.column)||selected.column<0||
          !Number.isSafeInteger(selected.queryIndex)||selected.queryIndex<0||
          !Number.isSafeInteger(selected.rowIndex)||selected.rowIndex<0||
          call('notionPropertyRequestMatchesBinding',selected.originalRequest,readContracts,selected.column)!==true)fail('ForeignNotionDatabaseProperty');
      const key=selected.queryIndex+'/'+selected.rowIndex+'/'+selected.column;
      if(properties.has(key)||properties.size>=maxProperties)fail('NotionDatabasePropertyLimit');
      const original=Object.freeze({request:selected.originalRequest,column:selected.column,
        coordinates:coordinates(selected.originalRequest),ordinal:properties.size});
      // Retain the actual pending occurrence before awaiting its Account check.
      const record:PropertyRecord={original,authorization:undefined};properties.set(key,record);
      const decision=await verify(propertyOperation);
      if(call('notionPropertyRequestMatchesBinding',original.request,readContracts,original.column)!==true)fail('ForeignNotionDatabaseProperty');
      const grant=Reflect.apply(sitePorts.issueReadGrant,site,[{operation:propertyOperation,decision,
        resource,runInvocationCid,dispatchRequestCid,maxUses:bounded.maxPropertyPages}]) as ReturnType<Site['issueReadGrant']>;
      const authorization=ownInvocationAuthorization({...grant,useId:requestId+'-property-'+original.ordinal+'-0'});
      if((authorization.scope as Scope).operation!==propertyOperation||
          !invocationBindingsMatch(authorization.scope,initial!.scope))fail('ForeignNotionDatabaseProperty');
      record.authorization=authorization;
      await verify(propertyOperation);return authorization;
    };
    const authorizationFor=async (input:Parameters<QueryOptions['authorizationFor']>[0])=>{
      if(input.operation===queryOperation)return invoke('authorizationFor',input.index);
      if(input.operation!==propertyOperation)fail('ForeignNotionDatabaseOperation');
      const record=properties.get(input.queryIndex+'/'+input.rowIndex+'/'+input.column);
      if(record?.authorization===undefined||!Number.isSafeInteger(input.index)||input.index<0||
          input.index>=bounded.maxPropertyPages||
          call('notionPropertyRequestMatchesBinding',input.originalRequest,readContracts,input.column)!==true)fail('ForeignNotionDatabaseProperty');
      const target=coordinates(input.originalRequest);
      if(target.pageId!==record.original.coordinates.pageId||target.propertyId!==record.original.coordinates.propertyId)fail('ForeignNotionDatabaseProperty');
      await verify(propertyOperation);
      return Object.freeze({...record.authorization,useId:requestId+'-property-'+record.original.ordinal+'-'+input.index});
    };
    const handle=Object.freeze({
      async read(){
        if(this!==handle)fail('ForeignNotionDatabaseReader');
        if(phase!=='ready')fail('NotionDatabaseReaderAlreadyStarted');phase='reading';readPending=true;
        try{
          await verify(queryOperation);
          initial=ownInvocationAuthorization(await invoke('authorizationFor',0));
          if((initial.scope as Scope).operation!==queryOperation||(initial.scope as Scope).runInvocationCid!==runInvocationCid||
              (initial.scope as Scope).dispatchRequestCid!==dispatchRequestCid)fail('ForeignNotionDatabaseRun');
          await verify(queryOperation);
          binding=openHttpsCredentialBinding({...credential,scope:initial.scope as RunAuthority['scope'],maxSecretBytes});
          child=createNotionDataSourceReader({moon:provider,declaration,source,readContracts,
            initialAuthorization:initial,propertyAuthorizationFor:selectedProperty,
            credential:{...credential,binding},authorizationFor,current:verify,
            chargeResponse:body=>invoke('chargePage',body),
            consumeObservation:charge=>invoke('consumeObservation',charge),
            consumePage:(rows,ticket)=>invoke('consumePage',rows,ticket),limits:bounded,signal});
          await child.read();phase='succeeded';
        }catch(cause){phase='failed';primary={cause};throw cause;}
        finally{
          try{closeTransport();}catch(cause){
            phase='failed';
            if(primary===undefined){primary={cause};throw cause;}
          }finally{readPending=false;}
          retireWorkspace();
        }
      },
      requestStop(reason?:unknown){
        if(this!==handle)fail('ForeignNotionDatabaseReader');
        if(retired)return;
        stopped=true;stop!.abort(reason);child?.requestStop(reason);
        closeTransport();retireWorkspace();
      },
      retry(){
        if(this!==handle)fail('ForeignNotionDatabaseReader');
        if(!stopped)fail('NotionDatabaseReaderStopRequired');
        if(retired)return;
        closeTransport();retireWorkspace();
      },
      observe(){
        if(this!==handle)fail('ForeignNotionDatabaseReader');
        return Object.freeze({phase,transportClosed,transportFailure:transportFailure!==undefined,
          propertyOccurrences:retired?completedOccurrences:properties.size,
          child:retired?completedChild:child?.observe(),cleanupConfirmed:retired});
      },
    });return handle;
  }});return factory;
}
