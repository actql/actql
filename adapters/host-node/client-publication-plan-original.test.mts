import test from 'node:test';
import assert from 'node:assert/strict';
import {checkedLocalOutputLimits} from './local-publication-limit-projection.mjs';
import {acquiredKeyedTaskPublicationPlan} from './local-acquired-task-publication.mjs';
import {localOutputLimits} from './local-publication-limits.mjs';
import {resultOutputLimitFields} from '../host-common/result-output-limits.mjs';
import * as clockRuntime from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';

type LegacyProjection = (moon: object, prepared: object, original?: unknown) => ReturnType<typeof checkedLocalOutputLimits>;
type PlanOptions = Parameters<typeof acquiredKeyedTaskPublicationPlan>[0];
type CompilationPolicy = Parameters<PlanOptions['control']['issueCheckedClientCompiledInvocation']>[2];

test('publication phase dispatch preserves nominal owners and rejects invalid projection instead of legacy fallback',()=>{
 const prepared={},original={},live={},calls: unknown[][]=[];
 const vector=resultOutputLimitFields.map(()=>1);
 const moon={
  clientProgramPreparedLocalPublicationLimits:(...args: unknown[])=>{calls.push(['preparation',...args]);return vector;},
  clientProgramInstalledManagedPublicationLimits:(...args: unknown[])=>{calls.push(['installed',...args]);return vector;},
 };
 checkedLocalOutputLimits(moon,prepared,{kind:'preparation',value:original});
 checkedLocalOutputLimits(moon,prepared,{kind:'installed_run',value:live});
 assert.throws(()=>(checkedLocalOutputLimits as LegacyProjection)(moon,prepared),/InvalidCheckedLocalPublicationOriginal/);
 assert.strictEqual(calls[0][1],original);assert.strictEqual(calls[0][2],prepared);
 assert.strictEqual(calls[1][1],live);assert.strictEqual(calls[1][2],prepared);
 assert.deepEqual(calls.map(c=>c[0]),['preparation','installed']);
 moon.clientProgramInstalledManagedPublicationLimits=()=>[];
 assert.throws(()=>checkedLocalOutputLimits(moon,prepared,{kind:'installed_run',value:live}),/InvalidCheckedLocalPublicationLimits/);
 assert.equal(calls.length,2);
 assert.throws(()=>(checkedLocalOutputLimits as LegacyProjection)(moon,prepared,{kind:'other',value:live}),/InvalidCheckedLocalPublicationOriginal/);
});

// Exercise the keyed publication plan with explicit Core, Source and invocation ports.
function capturedPublicationFixture(mode: 'managed' | 'malformed' | 'foreign' | 'legacy' = 'managed') {
  const prepared = {}, live = {}, compiled = {}, definition = {}, evidence = [{}, {}];
  const request = {};
  const acquired = {compiled, runDefinition: definition, compiledPlan: {identity: 'compiled'}, createdAt: 'start',
    requestIdentity: request, publicationPreparation: mode === 'legacy' ? undefined : live};
  const captures = [0, 1].map(index => ({logicalInput: {}, identity: {}, requirement: {},
    checkedSource: {}, capture: {source: () => index}}));
  const vector = resultOutputLimitFields.map((name, index) => index + 128);
  const seen = {limits: 0, publication: 0};
  const foreign = Error('OriginalPublicationOwnerRefusal');
  const moon = {
    clientProgramPublicationDataPolicyCid: (original: unknown) => {assert.equal(original, prepared); return 'policy';},
    clientProgramCapturedSourceMatches: (original: unknown) => original === prepared,
    clientProgramCapturedTaskSourceMatches: (original: unknown) => original === prepared,
    clientProgramCapturedSourceLogicalCid: (identity: unknown) => captures.findIndex(value => value.identity === identity),
    clientProgramDefinitionCid: (original: unknown) => {assert.equal(original, prepared); return 'program';},
    clientProgramResultCount: (original: unknown) => {assert.equal(original, prepared); return 0;},
    clientProgramInstalledManagedPublicationLimits(original: unknown, program: unknown) {
      seen.limits++;
      assert.equal(original, live); assert.equal(program, prepared);
      if (mode === 'foreign') throw foreign;
      return mode === 'malformed' ? [] : vector;
    },
  };
  const control = {
    selectLocalNodePublicationClock: runtimeCore(clockRuntime).publicationControl.selectLocalNodePublicationClock,
    issueProgramInitialRetention(owner: unknown, program: unknown, actualRequest: unknown) {
      assert.strictEqual(owner, live); assert.strictEqual(program, prepared);
      assert.strictEqual(actualRequest, request); return {};
    },
    seal: () => ({}), // Existing complete standalone path, not managed admission.
    preparedClientNormalizationEvidence() { seen.publication++; return {}; },
    preparedClientAuthoringContextEvidence: () => ({}),
    checkClientCompiledRunOwner(original: unknown, program: unknown) {assert.equal(original, compiled); assert.equal(program, prepared);},
    issueCheckedClientCompiledInvocation(original: unknown, run: unknown, fields: CompilationPolicy, _limits: unknown, _owner: unknown, program: unknown) {
      assert.equal(original, compiled); assert.equal(run, definition); assert.equal(program, prepared);
      assert.equal(fields.dataPolicyCid, 'policy'); return {observation: {}, invocation: {}};
    },
    keyedLookupPublicationEvidence(original: unknown) {assert.equal(original, evidence[1]); return {logicalRelationCid: 'right', source: evidence[1]};},
  };
  const managedRun = mode === 'legacy' ? undefined : live;
  const context = {moon, control, acquired, preparedProgram: prepared, managedRun,
    held: {plan: acquired, managedRun}, sources: captures.map((captured, index) => ({captured, sourceEvidence: evidence[index]})),
    captured: captures[0], sourceEvidence: evidence[0], keyedObservation: {observation: evidence[1]},
    authorityScopeCid: 'authority', effectiveDataPolicyCid: 'policy', captureStartedAt: 'start', captureCompletedAt: 'end',
    namespaceId: 'namespace', storeAuthorityCid: 'store', now: () => 'end'};
  return {run: () => acquiredKeyedTaskPublicationPlan({...context,
    publicationOriginal: managedRun === undefined ? undefined : {kind: 'installed_run', value: managedRun},
    now: () => '2026-11-19T00:00:00.000Z'} as unknown as PlanOptions), seen, vector, foreign};
}

test('keyed publication plan preserves checked same-Run output limits and rejects invalid originals', () => {
  const original = capturedPublicationFixture();
  const plan = original.run();
  assert.deepEqual(plan.outputLimits, Object.fromEntries(resultOutputLimitFields.map((name, index) => [name, original.vector[index]])));
  assert.deepEqual(original.seen, {limits: 1, publication: 1});
  const malformed = capturedPublicationFixture('malformed');
  assert.throws(malformed.run, /InvalidCheckedLocalPublicationLimits/);
  assert.deepEqual(malformed.seen, {limits: 1, publication: 0});
  const foreign = capturedPublicationFixture('foreign');
  assert.throws(foreign.run, error => error === foreign.foreign);
  assert.deepEqual(foreign.seen, {limits: 1, publication: 0});
  const legacy = capturedPublicationFixture('legacy');
  assert.deepEqual(legacy.run().outputLimits, localOutputLimits);
  assert.deepEqual(legacy.seen, {limits: 0, publication: 1});
});
