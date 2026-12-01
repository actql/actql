import { fixedCorpus, coverage } from './corpus.mjs';
import { registrations } from './obligations.mjs';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { generate, oracle, program, clone, type Case, type State } from './engine.mjs';
import { baseRegistry } from './registry.mjs';
import { profile, inherited, premises, validate, expectedContracts, auditModelLogs, observeModel } from './evidence.mjs';
import { hash } from './inventory.mjs';
import { connectionAnchor, connectionMismatch, orderMismatch } from './mismatch.mjs';

// Gate unit fixture only: no claim that these synthetic records executed.
function fixture() {
  const cases = fixedCorpus(baseRegistry, registrations);
  const testCase = cases[0];
  const expected = oracle(testCase, baseRegistry);
  const p = program(testCase, baseRegistry);
  const source = { sources: { 'example': hash('source') } } as {sources: {example: string}; digest: string};
  source.digest = hash(JSON.stringify(source.sources));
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
    return { id: actual.id, testCase, program: p, caseDigest: hash(JSON.stringify(testCase)), observation: actual };
  });
  const receipt = { target: 'js', correspondence: true, compiler: 'unit-test-only', sourceDigest: source.digest,
    exit: 0, command: ['moon', 'test', 'src/query_integration/relation_pipeline_batch_wbtest.mbt', '--target', 'js', '--deny-warn'],
    artifacts: { '_build/js/debug/test/query_integration/unit.js': hash('binary') },
    cases: entries };
  const report = { version: 'actql-relation-pipeline-evidence/0.1', profile, source, target: 'js',
    registry: baseRegistry.map(d => d.name), inherited, premises,
    models: Object.fromEntries(['session', 'chain'].map(id => [id, {
      passed: true, exit: 0, sourceDigest: source.digest, target: 'model', count: id === 'session' ? 14 : 54,
      command: [process.execPath, `proofs/${id === 'session' ? 'bounded-session' : 'relation-chain'}/check.mjs`],
    }])), toolchain: { moonc: 'unit-test-only' },
    evidenceKinds: ['formal-model', 'tested-refinement', 'independent-semantic-check'],
    residual: ['No arbitrary registry/length implementation refinement; capacity remains conditional'],
    caseCount: cases.length, obligations: coverage(cases, baseRegistry, registrations), requested: entries.map(e => e.caseDigest),
    executions: [{ receipt, digest: hash(JSON.stringify(receipt)) }] };
  return { report, source };
}
type FixtureReport = ReturnType<typeof fixture>['report'];
type Mutation<Value> = readonly [string, (value: Value) => void];

function reseal(report: FixtureReport) {
  const execution = report.executions[0];
  execution.digest = hash(JSON.stringify(execution.receipt));
}
test('finite gate accepts its exact independently observed request', () => {
  const { report, source } = fixture();
  assert.equal(validate(report, source, baseRegistry).finiteCases, fixedCorpus(baseRegistry, registrations).length);
});
test('copied operation names cannot substitute an unreviewed variant/oracle', () => {
  const { report, source } = fixture();
  const copied = baseRegistry.map(d => ({ ...d, profile: 'UNCHECKED arbitrary field types' }));
  assert.throws(() => validate(report, source, copied), /Unreviewed/);
});
for (const [name, change] of [
  ['intermediate value error hidden by empty final output', r => { r.executions[0].receipt.cases[0].observation.stageValues[0].wireRows = [{extra: 2}]; }],
  ['concrete obligation record omitted', r => { delete (r as Partial<FixtureReport>).obligations; }],
  ['profile widened on both requested/derived sides', r => { r.profile = 'UNCHECKED arbitrary field types'; }],
  ['target relabeled', r => { r.target = 'native'; }],
  ['unreviewed premise substituted', r => { r.premises = ['any provider is stopped after cancel']; }],
  ['connection and derived program relabeled together while execution stays fixed', r => {
    const entry = r.executions[0].receipt.cases[0];
    entry.testCase.steps[0].args = { mode: 'true' };
    entry.program = program(entry.testCase, baseRegistry);
    entry.caseDigest = hash(JSON.stringify(entry.testCase));
    r.requested = [entry.caseDigest];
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
  ['models substituted', r => { r.models.chain.command = ['node', 'proofs/bounded-session/check.mjs']; }],
  ['cell/wire observations inconsistent', r => { r.executions[0].receipt.cases[0].observation.tableRows = [[99]]; }],
] satisfies Mutation<FixtureReport>[]) test(`reject ${name}, including resealed execution metadata`, () => {
  const { report, source } = fixture(); change(report); reseal(report);
  assert.throws(() => validate(report, source, baseRegistry));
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

type ModelFixture = FixtureReport['models'][string];
type InvalidModel = Omit<ModelFixture, 'count' | 'target'> & {count?: number | null; target?: string};
for (const id of ['session', 'chain']) {
  for (const [label, change] of [
    ['zero laws', r => { r.count = 0; }],
    ['missing count', r => { delete r.count; }],
    ['null count', r => { r.count = null; }],
    ['wrong count', r => { r.count = 36; }],
    ['runtime target', r => { r.target = 'js'; }],
    ['missing target', r => { delete r.target; }],
    ['other executor', r => { r.command[0] = 'python'; }],
    ['extra arguments', r => { r.command.push('--skip-audit'); }],
  ] satisfies Mutation<InvalidModel>[]) test(`pipeline refuses ${id} ${label} with unchanged semantic observations`, () => {
    const {report, source} = fixture(); change(report.models[id]);
    assert.throws(() => validate(report, source, baseRegistry));
  });
}
type LoggedModelFixture = ModelFixture & {logPath: string; logDigest: string};
function modelLogsFixture() {
  const {report} = fixture(), logs: Record<string, string> = {};
  for (const [id, count] of [['session', 14], ['chain', 54]] as const) {
    const log = `Checked ${count} theorems, expected claim types and axiom dependencies\n`;
    (report.models[id] as LoggedModelFixture).logPath = `${id}.log`;
    (report.models[id] as LoggedModelFixture).logDigest = hash(log); logs[`${id}.log`] = log;
  }
  return {report: report as FixtureReport & {models: Record<string, LoggedModelFixture>}, logs};
}
test('archived model consumer rechecks bytes and actual summary independently of labels', () => {
  const {report, logs} = modelLogsFixture();
  auditModelLogs(report, path => logs[path]);
  assert.equal(observeModel('chain', logs['chain.log'], 0), 54);
  for (const changed of [
    logs['chain.log'].replace('54', '36'),
    `quoted: ${logs['chain.log']}`,
    logs['chain.log'] + logs['chain.log'],
    'sorryAx\n' + logs['chain.log'],
  ]) {
    const candidate = structuredClone(report);
    candidate.models.chain.logDigest = hash(changed);
    assert.throws(() => auditModelLogs(candidate, path => path === 'chain.log' ? changed : logs[path]), /typed model observation/);
  }
  assert.throws(() => auditModelLogs(report, path => logs[path] + 'changed'), /Changed model observation bytes/);
  assert.throws(() => observeModel('unknown', logs['chain.log'], 0), /Unknown pipeline model/);
});
