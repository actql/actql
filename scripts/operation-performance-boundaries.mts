import {outcome, requireValue} from './operation-performance-sample-summary.mjs';

type BoundaryObservation = {case: string} & Readonly<Record<string, unknown>>;
type Expectations = Readonly<Record<string, Readonly<Record<string, unknown>>>>;

export const boundaryExpectations = Object.freeze({
  'deny-before-operation': {outcome: 'rejected', sends: 0},
  'policy-before-dispatch': {outcome: 'rejected', sends: 0},
  'target-before-dispatch': {outcome: 'rejected', sends: 0},
  'key-before-dispatch': {outcome: 'rejected', sends: 0},
  'reentry-revision': {staleFrameRejected: true},
  'foreign-cache': {outcome: 'rejected'},
  'used-row-tamper': {outcome: 'rejected'},
  'unrelated-row-corruption': {targetSucceeded: true, targetUnrelatedRows: 0, explicitIntegrityDetected: true},
  'index-original-mismatch': {outcome: 'rejected', blindResends: 0},
  'concurrent-claim': {dispatches: 1},
  'commit-unknown': {outcome: 'unknown', blindResends: 0},
  'send-reply-lost': {outcome: 'unknown', blindResends: 0},
  'chunk-interrupted': {incompleteRejected: true, resourcesAccounted: true},
  'configuration-missing': {outcome: 'rejected', regrants: 0, rekeys: 0},
  'cancel-or-budget': {additionalWorkStopped: true, cleanupPossible: true, overwrittenAsSuccess: false},
  'reopen-cache-miss': {sameRun: true, newRuns: 0},
});
for (const expectation of Object.values(boundaryExpectations)) Object.freeze(expectation);
export function assessBoundaries(rows: readonly BoundaryObservation[]) {
  return assessBoundarySet(rows, boundaryExpectations);
}

export function assessBoundarySet(rows: readonly BoundaryObservation[], expectations: Expectations) {
  const failures = [], missing = [], seen = new Set();
  for (const row of rows) {
    const fields = expectations[row.case];
    requireValue(fields && Object.hasOwn(expectations, row.case) && !seen.has(row.case), 'Duplicate or unknown boundary case');
    seen.add(row.case);
    for (const [key, expected] of Object.entries(fields)) {
      if (!Object.hasOwn(row, key)) missing.push(`${row.case}: ${key}`);
      else if (row[key] !== expected) failures.push(`${row.case}: ${key}`);
    }
  }
  for (const name of Object.keys(expectations)) if (!seen.has(name)) missing.push(name);
  return outcome(failures, missing);
}
