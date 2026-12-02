import assert from 'node:assert/strict';
import {workloads, type retainedCase} from '../../../../../benchmarks/retained-results/fixtures.mjs';

export const equivalentAdmissionVersion =
  'actql-retained-equivalent-obligation-admission/0.1';

export type RetainedCase = ReturnType<typeof retainedCase>;
type AdmissionFixture = Pick<RetainedCase, 'workload' | 'cardinalities' | 'identity'> & {id: string};
type CommonReport = {comparator?: string; caseId?: string};
export type RetainedAdmissionReport = CommonReport & {
  expectedRowsCid?: string; rows?: number; tasks?: readonly {task: number}[];
  completionDescriptors?: readonly {rows: number}[];
};
export type EquivalentAdmissionReport = CommonReport & {
  stages?: readonly {stage: string; rows: number; cid?: string}[];
  validationRows?: number;
  holding?: {holdings: number};
  capacity?: {
    conformance: string;
    execution: {admittedBytes: number; limitBytes: number};
    independentRetention: {fileReservedBytes: number; limitBytes: number};
  };
};
type MeasuredLeg<Report> = {status: string; cleanupMs?: number; report?: Report};
type AdmissionInput = {
  fixture: AdmissionFixture;
  retained: MeasuredLeg<RetainedAdmissionReport>;
  equivalent: MeasuredLeg<EquivalentAdmissionReport>;
  logicalAccountingEquivalent: boolean;
  acquisitionMetadataEquivalent: boolean;
  transferWorkAccountingEquivalent: boolean;
  unresolved: readonly string[];
};

function expectedStages({workload, cardinalities}: AdmissionFixture): readonly (readonly [string, number])[] {
  const initial = [
    ['capture', cardinalities.capture],
    ['a', cardinalities.a],
    ['b', cardinalities.b],
  ] as const;
  if (workload === workloads[1]) {
    assert('join' in cardinalities, 'MissingJoinCardinalities');
    return [...initial, ['join', cardinalities.join], ['count', cardinalities.count]];
  }
  assert('c' in cardinalities, 'MissingReuseCardinality');
  return [...initial, ['c', cardinalities.c]];
}

const duration = (value: unknown, label: string) => {
  assert(typeof value === 'number' && Number.isFinite(value) && value >= 0,
    `InvalidEquivalentAdmissionDuration:${label}`);
};

export function admitEquivalentObligationPair({
  fixture,
  retained,
  equivalent,
  logicalAccountingEquivalent,
  acquisitionMetadataEquivalent,
  transferWorkAccountingEquivalent,
  unresolved,
}: AdmissionInput) {
  assert(fixture && retained && equivalent,
    'IncompleteEquivalentAdmissionInput');
  assert.equal(retained.status, 'completed');
  assert.equal(equivalent.status, 'diagnostic-completed');
  assert.equal(retained.report?.comparator, 'retained-actql');
  assert.equal(equivalent.report?.comparator,
    'independent-obligation-assembly');
  assert.equal(retained.report.caseId, fixture.id);
  assert.equal(equivalent.report.caseId, fixture.id);
  assert.equal(logicalAccountingEquivalent, true);
  assert.equal(acquisitionMetadataEquivalent, true);
  assert.equal(transferWorkAccountingEquivalent, true);
  assert.deepEqual(unresolved, []);

  const expected = expectedStages(fixture);
  const {stages, holding, capacity} = equivalent.report;
  assert(stages && holding && capacity, 'IncompleteEquivalentAdmissionReport');
  assert.deepEqual(
    stages.map(stage => [stage.stage, stage.rows]),
    expected,
  );
  assert.equal(equivalent.report.validationRows,
    fixture.cardinalities.source);
  assert.equal(holding.holdings, expected.length);
  assert.equal(capacity.conformance,
    'registered-fixture-bounded');
  assert(capacity.execution.admittedBytes <=
    capacity.execution.limitBytes);
  assert(capacity.independentRetention.fileReservedBytes <=
    capacity.independentRetention.limitBytes);

  const {tasks, completionDescriptors} = retained.report;
  assert(tasks && completionDescriptors, 'IncompleteRetainedAdmissionReport');
  const productStages = expected.slice(1);
  assert.deepEqual(
    tasks.map(task => task.task),
    productStages.map((_, index) => index + 1),
  );
  assert.deepEqual(
    completionDescriptors.map(descriptor => descriptor.rows),
    productStages.map(([, rows]) => rows),
  );
  const identity = fixture.identity();
  assert.equal(retained.report.expectedRowsCid, identity.rowsCid);
  assert.equal(retained.report.rows, identity.rows);
  const final = stages.at(-1);
  assert.equal(final?.cid, identity.rowsCid);
  assert.equal(final?.rows, identity.rows);
  duration(retained.cleanupMs, 'retained.cleanupMs');
  duration(equivalent.cleanupMs, 'equivalent.cleanupMs');

  return Object.freeze({
    version: equivalentAdmissionVersion,
    accepted: true,
    scope: 'one registered retained-results fixture and matched fresh-process pair',
    requirements: Object.freeze([
      'immutable source and clean fixed revision',
      'complete registered task and holding boundaries',
      'finite registered expression-demand and guard conformance',
      'logical guard and comparison accounting parity',
      'acquisition evidence metadata parity',
      'transfer-domain separation and terminal resource release',
      'independent final ordered-content oracle',
    ]),
  });
}
