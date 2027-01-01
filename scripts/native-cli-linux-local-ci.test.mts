import './native-cli-ci-artifact.test.mjs';
import assert from 'node:assert/strict';
import {chmodSync, existsSync, mkdtempSync, mkdirSync, readFileSync, realpathSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {test} from 'node:test';
import {runInNewContext} from 'node:vm';
import {parse} from 'yaml';
import {gateJobs} from './ci-targets.mjs';
import {classifyJob} from './local-checks-policy.mjs';
import {nativeInstalledIngressSelection} from './test-native-cli-source-free-install.mjs';
import {nativeCliReleaseInstallSelection} from './release-native-install.mjs';

type WorkflowStep = {name: string; id: string; if: string; uses: string; run: string;
  with: Readonly<Record<string, string | number | boolean> & {path: string}>; env: NodeJS.ProcessEnv;
  'continue-on-error'?: boolean; 'timeout-minutes'?: number};
type WorkflowJob = {needs: string[]; if: string; steps: WorkflowStep[]; 'runs-on': string;
  'timeout-minutes': string | number; 'continue-on-error'?: boolean;
  permissions: Record<string, string>; outputs: Record<string, string>};
type Workflow = {jobs: Record<string, WorkflowJob> & {
  'native-cli-linux-local': WorkflowJob & {'timeout-minutes': string};
  'native-cli-linux-local-installed': WorkflowJob & {'timeout-minutes': number};
  'native-cli-linux-local-mock': WorkflowJob & {'timeout-minutes': number}};
  on: {workflow_dispatch: {inputs: Record<string, {type: string; default: boolean}>}; schedule: {cron: string}[]}};
type ManualSelection = {event?: string; inputs?: Record<string, boolean | string | undefined>;
  repository?: {visibility: string; private: boolean}; result?: string; profile?: string; cancelled?: boolean};

const workflow: Workflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
const job = workflow.jobs['native-cli-linux-local'];
const installedJob = workflow.jobs['native-cli-linux-local-installed'];
const mockJob = workflow.jobs['native-cli-linux-local-mock'];

test('normal Linux Local job is separate, mandatory and explicitly bounded', () => {
  assert(job);
  const timeout = job['timeout-minutes'].slice(3, -3);
  assert.equal(runInNewContext(timeout, {inputs: {}}, {timeout: 100}), 75);
  assert.equal(runInNewContext(timeout, {inputs: {native_shared_remote_linux: true}}, {timeout: 100}), 90);
  assert(gateJobs.includes('native-cli-linux-local'));
  assert.equal(classifyJob('native-cli-linux-local').heavy, true);
});

test('manual shared Remote qualification selects only the existing Linux producer', () => {
  const input = 'native_shared_remote_linux';
  const evaluate = (value: string, {event = 'workflow_dispatch', inputs = {[input]: true},
    repository = {visibility: 'public', private: false}, result = 'skipped',
    profile, cancelled = false}: ManualSelection = {}) => runInNewContext(
    value.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
      .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`),
    {github: {event_name: event, event: {repository}}, inputs,
      needs: {'select-targets': {result, outputs: {profile}}, 'native-cli-linux-local': {result: 'success'}},
      always: () => true, cancelled: () => cancelled, toJSON: JSON.stringify}, {timeout: 100});
  assert.equal(evaluate(job.if), true);
  assert.equal(evaluate(workflow.jobs['select-targets'].if), false);
  assert.equal(evaluate(workflow.jobs.check.if), false);
  for (const consumer of [installedJob, mockJob]) assert.equal(evaluate(consumer.if), false);
  for (const option of [
    {event: 'pull_request'}, {result: 'failure'}, {result: 'success', profile: 'full'},
    {cancelled: true}, {repository: {visibility: 'private', private: true}},
    {inputs: {[input]: true, performance_matrix: true}},
    {inputs: {[input]: true, packed_query_evidence_probe: true}},
  ]) assert.equal(evaluate(job.if, option), false);
  const ordinary = {event: 'pull_request', inputs: {}, result: 'success', profile: 'full'};
  assert.equal(evaluate(job.if, ordinary), true);
  assert.equal(evaluate(workflow.jobs.check.if, ordinary), true);
  for (const option of [{...ordinary, profile: 'draft'}, {...ordinary, result: 'failure'}])
    assert.equal(evaluate(job.if, option), false);

  const prep = job.steps.find(step => step.run?.includes('prepare-native-resident-http-component.py'))!;
  const produce = job.steps.find(step => step.run?.includes('produce-native-cli-linux-local.mjs'))!;
  const backendSelection = produce.env.NATIVE_CLI_COMPILER_BACKEND;
  const installed = workflow.jobs['native-cli-installed'].steps.find(step => step.run?.includes('ci-native-cli-installed.mjs'))!;
  assert(backendSelection);
  for (const [event, backend] of [['pull_request', 'moonc-object'], ['push', 'moonc-object'],
    ['schedule', 'c'], ['workflow_dispatch', 'moonc-object']]) {
    assert.equal(evaluate(backendSelection, {event, inputs: {}}), backend);
    assert.equal(evaluate(installed.env.NATIVE_CLI_COMPILER_BACKEND!, {event}), backend);
  }
  const diagnostic = {event: 'workflow_dispatch', inputs: {diagnostic_job: 'client-distribution'},
    result: 'success', profile: 'diagnostic'};
  assert.equal(evaluate(job.if, diagnostic), true);
  assert.equal(evaluate(workflow.jobs['native-cli-installed'].if, diagnostic), false);
  assert.equal(evaluate(backendSelection, diagnostic), 'moonc-object');
  assert.equal(evaluate(backendSelection), 'c');
  const pack = job.steps.find(step => step.id === 'local_cohort')!;
  const consumer = job.steps.find(step => step.run?.includes('test-native-cli-release-install.mjs'))!;
  assert.equal(evaluate(consumer.if), true);
  assert.equal(evaluate(consumer.if, ordinary), false);

  // Execute the actual shell argument selection with closed recording ports.
  const port = 'node() { printf "%s\\n" "$@"; }\n' +
    'git() { printf "commit\\n"; }\nrealpath() { printf "%s\\n" "$1"; }\n';
  const temp = '/tmp/with spaces';
  const install = spawnSync('bash', ['-eo', 'pipefail', '-c', port + consumer.run], {
    encoding: 'utf8', timeout: 5000, env: {...process.env, RUNNER_TEMP: temp},
  });
  assert.equal(install.status, 0, install.stderr);
  const invocations = install.stdout.trimEnd().split('\n');
  const selection = invocations.indexOf('scripts/test-native-cli-release-install.mjs');
  assert(selection >= 0);
  assert.deepEqual(nativeCliReleaseInstallSelection(invocations.slice(selection + 1)), {
    cliDirectory: temp + '/native-cli-linux-local/release',
    sdkDirectory: temp + '/native-cli-linux-local/node-release',
    sharedClients: true,
    verifiedRemoteHttp: true,
  });
  for (const selected of ['false', 'true']) {
    const backend = selected === 'true' ? 'c' : 'moonc-object';
    const env = {...process.env, RUNNER_TEMP: temp, SHARED_REMOTE_LINUX: selected, NATIVE_CLI_COMPILER_BACKEND: backend};
    const child = spawnSync('bash', ['-eo', 'pipefail', '-c', port + produce.run], {
      encoding: 'utf8', timeout: 5000, env,
    });
    assert.equal(child.status, 0, child.stderr);
    const args = child.stdout.trimEnd().split('\n');
    assert.equal(args[0], 'scripts/produce-native-cli-linux-local.mjs');
    assert.equal(args[args.indexOf('--compiler-backend') + 1], backend);
    const role = selected === 'true' ? 'remote' : 'model';
    const directory = temp + '/native-cli-linux-local/' + (role === 'model' ? 'model-http' : 'http');
    assert.deepEqual(args.filter(arg => arg.endsWith('-http-preparation')), [`--${role}-http-preparation`]);
    assert.deepEqual(args.slice(-2), [`--${role}-http-preparation`, directory + '/preparation.json']);

    const tools = [
      'uname() { printf "x86_64\\n"; }',
      'sudo() { :; }',
      'python3() { printf "%s\\n" "$@"; }',
    ].join('\n') + '\n';
    const preparation = spawnSync('bash', ['-eo', 'pipefail', '-c', port + tools + prep.run], {
      encoding: 'utf8', timeout: 5000, env,
    });
    assert.equal(preparation.status, 0, preparation.stderr);
    const preparationArgs = preparation.stdout.trimEnd().split('\n');
    assert.equal(preparationArgs[0], 'scripts/prepare-native-resident-http-component.py');
    assert.deepEqual(preparationArgs.slice(-2), ['--destination', directory]);
    assert.equal(preparationArgs.includes('--model-resolver'), role === 'model');
  }
});

test('installed Local acceptance consumes the successful producer independently of Mock acceptance', () => {
  assert(Number.isFinite(installedJob['timeout-minutes']) && installedJob['timeout-minutes'] > 0);
  assert(gateJobs.includes('native-cli-linux-local-installed'));
  assert.equal(classifyJob('native-cli-linux-local-installed').heavy, true);
  const consumer = installedJob.steps.find(step => step.run?.includes('node scripts/test-native-cli-source-free-install.mjs'))!;
  assert(consumer);
  const temp = '/tmp/with spaces';
  const selected = spawnSync('bash', ['-eo', 'pipefail', '-c',
    'node() { printf "%s\\n" "$@"; }\n' + consumer.run], {
    encoding: 'utf8', timeout: 5000, env: {...process.env, RUNNER_TEMP: temp},
  });
  assert.equal(selected.status, 0, selected.stderr);
  assert.deepEqual(selected.stdout.trimEnd().split('\n'), [
    'scripts/test-native-cli-source-free-install.mjs',
    temp + '/native-cli-linux-local/release', '--require-model-terminal', '--require-dependent-model',
  ]);
  const download = installedJob.steps.find(step => step.uses?.startsWith('actions/download-artifact@'))!;
  const condition = installedJob.if.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`);
  const enabled = Function('needs', 'github', 'inputs', 'toJSON', `return (${condition});`);
  for (const result of ['success', 'failure', 'cancelled', 'skipped', undefined]) {
    assert.equal(enabled({'select-targets': {outputs: {profile: 'full'}},
      'native-cli-linux-local': {result}}, {event: {repository: {visibility: 'public', private: false}}},
    {}, JSON.stringify), result === 'success');
  }
});

test('Mock workflows require a fresh runner and the successful exact producer cohort', () => {
  assert(Number.isFinite(mockJob['timeout-minutes']) && mockJob['timeout-minutes'] > 0);
  assert(gateJobs.includes('native-cli-linux-local-mock'));
  assert.equal(classifyJob('native-cli-linux-local-mock').heavy, true);
  const condition = mockJob.if.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`);
  const enabled = Function('needs', 'github', 'inputs', 'toJSON', `return (${condition});`);
  for (const result of ['success', 'failure', 'cancelled', 'skipped', undefined]) {
    assert.equal(enabled({'select-targets': {outputs: {profile: 'full'}},
      'native-cli-linux-local': {result}}, {event: {repository: {visibility: 'public', private: false}}},
    {}, JSON.stringify), result === 'success');
  }
  const setup = mockJob.steps.find(step => step.uses === './.github/actions/setup-toolchain')!;
  const download = mockJob.steps.find(step => step.uses?.startsWith('actions/download-artifact@'))!;
  const upload = job.steps.find(step => step.id === 'local_evidence')!;
  const authentication = mockJob.steps.find(step => step.run?.includes('inspect-native-approval-source'))!;
  const functional = mockJob.steps.find(step => step.id === 'functional_profile')!;
  assert(functional && functional['continue-on-error'] === undefined);
  assert(!/--measure|--diagnos/u.test(functional.run), 'Keep the ordinary maximum-only smoke check');
  const sharedFile = mockJob.steps.find(step => step.id === 'shared_file_mock')!;
  const mock = mockJob.steps.find(step => step.run?.includes('node scripts/test-native-approval-performance.mjs'))!;
  for (const argument of ['--normal "$RUNNER_TEMP/native-cli-linux-local/release"',
    '--binding "$RUNNER_TEMP/native-cli-linux-local/approval/source.json"',
    '--output "$RUNNER_TEMP/native-cli-linux-local/approval/assessment.json"', '--runner ubuntu-24.04'])
    {}
  const weeklyMockSchedule = '17 0 * * 1';
  for (const [event, schedule] of [['pull_request'], ['workflow_dispatch'],
    ...workflow.on.schedule.map(({cron}) => ['schedule', cron])]) {
    const selected = (step: WorkflowStep) => Function('github', 'return (' +
      step.if.replace(/^\$\{\{\s*|\s*\}\}$/gu, '') + ');')({event_name: event, event: {schedule}});
    assert.equal(selected(functional), schedule !== weeklyMockSchedule);
    assert.equal(selected(sharedFile), schedule !== weeklyMockSchedule);
    assert.equal(selected(mock), schedule === weeklyMockSchedule);
  }
  assert(!/--measure|performance-diagnostic/u.test(mock.run), 'The formal collector is not the diagnostic consumer');
  const diagnostics = mockJob.steps.filter(step => step.run?.includes('--diagnose-approval-syscalls'));
  const diagnostic = diagnostics[0];
  const diagnosticCondition = diagnostic.if.replace(/^\$\{\{\s*|\s*\}\}$/gu, '');
  const diagnose = Function('failure', 'steps', `return (${diagnosticCondition});`);
  const outcomes = ['success', 'failure', 'cancelled', 'skipped', undefined];
  for (const failed of [false, true]) for (const ordinary of outcomes) for (const formal of outcomes)
    assert.equal(diagnose(() => failed, {[functional.id]: {outcome: ordinary}, [mock.id]: {outcome: formal}}),
      failed && (ordinary === 'failure' || formal === 'failure'));
});

test('exact Local artifact preflight refuses other attempts sources and missing or multiple IDs', () => {
  for (const consumer of [installedJob, mockJob]) {
    const preflight = consumer.steps.find(step => step.env?.ARTIFACT_ID === '${{ needs.native-cli-linux-local.outputs.artifact-id }}')!;
    assert.deepEqual(preflight.env, {
      ARTIFACT_ID: '${{ needs.native-cli-linux-local.outputs.artifact-id }}',
      ARTIFACT_RUN_ID: '${{ needs.native-cli-linux-local.outputs.artifact-run-id }}',
      ARTIFACT_RUN_ATTEMPT: '${{ needs.native-cli-linux-local.outputs.artifact-run-attempt }}',
      ARTIFACT_SOURCE_SHA: '${{ needs.native-cli-linux-local.outputs.artifact-source-sha }}',
      EXPECTED_RUN_ID: '${{ github.run_id }}', EXPECTED_RUN_ATTEMPT: '${{ github.run_attempt }}',
      EXPECTED_SOURCE_SHA: '${{ github.sha }}',
    });
    const original = {ARTIFACT_ID: '101', ARTIFACT_RUN_ID: '42', ARTIFACT_RUN_ATTEMPT: '3',
      ARTIFACT_SOURCE_SHA: 'a'.repeat(40), EXPECTED_RUN_ID: '42', EXPECTED_RUN_ATTEMPT: '3',
      EXPECTED_SOURCE_SHA: 'a'.repeat(40)};
    const execute = (changed: NodeJS.ProcessEnv) => spawnSync('bash', ['-eo', 'pipefail', '-c', preflight.run],
      {encoding: 'utf8', timeout: 3000, env: {...process.env, ...original, ...changed}});
    assert.equal(execute({}).status, 0);
    for (const changed of [{ARTIFACT_ID: ''}, {ARTIFACT_ID: '0'}, {ARTIFACT_ID: '101,102'},
      {ARTIFACT_RUN_ID: '43'}, {ARTIFACT_RUN_ATTEMPT: '2'}, {ARTIFACT_SOURCE_SHA: 'b'.repeat(40)}]) {
      const result = execute(changed);
      assert.equal(result.error, undefined);assert.equal(result.signal, null);
      assert.notEqual(result.status, 0, JSON.stringify(changed));
    }
    const download = consumer.steps.findIndex(step => step.uses?.startsWith('actions/download-artifact@'));
    assert(consumer.steps.indexOf(preflight) < download);
  }
});

test('Native aggregate rejects a failed missing or skipped independent Local consumer', () => {
  const step = workflow.jobs.native.steps.find(step => step.run)!;
  const consumers = {INSTALLED_RESULT: 'native-cli-linux-local-installed', MOCK_RESULT: 'native-cli-linux-local-mock'};
  for (const [key, name] of Object.entries(consumers)) {
    for (const result of ['success', 'failure', 'cancelled', 'skipped', undefined]) {
      const inputs = {WORKLOADS_RESULT: 'success', HTTP_RESULT: 'success',
        INSTALLED_RESULT: 'success', MOCK_RESULT: 'success', [key]: result ?? ''};
      const checked = spawnSync('bash', ['-eo', 'pipefail', '-c', step.run],
        {encoding: 'utf8', timeout: 3000, env: {...process.env, ...inputs}});
      assert.equal(checked.error, undefined);assert.equal(checked.signal, null);
      assert.equal(checked.status === 0, result === 'success', String(result));
      assert.equal(checked.stderr.trim(), result === 'success' ? '' : `${name}: ${result ?? 'missing'}`);
    }
  }
});

test('required Native producer also executes all real allocator cases with original prepared inputs', () => {
  const selected = job.steps.find(step => step.name === 'Require actual bounded Crypto allocator conformance')!;
  assert(selected);
  const cohort = job.steps.findIndex(step => step.id === 'local_cohort');
  const retained = job.steps.find(step => step.uses?.startsWith('actions/upload-artifact@'))!;
  const cases = spawnSync('python3', ['-c', `
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location('allocator_cases', sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
assert module.MODES and len(set(module.MODES)) == len(module.MODES)
for mode in module.MODES:
    row = {'case': mode, 'passed': True, 'original_cleanup': True}
    if mode.startswith('callback-invalid-'):
        row.update(original_cleanup=False, failure_custody=True, physical_stop='process-exit-required')
    assert module.observed_case_passed(mode, 0, [row])
    assert not module.observed_case_passed(mode, 1, [row])
    assert not module.observed_case_passed(mode, 0, [])
    assert not module.observed_case_passed(mode, 0, [row, row])
    assert not module.observed_case_passed(mode, 0, [{**row, 'passed': False}])
    assert not module.observed_case_passed(mode, 0, [{**row, 'original_cleanup': not row['original_cleanup']}])
    if mode.startswith('callback-invalid-'):
        assert not module.observed_case_passed(mode, 0, [{**row, 'failure_custody': False}])
assert not module.observed_case_passed('unknown', 0, [{'case': 'unknown', 'passed': True, 'original_cleanup': True}])
print(json.dumps(list(module.MODES)))
`, fileURLToPath(new URL('./test-native-crypto-allocator.py', import.meta.url))],
  {encoding: 'utf8', timeout: 5000, env: {...process.env, PYTHONDONTWRITEBYTECODE: '1'}});
  assert.equal(cases.error, undefined); assert.equal(cases.status, 0, cases.stderr);
  for (const mode of ['bounded-search', 'split-merge-membership', 'partial', 'callback-current'])
    assert(JSON.parse(cases.stdout).includes(mode), mode);
});

test('CI pinned component downloader keeps bounded reset and gateway retries and original refusals', () => {
  const command = job.steps.find(step => step.name === 'Retain exact official component archives')!.run;
  const inline = command.match(/^python3 - <<'PY'\n([\s\S]+)\nPY\n?$/u);
  assert(inline, 'Exercise the actual workflow caller, not a duplicate downloader');
  const fixture = fileURLToPath(new URL('./fixtures/native-component-archive-retry.py', import.meta.url));
  const result = spawnSync('python3', [fixture], {input:inline[1], encoding:'utf8', timeout:20000});
  assert.equal(result.error, undefined);
  assert.equal(result.signal, null);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /^Pinned component archive controls: 15\/15$/mu);
});

test('mandatory Local installation retains ingress controls on its actual installed runtime',()=>{
  const installed=readFileSync(new URL('./test-native-cli-source-free-install.mjs',import.meta.url),'utf8');
  const transport=readFileSync(new URL('./test-native-client.mjs',import.meta.url),'utf8');
  const fixture=readFileSync(new URL('./test-native-local-cli.test.mjs',import.meta.url),'utf8');
  const selection=nativeInstalledIngressSelection();
  for(const file of ['test-native-local-cli.test.mjs','test-native-file-source-queries.test.mjs'])
    assert(selection.some(path=>path.endsWith('/'+file)),file);
  assert.match(installed, /admitInstalledLocalRuntime\(\{\s*root:\s*platformRoot,\s*metadata:\s*artifact\.localRuntime\b/u);
  for(const key of ['ACTQL_TEST_NATIVE_CLIENT_LAUNCHER','ACTQL_TEST_NATIVE_CLIENT_BINARY']) {
    assert(installed.includes(key),key);assert(fixture.includes(key),key);
  }
  for(const key of ['ACTQL_TEST_NATIVE_SQLITE_LIBRARY','ACTQL_TEST_NATIVE_CRYPTO_LIBRARY']) {
    assert(installed.includes(key),key);
    assert(!fixture.includes(key), 'public Project refusal must not fabricate legacy runtime bindings');
  }
  assert(!transport.includes("import('./test-native-local-cli.test.mjs')"));
  assert(!fixture.includes('prepareNativeRuntimeBundleLibraries'));
  const primaryCatch = installed.search(/\}\s*catch\s*\(error\)\s*\{\s*failure\s*=\s*error;\s*if\s*\(diagnoseFailure\b/u);
  assert(primaryCatch >= 0 && installed.search(/if\s*\(runIngress\)/u) > primaryCatch);
  assert.match(installed, /new AggregateError\(\[\s*failure,\s*error\s*\],\s*['"]Installed Local execution and ingress failed['"]\)/u);
});

const compilerStep = job.steps.find(step => step.name === 'Install selected Linux compiler')!;
const compilerCommands = readFileSync(new URL('./ci-install-linux-clang.sh', import.meta.url), 'utf8');

test('both Linux Native jobs reuse the same checked compiler input cache', () => {
  const action = (name: string) => (parse(readFileSync(new URL(`../.github/actions/${name}/action.yml`, import.meta.url),
    'utf8')) as {runs: {steps: WorkflowStep[]}}).runs.steps;
  const installAction = './.github/actions/install-linux-clang';
  assert.equal(compilerStep.uses, installAction);
  const python = action('prepare-python-native-test-http').find(step => step.uses === installAction);
  assert.equal(python?.with['reuse-installed'], 'true');
  assert.equal(python?.if, "inputs.platform == 'linux-x64-gnu'");
  const steps = action('install-linux-clang');
  const restore = steps.find(step => step.id === 'clang-cache')!;
  const install = steps.find(step => step.id === 'clang-install')!;
  const save = steps.find(step => step.uses?.startsWith('actions/cache/save@'))!;
  assert(steps.indexOf(restore) < steps.indexOf(install) && steps.indexOf(install) < steps.indexOf(save));
  assert.match(String(restore.with.key), /hashFiles\('scripts\/ci-linux-clang-19\.lock'\)/u);
  assert.equal(restore.with['restore-keys'], undefined);
  assert.match(install.run, /ci-install-linux-clang\.sh --archive-cache/u);
  assert.equal(save.with.path, restore.with.path);
  assert.match(save.if, /github\.ref == 'refs\/heads\/main'.*clang-install\.outcome == 'success'/u);
});

test('compiled Native cache uses the selected Linux producer compiler before building', () => {
  const directory = new URL('../.github/actions/native-dependency-cache/action.yml', import.meta.url);
  const cache = parse(readFileSync(directory, 'utf8')) as {
    inputs: Record<string, {default: string}>; runs: {steps: WorkflowStep[]};
  };
  const tool = cache.inputs['linux-clang'].default;
  const usesCache = (step: WorkflowStep) => step.uses === './.github/actions/native-dependency-cache';
  for (const step of job.steps.filter(usesCache)) assert.equal(step.with['linux-clang'], '/usr/bin/clang-19');
  const workloads = workflow.jobs['native-workloads'].steps.filter(usesCache);
  assert.equal(workloads.length, 2);
  for (const step of workloads) assert.equal(step.with['linux-clang'], undefined);
  const keys = cache.runs.steps.find(step => step.id === 'keys')!;
  assert.equal(keys.env.LINUX_CLANG, '${{ inputs.linux-clang }}');

  const root = mkdtempSync(join(tmpdir(), 'actql-native-cache-compiler-'));
  try {
    const bin = join(root, 'bin');
    mkdirSync(bin);
    for (const [name, body] of [
      ['uname', 'printf "Linux\n"'],
      ['python3', 'printf "%s\n" "$@"'],
      ['clang', 'exit 0'],
      ['selected-clang', 'exit 0'],
    ]) writeFileSync(join(bin, name), '#!/bin/sh\n' + body + '\n', {mode: 0o700});
    for (const [operation, selected, actual] of [
      ['restore', tool, 'clang'],
      ['restore', join(bin, 'selected-clang'), 'selected-clang'],
      ['save', join(bin, 'selected-clang'), 'selected-clang'],
    ]) {
      const output = join(root, operation + '-' + actual);
      const invocation = spawnSync('bash', ['-c', keys.run], {
        encoding: 'utf8', timeout: 10000,
        env: {...process.env, PATH: bin + ':/usr/bin:/bin', RUNNER_TEMP: root,
          GITHUB_OUTPUT: output, GITHUB_ENV: join(root, 'env'),
          OPS: operation, CURL_VARIANT: 'both', LINUX_CLANG: selected},
      });
      assert.equal(invocation.error, undefined);
      assert.equal(invocation.status, 0, invocation.stderr);
      assert.deepEqual(readFileSync(output, 'utf8').trim().split('\n'),
        ['-B', 'scripts/native_dependency_cache.py', '--clang', realpathSync(join(bin, actual)), '--target', 'linux-x64']);
    }
  } finally {rmSync(root, {recursive: true, force: true});}
});

// Exercise only the selected shell control flow. No APT, network, compiler or
// system repository is invoked; the absolute paths use private fixtures.
function compilerAcquisitionControl(failure: string, {closedDiagnostic = false, args = []}:
  {closedDiagnostic?: boolean; args?: readonly string[]} = {}) {
  const root = mkdtempSync(join(tmpdir(), 'actql-compiler-acquisition-'));
  try {
    const bin = join(root, 'bin'), mirror = join(root, 'apt-mirrors.txt');
    const sources = join(root, 'ubuntu.sources');
    const compiler = join(root, 'clang-19'), calls = join(root, 'calls');
    mkdirSync(bin);
    writeFileSync(mirror, 'http://azure.archive.ubuntu.com/ubuntu/\n');
    if (failure !== 'sources') writeFileSync(sources,
      'Types: deb\nURIs: mirror+file:/etc/apt/apt-mirrors.txt\nSuites: noble noble-updates noble-security\nComponents: main universe\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n');
    const sudo = join(bin, 'sudo');
    writeFileSync(sudo, `#!/bin/bash
set -euo pipefail
if [[ "$1" == tee ]]; then
  if [[ "$ACQUISITION_FAILURE" == mirror ]]; then exit 97; fi
  exec /usr/bin/tee "$2"
fi
[[ "$1" == apt-get ]] || exit 99
printf '%s\\n' "$*" >> "$ACQUISITION_CALLS"
if [[ "$*" == *' update '* && "$ACQUISITION_FAILURE" == update ]]; then exit 100; fi
if [[ "$*" == *' install '* ]]; then
  if [[ "$ACQUISITION_FAILURE" == install ]]; then exit 100; fi
  if [[ "$ACQUISITION_FAILURE" != missing ]]; then
    printf '#!/bin/sh\\nexit 0\\n' > "$ACQUISITION_COMPILER"
    chmod +x "$ACQUISITION_COMPILER"
  fi
fi
`);
    chmodSync(sudo, 0o755);
    const shell = compilerCommands.replaceAll('/etc/apt/apt-mirrors.txt', mirror)
      .replaceAll('/etc/apt/sources.list.d/ubuntu.sources', sources)
      .replaceAll('/usr/bin/clang-19', compiler);
    // Bound the fake-command probe without making shell startup a 3s CI target.
    const result = spawnSync('bash', ['-c', (closedDiagnostic ? 'exec 2>&-\n' : '') + shell, 'compiler-acquisition', ...args], {encoding: 'utf8', timeout: 10000,
      env: {...process.env, PATH: bin + ':/usr/bin:/bin', ACQUISITION_CALLS: calls,
        ACQUISITION_COMPILER: compiler, ACQUISITION_FAILURE: failure}});
    assert.equal(result.error, undefined);assert.equal(result.signal, null);
    return {status: result.status, stdout: result.stdout, stderr: result.stderr, mirror: readFileSync(mirror, 'utf8'), sources,
      calls: existsSync(calls) ? readFileSync(calls, 'utf8').trim().split('\n') : []};
  } finally {rmSync(root, {recursive: true, force: true});}
}

test('compiler acquisition selects the canonical Ubuntu mirror before update and exact clang install', () => {
  const result = compilerAcquisitionControl('none');
  assert.equal(result.status, 0);
  assert.equal(result.stderr, '');
  assert.equal(result.mirror, 'https://archive.ubuntu.com/ubuntu/\n');
  assert.deepEqual(result.calls, [
    `apt-get -o Acquire::Retries=2 -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30 -o Dir::Etc::sourcelist=${result.sources} -o Dir::Etc::sourceparts=- update --error-on=any`,
    `apt-get -o Acquire::Retries=2 -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30 -o Dir::Etc::sourcelist=${result.sources} -o Dir::Etc::sourceparts=- install --yes clang-19`,
  ]);
});

test('compiler acquisition fails closed on update, fetch and missing selected executable', () => {
  for (const [failure, code, calls, stage] of [
    ['sources', 1, 0, 'require-ubuntu-sources'],
    ['mirror', 97, 0, 'select-ubuntu-mirror'],
    ['update', 100, 1, 'update-ubuntu-index'],
    ['install', 100, 2, 'install-clang'],
    ['missing', 1, 2, 'verify-selected-clang'],
  ] as const) {
    const result = compilerAcquisitionControl(failure);
    assert.equal(result.status, code, failure);
    assert.equal(result.calls.length, calls, failure);
    assert.equal(result.stdout, '');
    assert.equal(result.stderr, `ActQL Linux compiler preparation failed: stage=${stage} status=${code}\n`);
  }
});

test('compiler acquisition diagnostic failure cannot replace the original command status', () => {
  const result = compilerAcquisitionControl('update', {closedDiagnostic: true});
  assert.equal(result.status, 100);
  assert.equal(result.calls.length, 1);
  assert.equal(result.stdout, '');
  assert.equal(result.stderr, '');
});

test('compiler acquisition rejects the retired Native Graph profile before apt', () => {
  for (const profile of ['--other', '--packed-query-native']) {
    const result = compilerAcquisitionControl('none', {args: [profile]});
    assert.equal(result.status, 1);
    assert.deepEqual(result.calls, []);
    assert.equal(result.stderr, 'ActQL Linux compiler preparation failed: stage=select-clang-profile status=1\n');
  }
});
