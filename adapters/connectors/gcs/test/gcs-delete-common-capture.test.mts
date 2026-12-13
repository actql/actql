// Common/GCS object mutation and cold reconciliation through the combined Journal.
// The physical provider port is controlled. The Host, its credential Site,
// the GCS request owner, and encrypted capture run through their real paths.
import assert from 'node:assert/strict';
import {createHash,generateKeyPairSync} from 'node:crypto';
import {readFile,writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {userInfo} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import * as common from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as gcs from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {createInstalledRowEffect, installedRowEffectConstructionLimits} from '../../../host-node/installed-row-effect.mjs';
import {installRowSourceAuthorization,rowSourceCheckEnvironment} from '../../../host-node/installed-row-source.mjs';
import {combinedRowFixtureAccount, combinedRowFixtureKeys, openCombinedRowEffectFixture}
  from '../../../host-node/fixtures/combined-row-effect.fixture.mjs';
import {prepareInstalledPhysicalWritePlanRecipe} from '../../../host-node/installed-effect-plan.mjs';
import {restoreGcsSourceDeclaration} from '../host/gcs-source-declaration.mjs';
import {openGcsCredentialSite} from '../site/gcs-credential-site.mjs';
import {prepareGcsObjectBinding,createGcsMutationRequestChild,readGcsObjectTarget,
  borrowOwnedGcsObjectDeleteTarget,borrowOwnedGcsMetadataPatchTarget,ownedGcsObjectRequestCid,restoreOwnedGcsObjectMutationRequest,
  sendOwnedGcsObjectRequest,projectOwnedGcsObjectResponse} from '../site/gcs-owned-object-request.mjs';

type EffectInput = Parameters<typeof createInstalledRowEffect>[0];
type Effect = Awaited<ReturnType<typeof createInstalledRowEffect>>;
type ChildOptions = Parameters<typeof createGcsMutationRequestChild>[0];
type Child = ReturnType<typeof createGcsMutationRequestChild>;
const objectRuntime = gcs as unknown as ChildOptions['moon'];
type Site = Extract<Awaited<ReturnType<typeof openGcsCredentialSite>>, {issueReadGrant: unknown}>;
type Driver = NonNullable<EffectInput['driver']>;
type TargetView = ReturnType<typeof borrowOwnedGcsObjectDeleteTarget | typeof borrowOwnedGcsMetadataPatchTarget>;
type ObjectRequest = Parameters<typeof borrowOwnedGcsObjectDeleteTarget>[0];
type Mapping = Readonly<{target_ref: string; mapping_ref: string; mapping_contract_cid: string}>;
type Context = Readonly<{
  member: Readonly<{kind: string; resource: string}>;
  value: unknown; selector: string; rowIndex: number;
  authorizationForRow(): Promise<Readonly<{useId: string; scope: object}>>;
  assertCurrent?(): void; signal?: AbortSignal;
}>;
type Entry = Readonly<{request: ObjectRequest}>;
type CredentialCall = Readonly<{operations: ReadonlyMap<string, Readonly<{method: string}>>}>;
type Response = 'unsent' | 'saved' | 'lost';
type Mutation = 'delete' | 'patch_metadata';
type Recovery = Readonly<{durable: {connectorRecovery?: readonly {kind: string; wire: string; observationCid: string}[]}}>;
type Transport = Parameters<typeof sendOwnedGcsObjectRequest>[0];
type WriteObservation = Parameters<typeof projectOwnedGcsObjectResponse>[1];
type Grant = Awaited<ReturnType<Context['authorizationForRow']>>;
const rootURL=new URL('../../../../',import.meta.url);
const wire=(value: unknown)=>canonicalJson(value,{dataKeys:true});
const cid=(value: unknown)=>`sha256:${createHash('sha256').update(typeof value==='string'||Buffer.isBuffer(value)?value:wire(value)).digest('hex')}`;
const name='in/é%2F.csv';
const raw=Buffer.from('{"bucket":"bucket","name":"in/é%2F.csv","generation":"9007199254740993","metageneration":"2","size":"7","metadata":{"keep":"=é\\r\\n","actql-request":"previous-marker"}}');
const patchMarker=cid('the original PATCH request');
const patchMetadata={'é':'=exact\r\n'};
const patchResponse=Buffer.from(JSON.stringify({bucket:'bucket',name,
 generation:'9007199254740993',metageneration:'3',size:'7',contentType:'text/csv',
 metadata:{...patchMetadata,'actql-request':patchMarker}}));
const program=(mapping: Mapping,kind: Mutation='delete')=>{
 const selection={target:mapping.target_ref,mapping:mapping.mapping_ref,from:{result:'selected'},id:'name'};
 return {version:'actql/0.1',id:kind==='delete'?'gcs-original-delete-capture':'gcs-original-patch-capture',stages:[{
  id:'original',inputs:{},steps:[{values:{schema:{name:{type:'string',nullable:false}},rows:[{name}]},as:'rows'}],
  results:{selected:{from:'rows',fields:['name']}},
  effects:{remove:kind==='delete'?{delete:selection}:{update:{...selection,
   set:{content_type:{literal:'text/csv'},metadata:{literal:patchMetadata}}}}}}],
  results:{answer:{from:{stage:'original',result:'selected'}}}};
};

async function fixture(t: TestContext,{substituteTarget=false,response='unsent',kind='delete'}:
  {substituteTarget?: boolean; response?: Response; kind?: Mutation} = {}){
 const isDelete=kind==='delete', effectKind=isDelete?'delete':'update';
 const operation=isDelete?'gcs:object:delete':'gcs:object:metadata:update';
 const method=isDelete?'DELETE':'PATCH';
 const observedResponse=isDelete?Buffer.alloc(0):patchResponse;
 const lostReply=Object.freeze(Object.assign(new Error('The original GCS mutation reply was lost'),{cleanupPending:true}));
 const transportFailures: unknown[]=[];
 const projectedBodies: Buffer[]=[];
 const scratch=await createOwnedScratch({parent:new URL('../../../../_build/',import.meta.url).pathname,
  prefix:'gcs-common-mutation-',label:'Actual Common/GCS original object mutation'});
 const root=scratch.path,closes: (() => unknown)[]=[],children: Child[]=[];
 const effects: Effect[]=[],sites: Site[]=[];
 const state={reads:0,sends:0,children:0,projections:0,readUses:[] as string[]};
 t.after(async()=>{
  for(const close of closes.reverse())await close();
  for (const effect of effects.reverse()) effect.close();
  for (const site of sites.reverse()) site.close();
  for(const child of children){if(child.status().pending)await child.retry();assert.equal(child.status().pending,false);}
  scratch.passed();
 });
 const connection='gcs:project/bucket', resource='objects';
 const resultNames = response === 'unsent' ? [] : ['answer'];
 const principalId = response === 'unsent' ? 'principal-a' : userInfo().username;
 const account= response === 'unsent' ? wire({version:'actql-execution-account-config/0.1',account_id:'gcs-delete-component',
  entries:[{entry_id:'read',outcome:'allow',principal:{all:true},connection:{any_of:['gcs:project/bucket']},
    resource:{any_of:['objects']},operation:{any_of:['read']},exclusions:[]}]})
    : combinedRowFixtureAccount(connection,resource,{resultNames});
 const profile={version:'actql-installed-gcs-source/0.1',connectorId:'exports',project:'project',bucket:'bucket',prefix:'in/',
  mediaType:'application/pdf',siteProfilePath:join(root,'site.json'),accountConfigurationWire:account,
  limits:{maxListingItems:3,maxExaminedItems:9,maxPages:4,maxAttempts:4,maxListingBytes:32768,
   maxDurationMs:10000,maxPathBytes:1024,maxPageBytes:8192,maxPageItems:9,maxRequestBytes:4096,maxContentBytes:4096}};
 const{declared}=restoreGcsSourceDeclaration(common,profile,undefined,{includeObjects:true});
 const declarationWire=JSON.stringify(declared);
 const bindingWith=(contractCid: string)=>prepareGcsObjectBinding(gcs,{kind,bucket:'bucket',prefix:'in/',
  catalogCid:declared.catalog_cid,installationCid:cid('same original installation'),contractCid,
  permissions:['storage.objects.get',isDelete?'storage.objects.delete':'storage.objects.update'],metadata:{maxBytes:8192,maxNodes:1000,maxDepth:16,maxEntries:16},
  maxPathBytes:4096,maxBodyBytes:8192,maxIdentityBytes:16384});
 const mappingOf=(binding: unknown)=>checked(gcs.gcsObjectMutationMappingJson(binding,declarationWire,'exports',1000000,100000,64)) as string;
 const mappingWire=mappingOf(bindingWith(cid('declaration preparation only'))),mapping: Mapping=JSON.parse(mappingWire);
 const environment=rowSourceCheckEnvironment(await readFile(new URL('spec/local-check-environment.json',rootURL),'utf8'),declared as unknown as Parameters<typeof rowSourceCheckEnvironment>[1],[mappingWire]);
 const keys=generateKeyPairSync('ed25519'),key=join(root,'credential.key');
 await writeFile(key,keys.privateKey.export({format:'pem',type:'pkcs8'}),{mode:0o600});
 const runtimeBundleCid=cid(await readFile(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',rootURL)));
 const hostKeys=combinedRowFixtureKeys(), directory=join(root,'host');
 const observedRequests: string[] = [];
 const failures: unknown[] = [];
 const open=async(authorizeEvidenceRead?:
  Parameters<typeof openCombinedRowEffectFixture>[0]['authorizeEvidenceRead'])=>{
  const views=new WeakMap<ObjectRequest, TargetView>();
  const binding=bindingWith(mapping.mapping_contract_cid);
  assert.equal(mappingOf(binding),mappingWire,'actual binding and same Mapping must have exact correspondence');
  const authorization=await installRowSourceAuthorization({root,principalId,connectorRegistration:'gcs',accountConfiguration:account});
  const site=await openGcsCredentialSite({profile:{credentialPrivateKeyPath:key,credentialAuthorityId:'component-authority',
   credentialKeyId:'component-key',journalRoot:join(root,'credential-journal'),namespaceId:'namespace-a',environment:'test',
   siteKey:'same-original-site',siteGeneration:1,resourceOrigin:'https://storage.googleapis.com'},
   principalId,authorization,connection,connectorRegistration:'gcs',connectorRevision:'gcs/0.1',
   runtimeBundleCid,commonMoon:common,admitsApprovalTarget:()=>false,
   resolveSecret:async()=>assert.fail('The explicit transport control never resolves a credential')}) as Site;
  sites.push(site);
  const requestCid=(request: ObjectRequest)=>ownedGcsObjectRequestCid(request,binding);
  const callRead=async (options: CredentialCall)=>{
    assert.equal(options.operations.get('gcs:file:read')!.method,'GET');
    state.reads++;
    return{accepted:true,useCid:cid('original read control'),statusCode:200,headers:[],body:raw};
  };
  const driver={kinds:[effectKind],targetRead:{operation:'gcs:file:read'},writeOperation:()=>operation,
   prepareRequest(){assert.fail('Original object mutation must not use a pure fallback');},
   prepareRequestChild(context: Context){
    assert.equal(context.member.kind,effectKind);assert.equal(context.member.resource,'objects');
    if(isDelete)assert.equal(context.value,undefined);
    assert.equal(context.selector,name);assert.equal(context.rowIndex,0);
    assert.equal(typeof context.authorizationForRow,'function');state.children++;
    const child=createGcsMutationRequestChild({moon:objectRuntime,binding,kind,name:context.selector,value:isDelete?{}:context.value,
     valueEncoding:'effect_value',...(isDelete?{}:{marker:patchMarker}),
     maxRequestBytes:4096,maxProjectionBytes:8192,maxSecretBytes:128,credential:site.credential as unknown as ChildOptions['credential'],
     authorizationForRow:async()=>{const grant=await context.authorizationForRow();state.readUses.push(grant.useId);return grant;},
     assertCurrent(){if(!site.referenceCurrent())throw new Error('OriginalSiteRetired');context.assertCurrent?.();},
     signal:context.signal,callResource:callRead});
    children.push(child);
    return Object.freeze({async prepare(){const original=await child.prepare();
      const borrow=isDelete?borrowOwnedGcsObjectDeleteTarget:borrowOwnedGcsMetadataPatchTarget;
      views.set(original.request,borrow(original.request,8192,binding));return original;},
     release:()=>child.release(),retry:()=>child.retry(),status:()=>child.status()});
   },
   requestFacts(request: ObjectRequest & {before: {name: string}}){requestCid(request);
    return {target:substituteTarget?'in/foreign':request.before.name,...(isDelete?{}:{value:request.value})};},requestCid,
   recheckRequests({entries}: {entries: readonly Entry[]}){for(const entry of entries)requestCid(entry.request);},
   async observeTargets({entries,authorizationForRow}: {entries: readonly Entry[]; authorizationForRow(row: number): Promise<Grant>}){
    return Promise.all(entries.map(async (entry,index)=>{
     const view=views.get(entry.request);
     if(view!==undefined)return view.readFor(entry.request);
     assert.notEqual(response,'unsent','the same original child must supply before');
     const observation=await readGcsObjectTarget({moon:objectRuntime,binding,name,
       authorization:await authorizationForRow(index),credential:site.credential as unknown as ChildOptions['credential'],
       maxRequestBytes:4096,callResource:callRead});
     assert.deepEqual(observation.observation.body,raw);
     return {identity:name,versionCid:cid(raw),before:{name,content_type:null,metadata:{$json:{keep:'=é\r\n'}}}};
    }));
   },
   footprint:()=>({providerNamespace:'gcs',resourceKind:'file',boundaryCid:declared.catalog_cid}),
   recoveryEntry:({entries}: {entries: readonly Entry[]})=>({kind:'gcs-object-mutation-originals',observationCid:cid(raw),
     wire:wire({original:raw.toString('base64'),requests:entries.map(({request})=>({
       cid:requestCid(request),body:request.body,changes:isDelete?{}:request.value}))})}),
   recoverRequests({durable}: Recovery){
     assert.notEqual(response,'unsent','capture-only fixture must not recover');
     const retained=durable.connectorRecovery?.[0];
     assert.ok(retained);
     assert.equal(retained.kind,'gcs-object-mutation-originals');
     const material=JSON.parse(retained.wire) as {original:string;requests:{cid:string;body:string;changes:unknown}[]};
     assert.equal(material.requests.length,1);
     const original=Buffer.from(material.original,'base64');
     assert.equal(cid(original),retained.observationCid);
     return {requests:[material.requests.map(request=>restoreOwnedGcsObjectMutationRequest({moon:objectRuntime,
       binding,name,responseStatus:200,responseHeaders:[],responseBytes:original,responseSha256:retained.observationCid.slice(7),
       changesBytes:Buffer.from(wire(request.changes)),body:request.body,requestCid:request.cid,maxProjectionBytes:8192}))]};
   },
   async send({request,authorization,credential,physicalOperation}: Pick<Transport,'request'|'authorization'|'credential'> &
     {physicalOperation?: {chargeBytes(bytes: bigint): void;
       retainPhysicalChild(child: {status(): {pending: boolean}}): void}}){
     assert.notEqual(response,'unsent','Required approval capture must never send');
     let pending=true;
     physicalOperation?.retainPhysicalChild({status:()=>({pending})});
     try {
      physicalOperation?.chargeBytes(BigInt(Buffer.byteLength(request.path)));
      return await sendOwnedGcsObjectRequest({request,authorization,credential,maxRequestBytes:4096,maxResponseBytes:8192,
       callResource:async (options: CredentialCall)=>{
         assert.equal(options.operations.get(operation)!.method,method);
         state.sends++;
         if(!isDelete)assert.deepEqual(JSON.parse(request.body),{contentType:'text/csv',
          metadata:{...patchMetadata,'actql-request':patchMarker,keep:null}});
         assert.equal(state.sends,1,'the original object mutation must not be repeated');
         if(response==='lost')throw lostReply;
         return {accepted:true,useCid:cid('original write control'),statusCode:isDelete?204:200,headers:[],body:observedResponse};
       }});
     } catch(error) {
      transportFailures.push(error);
      failures.push(error instanceof Error ? error.message : String(error));
      throw error;
     } finally {
      pending=false;
     }
   },
   project({request,observation}: {request:ObjectRequest;observation:WriteObservation}){
     assert.notEqual(response,'unsent','No mutation response is available before approval');
     const projected=projectOwnedGcsObjectResponse(request,observation,8192);
     assert.ok(observation.body instanceof Uint8Array);
     projectedBodies.push(Buffer.from(observation.body));
     state.projections++;
     if(response==='saved' && state.projections===1)throw new Error('GcsFixtureStoppedBeforeMutationProjection');
     return projected;
   }};
  const measurement=Object.freeze({nodes:1000n,text:16384n,wire:16384n});
  const managedPlanRecipe=prepareInstalledPhysicalWritePlanRecipe({
   moon:common as unknown as Parameters<typeof prepareInstalledPhysicalWritePlanRecipe>[0]['moon'],
   operation,inputLimits:installedRowEffectConstructionLimits(),
   construction:Object.freeze({retained:measurement,workspace:measurement}),
   limits:Object.freeze({maxRequestBytes:profile.limits.maxRequestBytes,maxRecoveryBytes:8192,
    maxResponseBytes:8192,maxOutcomeBytes:8192,maxTransferBytes:8192})});
  const effect=await createInstalledRowEffect({moon:common as unknown as EffectInput['moon'],managedPlanRecipe,mappings:[{resource:'objects',mappingRef:mapping.mapping_ref,
   mappingCid:mapping.mapping_contract_cid,body:mappingWire}],environmentWire:environment.wire,
   connectorId:'exports',connectorRegistration:'gcs',connectorRevision:'gcs/0.1',connection:'gcs:project/bucket',
   site:site as unknown as EffectInput['site'],authorization,runtimeBundleCid,bindingCid:cid('same original installation'),ledgerRoot:join(root,'effect-ledger'),driver:driver as unknown as Driver});
  effects.push(effect);
  const installedHost=await openCombinedRowEffectFixture({directory,effect,keys:hostKeys,resultNames,
   authorizeEvidenceRead,
   resource,onClose:close=>closes.push(close),observeRecovery(_preview,cids){observedRequests.push(...cids);},
   observe(name,detail){if(name === 'dispatch_failed' || name === 'effect_preflight_failed') failures.push({name,detail});},
   countReads:()=>({children:state.children,reads:state.reads,uses:state.readUses.length})});
  const close=installedHost.close;
  installedHost.close=async()=>{
    await close();
    await effect.close();
  };
  return installedHost;
 };
 const host=await open();
 return{root,host,state,mapping,children,open,directory,observedRequests,failures,
  lostReply,transportFailures,observedResponse,projectedBodies};
}

test('actual Common captures same GCS DELETE child before/version with absent after and required approval',async t=>{
 const f=await fixture(t),result=await f.host.run(program(f.mapping),'same-gcs-delete');
 assert.equal(result.status,'waiting_checkpoint',JSON.stringify(f.host.refusals));
 const {items}=await f.host.reviewer.checkpoints();
 assert.equal(items.length,1);
 assert.equal(items[0].subject.kind,'run_unit');
 assert.equal(items[0].subject.runId,result.run_id);
 assert.equal((await f.host.reviewer.reviewCheckpoint(items[0].checkpointCid)).checkpointCid,
  result.checkpoint?.checkpoint_cid);
 const [capture]=f.host.previews;
 const member=capture.body.effects[0],row=member.changes[0];
 assert.equal(member.effect_kind,'delete');assert.equal(member.preview_strength,'full_diff');assert.equal(member.approval,'required');
 assert.equal(row.target_row_identity,name);assert.deepEqual(row.target_guard,{state:'version',version_cid:cid(raw)});
 assert.deepEqual(row.before,{state:'present',value:{name,content_type:null,metadata:{$json:{keep:'=é\r\n'}}}});
 assert.deepEqual(row.after,{state:'absent'});assert.deepEqual(row.intended_changes,{state:'not_applicable'});
 assert.deepEqual(capture.reads,{children:1,reads:1,uses:1});
 assert.equal(f.state.children,1);assert.equal(f.state.reads,1);assert.equal(f.state.readUses.length,1);assert.equal(f.state.sends,0);
 assert(f.children.every(child=>child.status().pending===false));
});

test('actual Common refuses a substituted GCS request target and retires its same child without send',async t=>{
 const f=await fixture(t,{substituteTarget:true});
 const result=await f.host.run(program(f.mapping),'foreign-gcs-delete');
 assert.equal(result.status,'needs_reconciliation');
 assert.deepEqual(f.host.refusals,['ForeignInstalledRowEffectRequest']);
 assert.deepEqual((await f.host.reviewer.checkpoints()).items,[]);
 assert.equal(f.state.children,1);assert.equal(f.state.reads,1);assert.equal(f.state.sends,0);
 assert(f.children.every(child=>child.status().pending===false));
});

function mutationResponseRecords(directory: string) {
 const database = new DatabaseSync(join(directory,'state','client.sqlite3'),{readOnly:true});
 try {
  const records=database.prepare('SELECT body FROM actql_records WHERE namespace = ?');
  return {
   dispatches: records.all('client_effect_ledger_entries')
    .map(({body})=>JSON.parse(Buffer.from(body as Uint8Array).toString('utf8')))
    .filter(entry=>entry.state==='dispatching')
    .map(entry=>entry.canonical_request_cid as string),
   responses:records.all('client_effect_response_meta').map(({body})=>Buffer.from(body as Uint8Array).toString('utf8')),
   outcomes:records.all('client_effect_row_receipt').map(({body})=>JSON.parse(Buffer.from(body as Uint8Array).toString('utf8')).typed_outcome),
  };
 } finally {database.close();}
}

async function admitSavedMutation(f: Awaited<ReturnType<typeof fixture>>, kind: Mutation, nonce: string) {
 const submitted=await f.host.run(program(f.mapping,kind),nonce);
 assert.equal(submitted.status,'waiting_checkpoint',JSON.stringify({refusals:f.host.refusals,failures:f.failures}));
 const [checkpoint]=(await f.host.reviewer.checkpoints()).items;
 const ref=f.host.ref;
 assert.equal(f.state.sends,0);
 const resolution=await f.host.reviewer.resolveCheckpoints([{checkpoint,decision:'approved'}],
  {signer:{...f.host.signer,authorityScopeCid:ref.authorityScopeCid}});
 assert.equal(resolution.results[0]?.status,'committed');
 const execution=await f.host.submitter.attach(ref);
 assert.equal((await execution.wait({signal:AbortSignal.timeout(10_000)})).status,'needs_reconciliation');
 assert.equal(f.state.sends,1,JSON.stringify(f.failures));
 return ref;
}

for(const kind of ['delete','patch_metadata'] as const) for(const response of ['saved','lost'] as const) {
 const method=kind==='delete'?'DELETE':'PATCH';
 test(`combined GCS ${method} ${response} reply reconciles after reopen without another ${method}`,async t=>{
  const f=await fixture(t,{response,kind});
  const ref=await admitSavedMutation(f,kind,`gcs-${kind}-${response}`);
  const original=mutationResponseRecords(f.directory);
  assert.deepEqual(original.dispatches,f.observedRequests);
  assert.equal(original.dispatches.length,1);
  assert.equal(original.responses.length,response==='saved'?1:0);
  assert.deepEqual(original.outcomes,[]);
  await f.host.close();
  const reads=f.state.reads;
  const authorizations:string[]=[];
  const reopened=await f.open(binding=>{
   authorizations.push(binding.canonicalRequestCid);
   return true;
  });
  await assert.rejects(reopened.reviewer.attach(ref),{code:'ClientConnectionDenied'});
  assert.deepEqual(mutationResponseRecords(f.directory),original);
  const retained=await reopened.submitter.attach(ref);
  assert.deepEqual(retained.ref,ref);
  const terminal=await retained.reconcile({signal:AbortSignal.timeout(10_000)});
  assert.equal(terminal.status,response==='saved'?'succeeded':'needs_reconciliation');
  assert.equal(f.state.sends,1);
  assert.equal(f.state.reads,reads,'reconciling the saved dispatch performs no target read');
  assert.deepEqual(authorizations,response==='saved'?original.dispatches:[]);
  if(response==='saved') {
   assert.deepEqual(f.observedRequests,[...original.dispatches,...original.dispatches],
    'cold recovery restores the same request CID');
   assert.equal(f.state.projections,2);
   assert.deepEqual(f.projectedBodies,[f.observedResponse,f.observedResponse]);
   assert.deepEqual(await retained.result('answer').all(),[{name}]);
   assert.deepEqual(mutationResponseRecords(f.directory),{...original,outcomes:[{state:'applied',result:{}}]});
  } else {
   assert.deepEqual(f.observedRequests,original.dispatches,'no saved reply to restore');
   assert.equal(f.state.projections,0);
   assert.equal(f.transportFailures.length,1);
   assert.equal(f.transportFailures[0],f.lostReply);
   assert.deepEqual(mutationResponseRecords(f.directory),original);
  }
 });
}

for(const kind of ['delete','patch_metadata'] as const) {
 test(`combined GCS ${kind} refuses evidence after the same Run is attached`,async t=>{
  const f=await fixture(t,{response:'saved',kind});
  const ref=await admitSavedMutation(f,kind,`gcs-${kind}-deny-evidence`);
  await f.host.close();
  const original=mutationResponseRecords(f.directory);
  assert.equal(original.responses.length,1);
  assert.equal(original.dispatches.length,1);
  assert.deepEqual(original.outcomes,[]);
  const projections=f.state.projections;
  const reads:string[]=[];
  const reopened=await f.open(binding=>{
   reads.push(binding.canonicalRequestCid);
   return false;
  });
  const attached=await reopened.submitter.attach(ref);
  assert.deepEqual(attached.ref,ref);
  const result=await attached.reconcile({signal:AbortSignal.timeout(10_000)})
   .then(state=>({status:state.status}), (error: {code?: string})=>({code:error.code}));
  const after=mutationResponseRecords(f.directory);
  assert.deepEqual({result,reads,projections:f.state.projections-projections,
   outcomes:after.outcomes,sends:f.state.sends},
  {result:{code:'EffectEvidenceAccessDenied'},reads:original.dispatches,
   projections:0,outcomes:[],sends:1});
  assert.deepEqual(after,original);
 });
}
