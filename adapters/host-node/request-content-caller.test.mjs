import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {parse} from 'acorn';
import {installNodeContentRun} from './installed-content-run.mjs';
import {finishInstalledEffectModelScope} from './installed-effect-managed-run.mjs';
import {contentGenerationControl, runtimeCore} from '../host-common/runtime-core.mjs';
import {createContentPublicationControls} from '../host-common/runtime-content-publication-control.mjs';
import {localOutputLimits, localContractLimits} from './local-values-plan.mjs';
import {cleanupRequestInput} from '../local-node/request-preparation-adapter.mjs';
import {canonical} from './fixtures/file-listing-source.fixture.mjs';
import {constructRequestDomain} from './ordinary-source-model-materials.mjs';

// Actual methods with explicit Core/current ports. These are not a compiled
// Common ABI, a physical capacity admission or an ordinary Content receipt.
function method(file, name, ports, {methodOnly = false} = {}) {
  const source=readFileSync(new URL(file,import.meta.url),'utf8');let found, register;
  const walk=node=>{if(!node||typeof node!=='object')return;
    if(node.type==='Property'&&node.key?.name===name&&(!methodOnly||node.method===true)){assert(!found);found=node;}
    if(node.type==='FunctionDeclaration'&&node.id?.name==='registerRequestRun'){assert(!register);register=node;}
    for(const value of Object.values(node)){
      if(Array.isArray(value))value.forEach(walk);else if(value&&typeof value==='object')walk(value);
    }};
  walk(parse(source,{ecmaVersion:'latest',sourceType:'module'}));assert(found,name);
  const registration = register === undefined ? '' : source.slice(register.start, register.end);
  return Function('constructRequestDomain', ...Object.keys(ports),
    `const pendingRunRegistrations=new Set();${registration}\nreturn ({${source.slice(found.start,found.end)}}).${name};`
  )(constructRequestDomain, ...Object.values(ports));
}
const fail=code=>{throw Object.assign(new Error(code),{code});};

test('Content Host uses the same original content control that owns its workspace before the Request prefix constructor',()=>{
  const prepared={},request={},sdkRequest={},parent={},input={},selected={},rawWorkspace={},compiled={},definition={};
  const limits={maxRows:1,maxWork:100,maxEntries:100,maxValueBytes:100,maxValueNodes:100,maxValueDepth:10,maxFrames:10};
  let nativeConstructors=0;const moon={
    clientProgramEffectInputExportLimits:()=>({}),
    clientProgramSerializationWorkspaceCapacity:()=>rawWorkspace,
    clientProgramSerializationCapacityBytes:w=>{assert.equal(w,rawWorkspace);return{_0:7n,_1:9n};},
    clientProgramAcquisitionCount:()=>0, clientProgramInstalledManagedRunCheck(){},clientProgramInstalledManagedRunRetire(){},
  };
  const publications={prepareCheckedClientRequestSerializationPlan(p,i,r,c,d,l,w){
    assert.deepEqual([p,i,r,c,d,l,w],[parent,input,request,compiled,definition,limits,rawWorkspace]);
    nativeConstructors++;return selected;}};
  const control=contentGenerationControl(moon,publications);
  const workspace=control.workspaceCapacity({generation:{maxBytes:100,maxValueNodes:100,maxValueDepth:10,maxFrames:10},
    reference:{maxBytes:100,maxNodes:100,maxDepth:10},contract:localContractLimits,
    output:localOutputLimits,identitySlots:100});
  const plan={kind:'serialization',compiled,runDefinition:definition},original={},value={};
  const contentPreparation={prepared,inputHolder:{},contentControl:control,releaseAliases(){}};
  const record={},manager={prepareSerializationRun(p,r,identity,construct){
    assert.deepEqual([p,r,identity],[prepared,sdkRequest,request]);assert.equal(construct(parent,input),selected);
    return{original,value};}};
  const prepare=method('./embedded-local.mjs','prepareManagedSerializationRun',{
    sourceManaged:manager,computeManaged:undefined,moon,record,originalInstallation:{},originals:{},checked:v=>v,
    // This mirrors the actual factory: each new facade has its own workspace
    // registry. Rebuilding a facade cannot accept another facade's original.
    runtimeCore:()=>({contentGenerationControl:contentGenerationControl(moon,publications)}),
    clientOperationError:code=>Object.assign(new Error(code),{code}),
    assertSourceManagedInstallationCurrent(){},originalSourceManagedHostRequest:()=>sdkRequest});
  const run=prepare(moon,prepared,request,plan,limits,workspace,contentPreparation);
  assert.equal(nativeConstructors,1);assert.equal(run.content,control);assert.equal(run.serialization,selected);
  assert.throws(()=>contentGenerationControl(moon,publications).prepareRequestPrefix(
    parent,input,request,compiled,definition,limits,workspace),/Foreign Content workspace capacity/);
  assert.equal(nativeConstructors,1);
});

test('keyed Content facade forwards original Request constructor inputs and unwraps only its own retained workspace',()=>{
  const parent={},input={},request={},keyed={},direct={},content={},contracts={},rawWorkspace={},selected={};
  const transfers=[11n,12n],executions=[13n,14n],q='original query contract',e='original evidence contract';
  const limits={maxRows:3,maxWork:20,maxEntries:30,maxValueBytes:40,maxValueNodes:50,maxValueDepth:6,maxFrames:7};
  let calls=0,primary;
  const moon={clientProgramEffectInputExportLimits:()=>({}),
    clientProgramSerializationWorkspaceCapacity:()=>rawWorkspace,
    clientProgramSerializationCapacityBytes:()=>({_0:11n,_1:12n}),
    clientProgramPrepareRequestKeyedContentPlan(...args){assert.equal(this,moon);
      assert.deepEqual(args,[parent,input,request,keyed,direct,content,80,80,90,q,e,transfers,executions,
        80,90,contracts,1,2,3,20,30,40,50,6,7,rawWorkspace]);
      assert.equal(args[11],transfers);assert.equal(args[12],executions);calls++;
      if(primary!==undefined)throw primary;return{$tag:1,_0:selected};}};
  const control=contentGenerationControl(moon,{});
  const workspace=control.workspaceCapacity({generation:{maxBytes:100,maxValueNodes:100,maxValueDepth:10,maxFrames:10},
    reference:{maxBytes:100,maxNodes:100,maxDepth:10},contract:localContractLimits,output:localOutputLimits,identitySlots:100});
  const prepare=actual=>control.prepareRequestKeyedPlan(parent,input,request,keyed,direct,content,
    80,90,q,e,transfers,executions,contracts,1,2,limits,actual);
  assert.equal(prepare(workspace),selected);assert.equal(calls,1);
  assert.throws(()=>prepare({...workspace}),/Foreign Content workspace capacity/);assert.equal(calls,1);
  primary=new Error('same original typed constructor failure');assert.throws(()=>prepare(workspace),cause=>cause===primary);
  assert.equal(calls,2);delete moon.clientProgramPrepareRequestKeyedContentPlan;
  assert.throws(()=>prepare(workspace),/Request keyed Content constructor unavailable/);assert.equal(calls,2);
});

function managerFixture({compileFailure,completeFailure}={}) {
  const prepared={},request={},identity={},parent={},input={},graph={},artifact={},selected={},value={},original={};
  const holder={},admission={},calls=[],runs=new WeakMap(),liveRuns=new Set(),view={};
  const moon={clientProgramPreparationBorrowRead:h=>{assert.equal(h,holder);return prepared;},
    clientProgramCompleteRequestSerializationPreparation(p,i,s){
      assert.deepEqual([p,i,s],[parent,input,selected]);assert.equal(state.contentPlan,selected);calls.push('complete');
      if(completeFailure)throw completeFailure;
    },
    clientProgramAdoptRequestContentPreparation(p,r){assert.deepEqual([p,r],[parent,identity]);calls.push('adopt');return value;}};
  const state={parent,prepared,holder,compilationFamily:'content',context:{runtime:moon},original};
  const producer={receipt:input,preparation:state,liveRuns:0};
  const ports={current:()=>{},producerForRequest:r=>{assert.equal(r,request);return producer;},
    fail,originals:{installation:{sequenceContractOriginal:{moon,admission}}},view,checked:v=>v,
    callbacks:{request:(_o,p)=>{assert.equal(p,prepared);return request;}},runs,liveRuns};
  for(const name of ['prepareContentCompilation','prepareSerializationRun','adoptContentPreparation']){
    view[name]=method('./ordinary-source-managed.mjs',name,ports);
  }
  const compile=(p,i,g,c)=>{assert.deepEqual([p,i,g,c],[parent,input,graph,admission]);calls.push('compile');
    assert(state.preparing);if(compileFailure)throw compileFailure;return artifact;};
  const construct=(p,i)=>{assert.deepEqual([p,i],[parent,input]);assert.equal(state.contentCompilation,artifact);
    calls.push('construct');assert(state.preparing);
    assert.throws(()=>view.prepareSerializationRun(prepared,request,identity,construct),{code:'ForeignInstalledSourceProducer'});
    return selected;};
  return{calls,state,selected,value,artifact,graph,prepared,runs,
    compile:()=>view.prepareContentCompilation(prepared,request,graph,compile),
    foreign:()=>view.prepareContentCompilation(prepared,request,{},compile),
    adopt:()=>view.prepareSerializationRun(prepared,request,identity,construct)};
}

test('Request Content manager compiles one original graph and completes its same selected prefix before adoption',()=>{
  const f=managerFixture();assert.equal(f.compile(),f.artifact);assert.equal(f.compile(),f.artifact);
  assert.throws(f.foreign,{code:'ForeignInstalledSourceProducer'});
  const run=f.adopt();assert.equal(run.value,f.value);assert.equal(run.content,f.selected);
  assert.equal(f.runs.get(f.prepared),run);assert.equal(f.state.contentCompilation,undefined);
  assert.deepEqual(f.calls,['compile','construct','complete','adopt']);
});

test('Request Content manager retains its original constructor and completion failures without compiling or issuing twice',()=>{
  const primary=new Error('same-original-compiler'),f=managerFixture({compileFailure:primary});
  assert.throws(f.compile,e=>e===primary);assert.throws(f.compile,e=>e===primary);
  assert.equal(f.state.contentGraph,f.graph);assert.deepEqual(f.calls,['compile']);
  const failed=new Error('same-original-completion'),g=managerFixture({completeFailure:failed});
  g.compile();assert.throws(g.adopt,e=>e===failed);assert.throws(g.adopt,e=>e===failed);
  assert.equal(g.state.contentPlan,g.selected);assert.equal(g.state.contentCompilation,g.artifact);
  assert.deepEqual(g.calls,['compile','construct','complete']);
});

function hostFixture({constructFailure}={}) {
  const prepared={},request={},sdkRequest={},parent={},input={},selected={},original={},value={},limits={},workspace={};
  const plan={kind:'serialization',compiled:{},runDefinition:{}},calls=[],record={},originalInstallation={},originals={};
  const contentPreparation={prepared,inputHolder:{},releaseAliases(){assert.equal(this,contentPreparation);calls.push('alias-cut');this.retired=true;}};
  const primary=new Error('same-consumed-parent-return');let cleanup=true,severFailure;
  const content={prepareRequestPrefix(p,i,r,c,d,l,w){
    assert.deepEqual([p,i,r,c,d,l,w],[parent,input,request,plan.compiled,plan.runDefinition,limits,workspace]);
    assert.equal(record.computeRuns.get(prepared).selecting,true);calls.push('prefix-plan');return selected;
  },cleanupRequestPrefix(v,s){assert.equal(this,content);assert.deepEqual([v,s],[value,selected]);
    calls.push('prefix-cleanup');if(cleanup instanceof Error)throw cleanup;return cleanup;}};
  contentPreparation.contentControl=content;
  const moon={clientProgramAcquisitionCount:()=>0, clientProgramInstalledManagedRunCheck(v,p,r){assert.equal(this,moon);assert.deepEqual([v,p,r],[value,prepared,request]);},
    clientProgramInstalledManagedRunRetire(v){assert.equal(this,moon);assert.equal(v,value);calls.push('parent-retire');},
    clientProgramInstalledPreparationPayloadSevered:()=>true};
  const manager={prepareSerializationRun(p,r,identity,construct){
    assert.deepEqual([p,r,identity],[prepared,sdkRequest,request]);construct(parent,input);
    if(constructFailure)throw constructFailure;return{original,value};
  },severPreparation(p,o){assert.deepEqual([p,o],[prepared,original]);calls.push('sever');
    if(severFailure){const failure=severFailure;severFailure=undefined;throw failure;}}};
  const ports={sourceManaged:manager,computeManaged:undefined,moon,record,originalInstallation,originals,finishInstalledEffectModelScope,
    runtimeCore:()=>({contentGenerationControl:content}),clientOperationError:code=>Object.assign(new Error(code),{code}),
    assertSourceManagedInstallationCurrent:()=>{},originalSourceManagedHostRequest:()=>sdkRequest,checked:v=>v,
    managedPreparationRetirementContinuation:run=>{assert(run.serializationCleaned);return()=>calls.push('finish');}};
  const prepare=method('./embedded-local.mjs','prepareManagedSerializationRun',ports),retire=method('./embedded-local.mjs','retireManagedComputeRun',ports);
  return{record,calls,prepared,selected,value,primary,content,
    begin:()=>prepare(moon,prepared,request,plan,limits,workspace,contentPreparation),retire:()=>retire(prepared),
    setCleanup:v=>{cleanup=v;},failSever:()=>{severFailure=primary;}};
}

test('Request Content Host spends the same prefix ACK once across a consumed parent-return failure',()=>{
  const f=hostFixture(),run=f.begin();assert.equal(f.begin(),run);assert.equal(run.serialization,f.selected);
  f.setCleanup(false);assert.throws(f.retire,{code:'InstalledContentRunCleanupPending'});
  assert(!f.calls.includes('parent-retire'));assert.equal(run.serializationCleaned,false);
  const primary=new Error('original-child-cleanup');f.setCleanup(primary);assert.throws(f.retire,e=>e===primary);
  f.setCleanup(true);f.failSever();assert.throws(f.retire,e=>e===f.primary);assert.equal(run.serializationCleaned,true);
  f.content.cleanupRequestPrefix=()=>assert.fail('Captured original receiver/method must be retained');
  const finish=f.retire();finish();assert.equal(f.calls.filter(x=>x==='prefix-cleanup').length,3);
  assert.equal(run.prepared,undefined);assert.equal(run.serialization,undefined);
});

test('Request Content Host keeps a refused Plan on its original failed bag without entering prefix execution',()=>{
  const primary=new Error('original-adoption-refused'),f=hostFixture({constructFailure:primary});
  assert.throws(f.begin,e=>e===primary);assert.throws(f.begin,e=>e===primary);
  const run=f.record.computeRuns.get(f.prepared);assert.equal(run.serialization,f.selected);
  assert.equal(run.failure,primary);assert.equal(f.calls.filter(x=>x==='prefix-plan').length,1);
  f.retire();assert.equal(f.record.computeRuns.has(f.prepared),false);
  assert(!f.calls.includes('prefix-cleanup'));assert(!f.calls.includes('parent-retire'));
});

test('terminal Content failed start retries only the same retained managed prefix cleanup without a scalar Ledger',async()=>{
  const preparedProgram={},request={},selected={},managed={value:{},serialization:selected,closed:false},compiled={};
  const plan={kind:'serialization',compiled,serializationGraph:{task:0,step:1},
    runDefinition:{identity:'definition',wire:'{"valid_until":"2099-01-01T00:00:00.000Z"}'}};
  const primary=new Error('original-start-after-prefix-retention');let execution,cleanupReady=false,prepares=0,cleanups=0,starts=0;
  const control={workspaceCapacity:()=>({}),requestPrefixCapacity:s=>{assert.equal(s,selected);return{retainedBytes:7n,executionBytes:9n};},
    prefixCapacity(){assert.fail('No provider reconstruction or capacity traversal');},
    prefix(){assert.fail('No scalar-ledger prefix path');},
    startRequestPrefix(run,p,s){assert.deepEqual([run,p,s],[managed.value,preparedProgram,selected]);starts++;throw primary;},
    cleanupRequestPrefix(run,s){assert.deepEqual([run,s],[managed.value,selected]);cleanups++;return cleanupReady;}};
  const run=installNodeContentRun({moon:{clientProgramAcquisitionCount:()=>0,
    clientProgramAcquisitionLedger:()=>assert.fail('Request terminal Content cannot create another Ledger')},
    core:{contentGenerationControl:control,publicationControl:{checkClientCompiledRunOwner:()=>{},
      checkedClientSerializationGenerationLimits:()=>({maxRows:1,maxBytes:16})}},
    preparedRunRequired:true,assertRunCurrent:()=>{},retainPreparation(p,original){assert.equal(p,preparedProgram);original.inputHolder={};},ownerPrincipal:'principal',storeAuthorityCid:'store',
    now:()=> '2026-10-31T00:00:00.000Z',authorize:()=>true,
    prepareSerializationOutputDemand:(_p,_c,_s,generation,_reference,_contract,output,identitySlots)=>
      ({generationLimits:generation,outputLimits:output,identitySlots,workspace:{}}),
    prepareSerializationManagedRun(p,r,actual,_limits,_workspace,original){
      assert.deepEqual([p,r,actual],[preparedProgram,request,plan]);assert.equal(original.contentControl,control);
      prepares++;return managed;}});
  run.prepareRun({preparedProgram,request,plan});run.prepareRun({preparedProgram,request,plan});assert.equal(prepares,1);
  const store={storeAuthorityCid:'store',status:()=>({closed:false}),confirmCommittedIndex:async()=>undefined};
  await assert.rejects(run({preparedProgram,plan,store,principalId:'principal',retainExecution:owner=>{execution=owner;}}),e=>e===primary);
  assert.equal(execution.cleanupPending(),true);assert.equal(await execution.cleanup(),false);
  assert.equal(starts,1);cleanupReady=true;assert.equal(await execution.cleanup(),true);assert.equal(cleanups,2);
  assert.equal(await execution.cleanup(),true);assert.equal(cleanups,2);assert.equal(starts,1);
});

test('Request Content runtime constructors unwrap only their registered graph, compiler, Definition and workspace originals', () => {
  const parent = {}, input = {}, allowed = {}, rawGraph = {}, contracts = {}, artifact = {}, rawCompiled = {};
  const rawDefinition = {name: 'run_definition'}, rawPlan = {name: 'compiled_plan'};
  const request = {}, rawWorkspace = {}, selected = {}, admission = {}, evidence = {}, calls = [];
  const limits = {maxRows: 11, maxWork: 12, maxEntries: 13, maxValueBytes: 14,
    maxValueNodes: 15, maxValueDepth: 16, maxFrames: 17};
  const ok = value => ({$tag: 1, _0: value});
  const moon = {
    strategyRemoteManagedOutputEvidenceKind: () => 'fixture metadata',
    strategyPublicationContractName: value => value.name,
    strategyPublicationContractIdentityField: () => 'cid',
    strategyPublicationContractIdentity: () => 'sha256:' + '1'.repeat(64),
    strategyPublicationContractJson: () => '{}',
    strategyRunEvidenceName: () => 'fixture_evidence',
    strategyRunEvidenceIdentity: () => 'evidence',
    strategyRunEvidenceJson: () => '{}',
    clientProgramAllowedEffectRunAdmission(value) {
      assert.strictEqual(value, allowed);
      return admission;
    },
    clientProgramEffectAllowedSerializationRun(value) {
      assert.strictEqual(value, allowed);
      return ok(rawCompiled);
    },
    clientProgramCheckCompiledRunDefinition: (value, definition) => value === rawCompiled && definition === rawDefinition,
    clientProgramCompiledRunHasSerialization: value => value === rawCompiled,
    clientProgramCompiledRunTemplate: () => evidence,
    clientProgramCompiledRunPlan: () => rawPlan,
    clientProgramCompiledRunPrepared: () => evidence,
    clientProgramCompiledRunAuthorization: () => evidence,
    clientProgramCompiledRunAdmission: () => admission,
    clientProgramCompiledRunSerializationGraph(value) {
      assert.strictEqual(value, rawCompiled);
      return rawGraph;
    },
    clientProgramSerializationPlanGraphCoordinates: () => ({_0: 0, _1: 1}),
    clientProgramSerializationPlanGraphWire: () => '{}',
    clientProgramEffectInputExportLimits: () => ({}),
    clientProgramSerializationWorkspaceCapacity: () => rawWorkspace,
    clientProgramSerializationCapacityBytes: () => ({_0: 7n, _1: 9n}),
    clientProgramPrepareRequestSerializationCompilation(...args) {
      assert.strictEqual(this, moon);
      assert.equal(args.length, 4);
      [parent, input, rawGraph, contracts].forEach((value, index) => assert.strictEqual(args[index], value));
      calls.push('compile');
      return ok(artifact);
    },
    clientProgramPrepareRequestSerializationPlan(...args) {
      assert.strictEqual(this, moon);
      [parent, input, request, rawCompiled, rawDefinition].forEach((value, index) => assert.strictEqual(args[index], value));
      assert.deepEqual(args.slice(5, 12), [11, 12, 13, 14, 15, 16, 17]);
      assert.strictEqual(args[12], rawWorkspace);
      assert.equal(args.length, 13);
      calls.push('plan');
      return ok(selected);
    },
  };
  // Core supplies opaque originals. The real adapter issues and unwraps all
  // four caller-visible values using its own registrations.
  const {publicationControl, contentGenerationControl: generation} = runtimeCore(moon);
  const {runDefinition} = publicationControl.originalCheckedClientEffectPublication(allowed, rawDefinition, localContractLimits);
  const compiled = publicationControl.adoptCheckedClientEffectSerializationRun(allowed, runDefinition);
  const graph = publicationControl.compiledSerializationGraph(compiled);
  const workspace = generation.workspaceCapacity({
    generation: {maxBytes: 100, maxValueNodes: 100, maxValueDepth: 10, maxFrames: 10},
    reference: {maxBytes: 100, maxNodes: 100, maxDepth: 10},
    contract: localContractLimits, output: localOutputLimits, identitySlots: 100,
  });
  const compile = value => publicationControl.prepareCheckedClientRequestSerializationCompilation(parent, input, value, contracts);
  const prepare = (owner, definition, capacity) =>
    generation.prepareRequestPrefix(parent, input, request, owner, definition, limits, capacity);
  assert.strictEqual(compile(graph), artifact);
  assert.throws(() => compile({...graph}), /Foreign Content compilation graph/);
  assert.strictEqual(prepare(compiled, runDefinition, workspace), selected);
  assert.throws(() => prepare({...compiled}, runDefinition, workspace), /Foreign Client compiled Content/);
  assert.throws(() => prepare(compiled, {...runDefinition}, workspace), /Foreign publication contract/);
  assert.throws(() => prepare(compiled, runDefinition, {...workspace}), /Foreign Content workspace/);
  assert.deepEqual(calls, ['compile', 'plan']);
});

test('Request Content runtime retains original prefix start and cleanup without replacing a failed child', () => {
  const run = {}, program = {}, selected = {}, prefix = {}, calls = [];
  const primary = new Error('original-prefix-start');
  let replyLost = false, ready = false, fields = [0n, 1n, 0n, 0n, 7n, 9n];
  const moon = {
    clientProgramPreparedInstalledSerializationPrefixRequirements(value) {
      assert.strictEqual(value, selected);
      return fields;
    },
    clientProgramInstalledManagedSerializationPrefixStart(actualRun, actualProgram, actualSelection) {
      assert.strictEqual(this, moon);
      assert.strictEqual(actualRun, run);
      assert.strictEqual(actualProgram, program);
      assert.strictEqual(actualSelection, selected);
      calls.push('start');
      if (replyLost) throw primary;
      return {$tag: 1, _0: prefix};
    },
    clientProgramInstalledManagedSerializationPrefixCleanup(actualRun, actualSelection) {
      assert.strictEqual(this, moon);
      assert.strictEqual(actualRun, run);
      assert.strictEqual(actualSelection, selected);
      calls.push('cleanup');
      return {$tag: 1, _0: ready};
    },
    clientProgramSerializationPrefixWork(actual) {
      assert.strictEqual(actual, prefix);
      return {$tag: 1, _0: 3n};
    },
  };
  const control = contentGenerationControl(moon, {});
  assert.deepEqual(control.requestPrefixCapacity(selected), {retainedBytes: 7n, executionBytes: 9n});
  fields = [0n, 2n, 0n, 0n, 7n, 9n];
  assert.throws(() => control.requestPrefixCapacity(selected), /Invalid Content prefix requirements/);
  fields = [0n, 1n, 0n, 0n, -1n, 9n];
  assert.throws(() => control.requestPrefixCapacity(selected), /Invalid Content prefix requirements/);
  assert.strictEqual(control.startRequestPrefix(run, program, selected), prefix);
  assert.equal(control.prefixWork(prefix), 3n);
  assert.throws(() => contentGenerationControl(moon, {}).prefixWork(prefix), /Foreign Content prefix/);
  replyLost = true;
  assert.throws(() => control.startRequestPrefix(run, program, selected), cause => cause === primary);
  assert.equal(control.cleanupRequestPrefix(run, selected), false);
  ready = true;
  assert.equal(control.cleanupRequestPrefix(run, selected), true);
  assert.deepEqual(calls, ['start', 'start', 'cleanup', 'cleanup']);
});

test('Request Content custody selects terminal source-free or managed source Serialization and keeps mixed purposes separate',()=>{
  const source=readFileSync(new URL('./embedded-local.mjs',import.meta.url),'utf8');let selected;
  const walk=node=>{if(!node||typeof node!=='object')return;
    if(node.type==='VariableDeclarator'&&node.id?.name==='localPreparationCustody')selected=node.init.arguments[0];
    for(const value of Object.values(node)){if(Array.isArray(value))value.forEach(walk);else if(value&&typeof value==='object')walk(value);}};
  walk(parse(source,{ecmaVersion:'latest',sourceType:'module'}));assert(selected);
  const values=new WeakMap(),moon={clientProgramPreparationBorrowSibling(){},
    clientProgramSerializationOccurrences:p=>values.get(p).serializations,
    clientProgramComposedInferOccurrences:p=>({$tag:1,_0:values.get(p).infers}),
    clientProgramAcquisitionCount:p=>values.get(p).acquisitions};
  const select=Function('preparation','prepareSubmit','moon','runtimeIsOk','runtimeField',
    `return (${source.slice(selected.start,selected.end)});`)(
    {canRetireManagedPreparation:()=>true,managesInstalledSources:()=>true},
    {kindOf:p=>values.get(p).kind},moon,v=>v.$tag===1,(v,i)=>v['_'+i]);
  const base={kind:'effect_free',serializations:[{}],infers:[],acquisitions:0};
  const prepared={};values.set(prepared,base);assert.equal(select(prepared),true);
  const keyed={};values.set(keyed,{...base,acquisitions:2});assert.equal(select(keyed),true);
  const ordinary={};values.set(ordinary,{...base,acquisitions:1});assert.equal(select(ordinary),true);
  for(const change of [{acquisitions:3},{infers:[{}]},{serializations:[{},{}]},{kind:'effectful'}]){
    const p={};values.set(p,{...base,...change});assert.equal(select(p),false);
  }
  moon.clientProgramPreparationBorrowSibling=undefined;assert.equal(select(prepared),false);
});


test('Request Content manager cuts its selected Plan alias before a consumed borrow return fails',()=>{
  const prepared={},original={},holder={},runs=new WeakMap(),primary=new Error('same consumed return');let returns=0;
  const state={prepared,holder,adopting:true,contentPreparation:{retired:true},context:{runtime:{
    clientProgramPreparationBorrowRead:h=>{assert.equal(h,holder);return prepared;},
    clientProgramPreparationBorrowRetirementStarted:h=>{assert.equal(h,holder);return true;},
    clientProgramPreparationBorrowReturn:h=>{assert.equal(h,holder);assert.equal(run.content,undefined);
      assert.equal(state.contentPreparation,undefined);assert.equal(state.holder,undefined);returns++;throw primary;}}}};
  const producer={preparation:state,body:{},request:{}},run={prepared,request:{},original,producer,content:{}};runs.set(prepared,run);
  const sever=method('./ordinary-source-managed.mjs','severPreparation',{runs,fail,checked:v=>v});
  assert.throws(()=>sever(prepared,original),e=>e===primary);assert.equal(run.content,undefined);
  sever(prepared,original);assert.equal(returns,1);
});


function modelContentFixture({constructorFailure} = {}) {
  const prepared = {}, request = {}, sdkRequest = {}, parent = {}, input = {}, compilation = {}, holder = {};
  const graph = {}, component = {}, scope = {}, value = {}, original = {}, prefix = {}, calls = [];
  const plan = {kind: 'infer', inferGraph: graph, serializationGraph: component,
    compiled: {owner: prepared}, runDefinition: {wire: '{"valid_until":"2027-01-01T00:00:00.000Z"}'}};
  const model = {compiled: plan.compiled, runDefinition: plan.runDefinition,
    graph, serializationGraph: component, scope: undefined,
    control: {}, releaseAliases() {
      assert.equal(this, model); assert.equal(model.scope, undefined);
      calls.push('model alias cut');
    }};
  let retired = false, returns = 0, retained;
  const moon = {clientProgramAcquisitionCount: () => 0,
    clientProgramPreparationBorrowRead: actual => {assert.equal(actual, holder); return prepared;},
    clientProgramPreparationBorrowRetirementStarted: actual => {assert.equal(actual, holder); return retired;},
    clientProgramPreparationBorrowReturn: actual => {assert.equal(actual, holder); returns++; return {$tag: 1, _0: true};},
    clientProgramAbortRequestPreparation: actual => {assert.equal(actual, parent); retired = true; return {$tag: 1, _0: undefined};},
    clientProgramInstalledManagedRunRetire() {assert.fail('No independent Model or Content parent retirement');},
    clientProgramInstalledManagedRunCheck(v, p, r) {assert.deepEqual([v, p, r], [value, prepared, request]);},
  };
  const state = {prepared, parent, holder, compilationFamily: 'model', context: {runtime: moon}};
  const producer = {receipt: input, preparation: state};
  const retain = method('./ordinary-source-managed.mjs', 'retainContentPreparation', {
    current() {}, producerForRequest: actual => {assert.equal(actual, sdkRequest); return producer;}, fail});
  const record = {}, originals = {}, originalInstallation = {releaseRequestDomainAliases(p) {
    assert.equal(p, prepared); calls.push('selection alias cut');
  }};
  const contentControl = {workspaceCapacity: () => ({}),
    requestPrefixCapacity(actual) {assert.equal(actual, prefix); return {retainedBytes: 11n, executionBytes: 13n};},
    cleanupRequestPrefix() {assert.fail('No prefix starts in constructor fixture');}};
  const manager = {prepareModelRun(p, r, identity, m, construct) {
    assert.deepEqual([p, r, identity, m], [prepared, sdkRequest, request, model]);
    assert.equal(state.contentPreparation, retained);
    assert.equal(retained.inputHolder, holder);
    construct(parent, input, compilation);
    model.scope = scope;
    return {original, value};
  }};
  const ports = {sourceManaged: undefined, computeManaged: manager, moon, record, originals, originalInstallation,
    runtimeCore: () => ({publicationControl: model.control}), checked: result => result,
    assertManagedComputeInstallationCurrent() {}, originalSourceManagedHostRequest: () => sdkRequest,
    clientOperationError: code => Object.assign(new Error(code), {code}), finishInstalledEffectModelScope,
    prepareRequestMockModelPlan(o, run, m, c, p, i) {
      assert.deepEqual([o, m, c, p, i], [originals, model, compilation, parent, input]);
      assert.equal(record.computeRuns.get(prepared), run);
      assert.equal(record.computeLiveRuns.has(run), true);
      assert.equal(run.contentPreparation, retained);
      assert.equal(retained.managed, run);
      assert.equal(run.content, contentControl);
      assert.equal(retained.plan, plan);
      calls.push('same Model Request constructor');
      if (constructorFailure) throw constructorFailure;
      run.serialization = prefix;
      return {};
    }};
  const prepare = method('./embedded-local.mjs', 'prepareManagedModelRun', ports, {methodOnly: true});
  const retire = method('./embedded-local.mjs', 'retireManagedComputeRun', ports);
  const content = installNodeContentRun({moon, preparedRunRequired: true, assertRunCurrent() {},
    registry: '{}', values: '{}', ownerPrincipal: 'owner', storeAuthorityCid: 'store', now: () => '2026-11-01T00:00:00.000Z',
    authorize: () => true,
    retainPreparation(p, actual) {
      assert.equal(p, prepared); retained = actual;
      actual.releaseSelection = originalInstallation.releaseRequestDomainAliases;
      retain(prepared, sdkRequest, actual);
      calls.push('same Request record retained');
    },
    prepareSerializationOutputDemand:(_p,_c,_s,generation,_reference,_contract,output,identitySlots)=>
      ({generationLimits:generation,outputLimits:output,identitySlots,workspace:{}}),
    prepareModelManagedRun: (p, r, m) => prepare(moon, p, r, m),
    prepareSerializationManagedRun() {assert.fail('No separate terminal Content adoption');},
    core: {contentGenerationControl: contentControl,
      publicationControl: {checkClientCompiledRunOwner(c, p) {assert.equal(c.owner, p);},
        checkedClientSerializationGenerationLimits: () => ({maxRows: 1, maxBytes: 128})}}});
  const begin = () => content.prepareModelRun({preparedProgram: prepared, plan, request, model});
  return {begin, content, state, model, calls, prepared, plan, request, record,
    retained: () => retained, returns: () => returns,
    abort: () => cleanupRequestInput(state, p => {assert.equal(p, prepared); retire(p);})};
}

test('Model Content caller retains the same Request and Host record before one shared constructor', () => {
  const f = modelContentFixture(); f.begin(); f.begin();
  const original = f.retained(), run = f.record.computeRuns.get(f.prepared);
  assert.equal(f.state.contentPreparation, original);
  assert.equal(f.model.contentPreparation, original);
  assert.equal(original.managed, run);
  assert.equal(run.serializationCleaned, false);
  assert.equal(typeof f.content.generate, 'function');
  assert.deepEqual(f.calls, ['same Request record retained', 'same Model Request constructor']);
});

test('Model Content caller preserves partial constructor failure until same Request abort and original holder retirement', () => {
  const primary = new Error('original mixed constructor'), f = modelContentFixture({constructorFailure: primary});
  assert.throws(f.begin, cause => cause === primary);
  assert.throws(f.begin, cause => cause === primary);
  const original = f.retained();
  assert.equal(f.state.contentPreparation, original);
  assert.equal(f.model.contentPreparation, original);
  assert.equal(f.record.computeRuns.get(f.prepared).failure, primary);
  assert.throws(() => Reflect.apply(original.releaseAliases, original, [undefined, original.inputHolder]),
    /InstalledContentRunCleanupPending/);
  f.abort();
  assert.equal(original.retired, true);
  assert.equal(original.plan, undefined);
  assert.equal(original.model, undefined);
  assert.equal(f.state.contentPreparation, undefined);
  assert.equal(f.returns(), 1);
  assert.equal(f.record.computeLiveRuns.size, 0);
  assert.throws(f.begin, /ForeignInstalledContentRun/);
  assert.equal(f.calls.filter(value => value === 'same Model Request constructor').length, 1);
});

test('Model Content generate refuses missing original preparation before writer or prefix starts', async () => {
  const f = modelContentFixture();
  await assert.rejects(() => f.content.generate({preparedProgram: f.prepared, plan: f.plan,
    store: {storeAuthorityCid: 'store', status: () => ({closed: false}),
      createPreparedObjectWriter() {assert.fail('No Store child before original preparation');}},
    principalId: 'owner', retainExecution() {assert.fail('No generated child before original preparation');}}),
  /InstalledContentRunPreparationUnavailable/);
  assert.deepEqual(f.calls, []);
});


test('Request acquired Model Content borrows its adopted Source Ledger and starts only with the original Row capture', async () => {
  const preparedProgram = {}, request = {}, selected = {}, compiled = {}, graph = {},
    ledger = {}, rawCapture = {}, source = {}, sourceCapacity = {};
  const managed = {value: {}, serialization: selected, closed: false};
  const plan = {kind: 'infer', compiled, inferGraph: graph, serializationGraph: {task: 1, step: 2},
    runDefinition: {identity: 'definition', wire: '{"valid_until":"2099-01-01T00:00:00.000Z"}'}};
  const model = {compiled, runDefinition: plan.runDefinition, graph, serializationGraph: plan.serializationGraph};
  const primary = new Error('original acquired prefix child failure');
  let execution, cleanupReady = false, starts = 0, captures = 0, ledgerCalls = 0, cleanups = 0;
  const control = {workspaceCapacity: () => ({}), requestPrefixCapacity: actual => {
    assert.equal(actual, selected); return {retainedBytes: 7n, executionBytes: 9n};
  }, prefixCapacity() {assert.fail('Do not reconstruct the adopted Model prefix');},
  prefix() {assert.fail('No independent acquired Content prefix');},
  startRequestPrefix() {assert.fail('An empty prefix cannot substitute the original Row capture');},
  startRequestAcquiredPrefix(r, p, s, c) {
    assert.deepEqual([r, p, s, c], [managed.value, preparedProgram, selected, rawCapture]);
    starts++; throw primary;
  }, cleanupRequestPrefix(r, s) {
    assert.deepEqual([r, s], [managed.value, selected]); cleanups++; return cleanupReady;
  }};
  const moon = {clientProgramAcquisitionCount: () => 1,
    clientProgramPrepareSerializationCapturedLedger() {assert.fail('No second Model Ledger');},
    clientProgramInstalledManagedRunPrepareLedger(...args) {
      assert.deepEqual(args.slice(0, 6), [managed.value, preparedProgram, request, [sourceCapacity], [512n], [256n]]);
      ledgerCalls++; return {$tag: 1, _0: ledger};
    }};
  const run = installNodeContentRun({moon,
    core: {contentGenerationControl: control, publicationControl: {checkClientCompiledRunOwner() {},
      checkedClientSerializationGenerationLimits: () => ({maxRows: 1, maxBytes: 16}),
      bindCheckedClientSerializationCapture(p, g, c, a) {
        assert.equal(p, preparedProgram); assert.equal(g, plan.serializationGraph);
        assert.equal(c, acquiredContent.captured); assert.equal(a, acquiredContent); return {};
      }}}, preparedRunRequired: true, assertRunCurrent() {},
    retainPreparation(p, record) {assert.equal(p, preparedProgram); record.inputHolder = {};},
    prepareSerializationOutputDemand:(_p,_c,_s,generation,_reference,_contract,output,identitySlots)=>
      ({generationLimits:generation,outputLimits:output,identitySlots,workspace:{}}),
    prepareModelManagedRun(p, r, m) {assert.deepEqual([p, r, m], [preparedProgram, request, model]); return managed;},
    ownerPrincipal: 'principal', storeAuthorityCid: 'store', now: () => '2026-11-01T00:00:00.000Z', authorize: () => true});
  run.prepareModelRun({preparedProgram, plan, request, model});
  const capacity = {managedRun: managed.value, capacity: sourceCapacity, transferBytes: 512n, executionBytes: 256n};
  assert.equal(run.prepareAcquiredLedger({preparedProgram, plan, sourceCapacity: capacity}), ledger);
  const acquiredContent = {ledger, captured: {capture: {source: () => source,
    originalRowCapture() {assert.equal(this, acquiredContent.captured.capture); captures++; return rawCapture;}}}};
  const store = {storeAuthorityCid: 'store', status: () => ({closed: false}), confirmCommittedIndex: async () => undefined};
  await assert.rejects(run.generate({preparedProgram, plan, store, principalId: 'principal', acquiredContent,
    retainExecution: value => {execution = value;}}), cause => cause === primary);
  assert.equal(ledgerCalls, 1); assert.equal(captures, 1); assert.equal(starts, 1);
  assert.equal(await execution.cleanup(), false);
  cleanupReady = true; assert.equal(await execution.cleanup(), true);
  assert.equal(await execution.cleanup(), true); assert.equal(cleanups, 2);
  assert.equal(starts, 1); assert.equal(captures, 1);
});

test('Request acquired prefix facade forwards same opaque capture and retains only its original returned prefix', () => {
  const run = {}, program = {}, selected = {}, capture = {}, prefix = {};
  const primary = new Error('original typed acquired prefix failure');
  let refuse = false, starts = 0, workReads = 0;
  const moon = {
    clientProgramInstalledManagedAcquiredSerializationPrefixStart(actualRun, actualProgram, actualSelection, actualCapture) {
      assert.strictEqual(this, moon);
      assert.strictEqual(actualRun, run);
      assert.strictEqual(actualProgram, program);
      assert.strictEqual(actualSelection, selected);
      assert.strictEqual(actualCapture, capture);
      starts++;
      if (refuse) throw primary;
      return {$tag: 1, _0: prefix};
    },
    clientProgramSerializationPrefixWork(actual) {
      assert.strictEqual(actual, prefix);
      workReads++;
      return {$tag: 1, _0: 5n};
    },
  };
  const control = contentGenerationControl(moon, {});
  const start = () => control.startRequestAcquiredPrefix(run, program, selected, capture);
  assert.strictEqual(start(), prefix);
  assert.equal(control.prefixWork(prefix), 5n);
  assert.throws(() => control.prefixWork({...prefix}), /Foreign Content prefix/);
  assert.throws(() => contentGenerationControl(moon, {}).prefixWork(prefix), /Foreign Content prefix/);
  refuse = true;
  assert.throws(start, cause => cause === primary);
  assert.equal(starts, 2);
  assert.equal(workReads, 1);
});


test('Request acquired Model Ledger projection cannot resurrect retired Content aliases across its original callback', () => {
  const source = readFileSync(new URL('./installed-content-run.mjs', import.meta.url), 'utf8');
  let selected;
  const walk = node => {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'AssignmentExpression' && node.left?.object?.name === 'run' &&
        node.left?.property?.name === 'prepareAcquiredLedger') {assert(!selected); selected = node.right;}
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(walk); else if (value && typeof value === 'object') walk(value);
    }
  };
  walk(parse(source, {ecmaVersion: 'latest', sourceType: 'module'})); assert(selected);
  const preparedProgram = {}, plan = {compiled: {}}, ledger = {}, parent = {}, original = {
    prepared: preparedProgram, plan, request: {}, model: {}, managed: {value: parent, closed: false}};
  const preparedRuns = new WeakMap([[preparedProgram, original]]), acquiredLedgers = new WeakMap();
  let calls = 0;
  const ports = {publications: {checkClientCompiledRunOwner() {}}, preparedRunRequired: true, preparedRuns,
    acquiredLedgers, assertRunCurrent() {}, checked: value => value._0,
    registry: {}, values: {}, fragment: {}, ordered: {},
    moon: {clientProgramInstalledManagedRunPrepareLedger() {
      calls++;
      for (const key of Object.keys(original)) original[key] = undefined;
      original.retired = true;
      return {$tag: 1, _0: ledger};
    }}};
  const project = Function(...Object.keys(ports), 'return (' + source.slice(selected.start, selected.end) + ')')(...Object.values(ports));
  assert.throws(() => project({preparedProgram, plan, sourceCapacity: {managedRun: {}}}), /InstalledContentRunPreparationUnavailable/);
  assert.equal(calls, 0);
  assert.throws(() => project({preparedProgram, plan, sourceCapacity: {managedRun: parent,
    capacity: {}, transferBytes: 1n, executionBytes: 1n}}), /ForeignInstalledContentRun/);
  assert.equal(original.retired, true); assert.equal(original.acquiredLedger, undefined);
  assert.equal(acquiredLedgers.has(ledger), false); assert.equal(calls, 1);
});

test('installed Local and HTTP Content caller always forwards its selected preparation owner',()=>{
  const source=readFileSync(new URL('./embedded-local.mjs',import.meta.url),'utf8');
  let selected, install;
  const walk=node=>{if(!node||typeof node!=='object')return;
    if(node.type==='VariableDeclarator'&&node.id?.name==='runContent'){
      assert.equal(selected,undefined);selected=node.init;
    }
    if(node.type==='FunctionDeclaration'&&node.id?.name==='installContentRunner'){
      assert.equal(install,undefined);install=node;
    }
    for(const value of Object.values(node)){
      if(Array.isArray(value))value.forEach(walk);else if(value&&typeof value==='object')walk(value);
    }};
  walk(parse(source,{ecmaVersion:'latest',sourceType:'module'}));assert(selected);assert(install);
  const calls=[],moon={},core={},originals=[{},{},{},{},{},{}];let options,constructed=0;
  const preparation=Object.fromEntries(['assertContentRunCurrent','retainManagedContentPreparation',
    'prepareManagedModelRun','prepareManagedSerializationRun','prepareManagedSerializationOutputDemand'].map(name=>[name,function(...args){
      assert.strictEqual(this,preparation);calls.push([name,...args]);return name;
    }]));
  const sourceProfile={prepareManagedContentRun(...args){assert.strictEqual(this,sourceProfile);
    calls.push(['keyed',...args]);return 'keyed';},managedContentLedger(...args){
    assert.strictEqual(this,sourceProfile);calls.push(['ledger',...args]);return 'ledger';}};
  const sentinel={},ports={moon,runtimeCore:value=>{assert.strictEqual(value,moon);return core;},
    registry:{},values:{},fragment:{},ordered:{},namespaceId:'component',authorityScopeCid:'component',
    storeAuthorityCid:'component',principalId:'component',now:()=>{},hostConnection:()=>true,
    preparation,sourceProfile,authorization:undefined,
    clientOperationError:code=>Object.assign(new Error(code),{code}),
    installNodeContentRun(value){constructed++;options=value;return sentinel;}};
  const construct=Function(...Object.keys(ports),
    source.slice(install.start,install.end)+'\nreturn ('+source.slice(selected.start,selected.end)+');');
  assert.strictEqual(construct(...Object.values(ports)),sentinel);assert.equal(constructed,1);
  assert.equal(options.preparedRunRequired,true);assert.equal(options.assertRunCurrent(),'assertContentRunCurrent');
  assert.equal(options.retainPreparation(...originals.slice(0,2)),'retainManagedContentPreparation');
  assert.equal(options.prepareModelManagedRun(...originals.slice(0,3)),'prepareManagedModelRun');
  assert.equal(options.prepareSerializationManagedRun(...originals),'prepareManagedSerializationRun');
  assert.equal(options.prepareKeyedManagedRun(...originals.slice(0,5)),'keyed');
  assert.equal(options.borrowKeyedManagedLedger(...originals),'ledger');
  assert.deepEqual(calls,[['assertContentRunCurrent'],['retainManagedContentPreparation',moon,...originals.slice(0,2)],
    ['prepareManagedModelRun',moon,...originals.slice(0,3)],['prepareManagedSerializationRun',moon,...originals],
    ['keyed',originals[0],originals[1],originals[3],originals[2],originals[4]],['ledger',...originals]]);
  assert.throws(()=>construct(...Object.entries(ports).map(([key,value])=>key==='preparation'?undefined:value)),TypeError);
  assert.equal(constructed,1,'an absent owner must not install the legacy Content route');
});


// These are the actual installed caller and explicit original/Core ports.
// The selected 32-byte writer is the same bound used by execution, not a new
// resource allowance or an assertion of normal physical admission.
function modelContentWorkspaceFixture({closeInBounds = false, workspaceFailure} = {}) {
  const prepared = {}, request = {}, compiled = {}, definition = {}, graph = {}, serializationGraph = {};
  const plan = {kind: 'infer', compiled, runDefinition: definition, inferGraph: graph, serializationGraph};
  const model = {compiled, runDefinition: definition, graph, serializationGraph};
  const selectedGeneration = Object.freeze({maxRows: 1, maxBytes: 32, jsonLeafFields: 1});
  const workspaces = []; let retained, boundsReads = 0, hostCalls = 0;
  const control = {
    workspaceCapacity(options) {
      if (options.generation.maxBytes === 32 && workspaceFailure !== undefined) throw workspaceFailure;
      const workspace = Object.freeze({generation: options.generation, output: options.output,
        identitySlots: options.identitySlots});
      workspaces.push(workspace); return workspace;
    },
    requestPrefixCapacity() { return Object.freeze({retainedBytes: 1n, executionBytes: 1n}); },
  };
  const core = {contentGenerationControl: control, publicationControl: {
    checkClientCompiledRunOwner(c, p) { assert.equal(c, compiled); assert.equal(p, prepared); },
  }};
  const run = installNodeContentRun({moon: {clientProgramAcquisitionCount: () => 1}, core,
    registry: 'registry', values: 'values', fragment: 'fragment', ordered: 'ordered',
    namespaceId: 'namespace', authorityScopeCid: 'authority', storeAuthorityCid: 'store',
    ownerPrincipal: 'owner', now: () => '2026-11-02T00:00:00.000Z', authorize: () => true,
    preparedRunRequired: true, assertRunCurrent() {},
    retainPreparation(p, original) { assert.equal(p, prepared); original.inputHolder = {}; retained = original; },
    prepareSerializationOutputDemand(p, c, g, generation, _reference, _contract, output) {
      assert.equal(p, prepared); assert.equal(c, compiled); assert.equal(g, serializationGraph); boundsReads++;
      if (closeInBounds) {retained.retired = true; return {};}
      // Independent explicit result of the typed demand port; arithmetic is
      // exercised by the real Common Request component, not duplicated here.
      const generationLimits = Object.freeze({...generation, maxRows: 1, maxBytes: 32});
      const outputLimits = Object.freeze({...output,maxRows:1,maxColumns:1,maxWireNodes:3,
        maxLogicalWireNodes:6,maxValueNodes:4});
      const workspace = control.workspaceCapacity({generation:generationLimits,output:outputLimits,identitySlots:152});
      return {generationLimits,outputLimits,identitySlots:152,workspace};
    },
    prepareModelManagedRun(p, r, actual) {
      assert.equal(p, prepared); assert.equal(r, request); assert.equal(actual, model); hostCalls++;
      assert.equal(actual.contentPreparation, retained);
      if (!closeInBounds && workspaceFailure === undefined) {
        // Observe the pre-existing workspace before any assertion about the
        // new retained selector field: baseline must fail on the real 10MB
        // versus 32B constructor input, not an absent test-only property.
        assert.equal(retained.workspace.generation.maxBytes, selectedGeneration.maxBytes);
        assert.equal(retained.workspace.generation.maxRows, selectedGeneration.maxRows);
        assert.equal(retained.workspace.generation, retained.generationLimits);
      }
      return {value: {}, serialization: {}};
    },
  });
  return {prepare: () => run.prepareModelRun({preparedProgram: prepared, plan, request, model}),
    counts: () => ({boundsReads, hostCalls, workspaces: workspaces.length}),
    retained: () => retained};
}

test('Model Content workspace retains the original selected generation bounds before Host construction', () => {
  const f = modelContentWorkspaceFixture(); f.prepare(); f.prepare();
  assert.deepEqual(f.counts(), {boundsReads: 1, hostCalls: 1, workspaces: 2});
  assert.equal(f.retained().generationLimits.maxBytes, 32);
  assert.equal(f.retained().generationLimits.maxRows, 1);
  assert.equal(f.retained().workspace.output, f.retained().outputLimits);
  assert.equal(f.retained().outputLimits.maxRows, 1);
  assert.equal(f.retained().outputLimits.maxColumns, 1);
  assert.equal(f.retained().outputLimits.maxWireNodes, 3);
  assert.equal(f.retained().outputLimits.maxLogicalWireNodes, 6);
  assert.equal(f.retained().outputLimits.maxValueNodes, 4);
  assert.equal(f.retained().identitySlots, 152);
  assert.equal(f.retained().workspace.identitySlots, 152);
});

test('Model Content workspace refuses a retired original after bounds selection before any Host child', () => {
  const f = modelContentWorkspaceFixture({closeInBounds: true});
  assert.throws(f.prepare, {message: 'ForeignInstalledContentRun'});
  assert.deepEqual(f.counts(), {boundsReads: 1, hostCalls: 0, workspaces: 1});
});

test('Model Content workspace keeps the same constructor failure without selection or Host retry', () => {
  const primary = new Error('original selected workspace refused');
  const f = modelContentWorkspaceFixture({workspaceFailure: primary});
  assert.throws(f.prepare, cause => cause === primary);
  assert.throws(f.prepare, cause => cause === primary);
  assert.deepEqual(f.counts(), {boundsReads: 1, hostCalls: 0, workspaces: 1});
  assert.equal(f.retained().failure, primary);
});


test('Content generation projection keeps the original compiled schema and refuses foreign or invalid shape DATA', () => {
  const compiled = {}, rawCompiled = {}, graph = {};
  let count = 3, reads = 0;
  const moon = {
    clientProgramCompiledRunSerializationGraph(actual) {
      assert.strictEqual(actual, rawCompiled);
      return graph;
    },
    clientProgramSerializationPlanGraphCoordinates(actual) {
      assert.strictEqual(actual, graph);
      return {_0: 0, _1: 3};
    },
    clientProgramSerializationPlanGraphWire(actual) {
      assert.strictEqual(actual, graph);
      return JSON.stringify({nodes: [{kind: 'content_barrier', node_id: 'task_0_serialize_3',
        barrier: {serialization: {bounds: {max_rows: 1, max_bytes: 32}}}}]});
    },
    clientProgramSerializationJsonLeafFieldCount(actual) {
      assert.strictEqual(actual, graph);
      reads++;
      return count;
    },
  };
  const control = createContentPublicationControls(moon, {
    compiledContent(actual) {
      assert.strictEqual(actual, compiled);
      return rawCompiled;
    },
    serializationPlanTokens: new WeakMap(),
  });
  const selection = control.compiledSerializationGraph(compiled);
  const project = original => control.checkedClientSerializationGenerationLimits(compiled, original);
  assert.deepEqual(project(selection), {maxRows: 1, maxBytes: 32, jsonLeafFields: 3});
  count = -1;
  assert.deepEqual(project(selection), {maxRows: 1, maxBytes: 32, jsonLeafFields: undefined});
  assert.throws(() => project({...selection}), /Foreign Content compilation graph/);
  assert.equal(reads, 2);
  count = -2;
  assert.throws(() => project(selection), /Content compilation input shape unavailable/);
});


test('Content fixture selects the same one-page wire extents before its installed reader constructor', async () => {
  const names = ['maxResponseBytes', 'maxTotalResponseBytes', 'maxNodes', 'maxDepth', 'maxRows',
    'maxTotalRows', 'maxPages', 'pageSize', 'maxCursorBytes', 'maxIdentityBytes', 'maxTargetBytes',
    'maxValueNodes', 'maxValueTextBytes', 'maxRowsWireBytes', 'maxRowsWireNodes', 'maxRowsWireDepth'];
  const declared = {catalog_cid: 'original declaration', views: [{fields: ['destination', 'content', 'name']}]};
  const command={destination:'original destination',content:'original content'};
  declared.command_bodies=[canonical(command)];
  const fixture={declarationViewsWire:'original declaration wire',declared,command,
    commandCatalogCid:declared.catalog_cid,commandContracts:{}};
  // Exact existing profile fields with a smaller control for the same min law.
  // These are DATA limits, not a Resource admission or an installed runtime.
  for (const nodeCeiling of [100000, 1024]) {
    const policy = Object.freeze(Object.fromEntries([...names, 'maxSecretBytes'].map((name, index) =>
      [name, [1000000, 100000000, nodeCeiling, 64, 100, 100, 100, 100,
        4000000, 1000000, 9180448, 10000, 1000000, 10000000, 100000, 100, 65536][index]])));
    const installation = {}, services = {}, moon = {}, origin = 'https://127.0.0.1:12345';
    let declarations = 0, profiles = 0, constructors = 0;
    const sourceInitialization = {prepareAuthoredCommands(wire, authored) {
      assert.equal(wire,fixture.declarationViewsWire);
      assert.equal(authored.operation,'files.write');
      assert.strictEqual(authored.contracts,fixture.commandContracts);
      assert.deepEqual(authored.commands,[{resource:'transfers',body:canonical(command)}]);
      assert.ok(Object.isFrozen(authored));assert.ok(Object.isFrozen(authored.commands));
      declarations++;
      return {declaration: {}, declared, environment: {wire: 'original environment'}};
    }};
    const reached = new Error('original installed reader constructor boundary');
    const load = method('./fixtures/managed-content-source.fixture.mjs', 'load', {
      assert, canonical, fixture, origin, installedJsonSourceReaderLimitNames: names,
      captureInstalledSourceServices(value) {
        assert.equal(value, services);
        return (name, args) => {
          assert.equal(args.installation, installation);
          assert.equal(args.sourceInitialization, sourceInitialization);
          if (name === 'sourceReaderImplementationProfile') {
            profiles++; assert.equal(args.metadataResponses, 0); assert.equal(args.originUnits, origin.length);
            return policy;
          }
          assert.equal(name, 'sourceReaderImplementation'); constructors++;
          const expected = {...policy, maxPages: 1, maxResponseBytes: 8192,
            maxTotalResponseBytes: 8192, maxRows: 1, maxTotalRows: 1,
            maxNodes: Math.min(nodeCeiling, 8192), maxRowsWireBytes: 8192, maxRowsWireNodes: 8192};
          assert.deepEqual(args.limits, expected);
          assert.equal(args.columnCount, 3);
          assert.ok(Object.isFrozen(args.limits));
          throw reached; // Before target, Site, reader, Source or physical use.
        };
      },
    }, {methodOnly: true});
    await assert.rejects(load(undefined, {moon, installation, sourceInitialization, installationServices: services}, {}),
      cause => cause === reached);
    assert.deepEqual([declarations, profiles, constructors], [1, 1, 1]);
  }
});
