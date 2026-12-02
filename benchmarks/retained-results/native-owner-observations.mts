// Finite correspondence with the real Native Run owner and ledger. These
// counters are not opaque attempt handles or proof of allocator/GC lifetimes.
import assert from 'node:assert/strict';

const liveCapacity = ['heldBytes', 'reservedExecutionBytes',
  'reservedRetentionBytes', 'reservedTransferBytes', 'uncertainTransferBytes'] as const;
const counters = ['task', 'planningWork', 'attempts', 'holdings', ...liveCapacity,
  'environments', 'imports', 'borrowedInputs', 'importedRows',
  'unconfirmedEnvironments', 'importScratchBytes', 'taskDemandBytes'] as const;
type OwnerSample = Record<(typeof counters)[number], number> & {
  boundary: string; retentionLimitBytes?: number; temporaryViews: number; tables: number;
};
type Offer = [task: number, registration: string, estimate: unknown, revision: unknown, transferBytes: unknown,
  retainedBytes: string | number, executionBytes: unknown, work: unknown, requirements: unknown, resident: unknown];
type Assignment = [position: number, estimatedMilliseconds: string, transferBytes: string,
  retainedBytes: string, executionBytes: string, offers: (Offer | null)[]];
type CandidateBody = [version: string, program: unknown, revision: unknown, work: unknown,
  exhaustive: unknown, assignments: Assignment[]];
type SelectionSource = 'OfflineLatency' | 'BoundedLatency' | 'HostProposal' | 'ExternalPolicy';
type Policy = {policy_id: string; revision: string; request_id: string; explanation: string};
export type NativeChoice = {task: number; position: number; revision: number; source: SelectionSource;
  registration: string; name: string; resident: boolean; policy?: Policy};
type Explanation = {kind: string; selection_state: string; assessment_revision: number;
  selection: {dispatch_authorized: boolean; revision: number; reason: string; policy?: Policy;
    remaining_at_selection?: {position: number; estimated_milliseconds: string; transfer_bytes: string;
      retained_bytes: string; execution_bytes: string; rejection: unknown};
    tasks: {task: number; completed: boolean; capability: string; resident_profile: unknown}[]}};
type PlannerMetric = {task: number; value: number};
type NativeAcquisitionChoice = {host: string; provided: readonly string[]; registration: string;
  reason: string; capacityScope: string};
export type NativeOwnerObservations = {
  owners: OwnerSample[]; candidates: {task: number; body: CandidateBody}[]; choices: NativeChoice[];
  explanations: {task: number; body: Explanation}[];
  phases: {boundary: string; elapsedMicroseconds: number}[]; observerMicroseconds: number[];
  acquisitionChoices?: readonly NativeAcquisitionChoice[]; plannerObserverTime: PlannerMetric[]; plannerObserverWork: PlannerMetric[];
};
export type NativeUsage = {attempts: number; holdings: number; peak_retention_bytes?: number};
export type NativeHolding = {task: number; bytes: number; rows?: number; rowsCid?: string};
const parsed = <T,>(lines: readonly string[], prefix: string): T[] => lines.filter(line => line.startsWith(prefix))
  .map(line => JSON.parse(line.slice(prefix.length)));
function safe(value: unknown, label: string): asserts value is number {
  assert(typeof value === 'number' && Number.isSafeInteger(value) && value >= 0,
    `InvalidNativeOwnerQuantity:${label}`);
}

export function nativeOwnerObservations(stdout: string): NativeOwnerObservations & {acquisitionChoices: NativeAcquisitionChoice[]} {
  const lines = stdout.split('\n');
  const owners = parsed<OwnerSample>(lines, 'owner-observation:');
  for (const owner of owners) {
    for (const key of counters) safe(owner[key], key);
    for (const key of ['temporaryViews', 'tables'] as const) {
      assert(Number.isSafeInteger(owner[key]) && owner[key] >= -1,
        `InvalidNativeOwnerQuantity:${key}`);
    }
  }
  const candidates: NativeOwnerObservations['candidates'] = lines.filter(line => line.startsWith('compute-candidates:'))
    .map(line => {
      const match = /^compute-candidates:([1-9][0-9]*):(.*)$/.exec(line);
      assert(match, 'InvalidNativeCandidateObservation');
      return {task: Number(match[1]), body: JSON.parse(match[2])};
    });
  const choices = parsed<NativeChoice>(lines, 'compute-choice:');
  const explanations: NativeOwnerObservations['explanations'] = lines.filter(line => line.startsWith('compute-explanation:'))
    .map(line => {
      const match = /^compute-explanation:([1-9][0-9]*):(.*)$/.exec(line);
      assert(match, 'InvalidNativePlannerExplanation');
      return {task: Number(match[1]), body: JSON.parse(match[2])};
    });
  const acquisitionChoices = parsed<NativeAcquisitionChoice>(lines, 'acquisition-choice:');
  const plannerObserver = (prefix: string) => lines.filter(line => line.startsWith(prefix))
    .map(line => {
      const match = new RegExp('^' + prefix + '([1-9][0-9]*):(0|[1-9][0-9]*)$').exec(line);
      assert(match, 'InvalidNativePlannerObserver');
      const task = Number(match[1]), value = Number(match[2]);
      safe(task, 'planner-task'); safe(value, 'planner-observer');
      return {task, value};
    });
  const plannerObserverTime = plannerObserver('planner-observer-us:');
  const plannerObserverWork = plannerObserver('planner-observer-work:');
  for (const choice of choices) {
    const before = lines.findIndex(line => line.startsWith('compute-candidates:' + choice.task + ':'));
    const chosen = lines.findIndex(line => line.startsWith('compute-choice:') &&
      JSON.parse(line.slice('compute-choice:'.length)).task === choice.task);
    const explained = lines.findIndex(line => line.startsWith('compute-explanation:' + choice.task + ':'));
    const after = lines.findIndex(line => line.startsWith('task-elapsed-us:' + choice.task + ':'));
    assert(before >= 0 && explained > before && chosen > explained && after > chosen,
      'NativeChoiceNotObservedBeforeCompletion');
  }
  const phases = lines.filter(line => line.startsWith('phase-time-us:'))
    .map(line => {
      const match = /^phase-time-us:([a-z-]+):(0|[1-9][0-9]*)$/.exec(line);
      assert(match, 'InvalidNativePhaseObservation');
      const elapsedMicroseconds = Number(match[2]);
      safe(elapsedMicroseconds, 'phase');
      return {boundary: match[1], elapsedMicroseconds};
    });
  const observerMicroseconds = lines.filter(line =>
    line.startsWith('observer-elapsed-us:')).map(line => {
    const value = Number(line.slice('observer-elapsed-us:'.length));
    safe(value, 'observer');
    return value;
  });
  assert.equal(observerMicroseconds.length, owners.length,
    'MissingNativeObserverInterval');
  return {owners, candidates, choices, explanations, phases, observerMicroseconds,
    acquisitionChoices, plannerObserverTime, plannerObserverWork};
}

export function admitNativeOwnerObservations(observations: NativeOwnerObservations,
  taskHoldings: readonly NativeHolding[], selected: readonly (string | undefined)[],
  finalUsage: NativeUsage, retainedLimitBytes?: bigint | number) {
  const {owners, candidates, choices, phases, observerMicroseconds} = observations;
  // Current materializing constructors fund actual growth on the same Task.
  // The selected offer remains its startup admission, not its final holding.
  // Bind this observation to the invoking case's original Run policy; an
  // observed, self-selected larger limit cannot stand in for that policy.
  const hasRunLimit = owners.some(owner => Object.hasOwn(owner, 'retentionLimitBytes'));
  let runLimit: bigint | undefined;
  if (hasRunLimit) {
    assert((typeof retainedLimitBytes === 'bigint' && retainedLimitBytes >= 0n) ||
      (typeof retainedLimitBytes === 'number' && Number.isSafeInteger(retainedLimitBytes) && retainedLimitBytes >= 0),
    'MissingNativeRunRetentionLimit');
    const limit = BigInt(retainedLimitBytes);
    runLimit = limit;
    for (const owner of owners) {
      safe(owner.retentionLimitBytes, 'retentionLimitBytes');
      assert.equal(BigInt(owner.retentionLimitBytes), runLimit,
        'NativeRunRetentionLimitMismatch');
      assert(BigInt(owner.heldBytes) + BigInt(owner.reservedRetentionBytes) <= limit,
        'NativeOwnerExceedsRunRetentionLimit');
    }
    const peak = finalUsage.peak_retention_bytes;
    safe(peak, 'peak_retention_bytes');
    assert(BigInt(peak) <= limit,
      'NativePeakExceedsRunRetentionLimit');
    for (const owner of owners) assert(BigInt(owner.heldBytes) +
      BigInt(owner.reservedRetentionBytes) <= BigInt(peak),
    'NativeOwnerExceedsRecordedRetentionPeak');
  }
  const ids = taskHoldings.map(holding => holding.task);
  for (const key of ['plannerObserverTime', 'plannerObserverWork'] as const) {
    assert.deepEqual(observations[key]?.map(item => item.task), ids,
      'MissingNativePlannerObserver');
  }
  assert.deepEqual(candidates.map(item => item.task), ids,
    'MissingNativePlannerCandidates');
  assert.deepEqual(choices.map(item => item.task), ids,
    'MissingNativePlannerChoice');
  assert.deepEqual(observations.explanations?.map(item => item.task), ids,
    'MissingNativePlannerExplanation');
  assert.deepEqual(owners.map(item => [item.boundary, item.task]),
    [...ids.flatMap(task => [['before-task', task], ['after-task', task]]),
      ...['before-close', 'after-close', 'duplicate-close'].map(boundary =>
        [boundary, ids.at(-1)])], 'MissingNativeOwnerBoundary');
  assert.equal(owners[0].attempts, 0, 'UnattributedNativeInitialAttempt');
  assert.equal(owners[0].holdings, 0, 'UnattributedNativeInitialHolding');
  const attempts = ids.map((task, index) => {
    const before = owners[index * 2], after = owners[index * 2 + 1];
    if (index > 0) assert.deepEqual(before, {...owners[index * 2 - 1],
      boundary: 'before-task', task}, 'NativeOwnerChangedBetweenTasks');
    const environments = after.environments - before.environments;
    const imports = after.imports - before.imports;
    assert(environments >= 0 && imports >= 0, 'NativeOwnerCounterRetreat');
    // These registered cases import already-owned cells, not a retained wire.
    // Environment capacity and cell-import scratch settle their unused attempt
    // slots; their observation counts do not add consumed parent attempts.
    // Keep one exact task debit, independently of those cold/reuse counters.
    assert.equal(after.attempts - before.attempts, 1,
      'UnattributedNativePhysicalAttempt');
    assert.equal(after.holdings - before.holdings, 1,
      'NativeTaskHoldingCorrespondence');
    const retainedChargeBytes = after.heldBytes - before.heldBytes;
    assert(retainedChargeBytes >= taskHoldings[index].bytes,
      'NativeSealedHoldingUndercharged');
    assert(after.reservedExecutionBytes >= 0);
    assert.equal(after.unconfirmedEnvironments, 0,
      'NativeResidentTransactionUnconfirmed');
    const body = candidates[index].body;
    assert(Array.isArray(body) && body[0] === 'actql-policy-candidates/0.1' &&
      Array.isArray(body[5]), 'InvalidNativePlannerProjection');
    const choice = choices[index];
    assert.equal(choice.name, selected[index], 'NativeExecutionSelectionChanged');
    const assignments: Assignment[] = body[5];
    const assignment = assignments.find(candidate => candidate[0] === choice.position);
    assert(assignment, 'NativeChoiceOutsideCandidateSet');
    const offer = assignment[5].find(offer => offer?.[0] === task);
    assert(offer && offer[1] === choice.registration,
      'NativeChoiceRegistrationMismatch');
    const explanation = observations.explanations[index].body;
    const selection = explanation.selection;
    assert(explanation.kind === 'host-private-strategy-explanation/0.1' &&
      explanation.selection_state === 'selected' && selection?.dispatch_authorized &&
      selection.revision === choice.revision &&
      explanation.assessment_revision === choice.revision,
    'NativeExplanationSelectionMismatch');
    assert(selection.remaining_at_selection?.position === choice.position &&
      selection.remaining_at_selection.rejection === null,
    'NativeExplanationAssessmentMismatch');
    const assessment = selection.remaining_at_selection;
    assert.deepEqual([assessment.estimated_milliseconds, assessment.transfer_bytes,
      assessment.retained_bytes, assessment.execution_bytes], assignment.slice(1, 5),
    'NativeExplanationProjectionMismatch');
    const selectedTask = selection.tasks.find(item => item.task === task);
    assert(selectedTask && selectedTask.completed === false &&
      selectedTask.capability === choice.name &&
      (selectedTask.resident_profile !== null) === choice.resident,
    'NativeExplanationTaskMismatch');
    assert.equal(selection.reason,
      {OfflineLatency: 'estimated_fastest', BoundedLatency: 'bounded_frontier',
        HostProposal: 'host_preferred', ExternalPolicy: 'external_policy'}[choice.source],
    'NativeExplanationReasonMismatch');
    if (choice.source === 'ExternalPolicy') {
      assert(selection.policy && typeof selection.policy.policy_id === 'string' &&
        typeof selection.policy.revision === 'string' && typeof selection.policy.request_id === 'string' &&
        typeof selection.policy.explanation === 'string', 'NativePolicyExplanationMissing');
      assert.deepEqual(selection.policy, choice.policy, 'NativePolicyExplanationMismatch');
    }
    if (runLimit !== undefined) {
      const startup = BigInt(offer[5]);
      assert(startup >= 0n && BigInt(before.heldBytes) +
        BigInt(before.reservedRetentionBytes) + startup <= runLimit,
      'NativeStartupExceedsAvailableRetention');
    } else {
      // Legacy observations have no independent Run ceiling. Keep their
      // stricter static-offer check rather than infer funding from usage.
      assert(BigInt(retainedChargeBytes) <= BigInt(offer[5]),
        'NativeHoldingExceedsSelectedBound');
    }
    assert.equal(offer[9] !== null, choice.resident,
      'NativeChoiceResidentMismatch');
    if (choice.resident) {
      assert(after.environments > 0 && after.reservedExecutionBytes > 0,
        'NativeResidentReservationReleasedEarly');
    } else {
      assert.equal(environments + imports, 0,
        'NativeNonresidentTaskCreatedResidentAttempt');
    }
    return {task, compute: 1, environments, imports,
      canonicalRowsBytes: taskHoldings[index].bytes, retainedChargeBytes,
      selectedRetentionBoundBytes: offer[5],
      physicalAttempts: after.attempts - before.attempts};
  });
  const beforeClose = owners.at(-3), afterClose = owners.at(-2);
  assert(beforeClose && afterClose);
  assert.deepEqual(beforeClose, {...owners.at(-4), boundary: 'before-close'},
    'NativeHoldingLostBeforeClose');
  assert.equal(afterClose.attempts, beforeClose.attempts);
  assert.equal(afterClose.holdings, 0, 'NativeOwnerHoldingCleanupPending');
  for (const field of liveCapacity) assert.equal(afterClose[field], 0,
    `NativeOwnerClosePending:${field}`);
  assert.deepEqual(owners.at(-1), {...afterClose, boundary: 'duplicate-close'},
    'NativeDuplicateCloseChangedOwner');
  assert.equal(finalUsage.attempts, afterClose.attempts);
  assert.equal(finalUsage.holdings, afterClose.holdings);
  assert(phases.length > 1 && new Set(phases.map(item => item.boundary)).size ===
    phases.length, 'MissingNativePhaseBoundaries');
  for (let index = 1; index < phases.length; index++) assert(
    phases[index].elapsedMicroseconds >= phases[index - 1].elapsedMicroseconds,
    'NativePhaseClockRetreat');
  const phaseIntervals = phases.map((phase, index) => ({...phase,
    precedingIntervalMicroseconds: phase.elapsedMicroseconds -
      (phases[index - 1]?.elapsedMicroseconds ?? 0)}));
  return Object.freeze({scope: 'successful tasks and explicit Run close',
    attempts, observations, phaseIntervals,
    observerMicroseconds: observerMicroseconds.reduce((sum, value) => sum + value, 0),
    plannerObserverMicroseconds: observations.plannerObserverTime.reduce((sum, item) => sum + item.value, 0),
    plannerObserverWork: observations.plannerObserverWork.reduce((sum, item) => sum + item.value, 0),
    accounting: 'spent attempt counters, live holdings, sealed holding bytes and live reservations',
    timing: 'enclosing elapsed boundaries; nested task/observer intervals are not additive'});
}
