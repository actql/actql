import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};
import {test, type TestContext} from 'node:test';
import {spawnSync, type SpawnSyncReturns} from 'node:child_process';
import {DatabaseSync} from 'node:sqlite';
import {nativeFileSourceQueries, nativeReadonlyMockQueries, nativeInstalledSourceQueries, observeNativeFileSourceQuery,
  nativeFileSourceQueryEnvironment, retainNativeFileCapacityStderr} from './fixtures/native-file-source-queries.mjs';
import {nativeLocalDefaultAssets} from './native-cli-default-assets.mjs';
import {canonicalText, verifyIdentity} from './check-canonical-json.mjs';
import {prepareControlledNativeFileModelEffect} from './native-cli-model-scenario.mjs';
import {finishSourceFreeObservations} from './test-native-cli-source-free-install.mjs';
import {observeFreshSubmissionFailureDiagnostic, preserveOrdinaryFailureWithDiagnostic,
  withInstalledFileCapacityObservations,
  observeNativeNumericScale, verifyNativeNumericRows, prepareNativeNumericOperator,
  observeNativeNumericOperatorScale, nativeResourceShapeFixtures, verifyNativeResourceRows,
  observeNativeResourceOperatorShapes, requireNativeSourceFreeWorkCounts, observeNativeSourceFreeCommand}
  from './test-native-cli-source-free-install.mjs';

type CommandArgs = readonly string[];
type CommandCall = {args: CommandArgs; cwd: string; code?: number};
type Cli = Parameters<typeof observeNativeNumericScale>[0]['cli'];
type FixtureReply = Omit<Partial<Awaited<ReturnType<Cli>>>, 'sourceFreeWork'> &
  {sourceFreeWork?: {pid: number}};
type FixtureCommand = (args: CommandArgs, cwd: string, expectedCode?: number) => Promise<FixtureReply | void>;
type WithFixturePort<Run extends (options: never) => unknown> =
  (options: Omit<Parameters<Run>[0], 'cli'> & {cli: FixtureCommand}) => ReturnType<Run>;
type SourceFreeTestPort = (options: Omit<Parameters<typeof observeNativeSourceFreeCommand>[0], 'cwd'> &
  {cwd?: string}) => ReturnType<typeof observeNativeSourceFreeCommand>;
type FileQueryPort = (options: Omit<Parameters<typeof observeNativeFileSourceQuery>[0], 'cli'> & {
  cli: (args: string[], cwd: string) => Promise<
    Pick<SpawnSyncReturns<string>, 'status' | 'signal' | 'stdout'> & {stderr?: string}>;
}) => ReturnType<typeof observeNativeFileSourceQuery>;
type FileQueryOptions = {name?: string; rows?: readonly unknown[]; stop?: string;
  changeInput?: boolean; throwOriginal?: boolean; runnable?: boolean};
type ResourceFixture = ReturnType<typeof nativeResourceShapeFixtures>[number];
type ResourcePlanStep = {
  values: {rows: {text: {literal: string}}[]};
  cross_join: object;
};
type TestError = NodeJS.ErrnoException & {errors: readonly unknown[]};
type AccountEntry = {entry_id: string; outcome: string; connection: {any_of: string[]};
  resource: {any_of: string[]}; operation: {any_of: string[]}};

// Independent counter DATA checks, not Native execution or a second protocol
// fixture. The shared diagnostic parser owns stream/schema validation.
const sourceFreeCounterRows = (operation = 'run') => [
  {tag: 21, count: operation === 'result' ? 0 : 1}, {tag: 31, count: 1},
  {tag: 59, count: 1}, {tag: 17, count: 7},
  {tag: 66, count: operation === 'result' ? 0 : 1},
  {tag: 67, count: operation === 'result' ? 0 : 1},
  {tag: 68, count: operation === 'result' ? 0 : 1},
  {tag: 69, count: operation === 'run' || operation === 'sql' ? 1 : 0},
];

test('source-free existing work counters distinguish actual SQL work from Saved and unrelated JSON helpers', () => {
  for (const operation of ['check', 'run', 'sql', 'result']) {
    const observed = requireNativeSourceFreeWorkCounts(operation, sourceFreeCounterRows(operation));
    assert.equal(observed.measured.checkingEnvironmentAdmissions, operation === 'result' ? 0 : 1);
    assert.equal(observed.measured.legacyJsonOrSubmittedIntentHelperCalls, 7);
    assert.equal(observed.measured.requestQueryParseCalls, operation === 'result' ? 0 : 1);
    assert.equal(observed.measured.requestProgramCompileCalls, operation === 'run' || operation === 'sql' ? 1 : 0);
    assert.deepEqual(observed.unmeasured, {otherCheckerPhaseCalls: null, immutableBodyReadmissionCalls: null});
  }
});

test('source-free structured Programs check and compile once without entering the SQL frontend', () => {
  const rows = sourceFreeCounterRows().map(row => row.tag === 66 || row.tag === 67 ? {...row, count: 0} : row);
  const {measured} = requireNativeSourceFreeWorkCounts('run', rows, 'program');
  assert.deepEqual([measured.requestQueryParseCalls, measured.requestQueryLowerCalls,
    measured.requestSemanticCheckCalls, measured.requestProgramCompileCalls], [0, 0, 1, 1]);
  assert.throws(() => requireNativeSourceFreeWorkCounts('run', rows), /requestQueryParseCalls/u);
  for (const [tag, count, name] of [
    [66, 1, 'requestQueryParseCalls'], [67, 1, 'requestQueryLowerCalls'],
    [68, 0, 'requestSemanticCheckCalls'], [69, 2, 'requestProgramCompileCalls'],
  ] as const) {
    assert.throws(() => requireNativeSourceFreeWorkCounts('run',
      rows.map(row => row.tag === tag ? {...row, count} : row), 'program'), new RegExp(`Repeated or missing ${name}`, 'u'));
  }
});

test('source-free existing work counters refuse doubled missing and duplicate actual admission work', () => {
  for (const tag of [21, 31, 59, 66, 67, 68, 69]) {
    for (const count of [0, 2]) {
      const rows = sourceFreeCounterRows().map(row => row.tag === tag ? {...row, count} : row);
      assert.throws(() => requireNativeSourceFreeWorkCounts('run', rows), /Repeated or missing/u);
    }
    assert.throws(() => requireNativeSourceFreeWorkCounts('run', sourceFreeCounterRows().filter(row => row.tag !== tag)), /Missing or duplicate/u);
    assert.throws(() => requireNativeSourceFreeWorkCounts('run', [...sourceFreeCounterRows(), {tag, count: 1}]), /Missing or duplicate/u);
  }
  assert.throws(() => requireNativeSourceFreeWorkCounts('result', sourceFreeCounterRows()), /checking Environment/u);
  const recompiledCheck = sourceFreeCounterRows('check').map(row => row.tag === 69 ? {...row, count: 1} : row);
  assert.throws(() => requireNativeSourceFreeWorkCounts('check', recompiledCheck), /requestProgramCompileCalls/u);
});

test('source-free existing work counters restore diagnostic flags and never retry a failed command', async () => {
  for (const environment of [{}, {ACTQL_NATIVE_TIMINGS: '0', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: 'prior'}]) {
    const before = {...environment}, failure = new Error('original command failure');
    let calls = 0;
    await assert.rejects((observeNativeSourceFreeCommand as SourceFreeTestPort)({args: ['run', 'query.sql'], cwd: '/selected', environment,
      cli: async (args, cwd) => {
        calls++; assert.deepEqual(args, ['run', 'query.sql']); assert.equal(cwd, '/selected');
        assert.equal(environment.ACTQL_NATIVE_TIMINGS, '1');
        assert.equal(environment.ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS, '1');
        throw failure;
      }}), error => error === failure);
    assert.equal(calls, 1); assert.deepEqual(environment, before);
  }
});

test('source-free existing work counters refuse stdout success without complete Native observations', async () => {
  const environment = {}, calls: CommandArgs[] = [];
  await assert.rejects((observeNativeSourceFreeCommand as SourceFreeTestPort)({args: ['sql', 'SELECT 1 AS id'], environment,
    cli: async args => {calls.push(args); return {code: 0, signal: null, stdout: '{"id":1}\n', stderr: ''};}}),
  /launcher timing trailer missing/u);
  assert.equal(calls.length, 1); assert.deepEqual(environment, {});
});

test('source-free existing work counters refuse failed exits and inapplicable operations without inventing counts', async () => {
  const environment = {};
  await assert.rejects((observeNativeSourceFreeCommand as SourceFreeTestPort)({args: ['result', 'original-run'], environment,
    cli: async () => ({code: 1, signal: null, stdout: '{"id":1}\n', stderr: ''})}), {code: 'ERR_ASSERTION'});
  await assert.rejects((observeNativeSourceFreeCommand as SourceFreeTestPort)({args: ['approve', 'original-run'], environment,
    cli: async () => assert.fail('Approval is not this source-free measurement')}), {code: 'ERR_ASSERTION'});
  assert.deepEqual(environment, {});
});

test('fresh submission diagnostic uses one independent project and restores its environment', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-submission-diagnostic-test-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const root = join(parent, 'fresh'), environment: NodeJS.ProcessEnv = {HOME: 'original-home', TMPDIR: 'original-tmp'};
  const original = {...environment}, calls: CommandArgs[] = [];
  const result = await (observeFreshSubmissionFailureDiagnostic as WithFixturePort<typeof observeFreshSubmissionFailureDiagnostic>)({root, environment,
    cli: async (args, cwd) => {
      calls.push(args);
      assert.equal(cwd, root); assert.equal(environment.HOME, join(root, 'home'));
      assert.equal(environment.TMPDIR, join(root, 'tmp'));
      assert.equal(environment.ACTQL_NATIVE_TIMINGS, '1');
      return {stdout: args[0] === 'sql' ? '{"id":2}\n' : ''};
    }});
  assert.deepEqual(calls, [['init', '--template', 'source-free', 'project'], ['sql', 'SELECT 2 AS id', '--format', 'jsonl']]);
  assert.deepEqual(environment, original);
  assert.equal(result.newRequests, 1); assert.equal(result.ordinaryAcceptance, false);
});

test('fresh submission diagnostic failures restore the original environment without retry', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-submission-diagnostic-fail-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  for (const failingStep of [1, 2]) {
    const environment = {HOME: 'original', TMPDIR: 'original-tmp', ACTQL_NATIVE_TIMINGS: 'original-flag'};
    const original = {...environment}, failure = new Error('original diagnostic failure');
    let calls = 0;
    await assert.rejects((observeFreshSubmissionFailureDiagnostic as WithFixturePort<typeof observeFreshSubmissionFailureDiagnostic>)({
      root: join(parent, 'fresh-'+failingStep), environment,
      cli: async () => {if (++calls === failingStep) throw failure; return {stdout: ''};},
    }), error => error === failure);
    assert.equal(calls, failingStep); assert.deepEqual(environment, original);
  }
});

test('fresh submission diagnostic refuses an existing directory before any command', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-submission-existing-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const environment = {HOME: 'unchanged'};
  await assert.rejects((observeFreshSubmissionFailureDiagnostic as WithFixturePort<typeof observeFreshSubmissionFailureDiagnostic>)({root, environment,
    cli: async () => assert.fail('Existing state cannot become a diagnostic actor'),
  }), error => (error as TestError).code === 'EEXIST');
  assert.deepEqual(environment, {HOME: 'unchanged'}); assert.deepEqual(await readdir(root), []);
});

test('ordinary failure remains failed after diagnostic success, failure and later cleanup failure', async () => {
  const primary = new Error('original ordinary Unknown'), diagnostic = new Error('diagnostic failed');
  const success = await preserveOrdinaryFailureWithDiagnostic(primary, async () => ({ordinaryAcceptance: false}));
  assert.equal(success.failure, primary); assert.equal(success.diagnostic.status, 'observed');
  const failed = await preserveOrdinaryFailureWithDiagnostic(primary, async () => {throw diagnostic;});
  assert.deepEqual((failed.failure as AggregateError).errors, [primary, diagnostic]);
  assert.equal(failed.diagnostic.status, 'failed');
  const cleanup = new Error('registry close failed');
  await assert.rejects(finishSourceFreeObservations(undefined, failed.failure, {
    close: async () => {throw cleanup;},
    saveObserved: async () => assert.fail('Diagnostics cannot publish ordinary success'),
    saveFailed: async error => assert.deepEqual((error as AggregateError).errors, [failed.failure, cleanup]),
  }), error => (error as AggregateError).errors[0] === failed.failure && (error as AggregateError).errors[1] === cleanup);
});

test('source-free provisional observations require successful registry close', async () => {
  const events: string[] = [], receipt = {scope: 'synthetic-orchestration-only'};
  let release: (() => void) | undefined;
  const pending = new Promise<void>(resolve => { release = resolve; });
  const completed = finishSourceFreeObservations(receipt, undefined, {
    close: async () => { events.push('closing'); await pending; events.push('closed'); },
    saveObserved: async value => {
      assert.deepEqual(events, ['closing', 'closed']);
      assert.deepEqual(value, {...receipt, status: 'observed', registryClosed: true});
      events.push('passed');
    },
    saveFailed: async () => assert.fail('No failure expected'),
  });
  await Promise.resolve();
  assert.deepEqual(events, ['closing']);
  release!(); await completed;
  assert.deepEqual(events, ['closing', 'closed', 'passed']);
});

test('primary and cleanup failures remain distinguishable and never publish success', async () => {
  for (const [primary, cleanup] of [[true, false], [false, true], [true, true]]) {
    const original = new Error('original runtime failure'), close = new Error('registry close failure');
    const events: string[] = [];
    await assert.rejects(finishSourceFreeObservations({scope: 'synthetic-only'}, primary ? original : undefined, {
      close: async () => { events.push('close'); if (cleanup) throw close; },
      saveObserved: async () => assert.fail('Failure cannot publish a passing receipt'),
      saveFailed: async error => {
        assert.deepEqual(events, ['close']);
        if (primary && cleanup) assert.deepEqual((error as AggregateError).errors, [original, close]);
        else assert.equal(error, primary ? original : close);
        events.push('failed');
      },
    }), error => primary && cleanup ? error instanceof AggregateError
      && (error as AggregateError).errors[0] === original && (error as AggregateError).errors[1] === close : error === (primary ? original : close));
    assert.deepEqual(events, ['close', 'failed']);
  }
});

test('failure evidence write errors do not erase the runtime or cleanup failure', async () => {
  const original = new Error('runtime failure'), saving = new Error('evidence write failed');
  await assert.rejects(finishSourceFreeObservations(undefined, original, {
    close: async () => {},
    saveObserved: async () => assert.fail('Failure cannot publish success'),
    saveFailed: async () => { throw saving; },
  }), error => error instanceof AggregateError && (error as AggregateError).errors[0] === original && (error as AggregateError).errors[1] === saving);
});

test('missing observations and passing-receipt write failures are not success', async () => {
  let closed = false, saved = false;
  await assert.rejects(finishSourceFreeObservations(undefined, undefined, {
    close: async () => { closed = true; },
    saveObserved: async () => { saved = true; },
    saveFailed: async () => assert.fail('No primary failure supplied'),
  }), /Completed source-free observations required/u);
  assert(closed); assert.equal(saved, false);
  const saving = new Error('passing evidence could not be saved');
  await assert.rejects(finishSourceFreeObservations({}, undefined, {
    close: async () => {}, saveObserved: async () => { throw saving; },
    saveFailed: async () => assert.fail('A write error must propagate'),
  }), error => error === saving);
});

// Real process-exit ownership tests, not Native execution or package evidence.
import {mkdtemp, readFile, readdir, realpath, rm} from 'node:fs/promises';
import {existsSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {runCleanupConditionedConsumer} from './test-native-cli-source-free-install.mjs';
import {openReleaseTestRegistry} from './release-test-registry.mjs';

test('Native terminal Model witness separates the single primary from complete physical diagnostics', async () => {
  const {nativeModelTerminalCases, requireNativeModelCommandFailure} = await import('./native-cli-model-scenario.mjs');
  assert.deepEqual(nativeModelTerminalCases.map(({status, items, diagnostic, usage, body}) =>
    [status, items, diagnostic.code, usage.input_tokens, usage.output_tokens, Buffer.byteLength(body),
      createHash('sha256').update(body).digest('hex')]), [
    [429, 2, 'ACTQL_E_MODEL_RATE_LIMIT', null, null, 16, '10b6c9e4ccb319ac7adf935671187200f9535ff30b2968a269280bc243b3eaec'],
    [401, 1, 'ACTQL_E_MODEL_PROVIDER_ERROR', null, null, 16, '10b6c9e4ccb319ac7adf935671187200f9535ff30b2968a269280bc243b3eaec'],
    [503, 1, 'ACTQL_E_MODEL_PROVIDER_ERROR', null, null, 16, '10b6c9e4ccb319ac7adf935671187200f9535ff30b2968a269280bc243b3eaec'],
    [200, 1, 'ACTQL_E_MODEL_SCHEMA_INVALID', 0, null, 200, '1886777e80e474ee2227e09d51f11de1e32874bea644232078551a0c9f5eeeb8'],
  ]);
  const {diagnostic} = nativeModelTerminalCases[0];
  const physical = 'ACTQL_NATIVE_TIMINGS {}\nACTQL_NATIVE_ACCEPTANCE_END {}\n';
  const primary = JSON.stringify(diagnostic) + '\n';
  assert.equal(requireNativeModelCommandFailure(primary + physical, diagnostic), physical);
  assert.throws(() => requireNativeModelCommandFailure(primary + physical, nativeModelTerminalCases[1].diagnostic));
  assert.throws(() => requireNativeModelCommandFailure(physical, diagnostic), /Missing or competing/u);
  assert.throws(() => requireNativeModelCommandFailure(primary + primary + physical, diagnostic), /Missing or competing/u);
});

test('Native numeric oracle checks every row including the tail and rejects incomplete or extra contents', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-native-numeric-oracle-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const path = join(root, 'rows.jsonl');
  await writeFile(path, '{"v0":0}\n{"v0":1}\n{"v0":2}\n');
  assert.deepEqual(await verifyNativeNumericRows(path, 3), {rows: 3, sum: '3', squares: '5'});
  for (const wire of ['{"v0":0}\n{"v0":1}\n',
    '{"v0":0}\n{"v0":1}\n{"v0":1}\n',
    '{"v0":0}\n{"v0":1}\n{"v0":2}\n{"v0":3}\n',
    '{"v0":0}\n{"v0":1}\n{"v0":2,"extra":true}\n']) {
    await writeFile(path, wire);
    await assert.rejects(verifyNativeNumericRows(path, 3));
  }
});

// These replies exercise the acceptance harness, never claim Native/runtime
// success. The normal Linux installation below executes the real entry.
async function numericHarness(t: TestContext, {corruptSaved = false, failRun = false} = {}) {
  const root = await mkdtemp(join(tmpdir(), 'actql-native-numeric-harness-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const calls: CommandArgs[] = [], original = {version: 'actql-run-state/0.1', run_id: 'same-original', status: 'succeeded'};
  const cli = async (args: CommandArgs, cwd: string) => {
    assert.equal(cwd, root); calls.push(args);
    if (args[0] === 'run') {
      assert.deepEqual(args, ['run', 'numeric-scale.json', '--format', 'json', '--json']);
      const wire = await readFile(join(root, 'numeric-scale.json'), 'utf8');
      assert(Buffer.byteLength(wire) > 1048576);
      const values = JSON.parse(wire).stages[0].steps[0].values;
      assert.equal(values.rows.length, 100000); assert.deepEqual(values.rows.at(-1), {v0: 99999});
      if (failRun) throw new Error('OriginalNativeFailure');
    } else {
      assert.equal(args[1], original.run_id);
      if (args[0] === 'status') assert.equal(existsSync(join(root, 'numeric-scale.json')), false);
      else {
        assert.deepEqual(args.slice(2, -1), ['--result', 'answer0', '--format', 'jsonl', '--output']);
        const saved = args.at(-1) === join(root, 'numeric-saved.jsonl');
        assert.equal(existsSync(join(root, 'numeric-scale.json')), !saved);
        const rows = Array.from({length: 100000}, (_, index) => JSON.stringify({
          v0: corruptSaved && saved && index === 99999 ? 0 : index})).join('\n') + '\n';
        await writeFile(args.at(-1)!, rows, {flag: 'wx'});
      }
    }
    return {code: 0, signal: null, stdout: JSON.stringify(original), stderr: ''};
  };
  return {root, calls, observe: () => observeNativeNumericScale({project: root, cli})};
}

test('Native numeric harness submits once and reads full original Saved only after source removal', async t => {
  const actor = await numericHarness(t), report = await actor.observe();
  assert.deepEqual(actor.calls.map(args => args[0]), ['run', 'result', 'status', 'result']);
  assert.equal(report.first.rows, 100000); assert.deepEqual(report.saved, report.first);
  assert.equal(report.inputRemovedBeforeSaved, true); assert.equal(report.independentFdInspection, false);
});

test('Native numeric Saved corruption stays failed without another submission', async t => {
  const actor = await numericHarness(t, {corruptSaved: true});
  await assert.rejects(actor.observe(), /Numeric Result row 99999/u);
  assert.deepEqual(actor.calls.map(args => args[0]), ['run', 'result', 'status', 'result']);
  assert.equal(existsSync(join(actor.root, 'numeric-saved.jsonl')), true);
});

test('Native numeric original failure is not retried or reclassified as Saved success', async t => {
  const actor = await numericHarness(t, {failRun: true});
  await assert.rejects(actor.observe(), /OriginalNativeFailure/u);
  assert.deepEqual(actor.calls.map(args => args[0]), ['run']);
  assert.equal(existsSync(join(actor.root, 'numeric-scale.json')), true);
});

async function ownedConsumer(t: TestContext, mode: string) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-source-free-cleanup-test-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const observationPath = join(directory, 'observed.json'), receiptPath = join(directory, 'passed.json'),
    failurePath = join(directory, 'failed.json');
  const expected = {scope: 'synthetic-cleanup-orchestration-only', cliSourceSha: 'a'.repeat(40)};
  const source = `
import {createOwnedScratch} from ${JSON.stringify(new URL('./owned-scratch.mjs', import.meta.url).href)};
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
const mode = ${JSON.stringify(mode)};
const scratch = await createOwnedScratch({parent: ${JSON.stringify(directory)}, prefix: 'consumer-',
  label: 'real consumer cleanup probe',
  digests: () => mode === 'cleanup-failure' ? ['missing-original.tgz'] : []});
await writeFile(join(scratch.path, 'original'), 'actual retained file');
await writeFile(${JSON.stringify(observationPath)}, JSON.stringify({
  ...${JSON.stringify(expected)}, status: 'observed', registryClosed: true, consumer: scratch.path}));
if (mode === 'primary-failure') throw new Error('actual child failure');
if (mode === 'signal') process.kill(process.pid, 'SIGTERM');
if (mode !== 'unconfirmed') scratch.passed();
`;
  const run = () => runCleanupConditionedConsumer({command: process.execPath,
    args: ['--input-type=module', '-e', source], observationPath, receiptPath, failurePath, expected,
    env: {...process.env, ACTQL_TEST_PRESERVE_SCRATCH: mode === 'preserve' ? '1' : ''}, timeout: 10_000});
  return {directory, observationPath, receiptPath, failurePath, run};
}

test('only a real child exit zero with its owned scratch removed publishes final success', async t => {
  const fixture = await ownedConsumer(t, 'success');
  const receipt = await fixture.run();
  assert.equal(receipt.status, 'passed'); assert.equal(receipt.scratchRemoved, true);
  assert.equal(receipt.consumerProcess.code, 0); assert.equal(receipt.consumerProcess.signal, null);
  assert.match(receipt.consumerProcess.stdout, /removed .*consumer-/u);
  assert.equal(existsSync(receipt.consumer!), false);
  assert.equal(existsSync(fixture.observationPath), false);
  assert.deepEqual(JSON.parse(await readFile(fixture.receiptPath, 'utf8')), receipt);
  assert.deepEqual(await readdir(fixture.directory), ['passed.json']);
});

for (const [mode, code] of [['cleanup-failure', 2], ['unconfirmed', 1], ['primary-failure', 1], ['preserve', 0], ['signal', null]] as const) {
  test(`real child ${mode} never publishes a passed receipt`, async t => {
    const fixture = await ownedConsumer(t, mode);
    await assert.rejects(fixture.run());
    assert.equal(existsSync(fixture.receiptPath), false);
    const failed = JSON.parse(await readFile(fixture.failurePath, 'utf8'));
    assert.equal(failed.status, 'failed'); assert.equal(failed.child.code, code);
    assert.equal(existsSync(failed.consumer), true);
    assert.equal(existsSync(fixture.observationPath), true);
    if (mode === 'cleanup-failure') assert.match(failed.child.stderr, /test passed; cleanup failed:.*ENOENT/u);
    if (mode === 'preserve') assert.match(failed.error, /Consumer scratch remains/u);
    if (mode === 'signal') assert.equal(failed.child.signal, 'SIGTERM');
  });
}

test('real registry callback failure cannot produce even provisional observations', async () => {
  const registry = await openReleaseTestRegistry([]);
  await registry.close();
  let failure: TestError | undefined;
  await assert.rejects(finishSourceFreeObservations({scope: 'synthetic-orchestration-only'}, undefined, {
    close: () => registry.close(),
    saveObserved: async () => assert.fail('A failed close cannot produce observations'),
    saveFailed: async error => { failure = error as TestError; },
  }), {code: 'ERR_SERVER_NOT_RUNNING'});
  assert.equal(failure!.code, 'ERR_SERVER_NOT_RUNNING');
});

import {chmod, mkdir, utimes, writeFile} from 'node:fs/promises';
import {observeNativeInitializationSupport, observeCatalogOnlyMockRefusal, observeTimingEnabledPlainInitialization,
  observeNativeNamedResults} from './test-native-cli-source-free-install.mjs';

const supportWire = (mock: boolean | number) => JSON.stringify({version: 'actql-project-init-support/0.1',
  explicitHostDefault: 'source-free', templates: {default: mock, 'source-free': true,
    'churn-risk-mock': mock, 'deal-review-mock': mock}}) + '\n';
const supportReply = {code: 0, signal: null, stderr: '', stdout: supportWire(false)};
const refusalReply = {code: 69, signal: null, stdout: '',
  stderr: 'actql: The installed Native runtime does not implement the selected project bindings; no project files were created.\n'};
const timingReply = {code: 0, signal: null,
  stdout: `Local Host adopted; no Run has been admitted.\nAccount: local-cli\nAdoption: sha256:${'a'.repeat(64)}\n`,
  stderr: 'ACTQL_NATIVE_TIMINGS {"pid":123,"origin":"first_hook","child_process_counters":false}\n' +
    'ACTQL_NATIVE_LAUNCHER_TIMINGS {"units":"nanoseconds","preparation":1,"child":2,"total":3}\n'};
async function initRoot(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-init-harness-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  return root;
}

test('named Result harness distinguishes original stdout reads from unknown and foreign refusals', async t => {
  const root = await initRoot(t);
  const project = join(root, 'named-results'), foreignProject = join(root, 'foreign-named-results');
  const input = join(project, 'named-results.aql');
  const fixture = JSON.parse(await readFile(new URL('./fixtures/named-result-publication.json', import.meta.url), 'utf8'));
  const calls: [string, string, number][] = [];
  const state = {version: 'actql-run-state/0.1', status: 'succeeded', run_id: 'original-run',
    result_availability: {before_change: 'available', after_change: 'available'}};
  const report = await (observeNativeNamedResults as WithFixturePort<typeof observeNativeNamedResults>)({root, cli: async (args, cwd, code = 0) => {
    calls.push([args[0], cwd, code]);
    if (args[0] === 'init') {
      assert.deepEqual(args.slice(1, 3), ['--template', 'source-free']);
      return mkdir(args[3]);
    }
    if (args[0] === 'run') {
      assert.equal(cwd, project);
      assert.equal(await readFile(input, 'utf8'), fixture.aql);
      return {stdout: JSON.stringify(state), sourceFreeWork: {pid: calls.length}};
    }
    assert.equal(args[1], state.run_id);
    if (args[0] === 'status') {
      assert(!existsSync(input));
      return {stdout: JSON.stringify(state)};
    }
    const name = args[3];
    if (args.includes('--output')) {
      assert.equal(cwd, project);
      assert(!existsSync(input));
      assert.equal(name, 'before_change');
      assert(args.includes('--json'));
      const path = join(project, args[args.indexOf('--output') + 1]);
      const request = {result: name, result_cid: 'sha256:' + '1'.repeat(64)};
      const identity = {delivery_id: 'file-' + '2'.repeat(64), request};
      const envelope = {version: 'actql-cli-run-response/0.1', run: state};
      if (code === 1) {
        assert.equal(await readFile(path, 'utf8'), '{"n":9}\n');
        return {stdout: JSON.stringify({...envelope, delivery_status: 'pending', deliveries: [
          {...identity, status: 'pending', error: {code: 'LocalResultDeliveryUnconfirmed'}},
        ]})};
      }
      const body = fixture.results[name].map((row: unknown) => JSON.stringify(row)).join('\n') + '\n';
      const receipt = {delivered_byte_count: Buffer.byteLength(body),
        delivered_sha256: createHash('sha256').update(body).digest('hex')};
      await writeFile(path, body, {flag: 'wx'});
      await writeFile(join(project, args[args.indexOf('--receipt') + 1]), JSON.stringify(receipt), {flag: 'wx'});
      return {stdout: JSON.stringify({...envelope, delivery_status: 'delivered', deliveries: [
        {...identity, status: 'delivered', receipt},
      ]}), sourceFreeWork: {pid: calls.length}};
    }
    if (code === 1) {
      if (cwd === project) assert.equal(name, 'undeclared');
      else assert.equal(cwd, foreignProject);
      return {stdout: '', stderr: cwd === project ? 'actql-native-client: LocalResultNotDeclared' : 'LocalOriginalRunStateUnavailable'};
    }
    assert.equal(cwd, project);
    const body = fixture.results[name].map((row: unknown) => JSON.stringify(row)).join('\n') + '\n';
    return {stdout: body, sourceFreeWork: {pid: calls.length}};
  }});
  assert.equal(calls.filter(([command]) => command === 'run').length, 1);
  assert.equal(calls.filter(([command, , code]) => command === 'result' && code === 1).length, 4);
  assert.equal(report.nativeRunAndResultProcesses, 6);
  assert.equal(report.coldNamedFileDelivered, true);
  assert.equal(report.foreignRunRefused, true);
  assert.equal(report.coldSavedWithoutProgram, true);
});

test('init harness independently requires both templates, both target states and repeated no-write refusals', async t => {
  const root = await initRoot(t), calls: CommandCall[] = [];
  // Synthetic replies test harness assertions only, never Native acceptance.
  const report = await observeNativeInitializationSupport({root, cli: async (args, cwd, code = 0) => {
    calls.push({args, cwd, code}); return args.at(-1) === 'project-init-support' ? supportReply : refusalReply;
  }});
  assert.equal(report.scope, 'unsupported-mock-initialization-refusal-only');
  assert.equal(calls.length, 9); assert.equal(report.cases.length, 8);
  assert.deepEqual(calls[0], {args: ['--config', join(root, 'query-no-write/actql.config.json'),
    '--state-dir', join(root, 'query-no-write/state'), 'project-init-support'], cwd: join(root, 'query-no-write'), code: 0});
  assert.deepEqual(report.query.before, report.query.after);
  assert.deepEqual(report.query.after.entries, []);
  const expected = [];
  for (const template of ['deal-review-mock', 'churn-risk-mock']) for (const target of ['new', 'empty']) {
    for (let i = 0; i < 2; i++) expected.push({args: ['init', '--template', template, target],
      cwd: join(root, `refused-${template}`), code: 69});
  }
  assert.deepEqual(calls.slice(1), expected);
  for (const value of report.cases) {
    assert.deepEqual(value.parentBefore, value.parentAfter);
    assert.deepEqual(value.emptyBefore, value.emptyAfter);
    for (const key of ['dev', 'ino', 'mode', 'mtimeNs', 'ctimeNs']) assert.equal(typeof (value.emptyAfter as Record<string, unknown>)[key], 'string');
  }
});

for (const change of ['created-new', 'changed-mode', 'changed-mtime', 'created-entry', 'wrong-code', 'unexpected-stdout']) {
  test(`no-write harness refuses ${change} despite a purported unsupported reply`, async t => {
    const root = await initRoot(t);
    await assert.rejects(observeNativeInitializationSupport({root, cli: async (args, cwd) => {
      if (args.at(-1) === 'project-init-support') return supportReply;
      if (change === 'created-new') await mkdir(join(cwd, 'new'));
      if (change === 'changed-mode') await chmod(join(cwd, 'empty'), 0o755);
      if (change === 'changed-mtime') await utimes(join(cwd, 'empty'), 123, 456);
      if (change === 'created-entry') await writeFile(join(cwd, 'empty', 'partial'), 'unexpected project data');
      return {...refusalReply, ...(change === 'wrong-code' ? {code: 0} : {}),
        ...(change === 'unexpected-stdout' ? {stdout: 'scaffolded\n'} : {})};
    }}));
  });
}

test('malformed or unavailable Native capability cannot silently skip refusal coverage', async t => {
  for (const reply of [{...supportReply, code: 69}, {...supportReply, stderr: 'query diagnostics'},
    {...supportReply, stdout: supportWire(1)}]) {
    const root = await initRoot(t);
    await assert.rejects(observeNativeInitializationSupport({root, cli: async () => reply}));
    assert.deepEqual(await readdir(root), ['query-no-write']);
    assert.deepEqual(await readdir(join(root, 'query-no-write')), []);
  }
});

test('available Native Mock implementation stays unmeasured in the source-free consumer', async t => {
  const root = await initRoot(t), calls: CommandCall[] = [];
  const report = await observeNativeInitializationSupport({root, cli: async (args, cwd) => {
    calls.push({args, cwd});
    return {...supportReply, stdout: supportWire(true)};
  }});
  assert.equal(calls.length, 1);
  assert.equal(calls[0].args.at(-1)!, 'project-init-support');
  assert.equal(report.scope, 'mock-implementation-available-execution-unmeasured');
  assert.equal(report.support.templates['churn-risk-mock'], true);
  assert.equal(report.support.templates['deal-review-mock'], true);
  assert.deepEqual(report.cases, []);
  assert.deepEqual(report.query.before, report.query.after);
  assert.deepEqual(await readdir(root), ['query-no-write']);
  assert.deepEqual(await readdir(join(root, 'query-no-write')), []);
});

test('plain init harness selects timings only for init and restores the caller environment', async () => {
  for (const initial of [undefined, '0', '1']) {
    const environment = initial === undefined ? {} : {ACTQL_NATIVE_TIMINGS: initial};
    const report = await observeTimingEnabledPlainInitialization({root: '/synthetic-root', environment,
      cli: async (args, cwd) => {
        assert.deepEqual(args, ['init', '--template', 'source-free', 'project']); assert.equal(cwd, '/synthetic-root');
        assert.equal(environment.ACTQL_NATIVE_TIMINGS, '1'); return timingReply;
      }});
    assert.deepEqual(environment, initial === undefined ? {} : {ACTQL_NATIVE_TIMINGS: initial});
    assert.equal(report.scope, 'plain-initialization-with-diagnostics');
  }
});

test('init failure and missing or duplicated timing markers never become initialization success', async () => {
  const environment = {};
  await assert.rejects(observeTimingEnabledPlainInitialization({root: '/synthetic-root', environment,
    cli: async () => { throw new Error('real call failed'); }}), /real call failed/u);
  assert.deepEqual(environment, {});
  for (const reply of [{...timingReply, code: 69}, {...timingReply, stderr: ''},
    {...timingReply, stderr: timingReply.stderr + timingReply.stderr},
    {...timingReply, stderr: timingReply.stderr + 'unrecognized diagnostics\n'},
    {...timingReply, stdout: supportReply.stdout}]) {
    await assert.rejects(observeTimingEnabledPlainInitialization({root: '/synthetic-root', environment,
      cli: async () => reply}));
    assert.deepEqual(environment, {});
  }
});

test('query no-write harness rejects config or state creation before any init attempt', async t => {
  for (const target of ['configuration', 'state']) {
    const root = await initRoot(t);
    let calls = 0;
    await assert.rejects(observeNativeInitializationSupport({root, cli: async args => {
      calls++;
      assert.equal(args.at(-1)!, 'project-init-support');
      if (target === 'configuration') await writeFile(args[1], '{}\n');
      else await mkdir(args[3]);
      return supportReply;
    }}), /Unexpected initialized target/u);
    assert.equal(calls, 1);
  }
});

const catalogRefusalReply = {code: 1, signal: null, stdout: '',
  stderr: 'actql-native-client: LocalProjectBindingsUnavailable\n'};

test('catalog-only control requires its original Native refusal without state or input creation', async t => {
  const root = await initRoot(t), calls: CommandCall[] = [];
  // Synthetic replies prove harness assertions only, not Native execution.
  const report = await observeCatalogOnlyMockRefusal({root, cli: async (args, cwd, code) => {
    calls.push({args, cwd, code});
    assert.deepEqual(JSON.parse(await readFile(args[1], 'utf8')), {
      version: 'actql-config/0.1', mock: {catalog: 'never-opened.json'},
      connectors: 'never-opened-connectors.json',
    });
    return catalogRefusalReply;
  }});
  const directory = join(root, 'refused-catalog-only');
  assert.deepEqual(calls, [{args: ['--config', join(directory, 'actql.config.json'),
    '--state-dir', join(directory, 'state'), 'check', 'never-read.aql'], cwd: directory, code: 1}]);
  assert.equal(report.scope, 'catalog-only-mock-binding-refusal-only');
  assert.deepEqual(report.before, report.after);
  assert.deepEqual(report.configurationBefore, report.configurationAfter);
  assert.deepEqual(report.after.entries, ['actql.config.json']);
});

for (const change of ['success', 'foreign-error', 'output', 'created-state', 'created-input', 'changed-config']) {
  test(`catalog-only control rejects ${change} rather than reporting an unsupported-binding pass`, async t => {
    const root = await initRoot(t);
    await assert.rejects(observeCatalogOnlyMockRefusal({root, cli: async (args, cwd) => {
      if (change === 'created-state') await mkdir(args[3]);
      if (change === 'created-input') await writeFile(join(cwd, 'never-opened.json'), '{}');
      if (change === 'changed-config') await writeFile(args[1], '{}');
      return {...catalogRefusalReply, ...(change === 'success' ? {code: 0} : {}),
        ...(change === 'foreign-error' ? {stderr: 'actql-native-client: missing file\n'} : {}),
        ...(change === 'output' ? {stdout: 'verified\n'} : {})};
    }}));
  });
}

function numericOperatorInputs() {
  return {assets: Object.fromEntries([...nativeLocalDefaultAssets()]
    .map(([name, bytes]) => [name, bytes.toString('utf8')])) as Parameters<typeof prepareNativeNumericOperator>[0]['assets'],
    libraries: {sqlite: '/original/installed/sqlite.so', crypto: '/original/installed/crypto.so'},
    runtimeWire: '{"originalManifest":true}\n'};
}

test('Protected File Model Effect installs the selected Task, policies and signer on its one operator', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-file-effect-operator-test-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const project = join(await realpath(parent), 'operator');
  const inputs = numericOperatorInputs();
  const taskId = 'model-task:churn-risk.v1';
  const selected = await prepareControlledNativeFileModelEffect({project, assets: inputs.assets,
    endpoint: 'https://127.0.0.1:12345/v1/chat/completions', certPath: join(project, 'controlled-ca.pem'),
    runtimeSha256: 'b'.repeat(64), selection: {prefix: 'model', taskId, model: 'controlled-chat',
      token: 'synthetic-test-token'},
    prepareProject: path => prepareNativeNumericOperator({...inputs, project: path, maxRows: 100}),
  });
  const read = async (file: string) => JSON.parse(await readFile(join(project, file), 'utf8'));
  assert.deepEqual(selected.configuration, ['--mode', 'local', '--config-root', project,
    '--config-file', 'operator.json', '--host-config', join(project, 'host.json')]);
  assert.deepEqual(await read('host.json'), {version: 'actql-host/0.1'});
  assert.deepEqual(await read('model-tasks.json'), {version: 'actql-model-tasks/0.1', tasks: {}, providers: {}});
  assert.deepEqual((await read('actql.config.json')).mock.answers, {});
  await assert.rejects(read('churn-risk.v1.yaml'), {code: 'ENOENT'});
  const {native: {check_environment, local}} = await read('operator.json');
  const {evidence_bundle_cid, ...environment} = await read('environment.json');
  verifyIdentity(environment, evidence_bundle_cid);
  assert.equal(check_environment.evidence_bundle_cid, evidence_bundle_cid);
  const [{contract_cid, ...task}] = environment.model_task_contracts;
  verifyIdentity(task, contract_cid);
  assert.equal(task.task_id, taskId);
  assert.equal(selected.original.task, contract_cid);
  assert.equal(local.state_parent, project);
  assert.equal(local.state_name, localSqliteFormat.storeLocation.stateDirectory);
  const {principal, connection} = local;
  assert.deepEqual(local.initial_host_signing, {principal, connection, resource: 'key/initial-host-attestation'});
  assert.equal(local.installation_files.filter((name: string) => name === 'host.json').length, 1);
  const account = await read('account.json');
  assert.equal(Object.hasOwn(account, 'bootstrap'), false);
  assert.deepEqual(account.entries.map((entry: AccountEntry) => [
    entry.entry_id, entry.outcome, entry.connection.any_of[0], entry.resource.any_of[0], entry.operation.any_of,
  ]), [
    ['bounded-effect-file', 'allow', 'drive', 'files', ['read']],
    ['bounded-effect-result', 'allow', connection, 'result/updates', ['read']],
    ['bounded-effect-run', 'allow', connection, 'run', ['cancel', 'publish', 'read', 'resolve', 'submit']],
    ['bounded-effect-signer', 'allow', connection, 'key/initial-host-attestation', ['sign']],
    ['bounded-effect-target', 'delegate', 'salesforce', 'Opportunity', ['effect']],
    ['bounded-effect-target-read', 'allow', 'salesforce', 'Opportunity', ['read']],
    ['bounded-native-model', 'allow', 'models/http', contract_cid, ['infer', 'model_raw_capture']],
  ]);
  const {modelRawDataPolicy, finalResultPolicy} = selected.policy;
  assert.equal(await readFile(join(project, 'model-data.json'), 'utf8'), canonicalText(modelRawDataPolicy));
  const {native: {result_read}} = await read('read.json');
  assert.deepEqual(result_read.result_names, ['updates']);
  assert.equal(result_read.data_policy_cids.length, 1);
  verifyIdentity(finalResultPolicy, result_read.data_policy_cids[0]);
});

test('Ordered File Model Effect admits the exact producer dependency and one downstream DELETE', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-ordered-file-effect-test-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const project = join(await realpath(parent), 'operator');
  const inputs = numericOperatorInputs();
  const producerTask = 'model-task:churn-risk.v1';
  const receiverTask = 'model-task:churn-risk-confirm.v1';
  const selected = await prepareControlledNativeFileModelEffect({
    project, assets: inputs.assets, runtimeSha256: 'b'.repeat(64),
    endpoint: 'https://127.0.0.1:12345/v1/chat/completions', certPath: join(project, 'controlled-ca.pem'),
    selection: {prefix: 'model', taskId: producerTask, model: 'controlled-chat', token: 'synthetic-producer'},
    receiver: {endpoint: 'https://127.0.0.1:12346/v1/chat/completions',
      selection: {prefix: 'confirm', taskId: receiverTask, model: 'controlled-confirm', token: 'synthetic-receiver',
        provider: 'models/r6-receiver', apiMode: 'chat-completions', receivesModelOutput: true}},
    prepareProject: path => prepareNativeNumericOperator({...inputs, project: path, maxRows: 16}),
  });
  const [producer, receiver] = selected.originals;
  const read = async (file: string) => JSON.parse(await readFile(join(project, file), 'utf8'));
  const {native: {local}} = await read('operator.json');
  const [first, second] = local.model_http_installations;
  assert.equal(first.response_profile_cid, producer.profile);
  assert.equal(second.response_profile_cid, receiver.profile);
  const {upstream_model_outputs: dependency} = await read(second.run_policy_file);
  assert.equal(dependency.receiving_task_cid, receiver.task);
  assert.equal(dependency.inputs.length, 1);
  assert.deepEqual(dependency.inputs.map((input: Record<string, unknown>) =>
    [input.producer_stage, input.producer_step, input.producer_task_cid, input.producer_binding_cid,
      input.receiving_binding_cid, input.classification]),
  [[1, 1, producer.task, producer.binding, receiver.binding, 'internal']]);
  const program = await read(selected.fixture.document);
  const [source, infer, confirm] = program.stages;
  assert.deepEqual(source.inputs.files, {connector: 'drive', resource: 'files', view: 'records'});
  assert.equal(infer.steps[1].infer.contract, producerTask);
  assert.equal(infer.effects, undefined);
  assert.deepEqual(confirm.inputs.rows.result, {stage: infer.id, result: 'rows'});
  assert.equal(confirm.steps[1].infer.contract, receiverTask);
  assert.deepEqual(confirm.steps[1].infer.input, {prior: {field: 'value'}});
  assert.equal(confirm.effects.remove.delete.target, 'connector://salesforce/Opportunity');
  assert.deepEqual(program.results.updates.from, {stage: confirm.id, result: 'rows'});
});

test('Native numeric operator retains low defaults and authors an explicit finite original before adoption', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-numeric-policy-test-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const project = join(parent, 'operator'), inputs = numericOperatorInputs();
  const before = structuredClone(inputs);
  const selected = await prepareNativeNumericOperator({project, ...inputs, maxRows: 100000});
  assert.deepEqual(inputs, before, 'Installed assets and libraries must not be changed');
  assert.equal(Object.hasOwn(JSON.parse(inputs.assets.environment).host_policy_profile.capacity,
    'max_relation_output_rows'), false);
  const environment = JSON.parse(await readFile(join(project, 'environment.json'), 'utf8'));
  const {evidence_bundle_cid: identity, ...body} = environment;
  verifyIdentity(body, identity);
  const expected = JSON.parse(inputs.assets.environment); delete expected.evidence_bundle_cid;
  Object.assign(expected.host_policy_profile.capacity, {
    max_relation_output_rows: 100000, max_artifact_rows: 100000, max_artifact_bytes: 16777216});
  assert.deepEqual(body, expected, 'No unrelated policy quantity changes');
  assert.deepEqual(selected.configuration, ['--mode', 'local', '--config-root', project,
    '--config-file', 'operator.json']);
  const account = JSON.parse(await readFile(join(project, 'account.json'), 'utf8'));
  assert.deepEqual(account.entries.map((entry: AccountEntry) => entry.entry_id), ['numeric-result', 'numeric-run']);
  assert.deepEqual(account.entries.map((entry: AccountEntry) => [entry.resource.any_of, entry.operation.any_of]),
    [[['result/answer0'], ['read']], [['run'], ['cancel', 'publish', 'read', 'submit']]]);
  const configuration = JSON.parse(await readFile(join(project, 'operator.json'), 'utf8'));
  assert.deepEqual(configuration.native.check_environment,
    {file: 'environment.json', evidence_bundle_cid: identity});
  assert.equal(configuration.native.local.sqlite_library, inputs.libraries.sqlite);
  assert.equal(configuration.native.local.signature_library, inputs.libraries.crypto);
  assert.deepEqual(configuration.native.local.installation_files,
    ['run.json', 'read.json', 'retention.json', 'store.json', 'runtime.json', 'profile.json', 'file-read.json']);
  assert.equal(configuration.native.local.run_policy_profile_file, 'profile.json');
  assert.equal(await readFile(join(project, 'runtime.json'), 'utf8'), inputs.runtimeWire);
  const run = JSON.parse(await readFile(join(project, 'run.json'), 'utf8')).native.run;
  const retention = JSON.parse(run.retention_policy_wire);
  const {effective_retention_policy_cid: retentionCid, ...retentionBody} = retention;
  verifyIdentity(retentionBody, retentionCid);
  const profileWire = await readFile(join(project, 'profile.json'), 'utf8');
  const profile = JSON.parse(profileWire);
  assert.deepEqual(profile, {
    version: 'actql-local-run-policy-profile/0.1',
    available_for_ms: 86400000, delete_after_ms: 172800000,
    metadata_after_ms: 604800000, read_for_ms: 86400000,
    effective_data_policy_cid: run.source_free.result_policy_cid,
    retention_contract_cid: retention.retention_contract_cid,
    metadata_retention_policy_cid: retention.metadata_retention_policy_cid,
    clock_contract_cid: retention.clock_contract_cid,
  });
  const read = JSON.parse(await readFile(join(project, 'read.json'), 'utf8')).native.result_read;
  verifyIdentity(profile, read.run_policy_profile_cid);
  assert.equal(Object.hasOwn(read, 'expires_at'), false);
  assert.deepEqual([read.run_file, read.retention_file, read.store_file],
    ['run.json', 'retention.json', 'store.json']);
  const fileRead = JSON.parse(await readFile(join(project, 'file-read.json'), 'utf8')).native.result_read;
  assert.deepEqual(fileRead, {...read, sink: 'file', purpose: 'cli-file'});
  assert.equal(run.source_free.registry, inputs.assets.registry);
  assert.equal(run.source_free.values, inputs.assets.values);
  assert.equal(run.result_payload_bytes, 16777216);
  assert.equal(existsSync(join(project, localSqliteFormat.storeLocation.stateDirectory)), false, 'DATA assembly cannot initialize a Host');
  await assert.rejects(prepareNativeNumericOperator({project, ...inputs, maxRows: 100000}), {code: 'EEXIST'});
  assert.equal(JSON.parse(await readFile(join(project, 'environment.json'), 'utf8')).evidence_bundle_cid, identity);
});

test('Native SQL row-policy fixture declares the exact result before adoption without changing defaults', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-numeric-sql-policy-test-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const project = join(parent, 'operator'), inputs = numericOperatorInputs();
  const before = structuredClone(inputs);
  await prepareNativeNumericOperator({project, ...inputs, maxRows: 1, includeSqlResult: true});
  assert.deepEqual(inputs, before);
  const environment = JSON.parse(await readFile(join(project, 'environment.json'), 'utf8'));
  assert.equal(environment.host_policy_profile.capacity.max_relation_output_rows, 1);
  assert.equal(environment.host_policy_profile.capacity.max_artifact_rows, 1);
  const account = JSON.parse(await readFile(join(project, 'account.json'), 'utf8'));
  assert.deepEqual(account.entries.map((entry: AccountEntry) => entry.entry_id),
    ['numeric-result', 'numeric-run', 'numeric-sql-result'],
    'The actual Account wire requires canonical entry-id order before adoption');
  assert.deepEqual(account.entries.filter((entry: AccountEntry) => entry.operation.any_of.includes('read') &&
    entry.resource.any_of.some((resource: string) => resource.startsWith('result/')))
    .map((entry: AccountEntry) => [entry.resource.any_of, entry.operation.any_of]),
  [[['result/answer0'], ['read']], [['result/main'], ['read']]]);
  for (const file of ['read.json', 'file-read.json']) {
    const selected = JSON.parse(await readFile(join(project, file), 'utf8')).native.result_read;
    assert.deepEqual(selected.result_names, ['answer0', 'main']);
  }
  assert.equal(existsSync(join(project, localSqliteFormat.storeLocation.stateDirectory)), false, 'All selections precede ordinary adoption');
});

test('Native terminal Content fixture emits its exact Account grant in canonical order', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-terminal-content-account-test-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const project = join(parent, 'operator');
  await prepareNativeNumericOperator({project, ...numericOperatorInputs(), maxRows: 16,
    additionalResultNames: ['file']});
  const account = JSON.parse(await readFile(join(project, 'account.json'), 'utf8'));
  assert.deepEqual(account.entries.map((entry: AccountEntry) => entry.entry_id),
    ['numeric-result', 'numeric-result-file', 'numeric-run']);
  const content = account.entries[1];
  assert.deepEqual([content.resource.any_of, content.operation.any_of], [['result/file'], ['read']]);
  for (const file of ['read.json', 'file-read.json']) {
    const selected = JSON.parse(await readFile(join(project, file), 'utf8')).native.result_read;
    assert.deepEqual(selected.result_names, ['answer0', 'file']);
  }
  assert.equal(existsSync(join(project, localSqliteFormat.storeLocation.stateDirectory)), false, 'All selections precede ordinary adoption');
});

test('Native numeric operator harness uses one selected install and preserves distinct low-policy refusal', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-numeric-operator-harness-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const project = join(parent, 'operator');
  let unionAttempts = 0;
  const original = {version: 'actql-run-state/0.1', run_id: 'one-original', status: 'succeeded'};
  const failed = {version: 'actql-run-state/0.1', run_id: 'sha256:' + '1'.repeat(64), status: 'failed',
    control: {physical_stop: 'confirmed'}, result_available: false,
    result_availability: {main: {state: 'unavailable', reason: 'not_published'}},
    terminal_error: {code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'Run ended before publication: cause=rows.row_limit.'}};
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const report = await (observeNativeNumericOperatorScale as WithFixturePort<typeof observeNativeNumericOperatorScale>)({project, ...numericOperatorInputs(),
    cli: async (all, cwd, expected = 0) => {
      assert.deepEqual(all.slice(0, 3), ['--mode', 'local', '--config-root']);
      assert.equal(all[3], cwd); assert.deepEqual(all.slice(4, 6), ['--config-file', 'operator.json']);
      const args = all.slice(6), low = cwd !== project;
      const environment = JSON.parse(await readFile(join(cwd, 'environment.json'), 'utf8'));
      assert.equal(environment.host_policy_profile.capacity.max_relation_output_rows, low ? 1 : 100000);
      if (args[0] === 'adopt') {
        assert.deepEqual(args, ['adopt', '--initialize-signing', '--json']);
        if (low) {
          await mkdir(join(cwd, stateDirectory));
          const journal = new DatabaseSync(join(cwd, stateDirectory, journalDatabaseFile));
          try {
            journal.exec('CREATE TABLE actql_records (namespace TEXT, record_key TEXT, revision INTEGER, body BLOB)');
          } finally { journal.close(); }
        }
        return {code: 0, signal: null, stdout: JSON.stringify({kind: 'local_host_adopted'})};
      }
      if (low) {
        if (args[0] === 'check') {
          return {stdout: JSON.stringify({outcome: 'completed', report: {
            verdict: 'verified', runnable: {verdict: 'yes'}}})};
        }
        if (args[0] === 'result') {
          assert.deepEqual(args, ['result', 'prior-one-row', '--format', 'jsonl']);
          return {stdout: '{"n":79}\n'};
        }
        if (args[0] === 'status') {
          assert.equal(expected, 0);
          assert.deepEqual(args, ['status', failed.run_id, '--json']);
          return {code: 0, signal: null, pid: 119, stdout: JSON.stringify(failed)};
        }
        if (args[0] === 'run') {
          if (args[1] === 'union-before.sql') {
            assert.equal(expected, 0);
            return {stdout: JSON.stringify({status: 'succeeded', run_id: 'prior-one-row'})};
          }
          assert.equal(expected, 1);
          if (args[1] === 'low.json') {
            assert.deepEqual(args, ['run', 'low.json', '--format', 'json', '--json']);
            const small = JSON.parse(await readFile(join(cwd, 'low.json'), 'utf8'));
            assert.deepEqual(small.stages[0].steps[0].values.rows, [{v0: 0}, {v0: 1}]);
          } else {
            unionAttempts += 1;
            assert.deepEqual(args, ['run', 'union-low.sql', '--format', 'sql', '--json']);
            assert.equal(await readFile(join(cwd, 'union-low.sql'), 'utf8'),
              'SELECT 0 AS n UNION ALL SELECT 1 AS n');
            const journal = new DatabaseSync(join(cwd, stateDirectory, journalDatabaseFile));
            try {
              const save = journal.prepare("INSERT INTO actql_records VALUES (?, ?, 0, x'00')");
              save.run('client_runs', 'refused-run');
              save.run('client_submitted_intents', failed.run_id);
            } finally { journal.close(); }
          }
          return {code: 1, signal: null, pid: 118,
            stdout: args[1] === 'low.json' ? '' : JSON.stringify(failed), stderr: JSON.stringify(args[1] === 'low.json'
            ? {code: 'ACTQL_E_PROGRAM_INVALID'}
            : {code: 'ACTQL_E_EXECUTION_LIMIT', message: 'Local row execution exceeded its admitted row or workspace limit.'})};
        }
        assert.deepEqual(args, ['sql', 'SELECT 83 AS n', '--format', 'jsonl']);
        assert.equal(expected, 0);
        return {code: 0, signal: null, stdout: '{"n":83}\n'};
      }
      if (args[0] === 'result') {
        assert.equal(args[1], original.run_id);
        assert.equal(dirname(args.at(-1)!), project + '-output');
        assert.equal(cwd, project, 'Output placement cannot change the selected Host');
        await writeFile(args.at(-1)!, Array.from({length: 100000}, (_, v0) => JSON.stringify({v0})).join('\n') + '\n');
      } else if (args[0] === 'status') {
        assert.equal(args[1], original.run_id);
        assert.equal(existsSync(join(project, 'numeric-scale.json')), false);
      } else assert.equal(args[0], 'run');
      return {code: 0, signal: null, stdout: JSON.stringify(original)};
    }});
  assert.equal(unionAttempts, 1, 'The original refused UNION is never resubmitted');
  assert.equal(report.first.rows, 100000); assert.equal(report.saved.rows, 100000);
  assert.equal(report.operator.lowPolicyRefused, true);
  assert.equal(report.operator.maxRows, 100000);
  assert.deepEqual(report.operator.lowUnionRowPolicy, {explicitRowPolicy: 1, originalRejectedRows: 2,
    recoveryRows: [{n: 83}], classification: 'runtime-row-or-workspace-limit',
    checkRunnable: true, publicFailureStateReturned: true, coldSavedFailure: true, coldAddedRuns: 0, priorSavedAfterRefusal: true,
    sameParentBudgetRefusal: 'not-tested', recoveryFirstCloseObserved: false,
    physicalAckIndependentlyObserved: false});
});

test('Native resource fixtures separate long scalars, Unicode escapes and small-input expansion', () => {
  const [long, unicode, expanded] = nativeResourceShapeFixtures();
  assert.deepEqual([long.id, unicode.id, expanded.id],
    ['few-long-strings', 'unicode-escapes', 'small-input-large-output']);
  assert.deepEqual(long.expectedRows, [{id: 0, text: 'a'.repeat(524288)}, {id: 1, text: 'b'.repeat(524288)}]);
  assert.equal((long.program.stages[0].steps[0] as ResourcePlanStep).values.rows.length, 2);
  assert(Buffer.byteLength(JSON.stringify(long.program)) > 1048576,
    'Few long scalars must cross the old wire-byte frontier without many nodes');
  assert.equal(unicode.expectedRows[0].text, '日本語😀'.repeat(128));
  assert.equal(unicode.expectedRows[1].text, 'e\u0301'.repeat(128));
  assert.notEqual(unicode.expectedRows[1].text, unicode.expectedRows[1].text.normalize('NFC'));
  assert.equal(unicode.expectedRows[3].text, '"\\\b\f\n\r\t\u0000\u001f'.repeat(128));
  assert.equal(unicode.expectedRows[4].text, '\u2028\u2029'.repeat(128));
  for (const fixture of [long, unicode, expanded]) {
    if (fixture !== long) assert(Buffer.byteLength(JSON.stringify(fixture.program)) < 65536);
    assert.equal((fixture.program.stages[0].steps[0] as ResourcePlanStep).values.rows[0].text.literal, fixture.expectedRows[0].text);
  }
  assert.equal((expanded.program.stages[0].steps[0] as ResourcePlanStep).values.rows.length, 1);
  assert.equal((expanded.program.stages[0].steps[1] as ResourcePlanStep).values.rows.length, 512);
  assert.deepEqual((expanded.program.stages[0].steps[2] as ResourcePlanStep).cross_join,
    {with: 'right_rows', select: {text: 'left.text', copy: 'right.copy'}});
  assert.equal(expanded.expectedRows.length, 512);
  assert.deepEqual(expanded.expectedRows.at(-1), {text: 'expand:'.repeat(585), copy: 511});
  const inputBytes = Buffer.byteLength(JSON.stringify(expanded.program));
  const outputBytes = expanded.expectedRows.reduce((total, row) => total + Buffer.byteLength(JSON.stringify(row)) + 1, 0);
  assert(inputBytes < 16384); assert(outputBytes > 1048576); assert(outputBytes > 100 * inputBytes);
});

test('Native resource oracle reads full scalars and rejects truncation, normalization, extra rows and fields', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-native-resource-oracle-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const path = join(root, 'rows.jsonl');
  const expected = [{id: 0, text: 'e\u0301日本語😀"\\\n\u0000'}, {id: 1, text: 'z'.repeat(16384)}];
  const writeRows = (rows: readonly unknown[]) => writeFile(path, rows.map((row: unknown) => JSON.stringify(row)).join('\n') + '\n');
  await writeRows(expected);
  const complete = await verifyNativeResourceRows(path, expected);
  assert.equal(complete.rows, 2); assert.match(complete.contentSha256, /^[0-9a-f]{64}$/u);
  assert.equal(complete.wireBytes, (await readFile(path)).length);
  for (const rows of [expected.slice(0, 1), [...expected, expected[1]],
    [expected[0], {...expected[1], text: expected[1].text.slice(0, -1)}],
    [{...expected[0], text: expected[0].text.normalize('NFC')}, expected[1]],
    [expected[0], {...expected[1], extra: true}],
    [expected[0], {id: 1}]]) {
    await writeRows(rows);
    await assert.rejects(verifyNativeResourceRows(path, expected));
  }
});

test('Native resource JSONL preserves Unicode separators across stream chunks and CRLF records', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-native-resource-unicode-lines-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const path = join(root, 'rows.jsonl');
  // Cross the read stream chunk boundary, including multi-byte UTF-8 scalars.
  const expected = [{id: 0, text: ('日本語😀\u2028\u2029').repeat(12000)},
    {id: 1, text: 'before\u2028middle\u2029after\n\r'}];
  for (const separator of ['\n', '\r\n']) {
    for (const terminated of [true, false]) {
      const wire = expected.map((row: unknown) => JSON.stringify(row)).join(separator) + (terminated ? separator : '');
      await writeFile(path, wire);
      const complete = await verifyNativeResourceRows(path, expected);
      assert.equal(complete.rows, 2);
      assert.equal(complete.wireBytes, Buffer.byteLength(wire));
    }
  }
  await writeFile(path, expected.map((row: unknown) => JSON.stringify(row)).join('\u2028'));
  await assert.rejects(verifyNativeResourceRows(path, expected));
});

test('Native resource keyed oracle accepts permutations and rejects duplicate or missing keys', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-native-resource-keyed-oracle-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const path = join(root, 'rows.jsonl');
  const expected = [{id: 0, text: 'e\u0301'}, {id: 1, text: '日本語😀'}, {id: 2, text: '"\\\n\u0000'}];
  const writeRows = (rows: readonly unknown[]) => writeFile(path, rows.map((row: unknown) => JSON.stringify(row)).join('\n') + '\n');
  await writeRows(expected);
  const original = await verifyNativeResourceRows(path, expected, 'id');
  await writeRows([expected[2], expected[0], expected[1]]);
  assert.deepEqual(await verifyNativeResourceRows(path, expected, 'id'), original);
  for (const rows of [[expected[0], expected[0], expected[2]],
    [expected[2], expected[0]], [...expected, {id: 3, text: 'foreign'}]]) {
    await writeRows(rows);
    await assert.rejects(verifyNativeResourceRows(path, expected, 'id'));
  }
});

// Synthetic replies qualify only this consumer/oracle orchestration. The
// normal Linux job executes these same fixtures through the installed entry.
async function resourceHarness(t: TestContext, failure?: string) {
  const parent = await mkdtemp(join(tmpdir(), 'actql-native-resource-harness-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const project = join(parent, 'operator'), calls: CommandArgs[] = [];
  const fixtures = nativeResourceShapeFixtures(), inputs = numericOperatorInputs();
  const originalInputs = structuredClone(inputs);
  let fixture: ResourceFixture;
  const cli = async (all: CommandArgs, cwd: string) => {
    assert.equal(cwd, project);
    assert.deepEqual(all.slice(0, 6), ['--mode', 'local', '--config-root', project, '--config-file', 'operator.json']);
    const args = all.slice(6); calls.push(args);
    const capacity = JSON.parse(await readFile(join(project, 'environment.json'), 'utf8')).host_policy_profile.capacity;
    assert.equal(capacity.max_relation_output_rows, 1024);
    assert.equal(capacity.max_artifact_rows, 1024); assert.equal(capacity.max_artifact_bytes, 16777216);
    assert.deepEqual(inputs, originalInputs);
    if (args[0] === 'adopt') return {code: 0, signal: null, stdout: '{"kind":"local_host_adopted"}'};
    if (args[0] === 'run') {
      fixture = fixtures.find(value => args[1] === value.id + '.json')!;
      assert(fixture);
      assert.deepEqual(JSON.parse(await readFile(join(project, args[1]), 'utf8')), fixture.program);
      if (failure === 'run') throw new Error('OriginalResourceRunFailure');
    } else {
      assert.equal(args[1], fixture.id + '-original');
      const saved = args[0] === 'status' || args.at(-1)!.endsWith('-saved.jsonl');
      assert.equal(existsSync(join(project, fixture.id + '.json')), !saved);
      if (args[0] === 'result') {
        assert.equal(dirname(args.at(-1)!), project + '-output');
        const rows = structuredClone(fixture.expectedRows);
        if (saved && failure === 'saved-content') rows.at(-1)!.text += '!';
        if (saved && failure === undefined) rows.reverse();
        await writeFile(args.at(-1)!, rows.map((row: unknown) => JSON.stringify(row)).join('\n') + '\n', {flag: 'wx'});
        if (saved && failure === 'saved-cleanup') return {code: 1, signal: null, stdout: '', stderr: 'OriginalCleanupFailure'};
      }
      if (args[0] === 'status' && failure === 'foreign-run') {
        return {code: 0, signal: null, stdout: JSON.stringify({version: 'actql-run-state/0.1',
          run_id: 'foreign', status: 'succeeded'})};
      }
    }
    return {code: 0, signal: failure === 'signal' ? 'SIGTERM' : null, stdout: JSON.stringify({
      version: 'actql-run-state/0.1', run_id: fixture!.id + '-original', status: 'succeeded'})};
  };
  return {calls, project, observe: () => observeNativeResourceOperatorShapes({project, cli: cli as Cli, ...inputs})};
}

test('Native resource consumer submits each shape once then reads full SAME Saved after input removal', async t => {
  const actor = await resourceHarness(t), report = await actor.observe();
  assert.deepEqual(actor.calls.map(args => args[0]),
    ['adopt', ...Array.from({length: 3}, () => ['run', 'result', 'status', 'result']).flat()]);
  assert.equal(report.observations.length, 3);
  assert.deepEqual(report.observations.map(value => value.first.rows), [2, 5, 512]);
  assert(report.observations[0].inputWireBytes > 1048576);
  assert(report.observations[0].first.wireBytes > 1048576);
  for (const observed of report.observations) {
    assert.equal(observed.inputRemovedBeforeSaved, true);
    assert.deepEqual(observed.saved, observed.first);
    assert.equal(existsSync(join(actor.project, observed.id + '.json')), false);
  }
  assert.equal(report.independentFdInspection, false);
  assert.equal(report.operator.maxRows, 1024);
});

for (const failure of ['run', 'signal', 'saved-content', 'saved-cleanup', 'foreign-run']) {
test(`Native resource ${failure} cannot become acceptance or trigger another submission`, async t => {
  const actor = await resourceHarness(t, failure);
  await assert.rejects(actor.observe());
  assert.equal(actor.calls.filter(args => args[0] === 'run').length, 1);
  assert.equal(actor.calls.some(args => args[1] === 'unicode-escapes.json'), false);
  assert.equal(existsSync(join(actor.project, 'few-long-strings.json')), ['run', 'signal'].includes(failure));
});
}

// Explicit CLI ports exercise only this harness. Real Native queries are
// selected separately by the installed consumer on the matching artifact.
async function fileQueryHarness(t: TestContext, {name='projection', rows=[{trend:'flat'},{trend:'down'}],
  stop, changeInput=false, throwOriginal=false, runnable=true}: FileQueryOptions={}) {
  const parent=await mkdtemp(join(tmpdir(),'actql-file-query-harness-'));
  t.after(()=>rm(parent,{recursive:true,force:true}));
  const fixture=nativeInstalledSourceQueries.find(value=>value.name===name)!,calls: CommandCall[]=[];
  const originalError=new Error('original CLI port failure');
  const data=JSON.stringify({snowflake:{usage_30d:{rows:[
    {account_id:'001Acme',active_users:4,trend:'down'},
    {account_id:'001Globex',active_users:12,trend:'flat'}]}}});
  const cli=async(args: CommandArgs,cwd: string)=>{
    calls.push({args,cwd});
    if(args[0]==='init') {
      assert.deepEqual(args,['init','--template','churn-risk-mock',join(parent,name)]);
      assert.equal(cwd,parent);
      await mkdir(join(parent,name,'mock'),{recursive:true});
      await writeFile(join(parent,name,'mock/data.json'),data,{flag:'wx'});
    } else {
      assert.equal(cwd,join(parent,name));
      assert.equal(await readFile(join(cwd,name+'.sql'),'utf8'),fixture.sql);
    }
    if(args[0]===stop) {
      if(changeInput)await writeFile(join(parent,name,'mock/data.json'),'changed original');
      if(throwOriginal)throw originalError;
      return {status:1,signal:null,stdout:'',stderr:'LocalSourceWorkEntryUnavailable:prepared-unknown'};
    }
    return {status:0,signal:null,stdout:args[0]==='check'?JSON.stringify({report:{verdict:'verified',runnable:{verdict:runnable?'yes':'no'}}})
      :args[0]==='sql'?rows.map(row=>JSON.stringify(row)).join('\n')+'\n':''};
  };
  return {parent,fixture,calls,originalError,
    observe:()=>(observeNativeFileSourceQuery as FileQueryPort)({parent,fixture,cli})};
}

test('original File query harness uses fresh template input and full unordered rows with the control oracle',async t=>{
  const original=await fileQueryHarness(t);
  assert.deepEqual((await original.observe()).rows,[{trend:'flat'},{trend:'down'}]);
  assert.deepEqual(original.calls.map(value=>value.args[0]),['init','check','sql']);
  const control=await fileQueryHarness(t,{name:'combined-control',rows:[{total:16,average:8}]});
  assert.deepEqual((await control.observe()).rows,[{total:16,average:8}]);
  assert.notEqual(original.parent,control.parent);
});

test('original File query harness refuses missing duplicate extra or changed typed rows',async t=>{
  for(const rows of [[],[{trend:'down'}],[{trend:'down'},{trend:'down'}],
    [{trend:'down'},{trend:'flat'},{trend:'flat'}],[{trend:'down'},{trend:'flat',extra:1}],
    [{trend:'down'},{trend:0}]]) {
    const actor=await fileQueryHarness(t,{rows});
    await assert.rejects(actor.observe());
    assert.equal(actor.calls.filter(value=>value.args[0]==='sql').length,1);
  }
});

test('original File query harness preserves int64 wire strings and distinct Number literals',async t=>{
  for(const [name,rows] of [
    ['numeric-projection',[{active_users:'4'},{active_users:'12'}]],
    ['star',[
      {account_id:'001Acme',active_users:'4',trend:'down'},
      {account_id:'001Globex',active_users:'12',trend:'flat'}]],
    ['projection-literal',[{trend:'down',n:1},{trend:'flat',n:1}]],
  ] as const) {
    const actor=await fileQueryHarness(t,{name,rows});
    assert.deepEqual((await actor.observe()).rows,rows);
    assert.deepEqual(actor.calls.map(value=>value.args[0]),['init','check','sql']);
  }
  const rounded=await fileQueryHarness(t,{name:'numeric-projection',
    rows:[{active_users:4},{active_users:12}]});
  await assert.rejects(rounded.observe(),{code:'ERR_ASSERTION'});
  assert.deepEqual(rounded.calls.map(value=>value.args[0]),['init','check','sql']);
});

test('original File query harness keeps refusal Unknown and unrunnable checks failed without retry',async t=>{
  for(const stop of ['init','check','sql']) {
    const actor=await fileQueryHarness(t,{stop});
    await assert.rejects(actor.observe(),/prepared-unknown/u);
    assert.equal(actor.calls.filter(value=>value.args[0]===stop).length,1);
    if(stop!=='sql')assert.equal(actor.calls.some(value=>value.args[0]==='sql'),false);
  }
  const unrunnable=await fileQueryHarness(t,{runnable:false});
  await assert.rejects(unrunnable.observe());
  assert.equal(unrunnable.calls.some(value=>value.args[0]==='sql'),false);
});

test('original File query failure and changed input retain the same primary separately',async t=>{
  const actor=await fileQueryHarness(t,{stop:'sql',throwOriginal:true,changeInput:true});
  await assert.rejects(actor.observe(),error=>error instanceof AggregateError&&
    (error as AggregateError).errors[0]===actor.originalError&&(error as AggregateError).errors.length===2);
  assert.equal(actor.calls.filter(value=>value.args[0]==='sql').length,1);
});

// Explicit CLI ports verify only fixture transport/full-row oracles. They do
// not simulate a Native reader or qualify the unbuilt Source continuation.
test('read-only Mock Query fixtures retain full rows and one original submission',async t=>{
  for(const fixture of nativeReadonlyMockQueries){
    const actor=await fileQueryHarness(t,{name:fixture.name,rows:fixture.rows});
    const result=await actor.observe();
    assert.deepEqual(result.rows,fixture.rows);
    assert.deepEqual(actor.calls.map(call=>call.args[0]),['init','check','sql']);
    assert.equal(actor.calls.filter(call=>call.args[0]==='sql').length,1);
  }
});

test('installed File capacity metadata scope preserves original return failure and environment', async () => {
  for (const original of [{}, {ACTQL_NATIVE_TIMINGS: '0', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: 'false'}]) {
    const environment = {...original, PATH: '/unchanged', ACTQL_NATIVE_MAX_EXECUTION_BYTES: 'hostile'};
    const before = {...environment};
    const primary = new Error('original installed child failure');
    await assert.rejects(withInstalledFileCapacityObservations(environment, () => {
      assert.deepEqual(environment, {...before, ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: '1'});
      throw primary;
    }), error => error === primary);
    assert.deepEqual(environment, before);
    assert.equal(await withInstalledFileCapacityObservations(environment, () => 17), 17);
    assert.deepEqual(environment, before);
  }
});

test('installed File capacity raw forwarding excludes private text and unselected children', () => {
  const original = {ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: '1',
    PATH: '/foreign', HOME: '/foreign', ACTQL_NATIVE_MAX_EXECUTION_BYTES: '999999',
    NODE_OPTIONS: '--import=foreign', LD_PRELOAD: '/foreign'};
  const base = {PATH: '/empty', HOME: '/fresh-home', LANG: 'C.UTF-8', LC_ALL: 'C.UTF-8'};
  const numeric = 'ACTQL_NATIVE_FILE_CAPACITY {"phase":12,"scope_ledger_match":true,"compute":true,"requested_execution":80,"task_capacity":50,"limit_execution":400,"reserved_execution":330,"entry_singleton_execution":100,"row_execution":180}\n';
  const raw = 'private original error control text\n' + numeric + 'original typed refusal\n';
  for (const fixture of nativeInstalledSourceQueries) for (const args of [['init'], ['check'], ['sql']]) {
    const environment = nativeFileSourceQueryEnvironment({fixture, args, emptyPath:base.PATH,
      home:base.HOME, environment:original});
    const selected = fixture.name === 'readonly-filter' && args[0] === 'sql';
    assert.deepEqual(environment, selected ? {...base, ACTQL_NATIVE_TIMINGS:'1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS:'1'} : base);
    const retained: string[]=[];
    retainNativeFileCapacityStderr(environment, raw, body => retained.push(body));
    assert.deepEqual(retained, selected ? [numeric] : []);
    assert.doesNotThrow(() => retainNativeFileCapacityStderr(environment, raw, () => {throw new Error('closed diagnostic writer');}));
  }
  const diagnostic = {ACTQL_NATIVE_TIMINGS:'1',ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS:'1'};
  const helper = new URL('./fixtures/native-file-source-queries.mjs',import.meta.url).href;
  const observed = spawnSync(process.execPath,['--input-type=module','-e',
    `import{retainNativeFileCapacityStderr}from ${JSON.stringify(helper)};retainNativeFileCapacityStderr(${JSON.stringify(diagnostic)},${JSON.stringify(raw)});`],
    {encoding:'utf8',timeout:5000,maxBuffer:65536});
  assert.ifError(observed.error);assert.equal(observed.signal,null);assert.equal(observed.status,0);
  assert.equal(observed.stdout,'');assert.equal(observed.stderr,numeric);
  for(const unmeasured of [numeric.slice(0,-1),numeric+numeric,numeric.replace('\"phase\":12','\"privatePayload\":12')]) {
    const retained: string[]=[];retainNativeFileCapacityStderr(diagnostic,unmeasured,body=>retained.push(body));
    assert.deepEqual(retained,[]);
  }
  const foreign = numeric.replace('"scope_ledger_match":true','"scope_ledger_match":false')
    .replace('"task_capacity":50','"task_capacity":-1')
    .replace('"entry_singleton_execution":100','"entry_singleton_execution":-1')
    .replace('"row_execution":180','"row_execution":-1');
  const retained: string[]=[];retainNativeFileCapacityStderr(diagnostic,foreign,body=>retained.push(body));
  assert.deepEqual(retained,[foreign]);
  for(const invalid of [numeric.replace('"scope_ledger_match":true,',''),
    numeric.replace('"scope_ledger_match":true','"scope_ledger_match":false'),
    foreign.replace('"row_execution":-1','"row_execution":0')]) {
    const rejected: string[]=[];retainNativeFileCapacityStderr(diagnostic,invalid,body=>rejected.push(body));assert.deepEqual(rejected,[]);
  }
  const fixture = nativeReadonlyMockQueries.find(value => value.name === 'readonly-filter')!;
  for (const environment of [{}, {ACTQL_NATIVE_TIMINGS:'1'}, {ACTQL_NATIVE_TIMINGS:'1',ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS:'true'}])
    assert.deepEqual(nativeFileSourceQueryEnvironment({fixture,args:['sql'],emptyPath:base.PATH,home:base.HOME,environment}),base);
});
