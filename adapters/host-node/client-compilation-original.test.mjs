import test from 'node:test';
import assert from 'node:assert/strict';
import {createQueryTimeControls} from '../host-common/runtime-query-time-control.mjs';
import {acquiredTaskRunAdmission, sourceFreePlanOriginal} from './local-values-plan.mjs';

test('staged Task plan passes the same artifact through the existing admission function',()=>{
 const preparedProgram={},compilationOriginal={},compiled={admission:{},compiledPlan:{}};
 const definition={},original={};
 let calls=0;
 const control={installedLocalExecutionContextCid(scope){assert.equal(scope,'scope');return 'context-cid';},
 prepareCheckedClientCompiledRun(prepared,kind,policy,graph,compilation){
  assert.equal(policy.executionContextCid,'context-cid');
  calls++;assert.equal(prepared,preparedProgram);assert.equal(kind,'tasks');assert.equal(graph,undefined);assert.equal(compilation,compilationOriginal);return compiled;
 },defineCheckedClientCompiledRun(actual){assert.equal(actual,compiled);return definition;},
 captureOriginalClientRunPlan(actual,prepared,run){
  assert.strictEqual(actual,compiled);assert.strictEqual(prepared,preparedProgram);assert.strictEqual(run,definition);return original;
 }};
 const value=acquiredTaskRunAdmission({control,preparedProgram,compilationOriginal,authorityScopeCid:'scope',
  now:()=> '2026-10-29T00:00:00.000Z'});
 assert.equal(value.compiled,compiled);assert.equal(calls,1);
 assert.strictEqual(sourceFreePlanOriginal(value),original);
});

test('timed original projection forwards the Core Option without a JavaScript tuple constructor',()=>{
 const q={},prepared={},opaque=new Proxy({}, {get(){assert.fail('opaque Option inspected');}});
 const moon={clientProgramQueryTimeInvocationOriginal:function(...args){assert.equal(this,moon);assert.deepEqual(args,[q,prepared]);return opaque;}};
 const {clientQueryTimeInvocationOriginal: project} = createQueryTimeControls(moon, {
  compiledRunTokens: new WeakMap(), token() {assert.fail('unexpected token lookup');},
  currentControl() {assert.fail('unexpected owner check');},
 });
 assert.equal(project(q,prepared),opaque);moon.clientProgramQueryTimeInvocationOriginal=undefined;assert.throws(()=>project(q,prepared),/unavailable/);
});

test('timed original adopted getter checks all first tokens and refuses retired or foreign projections',()=>{
 const run={},prepared={},request={},q={},context={},compiled={},compiledToken={},definition={},definitionToken={},compiledRunTokens=new WeakMap([[compiled,compiledToken]]);
 const expected={preparedProgram:prepared,requestIdentity:request,queryTimePreparation:q,queryTime:context,compiled,runDefinition:definition};
 let output={_0:q,_1:request,_2:compiledToken,_3:definitionToken},checks=0;
 const moon={clientProgramInstalledManagedRunInvocationOriginal:function(r,p){assert.equal(this,moon);assert.equal(r,run);assert.equal(p,prepared);return output;},clientProgramQueryTimeContext:actual=>{assert.equal(actual,q);return context;}};
 const control={checkClientCompiledRunOwner(c,p){assert.equal(c,compiled);assert.equal(p,prepared);checks++;}};
 const {checkedClientManagedQueryInvocationOriginal: get} = createQueryTimeControls(moon, {
  compiledRunTokens, token(d) {assert.equal(d,definition);return definitionToken;},
  currentControl: () => control,
 });
 assert.equal(get(run,prepared,expected),expected);assert.equal(checks,1);
 const valid=output;
 for(let i=0;i<4;i++){output={...valid,['_'+i]:{}};assert.throws(()=>get(run,prepared,expected),/Foreign Client original/);}
 for(const value of [undefined,{$tag:0},{$tag:1,_0:valid}]){output=value;assert.throws(()=>get(run,prepared,expected),/Foreign Client original/);}
 output=valid;assert.throws(()=>get(run,prepared,{...expected,queryTime:{}}),/Foreign Client original/);assert.equal(checks,1);
});

// Import the whole product module. The extracted tests above intentionally
// isolate methods and cannot establish their module-level lexical bindings.
const {runtimeCore: actualRuntimeCore} = await import('../host-common/runtime-core.mjs');

test('actual timed invocation module resolves its canonical projection with registered original compilation',()=>{
 const prepared={},request={},run={},compiledToken={},definitionToken={},artifact={},q={},context={};
 const projectedRead=Error('original projection read boundary'),primary=Error('original getter failure');
 let mode='read',reads=0,issuers=0,definitions=0,projections=0;
 // Existing pinned Result ports only. No opaque Option or tuple layout is
 // manufactured here: the read probe refuses on any property access.
 const ok=value=>({$tag:1,_0:value});
 const readProbe=new Proxy(Object.create(null),{get(){reads++;throw projectedRead;}});
 const moon={
  strategyRemoteManagedOutputEvidenceKind:()=> 'unused-component-remote-kind',
  clientProgramIssueOriginalValuesCompiledRun(p,a){assert.equal(p,prepared);assert.equal(a,artifact);issuers++;return ok(compiledToken);},
  clientProgramCompiledRunTemplate:()=>({}),clientProgramCompiledRunPlan:()=>({}),
  clientProgramCompiledRunPrepared:()=>({}),clientProgramCompiledRunAuthorization:()=>({}),clientProgramCompiledRunAdmission:()=>({}),
  strategyRunEvidenceName:()=> 'component-evidence',strategyRunEvidenceIdentity:()=> 'component-identity',strategyRunEvidenceJson:()=> '{}',
  strategyPublicationContractName:()=> 'run_definition',strategyPublicationContractIdentityField:()=> 'run_id',
  strategyPublicationContractIdentity:()=> 'component-run',strategyPublicationContractJson:()=> '{}',
  clientProgramIssueCompiledRunDefinition(value){assert.equal(value,compiledToken);definitions++;return ok(definitionToken);},
  clientProgramInstalledManagedRunInvocationOriginal(r,p){assert.equal(r,run);assert.equal(p,prepared);projections++;if(mode==='failure')throw primary;return mode==='none'?undefined:readProbe;},
  clientProgramQueryTimeContext:()=>context,
  clientProgramCompiledRunMatches(value,p){assert.equal(value,compiledToken);return p===prepared;},
 };
 const control=actualRuntimeCore(moon).publicationControl;
 const compiled=control.prepareCheckedClientCompiledRun(prepared,'values',{},undefined,artifact);
 const runDefinition=control.defineCheckedClientCompiledRun(compiled,{});
 const original={preparedProgram:prepared,requestIdentity:request,queryTimePreparation:q,queryTime:context,compiled,runDefinition};
 assert.throws(()=>control.checkedClientManagedQueryInvocationOriginal(run,prepared,original),e=>e===projectedRead);
 assert.equal(reads,1);assert.equal(issuers,1);assert.equal(definitions,1);
 // Retired/missing and copied originals refuse through the same real module;
 // no injected helper, recompilation or inferred valid new Common ABI.
 mode='none';assert.throws(()=>control.checkedClientManagedQueryInvocationOriginal(run,prepared,original),/Foreign Client original/);
 mode='read';assert.throws(()=>control.checkedClientManagedQueryInvocationOriginal(run,prepared,{...original,compiled:{...compiled}}),/Foreign Client original/);
 assert.equal(reads,1);
 mode='failure';assert.throws(()=>control.checkedClientManagedQueryInvocationOriginal(run,prepared,original),e=>e===primary);
 assert.equal(projections,4);assert.equal(issuers,1);assert.equal(definitions,1);
});

test('actual Model admission uses the Request raw TaskCompilation without a compiler or sum conversion', async () => {
 const {runtimeCore}=await import('../host-common/runtime-core.mjs');
 const prepared={},graph={},artifact={},compiledToken={},calls=[];
 const ok=value=>({$tag:1,_0:value});
 const moon={strategyRemoteManagedOutputEvidenceKind:()=> 'fixture',
  clientProgramCompileLocalInfer(){assert.fail('Request Model must not compile again');},
  clientProgramCompileLocalInfers(){assert.fail('Request Model must not compile again');},
  clientProgramIssueOriginalTaskCompiledRun(){assert.fail('A raw Model artifact is not a Values/Tasks sum');},
  clientProgramIssueTaskCompiledRun(p,a,...policy){
   calls.push([p,a,...policy]);
   return p===prepared&&a===artifact?ok(compiledToken):{$tag:0,_0:'ForeignModelCompilation'};
  },
  clientProgramBindCompiledInferResultPolicy(value,cid,wire){assert.equal(value,compiledToken);assert.equal(cid,'policy');assert.equal(wire,'{}');return ok(value);},
  strategyRunEvidenceName:()=> 'component',strategyRunEvidenceIdentity:()=> 'identity',strategyRunEvidenceJson:()=> '{}',
  strategyPublicationContractName:()=> 'compiled_plan',strategyPublicationContractIdentityField:()=> 'compiled_plan_cid',
  strategyPublicationContractIdentity:()=> 'plan',strategyPublicationContractJson:()=> '{}',
 };
 for(const name of ['Template','Plan','Prepared','Authorization','Admission'])moon['clientProgramCompiledRun'+name]=()=>({});
 const control=runtimeCore(moon).publicationControl;
 const policy={executionContextCid:'context',hostPolicyCid:'host',expiresAt:'expiry',resultDataPolicy:{kind:'data_policy',cid:'policy',wire:'{}'}};
 const result=control.prepareCheckedClientCompiledRun(prepared,'infer',policy,[graph],artifact);
 assert.equal(result.kind,'infer');
 assert.deepEqual(calls,[[prepared,artifact,'context','host','expiry']]);
 assert.throws(()=>control.prepareCheckedClientCompiledRun(prepared,'infer',policy,[graph],{}),{code:'RunHostAdmissionRejected'});
 assert.throws(()=>control.prepareCheckedClientCompiledRun({},'infer',policy,[graph],artifact),{code:'RunHostAdmissionRejected'});
 assert.throws(()=>control.prepareCheckedClientCompiledRun(prepared,'infer',policy,undefined,artifact),/requires its checked graph/);
 assert.equal(calls.length,3);
});

test('actual Model Plan bindings retain module, Request, selected bounds and registered Run originals', async () => {
 const {runtimeCore}=await import('../host-common/runtime-core.mjs');
 const opaque=label=>new Proxy({}, {get(){assert.fail(label+' must remain opaque');}});
 const prepared={},artifact={},compiledToken={},definitionToken={},occurrence={};
 const graph=opaque('original Graph'),selected=opaque('original selected Limits'),request=opaque('original Request');
 const sourceFree=opaque('original source-free module'),captured=opaque('original capture Plan');
 const parent={},input={},freePlan={},capturePlan={},calls=[];let refusal;
 const ok=value=>({$tag:1,_0:value});
 const moon={strategyRemoteManagedOutputEvidenceKind:()=> 'fixture',
  clientProgramIssueTaskCompiledRun(p,a){assert.equal(p,prepared);assert.equal(a,artifact);return ok(compiledToken);},
  clientProgramBindCompiledInferResultPolicy:value=>ok(value),
  clientProgramIssueCompiledRunDefinition(value){assert.equal(value,compiledToken);return ok(definitionToken);},
  strategyRunEvidenceName:()=> 'evidence',strategyRunEvidenceIdentity:()=> 'identity',strategyRunEvidenceJson:()=> '{}',
  strategyPublicationContractName:()=> 'run_definition',strategyPublicationContractIdentityField:()=> 'run_id',
  strategyPublicationContractIdentity:()=> 'definition',strategyPublicationContractJson:()=> '{}',
  clientProgramPrepareRequestModelSourceFreePlan(...args){
   assert.equal(this,moon);assert.deepEqual(args,[parent,input,sourceFree,request,compiledToken,definitionToken,occurrence,graph,selected]);
   calls.push('source-free');return refusal===undefined?ok(freePlan):{$tag:0,_0:refusal};
  },
  clientProgramInstalledMockModelCapturePlanBind(...args){
   assert.equal(this,moon);assert.deepEqual(args,[captured,compiledToken,definitionToken,occurrence,graph,selected]);
   calls.push('captured');return refusal===undefined?ok(capturePlan):{$tag:0,_0:refusal};
  },
  clientProgramInstalledMockModelManagedRunBegin(){assert.fail('A Plan binding cannot issue a legacy Run');},
  clientProgramCompileLocalInfers(){assert.fail('A Plan binding cannot compile again');},
 };
 for(const name of ['Template','Plan','Prepared','Authorization','Admission'])moon['clientProgramCompiledRun'+name]=()=>({});
 const control=runtimeCore(moon).publicationControl;
 const compiled=control.prepareCheckedClientCompiledRun(prepared,'infer',{
  resultDataPolicy:{kind:'data_policy',cid:'policy',wire:'{}'}},[graph],artifact);
 const definition=control.defineCheckedClientCompiledRun(compiled,{});
 assert.equal(control.prepareCheckedClientRequestModelSourceFreePlan(parent,input,sourceFree,request,compiled,definition,occurrence,graph,selected),freePlan);
 assert.equal(control.bindCheckedClientMockModelCapturePlan(captured,compiled,definition,occurrence,graph,selected),capturePlan);
 assert.deepEqual(calls,['source-free','captured']);
 for(const original of [{...compiled},Object.freeze({kind:'infer'}),{}]) {
  assert.throws(()=>control.prepareCheckedClientRequestModelSourceFreePlan(parent,input,sourceFree,request,original,definition,occurrence,graph,selected),/Foreign Client compiled Infer preparation/);
  assert.throws(()=>control.bindCheckedClientMockModelCapturePlan(captured,original,definition,occurrence,graph,selected),/Foreign Client compiled Infer preparation/);
 }
 assert.throws(()=>control.prepareCheckedClientRequestModelSourceFreePlan(parent,input,sourceFree,request,compiled,{...definition},occurrence,graph,selected),/Foreign publication contract/);
 assert.deepEqual(calls,['source-free','captured']);
 refusal={original:'typed Model Plan refusal'};
 assert.throws(()=>control.bindCheckedClientMockModelCapturePlan(captured,compiled,definition,occurrence,graph,selected),error=>error.cause===refusal);
 assert.deepEqual(calls,['source-free','captured','captured']);
});

test('actual Request Model prefix binding unwraps only registered compiler and Definition while retaining original QueryTime', async () => {
  const {runtimeCore} = await import('../host-common/runtime-core.mjs');
  const opaque = label => new Proxy({}, {get() {assert.fail(label + ' must remain opaque');}});
  const prepared = {}, artifact = {}, token = {}, definitionToken = {}, graph = {}, selected = {};
  const parent = opaque('Request parent'), input = opaque('Request input'), request = opaque('Request identity');
  const workspace = opaque('original workspace'), queryTime = opaque('original QueryTime');
  const limits = Object.freeze({maxRows: 1, maxWork: 2, maxEntries: 3, maxValueBytes: 4,
    maxValueNodes: 5, maxValueDepth: 6, maxFrames: 7});
  let calls = 0, primary;
  const ok = value => ({$tag: 1, _0: value});
  const moon = {strategyRemoteManagedOutputEvidenceKind: () => 'fixture',
    clientProgramIssueTaskCompiledRun(p, value) {assert.equal(p, prepared); assert.equal(value, artifact); return ok(token);},
    clientProgramBindCompiledInferResultPolicy: value => ok(value),
    clientProgramIssueCompiledRunDefinition: value => {assert.equal(value, token); return ok(definitionToken);},
    strategyRunEvidenceName: () => 'evidence', strategyRunEvidenceIdentity: () => 'identity', strategyRunEvidenceJson: () => '{}',
    strategyPublicationContractName: () => 'run_definition', strategyPublicationContractIdentityField: () => 'run_id',
    strategyPublicationContractIdentity: () => 'definition', strategyPublicationContractJson: () => '{}',
    clientProgramPrepareRequestModelSerializationPlan(...args) {
      assert.equal(this, moon);
      assert.deepEqual(args, [parent, input, request, token, definitionToken, 1, 2, 3, 4, 5, 6, 7, workspace, queryTime]);
      calls++;
      if (primary) return {$tag: 0, _0: primary};
      return ok(selected);
    },
    clientProgramPrepareRequestSerializationPlan() {assert.fail('Model cannot select terminal Content constructor');},
  };
  for (const name of ['Template', 'Plan', 'Prepared', 'Authorization', 'Admission']) moon['clientProgramCompiledRun' + name] = () => ({});
  const control = runtimeCore(moon).publicationControl;
  const compiled = control.prepareCheckedClientCompiledRun(prepared, 'infer', {
    resultDataPolicy: {kind: 'data_policy', cid: 'policy', wire: '{}'}}, [graph], artifact);
  const definition = control.defineCheckedClientCompiledRun(compiled, {});
  const invoke = (c = compiled, d = definition) => control.prepareCheckedClientRequestModelSerializationPlan(
    parent, input, request, c, d, limits, workspace, queryTime);
  assert.equal(invoke(), selected);
  assert.throws(() => invoke({...compiled}), /Foreign Client compiled Infer preparation/);
  assert.throws(() => invoke(compiled, {...definition}), /Foreign publication contract/);
  assert.equal(calls, 1);
  primary = {original: 'prefix constructor'};
  assert.throws(invoke, cause => cause.cause === primary);
  assert.equal(calls, 2);
});

test('actual Request Node Model Plan binding forwards original layout and physical demand without replacing opaque bounds', async () => {
  const {runtimeCore} = await import('../host-common/runtime-core.mjs');
  const opaque = label => new Proxy({}, {get() {assert.fail(label + ' must remain opaque');}});
  const prepared = {}, artifact = {}, native = {}, definitionToken = {}, graph = opaque('Graph'), occurrence = {};
  const parent = opaque('parent'), input = opaque('input'), request = opaque('request'), module = opaque('module'), bounds = opaque('bounds');
  const layout = opaque('layout'), profile = opaque('response profile'), probability = opaque('probability'), selected = {};
  const original = Object.freeze({nodeInstallation: Object.freeze({layout, installation: profile,
    runtimeArtifactCid: 'runtime-original', layoutArtifactCid: 'layout-original', probability}),
    modelRetainedBytes: 123n, modelExecutionBytes: 456n,
    // Explicit stored fixture DATA for the existing constructor's complete suffix.
    // These values assert forwarding, not actual physical admission or backing.
    bootstrap: Object.freeze({maxReservations: 7, maxHoldings: 8, maxDelegations: 9,
      bootstrapRetainedBytes: 23n, bootstrapExecutionBytes: 31n})});
  let calls = 0, primary;
  const ok = value => ({$tag: 1, _0: value});
  const moon = {strategyRemoteManagedOutputEvidenceKind: () => 'fixture',
    clientProgramIssueTaskCompiledRun(p, value) {assert.equal(p, prepared); assert.equal(value, artifact); return ok(native);},
    clientProgramBindCompiledInferResultPolicy: value => ok(value),
    clientProgramIssueCompiledRunDefinition: value => {assert.equal(value, native); return ok(definitionToken);},
    strategyRunEvidenceName: () => 'evidence', strategyRunEvidenceIdentity: () => 'identity', strategyRunEvidenceJson: () => '{}',
    strategyPublicationContractName: () => 'run_definition', strategyPublicationContractIdentityField: () => 'run_id',
    strategyPublicationContractIdentity: () => 'definition', strategyPublicationContractJson: () => '{}',
    clientProgramPrepareRequestNodeModelSourceFreePlan(...args) {
      assert.equal(this, moon);
      assert.deepEqual(args, [parent, input, module, request, native, definitionToken, occurrence, graph, bounds,
        layout, profile, 'runtime-original', 'layout-original', probability, 123n, 456n, 7, 8, 9, 23n, 31n]);
      calls++; return primary === undefined ? ok(selected) : {$tag: 0, _0: primary};
    },
    clientProgramPrepareRequestModelSourceFreePlan() {assert.fail('No physical Node fallback to generic Model Plan');},
  };
  for (const name of ['Template', 'Plan', 'Prepared', 'Authorization', 'Admission']) moon['clientProgramCompiledRun' + name] = () => ({});
  const control = runtimeCore(moon).publicationControl;
  const compiled = control.prepareCheckedClientCompiledRun(prepared, 'infer', {
    resultDataPolicy: {kind: 'data_policy', cid: 'policy', wire: '{}'}}, [graph], artifact);
  const definition = control.defineCheckedClientCompiledRun(compiled, {});
  const invoke = (c = compiled, d = definition) => control.prepareCheckedClientRequestNodeModelSourceFreePlan(
    parent, input, module, request, c, d, occurrence, graph, bounds, original);
  assert.equal(invoke(), selected);
  assert.throws(() => invoke({...compiled}), /Foreign Client compiled Infer preparation/);
  assert.throws(() => invoke(compiled, {...definition}), /Foreign publication contract/); assert.equal(calls, 1);
  primary = {original: 'typed layout refusal'}; assert.throws(invoke, cause => cause.cause === primary); assert.equal(calls, 2);
  delete moon.clientProgramPrepareRequestNodeModelSourceFreePlan;
  assert.throws(invoke, /Installed Node Model Plan unavailable/); assert.equal(calls, 2);
});

test('actual grouped Node Model Plan borrows the corresponding physical original for each checked Graph', async () => {
  const {runtimeCore} = await import('../host-common/runtime-core.mjs');
  const parent = {}, input = {}, prepared = {}, module = {}, request = {};
  const artifact = {}, native = {}, definitionToken = {}, plan = {};
  const graphs = Object.freeze([{}, {}]), occurrences = Object.freeze([{}, {}]), bounds = Object.freeze([{}, {}]);
  const installations = graphs.map((_, index) => Object.freeze({
    nodeInstallation: Object.freeze({layout: {}, installation: {}, probability: {},
      runtimeArtifactCid: 'runtime-' + index, layoutArtifactCid: 'layout-' + index}),
    modelRetainedBytes: 123n + BigInt(index), modelExecutionBytes: 456n,
    bootstrap: Object.freeze({maxReservations: 7, maxHoldings: 8, maxDelegations: 9,
      bootstrapRetainedBytes: 23n, bootstrapExecutionBytes: 31n}),
  }));
  const quantities = [{tokens: 19n, costUnits: 2n, durationMs: 131n},
    {tokens: 23n, costUnits: 3n, durationMs: 159n}];
  const calls = [], ok = value => ({$tag: 1, _0: value});
  let rejectSecond;
  const moon = {strategyRemoteManagedOutputEvidenceKind: () => 'fixture',
    clientProgramIssueTaskCompiledRun(p, value) {assert.equal(p, prepared); assert.equal(value, artifact); return ok(native);},
    clientProgramBindCompiledInferResultPolicy: value => ok(value),
    clientProgramIssueCompiledRunDefinition: value => {assert.equal(value, native); return ok(definitionToken);},
    strategyRunEvidenceName: () => 'evidence', strategyRunEvidenceIdentity: () => 'identity', strategyRunEvidenceJson: () => '{}',
    strategyPublicationContractName: () => 'run_definition', strategyPublicationContractIdentityField: () => 'run_id',
    strategyPublicationContractIdentity: () => 'definition', strategyPublicationContractJson: () => '{}',
    clientProgramPrepareRequestNodeModelsSourceFreePlan(...args) {
      assert.equal(this, moon);
      assert.deepEqual(args.slice(0, 9), [parent, input, module, request, native, definitionToken, occurrences, graphs, bounds]);
      const project = args[9];
      for (const [index, original] of installations.entries()) {
        const {nodeInstallation: node} = original;
        const result = project(index, (...fields) => {
          assert.deepEqual(fields, [node.layout, node.installation, node.runtimeArtifactCid, node.layoutArtifactCid,
            node.probability, original.modelRetainedBytes, 456n, 7, 8, 9, 23n, 31n,
            quantities[index].tokens, quantities[index].costUnits, quantities[index].durationMs]);
          calls.push('check' + index);
          return index === 1 && rejectSecond !== undefined ? {$tag: 0, _0: rejectSecond} : ok({});
        });
        if (result.$tag === 0) return result;
      }
      return ok(plan);
    },
    clientProgramPrepareRequestModelsSourceFreePlan() {assert.fail('Grouped physical Plans do not fall back');},
  };
  for (const name of ['Template', 'Plan', 'Prepared', 'Authorization', 'Admission']) moon['clientProgramCompiledRun' + name] = () => ({});
  const control = runtimeCore(moon).publicationControl;
  const compiled = control.prepareCheckedClientCompiledRun(prepared, 'infer',
    {resultDataPolicy: {kind: 'data_policy', cid: 'policy', wire: '{}'}}, graphs, artifact);
  const definition = control.defineCheckedClientCompiledRun(compiled, {});
  const invoke = (c = compiled, d = definition) => control.prepareCheckedClientRequestNodeModelsSourceFreePlan(
    parent, input, module, request, c, d, occurrences, graphs, bounds, index => {
      calls.push('borrow' + index);
      return {originalReadInstallation: installations[index],
        selection: {quantityCapacity: {limits: quantities[index]}}};
    });
  assert.equal(invoke(), plan);
  assert.throws(() => invoke({...compiled}), /Foreign Client compiled Infer preparation/);
  assert.throws(() => invoke(compiled, {...definition}), /Foreign publication contract/);
  assert.deepEqual(calls, ['borrow0', 'check0', 'borrow1', 'check1']);
  rejectSecond = {original: 'second physical layout refusal'};
  assert.throws(invoke, cause => cause.cause === rejectSecond);
  assert.deepEqual(calls.slice(4), ['borrow0', 'check0', 'borrow1', 'check1']);
});
