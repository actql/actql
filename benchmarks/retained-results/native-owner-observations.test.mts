import assert from 'node:assert/strict';
import test from 'node:test';
import {nativeOwnerObservations, admitNativeOwnerObservations} from './native-owner-observations.mjs';
import type {NativeOwnerObservations, NativeHolding, NativeUsage} from './native-owner-observations.mjs';

type Evidence = {observations: NativeOwnerObservations; holdings: NativeHolding[];
  selected: string[]; final: NativeUsage};
type Mutation = [name: string, mutate: (evidence: Evidence) => void, issue: RegExp, limit?: bigint];

function evidence(): Evidence {
  const base = {task: 1, planningWork: 0, attempts: 0, holdings: 0, heldBytes: 0,
    reservedExecutionBytes: 0, reservedRetentionBytes: 0, reservedTransferBytes: 0,
    uncertainTransferBytes: 0, environments: 0, imports: 0, borrowedInputs: 0,
    importedRows: 0, unconfirmedEnvironments: 0, importScratchBytes: 0,
    taskDemandBytes: 0, temporaryViews: 0, tables: 0};
  const held = {...base, planningWork: 2, attempts: 1, holdings: 1, heldBytes: 40,
    reservedExecutionBytes: 128, environments: 1, imports: 1, importedRows: 2,
    tables: 2};
  const closed = {...held, holdings: 0, heldBytes: 0, reservedExecutionBytes: 0, tables: 0};
  const offer: NonNullable<NativeOwnerObservations['candidates'][number]['body'][5][number][5][number]> = [1, 'duckdb', '2', 1, '0', '64', '512', '0', [], ['128']];
  return {observations: {
    owners: [{...base, boundary: 'before-task'}, {...held, boundary: 'after-task'},
      {...held, boundary: 'before-close'}, {...closed, boundary: 'after-close'},
      {...closed, boundary: 'duplicate-close'}],
    candidates: [{task: 1, body: ['actql-policy-candidates/0.1', 'program',
      0, 1, true, [[0, '3', '0', '64', '512', [null, offer]]]]}],
    choices: [{task: 1, position: 0, revision: 1, source: 'OfflineLatency',
      registration: 'duckdb', name: 'duckdb', resident: true}],
    explanations: [{task: 1, body: {
      kind: 'host-private-strategy-explanation/0.1', selection_state: 'selected',
      assessment_revision: 1, selection: {dispatch_authorized: true, revision: 1,
        reason: 'estimated_fastest', remaining_at_selection: {position: 0,
          estimated_milliseconds: '3', transfer_bytes: '0', retained_bytes: '64',
          execution_bytes: '512', rejection: null}, tasks: [{task: 1,
          completed: false, capability: 'duckdb', resident_profile: {}}]}}}],
    phases: [{boundary: 'application', elapsedMicroseconds: 4},
      {boundary: 'cleanup-end', elapsedMicroseconds: 20}],
    observerMicroseconds: [1, 1, 1, 1, 1],
    plannerObserverTime: [{task: 1, value: 2}],
    plannerObserverWork: [{task: 1, value: 1}]},
  holdings: [{task: 1, rows: 2, rowsCid: 'oracle', bytes: 12}],
  selected: ['duckdb'], final: {attempts: 1, holdings: 0}};
}
const admit = (e: Evidence) => admitNativeOwnerObservations(e.observations, e.holdings,
  e.selected, e.final);

test('resident environment/import observations stay separate from consumed parent task attempts', () => {
  const result = admit(evidence());
  assert.deepEqual(result.attempts, [{task: 1, compute: 1, environments: 1,
    imports: 1, canonicalRowsBytes: 12, retainedChargeBytes: 40,
    selectedRetentionBoundBytes: '64', physicalAttempts: 1}]);
  assert.equal(result.observerMicroseconds, 5);
  assert.equal(result.phaseIntervals[1].precedingIntervalMicroseconds, 16);
});
const mutations: Mutation[] = [
  ['unsupported candidate contract', e => { e.observations.candidates[0].body[0] = 'unsupported-policy-candidates'; }, /InvalidNativePlannerProjection/],
  ['extra parent attempt despite matching final totals and cold environment/import', e => {
    for (const owner of e.observations.owners.slice(1)) owner.attempts++;
    e.final.attempts++;
  }, /UnattributedNativePhysicalAttempt/],
  ['missing intermediate owner', e => { e.observations.owners.splice(1, 1); }, /MissingNativeOwnerBoundary/],
  ['wrong registration', e => { e.observations.choices[0].registration = 'local'; }, /NativeChoiceRegistrationMismatch/],
  ['explanation for another revision', e => { e.observations.explanations[0].body.selection.revision++; }, /NativeExplanationSelectionMismatch/],
  ['explanation for another assessment', e => { e.observations.explanations[0].body.selection.remaining_at_selection!.position++; }, /NativeExplanationAssessmentMismatch/],
  ['post-execution explanation', e => { e.observations.explanations[0].body.selection.tasks[0].completed = true; }, /NativeExplanationTaskMismatch/],
  ['invented selection reason', e => { e.observations.explanations[0].body.selection.reason = 'host_preferred'; }, /NativeExplanationReasonMismatch/],
  ['wrong resident choice', e => { e.observations.choices[0].resident = false; }, /NativeExplanationTaskMismatch/],
  ['holding remains after close', e => { e.observations.owners[3].holdings = 1; }, /NativeOwnerHoldingCleanupPending/],
  ['early holding release', e => { e.observations.owners[2].heldBytes = 0; }, /NativeHoldingLostBeforeClose/],
  ['early environment release', e => { e.observations.owners[1].reservedExecutionBytes = 0; }, /NativeResidentReservationReleasedEarly/],
  ['duplicate close changes live count', e => { e.observations.owners[4].holdings++; }, /NativeDuplicateCloseChangedOwner/],
  ['excess retention', e => { e.observations.candidates[0].body[5][0][5][1]![5] = '30'; }, /NativeHoldingExceedsSelectedBound/],
  ['clock retreat', e => { e.observations.phases[1].elapsedMicroseconds = 1; }, /NativePhaseClockRetreat/],
];
for (const [name, mutate, issue] of mutations) test(`refuse ${name}`, () => {
  const e = evidence(); mutate(e); assert.throws(() => admit(e), issue);
});

test('parse actual owner output and refuse missing observer timings', () => {
  const e = evidence().observations;
  const stdout = e.owners.map(value => 'owner-observation:' + JSON.stringify(value)).join('\n');
  assert.throws(() => nativeOwnerObservations(stdout), /MissingNativeObserverInterval/);
});

test('external policy explanation must agree with the actually selected history', () => {
  const e = evidence(), policy = {policy_id:'local',revision:'policy',request_id:'held',explanation:'task-processing only'};
  e.observations.choices[0].source = 'ExternalPolicy';
  e.observations.choices[0].policy = policy;
  Object.assign(e.observations.explanations[0].body.selection, {reason:'external_policy',policy:{...policy}});
  admit(e);
  e.observations.explanations[0].body.selection.policy!.revision = 'other';
  assert.throws(() => admit(e), /NativePolicyExplanationMismatch/);
});

function fundedGrowthEvidence() {
  const e = evidence();
  // The same Run initially admits a 64-byte offer, then retains 80 bytes
  // after its constructor grows. This is diagnostic DATA, not a grow proof.
  for (const owner of e.observations.owners) {
    owner.retentionLimitBytes = 128;
    if (owner.heldBytes !== 0) owner.heldBytes = 80;
  }
  e.final.peak_retention_bytes = 80;
  return e;
}
const admitGrowth = (e: Evidence, limit = 128n) => admitNativeOwnerObservations(
  e.observations, e.holdings, e.selected, e.final, limit);

test('same Run growth is checked against original policy and observed peak, independently of startup', () => {
  const result = admitGrowth(fundedGrowthEvidence());
  assert.equal(result.attempts[0].retainedChargeBytes, 80);
  assert.equal(result.attempts[0].selectedRetentionBoundBytes, '64');
});

test('same Run growth refuses a missing original policy', () => {
  const e = fundedGrowthEvidence();
  assert.throws(() => admitNativeOwnerObservations(e.observations, e.holdings,
    e.selected, e.final), /MissingNativeRunRetentionLimit/);
});

const growthMutations: Mutation[] = [
  ['foreign original policy', () => {}, /NativeRunRetentionLimitMismatch/, 256n],
  ['consistent foreign observed policy', e => {
    for (const owner of e.observations.owners) owner.retentionLimitBytes = 256;
  }, /NativeRunRetentionLimitMismatch/],
  ['changed observed policy', e => { e.observations.owners[1].retentionLimitBytes = 256; }, /NativeRunRetentionLimitMismatch/],
  ['partial observed policy', e => { delete e.observations.owners[0].retentionLimitBytes; }, /InvalidNativeOwnerQuantity:retentionLimitBytes/],
  ['malformed observed policy', e => { e.observations.owners[0].retentionLimitBytes = 128.5; }, /InvalidNativeOwnerQuantity:retentionLimitBytes/],
  ['overbudget holding', e => { e.observations.owners[1].heldBytes = 129; }, /NativeOwnerExceedsRunRetentionLimit/],
  ['overbudget coheld reservation', e => { e.observations.owners[1].reservedRetentionBytes = 49; }, /NativeOwnerExceedsRunRetentionLimit/],
  ['overbudget peak', e => { e.final.peak_retention_bytes = 129; }, /NativePeakExceedsRunRetentionLimit/],
  ['underreported peak', e => { e.final.peak_retention_bytes = 79; }, /NativeOwnerExceedsRecordedRetentionPeak/],
  ['missing peak', e => { delete e.final.peak_retention_bytes; }, /InvalidNativeOwnerQuantity:peak_retention_bytes/],
  ['unavailable startup', e => { e.observations.candidates[0].body[5][0][5][1]![5] = '129'; }, /NativeStartupExceedsAvailableRetention/],
  ['startup beside a coheld reservation', e => { e.observations.owners[0].reservedRetentionBytes = 65; }, /NativeStartupExceedsAvailableRetention/],
];
for (const [name, mutate, issue, limit = 128n] of growthMutations) test(`same Run growth refuses ${name}`, () => {
  const e = fundedGrowthEvidence(); mutate(e);
  assert.throws(() => admitNativeOwnerObservations(e.observations, e.holdings,
    e.selected, e.final, limit), issue);
});

test('removing all limit observations cannot waive the strict legacy offer bound', () => {
  const e = fundedGrowthEvidence();
  for (const owner of e.observations.owners) delete owner.retentionLimitBytes;
  assert.throws(() => admitGrowth(e), /NativeHoldingExceedsSelectedBound/);
});
