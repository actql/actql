import test from 'node:test';
import './action-inputs.test.mjs';
import './mutation-command.test.mjs';
import '../events-bridge/evidence.test.mjs';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { checkBindings, checkNestObligations, executedConnectionCoverage, graph, nestLocalSuites, premises, validate } from './evidence.mjs';

type Mutable<T> = T extends readonly (infer Item)[] ? Mutable<Item>[] :
  T extends object ? {-readonly [Name in keyof T]: Mutable<T[Name]>} : T;
type Binding = Parameters<typeof graph>[0][number];
type Claim = Mutable<ReturnType<typeof graph>[number]>;
type Source = Mutable<Parameters<typeof validate>[2]>;
type Report = Mutable<Parameters<typeof validate>[1]>;
type Run = Report['runs'][string];
type Fixture = ReturnType<typeof fixture>;

const root = fileURLToPath(new URL('../../', import.meta.url));
const binding: Binding = JSON.parse(readFileSync(new URL('bindings.json', import.meta.url)) as unknown as string)[0];
const nestBinding = (JSON.parse(readFileSync(new URL('bindings.json', import.meta.url)) as unknown as string) as Binding[])
  .find(b => b.operation === 'nest')!;

test('connection evidence admits only the executed set fixture scopes', () => {
  checkBindings(root, [binding, { ...binding, operation: 'except', variant: 'distinct' }]);
});

test('copying the set binding cannot witness another adapter-using provider', () => {
  assert.throws(() => checkBindings(root, [{ ...binding, operation: 'nest',
    provider: 'src/connectors/local/nest_provider.mbt', entrypoint: 'nest_provider', kernel: 'start_bounded_nest',
  }]), /Unsupported connection scope/);
});

function nestFixture() {
  const { report, current } = fixture();
  const result = { exit: 0, passed: true, count: 4, target: 'native', sourceDigest: current.digest,
    artifacts: { 'native.exe': 'current-binary' } };
  report.runs['nest-connection-native'] = { ...result, coverage: executedConnectionCoverage('nest-connection') as Run['coverage'],
    command: ['moon', 'test', 'src/query_integration/local_managed_nest_wbtest.mbt', '--target', 'native', '--deny-warn'] };
  for (const suite of nestLocalSuites) report.runs[`${suite.id}-native`] = { ...result, count: suite.minimumTests,
    command: ['moon', 'test', suite.fixture, '--target', 'native', '--deny-warn', ...(suite.filter ? ['--filter', suite.filter] : [])] };
  return { nodes: graph([nestBinding], 'native') as Claim[], report, current };
}

test('Nest admits its own registered witness and retains all local obligations without changing common proofs', () => {
  checkBindings(root, [nestBinding]);
  assert.equal(checkNestObligations(root).testRetirements.length, 0);
  const { nodes, report, current } = nestFixture();
  const [claim] = validate(nodes, report, current, 'native');
  assert.deepEqual(claim.premises, premises);
  assert.deepEqual(claim.residual, nestBinding.residual);
  assert.deepEqual(claim.dependencies, ['session', 'adapter', 'nest/correlated-parent-major:connection']);
});

test('existing set execution cannot be relabeled as the Nest witness', () => {
  const { nodes, report, current } = nestFixture();
  report.runs['nest-connection-native'] = report.runs['connection-native'];
  assert.throws(() => validate(nodes, report, current, 'native'), /Unrelated execution/);
});

test('Nest connection cannot select the set run even after forging its coverage label', () => {
  const { nodes, report, current } = nestFixture();
  nodes[3].run = 'connection-native';
  report.runs['connection-native'].coverage = executedConnectionCoverage('nest-connection') as Run['coverage'];
  assert.throws(() => validate(nodes, report, current, 'native'), /Unrelated connection execution/);
});

test('operation-specific passing tests cannot replace common correspondence', () => {
  for (const index of [1, 2]) {
    const { nodes, report, current } = nestFixture();
    nodes[index].run = 'nest-kernel-native';
    assert.throws(() => validate(nodes, report, current, 'native'), /Invalid common correspondence/);
  }
});

test('Nest symmetric profile widening fails with unchanged execution and source/artifact receipts', () => {
  const { report, current } = nestFixture();
  const before = JSON.stringify({ report, current });
  const widened = { ...nestBinding, profile: 'UNCHECKED arbitrary parent and child fields' };
  assert.throws(() => checkBindings(root, [widened]), /Unverified connection profile/);
  assert.throws(() => validate(graph([widened], 'native'), report, current, 'native'), /independently executed connection coverage/);
  assert.equal(JSON.stringify({ report, current }), before);
});

test('Nest cannot substitute another provider while relabeling both claim scopes', () => {
  const { report, current } = nestFixture();
  const wrong = { ...nestBinding, provider: 'src/connectors/local/set_provider.mbt' };
  assert.throws(() => checkBindings(root, [wrong]), /Unsupported connection scope/);
  assert.throws(() => validate(graph([wrong], 'native'), report, current, 'native'), /independently executed connection coverage/);
});

test('Nest two-input and capacity obligations cannot disappear from a copied binding', () => {
  for (const index of [1, 2, 4]) {
    const { report, current } = nestFixture();
    const incomplete = { ...nestBinding, residual: nestBinding.residual.filter((_, i) => i !== index) };
    assert.throws(() => checkBindings(root, [incomplete]), /Missing Nest-specific residual/);
    assert.throws(() => validate(graph([incomplete], 'native'), report, current, 'native'), /Missing Nest-specific residual/);
  }
});

test('Nest rejects partial connection execution and missing operation-specific boundaries', () => {
  const partial = nestFixture();
  partial.report.runs['nest-connection-native'].count = 3;
  assert.throws(() => validate(partial.nodes, partial.report, partial.current, 'native'), /Unrelated execution/);
  for (const suite of nestLocalSuites) {
    const state = nestFixture();
    delete state.report.runs[`${suite.id}-native`];
    assert.throws(() => validate(state.nodes, state.report, state.current, 'native'), /Missing executed Nest-specific obligation/);
  }
});

test('Nest rejects an invented executed profile even when a binding matches it', () => {
  const { report, current } = nestFixture();
  const widened = { ...nestBinding, profile: 'arbitrary unchecked rows' };
  report.runs['nest-connection-native'].coverage!.scopes[0].profile = widened.profile;
  assert.throws(() => validate(graph([widened], 'native'), report, current, 'native'), /independently executed connection coverage/);
});

test('connection profile cannot be replaced by an unexecuted one', () => {
  assert.throws(() => checkBindings(root, [{ ...binding, profile: 'nonnull-only' }]), /Unverified connection profile/);
});

function fixture() {
  const nodes = graph([{ ...binding, premises, residual: [...binding.residual] }], 'native') as Claim[];
  const current = { digest: 'current-source', builtArtifacts: { 'native.exe': 'current-binary' } } as unknown as Source;
  const result = { exit: 0, passed: true, count: 1, target: 'native', sourceDigest: current.digest,
    artifacts: { 'native.exe': 'current-binary' } };
  const report: Report = { target: 'native', source: current, runs: {
    lean: { ...result, target: 'model', count: 14, command: ['node', 'proofs/bounded-session/check.mjs'], artifacts: {} },
    'session-native': { ...result, command: ['moon', 'test', 'src/bounded_execution', '--target', 'native', '--deny-warn'] },
    'adapter-native': { ...result, command: ['moon', 'test', 'src/connectors/local', '--target', 'native', '--deny-warn'] },
    'connection-native': { ...result, coverage: executedConnectionCoverage() as Run['coverage'],
      command: ['moon', 'test', 'src/query_integration/local_managed_set_wbtest.mbt', '--target', 'native', '--deny-warn'] },
  } };
  return { nodes, report, current };
}

test('conditional derivation accepts matched evidence without upgrading refinement', () => {
  const { nodes, report, current } = fixture();
  const claims = validate(nodes, report, current, 'native');
  assert.equal(claims.length, 1);
  assert.equal(claims[0].kind, 'derived');
  assert.deepEqual(claims[0].premises, premises);
});

test('copied binding cannot widen both claim scopes using unchanged execution and digests', () => {
  const { report, current } = fixture();
  const originalReport = JSON.stringify(report);
  const originalCurrent = JSON.stringify(current);
  const widened = { ...binding, profile: 'UNCHECKED rows with arbitrary field types' };
  const nodes = graph([widened], 'native');
  assert.equal(nodes[3].scope.profile, widened.profile);
  assert.equal(nodes[4].scope.profile, widened.profile);
  assert.throws(() => checkBindings(root, [widened]), /Unverified connection profile/);
  assert.throws(() => validate(nodes, report, current, 'native'), /independently executed connection coverage/);
  assert.equal(JSON.stringify(report), originalReport);
  assert.equal(JSON.stringify(current), originalCurrent);
});

test('copied binding cannot relabel both operation and variant to an unexecuted scope', () => {
  const { report, current } = fixture();
  for (const copied of [{ ...binding, operation: 'nest' }, { ...binding, variant: 'unchecked' }]) {
    assert.throws(() => checkBindings(root, [copied]), /Unsupported connection scope/);
    assert.throws(() => validate(graph([copied], 'native'), report, current, 'native'), /independently executed connection coverage/);
  }
});

test('execution coverage cannot be broadened together with the claim', () => {
  const { report, current } = fixture();
  const copied = { ...binding, profile: 'UNCHECKED rows with arbitrary field types' };
  report.runs['connection-native'].coverage!.scopes[2].profile = copied.profile;
  assert.throws(() => validate(graph([copied], 'native'), report, current, 'native'), /independently executed connection coverage/);
});

test('missing independent execution coverage is rejected', () => {
  const { nodes, report, current } = fixture();
  delete report.runs['connection-native'].coverage;
  assert.throws(() => validate(nodes, report, current, 'native'), /Unverified executed connection coverage/);
});

for (const [name, change, expected] of [
  ['wrong operation', ({ nodes }: Fixture) => { nodes[3].scope.operation = 'except'; }, /Scope mismatch/],
  ['wrong duplicate variant', ({ nodes }: Fixture) => { nodes[3].scope.variant = 'distinct'; }, /Scope mismatch/],
  ['nonnullable evidence for nullable scope', ({ nodes }: Fixture) => { nodes[3].scope.profile = 'nonnull'; }, /Scope mismatch/],
  ['JS evidence for native', ({ report }: Fixture) => { report.runs['adapter-native'].target = 'js'; }, /target mismatch/i],
  ['stale source', ({ report }: Fixture) => { report.source = { digest: 'old' } as Source; }, /Stale source/],
  ['stale package', ({ current }: Fixture) => { current.builtArtifacts!['native.exe'] = 'rebuilt'; }, /Stale built artifact/],
  ['missing premise', ({ nodes }: Fixture) => { nodes[4].premises!.pop(); }, /Missing premise/],
  ['missing connection', ({ nodes }: Fixture) => { nodes[4].dependencies.pop(); }, /Missing dependency/],
  ['missing claim', ({ nodes }: Fixture) => { nodes[4].dependencies.push('absent'); }, /Missing premise evidence/],
  ['cyclic evidence', ({ nodes }: Fixture) => { nodes[0].dependencies.push('session'); }, /Cyclic/],
  ['empty execution', ({ report }: Fixture) => { report.runs['adapter-native'].count = 0; }, /Unrelated execution/],
  ['unrelated passing suite', ({ report }: Fixture) => { report.runs['adapter-native'].command[2] = 'src/relation_set'; }, /Unrelated execution/],
  ['proof-name-only evidence', ({ report }: Fixture) => { report.runs.lean.command[1] = 'search-theorem-names.mjs'; }, /Wrong proof artifact/],
  ['unexecuted proof', ({ report }: Fixture) => { delete report.runs.lean; }, /Missing or stale executed/],
  ['unsupported guarantee', ({ nodes }: Fixture) => { nodes[4].guarantees!.push('arbitrary DAG safety'); }, /Unsupported guarantee/],
  ['refinement upgrade', ({ nodes }: Fixture) => { nodes[1].kind = 'verified-refinement'; }, /Unsupported evidence/],
] as const) {
  test(`rejects ${name}`, () => {
    const state = fixture();
    change(state);
    assert.throws(() => validate(state.nodes, state.report, state.current, 'native'), expected);
  });
}


test('Nest does not acquire an unrelated serial-chain checker dependency', () => {
  const seen = new Set();
  const obligations = checkNestObligations(root, {read: path => {
    seen.add(path);
    if (path.startsWith('proofs/relation-chain/')) throw new Error('Unrelated chain artifact read');
    return readFileSync(new URL(path, new URL('../../', import.meta.url)));
  }}) as ReturnType<typeof checkNestObligations> & {baseline: string;
    historicalChainComparison: {baseline: string; artifacts: Record<string,string>}};
  assert.equal(obligations.historicalChainComparison.baseline, obligations.baseline);
  assert.equal(Object.keys(obligations.historicalChainComparison.artifacts).length, 4);
  assert(seen.has('proofs/bounded-session/Session.lean'));
  assert(seen.has('proofs/bounded-session/check.mjs'));
  assert(seen.has('proofs/bounded-session/check.mts'));
});

test('Nest still rejects changed or missing inherited Session proof inputs', () => {
  const real = (path: string) => readFileSync(new URL(path, new URL('../../', import.meta.url)));
  for (const runner of ['proofs/bounded-session/check.mjs', 'proofs/bounded-session/check.mts']) {
    assert.throws(() => checkNestObligations(root, {read: path =>
      path === runner ? Buffer.from('changed runner') : real(path)}), /Changed reviewed runner/);
  }
  assert.throws(() => checkNestObligations(root, {read: path =>
    path === 'proofs/bounded-session/Session.lean' ? Buffer.from('changed proof') : real(path),
  }), /Common proof\/protocol artifact changed/);
  assert.throws(() => checkNestObligations(root, {read: path => {
    const bytes = real(path);
    if (path !== 'proofs/bounded-session/nest-obligations.json') return bytes;
    const obligations = JSON.parse(bytes as unknown as string);
    delete obligations.unchangedCommon['proofs/bounded-session/Session.lean'];
    return Buffer.from(JSON.stringify(obligations));
  }}), /Missing or unrelated inherited Nest common artifact/);
});

for (const [label, transform] of [
  ['unrelated nonempty text', (_: readonly string[]) => ['no remaining obligations']],
  ['one declared obligation omitted', (values: readonly string[]) => values.slice(1)],
  ['all obligations embedded in one string', (values: readonly string[]) => [values.join('; ')]],
  ['string instead of list', (values: readonly string[]) => values.join('; ')],
  ['duplicate obligation', (values: readonly string[]) => [...values, values[0]]],
] as const) test(`Set and Nest preserve independent residual obligations: ${label}`, () => {
  for (const b of [binding, nestBinding]) {
    const changed = transform(b.residual) as string[];
    assert.throws(() => checkBindings(root, [{...b, residual: changed}]), /Missing (Set|Nest)-specific residual/);
    const e = b.operation === 'nest' ? nestFixture() : fixture();
    e.nodes.at(-1)!.residual = changed;
    assert.throws(() => validate(e.nodes, e.report, e.current, 'native'), /Missing (Set|Nest)-specific residual/);
  }
});
test('every authored Set obligation survives composition and optional additional obligations', () => {
  for (const operation of ['intersect', 'except']) for (const variant of ['all', 'distinct']) {
    const b = {...binding, operation, variant};
    checkBindings(root, [b]);
    for (const omitted of b.residual) {
      const remaining = b.residual.filter(value => value !== omitted);
      assert.throws(() => checkBindings(root, [{...b, residual: remaining}]), /Missing Set-specific residual/);
      const e = fixture(); e.nodes = graph([{...b, residual: remaining}], 'native') as Claim[];
      assert.throws(() => validate(e.nodes, e.report, e.current, 'native'), /Missing Set-specific residual/);
    }
    const expanded = {...b, residual: [...b.residual].reverse().concat('additional explicitly retained local obligation')};
    checkBindings(root, [expanded]);
    const e = fixture(); e.nodes = graph([expanded], 'native') as Claim[];
    assert.equal(validate(e.nodes, e.report, e.current, 'native').length, 1);
  }
});
test('concatenated premise text cannot satisfy independent common obligations', () => {
  const e = fixture(); e.nodes.at(-1)!.premises = premises.join('; ') as unknown as string[];
  assert.throws(() => validate(e.nodes, e.report, e.current, 'native'), /Missing premise/);
  assert.throws(() => checkBindings(root, [{...binding, premises: premises.join('; ') as unknown as string[]}]), /missing premise/i);
});

for (const [label, change] of [
  ['zero laws', (run: Partial<Omit<Run,'count'>> & {count?: unknown;command: string[]}) => { run.count = 0; }],
  ['missing count', (run: Partial<Omit<Run,'count'>> & {count?: unknown;command: string[]}) => { delete run.count; }],
  ['partial laws', (run: Partial<Omit<Run,'count'>> & {count?: unknown;command: string[]}) => { run.count = 13; }],
  ['extra laws', (run: Partial<Omit<Run,'count'>> & {count?: unknown;command: string[]}) => { run.count = 15; }],
  ['string count', (run: Partial<Omit<Run,'count'>> & {count?: unknown;command: string[]}) => { run.count = '14'; }],
  ['runtime target', (run: Partial<Omit<Run,'count'>> & {count?: unknown;command: string[]}) => { run.target = 'native'; }],
  ['missing target', (run: Partial<Omit<Run,'count'>> & {count?: unknown;command: string[]}) => { delete run.target; }],
  ['other executor', (run: Partial<Omit<Run,'count'>> & {count?: unknown;command: string[]}) => { run.command[0] = 'python'; }],
  ['extra arguments', (run: Partial<Omit<Run,'count'>> & {count?: unknown;command: string[]}) => { run.command.push('--skip-audit'); }],
] as const) test(`common model refuses ${label} for Set and Nest derivations`, () => {
  for (const make of [fixture, nestFixture]) {
    const {nodes, report, current} = make();
    change(report.runs.lean);
    assert.throws(() => validate(nodes, report, current, 'native'), /Wrong proof artifact/);
  }
});
