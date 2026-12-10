import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile, mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {openInstalledEffectLedger} from './installed-effect-ledger-open.mjs';
import {createInstalledRowEffectDriverControls} from './installed-row-effect-driver.mjs';
import {maxHeaderSize} from 'node:http';
import {parse} from 'acorn';
import {createInstalledRowEffectRunControls} from './installed-row-effect-run-controls.mjs';
import {createInstalledRowEffectFootprint, createInstalledRowEffectPreviewContext} from './installed-row-effect-preview.mjs';
import {createInstalledRowEffectClaims, createInstalledRowEffectRecoveryEntries} from './installed-row-effect-claims.mjs';
import {createInstalledMappedRequestMatch, createInstalledRowRequestMatch} from './installed-row-effect-commit.mjs';
import {createInstalledRowEffectRecoveryBacking} from './installed-row-effect-recovery-backing.mjs';
import {createInstalledRowEffectPhysicalRoute} from './installed-row-effect-physical-route.mjs';
import {createInstalledRowEffectCaptureValues} from './installed-row-effect-capture-values.mjs';
import {prepareInstalledRowEffectCaptureInputs} from './installed-row-effect-capture-inputs.mjs';
import {createInstalledRowEffectCaptureRows} from './installed-row-effect-capture-rows.mjs';
import {createInstalledRowEffectRequests} from './installed-row-effect-members.mjs';
import {createInstalledRowEffectCapability, createInstalledRowEffectReadDecision, createInstalledRowEffectTargetAuthorization} from './installed-row-effect-authorization.mjs';
import {createInstalledRowEffectPhysicalOperation, createInstalledRowEffectReadChild, createInstalledRowEffectReadOperations} from './installed-row-effect-physical-read.mjs';
import {runtimeField, runtimeTupleFromFields} from '../host-common/compiler-binding.generated.mjs';
import {prepareInstalledRowCaptureChild, releaseInstalledRowCapture} from './installed-row-capture-cleanup.mjs';
import {captureClaimedEffectResponse} from './effect-physical-dispatch.mjs';
import * as commonMoon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {createAuthorizationGate} from '../host-common/authorization-gate.mjs';

const {clientEffectRequestFactsAdmit, clientEffectMappedRowMatches, clientEffectRowRequestMatches,
  clientEffectPreviewSourceIndexes, clientReadEffectTargetMembers} = commonMoon;
import {registerInstalledEffectDependencyOriginal, retireInstalledEffectDependencyOriginal} from '../host-common/installed-effect-dependency-original.mjs';
import {prepareInstalledEffectRequestChild, prepareInstalledEffectCredentialChild, captureInstalledEffectPlanRecipe, prepareInstalledEffectControlConstruction} from './installed-effect-plan.mjs';

// Actual enclosing row-stage loop/callees. Core inventory, checked Preview,
// driver request/claim, Resource and physical ports are explicit here.
const source=await readFile(new URL('./installed-row-effect.mjs',import.meta.url),'utf8');
const ast=parse(source,{ecmaVersion:'latest',sourceType:'module'}),nodes=[];
function walk(node,parents=[],found=nodes){
  if(!node||typeof node!=='object')return;
  if(typeof node.type==='string')found.push({node,parents});
  for(const value of Object.values(node))if(Array.isArray(value))value.forEach(n=>walk(n,[...parents,node],found));else if(value&&typeof value==='object')walk(value,[...parents,node],found);
}
walk(ast);
const variable=name=>{
  const found=nodes.filter(({node})=>node.type==='VariableDeclarator'&&node.id.name===name);
  assert.equal(found.length,1,name);return found[0].node.init;
};
const recipePort = ownerOf => expression('recipeOf', {ownerOf,
  // Existing single-recipe fixtures have no codec-size substitution. Keep
  // that explicit port while executing the actual shared kind selection.
  controlRecipes: {get: original => original}});
const unusedReadPort = () => assert.fail('The fixture did not select this read port');
const readPorts = (ownerOf, resourceFields = () => ({}), recipeOf = recipePort(ownerOf)) => {
  const {requireSynchronousEffectResource} = createInstalledRowEffectDriverControls({
    fail, text: value => typeof value === 'string' && value.length > 0,
    optionalFunction: unusedReadPort, kinds: [], guarded: unusedReadPort,
  });
  const managedReadChild = createInstalledRowEffectReadChild({ownerOf, recipeOf, fail, requireSynchronousEffectResource});
  const {describeMember, observeRows} = createInstalledRowEffectReadOperations({
    ownerOf, recipeOf, managedReadChild, resourceFields, readDecision: unusedReadPort, fail,
    sameValue: same, cidPattern: /^sha256:[0-9a-f]{64}$/,
  });
  return {recipeOf, managedReadChild, describeMember, observeRows};
};
const checkRowsFixture = ({ownerOf, readDecision}) => createInstalledRowEffectReadOperations({
  moon: commonMoon, ownerOf, recipeOf: recipePort(ownerOf), readDecision, fail, managedReadChild: unusedReadPort,
  resourceFields: unusedReadPort, sameValue: same, cidPattern: /^sha256:[0-9a-f]{64}$/,
}).checkRows;
const routeFixture = ports => {
  const recipeOf = recipePort(ports.ownerOf);
  return createInstalledRowEffectPhysicalRoute({
    ...readPorts(ports.ownerOf, ports.resourceFields, recipeOf), ...ports,
    moon: {...ports.moon, clientReadEffectTargetMembers},
  });
};
const expression=(name,ports)=>{
  if (name === 'recipeOf' && ports.targetPlanOf === undefined) {
    ports = {...ports, targetPlanOf: expression('targetPlanOf', {fail})};
  }
  return Function(...Object.keys(ports),`return (${source.slice(variable(name).start,variable(name).end)});`)(...Object.values(ports));
};
const captureSource=await readFile(new URL('./installed-row-effect-capture-stage.mjs',import.meta.url),'utf8');
const captureOwner=parse(captureSource,{ecmaVersion:'latest',sourceType:'module'}).body
  .find(node=>node.declaration?.id?.name==='createInstalledRowEffectCaptureStage').declaration;
const capture=captureOwner.body.body.find(node=>node.type==='FunctionDeclaration'&&node.id.name==='captureStage');
const visits=capture.body.body.filter(statement=>statement.type==='ExpressionStatement' &&
  statement.expression.type==='AwaitExpression' &&
  statement.expression.argument.callee?.property?.name==='clientReadEffectTargetMembers');
assert.equal(visits.length,1);
const visit=visits[0];
const fail=code=>{throw Object.assign(new Error(code),{code});};
const checked=value=>{if(value.error)throw value.error;return value.ok;};
const cid=character=>`sha256:${character.repeat(64)}`;
const same=(a,b)=>JSON.stringify(a)===JSON.stringify(b);

test('managed capability uses the same original control frame before any provider constructor', () => {
  const member = {}, entries = [], current = {}, receiver = {}, events = [];
  let active = false, calls = 0;
  receiver.issueCapability = function(facts) {
    assert.strictEqual(this, receiver);
    assert(active, 'constructor must be inside the original funded frame');
    assert.strictEqual(facts.member, member);
    assert.strictEqual(facts.entries, entries);
    assert.strictEqual(facts.current, current);
    calls++;
    return {identity: cid('1'), route: 'single_serial', binding: {
      connector_registration: 'original', connector_revision: '0.1', runtime_bundle_cid: cid('2')}};
  };
  const useExisting = () => assert.fail('existing provider capability must be used');
  const {admitCapability: actual} = createInstalledRowEffectCapability({
    moon: {clientProgramEffectApplyCapabilityFromCodes: useExisting}, ownerOf: original => {
      assert.strictEqual(original, member);
      return {owned: receiver, connectorRegistration: 'original', connectorRevision: '0.1', runtimeBundleCid: cid('2')};
    }, cid: useExisting, cidPattern: /^sha256:[0-9a-f]{64}$/u, CAPABILITY_VERSION: 'unused',
    contractCidOf: useExisting, installedEffectWriteOperation: useExisting, fail,
  });
  const frame = (original, method, args) => {
    assert.strictEqual(original, receiver);
    assert.strictEqual(method, receiver.issueCapability);
    events.push('begin');active = true;
    try { return Reflect.apply(method, original, args); }
    finally { active = false;events.push('end'); }
  };
  assert.deepEqual(actual(member, entries, current, cid('3'), cid('4'), frame),
    {identity: cid('1'), route: 'single_serial'});
  assert.deepEqual(events, ['begin', 'end']);
  const refusal = new Error('same original control reservation refused');
  assert.throws(() => actual(member, entries, current, cid('3'), cid('4'),
    () => {throw refusal;}), error => error === refusal);
  assert.equal(calls, 1, 'a refused frame invokes no provider constructor');
});

test('managed footprint uses the same original control frame and original request inventory', () => {
  const member = {}, entries = [{request: {}}], receiver = {};
  let active = false, calls = 0;
  receiver.footprint = function(facts) {
    assert.strictEqual(this, receiver);assert(active);
    assert.strictEqual(facts.member, member);assert.strictEqual(facts.entries, entries);calls++;
    return {kind: 'exact_targets', provider_boundary_cid: cid('1'), provider_namespace: 'original',
      resource_kind: 'Account', resource_identity_scheme_cid: cid('2'), provider_object_identity_cids: [cid('3')]};
  };
  const ownerOf = () => ({owned: receiver});
  const actual = createInstalledRowEffectFootprint({ownerOf, recipeOf: recipePort(ownerOf),
    footprintKinds: ['exact_targets'], cidPattern: /^sha256:[0-9a-f]{64}$/,
    text: value => typeof value === 'string' && value.length > 0, fail});
  const result = actual(member, entries, (original, method, args) => {
    assert.strictEqual(original, receiver);assert.strictEqual(method, receiver.footprint);
    active = true;try {return Reflect.apply(method, original, args);} finally {active = false;}
  });
  assert.equal(result.provider_object_identity_cids[0], cid('3'));
  assert.equal(calls, 1);assert.equal(active, false);
});

test('actual capture failure input callback retires only its pins after the shared child drain', async () => {
  const marker = new Error('stop after original cleanup retention'), children = [];
  const input = {}, events = [];
  let releaseInputs, finishCapture, observations = 0;
  const moon = {clientProgramPinEffectSources: () => ({$tag:1,_0:input}),
    clientProgramReleaseEffectInputs(original) {assert.strictEqual(original, input); events.push('pins');}};
  await assert.rejects(async () => prepareInstalledRowEffectCaptureInputs({
    moon, runLimits: () => ({maxPinnedResults: 1}), members: [], fail, retireRoute: () => true,
    ownChildren(original) {
      original.push({prepared: {status() {observations++; return {pending: false};},
        release() {assert.fail('already retired');}, retry() {assert.fail('already retired');}}});
      children.push(...original);
    },
    ownInputs(release, finish) {releaseInputs = release; finishCapture = finish; throw marker;},
  }), error => error === marker);
  finishCapture();
  const control = {
    publicationPreparedReleaseAction(index, count, inspected, pending, attempted) {
      return index < 0 ? 'finished' : !inspected ? 'inspect' : pending && !attempted ? 'release' : 'advance';
    },
  };
  const primary = new Error('original capture failure');
  await assert.rejects(releaseInstalledRowCapture({children, releaseInputs, control}, primary), error => error === primary);
  assert.deepEqual(events, ['pins']);
  assert.equal(observations, 3, 'the actual input callback does not run another child cleanup owner');
});

const member=Object.freeze({kind:'create',effectId:'create',memberIndex:0});
const input=[{label:'b'},{label:'a'},{label:'a'}];
const issued=[{content_cid:cid('a'),occurrence:0},{content_cid:cid('a'),occurrence:1},{content_cid:cid('b'),occurrence:0}];
function fixture({child=false,inventoryError,managed=false,constructorFailureAt,controlFrame=false,requestProjection=false}={}){
  const events=[],contexts=[],requests=[],requestChildren=[],workspaceEvents=[],runOriginal=Object.freeze({}),description=Object.freeze({original:true});
  let activeConstructor;
  let projecting = false, projections = 0;
  let inventoryCalls=0;
  const moon={clientReadEffectTargetMembers,clientProgramEffectCreateRowInventory(wires,count,bytes,nodes,depth){
    inventoryCalls++;events.push('inventory');
    assert.deepEqual(wires,input.map(value=>JSON.stringify({state:'present',value})));
    assert.deepEqual([count,bytes,nodes,depth],[3,10000,100,10]);
    if(inventoryError)throw inventoryError;
    return {$tag:1,_0:[1,2,0].map((index,i)=>runtimeTupleFromFields({0:index,1:JSON.stringify(issued[i])}))};
  }};
  const prepare=context=>{
    assert.equal(inventoryCalls,1,'Common original identity must exist before provider preparation');
    assert.strictEqual(context.runOriginal,runOriginal);
    assert.strictEqual(context.current,description);
    assert.deepEqual(context.createRowIdentity,issued[contexts.length]);
    assert(Object.isFrozen(context.createRowIdentity));
    if(managed)assert.equal(activeConstructor?.rowIndex,contexts.length,'the same original workspace precedes provider allocation');
    contexts.push(context);events.push('prepare');
    if(contexts.length===constructorFailureAt)throw undefined;
    const request=Object.freeze({value:context.value}),requestCid=cid(String(contexts.length));
    requests.push(request);return {request,requestCid};
  };
  const owned={describe(){return description;},requestFacts:request=>{
    if (controlFrame) {
      assert(projecting, 'post-return JSON projection has its original control frame');
      assert.equal(activeConstructor, undefined, 'the Native request constructor already completed');
      projections++;
    }
    return {value:request.value,target:undefined};
  },
    prepareRequest:prepare,
    ...(child?{prepareRequestChild(context){
      const result=prepare(context);let pending=true;
      return {async prepare(){events.push('child prepare');assert.equal(requestChildren.length,contexts.length);return result;},
        release(){pending=false;},retry(){pending=false;},status(){return {pending};}};
    }}:{})};
  let aliasesRetired=false;
  const debits=[],settlements=[];
  const managedRecipe=managed?captureInstalledEffectPlanRecipe(Object.freeze({
    memberOperations:Object.freeze([]),rowOperations:Object.freeze([
      Object.freeze({operation:'other original occurrence',extent:{}}),
      Object.freeze({operation:'construct',extent:{}})]),
    requestConstruction:Object.freeze({operationIndex:1})}),2):undefined;
  const nativePlan={},parent={},prepared={},identity={};
  const runtime={clientProgramInstalledEffectManagedOperationPlan:()=>({$tag:1,_0:nativePlan}),
    clientProgramInstalledEffectOperationConstructionBegin(token){assert.equal(activeConstructor,undefined);activeConstructor=token;workspaceEvents.push(['begin',token.rowIndex]);return {$tag:1,_0:undefined};},
    clientProgramInstalledEffectOperationConstructionComplete(token){assert.equal(activeConstructor,token);workspaceEvents.push(['complete',token.rowIndex]);activeConstructor=undefined;return {$tag:1,_0:undefined};},
    clientProgramInstalledEffectOperationConstructionRetain(owner,p,r,plan,memberIndex,perRow,operationIndex,rowIndex,operation){
      assert.equal(owner,parent);assert.equal(p,prepared);assert.equal(r,identity);assert.equal(plan,nativePlan);
      assert.deepEqual([memberIndex,perRow,operationIndex,operation],[0,true,1,'construct']);
      assert.equal(inventoryCalls,1);assert.equal(contexts.length,rowIndex);
      const token={rowIndex};debits.push(token);events.push('debit');return {$tag:1,_0:token};
    },clientProgramInstalledEffectOperationRetire(token,ack){assert(aliasesRetired);assert.equal(ack,true);settlements.push(token);return {$tag:1,_0:true};}};
  Object.assign(moon,runtime);
  const managedEffect={controlConstruction:(receiver,method,args)=>Reflect.apply(method,receiver,args),runtime:moon,value:parent,prepared,request:identity,operationPlan:nativePlan,
    readPlan:runtime.clientProgramInstalledEffectManagedOperationPlan};
  const ownerOf=value=>{assert.strictEqual(value,member);return {owned,managedPlanRecipe:managedRecipe};};
  const limits={preview:{maxWireBytes:10000,maxNodes:100,maxDepth:10},maxRows:3,maxRowsPerMember:3};
  const {prepareInstalledCreateRows}=createInstalledRowEffectCaptureValues(fail);
  const resourceFields=value=>{assert.strictEqual(value,member);return {runOriginal};};
  const commandContentRow=()=>undefined;
  const {entryOf,requestEntry,requestsOf}=createInstalledRowEffectRequests({
    ownerOf,cidPattern:/^sha256:[0-9a-f]{64}$/u,admitRequestFacts:clientEffectRequestFactsAdmit,
    matchesMappedRequest:createInstalledMappedRequestMatch({clientEffectMappedRowMatches}),resourceFields,commandContentRow,fail,
  });
  const ports={...readPorts(ownerOf, resourceFields),createInstalledRowEffectCaptureRows,controlConstruction:controlFrame ? (receiver, method, args) => {
    assert.equal(projecting, false);projecting = true;
    try {return Reflect.apply(method, receiver, args);} finally {projecting = false;}
  } : undefined,physicalOperations:()=>assert.fail('No physical call in constructor-only fixture'),
    moon,members:[member],ownerOf,assertCurrent(){events.push('current');},
    proposals:[input.map(value=>({changesWire:JSON.stringify({state:'present',value})}))],
    runInvocationCid:cid('c'),dispatches:[cid('d')],signal:undefined,
    resourceFields,currents:[],rowsOf:[],observations:[],commandContentBorrower:()=>assert.fail('No Command borrow'),
    control:{},prepared,identity,inputs:{},sourceSet:{members:[{payload:{}}]},limits,
    contentBorrowers:[],targeted:()=>false,guarded:()=>false,contentOwner:undefined,
    requestChildren,commandContentRow,requestEntry,requestsOf,prepareInstalledCreateRows,fail,
    managedEffect,retireRequestAliases(){aliasesRetired=true;ports.rowsOf.length=0;ports.currents.length=0;return true;}};
  if (requestProjection) ports.controlConstruction.requestProjection = (actualMember, operation, row, receiver, method, args) => {
    assert.deepEqual([actualMember, operation, row], [0, 1, projections]);
    assert.equal(activeConstructor, undefined);
    assert.strictEqual(args[0], member);assert.strictEqual(args[2].request, requests[row]);
    workspaceEvents.push(['project', row]);
    return ports.controlConstruction(receiver, method, args);
  };
  const run=()=>Function(...Object.keys(ports),`return (async()=>{${captureSource.slice(visit.start,visit.end)};return {rowsOf,observations,currents};})();`)(...Object.values(ports));
  return {run,contexts,events,requestChildren,workspaceEvents,activeConstructor:()=>activeConstructor,projections:()=>projections,inventoryCalls:()=>inventoryCalls,entryOf,ownerOf,owned,runOriginal,debits,settlements,managedEffect};
}

test('managed request JSON export uses the same control frame after Native constructor completion', async () => {
  const original = fixture({managed: true, controlFrame: true});
  const result = await original.run();
  assert.equal(original.projections(), 3);
  assert.equal(result.rowsOf[0].length, 3);
  assert.equal(original.activeConstructor(), undefined);
  assert.deepEqual(original.workspaceEvents, [
    ['begin', 0], ['complete', 0], ['begin', 1], ['complete', 1], ['begin', 2], ['complete', 2],
  ]);
});

test('create original occurrence reaches synchronous provider before request and stays in canonical Preview frame',async()=>{
  const f=fixture();const result=await f.run();
  assert.equal(f.inventoryCalls(),1);assert.deepEqual(f.contexts.map(value=>value.value),[input[1],input[2],input[0]]);
  assert.equal(result.rowsOf[0].length,3);assert(Object.isFrozen(result.rowsOf[0]));
  result.rowsOf[0].forEach((row,index)=>{assert(Object.isFrozen(row));assert.strictEqual(row.identity,f.contexts[index].createRowIdentity);assert.strictEqual(row.entry.value,f.contexts[index].value);});
  assert(f.events.indexOf('inventory')<f.events.indexOf('prepare'));
});

test('create original occurrence reaches retained request child before its first await',async()=>{
  const f=fixture({child:true});const result=await f.run();
  assert.equal(f.inventoryCalls(),1);assert.equal(f.requestChildren.length,3);
  assert.deepEqual(result.rowsOf[0].map(row=>row.identity),issued);
  for(const child of f.requestChildren){assert.equal(child.prepared.status().pending,true);await child.prepared.release();assert.equal(child.prepared.status().pending,false);}
});

test('create original inventory failure retains exact cause before sync or child provider construction',async()=>{
  const primary=Object.assign(new Error('original inventory refusal'),{cleanupHandle:Object.freeze({original:true})});
  for(const child of [false,true]){
    const f=fixture({child,inventoryError:primary});await assert.rejects(f.run(),error=>error===primary);
    assert.equal(f.inventoryCalls(),1);assert.equal(f.contexts.length,0);assert.equal(f.requestChildren.length,0);
  }
});

test('create cold request preparation receives same admitted Preview identities without issuing another inventory',()=>{
  const identities=issued.map(value=>Object.freeze({...value})),seen=[],claims=identities.map((_,i)=>({canonicalRequestCid:cid(String(i+1))}));
  const order=identities.map((_,i)=>cid(String(i+4)));
  const changes=identities.map((identity,i)=>({row_preview_cid:order[i],
    target_row_identity:identity,after:{value:input[[1,2,0][i]]}}));
  const owned={prepareRequest(context){assert.strictEqual(context.createRowIdentity,identities[seen.length]);seen.push(context);
    return {request:{value:context.value},requestCid:claims[seen.length-1].canonicalRequestCid};},requestFacts:request=>({value:request.value,target:undefined})};
  const ownerOf=()=>({owned});
  const {entryOf}=createInstalledRowEffectRequests({
    ownerOf,cidPattern:/^sha256:[0-9a-f]{64}$/u,admitRequestFacts:clientEffectRequestFactsAdmit,
    matchesMappedRequest:createInstalledMappedRequestMatch({clientEffectMappedRowMatches}),resourceFields:()=>({}),
    commandContentRow:()=>assert.fail('No Content lookup in the recovered CREATE fixture'),fail,
  });
  const {orderedSourceIndexes}=createInstalledRowEffectClaims({
    effect:{},moon:{clientEffectPreviewSourceIndexes},fail,
  });
  const {recoveredEntries}=createInstalledRowEffectRecoveryEntries({singular:{owned},ownerOf,
    resourceFields:()=>({runOriginal:{}}),orderedSourceIndexes,entryOf,
    matchesRequest:createInstalledRowRequestMatch({clientEffectRowRequestMatches}),fail});
  const result=recoveredEntries({members:[member],body:{effects:[{changes,row_order:order}]},durable:{},
    recorded:{members:[{claims}]},previewWire:'original approved Preview',runInvocationCid:cid('c'),dispatches:[cid('d')]});
  assert.equal(seen.length,3);assert.equal(result.entries[0].length,3);
});

test('non-create request preparation retains its original context without a create occurrence field',()=>{
  for(const kind of ['update','delete','upsert','command']){
    const selected=Object.freeze({kind}),current=Object.freeze({}),runOriginal=Object.freeze({}),seen=[];
    const rows=['first','second'].map((selector,index)=>({value:kind==='delete'?undefined:{n:index+1},selector}));
    const requestCid=cid('a');
    const owned={prepareRequest(context){seen.push(context);
      return {request:{value:context.value,target:context.selector},requestCid};},
    requestFacts:request=>request};
    const {requestsOf}=createInstalledRowEffectRequests({
      ownerOf:value=>{assert.strictEqual(value,selected);return {owned};},
      cidPattern:/^sha256:[0-9a-f]{64}$/u,admitRequestFacts:clientEffectRequestFactsAdmit,matchesMappedRequest:createInstalledMappedRequestMatch({clientEffectMappedRowMatches}),
      resourceFields:()=>({runOriginal}),
      commandContentRow:()=>assert.fail('No Content lookup without original borrower'),fail,
    });
    const entries=requestsOf(selected,rows,current,undefined,undefined);
    assert.deepEqual(entries,rows.map(({value,selector})=>({
      request:{value,target:selector},requestCid,value,target:selector,
    })));
    seen.forEach((context,index)=>{assert.deepEqual(context,{member:selected,value:rows[index].value,selector:rows[index].selector,current,runOriginal});assert.equal(Object.hasOwn(context,'createRowIdentity'),false);});
  }
});


test('selected original constructor occurrence reaches the actual row loop before provider work',async()=>{
  const f=fixture({managed:true}),result=await f.run();
  assert.equal(f.debits.length,3);assert.equal(f.settlements.length,0);
  assert.equal(f.requestChildren.length,3);
  assert.deepEqual(result.rowsOf[0].map(row=>row.identity),issued);
  assert.deepEqual(f.events.filter(value=>['inventory','debit','prepare'].includes(value)),
    ['inventory','debit','prepare','debit','prepare','debit','prepare']);
  for(const retained of f.requestChildren)await retained.prepared.release();
  assert.equal(result.rowsOf.length,0);assert.equal(result.currents.length,0);
  assert.deepEqual(f.settlements,f.debits);
});

test('actual route retirement waits for its active refresh before severing request aliases',async()=>{
  let proceed,entered;
  const observed=new Promise(resolve=>{entered=resolve;});
  const gate=new Promise(resolve=>{proceed=resolve;});
  // Keep a selected CREATE member's existing validation port unsettled.
  const selected = {kind:'create', memberIndex:0, resource:'rows', mapping:{}};
  const owner = {owned:{}, installed:[selected.mapping]};
  const route=routeFixture({fail,guarded:()=>false,
    checkRows:async()=>{entered();await gate;},ownerOf:()=>owner,
    admitCapability:()=>({identity:'capability'}),routeOf:()=> 'single_serial'})({
      members:[selected],entries:[[{}]],previewRows:[],dispatches:['dispatch'],subjectCid:'subject'});
  let entries=Object.freeze([[{}]]), finish;
  let createOriginals=[Object.freeze({})];
  const captureInputs=prepareInstalledRowEffectCaptureInputs({
    moon:{clientProgramPinEffectSources:()=>({$tag:1,_0:{}}),clientProgramEffectInputExportLimits:()=>({})},
    members:[],plan:{outputLimits:{}},fail,runLimits:()=>({body:{}}),store:{},exportLimits:()=>[],
    preparePinnedEffectSourceSet:async()=>({payloads:[]}),ownChildren(){},
    ownInputs(_release,complete){finish=complete;},
    retireRoute(){if(!route.retire())return false;entries=undefined;createOriginals=undefined;return true;},
  });
  await captureInputs.sourceExport;
  const {retireRequestAliases:retire,currents,rowsOf,observations,proposals}=captureInputs;
  for(const original of [currents,rowsOf,observations,proposals])original.push({});
  assert.equal(retire(),false,'capture is still active');
  finish();
  const refresh=route.current({preflight:{observedRows:[]}});
  await observed;
  assert.equal(retire(),false,'refresh still owns request/current locals');
  assert.notEqual(entries,undefined);assert.equal(currents.length,1);
  assert.equal(createOriginals.length,1);
  await assert.rejects(route.current({preflight:{observedRows:[]}}),{code:'InstalledRowEffectRouteRetired'});
  proceed();await refresh;
  assert.equal(retire(),true);
  assert.equal(entries,undefined);
  assert.equal(createOriginals,undefined);
  for(const original of [currents,rowsOf,observations,proposals])assert.equal(original.length,0);
  assert.throws(()=>route.bindDispatch(undefined)({members:[],subjectCid:'subject'}),{code:'InstalledRowEffectRouteRetired'});
});


test('a constructor Plan from another captured preparation refuses before native debit or provider work',async()=>{
  for(const field of ['prepared','request','runtime']){
    const f=fixture({managed:true});f.managedEffect[field]={};
    await assert.rejects(f.run(),{code:'ForeignInstalledEffectManagedRun'});
    assert.equal(f.debits.length,0);assert.equal(f.contexts.length,0);assert.equal(f.requestChildren.length,0);
  }
});

function createCheckAccount(t) {
  const scope = {connection: 'fixture', resource: 'rows', operation: 'read'};
  const configuration = JSON.stringify({version: 'actql-execution-account-config/0.1',
    account_id: 'create-check', entries: [{entry_id: 'read', outcome: 'allow',
      principal: {all: true}, connection: {any_of: [scope.connection]},
      resource: {any_of: [scope.resource]}, operation: {any_of: [scope.operation]}, exclusions: []}]});
  const gate = createAuthorizationGate({runtime: commonMoon, configuration,
    context: {principal: 'principal', contextCid: cid('a')}});
  t.after(() => gate.close());
  return {gate, scope, subjectCid: cid('b')};
}

test('actual managed CREATE check uses one scoped grant for both original row occurrences', async t => {
  const selected = {kind: 'create', memberIndex: 3}, request = {};
  const raw = Object.freeze({grant: {original: true}, scope: {}});
  const {gate, scope, subjectCid} = createCheckAccount(t);
  const events = [], managedPlanRecipe = {credentialOperations: [{phase: 'capture-check'}]};
  const boundCredential = {}, boundResource = () => {};
  const site = {issueReadGrant(facts) {
    assert.equal(facts.decision.action, 'dispatch');
    assert.equal(facts.decision.tuple.resource, scope.resource);
    assert.equal(facts.maxUses, 2);
    events.push('grant'); return raw;
  }};
  const owned = {check: {operation: 'form-read', resource: scope.resource}, checkRequest(context) {
    assert.equal(context.request, request);
    assert.equal(context.authorization.grant, raw.grant);
    assert.equal(context.credential, boundCredential);
    assert.equal(context.callResource, boundResource);
    events.push('provider');
  }};
  const ownerOf = () => ({owned, site, managedPlanRecipe, authorization: gate, connection: scope.connection});
  const decide = createInstalledRowEffectReadDecision({ownerOf});
  const checkRows = checkRowsFixture({ownerOf, readDecision(...args) {
    events.push('authorize'); return decide(...args);
  }});
  await checkRows({members: [selected], entries: [[{request}, {request}]],
    runInvocationCid: 'run', dispatches: ['dispatch'], subjectOf: () => subjectCid,
    assertCurrent() {}, operationPhase: 'capture',
    async physicalOperations(facts) {
      events.push('managed'); assert.equal(facts.originalAuthorization, raw);
      assert.equal(facts.site, site); assert.equal(facts.phase, 'capture-check');
      assert.equal(facts.member, selected);
      assert.equal(facts.operation, 'form-read'); assert.equal(facts.purpose, 'read');
      assert.equal(facts.useId, `dispatch-check-${subjectCid}-${facts.rowIndex}`);
      assert.equal(facts.boundedReadUse, facts.useId);
      return facts.invoke({authorization: Object.freeze({...raw, useId: facts.useId}),
        credential: boundCredential, callResource: boundResource});
    }});
  assert.deepEqual(events, ['authorize', 'grant', 'managed', 'provider', 'managed', 'provider']);
});

test('actual CREATE check refuses a retired Account during the first read without starting the next row', async t => {
  const {gate, scope, subjectCid} = createCheckAccount(t);
  const member = {kind: 'create'}, entry = {request: {}}, grant = {grant: {}, scope: {}};
  const site = {issueReadGrant: () => grant};
  let reads = 0;
  const owned = {check: {operation: 'form-read', resource: scope.resource}, async checkRequest() {
    reads++;
    gate.close();
  }};
  const ownerOf = () => ({owned, site, authorization: gate, connection: scope.connection});
  const checkRows = checkRowsFixture({ownerOf, readDecision: createInstalledRowEffectReadDecision({ownerOf})});
  await assert.rejects(checkRows({members: [member], entries: [[entry, entry]], runInvocationCid: 'run',
    dispatches: ['dispatch'], subjectOf: () => subjectCid}), {code: 'AuthorizationDecisionScopeClosed'});
  assert.equal(reads, 1);
});

test('actual capture operation retains the original bound child before invoking its separately selected read',async()=>{
  const selected={memberIndex:2},credential={},binding={},control={},journal={},resolveSecret=()=>{},token={},extent={};
  const parent={},prepared={},identity={},plan={},grant={},children=[],events=[];
  const scope=Object.freeze({runtimeBundleCid:'runtime',connectorRegistration:'connector',connectorRevision:'revision',
    runInvocationCid:'run',dispatchRequestCid:'dispatch',operation:'form-read'});
  const raw=Object.freeze({grant,scope});let retired=false;
  const moon={clientProgramInstalledEffectManagedPlanCaptureChildren:(owner,original)=>{assert.equal(owner,parent);assert.equal(original,plan);return 1;},
    clientProgramInstalledEffectManagedOperationPlan:()=>({$tag:1,_0:plan}),
    clientProgramInstalledEffectManagedPlanOperation:(original,memberIndex,perRow,index,operation)=>{
      assert.equal(original,plan);assert.deepEqual([memberIndex,perRow,index,operation],[2,true,3,'form-read']);return {$tag:1,_0:extent};},
    clientProgramInstalledEffectOperationExtentPhysical:()=>true,
    clientProgramInstalledEffectOperationExtentTransfer:()=>129n,
    clientProgramInstalledEffectOperationResponseBackingFits(original,bytes,headers){
      assert.equal(original,extent);assert.equal(bytes,64);assert.equal(headers,maxHeaderSize);return true;},
    clientProgramInstalledEffectOperationBorrow(){events.push('borrow');return {$tag:1,_0:token};},
    clientProgramInstalledEffectOperationStart:()=>({$tag:1,_0:undefined}),
    clientProgramInstalledEffectOperationCharge:()=>({$tag:1,_0:undefined}),
    clientProgramInstalledEffectOperationRetire:()=>({$tag:1,_0:true})};
  const managedEffect={controlConstruction:(receiver,method,args)=>Reflect.apply(method,receiver,args),runtime:moon,value:parent,prepared,request:identity,operationPlan:plan,
    readPlan:moon.clientProgramInstalledEffectManagedOperationPlan};
  const originalSite=Object.freeze({runtimeBundleCid:'runtime',connectorRegistration:'connector',connectorRevision:'revision',
    referenceCurrent:()=>true,authorizationPurpose(original){assert.equal(original,raw);return {kind:'read',resource:'rows'};},
    bindRunAcquisition(original){assert.equal(original,raw);assert.equal(children.length,1);events.push('bind');
      return {credential:{binding,control,journal,resolveSecret},close:()=> 'closed'};},
    callResource(){events.push('read');return Promise.resolve({originalResponse:true});}});
  const recipe={rowOperations:[{},{},{},{operation:'form-read'}],credentialOperations:[
    {phase:'capture-check',operationIndex:3,maxRequestBytes:64,maxResponseBytes:64}]};
  const actual=createInstalledRowEffectPhysicalOperation({moon,recipeOf:()=>recipe,fail,
    installedRowCredentialOperationSite:original=>{assert.equal(original,credential);return originalSite;},
    prepareInstalledRowCaptureChild,prepareInstalledEffectCredentialChild});
  const input={member:selected,rowIndex:0,phase:'capture-check',operation:'form-read',site:{credential},originalAuthorization:raw,
    useId:'use',resource:'rows',purpose:'read',managedEffect,requestChildren:children,retireRequestAliases:()=>retired,
    runInvocationCid:'run',dispatchRequestCid:'dispatch',assertCurrent(){},
    invoke:({authorization,credential:bound,callResource})=>{
      assert.equal(children.length,1);assert.equal(authorization.grant,grant);assert.equal(authorization.useId,'use');
      return callResource({grant,scope,useId:'use',...bound,operations:new Map([['form-read',Object.freeze({method:'GET',path:'/form'})]]),
        maxRequestBytes:64,maxResponseBytes:64});}};
  assert.deepEqual(await actual(input),{originalResponse:true});
  assert.deepEqual(events,['borrow','bind','read']);
  await children[0].prepared.release();assert.equal(children[0].prepared.status().pending,true);
  retired=true;await children[0].prepared.retry();assert.equal(children[0].prepared.status().pending,false);
  await assert.rejects(actual(input),{code:'InstalledEffectPhysicalChildLimit'});
});

test('managed create checks and cold routes refuse missing original parent retention before grant or provider entry',async()=>{
  let entered=0;
  const selected={kind:'create'},owner={managedPlanRecipe:{credentialOperations:[]},
    owned:{check:{resource:'rows',operation:'form-read'}},site:{issueReadGrant:()=>{entered++;}}};
  const checkRows=checkRowsFixture({ownerOf:()=>owner,readDecision:async()=>{entered++;}});
  await assert.rejects(checkRows({members:[selected],entries:[[]],dispatches:[],subjectOf:()=> 'subject'}),
    {code:'InstalledEffectPhysicalPlanUnavailable'});
  const physicalRoute=routeFixture({ownerOf:()=>owner,fail});
  assert.throws(()=>physicalRoute({members:[selected],operationPhase:'resume'}),{code:'InstalledEffectPhysicalPlanUnavailable'});
  assert.equal(entered,0);
});

test('pre-write check selection captures original callback and refuses unfunded or accessor flags before use',()=>{
  const captureOnly = () => assert.fail('The hook fixture does not admit another driver');
  const {captureBeforeSendCheck: capture} = createInstalledRowEffectDriverControls({
    fail, text: value => typeof value === 'string' && value.length > 0,
    optionalFunction: captureOnly, kinds: [], guarded: captureOnly,
  });
  const recipe={rowOperations:[{operation:'form-read'}],credentialOperations:[{phase:'write-check',operationIndex:0}]};
  let called=0;
  const original=function(){called++;},driver={kinds:['create'],check:Object.freeze({resource:'forms',operation:'form-read',beforeSend:true}),checkRequest:original};
  const selected=capture(driver,recipe);assert.equal(called,0);assert.equal(selected.request,original);assert.equal(selected.receiver,driver);assert(Object.isFrozen(selected));
  driver.checkRequest=()=>assert.fail('later replacement');assert.equal(selected.request,original);
  assert.throws(()=>capture(driver,undefined),{code:'InvalidInstalledEffectWriteCheck'});
  assert.throws(()=>capture({kinds:['create']},recipe),{code:'InstalledEffectWriteCheckUnavailable'});
  const accessor={kinds:['create'],check:Object.freeze({resource:'forms',operation:'form-read',get beforeSend(){called++;return true;}}),checkRequest:original};
  assert.throws(()=>capture(accessor,recipe),{code:'InvalidInstalledEffectWriteCheck'});assert.equal(called,0);
  assert.equal(capture({kinds:['create'],check:Object.freeze({resource:'forms',operation:'form-read'}),checkRequest:original},undefined),undefined);
});

test('a failed original pre-write Form check retains the claim without entering send store or settlement',async()=>{
  const selected={kind:'create',resource:'rows'},request={},entry={request,requestCid:cid('e')},primary=new Error('original Form changed'),events=[];
  const claim={scope:'scope',locator:'locator',key:'key',basis:'basis',intentFingerprintCid:'row',canonicalRequestCid:entry.requestCid};
  const owned={writeOperation:()=> 'create',checkRequest(){throw primary;},send(){assert.fail('Form drift cannot send');}};
  const owner={installed:[{}],owned,managedPlanRecipe:{credentialOperations:[{phase:'write-check'},{phase:'write'}]},
    beforeSendCheck:{resource:'forms',operation:'form-read',request:owned.checkRequest,receiver:owned},
    site:{issueEffectGrant:()=>({grant:'write'}),issueReadGrant:()=>({grant:'read'})}};selected.mapping=owner.installed[0];
  let retainedClaim;
  const ledger={claimDispatch(original){retainedClaim=original;events.push('claim');return {claimed:true,dispatching:{}};},
    beginPhysicalFlight(){events.push('flight');return ()=>events.push('end');},recordResponse(){assert.fail('No mutation response exists');}};
  const route=routeFixture({ownerOf:()=>owner,fail,guarded:()=>false,checkRows:async()=>{},resourceFields:()=>({}),
    admitCapability:()=>({identity:'capability'}),routeOf:()=>({}),commitDecisions:()=>new Map(),
    admitCommittedRow:(_member,_decision,admitOriginal)=>admitOriginal(),scopeKey:()=> 'scope',
    admitRow:()=>claim,
    installedEffectWriteOperation(driver,member,updateWriteSlot){
      assert.strictEqual(driver,owned);assert.strictEqual(member,selected);assert.equal(updateWriteSlot,undefined);
      return driver.writeOperation(member);
    },
    readDecision:async()=>({action:'dispatch'}),settle:()=>assert.fail('No typed mutation outcome')})({
      members:[selected],entries:[[entry]],previewRows:[[]],dispatches:['dispatch'],dispatchIndexes:[[0]],subjectCid:'subject',runInvocationCid:'run',
      applyPreview:{},assertCurrent(){},physicalOperations(facts){assert.equal(facts.phase,'write-check');events.push('check');return facts.invoke({});}});
  const current=await route.current({preflight:{observedRows:[]}}),dispatch=route.bindDispatch(ledger)({members:[{claims:[claim]}],subjectCid:'subject'});
  await assert.rejects(dispatch({memberIndex:0,rowIndex:0,claim,currentPreflight:current}),error=>error===primary);
  assert.deepEqual(events,['claim','flight','check','end']);assert.equal(retainedClaim.canonicalRequestCid,entry.requestCid);assert.equal(route.retire(),true);
});

// Execute the complete original capture prelude through Source export. The
// checked pin/export and native Plan/borrow are explicit ports; this proves
// ordering/lifetime, not complete constructor quantities or ordinary authority.
function prefixFixture({failBorrowAt, exportFailure}={}) {
  const events=[],children=[],input=Object.freeze({}),nativePlan={},parent={},prepared={},identity={};
  let releaseInputs,finish,sourceSet,borrowCount=0,exportCalls=0;
  const moon={clientProgramPinEffectSources(){events.push('pin');return {$tag:1,_0:input};},
    clientProgramInstalledEffectDependencySourcesPin(owner,p,r,plan){
      assert.equal(owner,parent);assert.equal(p,prepared);assert.equal(r,identity);assert.equal(plan,nativePlan);
      return moon.clientProgramPinEffectSources();
    },
    clientProgramReleaseEffectInputs(value){assert.equal(value,input);events.push('unpin');},
    clientProgramEffectInputExportLimits(){return {};},
    clientProgramInstalledEffectManagedOperationPlan(){return {$tag:1,_0:nativePlan};},
    clientProgramInstalledEffectOperationConstructionBegin(){return {$tag:1,_0:undefined};},
    clientProgramInstalledEffectOperationConstructionComplete(){return {$tag:1,_0:undefined};},
    clientProgramInstalledEffectOperationConstructionRetain(owner,p,r,plan,memberIndex,perRow,operationIndex,rowIndex,operation){
      assert.equal(owner,parent);assert.equal(p,prepared);assert.equal(r,identity);assert.equal(plan,nativePlan);
      assert.deepEqual([perRow,operationIndex,rowIndex,operation],[false,0,0,'capture-prefix']);
      events.push(`borrow-${memberIndex}`);borrowCount++;
      if(borrowCount===failBorrowAt)throw primary;
      return {$tag:1,_0:{memberIndex}};
    },
    clientProgramInstalledEffectOperationRetire(token,ack){assert.equal(ack,true);events.push(`retire-${token.memberIndex}`);return {$tag:1,_0:true};}};
  const primary=new Error('same original capture-prefix failure');
  const members=Array.from({length:failBorrowAt??1},(_,memberIndex)=>Object.freeze({kind:'create',memberIndex}));
  const recipe=Object.freeze({memberOperations:Object.freeze([Object.freeze({operation:'capture-prefix',extent:{}})]),
    rowOperations:Object.freeze([]),captureConstruction:Object.freeze({operationIndex:0})});
  const owned=Object.freeze({managedPlanRecipe:recipe,profile:{source:'fixture-source'},
    owned:Object.freeze({recoveryEntry(){assert.fail('No recovery work before Source finishes');}})});
  const managedEffect={controlConstruction:(receiver,method,args)=>Reflect.apply(method,receiver,args),runtime:moon,value:parent,prepared,request:identity,operationPlan:nativePlan,
    readPlan:moon.clientProgramInstalledEffectManagedOperationPlan};
  // The same explicit test owners also bind the new dependency-original
  // consumer. This fixture supplies no ordinary Core/physical authority.
  registerInstalledEffectDependencyOriginal(managedEffect.controlConstruction,
    {runtime:moon,parent,prepared,request:identity,plan:nativePlan,current(){}});
  const control={publicationPreparedReleaseAction(index,_count,checked,pending,attempted){
    return index<0?'finished':!checked?'inspect':pending&&!attempted?'release':'advance';},
    publicationCleanupOwnerAction(index,count,checked,pending,available,attempted){
      return index>=count?'finished':!checked?'inspect':pending&&available&&!attempted?'retry':'advance';
    }};
  const ports={...readPorts(()=>owned),moon,prepared,identity,managedEffect,members,checkedHost:{},fail,
    runLimits:()=>ports.limits,
    limits:{maxPinnedResults:2,maxRows:2,maxRowsPerMember:2,maxWork:100,maxFields:4,body:{maxBytes:100,maxNodes:20,maxDepth:5}},
    ownerOf:()=>owned,assertCurrent(){},own(){},ownChildren(value){assert.equal(children.length,0);children.push(value);},
    ownInputs(release,complete){releaseInputs=release;finish=complete;},control,
    readSourceSet:()=>sourceSet,readEntries:()=>undefined,retireRoute:()=>true,
    prepareCredentialOperation:()=>assert.fail('No physical child in capture prelude'),
    plan:{outputLimits:{maxWireBytes:100}},exportLimits:()=>[],singular:undefined,cid:()=>cid('e'),
    store:{storeAuthorityCid:cid('f')},runInvocationCid:cid('c'),execution:{},signal:undefined,
    preparePinnedEffectSourceSet:async options=>{
      exportCalls++;events.push('export');
      assert.equal(borrowCount,members.length,'all original member prefix reservations precede exported rows');
      assert.equal(children[0].length,members.length,'all same children retained before export');
      members.forEach((_,index)=>options.onProposalRow(index,0,{changesWire:'{"value":{"label":"same"}}'}));
      if(exportFailure)throw primary;
      return {payloads:[]};
    }};
  let retainedInputs;
  Object.assign(managedEffect.controlConstruction, {retainInputs(value) {
    assert.equal(retainedInputs, undefined, 'retain the original capture input once');
    assert.ok(value && typeof value === 'object');
    retainedInputs = value;
  }});
  const run=async()=>{
    const capture=prepareInstalledRowEffectCaptureInputs(ports);
    sourceSet=await capture.sourceExport;
    ports.own(sourceSet);
    return capture;
  };
  return {run,events,children,primary,exportCalls:()=>exportCalls,cleanup:async()=>{
    finish();
    const marker=Object.freeze(new Error('same original prefix cleanup'));
    try{await releaseInstalledRowCapture({children:children[0],releaseInputs,control},marker);}
    catch(cause){if(cause!==marker)throw cause;}
    retireInstalledEffectDependencyOriginal(managedEffect.controlConstruction);
  }};
}

test('original member capture reservation precedes exported proposal rows and retains their prefix until release',async()=>{
  const f=prefixFixture(),result=await f.run();
  assert.deepEqual(f.events,['pin','borrow-0','export']);
  assert.equal(result.proposals[0][0].changesWire,'{"value":{"label":"same"}}');
  assert.equal(result.requestChildren.length,1);
  assert.equal(result.requestChildren[0].prepared.status().pending,true);
  await f.cleanup();
  assert.equal(result.proposals.length,0);
  assert.deepEqual(f.events,['pin','borrow-0','export','retire-0','unpin']);
});

test('partial member prefix refusal retains original sibling and releases pin without a fabricated Source set',async()=>{
  const f=prefixFixture({failBorrowAt:2});
  await assert.rejects(f.run(),error=>error===f.primary);
  assert.deepEqual(f.events,['pin','borrow-0','borrow-1']);
  assert.equal(f.exportCalls(),0);
  assert.equal(f.children[0].length,1);
  await f.cleanup();
  assert.deepEqual(f.events,['pin','borrow-0','borrow-1','retire-0','unpin']);
});

test('failed Source export keeps original capture prefix child pending until enclosing capture ends',async()=>{
  const f=prefixFixture({exportFailure:true});
  await assert.rejects(f.run(),error=>error===f.primary);
  assert.deepEqual(f.events,['pin','borrow-0','export']);
  const child=f.children[0][0].prepared;
  await child.release();
  assert.equal(child.status().pending,true);
  assert.deepEqual(f.events,['pin','borrow-0','export']);
  await f.cleanup();
  assert.deepEqual(f.events,['pin','borrow-0','export','retire-0','unpin']);
});

test('member capture control does not consume a row constructor from the original row bound',async()=>{
  const f=fixture({managed:true});
  // Explicit pre-retained control port, no native capacity or permission
  // claimed. The actual member borrow is covered by the separate prefix case.
  const control=Object.freeze({prepared:Object.freeze({status:()=>({pending:false})})});
  f.requestChildren.push(control);
  const result=await f.run();
  assert.equal(result.rowsOf[0].length,3);
  assert.equal(f.requestChildren.length,4);
  assert.equal(f.requestChildren[0],control);
  assert.equal(f.debits.length,3);
});

test('CREATE inventory consumes the original checked proposal wire before any lossy JS number encoding',()=>{
  const wire='{"state":"present","value":{"wide":9007199254740993}}';
  const value=JSON.parse(wire).value;
  assert.equal(value.wide,9007199254740992);
  const originalIdentity=Object.freeze({content_cid:cid('a'),occurrence:0});
  const moon={clientProgramEffectCreateRowInventory(wires,count){
    assert.deepEqual(wires,[wire]);assert.equal(count,1);
    return {$tag:1,_0:[runtimeTupleFromFields({0:0,1:JSON.stringify(originalIdentity)})]};}};
  const {prepareInstalledCreateRows:prepare}=createInstalledRowEffectCaptureValues(fail);
  const result=prepare(moon,[Object.freeze({changesWire:wire})],
    {maxWireBytes:10000,maxNodes:100,maxDepth:10});
  assert.strictEqual(result.rows[0],result.createRows[0].entry);
  assert.equal(result.rows[0].proposalWire,wire);
  assert.deepEqual(result.rows[0].value,value);
  assert.deepEqual(result.createRows[0].identity,originalIdentity);
});

test('actual managed row loop completes each original workspace before the next constructor while retaining all outputs', async () => {
  const f=fixture({managed:true});
  const result=await f.run();
  assert.deepEqual(f.workspaceEvents,[['begin',0],['complete',0],['begin',1],['complete',1],['begin',2],['complete',2]]);
  assert.equal(f.activeConstructor(),undefined);
  assert.equal(result.rowsOf[0].length,3);
  assert.equal(f.requestChildren.length,3);
  assert.equal(f.settlements.length,0,'workspace completion is not output/child retirement');
  for(const retained of f.requestChildren)await retained.prepared.release();
  assert.deepEqual(f.settlements,f.debits);
});

test('actual managed row loop stops on the same failed constructor and retains its unfinished workspace', async () => {
  const f=fixture({managed:true,constructorFailureAt:2});
  await assert.rejects(f.run(),cause=>cause===undefined);
  assert.deepEqual(f.workspaceEvents,[['begin',0],['complete',0],['begin',1]]);
  assert.equal(f.activeConstructor(),f.debits[1]);
  assert.equal(f.contexts.length,2,'the third constructor must not start after failure');
  assert.equal(f.requestChildren.length,2);
  assert.equal(f.settlements.length,0,'failed original is still owned by original cleanup');
  for(const retained of f.requestChildren)await retained.prepared.release();
  assert.deepEqual(f.settlements,f.debits);
});


function sameControlFrame() {
  const events=[],parent={},prepared={},request={},plan={};let active=false;
  const runtime={clientProgramInstalledEffectManagedOperationPlan:()=>({$tag:1,_0:plan}),
    clientProgramInstalledEffectOperationControlConstructionBegin(p,v,r,selected){assert.deepEqual([p,v,r,selected],[parent,prepared,request,plan]);assert(!active);active=true;events.push('begin');return {$tag:1,_0:undefined};},
    clientProgramInstalledEffectOperationControlConstructionComplete(){assert(active);active=false;events.push('complete');return {$tag:1,_0:undefined};}};
  const run={runtime,value:parent,prepared,request,operationPlan:plan,readPlan:runtime.clientProgramInstalledEffectManagedOperationPlan,closed:false,selecting:false};
  const work=prepareInstalledEffectControlConstruction(run);run.controlConstruction=work;run.retireControlConstruction=work.retire;
  return {work,events,active:()=>active};
}

test('actual CREATE read grant uses its original control frame and returns workspace before physical dispatch', async t => {
  const {gate, scope, subjectCid} = createCheckAccount(t);
  const decision = await gate.authorize('acquisition', scope, {subjectCid});
  const f=sameControlFrame(),selected={kind:'create',resource:'rows'},entry={request:{}},grant={grant:{},scope:{}};
  const site={issueReadGrant(facts){assert.equal(this,site);assert(f.active());assert.equal(facts.decision,decision);f.events.push('grant');return grant;}};
  const owned={check:{operation:'read',resource:'form'},checkRequest(context){assert.equal(context.authorization,grant);assert.equal(context.controlConstruction,f.work);f.events.push('physical');}};
  const check=checkRowsFixture({ownerOf:()=>({owned,site,managedPlanRecipe:{credentialOperations:[]}}),
    readDecision:async()=>decision});
  await check({members:[selected],entries:[[entry]],runInvocationCid:'run',dispatches:['dispatch'],subjectOf:()=> 'subject',
    controlConstruction:f.work,physicalOperations(facts){assert.equal(f.active(),false);assert.equal(facts.originalAuthorization,grant);return facts.invoke({authorization:grant});}});
  assert.deepEqual(f.events,['begin','grant','complete','physical']);assert.equal(f.work.retire(),true);
});

test('ordinary CREATE retains the original Run continuation current fence without a Mapping selection', () => {
  const selected={kind:'create',effectId:'append'},owner={resources:undefined};let reads=0;
  const facts={prepared:{},assertContinuationCurrent(){assert.equal(this,facts);reads++;}};
  const {selectionFence:select}=createInstalledRowEffectRunControls({owners:[],validateOwnerSelections:()=>undefined,ownerOf:member=>{
    assert.equal(member,selected);return owner;},
    selectionChanged:()=>assert.fail('no Mapping selection is being supplied'),
    assertUpdateTargetSelectionMembersCurrent:()=>assert.fail('no Mapping proof from Run current'),
    requireSynchronousEffectResource:value=>value,fail});
  const current=select(facts,[selected],0);
  assert.equal(typeof current,'function');assert.equal(reads,1);
  current();assert.equal(reads,2);
});

test('CREATE continuation namespace follows its original Mapping selection rather than Run current presence', () => {
  const captureNodes=[];
  walk(capture,[],captureNodes);
  const calls=captureNodes.filter(({node})=>node.type==='CallExpression'&&node.callee.name==='continuationOf');
  assert.equal(calls.length,1);
  const selected=calls[0].node.arguments.at(-1);
  const choose=Function('assertCurrent','updateTargetSelections',`return (${captureSource.slice(selected.start,selected.end)});`);
  const owner={},installation={binding:'original'};
  const {continuationOf: wire}=createInstalledRowEffectPreviewContext({
    singular:{profile:{continuation:'legacy',continuationBinding:'binding'},continuationBinding:'original'},
    contractCidOf:()=>cid('a'),ownerOf:()=>owner,installationFacts:actual=>{assert.equal(actual,owner);return installation;}});
  const serialize=selections=>JSON.parse(wire({request:'request',attempt:'attempt'},
    {programId:'program',stageId:'stage',stageIndex:0},[{kind:'create',effectId:'append'}],['dispatch'],choose(()=>{},selections)));
  const ordinary=serialize(undefined);
  assert.equal(Object.hasOwn(ordinary,'stage_index'),false);
  assert.equal(Object.hasOwn(ordinary.members[0],'installation'),false);
  const mapped=serialize([{}]);assert.equal(mapped.stage_index,0);assert.deepEqual(mapped.members[0].installation,installation);
});

test('Run continuation current cannot replace an original Mapping selection current assertion', () => {
  const prepared={},selection={},selections=[selection];let asserted=0;
  const member={kind:'update',stageIndex:0,effectId:'edit',mapping:{target:'target',mappingRef:'mapping',mappingCid:'cid'}};
  const facts={prepared,updateTargetSelections:selections,assertContinuationCurrent(){assert.fail('Run current is not Mapping current');},
    assertUpdateSelectionCurrent(){assert.equal(this,facts);asserted++;}};
  const {selectionFence:select}=createInstalledRowEffectRunControls({owners:[],validateOwnerSelections:(_owners,original,p)=>{
    assert.equal(original,selections);assert.equal(p,prepared);return original;},ownerOf:()=>({resources:undefined}),
    requireSynchronousEffectResource:value=>value,
    assertUpdateTargetSelectionMembersCurrent:(original,members,p)=>{assert.equal(original,selections);assert.equal(p,prepared);
      assert.deepEqual(members,[{stage_index:0,effect_id:'edit',target_ref:'target',mapping_ref:'mapping',mapping_cid:'cid'}]);},
    selectionChanged:()=>fail('MissingOriginalMappingCurrent'),fail});
  const current=select(facts,[member],0,selections);current();assert.equal(asserted,2);
  assert.throws(()=>select({...facts,assertUpdateSelectionCurrent:undefined},[member],0,selections),{code:'MissingOriginalMappingCurrent'});
});

test('actual Effect execution retains its original cancellation read and avoids a duplicate resumed read', async () => {
  const text=await readFile(new URL('./embedded-local.mjs',import.meta.url),'utf8');
  const found=[];
  const walk=node=>{if(!node||typeof node!=='object')return;
    if(node.type==='VariableDeclarator'&&node.id.name==='executeEffectComputation')found.push(node.init);
    for(const value of Object.values(node))if(Array.isArray(value))value.forEach(walk);else walk(value);};
  walk(parse(text,{ecmaVersion:'latest',sourceType:'module'}));assert.equal(found.length,1);
  const body=found[0].body,cut=body.body.find(n=>n.type==='VariableDeclaration'&&n.declarations.some(d=>d.id.name==='readResume'));
  assert(cut);
  const prepare=Function('journal','moon','control','clientOperationError','facts','sourceResume','targetResume','modelResume',
    text.slice(body.start+1,cut.start)+'return {facts,assertContinuationCurrent};');
  const ref={},moon={},control={};let captures=0,reads=0,cancelled=false;
  const journal={observeRunCancellation(r,m,c){assert.equal(this,journal);assert.deepEqual([r,m,c],[ref,moon,control]);captures++;
    return ()=>{reads++;return {cancellationRequested:cancelled};};}};
  const error=code=>Object.assign(new Error(code),{code});
  const warm=prepare(journal,moon,control,error,{ref});assert.equal(captures,1);
  warm.assertContinuationCurrent();assert.equal(reads,1);
  cancelled=true;assert.throws(()=>warm.assertContinuationCurrent(),{code:'ClientRunCancellationRequested'});
  assert.equal(reads,2);
  let resumed=0;const originalResume={assertCurrent(){assert.equal(this,originalResume);resumed++;}};
  const active=prepare(journal,moon,control,error,{ref},originalResume);
  active.assertContinuationCurrent();assert.equal(resumed,1);assert.equal(reads,2);
});

test('actual target authorization retains one bounded original grant in its selected control frame', async t => {
  const recipeOf = () => ({credentialOperations: [{phase: 'capture-target'}]});
  for (const rowCount of [2, 7]) {
    const f = sameControlFrame(), member = {resource: 'rows'}, decision = {action: 'dispatch'};
    const grant = {grant: {}, scope: {}}, limits = [];
    let decisions = 0, progress = 0, current = true;
    const site = {issueReadGrant(facts) {
      assert.equal(this, site); assert(f.active()); assert.equal(facts.decision, decision);
      f.events.push('grant'); limits.push(facts.maxUses); return grant;
    }};
    const ownerOf = () => ({connection: 'connection', authorization: {authorize: async () => {
      decisions++; return decision;
    }}, owned: {targetRead: {operation: 'read'}}, site});
    const decide = createInstalledRowEffectTargetAuthorization({
      ownerOf, targetPlanOf: (_member, owner) => {assert.equal(owner.managedTargetPlanRecipes, undefined);},
      recipeOf, fail,
    });
    const read = await decide({member, runInvocationCid: 'run', dispatchRequestCid: 'dispatch',
      subjectCid: 'subject', rowCount, controlConstruction: f.work, assertCurrent() {
        progress++;
        if (!current) throw Error('OriginalRunCancelled');
      }});
    const uses = [];
    for (let row = 0; row < rowCount; row++) {
      const authorization = await read.authorizationForRow(row);
      assert.equal(authorization.grant, grant.grant);
      uses.push(authorization.useId);
    }
    t.diagnostic(JSON.stringify({rows: rowCount, decisions, grantLimits: limits, progress}));
    assert.equal(decisions, 1);
    assert.deepEqual(limits, [rowCount]);
    assert.equal(progress, rowCount + 2);
    assert.equal(new Set(uses).size, rowCount);
    await assert.rejects(read.authorizationForRow(0), {code: 'ForeignInstalledEffectReadChild'});
    current = false;
    await assert.rejects(read.authorizationForRow(rowCount), /OriginalRunCancelled/u);
    assert.deepEqual(f.events, ['begin', 'grant', 'complete']);
    assert.equal(f.work.retire(), true);
  }
});

test('reusing the target grant still checks the original Checkpoint before the next physical use', async () => {
  const f = sameControlFrame(), member = {resource: 'rows'}, decision = {action: 'dispatch'}, approval = {};
  let grants = 0, reads = 0, current = true;
  const site = {
    issueReadGrant(facts) {
      assert.equal(facts.decision, approval);
      assert(f.active());
      grants++;
      return {grant: {}, scope: {}};
    },
    assertEffectTargetReadCurrent(original) {
      assert.equal(this, site);
      assert.equal(original, approval);
      assert(f.active());
      if (!current) throw Error('OriginalCheckpointClosed');
    },
  };
  const ownerOf = () => ({connection: 'connection', site,
    authorization: {authorize: () => assert.fail('Checkpoint owns this decision')},
    owned: {targetRead: {operation: 'read'}, admitTargetReadApproval(facts) {
      assert.deepEqual(facts, {member, decision});
      return approval;
    }}});
  const decide = createInstalledRowEffectTargetAuthorization({
    ownerOf, targetPlanOf: () => undefined,
    recipeOf: () => ({credentialOperations: [{phase: 'capture-target'}]}), fail,
  });
  const read = await decide({member, rowCount: 3, runInvocationCid: 'run',
    dispatchRequestCid: 'dispatch', subjectCid: 'subject', controlConstruction: f.work,
    targetReads: {authorize() {reads++; return decision;}}});
  const first = await read.authorizationForRow(0);
  assert.equal((await read.authorizationForRow(1)).grant, first.grant);
  current = false;
  await assert.rejects(read.authorizationForRow(2), /OriginalCheckpointClosed/u);
  assert.deepEqual({reads, grants}, {reads: 1, grants: 1});
});

test('a Checkpoint target read refuses a Site without an original currency callback before granting any row', async () => {
  const member = {resource: 'rows'};
  const ownerOf = () => ({connection: 'connection',
    authorization: {authorize: () => assert.fail('Checkpoint owns this decision')},
    site: {issueReadGrant: () => assert.fail('No grant may be issued')},
    owned: {targetRead: {operation: 'read'}, admitTargetReadApproval: () => ({})}});
  const decide = createInstalledRowEffectTargetAuthorization({
    ownerOf, targetPlanOf: () => undefined, recipeOf: recipePort(ownerOf), fail,
  });
  await assert.rejects(decide({member, rowCount: 2, runInvocationCid: 'run',
    dispatchRequestCid: 'dispatch', subjectCid: 'subject',
    targetReads: {authorize: () => ({action: 'dispatch'})}}),
  {code: 'InstalledRowEffectTargetReadApprovalNotAdmitted'});
});

test('actual managed row loop composes the original owned request child without replacing its factory', async () => {
  const f = fixture({managed: true}); let cleanup = false, factories = 0, prepares = 0;
  f.owned.prepareRequestChild = context => {
    factories++;
    const result = f.owned.prepareRequest(context);
    return {prepare() {prepares++; return result;}, release: () => cleanup,
      retry: () => cleanup, status: () => ({pending: !cleanup})};
  };
  await f.run();
  assert.equal(factories, 3); assert.equal(prepares, 3);
  assert.deepEqual(f.workspaceEvents, [['begin',0],['complete',0],['begin',1],['complete',1],['begin',2],['complete',2]]);
  for (const retained of f.requestChildren) await retained.prepared.release();
  assert.equal(f.settlements.length, 0);
  cleanup = true;
  for (const retained of f.requestChildren) await retained.prepared.retry();
  assert.deepEqual(f.settlements, f.debits);
  assert.equal(factories, 3, 'cleanup never invokes another request factory');
});

// Actual original dispatcher/target-read constructors; permission, Core
// reservation and provider IO remain explicit ports in this source component.
test('managed Salesforce read handoff retains exact issuer originals across member metadata and row target phases', async () => {
  const member = {kind: 'update', memberIndex: 0, effectId: 'save', resource: 'Account'};
  const grant = Object.freeze({grant: {}, scope: {operation: 'salesforce:record:observe'}});
  const decision = {action: 'dispatch'}, approval = {}, credential = {}, calls = [];
  const target = {id: 'original'}, versionCid = cid('a'), current = {};
  const selectedRecipe = captureInstalledEffectPlanRecipe(Object.freeze({
    memberOperations: Object.freeze([Object.freeze({operation: 'describe', extent: {}})]),
    rowOperations: Object.freeze([Object.freeze({operation: 'observe', extent: {}}),
      Object.freeze({operation: 'write', extent: {}})]),
    credentialOperations: Object.freeze([
      Object.freeze({phase: 'capture-describe', perRow: false, operationIndex: 0, maxRequestBytes: 128, maxResponseBytes: 64}),
      Object.freeze({phase: 'capture-target', perRow: true, operationIndex: 0, maxRequestBytes: 128, maxResponseBytes: 64}),
      Object.freeze({phase: 'write', operationIndex: 1, maxRequestBytes: 128, maxResponseBytes: 64}),
    ])}), 3);
  const site = {credential,
    assertEffectTargetReadCurrent(original) {assert.strictEqual(original, approval);},
    issueReadGrant(facts) {
      assert.equal(facts.operation, 'observe'); assert.strictEqual(facts.decision, approval);
      return grant;
    }};
  let consumed, originalEnvelope;
  const owned = {targetRead: {operation: 'observe'}, admitTargetReadApproval: () => approval,
    describe: options => options.readChild(grant, {grant: grant.grant, useId: 'metadata-use',
      maxResponseBytes: 32, operations: new Map()}),
    async observeTargets(options) {
      originalEnvelope = await options.authorizationForRow(0);
      consumed = options.readChild;
      await options.readChild(originalEnvelope, {grant: grant.grant, useId: originalEnvelope.useId,
        maxResponseBytes: 16, operations: new Map()}, 0);
      return [{identity: target, versionCid, before: {Name: 'before'}}];
    }};
  const owner = {connection: 'crm', site, owned, managedPlanRecipe: selectedRecipe};
  const ownerOf = original => {assert.strictEqual(original, member); return owner;};
  const recipeOf = expression('recipeOf', {ownerOf, controlRecipes: new Map([[selectedRecipe, selectedRecipe]])});
  const physicalOperations = facts => {
    assert.strictEqual(facts.originalAuthorization, grant);
    assert.strictEqual(facts.site, site);
    assert.strictEqual(facts.member, member);
    assert.equal(facts.rowIndex, 0);
    assert.equal(facts.runInvocationCid, 'run');
    assert.equal(facts.dispatchRequestCid, 'dispatch');
    calls.push([facts.phase, facts.purpose, facts.maxResponseBytes]);
    return facts.invoke({authorization: {...grant, useId: facts.useId}, credential: {binding: credential},
      callResource(input) {
        assert.strictEqual(input.grant, grant.grant);
        assert.strictEqual(input.binding, credential);
        assert.equal(input.maxRequestBytes, 128);
        return current;
      }});
  };
  const {describeMember: describe, observeRows: observe} = readPorts(ownerOf, () => ({}), recipeOf);
  assert.strictEqual(await describe({member, runInvocationCid: 'run', dispatchRequestCid: 'dispatch',
    physicalOperations, operationPhase: 'capture', label: 'original', assertCurrent() {}}), current);
  const decide = createInstalledRowEffectTargetAuthorization({
    ownerOf, recipeOf, fail, targetPlanOf: (_member, owner) => {assert.equal(owner.managedTargetPlanRecipes, undefined);},
  });
  const read = await decide({member, runInvocationCid: 'run', dispatchRequestCid: 'dispatch', subjectCid: 'subject',
    rowCount: 1, targetReads: {authorize: () => decision}});
  const observed = await observe({member, entries: [{target}], current, read, physicalOperations,
    operationPhase: 'capture', runInvocationCid: 'run', dispatchRequestCid: 'dispatch'});
  assert.deepEqual(observed, [{identity: target, state: 'present', versionCid, before: {Name: 'before'}}]);
  assert.deepEqual(calls, [['capture-describe', 'read', 32], ['capture-target', 'target-read', 16]]);
  assert.throws(() => consumed(originalEnvelope, {}, 0), {code: 'ForeignInstalledEffectReadChild'});
  assert.equal(calls.length, 2, 'consumed original never grants another operation');
});

function recoveredConstructorFixture({refuseSecond = false, failure = false, capturedAlready = false, pendingRetire = false, input = false, inputRefusal = false} = {}) {
  const parent = {}, prepared = {}, request = {}, plan = {}, events = [], children = [];
  const members = [{memberIndex: 0}, {memberIndex: 1}], active = new Set(), tokens = [];
  let aliasesRetired = false, constructions = 0, retirePending = pendingRetire, controlDepth = 0;
  const inputError = new Error('same original member input refused');
  const owners = [{}, {}], inputExtents = [{}, {}];
  const original = Object.freeze({entries: Object.freeze([[], []]), currents: Object.freeze([{}, {}])});
  const runtime = {
    clientProgramInstalledEffectManagedOperationPlan: () => ({$tag: 1, _0: plan}),
    clientProgramInstalledEffectOperationConstructionRetain(p, v, r, selected, member, perRow, slot, row, operation) {
      assert.deepEqual([p, v, r, selected], [parent, prepared, request, plan]);
      if (capturedAlready && slot === 0) fail('AlreadyBound');
      assert.deepEqual([perRow, slot, row, operation], [false, 1, 0, 'capture']);
      events.push(`retain-${member}`);
      if (refuseSecond && member === 1) throw undefined;
      const token = {member};tokens.push(token);return {$tag: 1, _0: token};
    },
    clientProgramInstalledEffectOperationConstructionBegin(token) {
      assert.equal(tokens.length, 2, 'every original member is retained before any constructor');
      active.add(token.member);events.push(`begin-${token.member}`);return {$tag: 1, _0: undefined};
    },
    clientProgramInstalledEffectOperationInputBegin(token, selected) {
      assert.equal(tokens.length, 2, 'all original members precede selecting any input');
      assert.strictEqual(selected, inputExtents[token.member]);
      if (inputRefusal && token.member === 1) throw inputError;
      active.add(token.member);events.push(`input-${token.member}`);
      return {$tag: 1, _0: undefined};
    },
    clientProgramInstalledEffectOperationConstructionComplete(token) {
      assert(active.has(token.member));active.delete(token.member);events.push(`complete-${token.member}`);
      return {$tag: 1, _0: undefined};
    },
    clientProgramInstalledEffectOperationRetire(token, acknowledgement) {
      assert.equal(acknowledgement, true);assert(aliasesRetired);
      events.push(`retire-${token.member}`);return {$tag: 1, _0: !retirePending};
    },
  };
  const run = {runtime, value: parent, prepared, request, operationPlan: plan,
    controlConstruction: (receiver, method, args) => {
      controlDepth++;
      try {return Reflect.apply(method, receiver, args);} finally {controlDepth--;}
    },
    readPlan: runtime.clientProgramInstalledEffectManagedOperationPlan};
  const recipe = {captureConstruction: {operationIndex: 0}, recoveryConstruction: {operationIndex: 1,
    ...(input ? {inputExtent(wire, recovery, memberIndex) {
      assert(controlDepth > 0, 'same original control backs the member scan before input selection');
      assert.equal(wire, facts.previewWire); assert.strictEqual(recovery, facts.durable.connectorRecovery);
      assert.strictEqual(members[memberIndex].memberIndex, memberIndex);
      events.push(`select-${memberIndex}`); return inputExtents[memberIndex];
    }} : {})}, memberOperations: [{operation: 'capture'}, {operation: 'capture'}]};
  const facts = {members, body: {}, durable: {connectorRecovery: []}, recorded: {}, previewWire: 'unchanged', runInvocationCid: 'run', dispatches: ['a', 'b']};
  const actual = createInstalledRowEffectRecoveryBacking({moon: runtime, recipeOf: () => recipe, fail,
    ownerOf: member => owners[member.memberIndex], sameValue: same,
    validateRecoveredEntries(input, entries) {assert.strictEqual(input.body, facts.body);assert.strictEqual(entries, original.entries);events.push('recheck');},
    prepareInstalledEffectRequestChild,
    recoveredEntries(input) {
      assert.strictEqual(input.body, facts.body);assert.strictEqual(input.members, members);
      assert.deepEqual([...active], [0, 1]);constructions++;events.push('rebuild');
      if (failure) throw undefined;
      return original;
    }});
  const invoke = () => actual({...facts, managedEffect: run, requestChildren: children,
    retireRequestAliases: () => aliasesRetired, assertCurrent() {}});
  return {invoke, original, events, children, run, facts, inputError, constructions: () => constructions,
    retire() {aliasesRetired = true;}, finalRetire() {return run.recoveredRequestInput.retire();},
    allowRetire() {retirePending = false;}};
}

test('cold observed member refusal keeps the original failed prefix and all alias retirement duties', () => {
  const f = recoveredConstructorFixture({input: true, inputRefusal: true});
  assert.throws(f.invoke, cause => cause === f.inputError);
  assert.equal(f.constructions(), 0);
  assert.equal(f.run.recoveredRequestInput.children.length, 2);
  assert(!f.events.some(event => event.startsWith('retire-')));
  assert.throws(f.invoke, cause => cause === f.inputError);
  f.retire();assert.equal(f.finalRetire(), true);
  assert.equal(f.run.recoveredRequestInput.children.length, 0);
});

test('cold request rebuilding enters every same-Plan member workspace before the single original provider constructor', async () => {
  const f = recoveredConstructorFixture();
  assert.strictEqual(f.invoke(), f.original);
  assert.equal(f.constructions(), 1);
  assert.deepEqual(f.events, ['retain-0', 'retain-1', 'begin-0', 'begin-1', 'rebuild', 'complete-1', 'complete-0']);
  for (const child of f.children) {await child.prepared.release();assert.equal(child.prepared.status().pending, true);}
  f.retire();
  for (const child of f.children) {await child.prepared.retry();assert.equal(child.prepared.status().pending, false);}
  assert.equal(f.finalRetire(), true);
  assert.deepEqual(f.events.slice(-2), ['retire-0', 'retire-1']);
});

test('cold member reservation refusal preserves the exact undefined cause before any provider reconstruction', async () => {
  const f = recoveredConstructorFixture({refuseSecond: true});
  let caught = false;
  try {f.invoke();} catch (error) {caught = true;assert.strictEqual(error, undefined);}
  assert(caught);assert.equal(f.constructions(), 0);
  assert.deepEqual(f.events, ['retain-0', 'retain-1']);assert.equal(f.children.length, 0);
  assert.equal(f.run.recoveredRequestInput.children.length, 1);
  f.retire();assert.equal(f.finalRetire(), true);
  assert.equal(f.run.recoveredRequestInput.children.length, 0);
});

test('cold provider constructor failure retains every original member prefix until the same alias retirement', async () => {
  const f = recoveredConstructorFixture({failure: true});
  let caught = false;
  try {f.invoke();} catch (error) {caught = true;assert.strictEqual(error, undefined);}
  assert(caught);assert.equal(f.constructions(), 1);
  assert.deepEqual(f.events, ['retain-0', 'retain-1', 'begin-0', 'begin-1', 'rebuild']);
  for (const child of f.children) {await child.prepared.release();assert.equal(child.prepared.status().pending, true);}
  f.retire();
  for (const child of f.children) {await child.prepared.retry();assert.equal(child.prepared.status().pending, false);}
  assert.equal(f.finalRetire(), true);
  assert.deepEqual(f.events.slice(-2), ['retire-0', 'retire-1']);
});


test('hot continuation preserves spent capture slots and uses its original distinct recovery construction', async () => {
  const f = recoveredConstructorFixture({capturedAlready: true});
  assert.strictEqual(f.invoke(), f.original);
  assert.equal(f.constructions(), 1);
  assert.deepEqual(f.events, ['retain-0', 'retain-1', 'begin-0', 'begin-1', 'rebuild', 'complete-1', 'complete-0']);
  for (const child of f.children) {await child.prepared.release();assert.equal(child.prepared.status().pending, true);}
  f.retire();
  for (const child of f.children) {await child.prepared.retry();assert.equal(child.prepared.status().pending, false);}
  assert.equal(f.finalRetire(), true);
});

test('hot reconciliation borrows the same still-backed recovery requests without spending another constructor', async () => {
  const f = recoveredConstructorFixture();
  assert.strictEqual(f.invoke(), f.original);
  assert.equal(f.finalRetire(), false, 'active stage still borrows the request body');
  f.retire();await f.children[0].prepared.release();
  assert.equal(f.run.recoveredRequestInput.borrowers, 0);
  assert(!f.events.some(value => value.startsWith('retire-')), 'stage close keeps actual body backing');
  assert.strictEqual(f.invoke(), f.original);
  assert.equal(f.constructions(), 1);
  assert.equal(f.events.filter(value => value.startsWith('retain-')).length, 2);
  assert.equal(f.events.filter(value => value === 'recheck').length, 1);
  assert.equal(f.finalRetire(), false);
  await f.children[1].prepared.release();
  assert.equal(f.finalRetire(), true);
  assert.equal(f.run.recoveredRequestInput.result, undefined);
  assert.equal(f.run.recoveredRequestInput.children.length, 0);
  assert.throws(f.invoke, {code: 'InstalledEffectRecoveryInputRetired'});
});

test('hot recovery input refuses copied Preview and retains a pending original child without another constructor', async () => {
  const f = recoveredConstructorFixture({pendingRetire: true});
  f.invoke();f.retire();await f.children[0].prepared.release();
  f.facts.body = {};
  assert.throws(f.invoke, {code: 'ForeignInstalledRowEffectRequest'});
  assert.equal(f.constructions(), 1);
  assert.equal(f.finalRetire(), false);
  assert.equal(f.run.recoveredRequestInput.result, undefined, 'aliases are cut before the first child settlement');
  assert.throws(f.invoke, {code: 'InstalledEffectRecoveryInputRetired'});
  f.allowRetire();assert.equal(f.finalRetire(), true);
  assert.equal(f.events.filter(value => value.startsWith('retain-')).length, 2);
});

test('failed recovery constructor keeps its exact primary and cannot rebuild on hot observation', () => {
  const f = recoveredConstructorFixture({failure: true});
  let caught = 0;
  for(let i=0;i<2;i++)try{f.invoke();}catch(error){caught++;assert.strictEqual(error,undefined);}
  assert.equal(caught, 2);assert.equal(f.constructions(), 1);
  f.retire();assert.equal(f.finalRetire(), true);
});

test('hot recovery refuses an overlapping stage borrow without granting another constructor or lease', () => {
  const f=recoveredConstructorFixture();f.invoke();
  assert.throws(f.invoke,{code:'InstalledEffectRecoveryInputBorrowed'});
  assert.equal(f.run.recoveredRequestInput.borrowers,1);
  assert.equal(f.constructions(),1);
  assert.equal(f.children.length,1);
});

test('hot recovery checks the original live parent after closed or replaced Request custody', async () => {
  for(const changed of ['closed','request']) {
    const f=recoveredConstructorFixture();f.invoke();f.retire();await f.children[0].prepared.release();
    if(changed==='closed')f.run.closed=true;else f.run.request={};
    assert.throws(f.invoke,{code:'ForeignInstalledEffectManagedRun'});
    assert.equal(f.run.recoveredRequestInput.borrowers,0);assert.equal(f.constructions(),1);
  }
});


test('cold reconstruction selects each actual saved member input before that same constructor starts', async () => {
  const f = recoveredConstructorFixture({input: true});
  assert.strictEqual(f.invoke(), f.original);
  assert.equal(f.constructions(), 1);
  assert.deepEqual(f.events, ['retain-0', 'retain-1', 'select-0', 'input-0',
    'select-1', 'input-1', 'rebuild', 'complete-1', 'complete-0']);
  f.retire();
  for (const child of f.children) await child.prepared.release();
  assert.equal(f.finalRetire(), true);
  assert.deepEqual(f.events.slice(-2), ['retire-0', 'retire-1']);
});


test('managed request projection forwards the same completed original row and constructor coordinates', async () => {
  const f = fixture({managed: true, controlFrame: true, requestProjection: true});
  const result = await f.run();
  assert.equal(f.projections(), 3);assert.equal(f.debits.length, 3);
  assert.deepEqual(f.workspaceEvents, [
    ['begin', 0], ['complete', 0], ['project', 0],
    ['begin', 1], ['complete', 1], ['project', 1],
    ['begin', 2], ['complete', 2], ['project', 2],
  ]);
  result.rowsOf[0].forEach((row, index) => assert.strictEqual(row.entry.value, f.contexts[index].value));
  for (const retained of f.requestChildren) await retained.prepared.release();
  assert.deepEqual(f.settlements, f.debits);
});

// These actual bridge tests use explicit Ledger/provider ports. They establish
// alias custody and refusal ordering, not a grant or a physical Run admission.
const originalClaim = () => ({scope: {}, locator: {}, key: {}, basis: {},
  intentFingerprintCid: cid('4'), canonicalRequestCid: cid('5')});

test('claimed response keeps exact opaque originals across its physical await and projection', async () => {
  const claim = originalClaim(), original = {...claim}, events = [];
  let proceed, entered;
  const gate = new Promise(resolve => {proceed = resolve;});
  const started = new Promise(resolve => {entered = resolve;});
  const dispatching = {}, bytes = Buffer.from('{}'), response = {};
  let flightClaim;
  const ledger = {
    claimDispatch(value) {assert(Object.isFrozen(value)); assert.notStrictEqual(value, claim);
      for (const key of Object.keys(original)) assert.strictEqual(value[key], original[key]);
      events.push('claim'); return {claimed: true, dispatching};},
    beginPhysicalFlight(value, owned) {assert.strictEqual(value, dispatching); flightClaim = owned; events.push('flight');
      return () => events.push('end');},
    recordResponse(value) {assert.strictEqual(value.scope, original.scope);
      assert.strictEqual(flightClaim.basis, original.basis); assert.strictEqual(value.responseBytes, bytes);
      assert.strictEqual(value.locator, original.locator); assert.strictEqual(value.key, original.key);
      assert.equal(value.canonicalRequestCid, original.canonicalRequestCid);
      events.push('store'); return {response};},
  };
  const operation = captureClaimedEffectResponse({ledger, claim, requestCid: claim.canonicalRequestCid,
    async execute() {events.push('send'); entered(); await gate;
      return {observation: {useCid: 'original-use', statusCode: 200, body: bytes}};},
    projectStored(value) {assert.strictEqual(value, response); events.push('project'); return 'projected';}});
  await started; claim.scope = {}; claim.basis = {}; claim.canonicalRequestCid = cid('6');
  assert.deepEqual(events, ['claim', 'flight', 'send']);
  proceed(); assert.equal((await operation).physical, 'projected');
  assert.deepEqual(events, ['claim', 'flight', 'send', 'end', 'store', 'project']);
});

test('an existing possible dispatch never enters another physical occurrence', async () => {
  const claim = originalClaim(), ownership = {claimed: false}; let claims = 0;
  const forbidden = () => assert.fail('A possible dispatch must be reconciled without another send');
  const result = await captureClaimedEffectResponse({claim, requestCid: claim.canonicalRequestCid,
    ledger: {claimDispatch(value) {claims++; assert.strictEqual(value.key, claim.key); return ownership;},
      beginPhysicalFlight: forbidden, recordResponse: forbidden}, execute: forbidden, projectStored: forbidden});
  assert.equal(result.claimed, false); assert.strictEqual(result.ownership, ownership); assert.equal(claims, 1);
});

test('a failed pre-write provider occurrence keeps its exact primary and possible dispatch', async () => {
  const claim = originalClaim(), primary = new Error('original Form check refused'), events = [];
  const ledger = {claimDispatch() {events.push('claim'); return {claimed: true, dispatching: {}};},
    beginPhysicalFlight() {events.push('flight'); return () => events.push('end');},
    recordResponse() {assert.fail('No physical response was observed');}};
  await assert.rejects(captureClaimedEffectResponse({ledger, claim, requestCid: claim.canonicalRequestCid,
    execute() {events.push('provider-check'); throw primary;},
    projectStored() {assert.fail('A refused check has no response projection');}}), error => error === primary);
  assert.deepEqual(events, ['claim', 'flight', 'provider-check', 'end']);
});

test('durable response precedes projection in the same original construction frame', async () => {
  const claim = originalClaim(), f = sameControlFrame(), response = {}, bytes = Buffer.from('{}');
  const receiver = {project(value) {assert.strictEqual(this, receiver); assert.strictEqual(value, response);
    assert(f.active()); f.events.push('project'); return 'original projection';}};
  const ledger = {claimDispatch() {f.events.push('claim'); return {claimed: true, dispatching: {}};},
    beginPhysicalFlight() {return () => f.events.push('end');},
    recordResponse() {f.events.push('store'); return {response};}};
  const result = await captureClaimedEffectResponse({ledger, claim, requestCid: claim.canonicalRequestCid,
    execute() {f.events.push('send'); return {observation: {useCid: 'original', statusCode: 200, body: bytes}};},
    projectStored: value => f.work(receiver, receiver.project, [value])});
  assert.equal(result.physical, 'original projection');
  assert.deepEqual(f.events, ['claim', 'send', 'end', 'store', 'begin', 'project', 'complete']);
  assert.equal(f.work.retire(), true);
});

async function actualLedgerFamilyFixture(t) {
  const root = await mkdtemp(join(tmpdir(), 'actql-ledger-family-owner-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const identity = {}, scope = {}, result = {}, calls = [];
  let receiver, selectedMethod, refusal;
  const moon = {strategyRemoteManagedOutputEvidenceKind: () => 'explicit-unused',
    strategyEffectLogicalRequestScope: () => ({$tag: 1, _0: scope}),
    strategyEffectLogicalRequestScopeCid: value => {assert.strictEqual(value, scope); return cid('8');},
    clientRequestAuthorityScopeCid: value => {assert.strictEqual(value, identity); return cid('8');},
    clientRequestCallerId: value => {assert.strictEqual(value, identity); return 'original';}};
  // Stop at the actual constructor frame. These ports do not pretend to admit
  // a Preview or claims; actual Core Ledger tests cover semantic ownership.
  const construction = (owner, method, args) => {
    assert.strictEqual(owner, receiver); assert.strictEqual(method, selectedMethod);
    calls.push({kind: 'generic', args}); return result;
  };
  construction.ledgerOpen = (actual, owner, method, args) => {
    assert.equal(actual, root); assert.equal(owner, undefined); return Reflect.apply(method, owner, args);
  };
  construction.ledgerFamily = (owner, method, args, counts, ...policy) => {
    receiver ??= owner; selectedMethod ??= method;
    assert.strictEqual(owner, receiver); assert.strictEqual(method, selectedMethod);
    assert(Object.isFrozen(counts)); assert.deepEqual(counts, [2]);
    assert.deepEqual(policy, [100000, 4096, 64, 4]);
    calls.push({kind: 'family', args}); if (refusal !== undefined) throw refusal; return result;
  };
  const ledger = openInstalledEffectLedger(moon, root, identity, 4096, 65536, construction);
  t.after(() => ledger.close());
  const claims = Object.freeze([Object.freeze(originalClaim()), Object.freeze(originalClaim())]);
  const members = Object.freeze([Object.freeze({claims})]);
  return {ledger, members, calls, result, captured: {}, refuse(value) {refusal = value;}};
}

test('actual Ledger owner selects its bounded frozen family before the original constructor', async t => {
  const f = await actualLedgerFamilyFixture(t);
  assert.strictEqual(f.ledger.prepareCapturedSetIntents(f.captured, f.members, 100), f.result);
  assert.deepEqual(f.calls.map(value => value.kind), ['family']);
  assert.strictEqual(f.calls[0].args[0], f.captured); assert.strictEqual(f.calls[0].args[1], f.members);
});

test('actual Ledger family refusal preserves primary and mutable callers keep the generic frame', async t => {
  const f = await actualLedgerFamilyFixture(t), primary = new Error('same original family refused');
  f.refuse(primary);
  assert.throws(() => f.ledger.prepareCapturedSetIntents(f.captured, f.members, 100), error => error === primary);
  const mutable = [...f.members];
  assert.strictEqual(f.ledger.prepareCapturedSetIntents(f.captured, mutable, 100), f.result);
  assert.equal(Object.isFrozen(mutable), false);
  assert.deepEqual(f.calls.map(value => value.kind), ['family', 'generic']);
  assert.strictEqual(f.calls[1].args[1], mutable);
});

test('Node target refresh reads A before taking a single current decision for B', async () => {
  const members = ['A', 'B'].map((resource, memberIndex) => ({
    memberIndex, resource, kind: 'update', mapping: {},
  }));
  const selected = [['a1', 'a2'], ['b1']];
  const entries = selected.map(rows => rows.map(target => ({target})));
  const previewRows = selected.map(rows => rows.map(target => ({row_preview_cid: target,
    before: {state: 'present'}})));
  const events = [];
  let bAllowed = true;
  const owners = members.map(member => ({
    connection: 'same-original-site',
    installed: [member.mapping],
    authorization: {async authorize(boundary, tuple) {
      assert.equal(boundary, 'acquisition');
      assert.equal(tuple.resource, member.resource);
      const action = member.resource === 'A' || bAllowed ? 'dispatch' : 'deny';
      events.push(['decision', member.resource, action]);
      return {action};
    }},
    site: {issueReadGrant: facts => {assert.equal(facts.decision.action, 'dispatch'); return {}; }},
    owned: {
      targetRead: {operation: 'observe'},
      async observeTargets({entries: rows, authorizationForRow}) {
        const observed = [];
        for (const [index, row] of rows.entries()) {
          await authorizationForRow(index);
          events.push(['physical read', member.resource, row.target]);
          observed.push({identity: row.target, versionCid: cid('a'), before: {id: row.target}});
          if (row.target === 'a2') {
            bAllowed = false;
            events.push(['revoke', 'B']);
          }
        }
        return observed;
      },
    },
  }));
  const ownerOf = member => owners[member.memberIndex];
  const decideTargetRead = createInstalledRowEffectTargetAuthorization({
    ownerOf, targetPlanOf: () => undefined, recipeOf: () => undefined, fail,
  });
  const route = routeFixture({ownerOf, fail, guarded: () => true, decideTargetRead,
    checkRows: unusedReadPort, admitCapability: unusedReadPort, routeOf: unusedReadPort})({
    members, entries, previewRows, runInvocationCid: 'run', dispatches: ['a', 'b'], subjectCid: 'subject',
  });
  await assert.rejects(route.current({preflight: {observedRows: selected.flat()}}),
    {code: 'InstalledRowEffectCheckNotAuthorized', action: 'deny'});
  assert.deepEqual(events, [
    ['decision', 'A', 'dispatch'], ['physical read', 'A', 'a1'], ['physical read', 'A', 'a2'],
    ['revoke', 'B'], ['decision', 'B', 'deny'],
  ]);
});
