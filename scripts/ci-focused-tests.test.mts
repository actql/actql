import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {parse} from 'yaml';
import {focusedPattern, focusedFixtureObjects, stableFocusedFiles, focusedPlan,
  eligibleFocusedChanges, checkFocusedSource, readFocusedTests, validateFocusedTests,
  runFocusedPlan} from './ci-focused-tests.mjs';
import {readChanges, selectTargets, validateSelection, verifyGate, gateJobs, advisoryGateJobs, gateJobRequired, pythonWheelMatrix} from './ci-targets.mjs';

// Evidence custody jobs report their result but do not decide the gate.
const decidingGateJobs = gateJobs.filter(name => !advisoryGateJobs.has(name));
import {testExecutionResult} from './test-execution.mjs';
import {fullCheckpointJobs, policyPaths, resolveMainBaseline} from './ci-main-base.mjs';
import {nativeCoreCiPartitions} from './ci-core-partitions.mjs';

type Changes = Parameters<typeof readFocusedTests>[1];
type FileIdentity = Changes[number]['after'];
type SelectionOptions = Parameters<typeof selectTargets>[1];
type MutableSelection = ReturnType<typeof validateSelection>;
type Outcome = NonNullable<Parameters<typeof verifyGate>[1][string]>;
type WorkflowStep = {uses?: string; run?: string; env: Record<string, string>; if?: string;
  'continue-on-error'?: boolean};
type Workflow = {jobs: Record<string, {needs: string[]; if: string; steps: WorkflowStep[]}>};

const old = '1'.repeat(40), head = '2'.repeat(40), fresh = '3'.repeat(40), zero = '0'.repeat(40);
const current = stableFocusedFiles[0], added = 'src/query_integration/fixed_compute_zero_ports_wbtest.mbt';
const portable = `///|
test "native candidates preserve fixed ports" {
  let owner = zero_input_request_owner("[]")
  let capacity : @connector.FixedComputeCapacity = {
    contract_cid: "sha256:example", max_rows: 100, max_value_bytes: 10000, common_fragment: None,
  }
  let request = @connector.prepare_source_free_fixed_compute_request(owner, capacity).unwrap()
  assert_eq(@connector.fixed_compute_request_input_count(request), 0)
  assert_eq(@connector.fixed_compute_request_inputs(request).length(), 0)
  assert_true(@connector.fixed_compute_request_input(request, 0) is None)
  assert_false(@connector.fixed_compute_request_has_supplied_input(request))
}`;
const change = (path = current, addition = false) => ({path,
  before: {mode: addition ? '000000' : '100644', object: addition ? zero : path === 'docs/development.md' ? '4'.repeat(40) : old},
  after: {mode: '100644', object: path === 'docs/development.md' ? '5'.repeat(40) : fresh}});

test('the current Git package admits a body-only edit to each stable focused file', () => {
  const git = (args: string[]) => execFileSync('git', args, {encoding: 'utf8'});
  for (const path of stableFocusedFiles) {
    const object = git(['rev-parse', `HEAD:${path}`]).trim();
    const source = git(['show', object]);
    // Model an ordinary test-only edit; every after body and shared fixture is
    // read from the actual Git tree rather than reconstructed from the pins.
    const changes = [{path, before: {mode: '100644', object: old},
      after: {mode: '100644', object}}];
    const read = (args: string[]) => args[0] === 'show' && args[1] === old
      ? source + '\n// Previous test-only revision.\n' : git(args);
    const plan = readFocusedTests([path], changes, read);
    assert.deepEqual(plan, focusedPlan([path]));
    assert.equal(selectTargets([path], {focusedChanges: changes, focusedTests: plan}).profile,
      'focused-tests');
  }
});
function gitFixture({changes = [change()], sources = {}, badPin = false, extra = []}:
  {changes?: Changes; sources?: Record<string, string>; badPin?: boolean; extra?: [string, FileIdentity][]} = {}) {
  const files = new Map<string, FileIdentity>(Object.entries(focusedFixtureObjects).map(([path, object]) => [path, {mode: '100644', object}]));
  for (const path of stableFocusedFiles) files.set(path, {mode: '100644', object: fresh});
  for (const entry of changes) if (entry.after.mode !== '000000') files.set(entry.path, entry.after);
  for (const [path, entry] of extra) files.set(path, entry);
  if (badPin) files.get('src/query_integration/moon.pkg')!.object = '9'.repeat(40);
  const commands: string[][] = [];
  const git = (args: string[]) => {
    commands.push(args);
    if (args[0] === 'rev-parse') return head + '\n';
    if (args[0] === 'ls-tree') return [...files].map(([path, entry]) => `${entry.mode} blob ${entry.object}\t${path}\0`).join('');
    if (args[0] === 'show') {
      if (args[1] in sources) return sources[args[1]];
      if (['4'.repeat(40), '5'.repeat(40)].includes(args[1])) return readFileSync(
        new URL('../docs/development.md', import.meta.url), 'utf8') +
        (args[1][0] === '5' ? '\nReviewed prose-only change.\n' : '');
      if ([old, fresh].includes(args[1]) || args[1].includes(':')) return portable;
      return 'fn fixture_helper() { () }';
    }
    if (args.includes('--name-only')) return changes.map(entry => entry.path + '\0').join('');
    if (args.includes('--raw')) return changes.map(entry => `:${entry.before.mode} ${entry.after.mode} ${entry.before.object} ${entry.after.object} ${entry.before.mode === '000000' ? 'A' : entry.after.mode === '000000' ? 'D' : 'M'}\0${entry.path}\0`).join('');
    if (args.includes('--unified=0')) return '+test "native candidate sha256" { assert_true(true) }';
    throw new Error(`Unexpected git command: ${args.join(' ')}`);
  };
  return {git, commands};
}
function selection(changes: Changes = [change()], options: SelectionOptions = {}) {
  const paths = changes.map(entry => entry.path), {git} = gitFixture({changes});
  return selectTargets(paths, {focusedChanges: changes, focusedTests: readFocusedTests(paths, changes, git), ...options});
}
const results = (value: MutableSelection): Record<string, Outcome> => Object.fromEntries(gateJobs.map(name => [name, {
  result: gateJobRequired(value, name) ? 'success' : 'skipped',
  ...(name === 'python-wheels' ? {outputs: Object.fromEntries(
    pythonWheelMatrix(value).include.map(({platform}) => [platform, head]))} : {}),
}]));

test('known maintenance and focused changes select their required job union', () => {
  const entries = [change(), change('docs/development.md')];
  const inspect = (changes: Changes) => {
    const {git} = gitFixture({changes});
    const read = readChanges({pull_request: {base: {sha: old}}}, git);
    return validateSelection(selectTargets(read.paths, read));
  };
  const value = inspect(entries);
  assert.equal(value.profile, 'focused-tests');
  assert.deepEqual(value.focusedChanges, [entries[0]]);
  assert.deepEqual(value.maintenanceChanges, [entries[1]]);
  const separate = [selection(), selectTargets([entries[1].path], {maintenanceChanges: [entries[1]]})];
  const required = new Set(separate.flatMap(item => gateJobs.filter(name => gateJobRequired(item, name))));
  assert.deepEqual(gateJobs.filter(name => gateJobRequired(value, name)), gateJobs.filter(name => required.has(name)));
  const envelope = {sourceRevision: head, selection: value}, context = {sourceRevision: head, event: 'pull_request'};
  assert.equal(verifyGate(envelope, results(value), context).length, gateJobs.length);
  for (const name of required) for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
    const needs = results(value); needs[name] = {result};
    assert.throws(() => verifyGate(envelope, needs, context));
  }
  for (const path of ['package.json', '.github/workflows/ci.yml', 'src/query_integration/moon.pkg',
    'proofs/relation-pipeline/inventory.mts', 'examples/infer-evaluation/new.test.mjs'])
    assert.equal(inspect([...entries, change(path)]).profile, 'full', path);
  for (const bad of [
    {...entries[1], before: {mode: '000000', object: zero}},
    {...entries[1], after: {mode: '000000', object: zero}},
    {...entries[1], after: {mode: '100755', object: fresh}},
  ]) assert.equal(inspect([entries[0], bad]).profile, 'full');
  for (const mutate of [(input: MutableSelection) => {input.maintenanceChanges = null;},
    (input: MutableSelection) => {(input.paths as string[]).push('unregistered');},
    (input: MutableSelection) => {input.focusedChanges = [];}]) {
    const invalid = structuredClone(value); mutate(invalid); assert.throws(() => validateSelection(invalid));
  }
});

test('mixed reviewed Draft preparation never becomes merge evidence', () => {
  const entries = [change(), change('docs/development.md')];
  const {git} = gitFixture({changes: entries});
  const read = readChanges({pull_request: {base: {sha: old}}}, git);
  const value = validateSelection(selectTargets(read.paths, {...read, draft: true}));
  assert.equal(value.profile, 'draft-focused');
  assert.deepEqual(value.maintenanceChanges, [entries[1]]);
  assert.deepEqual(value.focusedChanges, [entries[0]]);
  assert.throws(() => verifyGate({sourceRevision: head, selection: value}, results(value),
    {event: 'pull_request', sourceRevision: head, draft: true}), /Draft preparation/);
  const {git: bad} = gitFixture({changes: entries, badPin: true});
  const unavailable = readChanges({pull_request: {base: {sha: old}}}, bad);
  const refused = validateSelection(selectTargets(unavailable.paths, {...unavailable, draft: true}));
  assert.equal(refused.profile, 'draft');
  assert.equal(refused.focusedTests, null); assert.equal(refused.maintenanceChanges, null);
});

test('registered family includes existing siblings and NEW fixed-compute/join tests', () => {
  for (const path of [current, stableFocusedFiles[1], added, 'src/query_integration/fixed_join_ordered_ports_wbtest.mbt']) {
    assert(focusedPattern.test(path));
    const value = selection([change(path, path !== current)]);
    assert.equal(value.profile, 'focused-tests');
    assert.deepEqual(value.focusedTests!.files, [...new Set([path, ...stableFocusedFiles])].sort());
    validateSelection(value);
  }
});
test('words in strings/comments and abstract native candidate names do not mean native execution', () => {
  assert.equal(checkFocusedSource(portable + '\n// @env native-stub #cfg extern unsafe'), 1);
  assert.equal(checkFocusedSource('test "native" { let native_candidate = "@native_host.read()"; assert_eq(native_candidate, "sha256:capacity") }'), 1);
});
test('actual target/FFI/environment/import boundaries fail closed', () => {
  for (const body of ['@env.get_env_var("KEY")', '@native_host.open()', '@salesforce_host.open()', 'extern "C" fn secret() = "secret"',
    '#cfg(target="native") assert_true(true)', 'unsafe { assert_true(true) }', 'Unreviewed::call()', 'fn callback() { () }']) {
    assert.throws(() => checkFocusedSource(`test "case" { ${body} }`), undefined!, body);
  }
  assert.throws(() => checkFocusedSource('test "case" { let value = "\\{@env.get_env_var(\"X\")}" }'));
});
test('unknown direct and callback helper references do not gain portability from suffix', () => {
  assert.throws(() => checkFocusedSource('test "case" { native_http_fixture() }'));
  assert.throws(() => checkFocusedSource('test "case" { [1].map(native_http_fixture) }', ['native_http_fixture']));
  assert.throws(() => checkFocusedSource('test "case" { let transport : NativeTransport = {} }', ['NativeTransport']));
});
test('new shared helpers or non-test declarations cannot affect other package tests', () => {
  for (const source of ['', '// none', 'fn fake() { () }', 'let shared = 1', portable + '\nfn helper() { () }',
    '#skip\n' + portable, 'test "broken" {']) assert.throws(() => checkFocusedSource(source));
});
test('only exact A/M regular-file identities qualify; deleted/renamed/mode/symlink/mixed paths are full', () => {
  const modified = change(), good = [modified];
  assert(eligibleFocusedChanges([current], good));
  assert(eligibleFocusedChanges([added], [change(added, true)]));
  for (const entry of [
    {...modified, after: {mode: '000000', object: zero}},
    {...modified, before: {mode: '120000', object: old}},
    {...modified, after: {mode: '100755', object: fresh}},
    {...modified, after: modified.before}, {...modified, extra: true},
    {...modified, before: {mode: '000000', object: old}},
  ]) assert.equal(eligibleFocusedChanges([current], [entry]), false);
  for (const path of ['src/query_integration/native_http_wbtest.mbt', 'src/connector_sdk/api.mbt',
    'src/query_integration/moon.pkg', 'src/query_integration/../fixed_compute_bad_wbtest.mbt']) {
    assert.equal(selection([change(), change(path)]).profile, 'full');
  }
  const deleted = {...change(), after: {mode: '000000', object: zero}};
  assert.equal(selection([deleted, change(added, true)]).profile, 'full');
});
test('fixture, import-manifest or missing stable-family drift falls back to full', () => {
  const changes = [change()], paths = [current];
  assert.equal(readFocusedTests(paths, changes, gitFixture({badPin: true}).git), null);
  const absent = gitFixture().git;
  assert.equal(readFocusedTests(paths, changes, args => args[0] === 'ls-tree'
    ? absent(args).split('\0').filter(line => !line.endsWith(stableFocusedFiles[1])).join('\0') : absent(args)), null);
  assert.equal(readFocusedTests(paths, changes, gitFixture({sources: {[fresh]: 'test "bad" { @env.get_env_var("X") }'}}).git), null);
  assert.equal(readFocusedTests(paths, changes, gitFixture({sources: {[old]: 'fn changed_shared_helper() { () }'}}).git), null);
});
test('removing or renaming an existing test case falls back even when other tests still pass', () => {
  const changes = [change()], paths = [current];
  const before = portable + '\ntest "retained sibling" { assert_true(true) }';
  assert.equal(readFocusedTests(paths, changes, gitFixture({sources: {[old]: before}}).git), null);
  assert.equal(readFocusedTests(paths, changes, gitFixture({sources: {[fresh]: portable.replace('native candidates preserve fixed ports', 'renamed')}}).git), null);
  const additions = portable + '\ntest "new ports" { assert_eq(0, 0) }';
  assert(readFocusedTests(paths, changes, gitFixture({sources: {[fresh]: additions}}).git));
  assert.equal(readFocusedTests(paths, changes, gitFixture({sources: {[fresh]: portable + '\n' + portable}}).git), null);
});
test('selection uses complete actual base-to-tested-tree Git inventory, including additions', () => {
  const changes = [change(), change(added, true)], {git, commands} = gitFixture({changes});
  const read = readChanges({pull_request: {base: {sha: old}}}, git);
  assert.deepEqual(read.focusedChanges, changes);
  assert.equal(selectTargets(read.paths, read).profile, 'focused-tests');
  for (const args of commands.filter(args => args[0] === 'diff')) {
    assert(args.includes('--no-renames'));
    assert(args.includes(old) && args.includes(head));
  }
});
test('cumulative main delta selects full when earlier source obligations remain', () => {
  const earlier = '8'.repeat(40), changes = [change(), change('src/connector_sdk/api.mbt')];
  const {git, commands} = gitFixture({changes});
  const read = readChanges({}, git, {baseRevision: earlier});
  assert.equal(selectTargets(read.paths, read).profile, 'full');
  assert(commands.filter(args => args[0] === 'diff').every(args => args.includes(earlier)));
  assert.equal(selection([change()], {event: 'push'}).profile, 'full');
});
test('malformed/truncated raw inventory cannot enable focused selection', () => {
  const {git} = gitFixture();
  assert.throws(() => readChanges({pull_request: {base: {sha: old}}}, args => args.includes('--raw') ? git(args).slice(0, -1) : git(args)));
  assert.throws(() => readChanges({pull_request: {base: {sha: old}}}, args => args.includes('--name-only') ? git(args).slice(0, -1) : git(args)));
});
test('stable family cannot be removed from or forged into the plan', () => {
  const changes = [change()], value = focusedPlan([current]);
  validateFocusedTests([current], changes, value);
  for (const plan of [{...value, files: [current]}, {...value, family: 'all-tests'}, {...value, package: 'src'},
    {...value, files: [...value.files, 'src/platform_native/test.mbt']}]) assert.throws(() => validateFocusedTests([current], changes, plan));
});
test('runner checks only owning JS package and executes every selected file separately', () => {
  const calls: [string, readonly string[], unknown?][] = [], plan = focusedPlan([added]);
  runFocusedPlan(plan, {cwd: '/selected',
    check: ((...args: [string, string[], unknown]) => calls.push(args)) as unknown as typeof execFileSync,
    run: (...args) => {calls.push(args); return 0;}});
  assert.deepEqual(calls[0].slice(0, 2), ['moon', ['check', '--target', 'js', '--deny-warn', 'src/query_integration']]);
  assert.deepEqual(calls.slice(1).map(call => call[1].at(-1)), plan.files);
  assert(calls.slice(1).every(call => call[0] === 'moon' && call[1].slice(0, 3).join(' ') === '--target js --deny-warn'));
});
test('zero/missing/skipped-only file results fail despite other passing family tests', () => {
  const plan = focusedPlan([added]);
  for (const output of ['', 'Total tests: 0, passed: 0, failed: 0.']) {
    const status = testExecutionResult('moon', 'moon', ['test', added], {status: 0, stdout: output}).status;
    assert.notEqual(status, 0);
    assert.throws(() => runFocusedPlan(plan, {check() {}, run: (_kind: string, args: readonly string[]) =>
      args.at(-1) === added ? status : 0} as unknown as Parameters<typeof runFocusedPlan>[1]));
  }
});
test('aggregate requires focused success and legitimate explicit skips, bound to checkout/event', () => {
  const value = selection(), envelope = {sourceRevision: head, selection: value}, context = {sourceRevision: head, event: 'pull_request'};
  assert.equal(verifyGate(envelope, results(value), context).length, gateJobs.length);
  for (const name of decidingGateJobs) for (const bad of ['failure', 'cancelled', undefined]) {
    const needs = results(value); needs[name] = {result: bad};
    assert.throws(() => verifyGate(envelope, needs, context));
  }
  for (const name of decidingGateJobs.filter(name => gateJobRequired(value, name))) {
    const needs = results(value); needs[name].result = 'skipped'; assert.throws(() => verifyGate(envelope, needs, context));
  }
  const unrelated = selectTargets(['README.md']);
  const unselected = {sourceRevision: head, selection: unrelated};
  assert.equal(verifyGate(unselected, results(unrelated), context).length, gateJobs.length);
  const skipped = decidingGateJobs.filter(name => !gateJobRequired(unrelated, name));
  assert(skipped.length > 0, 'The reviewed unrelated input must have legitimate omitted work');
  for (const name of skipped) {
    assert.equal(results(unrelated)[name].result, 'skipped');
    for (const result of ['success', 'failure', 'cancelled', undefined]) {
      const needs = results(unrelated); needs[name] = {result};
      assert.throws(() => verifyGate(unselected, needs, context));
    }
  }
  assert.throws(() => verifyGate(envelope, results(value), {...context, sourceRevision: old}));
});
test('workflow selects focused job only for this profile and retains mandatory gates', () => {
  const workflow: Workflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
  const job = workflow.jobs['focused-tests'];
  assert.deepEqual(job.needs, ['select-targets']);
  assert.match(job.if, /profile == 'focused-tests'/u);
  assert(job.steps.some(step => step.run?.endsWith('node scripts/ci-focused-tests.mjs\n') &&
    step.env.CI_PLAN_PATH === '${{ runner.temp }}/actql-ci-plan.json'));
  assert.deepEqual(workflow.jobs.check.needs, gateJobs);
  assert(workflow.jobs.lint.steps.some(step => step.run === 'node --test scripts/ci-focused-tests.test.mjs'));
});
test('focused runner prepares typed tooling and MoonBit while preserving upstream artifact preflight', () => {
  const {jobs}: Workflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
  const focused = jobs['focused-tests'].steps;
  assert(!focused.some(step => step.uses === './.github/actions/setup-toolchain'));
  assert(!focused.some(step => /duckdb\/node/u.test(step.run ?? '')));
  const prepare = focused.findIndex(step => step.run === 'npm ci');
  const consumer = focused.findIndex(step => step.run?.includes('node scripts/ci-focused-tests.mjs'));
  assert(prepare >= 0 && prepare < consumer);
  assert.equal(focused[prepare].if, undefined);
  assert.equal(focused[prepare]['continue-on-error'], undefined);
  assert(focused.some(step => step.run?.includes('node scripts/setup-moonbit.mjs')));
  const artifact = 'node --test proofs/relation-pipeline/ci-artifacts.test.mjs';
  assert.equal(jobs.preflight.steps.filter(step => step.run === artifact).length, 1);
  assert(jobs['pipeline-validation'].steps.some(step => step.run?.includes('if [[ "$test" != proofs/relation-pipeline/ci-artifacts.test.mjs ]]')));
});

test('full success checkpoint accepts focused-only job skipped but requires every full family', async () => {
  const fullJobs = fullCheckpointJobs(gateJobs.filter(name => name !== 'focused-tests'));
  assert(!fullJobs.includes('focused-tests'));
  for (const name of ['core (js)', 'core (wasm)', ...nativeCoreCiPartitions.map(partition => `core (native ${partition})`), 'host', 'client', 'native',
    'session-evidence', 'session-controls', 'pipeline-evidence', 'native-macos', 'workers', 'duckdb-node']) assert(fullJobs.includes(name));
  const run = {id: 101, run_attempt: 1, workflow_id: 7, path: '.github/workflows/ci.yml',
    event: 'push', head_branch: 'main', repository: {id: 12, full_name: 'actql/actql'},
    head_repository: {id: 12}, head_sha: old, status: 'completed', conclusion: 'success'};
  const jobs = [...fullJobs.map(name => ({name, run_id: 101, run_attempt: 1, head_sha: old,
    status: 'completed', conclusion: 'success'})), {name: 'focused-tests', run_id: 101,
    run_attempt: 1, head_sha: old, status: 'completed', conclusion: 'skipped'}];
  const options: Parameters<typeof resolveMainBaseline>[0] = {testedSha: head, repository: 'actql/actql', repositoryId: 12, requiredJobs: fullJobs,
    git: args => args[0] === 'replace' ? '' : args[0] === 'rev-list' ? `${head}\n${old}\n`
      : args[1] === 'HEAD' ? head : args[1] === '--is-shallow-repository' ? 'false'
        : args[1] === '--git-path' ? '/tmp/actql-focused-no-grafts' : fresh,
    request: async path => path === '/actions/workflows/ci.yml'
      ? {id: 7, path: '.github/workflows/ci.yml', state: 'active'}
      : path.includes('/runs?') ? {workflow_runs: [run]}
        : path.includes('/jobs?') ? {total_count: jobs.length, jobs} : run};
  const checkpoint = await resolveMainBaseline(options);
  assert.equal(checkpoint.baseSha, old);
  assert.deepEqual(checkpoint.policy.map(entry => entry.path), policyPaths);
  assert(policyPaths.includes('scripts/ci-focused-tests.mts'));
  const focused = selection([change()], {event: 'push', mainIntegration: false});
  assert.equal(validateSelection(focused).profile, 'full', 'normal main selection never reuses a prior run to narrow coverage');
  verifyGate({selection: focused, sourceRevision: head}, results(focused), {event: 'push', sourceRevision: head});
  // Scheduling may split a profile, but every selected partition remains a
  // mandatory member of a reusable full checkpoint.
  for (const name of [
    ...nativeCoreCiPartitions.map(partition => `core (native ${partition})`),
    'client-direct-model (22.22.0)', 'client-direct-model (24.21.0)',
  ]) {
    const job = jobs.find(job => job.name === name);
    job!.conclusion = 'skipped';
    assert.equal((await resolveMainBaseline(options)).baseSha, null, name);
    job!.conclusion = 'success';
  }
});

test('Draft reuses only the existing reviewed owning JS family and never earns a merge pass', () => {
  const value = validateSelection(selection([change()], {draft: true}));
  assert.equal(value.profile, 'draft-focused');
  assert.deepEqual(value.focusedTests, selection().focusedTests);
  assert.equal(selection([change()], {draft: false}).profile, 'focused-tests');
  assert.throws(() => verifyGate({sourceRevision: head, selection: value}, results(value),
    {sourceRevision: head, event: 'pull_request', draft: true}), /awaiting ready_for_review/u);
  assert.equal(selection([change(), change('src/connector_sdk/api.mbt')], {draft: true}).profile, 'draft');
  for (const bad of [{...value, event: 'workflow_dispatch'}, {...value, macos: true}, {...value, targets: ['js', 'wasm', 'native']},
    {...value, focusedTests: {...value.focusedTests, files: []}}]) assert.throws(() => validateSelection(bad));
});
