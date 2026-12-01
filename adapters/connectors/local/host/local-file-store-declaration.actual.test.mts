// Actual Common Catalog/check/lowering consumers. The final capture component
// also supplies the original collection Reference issuer and fresh Content
// Store. Account/resource ports remain explicit; no approval or target send.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile, mkdtemp} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {inspect} from 'node:util';
import test from 'node:test';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {rowSourceCheckEnvironment} from '../../../host-node/installed-row-source.mjs';
import {localFileStoreDeclaration} from './local-file-store-declaration.mjs';
import {createInstalledRowEffect, installedRowEffectOwnerBinding,
  validateInstalledUpdateOwnerSelections, installedRowEffectDescriptors,
  installedRowEffectUnit} from '../../../host-node/installed-row-effect.mjs';
import {installUpdateTargetOriginals} from '../../../host-node/installed-update-originals.mjs';
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {installNodeContentRun} from '../../../host-node/installed-content-run.mjs';
import {prepareLocalFileStoreTarget} from './local-file-store-target.mjs';
import {createNodeHostEntry} from '../../../host-node/entry.mjs';
import {installStrategyContributions} from '../../../connectors-builtin/strategy.generated.mjs';
import {withLocalExecutionPauseHandler} from '../../../local-node/retained-store.mjs';
import {openLocalPublicationStore} from '../../../store-local/publication-store.mjs';
import {acquiredEffectPublicationAdmission,sourceFreeContentEffectPublicationPlan,localOutputLimits} from '../../../host-node/local-values-plan.mjs';
import {createLocalFileStoreDriver,LOCAL_STORE_LIMITS} from './installed-project-file-effects.mjs';
import {releaseCompletedRunPreparedPayloads, suspendCompletedEffectfulComputation,
  recoverCompletedEffectfulComputation} from '../../../host-common/completed-run-publication.mjs';

type OwnerInput = Parameters<typeof createInstalledRowEffect>[0];
type DriverInput = Parameters<typeof createLocalFileStoreDriver>[0];
type OwnerFixture = Awaited<ReturnType<typeof storeOwnerFixture>>;
type OwnerScenario = {withMapping?: boolean; driverKinds?: string[]; continuationBinding?: OwnerInput['continuationBinding'];
  serializationOptions?: string; authoredResult?: boolean; withCollection?: boolean; requestBoundary?: Error;
  inspectRequest?: (facts: unknown) => void; withLocalDriver?: boolean; withContentContracts?: boolean};
type Prepared = ReturnType<typeof fixture> & {serializationOptions?: string; authoredResult?: boolean};
type CapturedInput = Parameters<OwnerFixture['owner']['prepareCaptured']>[0];
type Captured = NonNullable<Awaited<ReturnType<OwnerFixture['owner']['prepareCaptured']>>>;
type Family = ReturnType<ReturnType<typeof installNodeContentRun>['effectFamily']>;
type FamilyPause = Parameters<Family['handlePause']>[0];
type FamilyInput = Parameters<ReturnType<typeof installNodeContentRun>['effectFamily']>[0];
type ContentStore = Awaited<ReturnType<typeof openLocalPublicationStore>>;
type Execution = Awaited<ReturnType<ReturnType<typeof createNodeHostEntry>['runCapturedEffectComputation']>>;
type Recovered = Awaited<ReturnType<typeof recoverCompletedEffectfulComputation>>;
type EffectAdmission = Parameters<typeof acquiredEffectPublicationAdmission>[0];
type EffectPlan = Parameters<typeof sourceFreeContentEffectPublicationPlan>[0];
type SuspendInput = Parameters<typeof suspendCompletedEffectfulComputation>[0];
type RecoverInput = Parameters<typeof recoverCompletedEffectfulComputation>[0];
type ClosedSchema = {cid: string; wire: string};
type PlanCommand = {contract: string; target: unknown; input: Record<string, unknown>; from: {result: string}};
type PlanStage = {id: string; effects?: Record<string, {command: PlanCommand}>;
  results: Record<string, {fields: string[]; from: string}>;
  steps: {as: string; select: (string | {overwrite?: string})[]; derive: Record<string, unknown>}[]};

const commonRuntime=process.env.ACTQL_TEST_PROJECT_COMMON_RUNTIME
  ?pathToFileURL(process.env.ACTQL_TEST_PROJECT_COMMON_RUNTIME)
  :new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',import.meta.url);
const moon=await import(commonRuntime as unknown as string);
const canonical=(value: unknown)=>canonicalJson(value,{dataKeys:true});
const cid=(value: unknown)=>'sha256:'+createHash('sha256').update(canonical(value)).digest('hex');
const base=(await readFile(new URL('../../../../spec/local-check-environment.json',import.meta.url),'utf8')).trimEnd();
const options={connectorId:'local',rootPath:'/original/data-e\u0301',maxBytes:131072};
function original(){
  const schema={path:{type:'string',nullable:false}};
  const value=checked(moon.clientProgramRowSourceRestoreRelationDeclaration('local','local','local/0.1',
    JSON.stringify({views:[{resource:'files',resource_kind:'file',schema_wire:canonical(schema),
      schema_cid:cid(schema),facts_wire:'{}'}]}),undefined));
  return moon.clientProgramRowSourceDeclarationJson(value);
}
function fixture(){
  const wire=original(),data=localFileStoreDeclaration(wire,options);
  const environment=rowSourceCheckEnvironment(base,JSON.parse(data.declarationWire),[data.mappingWire]);
  const admitted=moon.clientProgramCheckEnvironment(environment.wire,environment.evidenceCid,
    false,false,true,false,false,false,false);
  assert(admitted,'the actual Common environment admits the complete Local declaration');
  const publication=JSON.stringify({environmentCid:moon.clientProgramCheckingEnvironmentCid(admitted),
    aliases:[],storeTargets:[{name:'local.files',targetRef:'connector://local/files',
      installationBindingCid:'sha256:'+'b'.repeat(64),installationOwnerCid:'sha256:'+'c'.repeat(64)}]});
  assert.equal(moon.clientProgramSourcePublicationValid(admitted,publication),true);
  return{wire,data,admitted,publication,environment};
}
const source=(set: string,serializationOptions='',authoredResult=false)=>"SELECT 1 AS id |> SERIALIZE FORMAT JSONL ORDER BY id OPTIONS (name = 'one.jsonl'"+
  serializationOptions+") "+
  (authoredResult?'|> RESULT answer ':'')+
  '|> EFFECT STORE local.files SET ('+set+')';
const prepare=(fixture: Prepared,set: string)=>moon.clientProgramPrepareSourceComputationWithParameters(source(set,fixture.serializationOptions,fixture.authoredResult),'sql',
  fixture.admitted,fixture.publication,undefined,undefined,true,[]);

test('actual Local STORE declaration retains complete Source originals and requires exact typed Content and approval',()=>{
  const {wire,data}=fixture(),before=JSON.parse(wire),after=JSON.parse(data.declarationWire);
  for(const name of Object.keys(before).filter(name=>!['catalog','catalog_cid','contracts','command_bodies'].includes(name)))
    assert.deepEqual(after[name],before[name],name);
  assert.deepEqual(JSON.parse(after.catalog).source_views,JSON.parse(before.catalog).source_views);
  for(const contract of before.contracts)assert(after.contracts.includes(contract));
  const {contract_cid,...command}=JSON.parse(data.commandWire);
  const inputBody={additional_properties:false,fields:{content:{type:'content_ref',nullable:false},
    overwrite:{type:'boolean',nullable:false},path:{type:'string',nullable:false}},required_fields:['content','path']};
  const input={schema:'actql.contract/0.1',id:'local.local.files.store.command_input',version:'local/0.1',
    kind:'command_input',body:inputBody};
  const output={schema:'actql.contract/0.1',id:'local.local.files.store.command_output',version:'local/0.1',
    kind:'command_output',body:{type:'object',nullable:false,additional_properties:false,fields:{}}};
  const expected={schema:'actql.command_contract/0.1',command_id:'command:local.local.files.store.v1',
    connector_id:'local',version:'local/0.1',target:{resource_kind:'file_collection',cardinality:'single'},
    input_schema:{id:input.id,version:'local/0.1',cid:cid(input)},input_contract:inputBody,
    output_schema:{id:output.id,version:'local/0.1',cid:cid(output)},permissions:['files.write'],
    preview:{strength:'exact'},outcome:'synchronous',
    idempotency:{support:'unsupported'},reversibility:'unknown',atomicity:'single_target'};
  assert.deepEqual(command,expected);assert.equal(contract_cid,cid(expected));
  assert.equal(localFileStoreDeclaration(data.declarationWire,options).declarationWire,data.declarationWire,
    'same exact published Command is retained, not appended again');
  const changed=localFileStoreDeclaration(wire,{...options,rootPath:'/other/root'});
  assert.equal(changed.commandWire,data.commandWire,'scope never changes the Command input contract');
  assert.notEqual(changed.identityWire,data.identityWire);assert.notEqual(changed.mappingWire,data.mappingWire);
});

test('actual SQL Local STORE normalizes once to its checked Command and preserves overwrite omission or TRUE',()=>{
  const f=fixture();
  for(const suffix of ['',', overwrite = TRUE']){
    const outcome=prepare(f,"path = 'copy.jsonl', content = content"+suffix);
    const effect=moon.clientProgramSourceComputationEffect(outcome);
    assert(effect,inspect(outcome,{depth:8}));
    const prepared=moon.clientProgramEffectPreparationReady(effect);
    assert(prepared,inspect(moon.clientProgramEffectPreparationIssue(effect),{depth:10}));
    // Match the real Host boundary: source-free generation requires its
    // original explicit unknown-provenance policy before compilation. This
    // fixture supplies DATA only; it does not install a Host or authorize STORE.
    const policyWire='{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}';
    assert.equal(typeof moon.clientProgramCompileLocalEffectsWithSourceFreePolicyBody,'function',
      'prepare the changed required Common runtime before executing this new boundary');
    let compilation;
    try{compilation=checked(moon.clientProgramCompileLocalEffectsWithSourceFreePolicyBody(prepared,
      'sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563',policyWire,1000000,100000,100));}
    catch(cause){assert.fail(inspect((cause as Error).cause,{depth:16}));}
    const plan=JSON.parse(moon.clientProgramEffectCompilationPlanWire(compilation)) as {execution_material: {program: {stages: PlanStage[]}}};
    const effects=plan.execution_material.program.stages.flatMap(stage=>Object.values(stage.effects??{}));
    assert.equal(effects.length,1);assert(effects[0].command);
    const command=effects[0].command;
    assert.equal(command.contract,'command:local.local.files.store.v1');
    assert.deepEqual(command.target,{published_store:{target_ref:'connector://local/files',
      mapping_ref:'mapping:local.local.files.store.v1'}});
    assert.equal(Object.hasOwn(command.input,'overwrite'),suffix!=='');
    if(suffix){
      // STORE evaluates SET expressions in the original Relation prefix and
      // binds the resulting private field, not a second command literal.
      assert.deepEqual(command.input.overwrite,{field:'overwrite'});
      const stage=plan.execution_material.program.stages.find(value=>
        Object.values(value.effects??{}).some(effect=>effect.command===command));
      const result=Object.entries(stage!.results).find(([name])=>
        command.from.result===name||command.from.result===`${stage!.id}.${name}`)?.[1];
      assert(result);assert(result.fields.includes('overwrite'));
      const selected=stage!.steps.find(step=>step.as===result.from);
      const slot=(selected!.select.find(value=>typeof value==='object'&&value.overwrite) as {overwrite?: string} | undefined)?.overwrite;
      assert.equal(typeof slot,'string');
      const producer=stage!.steps.slice(0,stage!.steps.indexOf(selected!))
        .find(step=>Object.hasOwn(step.derive??{},slot!));
      assert.deepEqual(producer?.derive[slot!],{literal:true});
    }
  }
});

test('actual Local STORE refuses missing or wrong typed inputs and conflicting original declaration DATA',()=>{
  const f=fixture();
  for(const set of ["content = content","path = 'copy', content = id",
    "path = 'copy', content = content, overwrite = 'yes'"]){
    const outcome=prepare(f,set),effect=moon.clientProgramSourceComputationEffect(outcome);
    assert(effect===undefined||moon.clientProgramEffectPreparationReady(effect)===undefined,set);
  }
  const parsed=JSON.parse(f.wire),catalog=JSON.parse(parsed.catalog);
  for(const malformed of [
    {...parsed,catalog_cid:'sha256:'+'f'.repeat(64)},
    {...parsed,contracts:[]},
    {...parsed,command_bodies:null},
    {...parsed,connector_registration:'gcs'},
  ])assert.throws(()=>localFileStoreDeclaration(canonical(malformed),options),
    {code:'InvalidLocalFileStoreDeclaration'});
  assert.throws(()=>localFileStoreDeclaration(f.wire,{...options,maxBytes:32}),
    {code:'InvalidLocalFileStoreDeclaration'});
  assert.throws(()=>localFileStoreDeclaration(f.wire,{...options,rootPath:'relative'}),
    {code:'InvalidLocalFileStoreDeclaration'});
  for(const malformed of ['null','[]','true','{"catalog":"null"}'])
    assert.throws(()=>localFileStoreDeclaration(malformed,options),{code:'InvalidLocalFileStoreDeclaration'});
  assert.deepEqual(JSON.parse(f.wire).catalog,canonical(catalog),'no original input mutation');
});

async function storeOwnerFixture({withMapping=true,driverKinds=['command'],continuationBinding,serializationOptions='',authoredResult=false,
  withCollection=false,requestBoundary,inspectRequest,withLocalDriver=false,
  withContentContracts=false}: OwnerScenario = {}) {
  const f={...fixture(),serializationOptions,authoredResult},mapping=JSON.parse(f.data.mappingWire),command=JSON.parse(f.data.commandWire);
  // The fixture owns one actual installed sequence-contract admission, just
  // as the normal Host retains its original selection before creating Content.
  // Every family/cold context below borrows this SAME original; no provider or
  // runtime method reinterprets a registry wire or creates a replacement cache.
  let contentBodies;
  if(withContentContracts){
    const [registryWire,aoaWire]=await Promise.all([
      readFile(new URL('../../../../spec/dependencies/aoa-pipeline-registry.json',import.meta.url),'utf8'),
      readFile(new URL('../../../../spec/contracts/actql-aoa.json',import.meta.url),'utf8')]);
    const aoa=JSON.parse(aoaWire),values=JSON.stringify(aoa.execution_contracts['REL.values']);
    const fragment=JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']);
    const ordered=JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
    const registry=checked(moon.clientPrepareInstalledSequenceContracts(registryWire,values,fragment,ordered));
    assert.equal(typeof registry,'object');
    contentBodies=Object.freeze({registry,values,fragment,ordered});
  }
  const unavailable=()=>assert.fail('Selection validation cannot perform provider work');
  const target=withCollection?prepareLocalFileStoreTarget(moon,{...options,declaredWire:f.wire,
    scopeCid:'sha256:'+'3'.repeat(64),authorityScopeCid:'sha256:'+'a'.repeat(64),
    maxNodes:16384,maxDepth:64,assertCurrent(){}}):undefined;
  const runOriginal=Object.freeze({explicitComponentResourcePort:true});
  const driverLimits={...LOCAL_STORE_LIMITS,maxFileBytes:1000000};
  const resources={bindRunOriginal:()=>runOriginal,
    assertCurrent(value: object){assert.strictEqual(value,runOriginal);},limits:()=>driverLimits};
  const local=withLocalDriver?createLocalFileStoreDriver({
    entry:{connection:'local',limits:{maxPathBytes:4096,maxFileBytes:1000000}} as DriverInput['entry'],
    target: target!,command,bindingCid:'sha256:'+'b'.repeat(64),principalId:'component',
    authorization:{} as DriverInput['authorization'],assertCurrent(){},resources,limits:driverLimits,
    nativeFilesystem:()=>assert.fail('A component Preview must not send or mutate a target'),
  }):undefined;
  const owner=await createInstalledRowEffect({moon,environmentWire:f.environment.wire,
    connectorId:'local',connectorRegistration:'local',connectorRevision:'local/0.1',connection:'local',
    runtimeBundleCid:'sha256:'+'d'.repeat(64),bindingCid:'sha256:'+'b'.repeat(64),
    ...(continuationBinding===undefined?{}:{continuationBinding}),
    ...(target===undefined?{}:{issueOriginalCollectionReference:target.issueOriginalCollectionReference}),
    ledgerRoot:await mkdtemp(join(tmpdir(),'actql-store-original-')),
    mappings:withMapping?[{resource:'files',mappingRef:mapping.mapping_ref,
      mappingCid:mapping.mapping_contract_cid,body:f.data.mappingWire}]:[],
    commands:[{resource:'files',commandRef:command.command_id,
      commandCid:command.contract_cid,body:f.data.commandWire}],
    ...(local===undefined?{}:{effectResources:resources}),
    site:local?.site??{issueReadGrant:unavailable,issueEffectGrant:unavailable,close(){}},
    authorization:{authorize:unavailable},
    driver:local===undefined?{kinds:driverKinds,...Object.fromEntries(['prepareRequest','requestFacts','writeOperation',
      'send','project','footprint','recheckRequests','recoveryEntry','recoverRequests','requestCid']
      .map(name=>[name,name==='prepareRequest'&&requestBoundary!==undefined?(facts: unknown)=>{
        inspectRequest?.(facts);throw requestBoundary;
      }:unavailable]))}:local.driver} as unknown as OwnerInput);
  try{
    const publication=JSON.parse(f.publication);
    publication.storeTargets[0].installationOwnerCid=installedRowEffectOwnerBinding(owner)!.cid;
    const outcome=prepare({...f,publication:JSON.stringify(publication)},"path = 'copy.jsonl', content = content");
    const prepared=moon.clientProgramEffectPreparationReady(moon.clientProgramSourceComputationEffect(outcome));
    assert(prepared);
    const policy='{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}';
    const compilation=checked(moon.clientProgramCompileLocalEffectsWithSourceFreePolicyBody(prepared,
      'sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563',policy,1000000,100000,100));
    const originals=installUpdateTargetOriginals({moon,control:runtimeCore(moon).publicationControl,
      installedEffect:{effects:[owner],environmentWire:f.environment.wire},
      limits:{maxWireBytes:1000000,maxNodes:100000,maxDepth:100}});
    const selections=originals.selectionsOf(prepared)!;
    const descriptor=installedRowEffectDescriptors(moon,prepared,compilation)[0] as Extract<ReturnType<typeof installedRowEffectDescriptors>[number], {kind: 'command'}>;
    const stageIndex=installedRowEffectUnit(moon,compilation).stageIndex;
    const member={effect_id:descriptor.effectId,effect_kind:'command',target:descriptor.target,
      contract:descriptor.commandRef,resolved_command_contract_cid:descriptor.commandCid};
    const facts={prepared,compilation,selections,stageIndex,preview:{effects:[member]}};
    return {owner,originals,prepared,compilation,selections,member,facts,declaredWire:f.wire,target,
      localDriver:local?.driver,...(contentBodies===undefined?{}:{contentBodies}),
      close:()=>owner.close()};
  }catch(cause){await owner.close();throw cause;}
}

test('actual Local STORE selection reaches its same command Owner without UPDATE substitution',async()=>{
  const f=await storeOwnerFixture();
  const {owner,originals,prepared,compilation,selections,member,facts}=f;
  try{
    assert.equal(selections.length,1);
    assert.equal(validateInstalledUpdateOwnerSelections(owner,selections,prepared),selections);
    originals.validateRecoveredSelectionMembers(facts);
    for(const changed of [{target:'foreign'},{contract:'foreign'},
      {resolved_command_contract_cid:'sha256:'+'f'.repeat(64)},{effect_kind:'update'}]){
      assert.throws(()=>originals.validateRecoveredSelectionMembers({...facts,
        preview:{effects:[{...member,...changed}]}}));
    }
    assert.throws(()=>originals.validateRecoveredSelectionMembers({...facts,selections:[...selections]}));
    assert.throws(()=>originals.validateRecoveredSelectionMembers({...facts,stageIndex:facts.stageIndex+1}));
    const saved=originals.capturePrepared(prepared,compilation)!;
    assert.equal(typeof saved.preparedWire,'string');
    assert.throws(()=>validateInstalledUpdateOwnerSelections(owner,[...selections],prepared),
      {code:'InstalledRowEffectInstallationChanged'});
  }finally{await f.close();}
});

test('actual Local STORE with authored RESULT reaches its postcompute member fence before publication',async()=>{
  const f=await storeOwnerFixture({authoredResult:true});
  let foreign;
  try{
    assert(moon.clientProgramEffectCompilationResultNames(f.compilation).includes('answer'),
      'keep the authored Named Content Result in the actual checked compilation');
    assert.equal(f.selections.length,1);
    const boundary=new Error('SelectedBeforePublication');
    let liveChecks=0,publicationReads=0;
    const plan={get invocation(){publicationReads++;throw boundary;}};
    // Exercise the actual postcompute consumer with original checked members.
    // The explicit publication port stops before any Result storage/provider
    // work; this fixture does not execute Compute, authorize or write a file.
    const facts={moon,prepared:f.prepared,compilation:f.compilation,
      updateTargetSelections:f.selections,assertUpdateSelectionCurrent(){liveChecks++;},
      execution:{},checkedHost:{},identity:{},definition:{},previewContext:{},
      unit:installedRowEffectUnit(moon,f.compilation),plan};
    await assert.rejects(f.owner.prepareCaptured(facts as unknown as CapturedInput),error=>error===boundary);
    assert.equal(liveChecks,1);assert.equal(publicationReads,1);
    await assert.rejects(f.owner.prepareCaptured({...facts,updateTargetSelections:[...f.selections]} as unknown as CapturedInput),
      {code:'InstalledRowEffectInstallationChanged'});
    foreign=await storeOwnerFixture({authoredResult:true});
    await assert.rejects(f.owner.prepareCaptured({...facts,prepared:foreign.prepared,
      compilation:foreign.compilation} as unknown as CapturedInput),{code:'InstalledRowEffectInstallationChanged'});
    await assert.rejects(f.owner.prepareCaptured({...facts,assertUpdateSelectionCurrent:undefined} as unknown as CapturedInput),
      {code:'InstalledRowEffectInstallationChanged'});
    const changed=new Error('ActualCurrentRefusal');
    await assert.rejects(f.owner.prepareCaptured({...facts,assertUpdateSelectionCurrent(){throw changed;}} as unknown as CapturedInput),
      error=>error===changed);
    assert.equal(publicationReads,1,'foreign/copied/missing/current-refused selections never reach publication');
  }finally{await foreign?.close();await f.close();}
});

test('actual Local STORE current selection refuses missing purpose foreign owner and foreign preparation',async()=>{
  const original=await storeOwnerFixture(),others: OwnerFixture[] = [];
  try{
    for(const options of [{withMapping:false},{driverKinds:['create']},
      {continuationBinding:'sha256:'+'f'.repeat(64)}]){
      const other=await storeOwnerFixture(options);others.push(other);
      assert.throws(()=>validateInstalledUpdateOwnerSelections(other.owner,
        original.selections,original.prepared),{code:'InstalledRowEffectInstallationChanged'});
    }
    assert.throws(()=>validateInstalledUpdateOwnerSelections({...original.owner},
      original.selections,original.prepared),{code:'InstalledRowEffectInstallationChanged'});
    assert.throws(()=>validateInstalledUpdateOwnerSelections(original.owner,
      original.selections,others[0].prepared),{code:'InstalledRowEffectInstallationChanged'});
  }finally{for(const other of others)await other.close();await original.close();}
});

test('actual Local STORE saved preparation restores its original source-free policy',async t=>{
  const f=await storeOwnerFixture();
  try{
    const saved=f.originals.capturePrepared(f.prepared,f.compilation)!;
    let restored;
    try { restored=f.originals.restorePrepared(saved); }
    catch(cause) { t.diagnostic(inspect((cause as Error).cause,{depth:8})); throw cause; }
    restored.assertUpdateSelectionCurrent();
  }finally{await f.close();}
});

test('actual Local STORE saved Run retains its policy request and same installed command Owner',async()=>{
  const f=await storeOwnerFixture();
  try{
    const authority='sha256:'+'a'.repeat(64);
    const allowed=checked(moon.clientProgramIssueAllowedEffectRun(f.compilation,
      'sha256:'+'1'.repeat(64),'sha256:'+'2'.repeat(64),'2099-01-01T00:00:00.000Z'));
    const define=(runId: string)=>checked(moon.clientProgramIssueEffectRunDefinition(allowed,
      'store-original-scope',runId,'2026-10-21T00:00:00.000Z','2098-01-01T00:00:00.000Z'));
    const control=runtimeCore(moon).publicationControl;
    const limits={maxWireBytes:1000000,maxNodes:100000,maxDepth:100};
    const admit=(definition: unknown)=>control.admit('run_definition',moon.strategyPublicationContractJson(definition),limits);
    const request=(requestId: string)=>moon.clientProgramEffectRequestIdentity(f.prepared,
      authority,requestId,moon.clientProgramSourceFreeInputIntentCid());
    const definition=define('store-original-run'),run=admit(definition),identity=request('store-original-request');
    assert(identity);
    const original=f.originals.captureRun({...f,allowed,definition,identity});
    // Exercise the production saved-material adapter, not a copied selection
    // as an authority. Durable storage and public approval are separate cases.
    const retained=JSON.parse(JSON.stringify(original)) as NonNullable<ReturnType<OwnerFixture['originals']['captureRun']>>;
    const restored=f.originals.restoreRun(retained,run,identity);
    restored.assertUpdateSelectionCurrent();
    assert.deepEqual(f.originals.captureRun({...restored,identity}),original);
    assert.equal(moon.clientProgramEffectCompilationPlanWire(restored.compilation),
      moon.clientProgramEffectCompilationPlanWire(f.compilation));
    f.originals.validateRecoveredSelectionMembers({...f.facts,prepared:restored.prepared,
      compilation:restored.compilation,selections:restored.updateTargetSelections});
    assert.throws(()=>f.originals.restoreRun(retained,run,undefined));
    assert.throws(()=>f.originals.restoreRun(retained,run,request('foreign-store-request')));
    assert.throws(()=>f.originals.restoreRun(retained,admit(define('foreign-store-run')),identity));
    for(const name of ['source_free_result_policy_cid','source_free_result_policy_json']){
      const body=JSON.parse(retained.materialsWire);
      delete body[name];
      assert.throws(()=>f.originals.restoreRun({...retained,materialsWire:canonical(body)},run,identity));
    }
    const body=JSON.parse(retained.materialsWire);
    delete body.client_request_identity;
    assert.throws(()=>f.originals.restoreRun({...retained,materialsWire:canonical(body)},run,undefined));
    assert.throws(()=>f.originals.restoreRun({...retained,materialsWire:canonical(body)},run,identity));
    const foreign={...retained,installations:retained.installations.map(value=>({...value,cid:'sha256:'+'f'.repeat(64)}))};
    assert.throws(()=>f.originals.restoreRun(foreign,run,identity));
  }finally{await f.close();}
});

test('actual Local STORE family admits its original source-free Host capacity',async t=>{
  const f=await storeOwnerFixture({withContentContracts:true});
  let family: Family | undefined;
  try{
    const core=runtimeCore(moon),control=core.publicationControl;
    const {registry,values,fragment,ordered}=f.contentBodies!;
    const allowed=checked(moon.clientProgramIssueAllowedEffectRun(f.compilation,
      'sha256:'+'1'.repeat(64),'sha256:'+'2'.repeat(64),'2099-01-01T00:00:00.000Z'));
    const definition=checked(moon.clientProgramIssueEffectRunDefinition(allowed,
      'store-capacity-scope','store-capacity-run','2026-10-21T00:00:00.000Z','2098-01-01T00:00:00.000Z'));
    const runDefinition=control.admit('run_definition',moon.strategyPublicationContractJson(definition),
      {maxWireBytes:1000000,maxNodes:100000,maxDepth:100});
    const compiled=control.adoptCheckedClientEffectSerializationRun(allowed,runDefinition);
    const storeAuthorityCid='sha256:'+'8'.repeat(64);
    // The production family supplies the actual typed provider. Its physical
    // ports are deliberately unaccounted fixtures and must not perform I/O.
    const content=installNodeContentRun({moon,core,registry,values,fragment,ordered,
      namespaceId:'store-capacity-scope',authorityScopeCid:'sha256:'+'a'.repeat(64),
      storeAuthorityCid,ownerPrincipal:'fixture',now:()=> '2026-10-21T00:00:00.000Z',
      authorize:()=>true});
    family=content.effectFamily({prepared:f.prepared,plan:{kind:'effect',compiled,runDefinition,
      serializationGraph:control.compiledSerializationGraph(compiled)},
      store:{storeAuthorityCid,status:()=>({closed:false})},principalId:'fixture'} as unknown as FamilyInput);
    assert(family.provider);
    const capacity=moon.clientProgramEffectContentLedgerLimits(f.prepared,
      registry,values,fragment,ordered,family.provider);
    t.diagnostic(JSON.stringify({sourceFree:true,serializationCount:
      moon.clientProgramEffectSerializationOccurrences(f.prepared).length,
      originalFamilyProvider:true,capacityAvailable:capacity!==undefined}));
    assert(capacity,'the supported source-free STORE family must have an admitted Host envelope');
  }finally{await family?.close();await f.close();}
});

function compiledStoreGeneration(f: OwnerFixture,runId: string){
  const control=runtimeCore(moon).publicationControl;
  const allowed=checked(moon.clientProgramIssueAllowedEffectRun(f.compilation,
    'sha256:'+'1'.repeat(64),'sha256:'+'2'.repeat(64),'2099-01-01T00:00:00.000Z'));
  const definition=checked(moon.clientProgramIssueEffectRunDefinition(allowed,
    'store-generation-scope',runId,'2026-10-21T00:00:00.000Z','2098-01-01T00:00:00.000Z'));
  const runDefinition=control.admit('run_definition',moon.strategyPublicationContractJson(definition),
    {maxWireBytes:1000000,maxNodes:100000,maxDepth:100});
  const compiled=control.adoptCheckedClientEffectSerializationRun(allowed,runDefinition);
  return{control,compiled,graph:control.compiledSerializationGraph(compiled)};
}

for(const [name,serializationOptions,expected] of [
  ['Host defaults','',{maxRows:1000,maxBytes:1000,jsonLeafFields:1}],
  ['authored tighter ceilings',', max_rows = 7, max_bytes = 41',{maxRows:7,maxBytes:41,jsonLeafFields:1}],
] as const)test(`actual Local STORE generation retains original ${name} before encoding`,async()=>{
  const f=await storeOwnerFixture({serializationOptions});let foreign;
  try{
    const {control,compiled,graph}=compiledStoreGeneration(f,'same-generation');
    const limits=control.checkedClientSerializationGenerationLimits(compiled,graph);
    assert.deepEqual(limits,expected);assert(Object.isFrozen(limits));
    assert.throws(()=>control.checkedClientSerializationGenerationLimits({...compiled},graph));
    assert.throws(()=>control.checkedClientSerializationGenerationLimits(compiled,{...graph}));
    if(name==='Host defaults'){
      foreign=await storeOwnerFixture();
      const other=compiledStoreGeneration(foreign,'foreign-generation');
      assert.throws(()=>control.checkedClientSerializationGenerationLimits(compiled,other.graph));
    }
  }finally{await foreign?.close();await f.close();}
});

test('actual Local STORE generation refuses formerly-invalid authored zero guards',()=>{
  const f=fixture();
  for(const serializationOptions of [', max_rows = 0',', max_bytes = 0']){
    const outcome=prepare({...f,serializationOptions},"path = 'copy.jsonl', content = content");
    const effect=moon.clientProgramSourceComputationEffect(outcome);
    assert(effect===undefined||moon.clientProgramEffectPreparationReady(effect)===undefined);
  }
});

test('actual compiled Content preserves zero private generation ceilings without widening authored guards',()=>{
  const f=fixture(),control=runtimeCore(moon).publicationControl;
  const program={version:'actql/0.1',id:'zero-private-generation',stages:[{
    id:'main',inputs:{},steps:[
      {values:{schema:{id:{type:'number',nullable:false}},rows:[]},as:'seed'},
      {serialize:{format:'jsonl',fields:['id'],preserve_order:true,name:'empty.jsonl'},as:'file'},
    ],results:{file:{from:'file',fields:['name','content','media_type','size_bytes','row_count']}},
  }],results:{file:{from:{stage:'main',result:'file'}}}};
  const preparation=moon.clientProgramPrepareEffectFreeWithParameters(JSON.stringify(program),'json',f.admitted,undefined);
  const prepared=moon.clientProgramPreparationReady(preparation);assert(prepared);
  const resultDataPolicy={kind:'data_policy',
    cid:'sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563',
    wire:'{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}'};
  const graph=control.prepareCheckedClientSerializationGraph(prepared,
    {task:0,step:1,maxRows:0,maxBytes:0,resultDataPolicy});
  const compiled=control.prepareCheckedClientCompiledRun(prepared,'serialization',{
    executionContextCid:'sha256:'+'1'.repeat(64),hostPolicyCid:'sha256:'+'2'.repeat(64),
    expiresAt:'2099-01-01T00:00:00.000Z'},graph);
  assert.deepEqual(control.checkedClientSerializationGenerationLimits(compiled,graph),
    {maxRows:0,maxBytes:0,jsonLeafFields:1});
});

test('actual Local STORE authored Content captures Preview with its original published target',async t=>{
  const f=await storeOwnerFixture({withContentContracts:true,authoredResult:true,withCollection:true,withLocalDriver:true});
  const core=runtimeCore(moon),control=core.publicationControl;
  const directory=await mkdtemp(join(tmpdir(),'actql-store-reference-component-'));
  t.diagnostic(`Fresh component Store retained at ${directory}`);
  const storeAuthorityCid='sha256:'+'8'.repeat(64);
  let store: ContentStore | undefined, family: Family | undefined, execution: Execution | undefined,
    stage: Captured | undefined;
  try{
    const {registry,values,fragment,ordered}=f.contentBodies!;
    const allowed=checked(moon.clientProgramIssueAllowedEffectRun(f.compilation,
      'sha256:'+'1'.repeat(64),'sha256:'+'2'.repeat(64),'2099-01-01T00:00:00.000Z'));
    const definition=checked(moon.clientProgramIssueEffectRunDefinition(allowed,
      'store-reference-component','store-reference-run','2026-10-21T00:00:00.000Z','2098-01-01T00:00:00.000Z'));
    const runDefinition=control.admit('run_definition',moon.strategyPublicationContractJson(definition),
      {maxWireBytes:1000000,maxNodes:100000,maxDepth:100});
    const compiled=control.adoptCheckedClientEffectSerializationRun(allowed,runDefinition);
    const owner=checked(moon.clientProgramBindCompiledEffectRun(f.prepared,allowed,definition));
    store=await openLocalPublicationStore({directory,storeAuthorityCid,
      capacityBytes:512*1024*1024,maxObjectBytes:localOutputLimits.maxWireBytes,maxObjects:100,
      maxContractNodes:100000,maxContractDepth:100,privateEvidenceKey:Buffer.alloc(32,7)},control);
    const content=installNodeContentRun({moon,core,registry,values,fragment,ordered,
      namespaceId:'store-reference-component',authorityScopeCid:'sha256:'+'a'.repeat(64),
      storeAuthorityCid,ownerPrincipal:'component',now:()=> '2026-10-21T00:00:00.000Z',authorize:()=>true});
    family=content.effectFamily({prepared:f.prepared,plan:{kind:'effect',compiled,runDefinition,
      serializationGraph:control.compiledSerializationGraph(compiled)},store,principalId:'component'} as FamilyInput);
    const host=moon.clientProgramOpenSourceFreeFamilyEffectHost(owner,
      registry,values,fragment,ordered,[family.provider]);
    assert(host,'the actual authored Content has its original family Host');
    const entry=createNodeHostEntry(()=>Promise.resolve(moon),installStrategyContributions);
    execution=await entry.runCapturedEffectComputation(host,
      {local:withLocalExecutionPauseHandler(undefined,boundary=>family!.handlePause(boundary as FamilyPause))});
    assert.equal(execution.status,'host-tasks-completed');
    assert(family.generation());
    assert(moon.clientProgramEffectCompilationResultNames(f.compilation).includes('answer'));
    const identity=moon.clientProgramEffectRequestIdentity(f.prepared,'sha256:'+'a'.repeat(64),
      'store-reference-request',moon.clientProgramSourceFreeInputIntentCid());
    assert(identity);
    const acquired=acquiredEffectPublicationAdmission({moon,control,prepared:f.prepared,
      compilation:f.compilation,allowed,definition,authorityScopeCid:'sha256:'+'a'.repeat(64),
      namespaceId:'store-reference-component',storeAuthorityCid,now:()=> '2026-10-21T00:00:00.000Z',
      resultDataPolicy:control.compiledSerializationPolicy(compiled)} as unknown as EffectAdmission);
    const plan=sourceFreeContentEffectPublicationPlan({acquired,compiled,generation:family.generation()} as unknown as EffectPlan);
    try{stage=(await f.owner.prepareCaptured({moon,control,store,execution,checkedHost:host,
      prepared:f.prepared,compilation:f.compilation,identity,definition,publicationPlan:plan,
      updateTargetSelections:f.selections,assertUpdateSelectionCurrent(){},contentOwner:family} as unknown as CapturedInput))!;}
    catch(error){t.diagnostic(`Original postcompute consumer: ${inspect(error,{depth:6})}`);throw error;}
    assert(stage.preview);
    const preview=JSON.parse(control.effectComputationPreviewWire(stage.preview));
    assert.equal(preview.effects.length,1);
    assert.equal(preview.effects[0].effect_kind,'command');
    assert.equal(preview.effects[0].changes.length,1);
    assert.equal(preview.effects[0].changes[0].intended_changes.value.path,'copy.jsonl');
    assert.deepEqual(preview.effects[0].changes[0].target_row_identity,JSON.parse(f.target!.resourceWire));
  }finally{
    await stage?.dispose();
    if(stage)await releaseCompletedRunPreparedPayloads(stage.storedResults,control);
    await execution?.close();
    if(execution)assert.equal((execution as Execution).cleanupPending(),false);
    await family?.close();
    if(family)assert.equal((family as Family).cleanupPending(),false);
    await store?.close();
    await f.close();
  }
});

test('actual Local STORE cold capture retains Source artifact and saved Run ownership',async t=>{
  const f=await storeOwnerFixture({withContentContracts:true,authoredResult:true,withCollection:true,withLocalDriver:true});
  const core=runtimeCore(moon),control=core.publicationControl;
  const directory=await mkdtemp(join(tmpdir(),'actql-store-cold-component-'));
  t.diagnostic(`Fresh component Store retained at ${directory}`);
  const storeAuthorityCid='sha256:'+'8'.repeat(64);
  let store: ContentStore | undefined, family: Family | undefined, execution: Execution | undefined,
    stage: Captured | undefined,recoveredComputation: Recovered | undefined,suspended=false;
  try{
    const {registry,values,fragment,ordered}=f.contentBodies!;
    const allowed=checked(moon.clientProgramIssueAllowedEffectRun(f.compilation,
      'sha256:'+'1'.repeat(64),'sha256:'+'2'.repeat(64),'2099-01-01T00:00:00.000Z'));
    const definition=checked(moon.clientProgramIssueEffectRunDefinition(allowed,
      'store-reference-component','store-reference-run','2026-10-21T00:00:00.000Z','2098-01-01T00:00:00.000Z'));
    const runDefinition=control.admit('run_definition',moon.strategyPublicationContractJson(definition),
      {maxWireBytes:1000000,maxNodes:100000,maxDepth:100});
    const compiled=control.adoptCheckedClientEffectSerializationRun(allowed,runDefinition);
    const owner=checked(moon.clientProgramBindCompiledEffectRun(f.prepared,allowed,definition));
    store=await openLocalPublicationStore({directory,storeAuthorityCid,
      capacityBytes:512*1024*1024,maxObjectBytes:localOutputLimits.maxWireBytes,maxObjects:100,
      maxContractNodes:100000,maxContractDepth:100,privateEvidenceKey:Buffer.alloc(32,7)},control);
    const content=installNodeContentRun({moon,core,registry,values,fragment,ordered,
      namespaceId:'store-reference-component',authorityScopeCid:'sha256:'+'a'.repeat(64),
      storeAuthorityCid,ownerPrincipal:'component',now:()=> '2026-10-21T00:00:00.000Z',authorize:()=>true});
    family=content.effectFamily({prepared:f.prepared,plan:{kind:'effect',compiled,runDefinition,
      serializationGraph:control.compiledSerializationGraph(compiled)},store,principalId:'component'} as FamilyInput);
    const host=moon.clientProgramOpenSourceFreeFamilyEffectHost(owner,
      registry,values,fragment,ordered,[family.provider]);
    assert(host,'the actual authored Content has its original family Host');
    const entry=createNodeHostEntry(()=>Promise.resolve(moon),installStrategyContributions);
    execution=await entry.runCapturedEffectComputation(host,
      {local:withLocalExecutionPauseHandler(undefined,boundary=>family!.handlePause(boundary as FamilyPause))});
    assert.equal(execution.status,'host-tasks-completed');
    assert(family.generation());
    assert(moon.clientProgramEffectCompilationResultNames(f.compilation).includes('answer'));
    const identity=moon.clientProgramEffectRequestIdentity(f.prepared,'sha256:'+'a'.repeat(64),
      'store-reference-request',moon.clientProgramSourceFreeInputIntentCid());
    assert(identity);
    const acquired=acquiredEffectPublicationAdmission({moon,control,prepared:f.prepared,
      compilation:f.compilation,allowed,definition,authorityScopeCid:'sha256:'+'a'.repeat(64),
      namespaceId:'store-reference-component',storeAuthorityCid,now:()=> '2026-10-21T00:00:00.000Z',
      resultDataPolicy:control.compiledSerializationPolicy(compiled)} as unknown as EffectAdmission);
    const plan=sourceFreeContentEffectPublicationPlan({acquired,compiled,generation:family.generation()} as unknown as EffectPlan);
    try{stage=(await f.owner.prepareCaptured({moon,control,store,execution,checkedHost:host,
      prepared:f.prepared,compilation:f.compilation,identity,definition,publicationPlan:plan,
      updateTargetSelections:f.selections,assertUpdateSelectionCurrent(){},contentOwner:family} as unknown as CapturedInput))!;}
    catch(error){t.diagnostic(`Original postcompute consumer: ${inspect(error,{depth:6})}`);throw error;}
    assert(stage.preview);
    const preview=JSON.parse(control.effectComputationPreviewWire(stage.preview));
    assert.equal(preview.effects.length,1);
    assert.equal(preview.effects[0].effect_kind,'command');
    assert.equal(preview.effects[0].changes.length,1);
    assert.equal(preview.effects[0].changes[0].intended_changes.value.path,'copy.jsonl');
    assert.deepEqual(preview.effects[0].changes[0].target_row_identity,JSON.parse(f.target!.resourceWire));
    const materials=JSON.parse(JSON.stringify(f.originals.captureRun({
      prepared:f.prepared,compilation:f.compilation,allowed,definition,identity})));
    // The actual Host beforeDefer callback prepares these SAME unsent intents
    // before suspending capture. This creates no dispatch or send permission.
    assert.equal(stage.apply.ledger.prepareCapturedSetIntents(
      stage.apply.capturedInputs,stage.apply.members,stage.apply.maxFrontierWork),1);
    await suspendCompletedEffectfulComputation({execution,store,storedResults:stage.storedResults,
      control,computation:stage.computation,preview:stage.preview} as unknown as SuspendInput);
    suspended=true;
    await stage.dispose();
    await execution.close();assert.equal(execution.cleanupPending(),false);execution=undefined;
    await family.close();assert.equal(family.cleanupPending(),false);family=undefined;
    // Re-admit only this NEW component's saved capture. No public/failed Run
    // state, private dispatch/retry or physical target send is a test port.
    recoveredComputation=await recoverCompletedEffectfulComputation({store,control,runDefinition,
      contractLimits:{maxWireBytes:1000000,maxNodes:100000,maxDepth:100}});
    const restored=f.originals.restoreRun(materials,runDefinition,identity);
    restored.assertUpdateSelectionCurrent();
    assert.deepEqual(f.originals.captureRun({...restored,identity}),materials);
    assert.deepEqual(JSON.parse(control.effectComputationPreviewWire(recoveredComputation.preview)),preview);
    assert.equal(recoveredComputation.effectSources.length,1);
    const savedSource=recoveredComputation.effectSources[0];
    assert.equal(savedSource.memberIndex,0);
    assert.equal(control.capturedEffectSourceArtifactCid(savedSource.source),savedSource.artifact.identity);
    assert.equal(control.capturedEffectSourceStoreAuthorityCid(savedSource.source),storeAuthorityCid);
    assert.match(control.capturedEffectSourceHoldingCid(savedSource.source),/^sha256:[0-9a-f]{64}$/u);
    // The actual imported recovery boundary returned this exact nominal
    // Source owner. Equal DATA cannot reconstruct its original capability.
    assert.throws(()=>control.capturedEffectSourceArtifactCid(Object.freeze({...savedSource.source})),
      /Foreign captured Effect source artifact/);
    const foreignDefinition=control.admit('run_definition',moon.strategyPublicationContractJson(
      checked(moon.clientProgramIssueEffectRunDefinition(allowed,'store-reference-component',
        'foreign-cold-content-run','2026-10-21T00:00:00.000Z','2098-01-01T00:00:00.000Z'))),
      {maxWireBytes:1000000,maxNodes:100000,maxDepth:100});
    assert.throws(()=>f.originals.restoreRun(materials,foreignDefinition,identity));
  }finally{
    await stage?.dispose();
    if(recoveredComputation)await suspendCompletedEffectfulComputation({execution:null,store,
      storedResults:recoveredComputation.storedResults,control,
      computation:recoveredComputation.computation,preview:recoveredComputation.preview} as unknown as SuspendInput);
    if(stage&&!suspended)await releaseCompletedRunPreparedPayloads(stage.storedResults,control);
    await execution?.close();
    if(execution)assert.equal((execution as Execution).cleanupPending(),false);
    await family?.close();
    if(family)assert.equal((family as Family).cleanupPending(),false);
    await store?.close();
    await f.close();
  }
});

test('actual Local STORE cold capture refuses altered original source schema',async t=>{
  const f=await storeOwnerFixture({withContentContracts:true,authoredResult:true,withCollection:true,withLocalDriver:true});
  const core=runtimeCore(moon),control=core.publicationControl;
  const directory=await mkdtemp(join(tmpdir(),'actql-store-schema-controls-'));
  t.diagnostic(`Fresh component Store retained at ${directory}`);
  const storeAuthorityCid='sha256:'+'8'.repeat(64);
  let store: ContentStore | undefined, family: Family | undefined, execution: Execution | undefined,
    stage: Captured | undefined, recoveredStage: Captured | undefined, recoveredComputation: Recovered | undefined,suspended=false;
  try{
    const {registry,values,fragment,ordered}=f.contentBodies!;
    const allowed=checked(moon.clientProgramIssueAllowedEffectRun(f.compilation,
      'sha256:'+'1'.repeat(64),'sha256:'+'2'.repeat(64),'2099-01-01T00:00:00.000Z'));
    const definition=checked(moon.clientProgramIssueEffectRunDefinition(allowed,
      'store-reference-component','store-reference-run','2026-10-21T00:00:00.000Z','2098-01-01T00:00:00.000Z'));
    const runDefinition=control.admit('run_definition',moon.strategyPublicationContractJson(definition),
      {maxWireBytes:1000000,maxNodes:100000,maxDepth:100});
    const compiled=control.adoptCheckedClientEffectSerializationRun(allowed,runDefinition);
    const owner=checked(moon.clientProgramBindCompiledEffectRun(f.prepared,allowed,definition));
    store=await openLocalPublicationStore({directory,storeAuthorityCid,
      capacityBytes:512*1024*1024,maxObjectBytes:localOutputLimits.maxWireBytes,maxObjects:100,
      maxContractNodes:100000,maxContractDepth:100,privateEvidenceKey:Buffer.alloc(32,7)},control);
    const content=installNodeContentRun({moon,core,registry,values,fragment,ordered,
      namespaceId:'store-reference-component',authorityScopeCid:'sha256:'+'a'.repeat(64),
      storeAuthorityCid,ownerPrincipal:'component',now:()=> '2026-10-21T00:00:00.000Z',authorize:()=>true});
    family=content.effectFamily({prepared:f.prepared,plan:{kind:'effect',compiled,runDefinition,
      serializationGraph:control.compiledSerializationGraph(compiled)},store,principalId:'component'} as FamilyInput);
    const host=moon.clientProgramOpenSourceFreeFamilyEffectHost(owner,
      registry,values,fragment,ordered,[family.provider]);
    assert(host,'the actual authored Content has its original family Host');
    const entry=createNodeHostEntry(()=>Promise.resolve(moon),installStrategyContributions);
    execution=await entry.runCapturedEffectComputation(host,
      {local:withLocalExecutionPauseHandler(undefined,boundary=>family!.handlePause(boundary as FamilyPause))});
    assert.equal(execution.status,'host-tasks-completed');
    assert(family.generation());
    assert(moon.clientProgramEffectCompilationResultNames(f.compilation).includes('answer'));
    const identity=moon.clientProgramEffectRequestIdentity(f.prepared,'sha256:'+'a'.repeat(64),
      'store-reference-request',moon.clientProgramSourceFreeInputIntentCid());
    assert(identity);
    const acquired=acquiredEffectPublicationAdmission({moon,control,prepared:f.prepared,
      compilation:f.compilation,allowed,definition,authorityScopeCid:'sha256:'+'a'.repeat(64),
      namespaceId:'store-reference-component',storeAuthorityCid,now:()=> '2026-10-21T00:00:00.000Z',
      resultDataPolicy:control.compiledSerializationPolicy(compiled)} as unknown as EffectAdmission);
    const plan=sourceFreeContentEffectPublicationPlan({acquired,compiled,generation:family.generation()} as unknown as EffectPlan);
    try{stage=(await f.owner.prepareCaptured({moon,control,store,execution,checkedHost:host,
      prepared:f.prepared,compilation:f.compilation,identity,definition,publicationPlan:plan,
      updateTargetSelections:f.selections,assertUpdateSelectionCurrent(){},contentOwner:family} as unknown as CapturedInput))!;}
    catch(error){t.diagnostic(`Original postcompute consumer: ${inspect(error,{depth:6})}`);throw error;}
    assert(stage.preview);
    const preview=JSON.parse(control.effectComputationPreviewWire(stage.preview));
    assert.equal(preview.effects.length,1);
    assert.equal(preview.effects[0].effect_kind,'command');
    assert.equal(preview.effects[0].changes.length,1);
    assert.equal(preview.effects[0].changes[0].intended_changes.value.path,'copy.jsonl');
    assert.deepEqual(preview.effects[0].changes[0].target_row_identity,JSON.parse(f.target!.resourceWire));
    const materials=JSON.parse(JSON.stringify(f.originals.captureRun({
      prepared:f.prepared,compilation:f.compilation,allowed,definition,identity})));
    const continuation=JSON.parse(stage.continuationWire);
    // The actual Host beforeDefer callback prepares these SAME unsent intents
    // before suspending capture. This creates no dispatch or send permission.
    assert.equal(stage.apply.ledger.prepareCapturedSetIntents(
      stage.apply.capturedInputs,stage.apply.members,stage.apply.maxFrontierWork),1);
    await suspendCompletedEffectfulComputation({execution,store,storedResults:stage.storedResults,
      control,computation:stage.computation,preview:stage.preview} as unknown as SuspendInput);
    suspended=true;
    await stage.dispose();
    await execution.close();assert.equal(execution.cleanupPending(),false);execution=undefined;
    await family.close();assert.equal(family.cleanupPending(),false);family=undefined;
    const recordCid=control.effectComputationRecordHoldingCid(runDefinition,store.storeAuthorityCid);
    const raw=await store.readPrivateEvidence('effect_capture',stage.computation.capturedRun.identity,recordCid);
    const original=JSON.parse(raw.toString('utf8'));
    assert.equal(original.effect_source_artifacts.length,1);
    const originalSchema=original.effect_source_artifacts[0].schema;
    assert.equal(originalSchema.cid,JSON.parse(original.effect_source_artifacts[0].artifact).result_schema_cid);
    const changes: {name: string; code: string; change(schema: ClosedSchema): void}[] = [
      {name:'foreign schema identity',code:'InvalidCompletedEffectSourceSchema',
        change:schema=>{schema.cid='sha256:'+'f'.repeat(64);}},
      // The Store hashes the complete schema wire before creating its holder.
      {name:'changed same-identity schema bytes',code:'PublicationObjectIdentityMismatch',
        change:schema=>{schema.wire='{}';}},
    ];
    const selected=process.env.ACTQL_SCHEMA_NEGATIVE_SELECTION===undefined?changes:
      changes.filter(value=>value.name===process.env.ACTQL_SCHEMA_NEGATIVE_SELECTION);
    assert(selected.length>0,'a nonempty exact negative selection is required');
    for(const {name,code,change} of selected){
      const changed=JSON.parse(raw.toString('utf8'));
      change(changed.effect_source_artifacts[0].schema);
      // Only this fresh component's authenticated private-record DATA port is
      // deliberately changed. Every actual Common/Store check remains active;
      // neither a schema identity nor its holder is fabricated as authority.
      const changedBytes=Buffer.from(JSON.stringify(changed));
      let consumers=0;
      const changedStore=Object.freeze({...store,readPrivateEvidence:async(...args: Parameters<ContentStore['readPrivateEvidence']>)=>{
        if(args[0]!=='effect_capture')return Reflect.apply(store!.readPrivateEvidence,store,args);
        const [kind,semanticCid,holdingCid,consume,beforeRead]=args;
        assert.equal(typeof consume,'function','recovery keeps the original Store consumer');
        return Reflect.apply(store!.readPrivateEvidence,store,[kind,semanticCid,holdingCid,(plaintext: Buffer,read: Parameters<NonNullable<typeof consume>>[1])=>{
          assert.equal(++consumers,1,'one actual protected Store consumer');
          assert(Buffer.isBuffer(plaintext));
          assert(changedBytes.byteLength<=plaintext.byteLength,'mutation fits the SAME original byte extent');
          // Alter only this fresh reader's authenticated DATA. Keep the actual
          // reader/context, beforeRead, bounds and finally retirement intact.
          plaintext.fill(0x20);
          changedBytes.copy(plaintext);
          return consume!(plaintext,read);
        },beforeRead]);
      }});
      await assert.rejects(recoverCompletedEffectfulComputation({store:changedStore,control,runDefinition,
        contractLimits:{maxWireBytes:1000000,maxNodes:100000,maxDepth:100}} as unknown as RecoverInput),
        error=>{assert.equal((error as {code?: string})?.code,code,name);return true;});
      assert.equal(consumers,1,name);
    }
    assert.deepEqual(JSON.parse((await store.readPrivateEvidence('effect_capture',
      stage.computation.capturedRun.identity,recordCid)).toString('utf8')),original,
      'refusal never changes the original saved capture');
  }finally{
    await stage?.dispose();
    if(stage&&!suspended)await releaseCompletedRunPreparedPayloads(stage.storedResults,control);
    await execution?.close();
    if(execution)assert.equal((execution as Execution).cleanupPending(),false);
    await family?.close();
    if(family)assert.equal((family as Family).cleanupPending(),false);
    await store?.close();
    await f.close();
  }
});
