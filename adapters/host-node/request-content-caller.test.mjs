import {clientNodeManagedRunInventory, clientNodeReuseManagedPlan, clientNodeRetireManagedComputePlan}
  from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {configuredPreparationOwner} from './test-configured-preparation-owner.mjs';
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
const fail=code=>{throw Object.assign(new Error(code),{code});};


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
    originalCapture() {assert.equal(this, acquiredContent.captured.capture); captures++; return rawCapture;}}}};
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
