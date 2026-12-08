// Real JS control wrapper, with independent compiler-token stand-ins. These
// tests prove the adapter's nominal binding, not MoonBit compiler execution.
import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {request, definition, evidence, planOriginal} from './fixtures/original-plan-journal.mjs';

const limits = {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64};
const ok = _0 => ({$tag: 1, _0});
function fixture(changes = {}) {
  const owner = {}, compilation = {}, value = {};
  const counts = {compiles: 0, projects: 0, bindings: 0, planAdmissions: 0, mapAdmissions: 0};
  const plan = {name: 'compiled_plan', identity: JSON.parse(planOriginal.planViewWire).compiled_plan_cid,
    wire: planOriginal.compiledPlanWire};
  const prepared = {name: 'prepared_invocation', identity: 'prepared-id', wire: evidence.prepared};
  const authorization = {name: 'run_authorization', identity: 'authority-id', wire: evidence.authorization};
  const moon = {
    strategyRemoteManagedOutputEvidenceKind: () => 'unused-fixture-constructor',
    clientProgramCompileLocalValues(original) {assert.equal(original, owner); counts.compiles++; return ok(compilation);},
    clientProgramIssueValuesCompiledRun(original, selected) {assert.equal(original, owner); assert.equal(selected, compilation); return ok(value);},
    clientProgramCompiledRunTemplate: () => prepared,
    clientProgramCompiledRunPlan: () => plan,
    clientProgramCompiledRunPrepared: () => prepared,
    clientProgramCompiledRunAuthorization: () => authorization,
    clientProgramCompiledRunAdmission: () => ({}),
    clientProgramCompiledRunMatches: (selected, original) => selected === value && original === owner,
    clientProgramCheckCompiledRunDefinition: (selected, run) => selected === value && run.identity === definition.identity,
    clientProgramDefinitionCid: original => {assert.equal(original, owner); return request.programDefinitionCid;},
    clientProgramCompiledRunStaticPlanView(selected, original) {
      assert.equal(selected, value); assert.equal(original, owner); counts.projects++; return ok(planOriginal.planViewWire);
    },
    strategyPublicationContractName: token => token.name,
    strategyPublicationContractIdentityField: token => token.name + '_cid',
    strategyPublicationContractIdentity: token => token.identity,
    strategyPublicationContractJson: token => token.wire,
    strategyRunEvidenceName: token => token.name,
    strategyRunEvidenceIdentity: token => token.identity,
    strategyRunEvidenceJson: token => token.wire,
    strategyPublicationAdmit(name, wire) {
      if (name === 'compiled_plan') counts.planAdmissions++;
      return ok({name, wire, identity: JSON.parse(wire)[name + '_cid']});
    },
    strategyRunEvidenceAdmit(name, wire) {
      if (name === 'logical_map') counts.mapAdmissions++;
      const body = JSON.parse(wire), {self_cid, ...preimage} = body;
      const expected = `sha256:${createHash('sha256').update(canonicalText(preimage)).digest('hex')}`;
      return expected !== self_cid ? {$tag: 0, _0: 'independent CID mismatch'} :
        ok({name, wire, identity: self_cid});
    },
    clientProgramCheckSavedRunPlanBinding(compiled, run, viewPlanCid, programCid, readMap) {
      assert.equal(compiled.name, 'compiled_plan'); assert.equal(run.name, 'run_definition');
      if (compiled.identity !== JSON.parse(run.wire).compiled_plan_cid || viewPlanCid !== compiled.identity ||
          JSON.parse(compiled.wire).program_definition_cid !== programCid) return ok(false);
      const map = readMap();
      counts.bindings++; assert.equal(map.name, 'logical_map');
      assert.equal(JSON.parse(map.wire).compiled_plan_cid, compiled.identity); return ok(true);
    },
    ...changes,
  };
  const control = runtimeCore(moon).publicationControl;
  const compiled = control.prepareCheckedClientCompiledRun(owner, 'values', {});
  const run = control.admit('run_definition', definition.wire, limits);
  return {control, compiled, run, owner, moon, counts};
}

test('compiler-issued plan capture does not admit its own output as stored input', () => {
  const f = fixture();
  const selected = f.control.captureOriginalClientRunPlan(f.compiled, f.owner, f.run, limits);
  assert.deepEqual(f.control.originalRunPlanAdmissionEvidence(selected, f.run,
    request.programDefinitionCid, evidence), planOriginal);
  assert.deepEqual({plan: f.counts.planAdmissions, map: f.counts.mapAdmissions,
    bindings: f.counts.bindings}, {plan: 0, map: 0, bindings: 0});
  assert.equal(f.counts.compiles, 1);
  assert.equal(f.counts.projects, 1);
  f.control.readStoredRunPlanOriginal(planOriginal, f.run, request.programDefinitionCid, limits);
  assert.deepEqual({plan: f.counts.planAdmissions, map: f.counts.mapAdmissions,
    bindings: f.counts.bindings}, {plan: 1, map: 1, bindings: 1});
});

test('original map selection retains the actual compiler owner and performs no recompile on read', () => {
  const f = fixture();
  const selected = f.control.captureOriginalClientRunPlan(f.compiled, f.owner, f.run, limits);
  assert.equal(Object.keys(selected).length, 0);
  const original = f.control.originalRunPlanAdmissionEvidence(selected, f.run, request.programDefinitionCid, evidence);
  assert.deepEqual(original, planOriginal); assert.equal(Object.isFrozen(original), true);
  assert.equal(f.control.readStoredRunPlanOriginal(original, f.run, request.programDefinitionCid, limits), planOriginal.planViewWire);
  assert.equal(f.counts.compiles, 1); assert.equal(f.counts.projects, 1); assert.equal(f.counts.bindings, 1);
});

test('copied selections and foreign original Run or preparation are refused', () => {
  const f = fixture();
  assert.throws(() => f.control.captureOriginalClientRunPlan({...f.compiled}, f.owner, f.run, limits), TypeError);
  assert.throws(() => f.control.captureOriginalClientRunPlan(f.compiled, {}, f.run, limits), TypeError);
  assert.throws(() => f.control.captureOriginalClientRunPlan(f.compiled, f.owner, {...f.run}, limits), TypeError);
  const selected = f.control.captureOriginalClientRunPlan(f.compiled, f.owner, f.run, limits);
  for (const [ticket, run, programCid, admitted] of [
    [{}, f.run, request.programDefinitionCid, evidence],
    [selected, {...f.run}, request.programDefinitionCid, evidence],
    [selected, f.run, 'sha256:' + 'f'.repeat(64), evidence],
    [selected, f.run, request.programDefinitionCid, {...evidence, prepared: 'changed'}],
    [selected, f.run, request.programDefinitionCid, {...evidence, authorization: 'changed'}],
  ]) assert.throws(() => f.control.originalRunPlanAdmissionEvidence(ticket, run, programCid, admitted), TypeError);
});

test('restored map checks original Plan Program and self CID without another compilation', () => {
  const f = fixture();
  const changed = JSON.parse(planOriginal.planViewWire);
  changed.compiled_plan_cid = 'sha256:' + 'f'.repeat(64);
  assert.throws(() => f.control.readStoredRunPlanOriginal({...planOriginal,
    planViewWire: JSON.stringify(changed)}, f.run, request.programDefinitionCid, limits), TypeError);
  assert.throws(() => f.control.readStoredRunPlanOriginal(planOriginal, f.run,
    'sha256:' + 'f'.repeat(64), limits), TypeError);
  assert.equal(f.counts.mapAdmissions, 0);
  const tampered = JSON.parse(planOriginal.planViewWire);
  tampered.logical_map.steps[0].names = ['changed'];
  assert.throws(() => f.control.readStoredRunPlanOriginal({...planOriginal,
    planViewWire: JSON.stringify(tampered)}, f.run, request.programDefinitionCid, limits), {code: 'MoonBitHostFailure'});
  assert.equal(f.counts.compiles, 1); assert.equal(f.counts.projects, 0);
});

test('invalid bounds or missing installed projection never fall back to compilation', () => {
  const f = fixture();
  for (const bounds of [null, {...limits, maxWireBytes: 0}, {...limits, maxDepth: '64'}]) {
    assert.throws(() => f.control.captureOriginalClientRunPlan(f.compiled, f.owner, f.run, bounds), TypeError);
  }
  const absent = fixture({clientProgramCompiledRunStaticPlanView: undefined});
  assert.throws(() => absent.control.captureOriginalClientRunPlan(absent.compiled,
    absent.owner, absent.run, limits), {code: 'ClientOperationUnavailable'});
  assert.equal(f.counts.compiles, 1); assert.equal(f.counts.projects, 0);
  assert.equal(absent.counts.compiles, 1);
});

test('compiler-original capture preserves independent stored wire byte ceilings', () => {
  const plan = fixture({clientProgramCompiledRunPlan: () => ({name: 'compiled_plan',
    identity: JSON.parse(planOriginal.planViewWire).compiled_plan_cid,
    wire: 'x'.repeat(limits.maxWireBytes + 1)})});
  const view = fixture({clientProgramCompiledRunStaticPlanView: () =>
    ok('x'.repeat(limits.maxWireBytes + 1))});
  for (const f of [plan, view]) {
    assert.throws(() => f.control.captureOriginalClientRunPlan(f.compiled,
      f.owner, f.run, limits), TypeError);
    assert.equal(f.counts.planAdmissions, 0);
    assert.equal(f.counts.mapAdmissions, 0);
    assert.equal(f.counts.bindings, 0);
  }
});

test('the fixed acknowledgement callback disposes new Facts aliases before returning its original loan', () => {
  // Compiler/loan methods remain explicit ports. The companion real-SQL
  // Journal controls establish when this callback actually receives an ACK.
  const preparation={}, scope={}, factsWire='{"typed":"original-facts-port"}';
  const journal={}, explanation={preparation,scope:undefined,factsWire:undefined,
    offered:false,acknowledged:false,returning:false,journal};
  let f, captures=0, returned=0;
  f=fixture({
    clientProgramCaptureRequestOriginalExplanation(original,compiled,definition){
      assert.equal(original,preparation);
      assert.equal(f.moon.clientProgramCompiledRunMatches(compiled,f.owner),true);
      assert.equal(definition.identity,f.run.identity);
      captures++;return ok(scope);
    },
    clientProgramOriginalExplanationPlanWire(original){assert.equal(original,scope);return ok(planOriginal.planViewWire);},
    clientProgramOriginalExplanationFactsWire(original){assert.equal(original,scope);return ok(factsWire);},
    clientProgramReturnOriginalExplanationCapture(original){
      assert.equal(original,scope);
      assert.equal(explanation.factsWire,undefined);
      assert.equal(explanation.journal,undefined);
      assert.equal(explanation.returning,true);
      returned++;return ok(true);
    },
  });
  // These fixed original methods were captured before admission could await.
  f.moon.clientProgramReturnOriginalExplanationCapture=()=>assert.fail('Changed return method');
  const ticket=f.control.captureOriginalClientRunPlan(f.compiled,f.owner,f.run,limits,explanation);
  assert.equal(captures,1);assert.equal(f.counts.projects,0);
  assert.equal(explanation.preparation,undefined);assert.equal(explanation.scope,scope);
  assert.deepEqual(f.control.originalRunExplanationAdmissionEvidence(ticket,f.run,
    request.programDefinitionCid,evidence),{factsWire});
  assert.equal(explanation.offered,true);assert.equal(returned,0);
  assert.throws(()=>f.control.originalRunExplanationAdmissionEvidence({},f.run,
    request.programDefinitionCid,evidence),TypeError);
  f.control.originalRunExplanationAdmissionAcknowledged(ticket,f.run,request.programDefinitionCid,evidence);
  assert.equal(returned,1);assert.equal(explanation.scope,undefined);
  assert.equal(explanation.factsWire,undefined);assert.equal(explanation.journal,undefined);
  assert.equal(explanation.acknowledged,true);assert.equal(explanation.returning,false);
  f.control.originalRunExplanationAdmissionAcknowledged(ticket,f.run,request.programDefinitionCid,evidence);
  assert.equal(returned,1);
  assert.deepEqual(f.control.originalRunPlanAdmissionEvidence(ticket,f.run,
    request.programDefinitionCid,evidence),planOriginal);
});

test('loan return reentry and declined cleanup retain only the original token and primary', () => {
  const preparation={},scope={},primary=Error('AuthoredOriginalLoanReturnPending');
  const explanation={preparation,scope:undefined,factsWire:undefined,offered:false,
    acknowledged:false,returning:false,journal:{}};
  let f,ticket,returns=0;
  f=fixture({
    clientProgramCaptureRequestOriginalExplanation:()=>ok(scope),
    clientProgramOriginalExplanationPlanWire:()=>ok(planOriginal.planViewWire),
    clientProgramOriginalExplanationFactsWire:()=>ok('{"typed":"facts"}'),
    clientProgramReturnOriginalExplanationCapture(original){
      assert.equal(original,scope);assert.equal(explanation.factsWire,undefined);
      assert.equal(explanation.journal,undefined);returns++;
      assert.throws(()=>f.control.originalRunExplanationAdmissionAcknowledged(ticket,f.run,
        request.programDefinitionCid,evidence),/RunHostOriginalExplanationCleanupPending/u);
      return returns===1 ? {$tag:0,_0:primary} : ok(false);
    },
  });
  ticket=f.control.captureOriginalClientRunPlan(f.compiled,f.owner,f.run,limits,explanation);
  f.control.originalRunExplanationAdmissionEvidence(ticket,f.run,request.programDefinitionCid,evidence);
  assert.throws(()=>f.control.originalRunExplanationAdmissionAcknowledged(ticket,f.run,
    request.programDefinitionCid,evidence),error=>error.cause===primary);
  assert.equal(returns,1);assert.equal(explanation.scope,scope);
  assert.equal(explanation.returning,false);assert.equal(explanation.acknowledged,true);
  f.control.originalRunExplanationAdmissionAcknowledged(ticket,f.run,request.programDefinitionCid,evidence);
  assert.equal(returns,2);assert.equal(explanation.scope,undefined);
});

test('payload ACK keeps SAME original capture for dispatch until manager cleanup without reissuing or retrying', () => {
  const preparation = {}, scope = {}, setup = {}, originalFacts = {};
  const explanation = {preparation, scope: undefined, factsWire: undefined,
    offered: false, acknowledged: false, returning: false, dispatchReady: false, journal: {}};
  let f, ticket, acknowledged = 0, returned = 0, observations = 0;
  f = fixture({
    clientProgramCaptureRequestOriginalExplanation: () => ok(scope),
    clientProgramOriginalExplanationPlanWire: () => ok(planOriginal.planViewWire),
    clientProgramOriginalExplanationFactsWire: () => ok('{"typed":"facts"}'),
    clientProgramAcknowledgeOriginalExplanationCapture(actual) {
      assert.equal(actual, scope);
      assert.equal(explanation.factsWire, undefined);
      assert.equal(explanation.journal, undefined);
      assert.equal(explanation.returning, true);
      assert.throws(() => f.control.originalRunExplanationAdmissionAcknowledged(ticket,
        f.run, request.programDefinitionCid, evidence), /CleanupPending/u);
      acknowledged++; return ok(undefined);
    },
    clientProgramReturnOriginalExplanationCapture() {returned++; return ok(true);},
    clientProgramObserveOriginalDispatchFailure(actual, host) {
      assert.equal(actual, scope); assert.equal(host, setup); observations++;
      return ok(originalFacts);
    },
  });
  // The namespace methods were pinned before any callback could replace them.
  f.moon.clientProgramAcknowledgeOriginalExplanationCapture = () => assert.fail('changed ACK');
  f.moon.clientProgramObserveOriginalDispatchFailure = () => assert.fail('changed observation');
  ticket = f.control.captureOriginalClientRunPlan(f.compiled, f.owner, f.run, limits, explanation);
  assert.equal(f.control.originalClientDispatchFailureAvailable(ticket), false);
  assert.equal(f.control.observeOriginalClientDispatchFailure(ticket, setup), undefined);
  f.control.originalRunExplanationAdmissionEvidence(ticket, f.run, request.programDefinitionCid, evidence);
  f.control.originalRunExplanationAdmissionAcknowledged(ticket, f.run, request.programDefinitionCid, evidence);
  f.control.originalRunExplanationAdmissionAcknowledged(ticket, f.run, request.programDefinitionCid, evidence);
  assert.equal(acknowledged, 1); assert.equal(returned, 0);
  assert.equal(explanation.scope, scope); assert.equal(explanation.dispatchReady, true);
  assert.equal(f.control.originalClientDispatchFailureAvailable(ticket), true);
  assert.equal(f.control.observeOriginalClientDispatchFailure(ticket, setup), originalFacts);
  assert.equal(observations, 1);
  assert.equal(f.control.observeOriginalClientDispatchFailure({}, setup), undefined);
  // The existing manager's actual disposal performs the return, not this ACK.
  explanation.scope = undefined;
  assert.equal(f.control.originalClientDispatchFailureAvailable(ticket), false);
  assert.equal(f.control.observeOriginalClientDispatchFailure(ticket, setup), undefined);
});
