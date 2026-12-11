import {publicationOriginalFixture} from './fixtures/local-publication-original.mjs';
import {createClientDispatchCleanup, matchesSettledDispatchExecution,
  retainDispatchPreparationHost, releaseDispatchPreparationHost}
  from './client-dispatch-cleanup.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
import {createHostObservationConnection, installHostObservation} from '../host-common/observation.mjs';
import {fileURLToPath} from 'node:url';
import {installNodeClientDispatchOwner,
  observeNodeRestoredLocalStop as observeRestoredLocal} from './client-dispatch-owner.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {CapturedRunPublicationError} from './entry.mjs';

// This boundary uses the actual owner and Result guard, not a copied catch.
async function observeActualDispatchFailure(failure, {afterInstall, observerThrows = false, closeFailure} = {}) {
  const records = [], stopped = [];
  let closes = 0, cleanups = 0;
  const owner = installNodeClientDispatchOwner({observed(name, detail) {
    if (name === 'dispatch_failed') records.push(detail);
    if (observerThrows) throw new Error('OptionalObserverRefusal');
  }});
  afterInstall?.();
  const physical = {async close() {closes++; if (closeFailure !== undefined) throw closeFailure;}, cleanup() {cleanups++; return true;},
    cleanupPending: () => false};
  const ref = {runDefinitionCid: 'actual-dispatch-diagnostic'};
  const operation = owner.track(ref, {run({beginPhysicalWork, retainExecution}) {
    beginPhysicalWork(); retainExecution(physical); throw failure;
  }, observeStopped: outcome => stopped.push(outcome)});
  await assert.rejects(operation, actual => actual === failure);
  await owner.drain();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(closes, 1);
  assert.equal(cleanups, 1);
  assert.deepEqual(stopped, [null]);
  assert.equal(owner.operation(ref), undefined);
  assert.equal(records.length, 1);
  return records[0];
}

function fieldlessFailure(issue) {
  try { checked({$tag: 0, _0: issue}); }
  catch (error) { return error; }
  assert.fail('Expected the actual Result guard to reject');
}

function fieldlessLedgerFailure(issue) {
  return fieldlessFailure({$tag: 10, _0: issue});
}

test('dispatch top issue forwards fieldless tags through the actual owner', async () => {
  for (const issue of [0, 1, 6, 65535]) {
    const detail = await observeActualDispatchFailure(fieldlessFailure(issue));
    assert.equal(detail.issueTag, issue);
    assert.equal(detail.nestedIssueTag, undefined);
    assert.equal(detail.primaryCode, 'MoonBitHostFailure');
    assert.equal(Object.hasOwn(detail, 'cause'), false);
  }
});

test('dispatch top issue omits malformed primitive tags and preserves boxed tags', async () => {
  for (const issue of [-1, 65536, 1.5, NaN, Infinity, -Infinity, '6', null, undefined, true, 6n, {}]) {
    const detail = await observeActualDispatchFailure(fieldlessFailure(issue));
    assert.equal(detail.issueTag, undefined);
    assert.equal(Object.hasOwn(JSON.parse(JSON.stringify(detail)), 'issueTag'), false);
  }
  const detail = await observeActualDispatchFailure(fieldlessFailure({$tag: 6}));
  assert.equal(detail.issueTag, 6);
});

test('dispatch top issue preserves wrapped primary failure ahead of later cleanup failure', async () => {
  const primary = fieldlessFailure(0), cleanup = fieldlessFailure(6);
  const failure = new CapturedRunPublicationError(primary, undefined);
  const detail = await observeActualDispatchFailure(failure, {closeFailure: cleanup, observerThrows: true});
  assert.equal(detail.code, 'CapturedRunPublicationFailed');
  assert.equal(detail.primaryCode, 'MoonBitHostFailure');
  assert.equal(detail.issueTag, 0);
  assert.equal(detail.nestedIssueTag, undefined);
});

test('dispatch nested issue forwards fieldless Ledger tags through the actual owner', async () => {
  // Pinned LedgerIssue variants: PlanningLimit1, RetentionLimit5, ExecutionLimit6.
  for (const issue of [1, 5, 6, 0, 65535]) {
    const failure = fieldlessLedgerFailure(issue);
    const detail = await observeActualDispatchFailure(failure);
    assert.equal(detail.issueTag, 10);
    assert.equal(detail.nestedIssueTag, issue);
    assert.equal(detail.primaryCode, 'MoonBitHostFailure');
    assert.equal(Object.hasOwn(detail, 'cause'), false);
  }
});

test('dispatch nested issue omits malformed primitive tags and preserves boxed tags', async () => {
  for (const issue of [-1, 65536, 1.5, NaN, Infinity, -Infinity, '5', null, undefined, true, 5n, {}]) {
    const detail = await observeActualDispatchFailure(fieldlessLedgerFailure(issue));
    assert.equal(detail.issueTag, 10);
    assert.equal(detail.nestedIssueTag, undefined);
    assert.equal(Object.hasOwn(JSON.parse(JSON.stringify(detail)), 'nestedIssueTag'), false);
  }
  const detail = await observeActualDispatchFailure(fieldlessLedgerFailure({$tag: 6}));
  assert.equal(detail.nestedIssueTag, 6);
});

test('dispatch nested issue preserves wrapped primary failure ahead of later cleanup failure', async () => {
  const primary = fieldlessLedgerFailure(5), cleanup = fieldlessLedgerFailure(6);
  const failure = new CapturedRunPublicationError(primary, undefined);
  const detail = await observeActualDispatchFailure(failure, {closeFailure: cleanup, observerThrows: true});
  assert.equal(detail.code, 'CapturedRunPublicationFailed');
  assert.equal(detail.primaryCode, 'MoonBitHostFailure');
  assert.equal(detail.issueTag, 10);
  assert.equal(detail.nestedIssueTag, 5);
});

async function observeActualStartDispatchFailure(failure) {
  const records = [], stopped = [];
  let closes = 0, cleanups = 0;
  const ref = {runDefinitionCid: 'actual-start-fieldless-diagnostic'};
  const definition = {wire: 'same-original-definition'};
  const row = {cancellationRequested: false, revision: 1, runDefinition: definition};
  const owner = installNodeClientDispatchOwner({moon: {},
    observed(name, detail) {if (name === 'dispatch_failed') records.push(detail);},
    control: {runDefinitionRunId: () => 'same-run', runCancellationConfirmed: () => false},
    journal: {reservePhysicalStart: () => true, lookupRunDefinition: () => row,
      lookupReconciliationState: () => undefined, markPhysicalClose: (...args) => stopped.push(args)},
    store: {confirmCommittedIndex: async () => undefined},
    startRun: async () => ({kind: 'reserved', ref}), hostConnection: () => true,
    planFor: () => ({kind: 'infer', runDefinition: definition}),
    runInfer: async ({retainExecution}) => {
      retainExecution({async close() {closes++;}, cleanup() {cleanups++; return true;},
        cleanupPending: () => false});
      throw failure;
    }});
  assert.equal(await owner.start({preparedProgram: {}, principalId: 'owner', connection: {},
    requestId: 'same-request'}, {}, {ref, runDefinition: definition,
    dispatchReserved: false, cancellationRequested: false}, {}), 'started');
  await owner.drain();
  assert.equal(records.length, 1);
  assert.equal(records[0].primaryCode, 'MoonBitHostFailure');
  assert.equal(closes, 1); assert.equal(cleanups, 1); assert.equal(stopped.length, 1);
  assert.equal(owner.operation(ref), undefined);
  return records[0];
}

test('dispatch nested issue forwards the fieldless cause from the configured start owner', async () => {
  const detail = await observeActualStartDispatchFailure(fieldlessLedgerFailure(6));
  assert.equal(detail.issueTag, 10);
  assert.equal(detail.nestedIssueTag, 6);
});

test('dispatch top issue forwards fieldless tags from the configured start owner', async () => {
  for (const issue of [0, 1, 6]) {
    const detail = await observeActualStartDispatchFailure(fieldlessFailure(issue));
    assert.equal(detail.issueTag, issue);
    assert.equal(detail.nestedIssueTag, undefined);
  }
});

test('dispatch code-site diagnostic preserves the actual Result failure and physical cleanup', async () => {
  let failure;
  try { checked({$tag: 0, _0: {$tag: 4, _0: {$tag: 4}}}); }
  catch (error) { failure = error; }
  const detail = await observeActualDispatchFailure(failure, {observerThrows: true});
  assert.equal(detail.code, 'MoonBitHostFailure');
  assert.equal(detail.issueTag, 4);
  assert.equal(detail.nestedIssueTag, 4);
  assert.equal(detail.primaryDiagnostic.phase, 'dispatch');
  assert.equal(detail.primaryDiagnostic.kind, 'code_site');
  assert.match(detail.primaryDiagnostic.message, /^adapters\/host-common\/runtime-result\.mjs:\d+:\d+/u);
  assert.equal(Object.isFrozen(detail.primaryDiagnostic), true);
  assert.deepEqual(Object.keys(detail.primaryDiagnostic).sort(), ['kind', 'message', 'phase']);
  assert.equal(detail.primaryDiagnostic.message.includes('MoonBitHostFailure'), false);
  assert.equal(detail.primaryDiagnostic.message.includes('file://'), false);
  assert.equal(detail.primaryDiagnostic.message.includes(process.cwd()), false);
});

test('dispatch code-site diagnostic prefers the original typed phase', async () => {
  const failure = Object.assign(new Error('private message'), {code: 'MoonBitHostFailure',
    primaryDiagnostic: Object.freeze({code: 'MoonBitHostFailure',
      phase: 'local_managed_advance', kind: 'control_work', task: 3, controlWorkLimit: 17})});
  const detail = await observeActualDispatchFailure(failure);
  assert.deepEqual(detail.primaryDiagnostic, failure.primaryDiagnostic);
});

test('dispatch code-site diagnostic locates plain native failures with their own bounded static code', async () => {
  for (const code of ['StaticPreparationUnavailable', 'OriginalEffectContentUnavailable']) {
    const failure = Object.assign(new Error(code), {code});
    const detail = await observeActualDispatchFailure(failure);
    assert.equal(detail.code, code);
    assert.equal(detail.primaryCode, code);
    assert.equal(detail.primaryDiagnostic.phase, 'dispatch');
    assert.equal(detail.primaryDiagnostic.kind, 'code_site');
    assert.match(detail.primaryDiagnostic.message,
      /^adapters\/host-node\/client-dispatch-observation\.test\.mjs:\d+:\d+/u);
    assert.equal(detail.primaryDiagnostic.message.includes(code), false);
    assert.equal(detail.primaryDiagnostic.message.includes(process.cwd()), false);
    assert.equal(detail.primaryDiagnostic.message.includes('file://'), false);
  }
});

test('dispatch code-site diagnostic refuses unsafe codes and arbitrary or inherited messages', async () => {
  const code = 'StaticPreparationUnavailable';
  const samples = [
    Object.assign(new Error('private payload'), {code}),
    ...['', 'x'.repeat(97), 'Bad Code', 'Bad\nCode', 'Bad/Code', '非公開'].map(value =>
      Object.assign(new Error(value), {code: value})),
    Object.assign(new Error(code), {code: 7}),
    new Error(code),
  ];
  const inherited = Object.assign(new Error(code), {code});
  delete inherited.message;
  samples.push(inherited);
  for (const failure of samples) {
    const detail = await observeActualDispatchFailure(failure);
    assert.equal(detail.primaryDiagnostic, undefined);
  }
});

test('dispatch code-site diagnostic never invokes overridden or inherited stack getters', async () => {
  let reads = 0;
  for (const missing of [false, true]) {
    const failure = Object.assign(new Error('MoonBitHostFailure'), {code: 'MoonBitHostFailure'});
    if (missing) delete failure.stack;
    else Object.defineProperty(failure, 'stack', {get() {reads++; throw new Error('UntrustedStack');}});
    const detail = await observeActualDispatchFailure(failure);
    assert.equal(detail.primaryDiagnostic, undefined);
  }
  assert.equal(reads, 0);
});

test('dispatch code-site diagnostic skips a changed stack formatter without invoking it', async () => {
  const original = Object.getOwnPropertyDescriptor(Error, 'prepareStackTrace');
  const failure = Object.assign(new Error('MoonBitHostFailure'), {code: 'MoonBitHostFailure'});
  let calls = 0;
  try {
    const detail = await observeActualDispatchFailure(failure, {afterInstall() {
      Object.defineProperty(Error, 'prepareStackTrace', {configurable: true, writable: true,
        value() {calls++; throw new Error('UntrustedFormatter');}});
    }});
    assert.equal(detail.primaryDiagnostic, undefined);
    assert.equal(calls, 0);
  } finally {
    if (original === undefined) delete Error.prepareStackTrace;
    else Object.defineProperty(Error, 'prepareStackTrace', original);
  }
});

test('dispatch code-site diagnostic rejects proxy and Error-prototype DATA before prototype inspection', async () => {
  let ownKeys = 0, prototypeReads = 0, stackReads = 0;
  const native = Object.assign(new Error('MoonBitHostFailure'), {code: 'MoonBitHostFailure'});
  const proxy = new Proxy(native, {ownKeys() {ownKeys++; return Reflect.ownKeys(native);}});
  const fake = Object.assign(Object.create(Error.prototype), {message: 'MoonBitHostFailure',
    code: 'MoonBitHostFailure'});
  Object.defineProperty(fake, 'stack', {get() {stackReads++; throw new Error('UntrustedStack');}});
  const getPrototypeOf = Object.getPrototypeOf;
  try {
    // Existing instanceof handling can use [[GetPrototypeOf]] internally.
    // Count only the explicit reflection performed by the optional locator.
    Object.getPrototypeOf = value => {
      if (value === proxy || value === fake) prototypeReads++;
      return getPrototypeOf(value);
    };
    for (const failure of [proxy, fake]) {
      assert.equal((await observeActualDispatchFailure(failure)).primaryDiagnostic, undefined);
    }
  } finally { Object.getPrototypeOf = getPrototypeOf; }
  assert.equal(prototypeReads, 0);
  assert.equal(ownKeys, 0);
  assert.equal(stackReads, 0);
});

test('dispatch cause codes classify native errors and treat an imitation as unknown', async () => {
  const fake = Object.assign(Object.create(TypeError.prototype), {
    code: 'ERR_SQLITE_ERROR', cause: new RangeError('nested imitation data'),
  });
  const detail = await observeActualDispatchFailure(new TypeError('native error', {cause: fake}));
  assert.deepEqual(detail.causeCodes, ['TypeError', 'UnknownCause']);
});

const commonRuntimePath=process.env.ACTQL_TEST_PROJECT_COMMON_RUNTIME ??
  fileURLToPath(new URL(
    '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
    import.meta.url));

const observation = retained => ({emit() {}, retainOperation(promise) {retained.push(promise);}});

// This distinct component uses the selected original Common namespace and real
// fresh Journal/Store. Account/current entry is an explicit component port;
// it makes no public submission or statement about a prior stopped Run.
async function actualScalarFailureStop(t,managed,interleaveObservation=false){
  const {pathToFileURL}=await import('node:url');
  const moon=await import(pathToFileURL(commonRuntimePath));
  const {mkdtemp,readFile,mkdir}=await import('node:fs/promises');
  const {tmpdir}=await import('node:os');
  const {join}=await import('node:path');
  const {inspect}=await import('node:util');
  const {runtimeCore}=await import('../host-common/runtime-core.mjs');
  const {openFundedClientPreparation}=await import('./funded-client-preparation.fixture.mjs');
  const {installLocalPreparationRegistry}=await import('./local-preparation-registry.mjs');
  const {sourceFreeValuesPlan,sourceFreeValuesAdmissionEvidence}=await import('./local-values-plan.mjs');
  const {createNodeHostEntry,CapturedRunExecutionError}=await import('./entry.mjs');
  const {installStrategyContributions}=await import('../connectors-builtin/strategy.generated.mjs');
  const {installNodeClientDispatchOwner:installActualDispatch}=await import('./client-dispatch-owner.mjs');
  const {openClientRequestJournal}=await import('./client-request-journal.mjs');
  const {openLocalPublicationStore}=await import('../store-local/publication-store.mjs');
  const {installLocalSnapshotStore}=await import('../local-node/retained-store.mjs');
  const {createLocalRetainedStore}=await import('../store-local/files.mjs');
  const {checked}=await import('../host-common/runtime-result.mjs');
  const {issueInstalledUnpublishedRunState}=await import('../host-common/run-state-observation.mjs');
  const directory=await mkdtemp(join(tmpdir(),'actql-failed-compute-component-'));
  t.diagnostic(`Fresh failure component retained at ${directory}`);
  const environmentWire=(await readFile(new URL('../../spec/local-check-environment.json',import.meta.url),'utf8')).trimEnd();
  const environment=moon.clientProgramCheckEnvironment(environmentWire,JSON.parse(environmentWire).evidence_bundle_cid,
    false,false,true,false,false,false,false);
  assert(environment);
  let funded,preparedProgram,journal,store,failure,execution,dispatch,managedRun;
  t.after(async()=>{
    // The Request parent closes only after the actual consumers retire. A
    // pending physical/managed close stops this chain and retains that parent.
    if(dispatch)try{await dispatch.drain();}
    catch(cause){
      t.diagnostic(JSON.stringify({originalCleanupFailures:cause.failures?.map(value=>({
        primary:value.primary,close:value.close,cleanup:value.cleanup,
        finish:value.finish,release:value.release,preparation:value.preparation}))}));
      throw cause;
    }
    await store?.close();journal?.close();
    await funded?.close();
  });
  funded=await openFundedClientPreparation({moon,environment});
  const preparationRequest={kind:'aql',
    input:{text:'SELECT TRY_TIMESTAMP(CAST(1 / 0 AS STRING)) AS value',format:'sql'},parameters:null};
  preparedProgram=await funded.prepare(preparationRequest);
  const control=runtimeCore(moon).publicationControl;
  const authorityScopeCid='sha256:'+'a'.repeat(64),storeAuthorityCid='sha256:'+'7'.repeat(64),namespaceId='failed-compute-component';
  const now=()=> '2026-10-23T00:00:00.000Z';
  const request=moon.clientProgramRequestIdentity(preparedProgram,authorityScopeCid,
    'original-failed-compute',moon.clientProgramSourceFreeInputIntentCid());
  assert(request);
  const plan=sourceFreeValuesPlan({moon,control,preparedProgram,publicationOriginal:publicationOriginalFixture(moon,preparedProgram),authorityScopeCid,namespaceId,storeAuthorityCid,now});
  journal=openClientRequestJournal(join(directory,'requests'));
  const accepted=journal.acceptDefinition(request,{namespaceId,runDefinition:plan.runDefinition,
    runAdmissionEvidence:sourceFreeValuesAdmissionEvidence(plan),resultNames:['main'],
    lookupExpiresAt:'2099-01-01T00:00:00.000Z'},moon,control);
  store=await openLocalPublicationStore({directory:join(directory,'publication'),storeAuthorityCid,
    capacityBytes:512*1024*1024,maxObjectBytes:10000000,maxObjects:100,maxContractNodes:100000,maxContractDepth:64},control);
  const snapshot=join(directory,'snapshots');
  const local=installLocalSnapshotStore(async(_key,bytes,frame)=>{
    await mkdir(snapshot,{recursive:true});
    return createLocalRetainedStore({parentDirectory:snapshot,capacityBytes:bytes,maxFrameBytes:frame,maxEntries:1});
  });
  const aoa=JSON.parse(await readFile(new URL('../../spec/contracts/actql-aoa.json',import.meta.url),'utf8'));
  const values=JSON.stringify(aoa.execution_contracts['REL.values']),fragment=JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
    ordered=JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
  const registry=funded.installedContracts;
  const entry=createNodeHostEntry(()=>Promise.resolve(moon),installStrategyContributions);
  let observations=0;
  const selectedStore=interleaveObservation?Object.freeze({...store,async confirmCommittedIndex(ref){
    const result=await store.confirmCommittedIndex(ref);
    if(observations===0){
      const before=journal.lookupRunDefinition(ref,moon,control);
      assert.equal(before.physicalStartReserved,true);
      const running=issueInstalledUnpublishedRunState(moon,{
        runId:control.runDefinitionRunId(before.runDefinition),observedAt:now(),resultNames:['main'],
        dispatchReserved:true,preDispatchFailureConfirmed:false,cancelledBeforeStart:false,
        observedTerminalOutcome:'none',executionUnknown:false});
      journal.publishRunState(before,running,moon,control);
      const after=journal.lookupRunDefinition(ref,moon,control,before);
      assert.notStrictEqual(after,before,'A real observation write changes its complete physical row');
      assert.equal(after.revision,before.revision,'No control mutation is injected');
      observations++;
    }
    return result;
  }}):store;
  {
    let preparationCustody;
    const submission={principalId:'component',connection:{},requestId:'original-failed-compute'};
    if(managed){
      // Retain the same funded Request through the ordinary dispatch registry.
      // The real Core sibling is returned only after original stop/cleanup.
      let adopted;
      preparationCustody=installLocalPreparationRegistry(value=>value===preparedProgram,
        value=>{
          try{checked(moon.clientProgramInstalledManagedRunRetire(managedRun));}
          catch(cause){
            if(moon.clientProgramInstalledPreparationPayloadSevered(managedRun,request)!==true)throw cause;
          }
          funded.manager.severPreparation(value,adopted.original);
          funded.retireOriginal(value);
          return ()=>{
            checked(moon.clientProgramInstalledManagedRunRetire(managedRun));
            funded.manager.retireSeveredPreparation(adopted.original);
          };
        }, {runtime:moon,
          borrow:value=>funded.manager.borrowPreparation(value,preparationRequest)});
      preparationCustody.attach(submission,preparationCustody.adopt(preparedProgram,preparationRequest));
      adopted=funded.manager.adoptPreparation(preparedProgram,preparationRequest,request);
      managedRun=adopted.value;
    }else{
      submission.preparedProgram=preparedProgram;
    }
    dispatch=installActualDispatch({moon,control,journal,store:selectedStore,namespaceId,authorityScopeCid,storeAuthorityCid,now,
      registry,values,fragment,ordered,hostConnection:()=>true,
      observed(name,detail){if(name==='dispatch_failed')t.diagnostic(JSON.stringify({
        originalDispatchFailure:detail.code,primaryCode:detail.primaryCode,
        issueTag:detail.issueTag,nestedIssueTag:detail.nestedIssueTag}));},
      startRun:()=>journal.reserveDispatch(request,{namespaceId,currentAuthorization:true},moon,control),
      planFor:()=>plan,computeConfigurations:{local},preparationCustody,
      async runPublished(...args){
        const retain=args[5];args[5]=value=>{execution=value;retain(value);};
        try{return await entry.runPublishedCapturedStrategy(...args);}
        catch(error){failure=error;t.diagnostic(`Original dispatch failure: ${error.code}; typed cause ${inspect(error.primaryFailure?.cause,{depth:4})}`);throw error;}
      }});
    await dispatch.start(submission,request,accepted,{plan,...(managedRun===undefined?{}:{managedRun})});
    await dispatch.operation(accepted.ref);
    assert(failure instanceof CapturedRunExecutionError,'The actual failed execution must retain its original wrapper');
    assert.strictEqual(failure.execution,execution);
    assert.equal(execution.status,'host-tasks-failed');
    const frame=journal.lookupRunDefinition(accepted.ref,moon,control);
    assert.equal(frame.physicalCloseConfirmed,true,'The actual retained execution must complete stop before terminal projection');
    assert.equal(frame.observedTerminalOutcome,'failed');
    assert.equal(await store.confirmCommittedIndex(accepted.ref),undefined);
    assert.equal(observations,interleaveObservation?1:0);
  }
}

test('actual demanded scalar failure retains its execution and records physical stop',t=>actualScalarFailureStop(t,false));

test('actual installed managed scalar failure retains its execution and records physical stop',t=>actualScalarFailureStop(t,true));

test('actual installed failed Compute observes stop across public observation publication',t=>actualScalarFailureStop(t,true,true));

// Frame/Store ports below isolate inspection ordering. The cancellation
// decision is still the selected actual Common predicate; these ports do not
// claim an authenticated Journal, physical stop or publication COMMIT.
async function stopInspectionFixture(change,{observationOnly=false}={}){
  const {pathToFileURL}=await import('node:url');
  const moon=await import(pathToFileURL(commonRuntimePath));
  const {runtimeCore}=await import('../host-common/runtime-core.mjs');
  const {observeNodeRestoredModelStop}=await import('./client-dispatch-owner.mjs');
  const originalControl=runtimeCore(moon).publicationControl;
  const ref={runDefinitionCid:'explicit-stop-inspection'};
  let frame=Object.freeze({revision:1,stateRevision:0,cancellationRequested:false,physicalCloseConfirmed:false,runDefinition:{}});
  let inspections=0;
  const marks=[];
  const facts={ref,moon,cleanupConfirmed:true,physicalStopConfirmed:true,
    control:{runDefinitionRunId:()=> 'explicit-stop-run',
      runCancellationConfirmed:originalControl.runCancellationConfirmed},
    journal:{lookupRunDefinition:()=>frame,lookupReconciliationState:()=>undefined,
      ...(observationOnly?{canReinspectRunStopAfterStatePublication:(before,after)=>
        before!==undefined&&after!==undefined&&before.revision===after.revision&&before.cancellationRequested===after.cancellationRequested&&
        before.stateRevision<after.stateRevision}:{}),
      markPhysicalClose(actual,outcome,selected){assert.strictEqual(actual,ref);assert.strictEqual(selected,frame);marks.push(outcome);}},
    store:{async confirmCommittedIndex(){
      inspections++;
      const result=change({frame,inspection:inspections,setFrame(value){frame=value;}});
      return result;
    }},
  };
  return{observe:()=>observeNodeRestoredModelStop(facts),marks,inspections:()=>inspections};
}

test('stop reinspection retains changed cancellation instead of stale failure',async()=>{
  const f=await stopInspectionFixture(({frame,inspection,setFrame})=>{
    if(inspection===1)setFrame(Object.freeze({...frame,revision:2,cancellationRequested:true}));
  });
  await assert.rejects(f.observe(),{message:'ClientRunStopObservationChanged'});
  assert.equal(f.inspections(),1);assert.deepEqual(f.marks,[]);
});

test('stop reinspection retains continuously changed originals after its finite bound',async()=>{
  const f=await stopInspectionFixture(({frame,setFrame})=>setFrame(Object.freeze({...frame,stateRevision:frame.stateRevision+1})),
    {observationOnly:true});
  await assert.rejects(f.observe(),{message:'ClientRunStopObservationChanged'});
  assert.equal(f.inspections(),2);assert.deepEqual(f.marks,[]);
});

test('stop reinspection cannot convert a missing original into a stop',async()=>{
  const f=await stopInspectionFixture(({setFrame})=>setFrame(undefined));
  await assert.rejects(f.observe(),{message:'ClientRunStopObservationChanged'});
  assert.equal(f.inspections(),1);assert.deepEqual(f.marks,[]);
});

test('stop reinspection preserves a selected committed publication',async()=>{
  const f=await stopInspectionFixture(()=>Object.freeze({explicitCommittedIndexPort:true}));
  await f.observe();assert.equal(f.inspections(),1);assert.deepEqual(f.marks,[null]);
});

test('dispatch observation retains the original operation beyond its start barrier', async () => {
  let finish, committed = false;
  const pending = new Promise(resolve => {finish = resolve;});
  const retained = [], stopped = [], ref = {runDefinitionCid: 'observed-dispatch'};
  const definition = {wire: 'explicit-definition'};
  const row = {cancellationRequested: false, revision: 1, runDefinition: definition};
  const owner = installNodeClientDispatchOwner({observation: observation(retained),
    moon: {}, control: {runDefinitionRunId: () => 'explicit-run', runCancellationConfirmed: () => false},
    journal: {reservePhysicalStart: () => true,
      lookupRunDefinition: () => row,
      lookupReconciliationState: () => undefined,
      markPhysicalClose: (...args) => stopped.push(args)},
    store: {confirmCommittedIndex: async () => committed ? {} : undefined},
    startRun: async () => ({kind: 'reserved', ref}), hostConnection: () => true,
    planFor: () => ({kind: 'infer', runDefinition: definition}),
    runInfer: async ({retainExecution}) => {
      retainExecution({async close() {}, cleanup: () => true, cleanupPending: () => false});
      await pending; committed = true;
    }});
  const started = owner.start({preparedProgram: {}, principalId: 'owner', connection: {},
    requestId: 'explicit-request'}, {}, {ref, runDefinition: definition,
    dispatchReserved: false, cancellationRequested: false}, {});
  const original = owner.operation(ref);
  try {
    assert.equal(await started, 'started');
    assert.deepEqual(retained, [original]);
    assert.equal(owner.live(ref), true);
    assert.deepEqual(stopped, []);
  } finally {finish(); await owner.drain();}
  assert.deepEqual(stopped, [[ref, null, row]]);
});

test('tracked observation settlement cannot retire unresolved physical cleanup', async () => {
  const retained = [], ref = {runDefinitionCid: 'observed-pending-cleanup'};
  let ready = false, runs = 0;
  const owner = installNodeClientDispatchOwner({observation: observation(retained)});
  const run = ({beginPhysicalWork, retainExecution}) => {
    runs++; beginPhysicalWork();
    retainExecution({async close() {}, cleanup: () => ready, cleanupPending: () => !ready});
  };
  const original = owner.track(ref, {run, observeStopped() {}});
  await assert.rejects(original, {message: 'ClientDispatchCleanupPending'});
  try {
    assert.deepEqual(retained, [original]);
    assert.equal(owner.operation(ref), original);
    assert.equal(owner.track(ref, {run, observeStopped() {}}), original);
    assert.deepEqual(retained, [original]);
    await assert.rejects(owner.drain(), {code: 'ClientDispatchCleanupPending'});
  } finally {ready = true; await owner.drain();}
  assert.equal(owner.operation(ref), undefined);
  assert.equal(runs, 1);
});

test('tracked dispatch retries the durable observation with the original stopped execution receipt', async () => {
  const ref = {runDefinitionCid: 'tracked-original-stop'};
  const owner = installNodeClientDispatchOwner({});
  const refusal = new Error('Stop journal temporarily unavailable');
  let closes = 0, running = true, mayRecord = false, recorded = 0;
  let originalReceipt;
  const physical = {close() {closes++; running = false;},
    cleanup: () => !running, cleanupPending: () => running};
  const operation = owner.track(ref, {
    run({beginPhysicalWork, retainExecution}) {
      beginPhysicalWork();
      retainExecution(physical, async (receipt, outcome) => {
        assert.equal(running, false);
        assert.equal(outcome, null);
        assert.ok(matchesSettledDispatchExecution(receipt, physical));
        if (originalReceipt === undefined) originalReceipt = receipt;
        assert.equal(receipt, originalReceipt);
        if (!mayRecord) throw refusal;
        recorded++;
      });
    },
    observeStopped() {assert.fail('Observation lost its original execution receipt');},
  });
  try {
    await assert.rejects(operation, error => error === refusal);
    assert.equal(owner.operation(ref), operation);
  } finally {
    mayRecord = true;
    await owner.drain();
  }
  assert.equal(closes, 1);
  assert.equal(recorded, 1);
  assert.equal(owner.operation(ref), undefined);
});

test('optional dispatch observation cannot change execution or create another invocation', async () => {
  for (const selected of [undefined, {emit() {}, retainOperation() {throw new Error('OptionalObserverFailed');}}]) {
    let runs = 0;
    const result = {}, ref = {runDefinitionCid: 'explicit-optional-observation'};
    const owner = installNodeClientDispatchOwner({observation: selected});
    assert.equal(await owner.track(ref, {run() {runs++; return result;},
      observeStopped() {assert.fail('No physical operation to acknowledge');}}), result);
    assert.equal(runs, 1);
    assert.equal(owner.operation(ref), undefined);
    await owner.drain();
  }
});

test('installed observation follows the actual tracked work after ingress returns', async () => {
  const records = [], ref = {namespaceId: 'explicit-namespace', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
    runDefinitionCid: `sha256:${'b'.repeat(64)}`};
  const trace = {traceId: '1'.repeat(32), spanId: '2'.repeat(16), traceFlags: 1};
  const projection = installHostObservation(createHostObservationConnection({
    deliver: record => records.push(record), include: ['run'],
    measurements: {include: ['rows']}, events: {level: 'diagnostic'},
  }), {journal: {observationStorage: () => ({consume: () => ({accepted: true})})}});
  let release, flight;
  const gate = new Promise(resolve => {release = resolve;});
  const owner = installNodeClientDispatchOwner({observation: projection});
  const accepted = {};
  try {
    assert.equal(await projection.run('submit', trace, () => {
      flight = owner.track(ref, {run: async () => {
        await gate;
        projection.diagnostic('selected_rows_observed', {ref, rowOwner: 'request-journal',
          selection: 'run-definition', rowKind: 'run', returnedRows: 1, unrelatedRows: 0,
          coverage: 'selected-returned'});
      }, observeStopped() {assert.fail('No physical operation in this port fixture');}});
      return accepted;
    }), accepted);
    assert.equal(projection.status().activeSegments, 1);
    release(); await flight;
    assert.equal(projection.status().activeSegments, 0);
    await projection.close();
    const rows = records.filter(record => record.event === 'selected_rows_observed');
    assert.equal(rows.length, 1);
    assert.equal(rows[0].attributes['actql.rows.returned'], 1);
    assert.deepEqual(rows[0].parent, trace);
    assert.deepEqual(projection.status().loss, {});
  } finally {release(); if (flight) await flight; await owner.drain(); await projection.close();}
});

test('preparation custody retires only after original dispatch and clears held plan first', async () => {
  const ref = {runDefinitionCid: 'preparation-custody'};
  const prepared = {}, held = {plan: {raw: prepared}};
  let begin = 0, retired = 0, reads = 0, claims = 0;
  let finish;
  const barrier = new Promise(resolve => {finish = resolve;});
  const owner = installNodeClientDispatchOwner({
    startRun: async () => {claims++; await barrier; return {kind: 'existing'};},
    preparationCustody: {begin(submission) {
      begin++; assert.equal(submission.preparedProgram, prepared);
      return {get preparedProgram() {reads++; return prepared;}, retire() {
        assert.equal(held.plan, undefined); retired++;
      }};
    }},
  });
  const submission = {preparedProgram: prepared, requestId: 'custody-request'};
  const accepted = {ref, dispatchReserved: false};
  const started = owner.start(submission, {}, accepted, held);
  assert.equal(await owner.start(submission, {}, accepted, held), 'not_started');
  assert.equal(begin, 1); assert.equal(retired, 0);
  finish(); await started; await owner.drain();
  assert.equal(claims, 1); assert.equal(reads, 1); assert.equal(retired, 1);
  await owner.drain(); assert.equal(retired, 1);
});

test('preparation retirement failure retains original owner for drain without dispatch retry', async () => {
  const ref = {runDefinitionCid: 'preparation-retirement-retry'};
  let attempts = 0, begins = 0, claims = 0;
  const held = {plan: {}};
  const owner = installNodeClientDispatchOwner({
    startRun: async () => {claims++; return {kind: 'existing'};},
    preparationCustody: {begin() {begins++; return {preparedProgram: {}, retire() {
      assert.equal(held.plan, undefined);
      if (++attempts < 3) throw new Error('RetirementPending');
    }};}},
  });
  await owner.start({requestId: 'retry'}, {}, {ref, dispatchReserved: false}, held);
  assert.equal(attempts, 1);
  await assert.rejects(owner.drain(), {code: 'ClientDispatchCleanupPending'});
  await owner.drain();
  assert.equal(attempts, 3); assert.equal(begins, 1); assert.equal(claims, 1);
  assert.equal(owner.operation(ref), undefined);
});

test('preparation custody remains borrowed while original cleanup is pending', async () => {
  const {installLocalPreparationRegistry} = await import('./local-preparation-registry.mjs');
  const registry = installLocalPreparationRegistry(() => true);
  const prepared = {}, handle = registry.adopt(prepared);
  const submission = Object.freeze(registry.attach({requestId: 'pending-custody'}, handle));
  const candidate = Object.freeze(registry.attach({}, handle));
  let pending = true, claims = 0;
  const cleanupHandle = {status: () => ({pending}), retry: async () => {}};
  const owner = installNodeClientDispatchOwner({
    preparationCustody: registry,
    startRun: async () => {
      claims++;
      throw Object.assign(new Error('OriginalCleanupPending'), {cleanupPending: true, cleanupHandle});
    },
  });
  const ref = {runDefinitionCid: 'pending-custody'};
  await owner.start(submission, {}, {ref, dispatchReserved: false}, {});
  await assert.rejects(owner.drain(), {code: 'ClientDispatchCleanupPending'});
  assert.equal(candidate.preparedProgram, prepared);
  assert.notEqual(owner.operation(ref), undefined);
  pending = false;
  await owner.drain();
  assert.equal(claims, 1);
  assert.equal(owner.operation(ref), undefined);
  assert.throws(() => candidate.preparedProgram, /BorrowReleased|Retired/);
});

test('restored local stop separates proven failure from pending cleanup and rechecks original custody', async () => {
  for (const mode of ['pending-cleanup','later-owner','none','committed','cancel-requested','publication-unknown']) {
    const ref={}, frame={runDefinition:{},physicalCloseConfirmed:false,cancellationRequested:mode==='cancel-requested'};
    let owner=true; const stopped=[];
    const facts={ref,moon:{},control:{runCancellationConfirmed(){assert.fail('Not a cancellation observation');}},
      journal:{lookupRunDefinition:()=>frame,lookupReconciliationState:()=>undefined,
        observeStoppedLocalExecutionOwner:()=>owner&&!frame.physicalCloseConfirmed,
        markPhysicalClose(actual,outcome,original){assert.equal(actual,ref);assert.equal(original,frame);
          stopped.push(outcome);frame.physicalCloseConfirmed=true;}},
      store:{localExecutionCleanupConfirmed(){assert.fail('Physical stop is not cleanup acknowledgement');},
        async confirmCommittedIndex(){
          if(mode==='later-owner')owner=false;
          if(mode==='publication-unknown')throw Error('PublicationObservationUnknown');
          return mode==='committed'?{}:undefined;}}};
    if(mode==='publication-unknown')await assert.rejects(observeRestoredLocal(facts), /PublicationObservationUnknown/);
    else await observeRestoredLocal(facts);
    assert.deepEqual(stopped,mode==='later-owner'||mode==='publication-unknown'?[]:mode==='committed'?[null]:['failed']);
    if(mode!=='publication-unknown')await observeRestoredLocal(facts);
    assert.ok(stopped.length<=1,'repeat observation never issues a second stop');
  }
});

test('restored local stop refuses changed originals and permits only nominal bounded state reinspection', async () => {
  for (const reinspect of [false, true]) {
    const original={runDefinition:{},physicalCloseConfirmed:false}, next={...original};
    let frame=original, inspections=0; const stopped=[];
    const facts={ref:{},moon:{},control:{},journal:{lookupRunDefinition:()=>frame,
      observeStoppedLocalExecutionOwner:()=>true,lookupReconciliationState:()=>undefined,
      canReinspectRunStopAfterStatePublication:(before,after)=>reinspect&&before===original&&after===next,
      markPhysicalClose(_ref,outcome,retained){assert.equal(retained,next);stopped.push(outcome);}},
      store:{async confirmCommittedIndex(){inspections++;frame=next;return undefined;}}};
    if(reinspect){await observeRestoredLocal(facts);assert.deepEqual(stopped,['failed']);assert.equal(inspections,2);}
    else{await assert.rejects(observeRestoredLocal(facts),/ClientRunStopObservationChanged/);assert.deepEqual(stopped,[]);}
  }
});

test('required dispatch preparation never skips a missing or legacy None borrow', () => {
  for (const mode of ['missing', 'legacy-none']) {
    const moon = mode === 'missing' ? {} : {
      clientProgramInstalledManagedPreparationBorrow: () => ({$tag: 1, _0: undefined}),
      clientProgramPreparationBorrowRead: () => assert.fail('No holder to read'),
      clientProgramPreparationBorrowReturn: () => assert.fail('No holder to return'),
    };
    assert.throws(() => retainDispatchPreparationHost({}, moon, {}, {}, {}, true),
      /PreparationHostCustodyUnavailable/u);
  }
});

test('required preparation borrow keeps exact originals and returns a foreign holder through the original helper', () => {
  const prepared = {}, request = {}, run = {}, holder = {};
  for (const foreign of [false, true]) {
    let returns = 0;
    const moon = {
      clientProgramInstalledManagedPreparationBorrow(actualRun, actualPrepared, actualRequest) {
        assert.strictEqual(this, moon); assert.strictEqual(actualRun, run);
        assert.strictEqual(actualPrepared, prepared); assert.strictEqual(actualRequest, request);
        return {$tag: 1, _0: holder};
      },
      clientProgramPreparationBorrowRead(actual) {assert.strictEqual(this, moon); assert.strictEqual(actual, holder);
        return foreign ? {} : prepared;},
      clientProgramPreparationBorrowReturn(actual) {assert.strictEqual(this, moon); assert.strictEqual(actual, holder);
        returns++; return {$tag: 1, _0: undefined};},
    };
    const entry = {};
    if (foreign) {
      assert.throws(() => retainDispatchPreparationHost(entry, moon, run, prepared, request, true), /ForeignPreparationHostCustody/u);
      assert.equal(returns, 1); assert.equal(entry.preparationHostBorrow, undefined);
    } else {
      retainDispatchPreparationHost(entry, moon, run, prepared, request, true);
      assert.strictEqual(entry.preparationHostBorrow, holder); assert.equal(returns, 0);
      releaseDispatchPreparationHost(entry); releaseDispatchPreparationHost(entry);
      assert.equal(returns, 1); assert.equal(entry.preparationHostBorrow, undefined);
    }
  }
});

test('Source stop refuses a replaced dispatch without using the prework stop observer', async () => {
  const ref = {runDefinitionCid: 'source-stop-original'};
  const keyOf = value => value.runDefinitionCid;
  let sourceStops = 0, preworkStops = 0;
  const entry = {ref, stopObservationPending: true,
    async observeSettledExecution() { assert.fail('No execution receipt was issued'); },
    async observeSourceStop(current) {
      assert.equal(current(), true);
      sourceStops++;
    },
    async observeStoppedBeforeWork() { preworkStops++; }};
  const entries = new Map([[keyOf(ref), {...entry}]]);
  const {settleCleanup} = createClientDispatchCleanup({entries, keyOf});
  await assert.rejects(settleCleanup(entry), {message: 'ClientRunStopCleanupOriginalUnavailable'});
  assert.equal(entry.stopObservationPending, true);
  assert.equal(sourceStops, 0);
  assert.equal(preworkStops, 0);
  entries.set(keyOf(ref), entry);
  await settleCleanup(entry);
  assert.equal(entry.stopObserved, true);
  assert.equal(sourceStops, 1);
  assert.equal(preworkStops, 0);
});

test('dispatch final usage observes the same ledger only after original preparation retirement', () => {
  const entries = new Map(), events = [], ledger = {retained: 7}, ref = {runDefinitionCid: 'original-retirement'};
  const keyOf = value => value.runDefinitionCid;
  const {retire} = createClientDispatchCleanup({entries, keyOf,
    diagnostic: (name, detail) => events.push({name, detail}),
    resourceUsage(value) {
      assert.equal(value, ledger); return {reservedRetentionBytes: String(value.retained)};
    }});
  let attempts = 0, allow = false;
  const entry = {ref, acquisitionLedger: ledger, settled: true, finishPending: true,
    retirePreparation() {attempts++; if (!allow) throw new Error('OriginalPreparationPending'); ledger.retained = 0;}};
  entries.set(ref.runDefinitionCid, entry);
  retire(entry); assert.equal(attempts, 0); assert.equal(events.length, 0);
  entry.finishPending = false; retire(entry);
  assert.equal(attempts, 1); assert.equal(entries.get(ref.runDefinitionCid), entry);
  assert.equal(events.length, 0, 'failed original retirement cannot publish final-zero usage');
  allow = true; retire(entry);
  assert.equal(attempts, 2); assert.equal(entries.has(ref.runDefinitionCid), false);
  assert.deepEqual(events, [{name: 'dispatch_cleanup_completed', detail: {ref,
    resourceUsage: {reservedRetentionBytes: '0'}}}]);
  retire(entry); assert.equal(events.length, 1, 'same original retirement reports once');
  for (const failureAt of ['usage', 'observer']) {
    const retained = new Map(), selected = {ref, acquisitionLedger: ledger, settled: true};
    retained.set(ref.runDefinitionCid, selected);
    const {retire: observeRetirement} = createClientDispatchCleanup({entries: retained, keyOf,
      diagnostic() {throw new Error('ObserverUnavailable');},
      resourceUsage() {
        if (failureAt === 'usage') throw new Error('ObservationUnavailable');
        return {reservedRetentionBytes: '0'};
      }});
    assert.doesNotThrow(() => observeRetirement(selected));
    assert.equal(retained.size, 0, 'optional diagnostic failure cannot resurrect original custody');
    assert.doesNotThrow(() => observeRetirement(selected));
  }
});

test('dispatch leaf issue observes only bounded enum DATA and preserves original cleanup', async () => {
  for (const leaf of [0, 5, 6, 65535, {$tag: 6}]) {
    const failure = fieldlessFailure({$tag: 2, _0: {$tag: 11, _0: leaf}});
    const detail = await observeActualDispatchFailure(failure, {observerThrows: true});
    assert.equal(detail.issueTag, 2);
    assert.equal(detail.nestedIssueTag, 11);
    assert.equal(detail.leafIssueTag, typeof leaf === 'number' ? leaf : 6);
    assert.equal(Object.hasOwn(detail, 'cause'), false);
  }
  for (const leaf of [-1, 65536, 1.5, '6', null, undefined, {}, {$tag: '6'}]) {
    const detail = await observeActualStartDispatchFailure(
      fieldlessFailure({$tag: 2, _0: {$tag: 11, _0: leaf}}));
    assert.equal(detail.leafIssueTag, undefined);
  }
  const detail = await observeActualStartDispatchFailure(
    fieldlessFailure({$tag: 2, _0: {$tag: 11, _0: 5}}));
  assert.equal(detail.leafIssueTag, 5);
});
