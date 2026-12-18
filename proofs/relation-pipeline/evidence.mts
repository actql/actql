import { coverage, type Registration } from './corpus.mjs';
import assert from 'node:assert/strict';
import {inspect, oracle, program, type Case, type Oracle, type Registry, type State} from './engine.mjs';
import { baseRegistry, registry as reviewedRegistry } from './registry.mjs';
import { registrations } from './obligations.mjs';
import { fixtureArtifactPrefix } from './fixture.mjs';
type Projection = readonly Readonly<{input: string; output: string}>[];
type ProjectingRegistration = Registration & Readonly<{
  projection?: (state: State, args: Case['steps'][number]['args']) => Projection;
}>;
type ExpectedContract = Readonly<{
  index: number;
  route: string;
  checked: State['schema'];
  kernel: State['schema'];
  projection: Projection | null;
}>;
type OrderedRows = Readonly<{
  columns: readonly string[];
  schemaColumns: readonly string[];
  wireRows: readonly Readonly<Record<string, unknown>>[];
  tableRows: readonly (readonly unknown[])[];
}>;
type ConceptualObservation = OrderedRows & Readonly<{
  kind: string;
  contracts: unknown;
  correspondence: boolean;
  stageValues?: readonly OrderedRows[];
  rows: readonly (readonly unknown[])[];
}>;
type RunObservation = ConceptualObservation & Readonly<{
  id: string;
  checked: boolean;
  registered: boolean;
  source: string;
  steps: string;
  stepCount: number;
  orderOrigin: string;
  work: unknown;
  referenceWork: unknown;
  cancelConfirmedChildren: number;
  alreadyTerminalChildren: number;
  faults: readonly unknown[];
}>;
type ExecutionRecord = Readonly<{
  receipt: Readonly<{
    compiler: string;
    target: string;
    correspondence: boolean;
    exit: number;
    command: readonly string[];
    artifacts: Readonly<Record<string, string>>;
    cases: readonly Readonly<{
      id: string;
      testCase: Case;
      caseDigest: string;
      program: ReturnType<typeof program>;
      observation: RunObservation;
    }>[];
  }>;
}>;
type PipelineReport = Readonly<{
  registry: readonly string[];
  target: string;
  toolchain: Readonly<{moonc: string}>;
  executions: readonly ExecutionRecord[];
  obligations: Readonly<Record<string, readonly string[]>>;
  caseCount: number;
}>;
type ReviewedPipeline = Readonly<{target: string; finiteCases: number}>;

export function expectedContracts(testCase: Case, registry: Registry): ExpectedContract[] {
  const states = inspect(testCase, registry);
  return testCase.steps.map((step, index) => {
    const state = states[index + 1];
    const projection = (registrations[step.op] as ProjectingRegistration).projection?.(states[index], step.args) ?? null;
    return { index, route: registrations[step.op].route, checked: state.schema, kernel: state.schema, projection };
  });
}
export function compareSemantics(testCase: Case, observation: ConceptualObservation, registry: Registry): Oracle {
  const expected = oracle(testCase, registry);
  assert.equal(observation.kind, 'complete', 'Success domain reached failure');
  assert.deepEqual(observation.contracts, expectedContracts(testCase, registry), 'Independent checked/kernel contract or projection binding differs');
  if (observation.correspondence) {
    assert.equal(observation.stageValues?.length, expected.stages.length, 'Missing actual selected child values');
    for (const [index, stage] of expected.stages.entries()) {
      const actual: OrderedRows = observation.stageValues![index];
      assert.deepEqual(actual.columns, stage.columns, 'Selected child public projection differs');
      assert.deepEqual(actual.schemaColumns, [...stage.columns].sort(), 'Selected child canonical columns differ');
      for (const row of actual.wireRows) assert.deepEqual(Object.keys(row), stage.columns);
      assert.deepEqual(actual.wireRows.map(row => stage.columns.map(field => row[field])), stage.rows, 'Selected child ordered values differ');
      assert.deepEqual(actual.tableRows, actual.wireRows.map(row => actual.schemaColumns.map(field => row[field])), 'Selected child cell/wire values differ');
    }
  }
  assert.deepEqual(observation.columns, expected.columns, 'Projection/schema columns differ');
  assert.deepEqual(observation.schemaColumns, [...expected.columns].sort(), 'Canonical schema differs');
  for (const row of observation.wireRows) assert.deepEqual(Object.keys(row), expected.columns, 'Authored wire projection order differs');
  assert.deepEqual(observation.rows, expected.rows, 'Ordered row values differ');
  return expected;
}
// Checks every executed case of one target run: the registry is a reviewed one,
// each observation completed with the expected program, order origin, work and
// child accounting, and the executed cases cover every registered obligation.
export function validate(report: PipelineReport, registry: Registry): ReviewedPipeline {
  assert([baseRegistry, reviewedRegistry].some(approved => approved.length === registry.length &&
    registry.every((descriptor, i) => descriptor === approved[i])), 'Unreviewed operation/variant registry');
  assert.deepEqual(report.registry, registry.map(d => d.name));
  assert(['js', 'wasm', 'native'].includes(report.target));
  assert(report.executions.length > 0);
  let count = 0;
  const ids = new Set<string>();
  for (const execution of report.executions) {
    const run = execution.receipt;
    assert.equal(run.compiler, report.toolchain.moonc);
    assert.equal(run.target, report.target, 'Target mismatch');
    assert.equal(run.correspondence, true, 'Missing actual selected adapter correspondence');
    assert.equal(run.exit, 0);
    assert.deepEqual(run.command, ['moon', 'test', 'src/query_integration/relation_pipeline_batch_wbtest.mbt', '--target', report.target, '--deny-warn']);
    assert(Object.keys(run.artifacts).length > 0);
    for (const [path, digest] of Object.entries(run.artifacts)) {
      assert(path.startsWith(fixtureArtifactPrefix(report.target)));
      assert.match(digest, /^[0-9a-f]{64}$/);
    }
    for (const entry of run.cases) {
      const states = inspect(entry.testCase, registry);
      assert.deepEqual(entry.program, program(entry.testCase, registry), 'Requested case/program mismatch');
      const actual = entry.observation;
      // These strings and the order origin come from the real MoonBit harness
      // arguments/checker, independently of a requested label or derived claim.
      assert.equal(actual.source, entry.program.source, 'Executed input scope differs');
      assert.equal(actual.steps, entry.program.steps, 'Executed sequence scope differs');
      assert.equal(actual.id, entry.id);
      assert(actual.checked && actual.registered && actual.correspondence);
      assert.equal(actual.stepCount, entry.testCase.steps.length);
      const origin = states.at(-1)!.order.origin!;
      assert.equal(actual.orderOrigin, origin === 'prior' ? 'input:0' : `step:${origin.slice(1)}`);
      assert.equal(actual.work, actual.referenceWork);
      assert.equal(actual.cancelConfirmedChildren + actual.alreadyTerminalChildren, actual.stepCount);
      assert(actual.cancelConfirmedChildren >= 0 && actual.alreadyTerminalChildren >= 0);
      assert.deepEqual(actual.faults, []);
      compareSemantics(entry.testCase, actual, registry);
      assert.deepEqual(actual.tableRows, actual.wireRows.map(row => actual.schemaColumns.map(field => row[field])), 'Cell/wire observation differs');
      assert(!ids.has(entry.testCase.id), 'Duplicate case identity');
      ids.add(entry.testCase.id);
      count++;
    }
  }
  assert(count > 0);
  assert.deepEqual(report.obligations, coverage(report.executions.flatMap(e => e.receipt.cases.map(c => c.testCase)), registry, registrations), 'Concrete obligation witnesses differ');
  assert.equal(report.caseCount, count);
  return { target: report.target, finiteCases: count };
}
