import test from 'node:test';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {createEmbeddedHostRegistry} from './embedded-local-lifecycle.mjs';
import {prepareOrdinarySourceManagedInstallation, prepareOrdinaryProjectSourceManagedInstallation}
  from './ordinary-source-managed.mjs';
import resources from './ordinary-node-resource-runtime.cjs';
import {snapshotClientRequest} from '../../packages/client-wire/index.mjs';
import {sourceFreeTaskPlan, sourceFreePlanOriginal, localContractLimits, localOutputLimits}
  from './local-values-plan.mjs';
import {resultOutputLimitFields} from '../host-common/result-output-limits.mjs';
import {sourceEvidenceOriginalAccess} from '../connectors/duckdb/node/source-evidence-original.mjs';
import {authorizeLocalDatabase, revokeLocalDatabase} from '../connectors/duckdb/node/session.mjs';
import * as clockRuntime from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {createPublicationValidationControls} from '../host-common/runtime-publication-validation-control.mjs';

const {selectLocalNodePublicationClock} = runtimeCore(clockRuntime).publicationControl;

test('funded source-free Tasks plan forwards its original publication owner and Prepared once',()=>{
 const prepared={},owner={},request={},authoring={},definition={identity:'run'},observation={},invocation={},original={};
 const compiled={kind:'tasks',admission:{},compiledPlan:{identity:'compiled'},
   preparedEvidence:{wire:'prepared'},authorization:{wire:'authorization'}};
 const retention=Object.freeze({identity:'original-retention',wire:'original checked retention'});
 let issues=0,retentionIssues=0,captures=0,dataPolicy;
 const control={
   selectLocalNodePublicationClock,
   installedLocalExecutionContextCid: () => 'fixture-context-cid',
   prepareCheckedClientCompiledRun(actual,kind){assert.strictEqual(actual,prepared);assert.equal(kind,'tasks');return compiled;},
   defineCheckedClientCompiledRun(actual){assert.strictEqual(actual,compiled);return definition;},
   captureOriginalClientRunPlan(actual,body,run,limits){
     assert.strictEqual(actual,compiled);assert.strictEqual(body,prepared);assert.strictEqual(run,definition);
     assert.strictEqual(limits,localContractLimits);assert.equal(captures++,0);return original;
   },
   issueCheckedClientCompiledInvocation(actual,run,policy,limits,publication,body){
     assert.strictEqual(actual,compiled);assert.strictEqual(run,definition);
     assert.strictEqual(publication,owner);assert.strictEqual(body,prepared);
     assert.strictEqual(limits,localContractLimits);assert.equal(issues++,0);dataPolicy=policy.dataPolicyCid;
     return {observation,invocation};
   },
   issueProgramInitialRetention(publication,body,identity,policy,selection,dependencies,limits){
     assert.strictEqual(this,control);assert.strictEqual(publication,owner);assert.strictEqual(body,prepared);
     assert.strictEqual(identity,request);assert.strictEqual(policy,dataPolicy);assert.strictEqual(limits,localContractLimits);
     const {original: clock, ...times} = selection;
     assert.equal(typeof clock, 'object');
     assert.deepEqual(times,{observedAt:'2026-11-19T00:00:00.000Z',retainUntil:undefined,
       availableUntil:'2026-11-19T01:00:00.000Z',deleteBy:'2026-11-19T02:00:00.000Z',
       extensionCeilingAt:'2026-11-26T00:00:00.000Z',metadataDeleteBy:'2026-11-26T00:00:00.000Z'});
     assert.deepEqual(dependencies.map(item=>item.kind),['retention_contract','metadata_retention_policy','clock_contract']);
     assert.equal(retentionIssues++,0);return retention;
   },
   preparedClientNormalizationEvidence(body){assert.strictEqual(body,prepared);return {};},
   preparedClientAuthoringContextEvidence(body,proof){assert.strictEqual(body,prepared);assert.strictEqual(proof,authoring);return {};},
   compiledRunResultTransformation(actual,body,index){assert.strictEqual(actual,compiled);assert.strictEqual(body,prepared);assert.equal(index,0);},
 };
 const moon={clientProgramDefinitionCid:body=>{assert.strictEqual(body,prepared);return 'program';},
   clientProgramResultCount:()=>1,
   clientProgramInstalledManagedPublicationLimits(publication,body){
     assert.strictEqual(publication,owner);assert.strictEqual(body,prepared);
     return resultOutputLimitFields.map(name=>localOutputLimits[name]);
   }};
 const plan=sourceFreeTaskPlan({moon,control,preparedProgram:prepared,requestIdentity:request,
   publicationPreparation:owner,publicationOriginal:{kind:'installed_run',value:owner,authoringContext:authoring},
   authorityScopeCid:'authority',namespaceId:'namespace',storeAuthorityCid:'store',now:()=> '2026-11-19T00:00:00.000Z'});
 assert.equal(issues,1);assert.equal(retentionIssues,1);assert.equal(captures,1);
 assert.strictEqual(plan.invocation,invocation);assert.strictEqual(plan.observation,observation);
 assert.strictEqual(plan.results[0].retention,retention);assert.strictEqual(sourceFreePlanOriginal(plan),original);
});

test('typed validation always cancels its tracked continuation after finish or failed start',async()=>{
  const program = {}, captured = {}, handle = {}, seen = [];
  const bindingQuantum = 37;
  const limits = {maxWireBytes: 8192, maxNodes: 32, maxDepth: 8};
  const ok = value => ({$tag: 1, _0: value});
  let failure;
  const control = createPublicationValidationControls({
    strategyPublicationWorkQuantum: () => bindingQuantum,
    clientProgramPrepareChainValidation(original) {
      assert.equal(original, program);
      return ok(handle);
    },
    clientProgramStartValidation(value) {
      assert.equal(value, handle);
      if (failure) throw failure;
      seen.push('start');
      return ok(value);
    },
    clientProgramAdvanceValidation(value, quantum) {
      assert.equal(value, handle);
      assert.equal(quantum, bindingQuantum);
      return ok([true, 1]);
    },
    clientProgramFinishValidation(value) {
      assert.equal(value, handle);
      seen.push('finish');
      return ok(undefined);
    },
    clientProgramCancelValidation(value) {
      assert.equal(value, handle);
      seen.push('cancel');
    },
  }, {
    capturedComputationPreparations: new WeakMap([[captured, {program}]]),
    token: value => value,
    issuanceLimits: value => value,
  });
  const run = () => control.effectFreeChainValid({}, {}, [], [], {}, {}, captured, limits);
  assert.equal(await run(), true);
  assert.deepEqual(seen, ['start', 'finish', 'cancel']);
  failure = new Error('foreign');
  await assert.rejects(run(), error => error === failure);
  assert.deepEqual(seen, ['start', 'finish', 'cancel', 'cancel']);
});

test('Store publication validation rechecks currentness after each yield and cancels before rejection', async () => {
  const handle = {}, events = [];
  const bindingQuantum = 53;
  const closed = new Error('Store closed');
  const ok = value => ({$tag: 1, _0: value});
  let advances = 0, current = true;
  const control = createPublicationValidationControls({
    strategyPublicationWorkQuantum: () => bindingQuantum,
    clientStoreBeginOriginalCommitValidation() {
      events.push('begin');
      return ok(handle);
    },
    clientStoreAdvanceOriginalValidation(value, quantum) {
      assert.strictEqual(value, handle);
      assert.equal(quantum, bindingQuantum);
      events.push('advance');
      if (++advances === 2) setImmediate(() => {current = false;});
      return ok([advances > 2, 1]);
    },
    clientStoreFinishOriginalValidation() {assert.fail('closed Store cannot finish validation');},
    clientStoreCancelOriginalValidation(value) {
      assert.strictEqual(value, handle);
      events.push('cancel');
    },
  }, {
    capturedComputationPreparations: new WeakMap(),
    token: value => value,
  });
  const validating = control.effectFreeStoredCommitValid({}, {}, [], [], [], [], [], [], {}, {}, {}, {}, {}, {}, () => {
    events.push('current');
    if (!current) throw closed;
  });
  await assert.rejects(validating, error => error === closed);
  assert.deepEqual(events, ['current', 'begin', 'current', 'advance', 'current', 'advance', 'current', 'cancel']);
});

test('all original Source publication callers retain original evidence and funded owner without wire admission', async () => {
  const {acquiredTaskPublicationPlan, acquiredMultiTaskPublicationPlan, acquiredKeyedTaskPublicationPlan,
    localOutputLimits} = await import('./local-values-plan.mjs');
  const {resultOutputLimitFields} = await import('../host-common/result-output-limits.mjs');
  for (const [kind, invoke] of [['single', acquiredTaskPublicationPlan], ['multi', acquiredMultiTaskPublicationPlan],
      ['keyed', acquiredKeyedTaskPublicationPlan]]) {
    const owner = {}, prepared = {}, request = {}, compiled = {}, definition = {}, rightOriginal = {},
      right = {}, observations = {}, retention = {}, issued = [], events = [];
    const evidence = [{}, {}];
    const captures = [0, 1].map(index => ({logicalInput: {}, identity: {}, requirement: {},
      checkedSource: {}, capture: {source: () => `source-${index}`}}));
    let live = true, primary, retireOnGrow = false;
    const retired = Error('OriginalSourceRetiredDuringRetentionGrowth');
    const control = {
      selectLocalNodePublicationClock,
      checkClientCompiledRunOwner(run, program) {assert.strictEqual(run, compiled); assert.strictEqual(program, prepared);},
      admitRunEvidence() {assert.fail('live original Source evidence admitted again');},
      seal() {assert.fail('selected managed caller cannot fall back to JS retention');},
      issueProgramInitialRetention(actualOwner, actualPrepared, actualRequest, policy, selected, contracts) {
        assert.strictEqual(actualOwner, owner); assert.strictEqual(actualPrepared, prepared);
        assert.strictEqual(actualRequest, request); assert.equal(policy, 'policy');
        assert.equal(selected.availableUntil, '2026-11-19T01:00:00.000Z');
        assert.equal(selected.deleteBy, '2026-11-19T02:00:00.000Z'); assert.equal(contracts.length, 3);
        events.push('grow'); if (primary) throw primary; if (retireOnGrow) live = false; return retention;
      },
      issueCheckedClientCompiledInvocation(...args) {
        events.push('validate'); if (!live) throw retired;
        issued.push(args); return {observation: observations, invocation: {}};
      },
      keyedLookupPublicationEvidence(value) {
        assert.strictEqual(value, rightOriginal); events.push('lookup');
        if (!live) throw retired; return {source: right, logicalRelationCid: 'right-logical'};
      },
      preparedClientNormalizationEvidence: () => ({}),
      preparedClientAuthoringContextEvidence: () => ({}),
    };
    const moon = {clientProgramCapturedSourceMatches: () => true, clientProgramCapturedTaskSourceMatches: () => true,
      clientProgramPublicationDataPolicyCid: () => 'policy', clientProgramDefinitionCid: () => 'program',
      clientProgramCapturedSourceLogicalCid: identity => `logical-${captures.findIndex(x => x.identity === identity)}`,
      clientProgramResultCount: () => 0,
      clientProgramInstalledManagedPublicationLimits(actualOwner, actualPrepared) {
        assert.strictEqual(actualOwner, owner); assert.strictEqual(actualPrepared, prepared);
        return resultOutputLimitFields.map(name => localOutputLimits[name]);
      }};
    const acquired = {compiled, runDefinition: definition, compiledPlan: {identity: 'plan'},
      publicationPreparation: owner, requestIdentity: request};
    const input = {moon, control, acquired, preparedProgram: prepared, captured: captures[0], sourceEvidence: evidence[0],
      publicationOriginal: {kind: 'installed_run', value: owner},
      sources: captures.map((captured, i) => ({captured, sourceEvidence: evidence[i]})),
      keyedObservation: {observation: rightOriginal}, effectiveDataPolicyCid: 'policy', authorityScopeCid: 'authority',
      captureStartedAt: 'start', captureCompletedAt: 'end', now: () => '2026-11-19T00:00:00.000Z'};
    const plan = invoke(input);
    assert.deepEqual(events, kind === 'keyed' ? ['grow', 'lookup', 'validate'] : ['grow', 'validate']);
    assert.equal(issued.length, 1); assert.strictEqual(issued[0][4], owner); assert.strictEqual(issued[0][5], prepared);
    assert.deepEqual(plan.receiptEvidence.sourceEvidence, kind === 'keyed' ? [evidence[0], right]
      : kind === 'multi' ? evidence : [evidence[0]]);
    assert.strictEqual(issued[0][2].source.sourceEvidence ?? issued[0][2].source.sources[0].sourceEvidence, evidence[0]);
    assert.strictEqual(plan.observation, observations);
    // A new Resource-current boundary must precede the existing complete
    // Source/lookup validator, and its failure cannot trigger another issuer.
    events.length = 0; retireOnGrow = true;
    assert.throws(() => invoke(input), error => error === retired);
    assert.equal(events[0], 'grow'); assert.equal(issued.length, 1);
    events.length = 0; retireOnGrow = false; live = true; primary = Error('OriginalRetentionReservationRefused');
    assert.throws(() => invoke(input), error => error === primary);
    assert.deepEqual(events, ['grow']); assert.equal(issued.length, 1);
    for (const replacement of [undefined, {}]) {
      events.length = 0; primary = undefined;
      assert.throws(() => invoke({...input, acquired: {...acquired, publicationPreparation: replacement}}),
        /OriginalProgramRetentionOwnerRequired/);
      assert.deepEqual(events, []); assert.equal(issued.length, 1);
    }
    assert.throws(() => invoke({...input, publicationOriginal: undefined}), /OriginalProgramRetentionOwnerRequired/);
  }
});

test('both actual Source entries open the same Request before snapshot and retain its original retirement', async () => {
  // Actual exported managers, Request adapter and Resource owner; only Core
  // results are explicit ports. No private producer/state/helper is reconstructed.
  const ok = value => ({$tag: 1, _0: value});
  for (const project of [false, true]) for (const kind of ['program', 'aql']) {
    const originals = {}, parent = {}, prepared = {}, holder = {}, policy = {}, events = [];
    const unused = () => assert.fail('unselected Core preparation');
    let admission, retiring = false, returned = false;
    const moon = {
      clientLocalResourcePolicyOriginal: () => policy,
      clientProgramRequestPreparationControl(value) {
        assert.equal(value, policy); events.push('control'); return [1024n, 0n];
      },
      clientLocalPreparationResourceLimits(value) {
        assert.equal(value, policy); return [10000n, 10000n, 10000n, 100000n, 100000n, 100000n];
      },
      clientProgramPrepareLocalPreparationAdmission(original, receipt) {
        admission = {original, receipt, ports: resources.prepareOriginalLocalPreparationPorts(original, receipt)};
        return ok(admission);
      },
      clientProgramBeginRequestPreparation(value, receipt, selected) {
        assert.equal(value, admission); assert.equal(receipt, admission.receipt); assert.equal(selected, policy);
        assert.equal(admission.ports.status(0), 0); events.push('begin'); return ok(parent);
      },
      clientProgramReserveRequestSnapshot(value, receipt) {
        assert.equal(value, parent); assert.equal(receipt, admission.receipt);
        assert.deepEqual(events, ['context', 'control', 'begin']); return ok(undefined);
      },
      clientProgramPrepareRequestNativeComputation(value, receipt) {
        assert.equal(kind, 'program'); assert.equal(value, parent); assert.equal(receipt, admission.receipt);
        return ok(undefined);
      },
      clientProgramPrepareRequestSourceComputation(value, receipt) {
        assert.equal(kind, 'aql'); assert.equal(value, parent); assert.equal(receipt, admission.receipt);
        return ok(undefined);
      },
      clientProgramFinishRequestComputation: () => ok('effect_free'),
      clientProgramPrepareRequestProgramNormalization: () => ok(undefined),
      clientProgramRequestProgramNormalizationIssueCode() {},
      clientProgramPrepareRequestProgramAuthoringContext: () => ok({}),
      clientProgramRequestProgramAuthoringContextIssueCode() {},
      clientProgramPrepareRequestPolicySubjects: unused, clientProgramReadRequestPolicySubject: unused,
      clientProgramBindRequestPolicySubject: unused, clientProgramFinishRequestPolicySubjects: unused,
      clientProgramPrepareRequestProgramModuleBody: unused, clientProgramRequestProgramModuleIssueCode: unused,
      clientProgramBorrowRequestProgramPlanInput(value, receipt) {
        assert.equal(value, parent); assert.equal(receipt, admission.receipt); return ok(holder);
      },
      clientProgramPreparationBorrowRead(value) {assert.equal(value, holder); return prepared;},
      clientProgramComposedInferOccurrences: () => ok([]), clientProgramSerializationOccurrences: () => [],
      clientProgramAcquisitionCount(value) {assert.equal(value, prepared); return 1;},
      clientProgramAdoptRequestProgramPreparation: unused,
      clientProgramRequestParametersOriginal: () => ok({}),
      clientProgramAbortRequestPreparation(value) {
        assert.equal(value, parent); events.push('abort'); retiring = true;
        if (returned) {
          assert.equal(admission.ports.report(0, 0, 0, 0n, 0n, 0n, 0n, 0n, 0n, 0n, 0, 0, 0), 0);
          assert.equal(admission.ports.status(2), 0);
        }
        return ok(undefined);
      },
      clientProgramPreparationBorrowRetirementStarted(value) {assert.equal(value, holder); return retiring;},
      clientProgramPreparationBorrowReturn(value) {
        assert.equal(value, holder); assert.equal(retiring, true); assert.equal(returned, false);
        returned = true; events.push('return'); return ok(undefined);
      },
    };
    const context = {runtime: moon, preparedEnvironment: {}, retainedRelationOutput: false};
    originals.installation = {sequenceContractOriginal: {moon, admission: {}}};
    const bundle = {sources: [{}]}, callbacks = {
      validator(value) {assert.equal(value, originals);}, retainedValidator(value) {assert.equal(value, originals);},
      async prepare(value) {assert.equal(value, originals);}, read: () => bundle,
      preparationContext(value) {assert.equal(value, originals); events.push('context'); return context;},
      retireInitialPreparation(value, body) {
        assert.equal(value, originals); assert.equal(body, prepared); events.push('retire');
      },
    };
    const view = project ? await prepareOrdinaryProjectSourceManagedInstallation(originals, callbacks)
      : await prepareOrdinarySourceManagedInstallation(originals, callbacks, true);
    const connection = Object.freeze({mode: 'local', owner: 'local', consentRefs: Object.freeze([]), runners: Object.freeze([])});
    try {
      const input = kind === 'program' ? {} : 'SELECT @original AS n';
      const receipt = view.beforeSourceSnapshot(kind, input, {parameters: {original: 9}}, connection);
      assert.deepEqual(events, ['context', 'control', 'begin']);
      const body = view.captureSourceSnapshot(receipt, {kind, input, parameters: {original: 9}}, snapshotClientRequest);
      view.bindSourceSnapshot(receipt, body); const request = {};
      view.bindSourceRequest(receipt, body, request);
      const result = await view.fundedPreparation(request, undefined);
      assert.equal(result.prepared, prepared);
      view.finishSourceProducer(receipt, 'failed');
      assert.equal(returned, true); assert.equal(resources.ordinaryManagedRunStatus(admission.original).stopped, true);
      assert.deepEqual(events, ['context', 'control', 'begin', 'abort', 'retire', 'return', 'abort']);
    } finally {assert.deepEqual(await view.close(), {pending: false});}
  }
});

test('graceful drain retains the original Host identity without reopening preparation', async () => {
  const options = {mode: 'local', owner: 'local'};
  const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
    durability: 'durable', scopeRef: 'scope', capabilities: [], limits: {maxReadWireBytes: 65536,
      maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 65536,
      maxRows: 256, maxBatchRows: 3, maxBatchRetainedValueBytes: 4096}};
  const deferred = () => {let resolve; const promise = new Promise(done => {resolve = done;}); return {promise, resolve};};
  const registry = createEmbeddedHostRegistry(() => true), host = {}, installation = {};
  registry.registerPreparation(host, installation, host);
  const entered = deferred(), released = deferred();
  let closed = false;
  Object.assign(host, {port: {async perform(operation) {
    assert.equal(operation, 'connect'); return profile;
  }}, dispatchOwner: {async drain() {entered.resolve(); await released.promise;
    registry.assertRetainedPreparation(host, installation, host);
  }}, retireTerminalEffects() {}, journal: {close() {}}, store: {close() {}}});
  const connect = () => registry.connect('/retained-original', 'same', () => host,
    options, host);
  const client = await connect();
  const closing = client.close().then(() => {closed = true;});
  await entered.promise;
  assert.equal(closed, false);
  registry.assertRetainedPreparation(host, installation, host);
  assert.throws(() => registry.assertPreparation(host, installation, host),
    /InstalledHostPreparationChanged/);
  for (const [actualHost, actualInstallation, generation] of [
    [{}, installation, host], [host, {}, host], [host, installation, {}],
  ]) assert.throws(() => registry.assertRetainedPreparation(actualHost, actualInstallation, generation),
    /InstalledHostPreparationChanged/);
  await assert.rejects(connect(), /InstalledHostPreparationChanged|ClientHostClosing/);
  released.resolve(); await closing;
  assert.throws(() => registry.assertRetainedPreparation(host, installation, host),
    /InstalledHostPreparationChanged/);
});

test('failed Host initialization cannot lend retained publication identity while cleanup is pending', async () => {
  const registry = createEmbeddedHostRegistry(() => true), host = {}, installation = {};
  registry.registerPreparation(host, installation, host);
  let pending = true;
  const primary = Object.assign(new Error('OriginalInitializationFailure'), {cleanupPending: true,
    cleanupHandle: {status: () => ({pending}), async retry() {pending = false;}}});
  let failure;
  await assert.rejects(registry.connect('/failed-original', 'same', () => {throw primary;},
    {mode: 'local', owner: 'local'}, host), error => {failure = error; return error.cleanupPending === true;});
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.throws(() => registry.assertRetainedPreparation(host, installation, host),
    /InstalledHostPreparationChanged/);
  await failure.cleanupHandle.retry();
  assert.equal(failure.cleanupHandle.status().pending, false);
  assert.throws(() => registry.assertRetainedPreparation(host, installation, host),
    /InstalledHostPreparationChanged/);
});

test('DuckDB original evidence transfer retains the same issuer value and rejects pending or retired access', async t => {
  const original = {}, capture = {}, seen = [];
  const sourceRef = 'connector://fixture/main/records';
  const options = {context: {}, identity: {}, logicalInput: {}, authorityScopeCid: 'authority',
    effectiveDataPolicyCid: 'policy'};
  let live = true, complete;
  class Failure extends Error {constructor(code) {super(code); this.code = code;}}
  const grant = await authorizeLocalDatabase(fileURLToPath(import.meta.url), {sourceRef, authorization: {
    authorize() {
      seen.push(sourceRef);
      return new Promise(resolve => {complete = () => resolve({action: 'dispatch'});});
    },
  }});
  t.after(() => revokeLocalDatabase(grant));
  const access = sourceEvidenceOriginalAccess(grant,
    () => {if (!live) throw new Failure('ClosedSourceCapture');},
    () => capture, held => {assert.equal(held, capture); return sourceRef;},
    (held, context, identity, logicalInput, authorityScopeCid, effectiveDataPolicyCid) => {
      assert.equal(held, capture);
      assert.equal(context, options.context);
      assert.equal(identity, options.identity);
      assert.equal(logicalInput, options.logicalInput);
      assert.equal(authorityScopeCid, options.authorityScopeCid);
      assert.equal(effectiveDataPolicyCid, options.effectiveDataPolicyCid);
      return {$tag: 1, _0: original};
    },
    () => assert.fail('Original evidence does not request a wire form'));
  const preparing = access.prepare(options);
  assert.equal(access.pending(), true);
  assert.throws(() => access.retire(), {code: 'SourceEvidencePending'});
  assert.throws(() => access.take(), {code: 'SourceEvidenceUnavailable'});
  await assert.rejects(access.prepare(options), {code: 'SourceEvidencePending'});
  complete(); await preparing;
  assert.equal(access.pending(), false);
  assert.equal(access.take(), original);
  assert.throws(() => access.take(), {code: 'SourceEvidenceUnavailable'});
  const next = access.prepare(options);
  live = false; complete();
  await assert.rejects(next, {code: 'ClosedSourceCapture'});
  assert.throws(() => access.take(), {code: 'ClosedSourceCapture'});
  // No successful physical retirement was inferred from the failed prepare.
  live = true;
  const retained = access.prepare(options); complete(); await retained;
  access.retire();
  assert.throws(() => access.take(), {code: 'SourceEvidenceUnavailable'});
  assert.equal(seen.length, 3);
});
