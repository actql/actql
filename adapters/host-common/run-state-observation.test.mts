import assert from 'node:assert/strict';
import test from 'node:test';
import {issueInstalledRunObservationKey, prepareInstalledRunStateObservation,
  issueInstalledUnpublishedRunState} from './run-state-observation.mjs';

const state = Object.freeze({runId: 'run-a',
  observedAt: '2026-09-30T00:00:00.000Z', resultNames: ['answer'],
  dispatchReserved: true, preDispatchFailureConfirmed: false,
  cancelledBeforeStart: false, observedTerminalOutcome: 'none',
  executionUnknown: true});
const control = Object.freeze({revision: 3, cancellationRequested: true,
  physicallyUnstarted: false, preDispatchFailureConfirmed: false,
  physicalCloseConfirmed: false});

test('installed Run keys marshal absence separately and retain common refusal', () => {
  const calls: Parameters<Parameters<typeof issueInstalledRunObservationKey>[0]['clientProgramRunObservationKey']>[] = [];
  const moon = {clientProgramRunObservationKey(...args: Parameters<Parameters<
    typeof issueInstalledRunObservationKey>[0]['clientProgramRunObservationKey']>) {
    calls.push(args);
    return undefined;
  }};
  for (const [cleanupPending, physicalCloseConfirmed] of [
    [undefined, undefined], [undefined, false], [false, false],
    [true, true], [false, true],
  ] as const) {
    assert.equal(issueInstalledRunObservationKey(moon, {
      outcome: 'running', revision: 7, cleanupPending, physicalCloseConfirmed,
    }), undefined);
  }
  assert.deepEqual(calls, [
    ['running', 7n, false, false, false, false],
    ['running', 7n, false, false, false, false],
    ['running', 7n, true, false, false, false],
    ['running', 7n, true, true, true, true],
    ['running', 7n, true, false, true, true],
  ]);
});

test('installed unpublished state supplies the original physical-control inputs', () => {
  const moon = {
    clientProgramIssueControlledUnpublishedRunState(...args: unknown[]) {
      assert.deepEqual(args, ['run-a', state.observedAt, ['answer'], true, false, false, 'none', true]);
      return {$tag: 1, _0: '{"status":"needs_reconciliation"}'};
    },
  };
  assert.deepEqual(issueInstalledUnpublishedRunState(moon, state), {status: 'needs_reconciliation'});
});

test('installed request projection returns one revisioned state and preserves the original failure', () => {
  const issue = {kind: 'InvalidObservation'};
  const input = {state: {run_id: 'run-a'}, runId: 'run-a', revision: 7, priorKey: 'prior', control};
  const moon = {clientProgramProjectRunState(...args: unknown[]) {
    assert.deepEqual(args, ['{"run_id":"run-a"}', 'run-a', 7n, true, 'prior', 3, true, false, false, false]);
    return {$tag: 1, _0: {key: 'next', revision: 8n, wire: '{"revision":8}'}};
  }};
  assert.deepEqual(prepareInstalledRunStateObservation(moon, input),
    {key: 'next', revision: 8, wire: '{"revision":8}'});
  assert.throws(() => prepareInstalledRunStateObservation({
    clientProgramProjectRunState: () => ({$tag: 0, _0: issue}),
  }, input), {code: 'MoonBitHostFailure', cause: issue});
});
