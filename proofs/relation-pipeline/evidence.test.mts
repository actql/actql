import { fixedCorpus, coverage } from './corpus.mjs';
import { registrations } from './obligations.mjs';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { generate, oracle, program, clone, type Case, type State } from './engine.mjs';
import { baseRegistry } from './registry.mjs';
import { validate, expectedContracts } from './evidence.mjs';
import { connectionAnchor, connectionMismatch, orderMismatch } from './mismatch.mjs';

// Gate unit fixture only: no claim that these synthetic records executed.
function fixture() {
  const cases = fixedCorpus(baseRegistry, registrations);
  const testCase = cases[0];
  const expected = oracle(testCase, baseRegistry);
  const p = program(testCase, baseRegistry);
  const origin = expected.states.at(-1)!.order.origin!;
  const observation = { id: 'executed:0', source: p.source, steps: p.steps,
    kind: 'complete', checked: true, registered: true, correspondence: true, contracts: expectedContracts(testCase, baseRegistry),
    columns: expected.columns, schemaColumns: [...expected.columns].sort(), rows: expected.rows,
    wireRows: expected.rows.map(row => Object.fromEntries(expected.columns.map((f, i) => [f, row[i]]))),
    tableRows: expected.occurrences.map(row => [...expected.columns].sort().map(f => row.values[f])),
    stepCount: testCase.steps.length, orderOrigin: origin === 'prior' ? 'input:0' : `step:${origin.slice(1)}`,
    work: 3, referenceWork: 3, cancelConfirmedChildren: 2, alreadyTerminalChildren: 0, faults: [] };
  const entries = cases.map((testCase, index) => {
    const expected = oracle(testCase, baseRegistry), p = program(testCase, baseRegistry);
    const origin = expected.states.at(-1)!.order.origin!;
    const actual = { ...observation, id: `executed:${index}`, source: p.source, steps: p.steps,
      stageValues: expected.stages.map(stage => ({ columns: stage.columns,
        schemaColumns: [...stage.columns].sort(),
        wireRows: stage.output.map(r => Object.fromEntries(stage.columns.map(f => [f, r.values[f]]))),
        tableRows: stage.output.map(r => [...stage.columns].sort().map(f => r.values[f])) })),
      contracts: expectedContracts(testCase, baseRegistry), columns: expected.columns,
      schemaColumns: [...expected.columns].sort(), rows: expected.rows,
      wireRows: expected.rows.map(row => Object.fromEntries(expected.columns.map((f, i) => [f, row[i]]))),
      tableRows: expected.occurrences.map(row => [...expected.columns].sort().map(f => row.values[f])),
      stepCount: testCase.steps.length, cancelConfirmedChildren: testCase.steps.length,
      orderOrigin: origin === 'prior' ? 'input:0' : `step:${origin.slice(1)}` };
    return { id: actual.id, testCase, program: p, caseDigest: `case:${index}`, observation: actual };
  });
  const receipt = { target: 'js', correspondence: true, compiler: 'unit-test-only',
    exit: 0, command: ['moon', 'test', 'src/query_integration/relation_pipeline_batch_wbtest.mbt', '--target', 'js', '--deny-warn'],
    artifacts: { '_build/js/debug/test/actql/actql/query_integration/unit.js': 'a'.repeat(64) },
    cases: entries };
  const report = { target: 'js', registry: baseRegistry.map(d => d.name), toolchain: { moonc: 'unit-test-only' },
    caseCount: cases.length, obligations: coverage(cases, baseRegistry, registrations),
    executions: [{ receipt }] };
  return { report };
}
type FixtureReport = ReturnType<typeof fixture>['report'];
type Mutation<Value> = readonly [string, (value: Value) => void];

test('finite gate accepts its exact independently observed request', () => {
  const { report } = fixture();
  assert.equal(validate(report, baseRegistry).finiteCases, fixedCorpus(baseRegistry, registrations).length);
});
test('copied operation names cannot substitute an unreviewed variant/oracle', () => {
  const { report } = fixture();
  const copied = baseRegistry.map(d => ({ ...d, profile: 'UNCHECKED arbitrary field types' }));
  assert.throws(() => validate(report, copied), /Unreviewed/);
});
for (const [name, change] of [
  ['intermediate value error hidden by empty final output', r => { r.executions[0].receipt.cases[0].observation.stageValues[0].wireRows = [{extra: 2}]; }],
  ['concrete obligation record omitted', r => { delete (r as Partial<FixtureReport>).obligations; }],
  ['target relabeled', r => { r.target = 'native'; }],
  ['connection and derived program relabeled together while execution stays fixed', r => {
    const entry = r.executions[0].receipt.cases[0];
    entry.testCase.steps[0].args = { mode: 'true' };
    entry.program = program(entry.testCase, baseRegistry);
  }],
  ['order origin relabeled', r => { r.executions[0].receipt.cases[0].observation.orderOrigin = 'physical enumeration'; }],
  ['selected adapter correspondence absent', r => { r.executions[0].receipt.correspondence = false; }],
  ['kernel binding differs despite correct checked schema', r => { (r.executions[0].receipt.cases[0].observation.contracts[0] as {kernel: State['schema']}).kernel = {}; }],
  ['nullable contract relabeled on both checked/kernel sides', r => {
    const c = r.executions[0].receipt.cases[0].observation.contracts[0];
    c.checked.k.nullable = false; c.kernel.k.nullable = false;
  }],
  ['registered execution absent', r => { r.executions[0].receipt.cases[0].observation.registered = false; }],
  ['consumed budget reset', r => { r.executions[0].receipt.cases[0].observation.work++; }],
  ['cell/wire observations inconsistent', r => { r.executions[0].receipt.cases[0].observation.tableRows = [[99]]; }],
] satisfies Mutation<FixtureReport>[]) test(`reject ${name}`, () => {
  const { report } = fixture(); change(report);
  assert.throws(() => validate(report, baseRegistry));
});
test('shrinking connection witness cannot change to a different failed edge', () => {
  const c = generate(baseRegistry)[1];
  const anchor = connectionAnchor(c);
  const observation = { checked: true, registered: true, kind: 'failed', faults: [
    { kind: anchor.kind, receiver: 1, expectedPort: 0, usedPort: 1 },
  ] };
  assert(connectionMismatch(c, observation, anchor));
  const different = clone(c); different.steps[0].id = 'other';
  assert(!connectionMismatch(different, observation, anchor));
  assert(!connectionMismatch(c, { ...observation, faults: [] }, anchor));
});
test('order mismatch requires the same distinguishable equal-key occurrence pair', () => {
  const c: Case = { id: 'pair', rows: [
    { id: 'a', values: { extra: 0, k: null, tag: 1 } },
    { id: 'b', values: { extra: 0, k: null, tag: -1 } },
  ], steps: [{ id: 's', op: 'sort', args: { field: 'k', dir: 'asc', nulls: 'first' } }] };
  const expected = oracle(c, baseRegistry);
  const anchor = { sort: 's', field: 'k', rows: ['a', 'b'] };
  const actual = { checked: true, registered: true, kind: 'complete', columns: expected.columns, rows: [...expected.rows].reverse() };
  assert(orderMismatch(c, actual, anchor, baseRegistry));
  assert(!orderMismatch(c, actual, { ...anchor, sort: 'another sort' }, baseRegistry));
  const changed = clone(c); changed.rows[1].values.k = 1;
  assert(!orderMismatch(changed, actual, anchor, baseRegistry));
});
