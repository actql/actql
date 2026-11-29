import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {runInNewContext} from 'node:vm';
import {deflateRawSync} from 'node:zlib';
import test from 'node:test';
import {parse} from 'yaml';
import {storedZip} from './fixtures/ci-artifact-zip.mjs';
import {pythonCancellationPhaseFiles, pythonOrderedAcceptanceFile, verifyPythonCancellationPhases} from './python-performance-artifact.mjs';
import {orderedPythonParityInvocation, readOrderedPythonParityCorpus, verifyArchivedOrderedPythonAcceptance}
  from './ordinary-python-ordered-parity.mjs';
import {readOrdinaryParityCases} from './ordinary-parity-cases.mjs';
import {readLockedClientTransport} from './prepare-packed-client-install-cache.mjs';
import {assessPythonReleaseMeasurements, assessPythonSqliteControls, freezePythonSqliteProfile} from './operation-performance.mjs';
import {pythonFreshSqliteOperations, readPythonSqliteControls} from './operation-performance-python-input.mjs';
import {admitPythonWheelProducers, authenticatePythonSharedUpload, selectPythonWheel, stagePythonRelease, verifyPythonReleasePair, pythonPublishWheelOrigins} from './python-release-candidate.mjs';

type Step = {
  uses?: string;
  name?: string;
  id?: string;
  run?: string;
  if?: string;
  env: Record<string, string>;
  with: Record<string, string | boolean> & {name: string; path: string;};
  'continue-on-error'?: boolean;
  'timeout-minutes'?: number;
};
type ScriptStep = Step & {run: string};
type Job = {
  steps: Step[];
  if: string;
  needs: string[];
  env: Record<string, string>;
  outputs: Record<string, string>;
  permissions?: Record<string, string>;
  strategy: {'fail-fast'?: boolean; matrix: {
    include: {target?: string; platform?: string; minutes?: number; runner?: string}[];
    target?: string[];
    node?: string[];
  }};
  'timeout-minutes'?: string | number;
};
type Workflow = {jobs: Record<string, Job>; permissions: Record<string, string>; concurrency: {group: string}};
type WorkflowInput = {required: boolean; type: string; options?: string[]; default?: string};
type WorkflowNeeds = Record<string, {result?: string; outputs?: Record<string, string>}>;
type ContextValue = Context | string | number | boolean | undefined;
type Context = {readonly [name: string]: ContextValue};
type ApiFixtures = Record<string, {
  id?: number; run_attempt?: number; status?: string; conclusion?: string; head_sha?: string;
  repository?: {full_name: string}; head_repository?: {full_name: string}; path?: string; event?: string;
  name?: string; workflow_run?: {id: number; head_sha: string}; expired?: boolean;
  size_in_bytes?: number; digest?: string; latest?: string; created_at?: string;
  run_id?: number; steps?: {name: string; status: string; conclusion: string; started_at: string; completed_at: string}[];
}>;

const pythonLatencyProfile = 'python-v0.0.3-public';

const expectedPythonLimits = (operation: string) => operation === 'first-init' ? {p95Ms: 5000, maxMs: 8000}
  : ['cold-existing', 'cold-new-run'].includes(operation) ? {p95Ms: 2000, maxMs: 4000}
    : ['warm-result', 'warm-status'].includes(operation) ? {p95Ms: 500, maxMs: 1000} : {p95Ms: 1000, maxMs: 2000};

// The existing measured sequence, checked at the shell and retained-wait boundaries.
const pythonMeasuredOrder = ['first-init', 'cold-existing', 'cold-new-run', 'warm-select', 'warm-result', 'warm-status',
  'warm-join', 'warm-union', 'warm-decimal-sum', 'warm-parameters', 'warm-unicode'];

const ordinarySeedCaseSha256 = (operation: string) => createHash('sha256').update(JSON.stringify({
  operation, text: 'SELECT 1 AS id', resultName: 'answer', options: {},
  expected: operation === 'warm-status' ? {status: 'succeeded'} : [{id: 1}],
})).digest('hex');

const workflow: Workflow & {on: {pull_request: {branches: string[]}}} = parse(readFileSync(new URL('../.github/workflows/release-candidate.yml', import.meta.url), 'utf8'));
const publicWorkflow: Workflow & {on: {workflow_dispatch: {inputs: Record<string, WorkflowInput>}}} = parse(readFileSync(new URL('../.github/workflows/release-public-check.yml', import.meta.url), 'utf8'));
const {jobs} = workflow;
const sourceRef = '${{ needs.source.outputs.sha }}';
const sourceVersionRef = '${{ needs.source.outputs.package-version }}';
const sourceNpmTagRef = '${{ needs.source.outputs.npm-tag }}';
const candidateRef = '${{ github.event.pull_request.head.sha || github.sha }}';
const isAction = (step: Step, name: string) => step.uses?.startsWith(`actions/${name}@`);
const action = (job: Job, name: string) => job.steps.find(step => isAction(step, name))!;
const calls = (job: Job, path: string) => job.steps.find(
  (step): step is ScriptStep => step.run?.includes(`scripts/${path}`) === true)!;
const render = (text: string, context: Context) => text.replace(/\$\{\{\s*(.*?)\s*\}\}/gu, (_, expression: string) => {
  if (expression === 'toJSON(needs)') return JSON.stringify(context.needs);
  const value = expression.split('||').map(path => path.trim().split('.')
    .reduce<ContextValue>((parent, key) => (parent as Context | undefined)?.[key], context)).find(value => Boolean(value));
  return value === undefined ? '' : String(value);
});
const hasScript = (step: Step | undefined): step is ScriptStep => typeof step?.run === 'string' && step.run.length > 0;
const scriptedStep = (step: Step | undefined): ScriptStep => {
  assert(hasScript(step), 'Required workflow command is missing');
  return step;
};
const run = (step: Pick<Step, 'run'> & Partial<Pick<Step, 'env'>>, context: Context, environment: NodeJS.ProcessEnv = {}, cwd?: string | URL) => spawnSync('bash', ['-e', '-o', 'pipefail', '-c', step.run!], {
  cwd, encoding: 'utf8', timeout: 10000, env: {...process.env, ...environment,
    ...Object.fromEntries(Object.entries(step.env ?? {}).map(([key, value]) => [key, render(value, context)]))},
});

test('candidate source fixes PR head and package version, with v0.0.3 formal dispatch requiring both wheel inputs', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-release-source-contract-'));
  t.after(() => rmSync(root, {recursive: true}));
  const checkout = join(root, 'checkout');
  mkdirSync(join(checkout, 'scripts'), {recursive: true});
  writeFileSync(join(checkout, 'scripts/release-version.mts'),
    readFileSync(new URL('./release-version.mts', import.meta.url)));
  function git(...args: string[]) {
    const result = spawnSync('git', args, {cwd: checkout, encoding: 'utf8', timeout: 10000});
    assert.equal(result.status, 0, result.stderr);
    return result.stdout.trim();
  }
  git('init', '--quiet');
  function freeze(packageVersion: string, wheelVersion: string, {nativeVersion = packageVersion,
    npmTag = packageVersion === '0.0.3' ? 'candidate-0.0.3' : 'latest', nativeTag = npmTag}:
    {nativeVersion?: string; npmTag?: string; nativeTag?: string} = {}) {
    const cohort = {version: 'actql-package-release-cohort/0.1', packageVersion,
      registry: 'https://registry.npmjs.org/', access: 'public', tag: npmTag,
      packages: ['client-wire', 'sdk', 'local-node', 'node']};
    const directory = join(checkout, 'release', packageVersion);
    mkdirSync(directory, {recursive: true});
    for (const [path, value] of [
      ['release/client-cohort.json', cohort],
      [`release/${packageVersion}/node-cohort.json`, cohort],
      [`release/${packageVersion}/native-cli-cohort.json`, {
        packageVersion: nativeVersion, registry: cohort.registry, access: cohort.access, tag: nativeTag}],
      ['package.json', {version: wheelVersion}],
    ] as const) writeFileSync(join(checkout, path), JSON.stringify(value));
    git('add', '--all');
    git('-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
      '-c', 'commit.gpgsign=false', 'commit', '--quiet', '--no-verify', '-m', 'test: freeze candidate source fixture');
    return git('rev-parse', 'HEAD');
  }
  const step = scriptedStep(jobs.source.steps.find(value => value.env?.CANDIDATE_SHA));
  assert.equal(step.env.CANDIDATE_SHA, candidateRef);
  assert.equal(jobs.source.outputs.sha, '${{ steps.source.outputs.sha }}');
  assert.equal(jobs.source.outputs['package-version'], '${{ steps.source.outputs.package-version }}');
  assert.equal(jobs.source.outputs['npm-tag'], '${{ steps.source.outputs.npm-tag }}');
  assert.equal(jobs.source.outputs.mode, '${{ steps.source.outputs.mode }}');
  assert.equal(workflow.concurrency.group, 'release-candidate-${{ github.event_name }}-${{ github.head_ref || github.ref }}');
  const prepare = scriptedStep(jobs.source.steps.find(value => value.name === 'Prepare the original producer verifier'));
  const admit = calls(jobs.source, 'python-release-candidate.mjs admit-wheel-producers');
  assert(jobs.source.steps.indexOf(prepare) > jobs.source.steps.indexOf(step));
  assert(jobs.source.steps.indexOf(admit) > jobs.source.steps.indexOf(prepare));
  assert.equal(prepare.if, admit.if);
  assert(prepare.run.includes('npm ci --ignore-scripts\nnpm run build:typescript'));
  assert.equal(prepare.env, undefined);
  assert(jobs.source.steps.indexOf(admit) < jobs.source.steps.indexOf(action(jobs.source, 'upload-artifact')));
  assert.equal(admit.if, "${{ steps.source.outputs.package-version == '0.0.3' && steps.source.outputs.mode == 'acceptance' }}");
  assert.equal(admit.env.SELECTED_SOURCE, '${{ steps.source.outputs.sha }}');
  assert.equal(admit.env.PYTHON_WHEEL_COHORT, '${{ inputs.python-wheel-cohort }}');
  assert(admit.run.includes("node scripts/python-release-candidate.mjs admit-wheel-producers \"$SELECTED_SOURCE\""));
  assert(action(jobs.source, 'upload-artifact').with.path.includes('/python-wheel-producers.json'));
  for (const name of ['node-native', 'native-production']) {
    assert.deepEqual(jobs[name].needs, ['source']);
    assert.equal(jobs[name].if, "${{ needs.source.outputs.mode == 'acceptance' }}");
  }
  for (const name of ['node-check', 'native-check', 'release-check']) {
    assert.equal(jobs[name].if,
      "${{ always() && needs.source.result != 'skipped' && (needs.source.result != 'success' || needs.source.outputs.mode != 'preparation') }}");
  }
  for (const name of ['node-packages', 'native-production', 'native-packages']) {
    assert.equal(jobs[name].env.SELECTED_NPM_TAG, sourceNpmTagRef);
  }
  assert.deepEqual(workflow.on.pull_request.branches, ['main']);
  assert.match(jobs.source.if, /startsWith\(github\.head_ref, 'release\/'\)/u);
  assert.match(jobs.source.if, /github\.event_name == 'workflow_dispatch'/u);
  const event = 'b'.repeat(40), output = join(root, 'outputs');
  const environment = {RUNNER_TEMP: root, GITHUB_OUTPUT: output, GITHUB_REPOSITORY: 'actql/actql',
    GITHUB_EVENT_NAME: 'pull_request', GITHUB_RUN_ID: '123', GITHUB_RUN_ATTEMPT: '2'};
  const source = freeze('0.0.2', '0.0.1');
  const result = run(step, {github: {event: {pull_request: {head: {sha: source}}}, sha: event}}, environment, checkout);
  assert.equal(result.error, undefined); assert.equal(result.status, 0, result.stderr);
  assert.equal(readFileSync(output, 'utf8'), `sha=${source}\npackage-version=0.0.2\nnpm-tag=latest\nmode=acceptance\n`);
  let original = readFileSync(join(root, 'release-source.json'));
  assert.equal(JSON.parse(original.toString('utf8')).sourceSha, source); assert.equal(JSON.parse(original.toString('utf8')).eventSha, event);
  assert.equal(JSON.parse(original.toString('utf8')).packageVersion, '0.0.2');
  assert.equal(JSON.parse(original.toString('utf8')).npmTag, 'latest');

  const dispatch = {...environment, GITHUB_EVENT_NAME: 'workflow_dispatch'};
  const refused = (github: Context, error?: RegExp, env = environment) => {
    writeFileSync(output, '');
    const result = run(step, {github}, env, checkout);
    assert.equal(result.error, undefined);
    assert.notEqual(result.status, 0);
    if (error) assert.match(result.stderr, error);
    assert.equal(readFileSync(output, 'utf8'), '');
    assert.deepEqual(readFileSync(join(root, 'release-source.json')), original);
  };
  refused({event: {pull_request: {head: {sha: 'invalid'}}}, sha: source}, /Missing exact candidate source/u);
  refused({event: {}, sha: event});
  const foreignNative = freeze('0.0.3', '0.0.3', {nativeVersion: '0.0.2'});
  refused({event: {}, sha: foreignNative}, /strictly deep-equal/u);
  const foreignWheel = freeze('0.0.3', '0.0.1');
  refused({event: {}, sha: foreignWheel}, /ordinary Python wheels at the selected release version/u);
  const foreignTag = freeze('0.0.3', '0.0.3', {nativeTag: 'candidate-other'});
  refused({event: {}, sha: foreignTag}, /strictly deep-equal/u);
  for (const npmTag of ['latest', 'release-0.0']) {
    const prematureTag = freeze('0.0.3', '0.0.3', {npmTag});
    refused({event: {}, sha: prematureTag}, /original protected npm staging tag/u);
  }
  const invalidTag = freeze('0.0.3', '0.0.3', {npmTag: 'candidate\nextra=value'});
  refused({event: {}, sha: invalidTag}, /literal release channel/u);
  const valid = freeze('0.0.3', '0.0.3');
  refused({event: {}, sha: valid}, /requires both same-source ordinary wheel artifacts/u, dispatch);
  const prepared = run(step, {github: {event: {pull_request: {head: {sha: valid}}}, sha: event}}, environment, checkout);
  assert.equal(prepared.status, 0, prepared.stderr);
  assert.equal(readFileSync(output, 'utf8'), `sha=${valid}\npackage-version=0.0.3\nnpm-tag=candidate-0.0.3\nmode=preparation\n`);
  original = readFileSync(join(root, 'release-source.json'));
  assert.equal(JSON.parse(original.toString('utf8')).mode, 'preparation');
  writeFileSync(output, '');
  const dispatched = run(step, {github: {event: {}, sha: valid}, inputs: {'python-wheel-cohort': JSON.stringify(wheelProducerSelection)}},
    dispatch, checkout);
  assert.equal(dispatched.status, 0, dispatched.stderr);
  assert.equal(readFileSync(output, 'utf8'), `sha=${valid}\npackage-version=0.0.3\nnpm-tag=candidate-0.0.3\nmode=acceptance\n`);
  const staged = JSON.parse(readFileSync(join(root, 'release-source.json'), 'utf8'));
  assert.equal(staged.packageVersion, '0.0.3');
  assert.equal(staged.npmTag, 'candidate-0.0.3');
});

const wheelProducerSelection = {runId: '410', attempt: '2',
  'linux-x64': {artifactId: '51', producerJob: 'python-wheels (linux-x64)'},
  'darwin-arm64': {artifactId: '52', producerJob: 'python-wheels (darwin-arm64)'}};

test('v0.0.3 source admission authenticates both signed fixed-ref producer jobs before builds', async () => {
  const source = 'b'.repeat(40), repository = 'actql/actql';
  const {runId, attempt} = wheelProducerSelection;
  async function admit({
    selected = wheelProducerSelection, event = 'workflow_dispatch', head = source, actualAttempt = Number(attempt),
    signed = true, darwinName = 'darwin-arm64', darwinConclusion = 'success', darwinExists = true,
  }: {selected?: unknown; event?: string; head?: string; actualAttempt?: number; signed?: boolean; darwinName?: string;
    darwinConclusion?: string; darwinExists?: boolean} = {}) {
    const paths = [];
    const platforms = ['linux-x64', 'darwin-arm64'] as const;
    const fetchMetadata: typeof fetch = async request => {
      const url = new URL(String(request));
      assert.equal(url.origin, 'https://api.github.com');
      const path = url.pathname.replace('/repos/' + repository + '/', '');
      paths.push(path);
      if (path === `actions/runs/${runId}`) return Response.json({id: runId, repository: {id: 7, full_name: repository},
        event, head_sha: head, path: '.github/workflows/ci.yml', status: 'completed', run_attempt: actualAttempt});
      if (path === `actions/runs/${runId}/attempts/${actualAttempt}/jobs`) return Response.json({total_count: 2,
        jobs: platforms.map((platform, index) => ({id: index + 10, name: wheelProducerSelection[platform].producerJob,
          status: 'completed', conclusion: index === 0 ? 'success' : darwinConclusion, run_id: runId,
          run_attempt: actualAttempt, head_sha: head}))});
      if (path === `git/commits/${source}`) return Response.json({sha: source, verification: {verified: signed}});
      const platform = platforms.find(platform => path === `actions/artifacts/${wheelProducerSelection[platform].artifactId}`);
      assert(platform, path);
      if (platform === 'darwin-arm64' && !darwinExists) return new Response(null, {status: 404});
      return Response.json({id: wheelProducerSelection[platform].artifactId, expired: false, digest: 'sha256:' + 'c'.repeat(64),
        name: `python-wheel-acceptance-${platform === 'darwin-arm64' ? darwinName : platform}-${runId}-${actualAttempt}`,
        workflow_run: {id: runId, head_sha: head, repository_id: 7, head_repository_id: 7}});
    };
    const admitted = await admitPythonWheelProducers(source, selected, repository, 'fixture-token', fetchMetadata);
    assert.equal(paths.length, 8);
    return admitted;
  }
  const accepted = await admit();
  assert.equal(accepted.sourceSha, source);
  assert.deepEqual(accepted.producers.map(producer => [producer.platform, producer.artifactId, producer.attempt,
    producer.producerJobId, 'sourceSignatureVerified' in producer ? producer.sourceSignatureVerified : undefined]),
  [['linux-x64', '51', 2, 10, true], ['darwin-arm64', '52', 2, 11, true]]);
  await assert.rejects(admit({event: 'pull_request'}), /fixed source ref/u);
  await assert.rejects(admit({head: 'a'.repeat(40)}), /strictly equal/u);
  await assert.rejects(admit({signed: false}), /verified signature/u);
  await assert.rejects(admit({actualAttempt: 3}), /Foreign ordinary wheel producer attempt/u);
  await assert.rejects(admit({darwinName: 'linux-x64'}), /Foreign ordinary wheel producer artifact name/u);
  await assert.rejects(admit({darwinConclusion: 'failure'}), /strictly equal/u);
  await assert.rejects(admit({darwinExists: false}), /Cannot read original package metadata: 404/u);
  await assert.rejects(admit({selected: {runId, attempt, 'linux-x64': wheelProducerSelection['linux-x64']}}),
    /Unexpected release input fields/u);
});

test('Node and Native producers retain only the selected original release tag', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-release-produced-tags-'));
  t.after(() => rmSync(root, {recursive: true}));
  const output = join(root, 'outputs');
  const environment = {RUNNER_TEMP: root, SELECTED_VERSION: '0.0.3', SELECTED_NPM_TAG: 'candidate-0.0.3', GITHUB_OUTPUT: output};
  const checks = [
    [calls(jobs['node-packages'], 'package-release.mjs prepare'), 'node-release-rc'],
    [scriptedStep(jobs['native-packages'].steps.find(step => step.id === 'manifest')), 'native-joint/release'],
  ] as const;
  for (const [step, directory] of checks) {
    const marker = step.run.indexOf('node --input-type=module');
    assert(marker >= 0);
    const shell = {run: step.run.slice(marker)};
    const release = join(root, directory, 'release.json');
    mkdirSync(join(root, directory), {recursive: true});
    const outcome = (tag: string) => {
      writeFileSync(output, '');
      writeFileSync(release, JSON.stringify({cohort: {packageVersion: '0.0.3', tag}}));
      return run(shell, {}, environment, root);
    };
    const refused = outcome('candidate-foreign');
    assert.notEqual(refused.status, 0);
    assert.match(refused.stderr, /Foreign (Node|Native) release tag/u);
    assert.equal(readFileSync(output, 'utf8'), '');
    const accepted = outcome(environment.SELECTED_NPM_TAG);
    assert.equal(accepted.status, 0, accepted.stderr);
    assert.match(readFileSync(output, 'utf8'), /package-version=0\.0\.3/u);
  }
});

test('every builder and consumer checks out exact H with read-only credentials', () => {
  assert.equal(workflow.permissions.contents, 'read'); assert.equal(workflow.permissions.actions, 'read');
  const ownerReplay = 'scripts/collect-python-sqlite-owner-replay.py';
  const sqliteDiagnostics = new Map([['sqlite-owner-replay', ownerReplay], ['sqlite-status-owner-replay', ownerReplay],
    ['sqlite-result-owner-replay', ownerReplay], ['sqlite-status-policy', 'scripts/collect-python-result-policy.py'],
    ['sqlite-result-policy', 'scripts/collect-python-result-policy.py']]);
  const optionalSteps = [];
  for (const [name, job] of Object.entries(jobs)) {
    for (const permission of Object.values(job.permissions ?? {})) assert.notEqual(permission, 'write', name);
    for (const step of job.steps ?? []) {
      const expected = step.id && sqliteDiagnostics.get(step.id);
      if (name === 'python-ordinary' && step.id && expected) {
        assert.equal(step['continue-on-error'], true, step.id);
        assert(step.run?.includes(expected), step.id);
        optionalSteps.push(step.id);
      } else {
        assert.equal(step['continue-on-error'], undefined, name);
      }
      if (isAction(step, 'checkout')) {
        assert.equal(step.with.ref, name === 'source' ? candidateRef : sourceRef, name);
        assert.equal(step.with['persist-credentials'], false, name);
      }
      assert(!/\b(?:npm publish|npm dist-tag|git push|gh release create)\b/u.test(step.run ?? ''), name);
    }
  }
  assert.deepEqual(optionalSteps, [...sqliteDiagnostics.keys()]);
});

test('both Node native originals feed one four-package RC and all four compiler-free consumers', () => {
  const native = jobs['node-native'], producer = jobs['node-packages'], consumer = jobs['node-readme'];
  assert.deepEqual(new Set(native.strategy.matrix.include.map(row => row.target)), new Set(['linux-x64', 'darwin-arm64']));
  const context = {github: {run_id: '123', run_attempt: '2'}, needs: {source: {outputs: {sha: 'a'.repeat(40)}}}};
  const upload = action(native, 'upload-artifact');
  const expected = native.strategy.matrix.include.map(matrix => render(upload.with.name, {...context, matrix})).sort();
  const downloads = producer.steps.filter(step => isAction(step, 'download-artifact'));
  assert.deepEqual(downloads.map(step => render(step.with.name, context)).sort(), expected);
  for (const step of downloads) assert.equal(step.with['run-id'], undefined, 'No cross-run supplier selection');
  assert(calls(producer, 'packed-client-packages.mjs'));
  assert(calls(producer, 'package-release.mjs').run.includes('prepare'));
  const install = calls(producer, 'test-package-release-install.mjs'); assert(install);
  assert(producer.steps.indexOf(install) > producer.steps.indexOf(calls(producer, 'packed-client-packages.mjs')));
  assert.equal(producer.env.SELECTED_VERSION, sourceVersionRef);
  const publicPaths = action(producer, 'upload-artifact').with.path.split('\n')
    .filter(path => path.endsWith(`-${sourceVersionRef}.tgz`));
  assert.deepEqual(new Set(publicPaths.map(path => path.split('/').at(-1))),
    new Set(['client-wire', 'sdk', 'local-node', 'node'].map(role => `actql-${role}-${sourceVersionRef}.tgz`)));
  assert.equal(action(consumer, 'download-artifact').with['artifact-ids'], '${{ needs.node-packages.outputs.artifact-id }}');
  assert.deepEqual(new Set(consumer.strategy.matrix.target), new Set(['linux-x64', 'darwin-arm64']));
  assert.deepEqual(new Set(consumer.strategy.matrix.node), new Set(['22.22.0', '24']));
  assert.equal(consumer.strategy['fail-fast'], false);
  const readme = calls(consumer, 'test-package-release-readme.mjs');
  const prepare = consumer.steps.find(step => step.run === 'npm ci');
  assert(readme && prepare && consumer.steps.indexOf(prepare) < consumer.steps.indexOf(readme),
    'The clean README consumer must emit its TypeScript entry before running it');
  assert(!consumer.steps.some(step => step.uses === './.github/actions/setup-toolchain'));
  assert(!consumer.steps.some(step => /\bmoon\b|scripts\/(?:build-runtime-packages|packed-client-packages|produce-native)/u.test(step.run ?? '')));
  assert.equal(action(consumer, 'upload-artifact').if, 'always()');
});

test('Node README verifies the selected source, version and bytes before the existing consumer starts', t => {
  const job = jobs['node-readme'];
  const bind = job.steps.find(step => step.name === 'Bind the consumer to the original release manifest');
  assert(bind && job.steps.indexOf(bind) < job.steps.indexOf(calls(job, 'test-package-release-readme.mjs')));
  assert.equal(bind.env.PACKAGE_VERSION, '${{ needs.source.outputs.package-version }}');
  const readme = calls(job, 'test-package-release-readme.mjs');
  assert.equal(readme.env.ACTQL_EXPECTED_RC_NODE_VERSION, sourceVersionRef);
  assert.deepEqual(readme.run.trim().split('\n'), [
    ': "${ACTQL_EXPECTED_RC_NODE_VERSION:?Missing authenticated RC Node version}"',
    'export ACTQL_TEST_NPM_CACHE="$RUNNER_TEMP/node-readme-transport-cache"',
    'node scripts/prepare-packed-client-install-cache.mjs "$ACTQL_TEST_NPM_CACHE"',
    'node scripts/test-package-release-readme.mjs "$RUNNER_TEMP/node-release-input/node-release-rc" "$RUNNER_TEMP/node-readme-receipt.json"',
  ]);
  const root = mkdtempSync(join(tmpdir(), 'actql-readme-release-binding-'));
  t.after(() => rmSync(root, {recursive: true}));
  const original = join(root, 'node-release-input/node-release-rc');
  mkdirSync(original, {recursive: true});
  const releasePath = join(original, 'release.json');
  const sha = 'a'.repeat(40), version = '0.0.3';
  const bytes = JSON.stringify({sourceSha: sha, cohort: {packageVersion: version}});
  const digest = createHash('sha256').update(bytes).digest('hex');
  const verify = (sourceSha: string, packageVersion: string, manifestSha256: string) => run(bind, {needs: {
    source: {outputs: {sha: sourceSha, 'package-version': packageVersion}},
    'node-packages': {outputs: {'manifest-sha256': manifestSha256}},
  }}, {RUNNER_TEMP: root});
  writeFileSync(releasePath, bytes);
  assert.equal(verify(sha, version, digest).status, 0);
  assert.equal(verify(sha, '0.0.2', digest).status, 1);
  assert.equal(verify(sha, '', digest).status, 1);
  assert.equal(verify('b'.repeat(40), version, digest).status, 1);
  writeFileSync(releasePath, bytes + '\n');
  assert.equal(verify(sha, version, digest).status, 1);
  const historical = JSON.stringify({sourceSha: sha, cohort: {packageVersion: '0.0.2'}});
  writeFileSync(releasePath, historical);
  assert.equal(verify(sha, '0.0.2', createHash('sha256').update(historical).digest('hex')).status, 0);
});

test('Native keeps both same-source inputs in one joint RC and measures only that Linux distribution', () => {
  const production = jobs['native-production'], packages = jobs['native-packages'], installed = jobs['native-installed'];
  assert.deepEqual(new Set(installed.needs), new Set(['source', 'native-packages', 'node-packages']));
  assert.deepEqual(new Set(production.strategy.matrix.include.map(row => row.platform)), new Set(['linux-x64-gnu', 'darwin-arm64']));
  assert.equal(production.env.SELECTED_SOURCE, sourceRef);
  const upload = action(production, 'upload-artifact');
  const context = {github: {run_id: '123', run_attempt: '2'}, needs: {source: {outputs: {sha: 'a'.repeat(40)}}}};
  const expected = production.strategy.matrix.include.map(matrix => render(upload.with.name, {...context, matrix})).sort();
  assert.deepEqual(packages.steps.filter(step => isAction(step, 'download-artifact'))
    .map(step => render(step.with.name, context)).sort(), expected);
  const prepare = calls(packages, 'native-cli-release.mjs');
  assert(prepare.run.includes('prepare-local'));
  assert(prepare.run.includes('release/$SELECTED_VERSION/native-cli-cohort.json'));
  for (const job of [production, packages, installed]) assert.equal(job.env.SELECTED_VERSION, sourceVersionRef);
  for (const platform of ['linux', 'darwin']) assert(prepare.run.includes(`native-joint/${platform}/native-originals/production/artifact`));
  assert.equal(action(installed, 'download-artifact').with['artifact-ids'], '${{ needs.native-packages.outputs.artifact-id }}');
  assert.deepEqual(new Set(installed.strategy.matrix.include.map(row => row.platform)), new Set(['linux-x64-gnu', 'darwin-arm64']));
  const formal = calls(installed, 'test-native-approval-performance.mjs'); assert(formal);
  assert.equal(formal.if, "matrix.platform == 'linux-x64-gnu'");
  assert.equal(formal['timeout-minutes'], 30);
  assert(formal.run.includes('--normal "$RUNNER_TEMP/native-installed/release"'));
  assert(!/--diagnostic|--binding/u.test(formal.run));
  assert(formal.run.includes('env -u TMPDIR -u TMP -u TEMP'));
  assert(calls(installed, 'test-native-cli-source-free-install.mjs'));
  assert(calls(installed, 'test-native-cli-mock-install.mjs').run.includes('--measure-approval-resources'));
  const mac = "matrix.platform == 'darwin-arm64'";
  const companion = installed.steps.find(step => isAction(step, 'download-artifact') &&
    step.with['artifact-ids'] === '${{ needs.node-packages.outputs.artifact-id }}');
  assert(companion, 'Mac sequences consume the existing exact Node artifact');
  assert.equal(companion.if, mac);
  assert.equal(companion.with['run-id'], undefined, 'No cross-run companion substitution');
  assert.equal(companion.with.path, '${{ runner.temp }}/native-installed/node-release-input');
  assert.equal(companion.with['merge-multiple'], true);
  const node24 = installed.steps.find(step => isAction(step, 'setup-node'));
  assert.equal(node24?.if, mac);
  assert.equal(node24.with['node-version'], '24');
  const functional = calls(installed, 'test-native-cli-mock-install.mjs');
  assert(installed.steps.indexOf(node24) > installed.steps.indexOf(calls(installed, 'test-native-cli-source-free-install.mjs')));
  assert(installed.steps.indexOf(node24) < installed.steps.indexOf(functional));
  assert.equal(functional['timeout-minutes'], 30);
  assert.equal(installed['timeout-minutes'], '${{ matrix.minutes }}');
  assert.equal(installed.strategy.matrix.include.find(row => row.platform === 'linux-x64-gnu')?.minutes, 60);
  assert.equal(installed.strategy.matrix.include.find(row => row.platform === 'darwin-arm64')?.minutes, 65);
  const evidence = action(installed, 'upload-artifact'); assert.equal(evidence.if, 'always()');
  assert(evidence.with.path.includes('/tmp/actql-native-mock-install-*/commands.json'));
  assert(evidence.with.path.includes('native-installed/release/*.json'));
});

test('both Native RC producers consume the verified Model role from the selected source', t => {
  const job = jobs['native-production'];
  const preparation = calls(job, 'prepare-native-resident-http-component.py');
  const retention = scriptedStep(job.steps.find(step => step.run?.includes('model-http/component/build.json')));
  const shell = [
    'sudo() { :; }',
    'realpath() { printf "%s\\n" "$1"; }',
    'test() { if [ "$*" = "-x /usr/bin/clang-19" ]; then return 0; fi; builtin test "$@"; }',
    'python3() { if [ "$1" = -c ]; then printf "/tools/%s\\n" "$3"; else printf "%s\\n" "$@"; fi; }',
    'node() { if [ "$1" = -p ]; then printf "linux/x64\\n"; else printf "%s\\n" "$@"; fi; }',
  ].join('\n');
  const scripted = (step: ScriptStep, env: NodeJS.ProcessEnv) => spawnSync('bash', ['-eo', 'pipefail', '-c', shell + '\n' + step.run], {
    encoding: 'utf8', timeout: 5000, env: {...process.env, ...env},
  });
  const root = mkdtempSync(join(tmpdir(), 'actql-release-model-role-'));
  t.after(() => rmSync(root, {recursive: true}));
  const source = 'a'.repeat(40);
  assert.equal(preparation.if, undefined);
  assert.equal(preparation['continue-on-error'], undefined);
  for (const [platform, target, script] of [
    ['linux-x64-gnu', 'linux-x64', 'produce-native-cli-linux-local.mjs'],
    ['darwin-arm64', 'darwin-arm64', 'produce-native-cli-darwin-local.mjs'],
  ]) {
    const producer = calls(job, script);
    assert(job.steps.indexOf(preparation) < job.steps.indexOf(producer));
    assert(job.steps.indexOf(producer) < job.steps.indexOf(retention));
    const directory = join(root, 'native-release-' + platform);
    mkdirSync(directory);
    const env = {SELECTED_SOURCE: source, SELECTED_VERSION: '0.0.3', SELECTED_PLATFORM: platform, RUNNER_TEMP: root,
      SELECTED_DARWIN_CLANG: '/clt/clang', SELECTED_DARWIN_SDK: '/clt/MacOSX.sdk'};
    const prepared = scripted(preparation, env);
    assert.equal(prepared.status, 0, prepared.stderr);
    const args = prepared.stdout.trimEnd().split('\n');
    assert.deepEqual(args.slice(0, 5),
      ['scripts/prepare-native-resident-http-component.py', '--source', source, '--target', target]);
    assert.equal(args.includes('--model-resolver'), true);
    assert.equal(args[args.indexOf('--destination') + 1], join(directory, 'model-http'));
    const produced = scripted(producer, env);
    assert.equal(produced.status, 0, produced.stderr);
    const produceArgs = produced.stdout.trimEnd().split('\n');
    assert.equal(produceArgs[produceArgs.indexOf('--source') + 1], source);
    assert.equal(produceArgs[produceArgs.indexOf('--package-version') + 1], '0.0.3');
    assert.equal(produceArgs[produceArgs.indexOf('--model-http-preparation') + 1],
      join(directory, 'model-http/preparation.json'));
    assert.equal(produceArgs.includes('--remote-http-preparation'), false);
  }
  const refused = scripted(preparation, {SELECTED_SOURCE: source, SELECTED_PLATFORM: 'foreign', RUNNER_TEMP: root});
  assert.equal(refused.status, 1);
  assert.equal(refused.stdout, '');
});

test('Mac project companion uses the original artifact and refuses foreign manifest bindings', t => {
  const installed = jobs['native-installed'], mac = "matrix.platform == 'darwin-arm64'";
  const id = installed.steps.find(step => step.env?.ARTIFACT_ID === '${{ needs.node-packages.outputs.artifact-id }}');
  const binding = installed.steps.find(step => step.env?.MANIFEST_SHA256 === '${{ needs.node-packages.outputs.manifest-sha256 }}');
  assert(id, 'Require the existing Node artifact ID before download');
  assert(binding, 'Bind the original Node manifest before the installed sequence consumer');
  assert.equal(id.if, mac); assert.equal(binding.if, mac);
  assert.equal(binding.env.CANDIDATE_SHA, sourceRef);
  const download = installed.steps.find(step => isAction(step, 'download-artifact') &&
    step.with['artifact-ids'] === '${{ needs.node-packages.outputs.artifact-id }}');
  assert(download, 'Missing original Node companion download');
  assert(installed.steps.indexOf(id) < installed.steps.indexOf(download));
  assert(installed.steps.indexOf(download) < installed.steps.indexOf(binding));
  assert(installed.steps.indexOf(binding) < installed.steps.indexOf(calls(installed, 'test-native-cli-mock-install.mjs')));
  const originalInputs = action(jobs['node-packages'], 'upload-artifact').with.path;
  assert(originalInputs.includes('/node-release-rc/development/packed-client-packages.json'));
  for (const role of ['client-wire', 'sdk', 'local-node', 'node']) {
    assert(originalInputs.includes(`/node-release-rc/actql-${role}-${sourceVersionRef}.tgz`));
    assert(originalInputs.includes(`/node-release-rc/development/actql-${role}-0.0.0-development.tgz`));
  }
  const root = mkdtempSync(join(tmpdir(), 'actql-rc-project-binding-'));
  t.after(() => rmSync(root, {recursive: true}));
  const directory = join(root, 'native-installed/node-release-input/node-release-rc');
  mkdirSync(directory, {recursive: true});
  const sha = 'a'.repeat(40);
  const context = (artifact: string, digest: string) => ({needs: {source: {outputs: {sha}},
    'node-packages': {outputs: {'artifact-id': artifact, 'manifest-sha256': digest}}}});
  for (const artifact of ['123', '', 'latest', '1;exit 0']) {
    const result = run(id, context(artifact, ''), {RUNNER_TEMP: root});
    assert.equal(result.error, undefined);
    assert.equal(result.status === 0, artifact === '123', artifact);
  }
  for (const variant of ['same', 'wrong-digest', 'wrong-source', 'missing-source', 'missing-file']) {
    const manifest = join(directory, 'release.json');
    const bytes = Buffer.from(JSON.stringify(variant === 'missing-source' ? {} :
      {sourceSha: variant === 'wrong-source' ? 'b'.repeat(40) : sha}));
    writeFileSync(manifest, bytes);
    const digest = variant === 'wrong-digest' ? 'c'.repeat(64)
      : createHash('sha256').update(bytes).digest('hex');
    if (variant === 'missing-file') rmSync(manifest);
    const result = run(binding, context('123', digest), {RUNNER_TEMP: root});
    assert.equal(result.error, undefined);
    assert.equal(result.status === 0, variant === 'same', result.stderr);
  }
});

test('the actual always-gate recipes reject failure, cancellation, skip and missing dependencies', () => {
  const gates: [string, Job][] = ['node-check', 'native-check', 'release-check'].map(name => [name, jobs[name]]);
  gates.push(['pubcheck', publicWorkflow.jobs.pubcheck]);
  for (const [name, job] of gates) {
    assert.match(job.if, /always\(\)/u);
    const step = scriptedStep(job.steps.find(value => value.run));
    const needs: WorkflowNeeds = Object.fromEntries(job.needs.map(dependency => [dependency, {result: 'success'}]));
    if (name === 'release-check') for (const dependency of ['source', 'node-packages', 'native-packages']) {
      needs[dependency].outputs = {'package-version': '0.0.3'};
    }
    if (name === 'pubcheck') needs.candidate.outputs = {version: '0.0.3'};
    assert.equal(run(step, {needs}).status, 0, name);
    for (const dependency of job.needs) for (const status of ['failure', 'cancelled', 'skipped', undefined]) {
      needs[dependency].result = status;
      assert.notEqual(run(step, {needs}).status, 0, `${name}:${dependency}:${status}`);
      needs[dependency].result = 'success';
    }
  }
  const reachable = new Set();
  function visit(name: string) {if (reachable.has(name)) return; reachable.add(name); for (const need of jobs[name].needs ?? []) visit(need);}
  visit('release-check');
  for (const name of ['source', 'node-native', 'node-packages', 'node-readme', 'native-production', 'native-packages', 'native-installed']) {
    assert(reachable.has(name), name);
  }
});

test('v0.0.3 acceptance always requires successful ordinary Python qualification', () => {
  const job = jobs['release-check'], gate = job.steps[0];
  const needs: WorkflowNeeds = Object.fromEntries(job.needs.map(dependency => [dependency, {result: 'success'}]));
  for (const dependency of ['source', 'node-packages', 'native-packages']) {
    needs[dependency].outputs = {'package-version': '0.0.3'};
  }
  for (const result of ['skipped', 'cancelled', 'failure', undefined]) {
    needs['python-ordinary'].result = result;
    assert.notEqual(run(gate, {needs}).status, 0);
  }
  needs['python-ordinary'].result = 'success';
  assert.equal(run(gate, {needs}).status, 0);
  for (const dependency of ['node-packages', 'native-packages']) {
    for (const version of ['0.0.2', '', '0.0.03']) {
      needs[dependency].outputs!['package-version'] = version;
      const refused = run(gate, {needs});
      assert.notEqual(refused.status, 0);
      assert.match(refused.stderr, /Selected RC version and produced package versions must agree/u);
    }
    needs[dependency].outputs!['package-version'] = '0.0.3';
  }
  needs['python-ordinary'].result = 'skipped';
  needs['node-packages'].outputs!['package-version'] = '0.0.2';
  needs['native-packages'].outputs!['package-version'] = '0.0.2';
  assert.notEqual(run(gate, {needs}).status, 0, 'Producer output cannot downgrade the selected version');
  needs.source.outputs!['package-version'] = '0.0.2';
  assert.equal(run(gate, {needs}).status, 0);
  assert.notEqual(run(gate, {needs, inputs: {'python-wheel-cohort': '{}'}}).status, 0);
});

test('Python RC uses the exact same run on two ordinary platforms, after binding three released packages', () => {
  const job = jobs['python-ordinary'];
  assert.deepEqual(job.needs, ['source', 'node-packages', 'native-packages']);
  assert.deepEqual(job.strategy.matrix.include, [
    {platform: 'linux-x64', runner: 'ubuntu-24.04'}, {platform: 'darwin-arm64', runner: 'macos-15'},
  ]);
  const bind = calls(job, 'ordinary-operation-packages.mjs'), stage = calls(job, 'ordinary-python-consumer.py');
  const parity = calls(job, 'ordinary-consumer-parity.mjs'), sqliteCapture = calls(job, 'collect-python-sqlite-controls.py');
  const sqliteOwner = calls(job, 'collect-python-sqlite-owner-replay.py');
  const sqlite = scriptedStep(job.steps.find(step => step.id === 'sqlite'));
  const samples = scriptedStep(job.steps.find(step => step.id === 'collect'));
  const reopen = scriptedStep(job.steps.find(step => step.run?.includes('--observe-reopen')));
  const continuation = scriptedStep(job.steps.find(step => step.run?.includes('--observe-saved-continuation')));
  const publication = scriptedStep(job.steps.find(step => step.run?.includes('--observe-publication-reply-loss')));
  const history = scriptedStep(job.steps.find(step => step.run?.includes('--observe-saved-run-history')));
  const journal = scriptedStep(job.steps.find(step => step.run?.includes('--observe-journal-row-transport')));
  const stream = scriptedStep(job.steps.find(step => step.run?.includes('--observe-public-saved-stream')));
  const assessment = scriptedStep(job.steps.find(step => step.id === 'assess')), artifacts = action(job, 'upload-artifact');
  const short = scriptedStep(job.steps.find(step => step.id === 'public-short'));
  const publicHistory = scriptedStep(job.steps.find(step => step.id === 'public-history'));
  const order = [bind, stage, parity, short, reopen, continuation, publication, history, journal, stream,
    publicHistory, sqliteCapture, sqliteOwner, sqlite, samples, assessment, artifacts]
    .map(step => job.steps.indexOf(step));
  assert(order.every((index, position) => index >= 0 && (position === 0 || index > order[position - 1])));
  assert(bind.run.includes('PACKAGE_RUN_ATTEMPT') && bind.run.includes('archive.sourceSha'));
  assert.equal(job.env.SELECTED_VERSION, '${{ needs.source.outputs.package-version }}');
  assert(bind.run.includes('--expected-version "$SELECTED_VERSION"'));
  assert(stage.run.includes('--expected-version "$SELECTED_VERSION"'));
  assert.deepEqual(parity.run.trim().split('\n'), [
    'export ACTQL_TEST_NPM_CACHE="$PYTHON_RC/node-transport-cache"',
    'node scripts/prepare-packed-client-install-cache.mjs "$ACTQL_TEST_NPM_CACHE"',
    'node scripts/ordinary-consumer-parity.mjs "$SELECTED_SOURCE" "$PYTHON_RC/staging.json" "$PYTHON_RC/parity"',
  ]);
  assert(samples.run.includes('--mode final --load isolated') && samples.run.includes('exit "$result"'));
  assert(!samples.run.includes('--observe-reopen') && reopen.run.includes('--mode diagnostic --load isolated --observe-reopen'));
  assert(reopen.run.includes('/diagnostic-reopen') && !reopen.run.includes('/measurements/'));
  assert(samples.run.includes('cold-existing:reopen warm-result:saved-continuation warm-select:publication-reply-loss'));
  assert(samples.run.indexOf('done <<< "$operations"') < samples.run.indexOf('cp "$diagnostic" "$destination/diagnostics.json"'));
  assert(!samples.run.includes('--observe-saved-continuation') &&
    continuation.run.includes('--mode diagnostic --load isolated --observe-saved-continuation') &&
    continuation.run.includes('/diagnostic-saved-continuation') && !continuation.run.includes('/measurements/'));
  assert(!samples.run.includes('--observe-publication-reply-loss') &&
    publication.run.includes('--mode diagnostic --load isolated --observe-publication-reply-loss') &&
    publication.run.includes('/diagnostic-publication-reply-loss') && !publication.run.includes('/measurements/'));
  assert(!samples.run.includes('--observe-saved-run-history') &&
    history.run.includes("'--mode', 'diagnostic', '--load', 'isolated', '--observe-saved-run-history'") &&
    history.run.includes("'--manifest', join(PYTHON_RC, 'packages', 'cohort', 'cohort.json')") &&
    history.run.includes('await runLocalCheck({root, heavy: false, timeoutSeconds: 270, graceSeconds: 5') &&
    !history.run.includes('--history-through'));
  assert.equal(history['timeout-minutes'], 5);
  assert.equal(journal['timeout-minutes'], 2);
  assert(journal.run.includes('--mode diagnostic --load isolated --observe-journal-row-transport') &&
    journal.run.includes('--manifest "$PYTHON_RC/packages/cohort/cohort.json"') &&
    journal.run.includes('--output "$PYTHON_RC/diagnostic-journal-row-transport"'));
  for (const name of ['observation.json', 'journal-row-transport.command.json', 'journal-row-transport.stdout',
    'journal-row-transport.stderr']) assert(artifacts.with.path.includes('/diagnostic-journal-row-transport/' + name));
  assert(!samples.run.includes('--observe-public-saved-stream') &&
    stream.run.includes("'--mode', 'diagnostic', '--load', 'isolated', '--observe-public-saved-stream'") &&
    stream.run.includes('await runLocalCheck({root, heavy: false, timeoutSeconds: 270, graceSeconds: 5'));
  assert.equal(stream['timeout-minutes'], 5);
  for (const name of ['attempt.json', 'observation.json', 'public-saved-stream.command.json', 'public-saved-stream.stdout',
    'public-saved-stream.stderr']) assert(artifacts.with.path.includes('/diagnostic-public-saved-stream/' + name));
  assert(assessment.run.includes('--python-release') && !assessment.run.includes('--priority-transition'));
  assert(assessment.run.includes('--sqlite-controls "$PYTHON_RC/sqlite-controls"'));
  assert(sqliteCapture.run.includes('--output "$PYTHON_RC/sqlite-controls"'));
  assert(sqliteOwner.run.includes('"$PYTHON_RC/consumer/venv/bin/python" -I -B scripts/collect-python-sqlite-owner-replay.py'));
  assert(sqliteOwner.run.includes('--staging "$PYTHON_RC/staging.json"'));
  assert(sqliteOwner.run.includes('--output "$PYTHON_RC/sqlite-controls/$operation/physical-owner-replay.json"'));
  assert.equal(sqliteOwner['continue-on-error'], true);
  assert(sqlite.run.includes('--freeze-python-sqlite-profile'));
  assert(sqlite.run.includes('sqlite-profile-freeze.json') && sqlite.run.includes("Path(sys.argv[2]).open('x'"));
  assert(sqlite.run.includes('frozenNs=time.perf_counter_ns()'));
  assert(artifacts.with.path.includes('/python-rc/*.json'));
  assert(artifacts.with.path.includes('/sqlite-controls/warm-*/physical-owner-replay.json'));
  assert(artifacts.with.path.includes('/python-rc/shared-wheels.zip'));
  const shared = jobs['python-ordinary'].steps.find(step => step.run?.includes('authenticate-shared'));
  const intake = calls(jobs['python-ordinary'], 'ordinary-operation-packages.mjs extract-python-process-artifact');
  const install = calls(jobs['python-ordinary'], 'ordinary-python-consumer.py');
  assert(shared && intake && install);
  assert.equal(shared['timeout-minutes'], 3);
  assert(jobs['python-ordinary'].steps.indexOf(intake) < jobs['python-ordinary'].steps.indexOf(shared));
  assert(jobs['python-ordinary'].steps.indexOf(shared) < jobs['python-ordinary'].steps.indexOf(install));
  assert.equal(assessment.env.SQLITE_PROFILE_SHA256, '${{ steps.sqlite.outputs.profile-sha256 }}');
  assert(assessment.run.includes('--saved-run-history "$PYTHON_RC/diagnostic-saved-run-history"'));
  assert(sqlite.run.includes('"$PYTHON_RC/sqlite-controls/collection.json"'));
  assert(artifacts.with.path.includes('/sqlite-controls/collection.json'));
  assert(artifacts.with.path.includes('/sqlite-controls/warm-status/status/receipt.json'));
  assert(artifacts.with.path.includes('/sqlite-controls/warm-result/result/receipt.json'));
  assert(artifacts.with.path.includes('/sqlite-controls/warm-*/observation.json'));
  assert(artifacts.with.path.includes('/sqlite-controls/warm-*/fresh-run/receipt.json'));
  assert(artifacts.with.path.includes('measurements/*/0-samples.jsonl') && artifacts.with.path.includes('/parity/receipt.json'));
  assert(artifacts.with.path.includes('measurements/*/*-child.json'));
  assert(artifacts.with.path.includes('measurements/*/*.command.json'));
  assert(artifacts.with.path.includes('/python-rc/measurements/*/*.stdout') &&
    artifacts.with.path.includes('/python-rc/measurements/*/*.stderr'));
  for (const path of ['artifact/producer.json', 'artifact/artifact.json', 'artifact/installed-runtime.json',
    'model-crypto/producer.json', 'cohort/wheels/actql_sdk-*.whl', 'cohort/wheels/actql-*.whl',
    'installed-before.stdout', 'installed-after.stdout', pythonOrderedAcceptanceFile, 'shared-wheel-cohort.json', 'shared-wheel-artifact-origin.json']) {
    assert(artifacts.with.path.includes('/python-rc/packages/' + path));
  }
  assert(artifacts.with.path.includes('/measurements/*/diagnostics.json'));
  assert(artifacts.with.path.includes('/diagnostic-reopen/*-child.json') && artifacts.with.path.includes('/diagnostic-reopen/*.command.json'));
  assert(artifacts.with.path.includes('/diagnostic-saved-continuation/saved-continuation.command.json') &&
    artifacts.with.path.includes('/diagnostic-saved-continuation/saved-continuation.stderr'));
  assert(artifacts.with.path.includes('/diagnostic-publication-reply-loss/publication-reply-loss.command.json') &&
    artifacts.with.path.includes('/diagnostic-publication-reply-loss/publication-reply-loss.stderr'));
  for (const name of ['history-attempt.json', 'history-observation.json', 'saved-run-history.command.json',
    'saved-run-history.stdout', 'saved-run-history.stderr']) {
    assert(artifacts.with.path.includes('/diagnostic-saved-run-history/' + name));
  }
  assert(artifacts.with.path.includes('/saved-history-control/_build/local-checks/attempts/*/summary.json'));
  const selection = {runId: '456', attempt: '2',
    'linux-x64': {artifactId: '100', producerJob: 'python-wheels (linux-x64, ubuntu-24.04, Linux, x86_64)'},
    'darwin-arm64': {artifactId: '101', producerJob: 'python-wheels (darwin-arm64, macos-15, Darwin, arm64)'}};
  assert.deepEqual(selectPythonWheel(selection, 'darwin-arm64'), {
    runId: '456', attempt: '2', ...selection['darwin-arm64'],
  });
  const invalidSelections: ((value: Omit<typeof selection, 'attempt'> & {attempt?: string}) => unknown)[] = [
    value => delete value.attempt,
    value => {value['linux-x64'].artifactId = value['darwin-arm64'].artifactId;},
    value => {value['linux-x64'].producerJob = value['darwin-arm64'].producerJob;},
    value => {value['darwin-arm64'].producerJob += '\nSOURCE=foreign';},
  ];
  for (const alter of invalidSelections) {
    const altered = structuredClone(selection);
    alter(altered);
    assert.throws(() => selectPythonWheel(altered, 'linux-x64'));
  }
});

const orderedCorpus = await readOrderedPythonParityCorpus();
const orderedProducerDirectory = '/producer/selected';
function orderedProducerFixture(platform: string) {
  const orderedPid = 725, savedPid = 726;
  const {digest: fixtureSha256, lastResultName: resultName, cases} = orderedCorpus;
  const hash = (value: string | Buffer) => createHash('sha256').update(value).digest('hex');
  const cid = (name: string) => 'sha256:' + hash(name);
  const identity = {pid: orderedPid, fixtureSha256};
  const refFor = (id: number) => ({namespaceId: 'local', authorityScopeCid: cid('ordered-cohort'), runDefinitionCid: cid('run-' + id)});
  const date = '2026-11-27T18:00:00.000Z', after = '2026-11-27T18:00:01.000Z';
  const lastCase = cases.at(-1);
  assert(lastCase);
  const ref = refFor(13), rows = lastCase.rows;
  const result = {result_name: resultName, run_definition_cid: ref.runDefinitionCid, result_artifact_cid: cid('output'),
    result_manifest_cid: cid('manifest'), serialization_contract_cid: cid('serialization')};
  const wire = rows.map(row => JSON.stringify(row) + '\n').join('');
  const delivered = {delivered_byte_count: Buffer.byteLength(wire), delivered_sha256: hash(wire)};
  function delivery(id: number, complete: boolean) {
    const delivery_attempt_cid = cid('attempt-' + id);
    const attempt = {...result, attempt_id: `1e2dcba9-7f22-4e68-a80f-00000000000${id}`, delivery_attempt_cid,
      result_read_grant_cid: cid('read-' + id), requested_at: date, version: 'actql-delivery-attempt/0.1'};
    const receiptId = cid('receipt-' + id);
    const hostReleaseReceipt = complete ? {...result, ...delivered, result_delivery_receipt_cid: receiptId,
      authorization_context_cid: cid('auth'), egress_admission_cid: cid('egress'), invocation_cid: cid('invocation'),
      version: 'actql-result-delivery-receipt/0.1'} : null;
    const record = {sequence: 1, delivery_attempt_cid, delivery_record_cid: cid('record-' + id),
      prior_record_cid: cid('prior-' + id), cleanup_owner_cids: [], observed_at: after,
      version: 'actql-delivery-record/0.1', ...(complete
        ? {state: 'succeeded', confirmed_byte_count: delivered.delivered_byte_count, exposure: 'exact',
          delivered_sha256: delivered.delivered_sha256, result_delivery_receipt_cid: receiptId}
        : {state: 'cancelled', confirmed_byte_count: 0, exposure: 'unknown_additional',
          possible_unconfirmed_max_bytes: delivered.delivered_byte_count})};
    return {kind: 'found', attempt, record, hostReleaseReceipt};
  }
  const earlyDelivery = delivery(1, false);
  const material = JSON.stringify({ref, resultName, delivery: earlyDelivery, ...identity}) + '\n';
  const ordered = [{stage: 'ordered-opened', ...identity}, ...cases.flatMap(({originalId, sqlSha256, rows}) => {
    const key = {originalId, sqlSha256, ...identity};
    return [{stage: 'ordered-query-start', ...key},
      {stage: 'ordered-query-result', ...key, rows, ref: refFor(originalId)}];
  }), {stage: 'ordered-early-close', ...identity, first: rows[0], rowsYielded: 1, original: material}];
  const saved = [{stage: 'ordered-saved-result', pid: savedPid, originalPid: orderedPid, fixtureSha256,
    originalSha256: hash(material), ref, resultName, rows, earlyDelivery, delivery: delivery(2, true), submissionCalls: 0}];
  const root = join(orderedProducerDirectory, 'ordinary-python-ordered');
  const {state, args, savedArgs} = orderedPythonParityInvocation(root);
  const command = (pid: number, args: readonly string[], events: readonly object[], start: string) => ({
    pid, args, command: join(orderedProducerDirectory, 'consumer/bin/python'), code: 0, signal: null,
    startedAt: start, endedAt: after, closeObservationAcknowledged: true,
    close: {pid, aliveAfterClose: true, scopedStateFd0: true, ...(platform === 'linux-x64' ? {descriptorCount: 3}
      : {command: ['/usr/sbin/lsof','-nP','-a','-p',String(pid),'+D',state,'-F','pfn'],
        exitCode: 1, stdout: '', stderr: ''})},
    stdout: [...events, {stage: 'closed', pid, clientCloseReturned: true, hostCloseReturned: true},
      {stage: 'close-observation-ack', pid}].map(event => JSON.stringify(event) + '\n').join(''),
  });
  const receipt = {phase: 'accepted', platform, runs: 13, fixtureSha256, orderedPid, savedPid, ref, resultName};
  return {receipt, phases: [{phase: 'ordered', command: command(orderedPid, args, ordered, date)},
    {phase: 'saved', command: command(savedPid, savedArgs, saved, after)}, receipt] as const,
  steps: [{name: 'installed-ordinary-python-ordered', exit_code: 0, timed_out: false}]};
}

type FixtureWheel = {distribution: string; file: string; bytes: number; sha256: string};
type WriteFixture = (relative: string, value: unknown) => string;
type WheelReportItem = {
  metadata: {name: string; version: string};
  is_yanked: boolean;
  is_direct?: boolean;
  download_info: {url: string; archive_info: {hashes: {sha256: string}}};
};

function pythonPipReport(wheels: readonly FixtureWheel[], packageVersion: string, platform: string, directory: string) {
  const linux = platform === 'linux-x64';
  const install: WheelReportItem[] = [...wheels.map(wheel => ({
    metadata: {name: wheel.distribution, version: packageVersion}, is_yanked: false,
    download_info: {url: 'file://' + directory + '/' + wheel.file, archive_info: {hashes: {sha256: wheel.sha256}}},
  })), {metadata: {name: 'httpx', version: '0.28.1'}, is_yanked: false, download_info: {
    url: 'https://files.pythonhosted.org/packages/aa/bb/cc/httpx-0.28.1-py3-none-any.whl',
    archive_info: {hashes: {sha256: '4'.repeat(64)}},
  }}];
  return {version: '1', environment: {sys_platform: linux ? 'linux' : 'darwin',
    platform_machine: linux ? 'x86_64' : 'arm64', python_version: '3.12', python_full_version: '3.12.10',
    implementation_name: 'cpython'},
  install};
}

function retainOrderedProducerFixture(directory: string, platform: string,
                                      change?: (phases: ReturnType<typeof orderedProducerFixture>['phases']) => void) {
  const {receipt, steps, phases} = orderedProducerFixture(platform);
  change?.(phases);
  const transcript = phases.map(row => JSON.stringify(row) + '\n').join('');
  writeFileSync(join(directory, 'packages', pythonOrderedAcceptanceFile), transcript);
  return {receipt, steps, digest: createHash('sha256').update(transcript).digest('hex')};
}

function orderedProducerPipReport(wheels: readonly FixtureWheel[], version: string, platform: string) {
  const report = pythonPipReport(wheels, version, platform, orderedProducerDirectory + '/cohort/wheels');
  for (const item of report.install.filter(item => item.metadata.name.startsWith('actql'))) item.is_direct = true;
  return report;
}

test('the archived ordered Python proof binds both original process closes to the producer install', async () => {
  for (const platform of ['linux-x64', 'darwin-arm64']) {
    const {receipt, phases, steps} = orderedProducerFixture(platform);
    const installation = {install: ['actql', 'actql-local-runtime', 'actql-sdk'].map(name =>
      ({metadata: {name}, is_direct: true, download_info: {
        url: 'file://' + orderedProducerDirectory + '/cohort/wheels/' + name + '.whl'}}))};
    const acceptance = {ordinary_ordered_python: receipt, steps, context_close: true, separate_process_saved: true};
    const encode = (value: readonly object[]) => Buffer.from(value.map(record => JSON.stringify(record) + '\n').join(''));
    const raw = encode(phases);
    assert.deepEqual(await verifyArchivedOrderedPythonAcceptance(raw, acceptance, installation, platform),
      {...receipt, transcriptSha256: createHash('sha256').update(raw).digest('hex')});
    await assert.rejects(verifyArchivedOrderedPythonAcceptance(encode(phases.slice(0, 2)), acceptance, installation, platform),
      /Incomplete original ordinary ordered Python transcript/u);
    const noClose = structuredClone(phases);
    noClose[1].command.close.scopedStateFd0 = false;
    await assert.rejects(verifyArchivedOrderedPythonAcceptance(encode(noClose), acceptance, installation, platform),
      /Missing original same-Host Python descriptor observation/u);
    const wrongInstaller = structuredClone(installation);
    wrongInstaller.install[1].download_info.url = 'file:///foreign/cohort/wheels/other.whl';
    await assert.rejects(verifyArchivedOrderedPythonAcceptance(raw, acceptance, wrongInstaller, platform),
      /Foreign ordered Python producer wheel directory/u);
    const refused = {...acceptance, steps: [{...steps[0], timed_out: true}]};
    await assert.rejects(verifyArchivedOrderedPythonAcceptance(raw, refused, installation, platform),
      /Unsuccessful ordinary ordered Python producer step/u);
  }
});

test('each Python publish wheel names only the ordinary producer ZIP members that supplied its exact pin', () => {
  type Wheel = Parameters<typeof pythonPublishWheelOrigins>[0][number];
  const pinned = <Distribution extends Wheel['distribution']>(distribution: Distribution, file: string) => ({distribution, file: file + '.whl', bytes: file.length,
    sha256: createHash('sha256').update(file).digest('hex')});
  const facade = pinned('actql', 'actql-0.0.3-py3-none-any');
  const sdk = pinned('actql-sdk', 'actql_sdk-0.0.3-py3-none-any');
  const linux = pinned('actql-local-runtime', 'actql_local_runtime-0.0.3-py3-none-manylinux_2_28_x86_64');
  const darwin = pinned('actql-local-runtime', 'actql_local_runtime-0.0.3-py3-none-macosx_11_0_arm64');
  const archives = [{platform: 'linux-x64', producerArtifactId: '101', wheels: {facade, sdk, runtime: linux}},
    {platform: 'darwin-arm64', producerArtifactId: '102', wheels: {facade, sdk, runtime: darwin}}];
  const members = (wheel: Wheel, selected: typeof archives) => ({file: wheel.file, members: selected.map(({platform, producerArtifactId}) =>
    ({platform, producerArtifactId, member: `cohort/wheels/${wheel.file}`}))});
  const wheels = [facade, sdk, linux, darwin];
  assert.deepEqual(pythonPublishWheelOrigins(wheels, archives), [
    members(facade, archives), members(sdk, archives), members(linux, [archives[0]]), members(darwin, [archives[1]]),
  ]);
  const changed = structuredClone(archives);
  changed[0].wheels.sdk = {...changed[0].wheels.sdk, sha256: 'f'.repeat(64)};
  assert.throws(() => pythonPublishWheelOrigins(wheels, changed), /Missing exact original archive members for actql_sdk/u);
  assert.throws(() => pythonPublishWheelOrigins([facade, sdk, linux, {...darwin, bytes: darwin.bytes + 1}], archives),
    /Missing exact original archive members for actql_local_runtime.*macosx/u);
});

function retainSdkBindingFixture(root: string, source: string, version: string, runtimePins: Record<string, string>) {
  const member = 'actql_sdk/_local_release_binding.json';
  const binding = {source_sha: source, package_version: version, core_abi: 91,
    runtime_allocation: 'platform', artifact_sha256_by_platform: runtimePins};
  const wire = Buffer.from(JSON.stringify(binding));
  const body = storedZip({[member]: wire});
  const hash = (value: string | Buffer) => createHash('sha256').update(value).digest('hex');
  const wheel = {distribution: 'actql-sdk', file: `actql_sdk-${version}-py3-none-any.whl`,
    bytes: body.length, sha256: hash(body)};
  const directory = join(root, 'packages/cohort/wheels');
  mkdirSync(directory, {recursive: true});
  writeFileSync(join(directory, wheel.file), body);
  const witness = {member, bytes: wire.length, sha256: hash(wire), wheel_sha256: wheel.sha256};
  const producerAudits = Object.fromEntries(['installed-before.stdout', 'installed-after.stdout'].map(file => {
    const original = Buffer.from(JSON.stringify({sdk_runtime_binding: witness}));
    writeFileSync(join(root, 'packages', file), original);
    return [file, hash(original)];
  }));
  return {wheel, witness, producerAudits, binding};
}

const facadeBytes = Buffer.from('original fixture facade wheel bytes');
const facadeWheel = {distribution: 'actql', file: 'actql-0.0.3-py3-none-any.whl',
  bytes: facadeBytes.length, sha256: createHash('sha256').update(facadeBytes).digest('hex')};

function retainSharedWheelFixture(root: string, write: WriteFixture, source: string,
                                  sdk: ReturnType<typeof retainSdkBindingFixture>, runId: string, runAttempt: string,
                                  changes: {changedFacadeWheel?: boolean; changedSharedManifest?: boolean;
                                    sharedOrigin?: Partial<{source: string; runId: string; runAttempt: string;
                                      artifactId: string; artifactDigest: string}>} = {}) {
  writeFileSync(join(root, 'packages/cohort/wheels', facadeWheel.file),
    changes.changedFacadeWheel ? Buffer.from('foreign fixture facade wheel bytes') : facadeBytes);
  const manifest = {source_sha: source, package_version: '0.0.3', release_version: '0.0.3',
    binding: sdk.binding, wheels: [sdk.wheel, facadeWheel]};
  const manifestFile = 'packages/shared-wheel-cohort.json';
  const manifestSha256 = write(manifestFile, manifest);
  const zip = storedZip({'shared-wheel-cohort.json': readFileSync(join(root, manifestFile)),
    ['wheels/' + sdk.wheel.file]: readFileSync(join(root, 'packages/cohort/wheels', sdk.wheel.file)),
    ['wheels/' + facadeWheel.file]: facadeBytes});
  const origin = {source, runId, runAttempt, artifactId: '103',
    artifactDigest: createHash('sha256').update(zip).digest('hex'), ...changes.sharedOrigin};
  const originSha256 = write('packages/shared-wheel-artifact-origin.json', origin);
  writeFileSync(join(root, 'shared-wheels.zip'), zip);
  write('shared-wheel-upload.json', {sourceSignatureVerified: true, adapter: 'python',
    eventHeadSha: source, repository: 'actql/actql', runId, attempt: Number(runAttempt),
    producerJob: 'python-shared-wheels', producerJobId: 203,
    artifactId: origin.artifactId, artifactDigest: 'sha256:' + origin.artifactDigest,
    artifactName: `python-shared-wheels-${source}-${runId}-${runAttempt}`});
  if (changes.changedSharedManifest) write('packages/shared-wheel-cohort.json', {...manifest, release_version: '0.0.2'});
  const {artifactId, artifactDigest} = origin;
  return {artifactId, artifactDigest, runId, runAttempt, manifestSha256, originSha256};
}


test('the Python RC authenticates the signed same-attempt shared upload before using its original ZIP', async t => {
  const base = mkdtempSync(join(tmpdir(), 'actql-python-shared-actual-'));
  t.after(() => rmSync(base, {recursive: true, force: true}));
  const source = 'b'.repeat(40), platform = 'linux-x64', repository = 'actql/actql';
  const runId = '456', attempt = 2, sharedId = '103';
  const name = `python-shared-wheels-${source}-${runId}-${attempt}`;
  const sha256 = (bytes: string | Buffer) => createHash('sha256').update(bytes).digest('hex');
  async function verify(label: string, {verified = true, artifactName = name, time = attempt,
                                member = 'original', conclusion = 'success'} = {}) {
    const root = join(base,label);
    const write: WriteFixture = (relative, value) => {
      const body = JSON.stringify(value) + '\n';
      writeFileSync(join(root,relative),body);
      return sha256(body);
    };
    const sdk = retainSdkBindingFixture(root,source,'0.0.3', {'linux-x64':'4'.repeat(64), 'darwin-arm64':'5'.repeat(64)});
    const original = retainSharedWheelFixture(root,write,source,sdk,runId,String(attempt));
    let bytes: Buffer = readFileSync(join(root, 'shared-wheels.zip'));
    if (member !== 'original') {
      bytes = storedZip({
        'shared-wheel-cohort.json': readFileSync(join(root, 'packages/shared-wheel-cohort.json')),
        ['wheels/' + sdk.wheel.file]: readFileSync(join(root, 'packages/cohort/wheels', sdk.wheel.file)),
        ['wheels/' + (member === 'name' ? 'unrelated.whl' : facadeWheel.file)]:
          member === 'bytes' ? Buffer.alloc(facadeBytes.length) : facadeBytes,
      });
      original.artifactDigest = sha256(bytes);
    }
    rmSync(join(root, 'shared-wheels.zip'));
    rmSync(join(root, 'shared-wheel-upload.json'));
    const ordinary = {eventHeadSha:source, artifactDigest:'sha256:'+'e'.repeat(64), repository, runId,
      attempt, producerJobId:201};
    write('producer.json', ordinary);
    const manifestSha256 = write('packages/cohort/cohort.json', {source_sha:source, platform,
      package_version:'0.0.3', module_sha256:'0'.repeat(64), image_sha256:'1'.repeat(64),
      wheels:[sdk.wheel, facadeWheel,{distribution:'actql-local-runtime',file:'actql_local_runtime-0.0.3-whl.whl',
        bytes:1,sha256:'c'.repeat(64)}]});
    write('archive.json',{sourceSha:source, platform, manifestSha256, archiveSha256:'e'.repeat(64),
      sharedWheelOriginal:original});
    const artifactDigest = 'sha256:'+original.artifactDigest;
    const paths: string[] = [];
    const fetchMetadata: typeof fetch = async request => {
      const parsed = new URL(String(request));
      assert.equal(parsed.origin, 'https://api.github.com');
      paths.push(parsed.pathname);
      const prefix = '/repos/' + repository;
      const fixtures: Record<string, object> = {
        [`${prefix}/actions/runs/${runId}`]: {id:456, repository:{id:7,full_name:repository}, head_sha:source,
          path:'.github/workflows/ci.yml',status:'completed',run_attempt:time},
        [`${prefix}/actions/artifacts/${sharedId}`]: {id:103,name:artifactName,expired:false,digest:artifactDigest,
          workflow_run:{id:456,head_sha:source,repository_id:7,head_repository_id:7}},
        [`${prefix}/actions/runs/${runId}/attempts/${time}/jobs`]: {total_count:1,jobs:[{
          id:203,name:'python-shared-wheels',status:'completed',conclusion,head_sha:source,run_id:456,run_attempt:time,
        }]},
        [`${prefix}/git/commits/${source}`]: {sha:source,verification:{verified}},
      };
      const data = fixtures[parsed.pathname];
      assert(data, parsed.pathname);
      return Response.json(data);
    };
    const result = await authenticatePythonSharedUpload(root, source, platform, repository, 'fixture-token', {
      fetchMetadata, retrieveArchive(selectedRepo, artifactId) {
        assert.equal(selectedRepo,repository);
        assert.equal(artifactId,sharedId);
        const expected = verified && artifactName === name && time === attempt && conclusion === 'success';
        assert(expected, 'A failed metadata lookup must not request shared ZIP bytes');
        return bytes;
      },
    });
    assert.equal(paths.length,4);
    assert.deepEqual(result,{repository,producerJobId:203,artifactName:name});
    assert.equal(sha256(readFileSync(join(root,'shared-wheels.zip'))),original.artifactDigest);
    assert.equal(JSON.parse(readFileSync(join(root,'shared-wheel-upload.json'), 'utf8')).sourceSignatureVerified,true);
  }
  await verify('complete');
  await assert.rejects(verify('unsigned',{verified:false}), /verified signature/u);
  await assert.rejects(verify('name',{artifactName:'foreign'}), /Foreign shared Python upload name/u);
  await assert.rejects(verify('attempt',{time:3}), /Foreign shared Python upload attempt/u);
  await assert.rejects(verify('job',{conclusion:'failure'}), /success/u);
  await assert.rejects(verify('member-name',{member:'name'}), /Unexpected original shared Python ZIP members/u);
  await assert.rejects(verify('member-bytes',{member:'bytes'}), /Foreign shared Python wheel bytes/u);
});

// Evidence storage fixture only. The extractor test independently opens the
// wheel and verifies the actual manifest, library and notice members.
type ModelFixtureCohort = {
  source_sha: string; platform: string; core_abi: number; package_version: string;
  module_sha256: string; image_sha256: string; engine_recipe_sha256: string;
  artifact_sha256?: string;
  release_metadata?: {version: string; source_package_version: string; source_artifact_sha256: string};
  wheels?: readonly FixtureWheel[];
};

function pythonModelManifestFixture(cohort: ModelFixtureCohort) {
  const {source_sha: source, platform, core_abi: abi} = cohort;
  const version = '0.0.3', sourceVersion = '0.0.0.dev0';
  const suffix = platform === 'linux-x64' ? 'so' : 'dylib';
  const library = {file: `libactql_portable_crypto.${suffix}`, bytes: 37, sha256: '1'.repeat(64)};
  const notice = {file: 'OPENSSL-LICENSE', bytes: 19, sha256: '2'.repeat(64)};
  const image = {source_sha: source, package_version: sourceVersion, platform, core_abi: abi,
    module_sha256: cohort.module_sha256, sha256: cohort.image_sha256};
  const original = {source_sha: source, package_version: sourceVersion, platform, core_abi: abi, compiled_image: image,
    module: {sha256: cohort.module_sha256}, engine_recipe: {sha256: cohort.engine_recipe_sha256},
    model_crypto: {library, notice_sha256: notice.sha256}};
  return {original, installed: {...original, package_version: version, compiled_image: {...image, package_version: version}},
    library, notice};
}

function retainPythonModelFixture(write: WriteFixture, cohort: ModelFixtureCohort, runtimeWheel: FixtureWheel) {
  const {source_sha: source, platform, core_abi: abi} = cohort;
  const {original, installed, library, notice} = pythonModelManifestFixture(cohort);
  const version = installed.package_version, sourceVersion = original.package_version;
  const component = ({bytes, sha256}: Pick<FixtureWheel, 'bytes' | 'sha256'>) => ({bytes, sha256});
  const runtimeManifestSha256 = write('packages/artifact/artifact.json', original);
  const installedManifestSha256 = write('packages/artifact/installed-runtime.json', installed);
  const cryptoProducerSha256 = write('packages/model-crypto/producer.json',
    {source, target: platform, loaded: false, library: component(library), notice: component(notice)});
  const runtimeProducerSha256 = write('packages/artifact/producer.json', {scope: 'ordinary_platform_components_only',
    source_sha: source, package_version: sourceVersion, core_abi: abi, artifact: original,
    artifact_sha256: runtimeManifestSha256, model_crypto_receipt_sha256: cryptoProducerSha256});
  cohort.artifact_sha256 = installedManifestSha256;
  cohort.release_metadata = {version, source_package_version: sourceVersion, source_artifact_sha256: runtimeManifestSha256};
  return {source, platform, packageVersion: version, runtimeProducerSha256, runtimeManifestSha256,
    installedManifestSha256, cryptoProducerSha256, wheel: {file: runtimeWheel.file, ...component(runtimeWheel)}, library, notice};
}

test('the Python parity staging rejects any mixed original source, version or installer', async t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-python-stage-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const sha = 'a'.repeat(40), platform = 'darwin-arm64';
  const write: WriteFixture = (relative, value) => {
    const body = JSON.stringify(value);
    writeFileSync(join(root, relative), body);
    return createHash('sha256').update(body).digest('hex');
  };
  for (const directory of ['node', 'native', 'packages/cohort', 'packages/artifact', 'packages/model-crypto', 'consumer']) {
    mkdirSync(join(root, directory), {recursive: true});
  }
  const companion = {sourceSha: sha, cohort: {packageVersion: '0.0.3'}};
  const node = write('node/release.json', companion), native = write('native/release.json', companion);
  const runtime = {moduleSha256: '5'.repeat(64), imageSha256: '6'.repeat(64)};
  const runtimeWheel = {distribution: 'actql-local-runtime', bytes: 30, sha256: '3'.repeat(64),
    file: 'actql_local_runtime-0.0.3-py3-none-macosx_11_0_arm64.whl'};
  const wheelManifest: ModelFixtureCohort = {source_sha: sha, platform, package_version: '0.0.3', core_abi: 91,
    module_sha256: runtime.moduleSha256, image_sha256: runtime.imageSha256, engine_recipe_sha256: '7'.repeat(64)};
  const modelRuntime = retainPythonModelFixture(write, wheelManifest, runtimeWheel);
  const sdk = retainSdkBindingFixture(root, sha, '0.0.3',
    {'linux-x64': '4'.repeat(64), 'darwin-arm64': modelRuntime.installedManifestSha256});
  const wheels = wheelManifest.wheels = [
    facadeWheel, sdk.wheel, runtimeWheel,
  ];
  const wheel = write('packages/cohort/cohort.json', wheelManifest);
  const producerReportSha256 = write('packages/pip-report.json', orderedProducerPipReport(wheels, '0.0.3', platform));
  const ordered = retainOrderedProducerFixture(root, platform);
  const acceptance = {source_sha: sha, package_version: '0.0.3', platform,
    cohort_sha256: wheel, normal_wheel_install: true, public_local_accepted: true,
    context_close: true, separate_process_saved: true, steps: ordered.steps, ordinary_ordered_python: ordered.receipt};
  const producerAcceptanceSha256 = write('packages/acceptance.json', acceptance);
  const archive = {sourceSha: sha, platform, manifestSha256: wheel, producerReportSha256,
    producerAcceptanceSha256, producerOrderedAcceptanceSha256: ordered.digest, archiveSha256: 'c'.repeat(64), modelRuntime,
    sharedWheelOriginal: retainSharedWheelFixture(root, write, sha, sdk, '456', '2'),
    sdkRuntimeBinding: sdk.witness, sdkProducerAudits: sdk.producerAudits};
  write('producer.json', {eventHeadSha: sha, artifactDigest: `sha256:${archive.archiveSha256}`,
    artifactId: '101', runId: '456', attempt: 2, repository: 'actql/actql', producerJobId: 202});
  const installedPip = pythonPipReport(wheels, '0.0.3', platform, '/consumer/ordinary/wheels');
  const consumerReportSha256 = write('consumer/pip-report.json', installedPip);
  const install = {producerReportSha256, consumerReportSha256,
    venv: join(root, 'consumer/venv'), sitePackages: join(root, 'consumer/venv/site'),
    interpreterIdentity: {python: '3.12.10', pythonExecutableSha256: 'f'.repeat(64)},
    audit: {sdk_runtime_binding: sdk.witness}};
  write('archive.json', archive); write('consumer.json', install);
  const stage = (nodeDigest = node, nativeDigest = native, version = '0.0.3') =>
    stagePythonRelease(root, sha, platform, nodeDigest, nativeDigest, version);
  await assert.rejects(stage(node, native, '0.0.2'), /requires the selected v0.0.3/u);
  await assert.rejects(stage('f'.repeat(64)), /Foreign node release manifest/u);
  const old = write('native/release.json', {...companion, cohort: {packageVersion: '0.0.2'}});
  await assert.rejects(stage(node, old), /Native release version differs/u);
  write('native/release.json', companion);
  write('archive.json', {...archive, sourceSha: 'b'.repeat(40)});
  await assert.rejects(stage(), /exact RC commit/u);
  write('archive.json', archive);
  write('consumer.json', {...install, producerReportSha256: 'e'.repeat(64)});
  await assert.rejects(stage(), /Foreign dependency closure/u);
  write('consumer.json', install);
  write('consumer/pip-report.json', {...installedPip, foreign: true});
  await assert.rejects(stage(), /Foreign ordinary consumer pip report/u);
  const invalidPipReports: [change: (report: typeof installedPip) => void, error: RegExp][] = [
    [report => {report.install.splice(2, 1);}, /Missing original ActQL wheel in Python consumer pip report/u],
    [report => {report.install[1].download_info.archive_info.hashes.sha256 = 'a'.repeat(64);},
      /Foreign actql-sdk wheel digest in Python consumer pip report/u],
    [report => {report.install[1].download_info.url = 'file:///consumer/different.whl';},
      /Foreign actql-sdk wheel filename in Python consumer pip report/u],
    [report => {report.install[1].metadata.version = '0.0.2';},
      /Foreign actql-sdk version in Python consumer pip report/u],
    [report => {report.install.push({...report.install[1], metadata: {...report.install[1].metadata, name: 'ActQL_SDK'}});},
      /Foreign or duplicate actql-sdk in Python consumer pip report/u],
  ];
  for (const [change, error] of invalidPipReports) {
    const edited = structuredClone(installedPip);
    change(edited);
    write('consumer.json', {...install, consumerReportSha256: write('consumer/pip-report.json', edited)});
    await assert.rejects(stage(), error);
  }
  write('consumer/pip-report.json', installedPip);
  write('consumer.json', {...install, interpreterIdentity: {...install.interpreterIdentity, python: '3.12.11'}});
  await assert.rejects(stage(), /Ordinary Python interpreter version differs from its pip report/u);
  write('consumer.json', install);
  write('archive.json', {...archive, sdkRuntimeBinding: {...sdk.witness, sha256: 'f'.repeat(64)}});
  await assert.rejects(stage(), /Retained Python SDK binding differs/u);
  write('archive.json', archive);
  write('consumer.json', {...install, audit: {}});
  await assert.rejects(stage(), /Installed Python SDK runtime binding differs/u);
  write('consumer.json', install);
  write('packages/acceptance.json', {...acceptance, normal_wheel_install: false});
  await assert.rejects(stage(), /Foreign producer wheel acceptance/u);
  write('packages/acceptance.json', acceptance);
  const rejected = retainOrderedProducerFixture(root, platform, phases => {
    phases[1].command.closeObservationAcknowledged = false;
  });
  write('archive.json', {...archive, producerOrderedAcceptanceSha256: rejected.digest});
  await assert.rejects(stage(), /Missing original same-Host Python first close/u);
  assert(!existsSync(join(root, 'staging.json')));
  retainOrderedProducerFixture(root, platform);
  write('archive.json', archive);
  const reordered = {...installedPip, install: installedPip.install.toReversed()};
  write('consumer.json', {...install, consumerReportSha256: write('consumer/pip-report.json', reordered)});
  await stage();
  const admitted = JSON.parse(readFileSync(join(root, 'staging.json'), 'utf8'));
  assert.equal(admitted.sourceSha, sha);
  assert.deepEqual(admitted.node, {directory: join(root, 'node'), manifestSha256: node, kind: 'release'});
  assert.deepEqual(admitted.python, {directory: join(root, 'packages/cohort'), manifestSha256: wheel,
    packageVersion: '0.0.3', interpreter: join(install.venv, 'bin/python'), consumer: install.sitePackages, runtime,
    interpreterIdentity: install.interpreterIdentity});
});

type HistoryStage = 'seed' | 'fresh' | 'saved';
type HistoryWait = {pid: number; command: string[]; code: number; timedOut: boolean; timeoutSeconds: number;
  clock: string; startedNs: number; endedNs: number};
type HistoryEvent = {phase: string; pid: number; facade?: string; stage?: HistoryStage; kind?: string; count?: number;
  ordinal?: number; key?: string | null; first_close?: boolean; submitted?: boolean};
type HistoryMutation = {
  publicHistoryWait?: (name: string, depth: number, stage: HistoryStage, wait: HistoryWait) => void;
  publicHistoryEvents?: (name: string, depth: number, stage: HistoryStage, events: HistoryEvent[]) => void;
};

function retainPublicHistoryFixture(directory: string, write: WriteFixture,
                                    installation: {venv: string; producerReportSha256: string; consumerReportSha256: string; audit: object},
                                    sourceSha: string, platform: string, packageVersion: string, cohortSha256: string,
                                    changes: HistoryMutation) {
  const fixtureSha256 = createHash('sha256').update(
    readFileSync(new URL('./fixtures/python-product-installed.py', import.meta.url))).digest('hex');
  const {venv, producerReportSha256, consumerReportSha256, audit} = installation;
  const consumer = dirname(venv);
  let pid = 3000;
  for (const facade of ['sync', 'async']) for (const kind of ['completed', 'cancelled']) {
    const name = `${facade}-${kind}`, relative = 'public-history/' + name;
    const original = join(dirname(consumer), relative);
    mkdirSync(join(directory, relative), {recursive: true});
    const installedAuditSha256 = write(relative + '/installed-audit.json', audit);
    let originalKey: string;
    const checkpoints = [0, 20, 100, 1000].map((depth, index) => {
      const seedCount = (kind === 'completed' ? [0, 19, 79, 899] : [0, 20, 80, 900])[index];
      const run = (stage: HistoryStage, count: number) => {
        const selectedPid = ++pid;
        const key = (ordinal: number | string) => createHash('sha256').update(`${name}:${depth}:${stage}:${ordinal}`).digest('hex');
        const keys = stage === 'saved' ? [originalKey] : Array.from({length: count}, (_, i) => key(i));
        if (stage === 'fresh' && depth === 0) originalKey = keys[0];
        const prefix = `${relative}/${depth}-${stage}`;
        mkdirSync(join(directory, prefix), {recursive: true});
        const command = [join(venv, 'bin/python'), '-I', '-B', join(original, 'python-product-installed.py'),
          '--version', packageVersion, '--mode', 'local', '--facade', facade, '--history-kind', kind,
          '--history-stage', stage, '--history-count', String(count), '--history-state', join(original, 'state')];
        if (stage !== 'seed') command.push('--receipt', join(original, `original-${stage === 'saved' ? 0 : depth}.json`));
        const wait = {pid: selectedPid, command, code: 0, timedOut: false,
          timeoutSeconds: stage === 'seed' ? 120 + 5 * count : 180,
          clock: 'python.perf_counter_ns', startedNs: selectedPid * 10, endedNs: selectedPid * 10 + 1};
        changes.publicHistoryWait?.(name, depth, stage, wait);
        const waitSha256 = write(prefix + '/wait.json', wait);
        const facts = {pid: selectedPid, facade, stage, kind, count};
        const events: HistoryEvent[] = [{phase: 'started', ...facts},
          ...(stage === 'seed' ? keys.map((value, i) => ({phase: 'seeded', pid: selectedPid, ordinal: i + 1, key: value})) : []),
          {phase: 'closed', ...facts, key: stage === 'seed' ? null : keys[0], first_close: true, submitted: stage !== 'saved'}];
        changes.publicHistoryEvents?.(name, depth, stage, events);
        const stdout = Buffer.from(events.map(event => JSON.stringify(event)).join('\n') + '\n');
        writeFileSync(join(directory, prefix + '/stdout.jsonl'), stdout);
        return {pid: selectedPid, keys, waitSha256, stdoutSha256: createHash('sha256').update(stdout).digest('hex'),
          ...(stage === 'fresh' ? {originalReceiptSha256: key('receipt')} : {})};
      };
      return {depth, seed: seedCount ? run('seed', seedCount) : null, fresh: run('fresh', 1), saved: run('saved', 1)};
    });
    write(relative + '/history-acceptance.json', {sourceSha, platform, packageVersion, cohortSha256,
      producerReportSha256, consumerReportSha256, fixtureSha256, installedAuditSha256, consumer,
      facade, kind, checkpoints});
  }
}

test('Python RC requires short public operations and durable acceptance before freezing controls and final sampling', t => {
  const {steps} = jobs['python-ordinary'];
  const short = scriptedStep(steps.find(step => step.id === 'public-short'));
  const history = scriptedStep(steps.find(step => step.id === 'public-history'));
  const sqliteCapture = scriptedStep(steps.find(step => step.id === 'sqlite-capture'));
  const sqliteOwner = scriptedStep(steps.find(step => step.id === 'sqlite-owner-replay'));
  const sqliteStatusOwner = scriptedStep(steps.find(step => step.id === 'sqlite-status-owner-replay'));
  const sqliteResultOwner = scriptedStep(steps.find(step => step.id === 'sqlite-result-owner-replay'));
  const sqliteStatusPolicy = scriptedStep(steps.find(step => step.id === 'sqlite-status-policy'));
  const sqliteResultPolicy = scriptedStep(steps.find(step => step.id === 'sqlite-result-policy'));
  const sqlite = scriptedStep(steps.find(step => step.id === 'sqlite'));
  const collect = scriptedStep(steps.find(step => step.id === 'collect'));
  const prerequisites = ['stage', 'public-short', 'sqlite', 'saved-reopen', 'saved-continuation',
    'publication-loss', 'saved-history-control', 'journal-transport', 'saved-stream', 'public-history'];
  const sqliteSteps = ['sqlite-capture', 'sqlite-owner-replay', 'sqlite-status-owner-replay',
    'sqlite-result-owner-replay', 'sqlite-status-policy', 'sqlite-result-policy'];
  for (const id of ['parity', ...prerequisites]) {
    const required = steps.find(step => step.id === id);
    assert(required && steps.indexOf(required) < steps.indexOf(collect));
  }
  assert.equal(short.if, "${{ !cancelled() && steps.stage.outcome == 'success' && steps.parity.outcome == 'success' && env.SELECTED_VERSION == '0.0.3' }}");
  type StepOutcomes = {version?: string; blocked?: string | undefined; blockedOutcome?: string;
    cancelled?: boolean; profileStatus?: string};
  const allowsStep = (step: ScriptStep, {version = '0.0.3', blocked, blockedOutcome = 'failure', cancelled = false,
    profileStatus = 'passed'}: StepOutcomes = {}) => {
    const states: Record<string, {outcome: string; outputs?: Record<string, string>}> = Object.fromEntries([...prerequisites, ...sqliteSteps]
      .map(id => [id, {outcome: id === blocked ? blockedOutcome : 'success'}]));
    states.sqlite.outputs = {'profile-status': profileStatus};
    return runInNewContext(step.if!.slice(3, -2)
      .replace(/steps[.]([a-z-]+)[.]outcome/gu, (_, id) => `steps["${id}"].outcome`)
      .replace('steps.sqlite.outputs.profile-status', 'steps.sqlite.outputs["profile-status"]'),
    {cancelled: () => cancelled, env: {SELECTED_VERSION: version}, steps: states});
  };
  const allows = (options?: StepOutcomes) => allowsStep(collect, options);
  assert.equal(allowsStep(history, {blocked: 'sqlite'}), true);
  assert.equal(allowsStep(history, {blocked: 'public-short'}), false);
  assert.equal(allowsStep(history, {cancelled: true}), false);
  assert.equal(allowsStep(history, {version: '0.0.2'}), false);
  assert.equal(allowsStep(sqliteCapture), true);
  for (const id of prerequisites.filter(id => !['public-short', 'sqlite'].includes(id))) {
    assert.equal(allowsStep(sqliteCapture, {blocked: id}), false, id);
    assert(steps.findIndex(step => step.id === id) < steps.indexOf(sqliteCapture));
  }
  assert.equal(allowsStep(sqliteCapture, {cancelled: true}), false);
  assert.equal(allowsStep(sqliteCapture, {version: '0.0.2', blocked: 'public-history'}), true);
  assert.equal(allowsStep(sqliteOwner), true);
  assert.equal(allowsStep(sqliteOwner, {blocked: 'sqlite-capture'}), true);
  assert.equal(allowsStep(sqliteOwner, {blocked: 'sqlite-capture', blockedOutcome: 'skipped'}), false);
  assert.equal(allowsStep(sqliteOwner, {cancelled: true}), false);
  assert.equal(allowsStep(sqliteOwner, {version: '0.0.2'}), false);
  assert.equal(sqliteStatusOwner.if, sqliteOwner.if);
  assert.equal(sqliteStatusOwner['continue-on-error'], true);
  assert.equal(allowsStep(sqliteStatusOwner, {blocked: 'sqlite-owner-replay'}), true);
  assert.equal(allows({blocked: 'sqlite-status-owner-replay'}), false);
  assert.equal(sqliteResultOwner.if, sqliteOwner.if);
  assert.equal(sqliteResultOwner['continue-on-error'], true);
  assert.equal(allowsStep(sqliteResultOwner, {blocked: 'sqlite-status-owner-replay'}), true);
  assert.equal(allows({blocked: 'sqlite-result-owner-replay'}), false);
  for (const [owner, policy] of [[sqliteStatusOwner, sqliteStatusPolicy], [sqliteResultOwner, sqliteResultPolicy]] as const) {
    assert(steps.indexOf(owner) < steps.indexOf(policy) && steps.indexOf(policy) < steps.indexOf(sqlite));
    assert.equal(allowsStep(policy), true);
    assert.equal(allowsStep(policy, {blocked: 'sqlite-capture'}), false);
    assert.equal(allowsStep(policy, {cancelled: true}), false);
    assert.equal(allowsStep(policy, {version: '0.0.2'}), false);
    assert.equal(allows({blocked: policy.id}), false);
  }
  assert.equal(allowsStep(sqlite, {blocked: 'sqlite-capture'}), true);
  assert.equal(allowsStep(sqlite, {blocked: 'sqlite-capture', blockedOutcome: 'skipped'}), false);
  assert.equal(allowsStep(sqlite, {version: '0.0.2', blocked: 'sqlite-capture'}), false);
  assert.equal(allows({blocked: 'sqlite-capture'}), false);
  for (const profileStatus of ['', 'incomplete', 'failed']) assert.equal(allows({profileStatus}), false, profileStatus);
  assert.equal(allows({blocked: 'sqlite-owner-replay'}), false);
  assert.equal(allowsStep(sqlite, {blocked: 'sqlite-owner-replay'}), true);
  assert.equal(allowsStep(sqlite, {cancelled: true}), false);
  assert.equal(allows(), true);
  for (const id of prerequisites) assert.equal(allows({blocked: id}), false, id);
  assert.equal(allows({cancelled: true}), false);
  assert.equal(allows({version: '0.0.2', blocked: 'public-history'}), true);
  assert.equal(allows({version: '0.0.2', profileStatus: ''}), true);
  assert.equal(short['timeout-minutes'], 5);
  assert.equal(spawnSync('bash', ['-n'], {input: short.run}).status, 0);
  assert.match(short.run, /for operation in warm-select warm-result cold-existing first-init; do/u);
  assert.match(short.run, /--mode diagnostic --load isolated --release-preflight/u);
  assert.match(short.run, /--output "\$PYTHON_RC\/public-short\/\$operation"/u);
  assert.match(collect.run, /--mode final --load isolated/u);

  const check = short.run.split("<<'JS'\n")[1].split('\nJS\n')[0];
  const root = mkdtempSync(join(tmpdir(), 'actql-python-release-short-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const python = join(root, 'consumer', 'venv', 'bin', 'python');
  mkdirSync(dirname(python), {recursive: true});
  writeFileSync(python, '#!/bin/sh\nprintf "%s\\n" "$@"\nif [ "$5" = "$FAIL_OPERATION" ]; then exit 17; fi\n', {mode: 0o700});
  for (const [step, args] of [[sqliteResultPolicy, []], [sqliteStatusPolicy, ['--operation', 'warm-status']]] as const) {
    const policy = run(step, {}, {PYTHON_RC: root});
    assert.equal(policy.status, 0, policy.stderr);
    assert.deepEqual(policy.stdout.trimEnd().split('\n'),
      ['-I', '-B', 'scripts/collect-python-result-policy.py', ...args, '--staging', join(root, 'staging.json')]);
  }
  writeFileSync(join(root, 'consumer.json'), JSON.stringify({sitePackages: join(root, 'site')}));
  const captureArgs = ['-E', '-s', '-B', 'scripts/collect-python-sqlite-controls.py', '--source', 'a'.repeat(40),
    '--manifest', join(root, 'packages/cohort/cohort.json'), '--consumer', join(root, 'site'),
    '--output', join(root, 'sqlite-controls')];
  for (const version of ['0.0.2', '0.0.3']) {
    const captured = run(sqliteCapture, {}, {PYTHON_RC: root, SELECTED_VERSION: version, SELECTED_SOURCE: 'a'.repeat(40)});
    assert.equal(captured.status, 0, captured.stderr);
    assert.deepEqual(captured.stdout.trimEnd().split('\n'), version === '0.0.3' ? [...captureArgs, '--owned-status-only'] : captureArgs);
  }
  const invoked = spawnSync('bash', ['-e'], {input: sqliteOwner.run, encoding: 'utf8',
    env: {...process.env, PYTHON_RC: root}});
  assert.equal(invoked.status, 0, invoked.stderr);
  const freshSql = JSON.parse(readFileSync(new URL('./fixtures/python-ordinary-operation-cases.json', import.meta.url), 'utf8'));
  const expectedFresh = ['warm-select', ...Object.keys(freshSql.queries)].flatMap(operation => [
    '-I', '-B', 'scripts/collect-python-sqlite-owner-replay.py', '--operation', operation, '--staging',
    join(root, 'staging.json'), '--output', join(root, 'sqlite-controls', operation, 'physical-owner-replay.json')]);
  assert.deepEqual(invoked.stdout.trimEnd().split('\n'), expectedFresh);
  const failedFresh = spawnSync('bash', ['-e'], {input: sqliteOwner.run, encoding: 'utf8',
    env: {...process.env, PYTHON_RC: root, FAIL_OPERATION: 'warm-join'}});
  assert.equal(failedFresh.status, 17);
  assert.deepEqual(failedFresh.stdout.trimEnd().split('\n'), expectedFresh);
  const invokedStatus = spawnSync('bash', ['-e'], {input: sqliteStatusOwner.run, encoding: 'utf8',
    env: {...process.env, PYTHON_RC: root}});
  assert.equal(invokedStatus.status, 0, invokedStatus.stderr);
  assert.deepEqual(invokedStatus.stdout.trimEnd().split('\n'), ['-I', '-B', 'scripts/collect-python-sqlite-owner-replay.py',
    '--operation', 'warm-status', '--sample-matched-status', '--staging', join(root, 'staging.json'), '--output',
    join(root, 'sqlite-controls/warm-status/physical-owner-replay.json')]);
  const runStatus = (outcome: string) => run(sqliteStatusOwner, {steps: {'sqlite-capture': {outcome}}}, {PYTHON_RC: root});
  assert.equal(runStatus('failure').stdout, invokedStatus.stdout);
  assert.notEqual(runStatus('success').status, 0, 'Formal status collection requires the original observation');
  const selectedStatus = {sourceSha: 'a'.repeat(40), cohortSha256: 'b'.repeat(64), interpreter: python};
  const observedStatus = {...selectedStatus, kind: 'ordinary-python-sqlite-owned-status-envelope',
    original: {status: 'succeeded'}, acceptanceEligible: false};
  const statusPath = join(root, 'sqlite-controls', 'warm-status', 'observation.json');
  mkdirSync(dirname(statusPath), {recursive: true});
  writeFileSync(join(root, 'staging.json'), JSON.stringify({sourceSha: selectedStatus.sourceSha,
    python: {manifestSha256: selectedStatus.cohortSha256, interpreter: python}}));
  writeFileSync(statusPath, JSON.stringify({...observedStatus, interpreter: '/foreign/python'}));
  assert.notEqual(runStatus('success').status, 0, 'Formal status collection refuses a foreign interpreter');
  writeFileSync(statusPath, JSON.stringify(observedStatus));
  assert.equal(runStatus('failure').stdout, invokedStatus.stdout);
  const releaseStatus = runStatus('success');
  assert.equal(releaseStatus.status, 0, releaseStatus.stderr);
  const releaseArgs = invokedStatus.stdout.trimEnd().split('\n');
  releaseArgs.splice(6, 0, '--release-status-control');
  assert.deepEqual(releaseStatus.stdout.trimEnd().split('\n'), releaseArgs);
  const runResult = (outcome: string) => run(sqliteResultOwner, {steps: {'sqlite-capture': {outcome}}}, {PYTHON_RC: root});
  const invokedResult = runResult('failure');
  assert.equal(invokedResult.status, 0, invokedResult.stderr);
  const resultArgs = ['-I', '-B', 'scripts/collect-python-sqlite-owner-replay.py',
    '--operation', 'warm-result', '--staging', join(root, 'staging.json'), '--output',
    join(root, 'sqlite-controls/warm-result/physical-owner-replay.json')];
  assert.deepEqual(invokedResult.stdout.trimEnd().split('\n'), resultArgs);
  const releaseResult = runResult('success');
  assert.equal(releaseResult.status, 0, releaseResult.stderr);
  resultArgs.splice(5, 0, '--release-result-population');
  assert.deepEqual(releaseResult.stdout.trimEnd().split('\n'), resultArgs);
  assert(action(jobs['python-ordinary'], 'upload-artifact').with.path.includes('/warm-*/physical-owner-replay.json'));
  assert(action(jobs['python-ordinary'], 'upload-artifact').with.path.includes('/sqlite-controls/collection-start.json'));
  for (const step of [sqliteCapture, sqliteOwner, sqliteStatusOwner, sqliteResultOwner, sqlite]) {
    assert.equal(spawnSync('bash', ['-n'], {input: step.run}).status, 0);
  }
  const sourceSha = 'a'.repeat(40), cohortSha256 = 'b'.repeat(64), result = 'c'.repeat(64);
  writeFileSync(join(root, 'staging.json'), JSON.stringify({sourceSha, python: {manifestSha256: cohortSha256}}));
  for (const operation of ['warm-select', 'warm-result', 'cold-existing', 'first-init']) {
    const directory = join(root, 'public-short', operation);
    mkdirSync(directory, {recursive: true});
    const wallNs = expectedPythonLimits(operation).maxMs * 1_000_000;
    type ShortSample = {completed: boolean; verified: boolean; actualSha256: string; wallNs: number};
    type ShortSeries = {samples: ShortSample[]};
    type ShortReport = {protocol: {releasePreflight?: boolean}; cleanup: {closed: boolean}; cohortSha256: string};
    type ShortMutation = (report: ShortReport, series: ShortSeries) => void;
    const run = (mutant?: ShortMutation) => {
      const sample = {completed: true, verified: true, actualSha256: result, wallNs};
      const series = {operation, mode: 'diagnostic', profiled: false, load: 'isolated', stoppedEarly: false,
        samples: [sample, {...sample}, {...sample}]};
      const report = {sourceSha, cohortSha256, executionPath: 'python-sdk',
        protocol: {releasePreflight: true}, latency: [series],
        functional: {rows: [{operation, completed: true, expectedSha256: result, actualSha256: result}]},
        cleanup: {closed: true}, installedPayloadsUnchanged: true};
      mutant?.(report, series);
      writeFileSync(join(directory, 'measurements.json'), JSON.stringify(report));
      return spawnSync(process.execPath, ['--input-type=module', '-', root, operation],
        {cwd: fileURLToPath(new URL('../', import.meta.url)), input: check, encoding: 'utf8',
          env: {...process.env, SELECTED_SOURCE: sourceSha}, timeout: 10_000});
    };
    const passed = run();
    assert.equal(passed.status, 0, passed.stderr);
    const invalidMeasurements: [mutant: ShortMutation, pattern: RegExp][] = [
      [(_report, series) => {series.samples[2].wallNs++;}, /exceeds .* ms/u],
      [(_report, series) => {series.samples.pop();}, /Incomplete short public operation/u],
      [(report) => {delete report.protocol.releasePreflight;}, /Incomplete short public operation/u],
      [(report) => {report.cleanup.closed = false;}, /Incomplete short public operation/u],
      [(report) => {report.cohortSha256 = 'd'.repeat(64);}, /Foreign short public operation/u],
      [(_report, series) => {series.samples[0].verified = false;}, /Incomplete short public sample/u],
    ];
    for (const [mutant, pattern] of invalidMeasurements) {
      const refused = run(mutant);
      assert.equal(refused.status, 1, refused.stderr);
      assert.match(refused.stderr, pattern);
    }
  }
});

test('mandatory and supplemental ordinary parity resolve the same original #13 SQL and ordered oracle', async () => {
  const required = await readOrdinaryParityCases();
  assert.deepEqual(required.map(item => item.value.id), [
    'source-free-named-integer-result', 'source-free-named-numeric-domains', 'compat-13',
  ]);
  const original = required.at(-1);
  assert(original?.original);
  assert.deepEqual(await readOrdinaryParityCases('compat-13'), [original]);
  assert.deepEqual(original.original, {
    id: 'compat-13', originalId: 13,
    corpusSha256: createHash('sha256').update(readFileSync(
      new URL('./fixtures/ordinary-parity-compatibility-corpus.json', import.meta.url))).digest('hex'),
    sqlSha256: 'c23091114b8ca4171421d5c41f2899bc8d2ca437fe83cc09cd06b619ed393dde',
  });
  assert.equal(createHash('sha256').update(original.value.text).digest('hex'), original.original.sqlSha256);
  assert.deepEqual(original.value.expected, {
    status: 'succeeded', resultName: 'answer',
    columns: [{name: 'n', contract: {type: 'number', nullable: false}}],
    rows: [{n: 1}, {n: 3}],
  });
  assert.equal(createHash('sha256').update(original.bytes).digest('hex'), original.digest);
  await assert.rejects(readOrdinaryParityCases('compat-00'), /Unknown original parity case/u);
  await assert.rejects(readOrdinaryParityCases('compat-73'), /no admitted ordered row and schema oracle/u);
});

test('the actual SQLite freeze step retains missing controls but admits only a passed chronological profile', t => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'actql-rc-sqlite-readiness-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const step = scriptedStep(jobs['python-ordinary'].steps.find(value => value.id === 'sqlite'));
  const bin = join(root, 'bin');
  mkdirSync(bin);
  writeFileSync(join(bin, 'node'), `#!${process.execPath}
    const args = process.argv.slice(2);
    require('node:assert/strict').equal(args[1], '--freeze-python-sqlite-profile');
    require('node:assert/strict').equal(args.at(-2), '--output');
    require('node:fs').writeFileSync(args.at(-1), process.env.PROFILE_FIXTURE);`, {mode: 0o755});
  const systemPython = spawnSync('python3', ['-I', '-B', '-c', 'import sys; print(sys.executable)'], {encoding: 'utf8'});
  assert.equal(systemPython.status, 0, systemPython.stderr);
  const identity = {sourceSha: 'e'.repeat(40), platform: 'darwin-arm64', cohortSha256: 'f'.repeat(64)};
  for (const [label, capture, status, control, accepted] of [
    ['matched', 'success', 'passed', 'same', true],
    ['incomplete-modern', 'failure', 'incomplete', 'missing', true],
    ['incomplete-collected', 'success', 'incomplete', 'same', true],
    ['false-ready', 'failure', 'passed', 'missing', false],
    ['missing-collection', 'success', 'passed', 'missing', false],
    ['changed-collection', 'success', 'passed', 'changed', false],
    ['owner-measured', 'success', 'incomplete', 'physical', true],
    ['owner-v14', 'success', 'incomplete', 'physical', true],
    ['owner-v15', 'success', 'incomplete', 'physical', true],
    ['owner-v15-changed-receipt', 'success', 'incomplete', 'changed-fresh-receipt', false],
    ['owner-v16', 'success', 'incomplete', 'physical', true],
    ['owner-v16-changed-receipt', 'success', 'incomplete', 'changed-fresh-receipt', false],
    ['owner-v17', 'success', 'incomplete', 'physical', false],
    ['owner-without-fresh', 'success', 'incomplete', 'no-fresh', true],
    ['owner-without-fresh-claimed-pass', 'success', 'passed', 'no-fresh', false],
    ['owner-unordered-fresh', 'success', 'incomplete', 'unordered-fresh', false],
    ['owner-changed-fresh-receipt', 'success', 'incomplete', 'changed-fresh-receipt', false],
    ['owner-without-status', 'success', 'incomplete', 'no-status', true],
    ['owner-without-result', 'success', 'incomplete', 'no-result', true],
    ['owner-without-result-claimed-pass', 'success', 'passed', 'no-result', false],
    ['owner-result-before-status', 'success', 'incomplete', 'unordered-result', false],
    ['owner-changed-result-receipt', 'success', 'incomplete', 'changed-result-receipt', false],
    ['owner-changed-result-observation', 'success', 'incomplete', 'changed-result-body', false],
    ['owner-failed-claimed-pass', 'success', 'passed', 'failed-result', false],
    ['owner-without-start', 'success', 'incomplete', 'no-start', false],
    ['owner-foreign-start', 'success', 'incomplete', 'foreign-start', false],
    ['owner-earlier-child', 'success', 'incomplete', 'earlier-child', false],
    ['owner-future-child', 'success', 'incomplete', 'future-child', false],
    ['owner-different-child', 'success', 'incomplete', 'different-child', false],
    ['owner-changed-body', 'success', 'incomplete', 'changed-body', false],
  ] as const) {
    const owner = label.startsWith('owner-');
    const candidate = join(root, label), python = join(candidate, 'consumer/venv/bin/python');
    const controls = join(candidate, 'sqlite-controls');
    mkdirSync(dirname(python), {recursive: true});
    mkdirSync(controls);
    symlinkSync(systemPython.stdout.trim(), python);
    const interpreter = spawnSync(python, ['-I', '-B', '-c', 'import sys; print(sys.executable)'], {encoding: 'utf8'});
    assert.equal(interpreter.status, 0, interpreter.stderr);
    const executable = interpreter.stdout.trim();
    const controlFiles: Record<string, {format: string; observationSha256: string; receiptSha256: string}> = {};
    const profile = {purpose: 'python-sqlite-comparison-profile', ...identity, status,
      missing: status === 'passed' ? [] : ['required same-run work'], failures: [], controlFiles};
    const clocks = {interpreter: executable, clock: 'python.perf_counter_ns'};
    let startBytes: string | undefined;
    if (owner) {
      const startedNs = 100;
      startBytes = JSON.stringify({purpose: 'python-sqlite-control-collection-start', ...identity, ...clocks, startedNs,
        ...(control === 'foreign-start' ? {interpreter: '/foreign/python'} : {})});
      if (control !== 'no-start') writeFileSync(join(controls, 'collection-start.json'), startBytes);
      assert.deepEqual(pythonFreshSqliteOperations, ['warm-select', 'warm-join', 'warm-decimal-sum', 'warm-union',
        'warm-parameters', 'warm-unicode']);
      for (const [index, operation] of pythonFreshSqliteOperations.entries()) {
        if (control === 'no-fresh' && index === 0) continue;
        mkdirSync(join(controls, operation));
        const receiptText = JSON.stringify({purpose: 'release-control', operation});
        const receiptSha256 = createHash('sha256').update(receiptText).digest('hex');
        const freshVersion = Number(/^owner-v(\d+)/u.exec(label)?.[1] ?? '8');
        const body = JSON.stringify({matchedFreshControl: {kind: `ordinary-python-sqlite-fresh-owner-control/${freshVersion}`,
          receiptText, wait: {pid: 225 + index, code: 0, executable, clock: clocks.clock,
            receiptSha256: control === 'changed-fresh-receipt' && index === 0 ? 'b'.repeat(64) : receiptSha256,
            startedNs: control === 'unordered-fresh' && index === 1 ? '101' : String(101 + index * 2),
            endedNs: String(102 + index * 2)}}});
        profile.controlFiles[operation] = {format: 'physical-owner-fresh',
          observationSha256: createHash('sha256').update(body).digest('hex'), receiptSha256};
        writeFileSync(join(controls, operation, 'physical-owner-replay.json'), body);
      }
      if (control !== 'no-status') {
        mkdirSync(join(controls, 'warm-status'));
        const receiptText = JSON.stringify({purpose: 'release-control'});
        const receiptSha256 = createHash('sha256').update(receiptText).digest('hex');
        const body = JSON.stringify({matchedStatusControl: {kind: 'ordinary-python-needed-sqlite-status-control/2', receiptText,
          wait: {pid: 200, code: 0, executable: executable, clock: clocks.clock, receiptSha256,
            startedNs: control === 'earlier-child' ? '99' : '130',
            endedNs: control === 'future-child' ? '1000000000000000000' : '131'}}});
        profile.controlFiles['warm-status'] = {format: 'physical-owner-status',
          observationSha256: createHash('sha256').update(body).digest('hex'),
          receiptSha256: control === 'different-child' ? 'b'.repeat(64) : receiptSha256};
        writeFileSync(join(controls, 'warm-status/physical-owner-replay.json'), control === 'changed-body' ? body + '\n' : body);
      }
      if (control !== 'no-result') {
        mkdirSync(join(controls, 'warm-result'));
        const receiptText = JSON.stringify({kind: 'ordinary-python-sqlite-result-child/5', purpose: 'release-control'});
        const receiptSha256 = createHash('sha256').update(receiptText).digest('hex');
        const body = JSON.stringify({matchedResultControl: {kind: 'ordinary-python-sqlite-result-control/1',
          receiptText, wait: {pid: 201, code: 0, executable, clock: clocks.clock,
            receiptSha256: control === 'changed-result-receipt' ? 'b'.repeat(64) : receiptSha256,
            startedNs: control === 'unordered-result' ? '130' : '132', endedNs: '133'}}});
        profile.controlFiles['warm-result'] = {format: 'physical-owner-result',
          observationSha256: createHash('sha256').update(body).digest('hex'), receiptSha256};
        writeFileSync(join(controls, 'warm-result/physical-owner-replay.json'), control === 'changed-result-body' ? body + '\n' : body);
      }
    }
    const collection = {purpose: 'python-sqlite-control-collection', ...identity,
      ...clocks, startedNs: 1, completedNs: 2,
      controlFiles: control === 'changed' ? {foreign: {}} : profile.controlFiles};
    const collectionFile = join(controls, 'collection.json');
    if (!owner && control !== 'missing') writeFileSync(collectionFile, JSON.stringify(collection));
    const outputs = join(candidate, 'github-output');
    const steps = {'sqlite-capture': {outcome: capture}, 'sqlite-owner-replay': {outcome: 'success'},
      'sqlite-status-owner-replay': {outcome: 'success'},
      'sqlite-result-owner-replay': {outcome: control === 'failed-result' ? 'failure' : 'success'}};
    const child = run(step, {steps}, {
      PATH: `${bin}:${process.env.PATH}`, PYTHON_RC: candidate, SELECTED_PLATFORM: identity.platform,
      SELECTED_VERSION: owner || capture === 'failure' ? '0.0.3' : '0.0.2',
      PROFILE_FIXTURE: JSON.stringify(profile), GITHUB_OUTPUT: outputs,
    });
    assert.equal(child.status === 0, accepted, `${label}: ${child.stderr}`);
    const digest = createHash('sha256').update(JSON.stringify(profile)).digest('hex');
    const freeze = join(candidate, 'sqlite-profile-freeze.json');
    assert.equal(readFileSync(join(candidate, 'sqlite-profile.json'), 'utf8'), JSON.stringify(profile));
    if (accepted) {
      assert.equal(readFileSync(outputs, 'utf8'), `profile-sha256=${digest}\nprofile-status=${status}\n`);
    } else {
      assert.equal(existsSync(outputs), false, label);
    }
    const collectionPresent = accepted && capture === 'success' && !['no-fresh', 'no-status', 'no-result'].includes(control);
    if (collectionPresent) {
      const original = JSON.parse(readFileSync(freeze, 'utf8'));
      assert.equal(original.profileSha256, digest);
      assert.equal(original.interpreter, executable);
      const retained = readFileSync(collectionFile);
      const measured = JSON.parse(retained.toString('utf8'));
      assert.equal(original.collectionSha256, createHash('sha256').update(retained).digest('hex'));
      assert(original.frozenNs >= measured.completedNs);
      if (owner) {
        assert(startBytes !== undefined);
        assert.equal(measured.startedNs, 100);
        assert(measured.completedNs >= 133);
        assert.equal(measured.startSha256, createHash('sha256').update(startBytes).digest('hex'));
        assert.deepEqual(measured.controlFiles, profile.controlFiles);
      }
    } else assert.equal(existsSync(freeze), false, label);
    if (owner && !collectionPresent) assert.equal(existsSync(collectionFile), false, label);
  }
});

test('the final RC binds both platform originals and refuses a passed label without real Gate B inputs', async t => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'actql-rc-python-pair-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const source = spawnSync('git', ['rev-parse', 'HEAD'], {encoding: 'utf8', timeout: 5000}).stdout.trim();
  assert.match(source, /^[a-f0-9]{40}$/u);
  const platforms = ['linux-x64', 'darwin-arm64'] as const, packageVersion = '0.0.3';
  type Platform = (typeof platforms)[number];
  const selection = {runId: '456', attempt: '2',
    'linux-x64': {artifactId: '100', producerJob: 'python-wheels (linux-x64, ubuntu-24.04)'},
    'darwin-arm64': {artifactId: '101', producerJob: 'python-wheels (darwin-arm64, macos-15)'}};
  const node = '1'.repeat(64), native = '2'.repeat(64), module = '3'.repeat(64);
  const artifactRoot = join(root, 'python-release-pair');
  const operations = pythonMeasuredOrder;
  const parityCases = await readOrdinaryParityCases();
  const modelCohort = (platform: Platform) => ({source_sha: source, platform, package_version: packageVersion, core_abi: 91,
    module_sha256: module, image_sha256: (platform === platforms[0] ? '6' : '7').repeat(64),
    engine_recipe_sha256: (platform === platforms[0] ? '8' : '9').repeat(64)});
  const runtimePins = Object.fromEntries(platforms.map(platform => [platform, createHash('sha256')
    .update(JSON.stringify(pythonModelManifestFixture(modelCohort(platform)).installed) + '\n').digest('hex')]));
  const originalSdk = retainSdkBindingFixture(root, source, packageVersion, runtimePins);
  const wheelPins = (platform: Platform) => [
    facadeWheel,
    originalSdk.wheel,
    {distribution: 'actql-local-runtime', bytes: 30, sha256: (platform === platforms[0] ? 'c' : 'd').repeat(64),
      file: 'actql_local_runtime-0.0.3-py3-none-' +
        (platform === platforms[0] ? 'manylinux_2_28_x86_64' : 'macosx_11_0_arm64') + '.whl'},
  ];
  const lockedTransport = await readLockedClientTransport();
  const nodeTransport = {name: 'undici', version: lockedTransport.specifier.slice('undici@'.length),
    file: lockedTransport.file, integrity: lockedTransport.integrity};
  type Ref = {namespaceId: string; authorityScopeCid: string; runDefinitionCid: string};
  type ParityCommand = {pid: number; code: number; signal: null; command: string; args: string[];
    startedAt?: string; endedAt: string; stdout: string; stderr?: string; stdinFailure?: string;
    close?: {pid: number; aliveAfterClose: boolean; scopedStateFd0: boolean; descriptorCount?: number;
      exitCode?: number; stdout?: string; stderr?: string; command?: string[]};
    closeObservationAcknowledged?: boolean};
  type ParityDescription = {ref: Ref; resultName: string; columns: {contract: {type: string}}[];
    resultArtifactCid: string; resultDefinitionCid: string; resultSchemaCid: string};
  type ParityObserved = {ref: Ref; originalDeliveryRecovered: boolean; description?: ParityDescription};
  type ParityEvidence = {fixtureSha256: string; originalCorpusCase?: {sqlSha256: string};
    observed: ParityObserved[]; commands: ParityCommand[]; sinkOutputs?: Record<string, string>;
    native: {savedNativePid: number; savedPid: number; originalDelivery: {receipt: {result_delivery_receipt_cid: string}};
      verification: {sha256: string; receipt_cids: string[]}}};
  type Clock = {startedNs: number; endedNs: number; wallNs: number};
  type Gate = {status: string; failures: string[]; missing: string[]};
  type Sample = {iteration: number; wallNs: number; cpuUserUs: number; cpuSystemUs: number};
  type TimingSample = Sample & {completed: boolean; verified: boolean};
  type MeasurementGate = Gate & {target: ReturnType<typeof expectedPythonLimits>;
    summary: {count: number; medianMs: number; p95Ms: number; maxMs: number};
    warmSampleStream?: {streamSha256: string}; warmProcessReceipts?: object; coldProcessReceipts?: object};
  type ProfileOperation = {acceptanceEligible: boolean; observationSha256: string; ratio: number; noise: string;
    noiseMs: number; medianMs: number; p95Ms: number};
  type ControlPin = {observationSha256: string; receiptSha256: string; format?: string};
  type Changes = HistoryMutation & NonNullable<Parameters<typeof retainSharedWheelFixture>[6]> & {
    changedSdkWheel?: boolean; changedModelOriginal?: boolean;
    wheel?: Partial<ReturnType<typeof modelCohort>> & {wheels?: FixtureWheel[]};
    producer?: Record<string, unknown>; archive?: Record<string, unknown>;
    acceptance?: Record<string, unknown>; consumer?: Record<string, unknown>;
    stagedPython?: Record<string, unknown>; parity?: Record<string, unknown>;
    changeProducerPip?: (report: ReturnType<typeof orderedProducerPipReport>) => void;
    changeConsumerPip?: (report: ReturnType<typeof pythonPipReport>) => void;
    changeOrderedPhases?: NonNullable<Parameters<typeof retainOrderedProducerFixture>[2]>;
    changeParityReceipt?: (receipt: ParityEvidence) => void; changeTypedParityReceipt?: (receipt: ParityEvidence) => void;
    changeParityCorpus?: (cases: Record<string, ParityEvidence>) => void;
    measurementOrder?: string[]; changeMeasurementSamples?: (operation: string, samples: TimingSample[]) => void;
    timingWait?: (operation: string, label: string, clock: Omit<Clock, 'wallNs'>) => Partial<Clock>;
    changeGates?: (gates: Record<string, MeasurementGate>) => void;
    physicalFreshFormat?: boolean; foreignFreshCohort?: boolean; physicalFreshReceiptSha256?: string;
    physicalResultFormat?: boolean; changedResultReceipt?: boolean; physicalResultReceiptSha256?: string;
    physicalStatusFormat?: string; physicalStatusReceiptSha256?: string; statusObservation?: string;
    changeSqliteSamples?: (operation: string, samples: Sample[]) => void;
    changeSqliteOperations?: (operations: Record<string, ProfileOperation>) => void;
    foreignCollectionStart?: boolean; missingCollectionStart?: boolean; changedCollectionStart?: boolean;
    sqliteProfile?: Record<string, unknown>; collectedFiles?: Record<string, ControlPin>; collection?: Record<string, unknown>;
    freeze?: Record<string, unknown>; diagnosticWait?: (name: string, clock: Clock) => Partial<Clock>;
    changeDiagnosticGates?: (gates: Record<string, Gate & {publicSavedStream?: object; savedRunHistory?: object;
      diagnosticProcesses?: object; reopenDiagnostic?: object}>) => void;
    performance?: Record<string, unknown>;
  };
  const writePlatform = (platform: Platform, changes: Changes = {}) => {
    const directory = join(artifactRoot, platform);
    const linux = platform === 'linux-x64', archiveSha256 = (linux ? '4' : '5').repeat(64);
    const write: WriteFixture = (relative, value) => {
      const path = join(directory, relative);
      const body = Buffer.from(JSON.stringify(value) + '\n');
      writeFileSync(path, body);
      return createHash('sha256').update(body).digest('hex');
    };
    for (const name of ['packages/cohort', 'packages/artifact', 'packages/model-crypto', 'consumer', 'parity']) {
      mkdirSync(join(directory, name), {recursive: true});
    }
    const sdk = retainSdkBindingFixture(directory, source, packageVersion, runtimePins);
    if (changes.changedSdkWheel) writeFileSync(join(directory, 'packages/cohort/wheels', sdk.wheel.file),
      storedZip({'other.json': '{}'}));
    const wheelManifest = {...modelCohort(platform), wheels: wheelPins(platform), ...changes.wheel};
    const modelRuntime = retainPythonModelFixture(write, wheelManifest,
      wheelManifest.wheels.find(wheel => wheel.distribution === 'actql-local-runtime') ?? wheelPins(platform)[2]);
    if (changes.changedModelOriginal) write('packages/model-crypto/producer.json', {target: 'linux-x64'});
    const python = write('packages/cohort/cohort.json', wheelManifest);
    const runtime = {moduleSha256: wheelManifest.module_sha256, imageSha256: wheelManifest.image_sha256};
    write('producer.json', {adapter: 'python', eventHeadSha: source, runId: selection.runId, attempt: 2,
      artifactId: selection[platform].artifactId, artifactDigest: 'sha256:' + archiveSha256,
      artifactName: `python-wheel-acceptance-${platform}-${selection.runId}-2`,
      producerJob: selection[platform].producerJob, producerJobId: linux ? 201 : 202,
      repository: 'actql/actql', ...changes.producer});
    const producerPip = orderedProducerPipReport(wheelManifest.wheels, packageVersion, platform);
    changes.changeProducerPip?.(producerPip);
    const producerReportSha256 = write('packages/pip-report.json', producerPip);
    const {receipt, steps, digest: producerOrderedAcceptanceSha256} =
      retainOrderedProducerFixture(directory, platform, changes.changeOrderedPhases);
    const producerAcceptanceSha256 = write('packages/acceptance.json', {source_sha: source,
      platform, package_version: packageVersion, cohort_sha256: python, steps,
      context_close: true, separate_process_saved: true, ordinary_ordered_python: receipt,
      normal_wheel_install: true, public_local_accepted: true, ...changes.acceptance});
    write('archive.json', {sourceSha: source, platform, archiveSha256, manifestSha256: python,
      producerReportSha256, producerAcceptanceSha256, producerOrderedAcceptanceSha256, modelRuntime, sdkRuntimeBinding: sdk.witness,
      sharedWheelOriginal: retainSharedWheelFixture(directory, write, source, sdk, selection.runId, selection.attempt, changes),
      sdkProducerAudits: sdk.producerAudits, ...changes.archive});
    const consumerPip = pythonPipReport(wheelManifest.wheels, packageVersion, platform, '/consumer/ordinary/wheels');
    changes.changeConsumerPip?.(consumerPip);
    const consumerReportSha256 = write('consumer/pip-report.json', consumerPip);
    const venv = '/producer/consumer/venv', sitePackages = venv + '/lib/python3.12/site-packages';
    const interpreter = venv + '/bin/python', parityRoot = '/producer/parity';
    const interpreterIdentity = {python: '3.12.10', pythonExecutableSha256: (linux ? 'a' : 'b').repeat(64)};
    const installation = {producerReportSha256, consumerReportSha256, venv, sitePackages,
      interpreterIdentity, audit: {sdk_runtime_binding: sdk.witness}, ...changes.consumer};
    write('consumer.json', installation);
    retainPublicHistoryFixture(directory, write, installation, source, platform, packageVersion, python, changes);
    const manifests = {node, native, python};
    write('staging.json', {sourceSha: source, node: {manifestSha256: node}, native: {manifestSha256: native},
      python: {manifestSha256: python, packageVersion, runtime, interpreter, interpreterIdentity, consumer: sitePackages, ...changes.stagedPython}});
    const cases = Object.fromEntries(parityCases.map(({value: fixture, digest: fixtureSha256, original: originalCorpusCase},
        caseIndex) => {
      const caseRoot = join(parityRoot, fixture.id);
      const fields = fixture.expected;
      const original = {namespaceId: 'original', authorityScopeCid: 'sha256:' + 'a'.repeat(64),
        runDefinitionCid: 'sha256:' + (caseIndex === 0 ? 'b' : 'f').repeat(64)};
      const cid = (digit: string) => 'sha256:' + digit.repeat(64);
      const sink = Buffer.from(fields.rows.map(row => JSON.stringify(row) + '\n').join(''));
      const sinkDigest = createHash('sha256').update(sink).digest('hex');
      const deliveryReceipt = (digit: string) => ({version: 'actql-result-delivery-receipt/0.1',
        run_definition_cid: original.runDefinitionCid, result_artifact_cid: cid('2'), result_manifest_cid: cid('3'),
        result_name: 'answer', invocation_cid: cid('4'), authorization_context_cid: cid('5'),
        egress_admission_cid: cid('6'), serialization_contract_cid: cid('7'),
        result_delivery_receipt_cid: cid(digit), delivered_byte_count: sink.length, delivered_sha256: sinkDigest});
      const delivery = (runtime: string, phase: string, index: number) => {
        const receipt = deliveryReceipt(index === 0 ? '8' : '9');
        const when = '2026-11-25T00:00:00.000Z';
        return {kind: 'found', attempt: {version: 'actql-delivery-attempt/0.1', attempt_id: runtime + '-' + phase,
          delivery_attempt_cid: cid(index === 0 ? 'd' : 'e'), requested_at: when, result_name: 'answer',
          run_definition_cid: original.runDefinitionCid, result_artifact_cid: receipt.result_artifact_cid,
          result_manifest_cid: receipt.result_manifest_cid, result_read_grant_cid: cid('a'),
          serialization_contract_cid: receipt.serialization_contract_cid},
        record: {version: 'actql-delivery-record/0.1', observed_at: when, sequence: 1, state: 'succeeded',
          exposure: 'exact', delivery_attempt_cid: cid(index === 0 ? 'd' : 'e'), delivery_record_cid: cid('b'),
          prior_record_cid: cid('c'), cleanup_owner_cids: [], confirmed_byte_count: sink.length,
          delivered_sha256: sinkDigest, result_delivery_receipt_cid: receipt.result_delivery_receipt_cid},
        hostReleaseReceipt: receipt};
      };
      const observed = ['node', 'python-sync', 'python-async'].flatMap((runtime, i) =>
        ['run', 'saved'].map((phase, j) => ({stage: 'observed', runtime, phase, pid: 100 + caseIndex * 300 + i * 2 + j, ref: original,
          fixtureSha256, caseId: fixture.id, status: fields.status, resultName: fields.resultName,
          rows: fields.rows, readerComplete: true, submissionCalls: j === 0 ? 1 : 0,
          originalDeliveryRecovered: j === 1, delivery: delivery(runtime, phase, j),
          ...(runtime === 'node' && fields.columns ? {description: {
            ref: original, resultName: fields.resultName, columns: structuredClone(fields.columns) as ParityDescription['columns'],
            resultArtifactCid: cid('2'), resultDefinitionCid: cid('a'), resultSchemaCid: cid('b'),
          }} : {}),
        })));
      const nativeDelivery = (name: string, digit: string) => {
        const receipt = deliveryReceipt(digit);
        return {run_id: original.runDefinitionCid, status: 'delivered',
          request: {result: 'answer', result_cid: receipt.result_artifact_cid, format: 'jsonl',
            path: join(caseRoot, 'native-state', name)}, receipt};
      };
      const nativePid = 200 + caseIndex * 300;
      const nativeObservation = {ref: original.runDefinitionCid, status: 'succeeded', resultName: fields.resultName, rows: fields.rows,
        producerPid: nativePid, savedPid: nativePid + 1, deliveryStatus: 'delivered', scopedOwnerReopen: true,
        producerNativePid: nativePid + 3, savedNativePid: nativePid + 4,
        originalDelivery: nativeDelivery('rows.jsonl', '8'), savedDelivery: nativeDelivery('saved.jsonl', '9'),
        verification: {verified: true, byte_count: sink.length, sha256: sinkDigest, receipt_cids: [cid('9')]}};
      const childClocks = (pid: number) => ({startedAt: new Date(pid * 2000).toISOString(),
        endedAt: new Date(pid * 2000 + 1000).toISOString()});
      const commands: ParityCommand[] = observed.map(value => ({
        pid: value.pid, code: 0, signal: null, ...childClocks(value.pid),
        command: value.runtime === 'node' ? '/toolchain/bin/node' : interpreter,
        args: [...(value.runtime === 'node' ? [parityRoot + '/ordinary-parity-node.mjs']
          : ['-I', '-B', parityRoot + '/ordinary-parity-python.py', value.runtime.slice(7)]),
        value.phase, join(caseRoot, value.runtime), join(caseRoot, 'case.json'), join(caseRoot, value.runtime + '-original.json')],
        stdout: [value, {stage: 'closed', pid: value.pid, clientCloseReturned: true, hostCloseReturned: true},
          {stage: 'close-observation-ack', pid: value.pid}].map(event => JSON.stringify(event)).join('\n') + '\n',
        close: {pid: value.pid, aliveAfterClose: true, scopedStateFd0: true,
          ...(linux ? {descriptorCount: 4} : {exitCode: 1, stdout: '', stderr: '',
            command: ['/usr/sbin/lsof', '-nP', '-a', '-p', String(value.pid), '+D', join(caseRoot, value.runtime), '-F', 'pfn']})},
        closeObservationAcknowledged: true,
      }));
      const launcher = parityRoot + '/node_modules/actql/bin/actql.mjs';
      const nativeResponse = (file: ReturnType<typeof nativeDelivery>) => JSON.stringify({run: {run_id: nativeObservation.ref, status: nativeObservation.status},
        delivery_status: 'delivered', deliveries: [file]});
      const nativeClose = (pid: number) => [
        'ACTQL_NATIVE_TIMINGS ' + JSON.stringify({pid, origin: 'first_hook', overflow: false,
          initializing_drops: 0, invalid_tags: 0, invalid_amounts: 0, clock_failures: 0, stack_overflows: 0}),
        'ACTQL_NATIVE_PHASE ' + JSON.stringify({tag: 5, name: 'close', begins: 1, ends: 1, active: 0, unmatched_end: 0}),
        'ACTQL_NATIVE_LAUNCHER_TIMINGS {"units":"nanoseconds","preparation":1,"child":2,"total":3}', '',
      ].join('\n');
      commands.push({pid: nativePid, code: 0, signal: null, command: launcher, ...childClocks(nativePid), args: ['run', 'query.aql', '--format', 'aql-text',
        '--output', 'rows.jsonl', '--receipt', 'run.json', '--json'],
      stdout: nativeResponse(nativeObservation.originalDelivery), stderr: nativeClose(nativeObservation.producerNativePid)},
      {pid: nativePid + 1, code: 0, signal: null, command: launcher, ...childClocks(nativePid + 1),
        args: ['result', nativeObservation.ref, '--result', 'answer', '--format', 'jsonl', '--output', 'saved.jsonl',
          '--receipt', 'saved-delivery.json', '--json'], stdout: nativeResponse(nativeObservation.savedDelivery),
        stderr: nativeClose(nativeObservation.savedNativePid)},
      {pid: nativePid + 2, code: 0, signal: null, command: launcher, ...childClocks(nativePid + 2),
        args: ['verify', 'output', 'saved-delivery.json', 'saved.jsonl', '--json'],
        stdout: JSON.stringify(nativeObservation.verification)});
      const sinkOutputs = Object.fromEntries([
        ...observed.map(({runtime, phase}) => `${runtime}-original.json.${phase}.jsonl`),
        'native-state/rows.jsonl', 'native-state/saved.jsonl',
      ].map(name => [name, sink.toString('base64')]));
      const evidence: ParityEvidence = {fixtureSha256, ...(originalCorpusCase ? {originalCorpusCase: {...originalCorpusCase}} : {}),
        observed, native: nativeObservation, commands, sinkOutputs};
      if (caseIndex === 0) changes.changeParityReceipt?.(evidence);
      if (caseIndex === 1) changes.changeTypedParityReceipt?.(evidence);
      return [fixture.id, evidence];
    }));
    const parity = {sourceSha: source, selection: 'mandatory', nodePackageKind: 'release',
      valid: true, registryCloseReturned: true, manifests, nodeTransport, cases, ...changes.parity};
    changes.changeParityCorpus?.(cases);
    write('parity/receipt.json', parity);
    const measurementReports: Record<string, string> = {}, diagnosticReports: Record<string, string> = {};
    const gates: Record<string, MeasurementGate> = {};
    const passed = {status: 'passed', failures: [], missing: []};
    let previousWaitEnd = 2_000_000;
    for (const operation of changes.measurementOrder ?? operations) {
      const path = 'measurements/' + operation;
      mkdirSync(join(directory, path), {recursive: true});
      const warm = operation.startsWith('warm-');
      const count = warm ? 100 : 30;
      const samples = Array.from({length: count}, (_, iteration) => ({iteration, completed: true, verified: true,
        wallNs: (iteration === count - 1 ? 8 : iteration >= Math.floor(count * 0.9) ? 7 : 4) * 1e6,
        cpuUserUs: 1, cpuSystemUs: 0}));
      changes.changeMeasurementSamples?.(operation, samples);
      measurementReports[operation] = write(path + '/measurements.json', {sourceSha: source, cohortSha256: python,
        executionPath: 'python-sdk', protocol: {operation, adapter: 'python'},
        latency: [{operation, mode: 'final', profiled: false, load: 'isolated', stoppedEarly: false, samples}]});
      diagnosticReports[operation] = write(path + '/diagnostics.json', {structure: {operation, source, platform}});
      const labels = Array.from({length: warm ? 1 : 30}, (_, index) => String(index));
      if (['cold-existing', 'cold-new-run'].includes(operation)) labels.unshift('seed');
      const receipts = Object.fromEntries(labels.map(label => {
        const startedNs = previousWaitEnd + 1;
        const wallNs = 8000, endedNs = startedNs + wallNs;
        previousWaitEnd = endedNs;
        return [label, {
          sampleSha256: write(path + '/' + label + '-child.json', {operation, label, platform}),
          waitSha256: write(path + '/' + label + '.command.json', {operation, label, platform, code: 0,
            executable: interpreter, startedNs, endedNs, wallNs, ...changes.timingWait?.(operation, label, {startedNs, endedNs})}),
        }];
      }));
      const summary = {count, medianMs: 4, p95Ms: 7, maxMs: 8};
      const target = expectedPythonLimits(operation);
      gates[operation] = warm ? {...passed, target, summary, warmProcessReceipts: {receipts},
        warmSampleStream: {streamSha256: write(path + '/0-samples.jsonl', {operation, platform})}}
        : {...passed, target, summary, coldProcessReceipts: {receipts}};
    }
    changes.changeGates?.(gates);
    const controlFiles = Object.fromEntries(operations.filter(operation => operation.startsWith('warm-')).map<[string, ControlPin]>(operation => {
      const controlPath = 'sqlite-controls/' + operation;
      if (operation === 'warm-select' && changes.physicalFreshFormat) {
        mkdirSync(join(directory, controlPath), {recursive: true});
        rmSync(join(directory, controlPath, 'observation.json'), {force: true});
        const receiptText = JSON.stringify({kind: 'ordinary-python-sqlite-fresh-owner-child/4', purpose: 'release-control',
          source, platform, operation, packageVersion, cohortSha256: changes.foreignFreshCohort ? node : python});
        const receiptSha256 = createHash('sha256').update(receiptText).digest('hex');
        const observationSha256 = write(controlPath + '/physical-owner-replay.json', {
          kind: 'ordinary-python-public-owner-structure/4', purpose: 'release-population',
          source, platform, operation, packageVersion, cohortSha256: python,
          matchedFreshControl: {kind: 'ordinary-python-sqlite-fresh-owner-control/4', receiptText, wait: {receiptSha256}},
        });
        return [operation, {format: 'physical-owner-fresh', observationSha256,
          receiptSha256: changes.physicalFreshReceiptSha256 ?? receiptSha256}];
      }
      if (operation === 'warm-select') rmSync(join(directory, controlPath, 'physical-owner-replay.json'), {force: true});
      if (operation === 'warm-result' && changes.physicalResultFormat) {
        mkdirSync(join(directory, controlPath), {recursive: true});
        rmSync(join(directory, controlPath, 'observation.json'), {force: true});
        const receiptText = JSON.stringify({kind: 'ordinary-python-sqlite-result-child/5', purpose: 'release-control'});
        const receiptSha256 = createHash('sha256').update(receiptText).digest('hex');
        const observationSha256 = write(controlPath + '/physical-owner-replay.json', {
          kind: 'ordinary-python-owned-result-replay/12', purpose: 'release-population',
          matchedResultControl: {kind: 'ordinary-python-sqlite-result-control/1', receiptText,
            wait: {receiptSha256: changes.changedResultReceipt ? 'e'.repeat(64) : receiptSha256}},
        });
        return [operation, {format: 'physical-owner-result', observationSha256,
          receiptSha256: changes.physicalResultReceiptSha256 ?? receiptSha256}];
      }
      if (operation === 'warm-result') rmSync(join(directory, controlPath, 'physical-owner-replay.json'), {force: true});
      if (operation === changes.physicalStatusFormat) {
        mkdirSync(join(directory, controlPath), {recursive: true});
        if (changes.statusObservation === 'diagnostic' || changes.statusObservation === 'foreign-diagnostic') {
          const observation = ownedSqliteStatusObservation(source, platform, python, interpreter, interpreterIdentity);
          if (changes.statusObservation === 'foreign-diagnostic') observation.interpreter = '/foreign/python';
          write(controlPath + '/observation.json', observation);
          rmSync(join(directory, controlPath, 'status', 'receipt.json'), {force: true});
        } else if (changes.statusObservation === 'invalid') {
          write(controlPath + '/observation.json', {source, platform, operation});
        } else {
          rmSync(join(directory, controlPath, 'observation.json'), {force: true});
        }
        const receiptText = JSON.stringify({purpose: 'release-control'});
        const observationSha256 = write(controlPath + '/physical-owner-replay.json', {
          matchedStatusControl: {kind: 'ordinary-python-needed-sqlite-status-control/2', receiptText},
        });
        const receiptSha256 = createHash('sha256').update(receiptText).digest('hex');
        return [operation, {format: 'physical-owner-status', observationSha256,
          receiptSha256: changes.physicalStatusReceiptSha256 ?? receiptSha256}];
      }
      const receipt = operation === 'warm-status' ? 'status' : operation === 'warm-result' ? 'result' : 'fresh-run';
      mkdirSync(join(directory, controlPath, receipt), {recursive: true});
      const observationSha256 = write(controlPath + '/observation.json', {source, platform, operation});
      const kind = receipt === 'result' ? 'delivery' : receipt;
      const samples = Array.from({length: 100}, (_, iteration) => ({iteration,
        wallNs: (iteration < 90 ? 1 : 2) * 1e6, cpuUserUs: 1, cpuSystemUs: 0}));
      changes.changeSqliteSamples?.(operation, samples);
      const receiptSha256 = write(controlPath + '/' + receipt + '/receipt.json', {
        kind: `ordinary-python-sqlite-${kind}-control`, sourceSha: source, cohortSha256: python, platform, operation,
        observationSha256, profiled: false, closed: true, samples});
      return [operation, {observationSha256, receiptSha256}];
    }));
    const calibrated = Object.fromEntries(Object.entries(controlFiles).map(([operation, pin]) =>
      [operation, {acceptanceEligible: true, observationSha256: pin.observationSha256,
        ratio: 3, noise: 'matched baseline p95 minus median', noiseMs: 1, medianMs: 4, p95Ms: 7}]));
    changes.changeSqliteOperations?.(calibrated);
    const sqliteProfileSha256 = write('sqlite-profile.json', {purpose: 'python-sqlite-comparison-profile',
      sourceSha: source, platform, cohortSha256: python, status: 'passed', missing: [], controlFiles, operations: calibrated,
      ...changes.sqliteProfile});
    let startSha256;
    if (changes.physicalStatusFormat === 'warm-status' || changes.physicalResultFormat || changes.physicalFreshFormat) {
      const start = {purpose: 'python-sqlite-control-collection-start', sourceSha: source, platform, cohortSha256: python,
        interpreter, clock: 'python.perf_counter_ns', startedNs: changes.foreignCollectionStart ? 101 : 100};
      const startPath = 'sqlite-controls/collection-start.json';
      startSha256 = write(startPath, start);
      if (changes.missingCollectionStart) rmSync(join(directory, startPath));
      if (changes.changedCollectionStart) write(startPath, {...start, startedNs: 101});
    }
    const collectionSha256 = write('sqlite-controls/collection.json', {
      purpose: 'python-sqlite-control-collection', sourceSha: source, platform, cohortSha256: python,
      interpreter, clock: 'python.perf_counter_ns', startedNs: 100, completedNs: 900,
      ...(startSha256 === undefined ? {} : {startSha256}),
      controlFiles: {...controlFiles, ...changes.collectedFiles}, ...changes.collection});
    write('sqlite-profile-freeze.json', {purpose: 'python-sqlite-profile-freeze',
      sourceSha: source, platform, cohortSha256: python, profileSha256: sqliteProfileSha256,
      collectionSha256, interpreter, clock: 'python.perf_counter_ns', frozenNs: 1000, ...changes.freeze});
    let previousDiagnosticEnd = 1000;
    const diagnosticWait = (name: string) => {
      const startedNs = previousDiagnosticEnd + 1;
      const wallNs = 8000, endedNs = startedNs + wallNs;
      previousDiagnosticEnd = endedNs;
      return {platform, name, code: 0, executable: interpreter, startedNs, endedNs, wallNs,
        ...changes.diagnosticWait?.(name, {startedNs, endedNs, wallNs})};
    };
    const diagnosticProcesses = Object.fromEntries([
      ['warm-select', 'publication-reply-loss'], ['warm-result', 'saved-continuation'],
    ].map(([operation, name]) => {
      const path = 'diagnostic-' + name;
      mkdirSync(join(directory, path), {recursive: true});
      const files = Object.fromEntries([['stdout', '.stdout'], ['stderr', '.stderr'], ['wait', '.command.json']]
        .map(([field, suffix]) => [field, write(path + '/' + name + suffix, field === 'wait'
          ? diagnosticWait(name) : {platform, name, field})]));
      return [operation, {status: 'passed', files}];
    }));
    const reopen = 'diagnostic-reopen';
    mkdirSync(join(directory, reopen), {recursive: true});
    const reopenDiagnostic = {status: 'passed',
      reportSha256: write(reopen + '/measurements.json', {source, platform}),
      children: Object.fromEntries(['seed', '0'].map(label => [label, {
        sampleSha256: write(reopen + '/' + label + '-child.json', {platform, label}),
        waitSha256: write(reopen + '/' + label + '.command.json', diagnosticWait('reopen/' + label)),
      }]))};
    const history = 'diagnostic-saved-run-history';
    mkdirSync(join(directory, history), {recursive: true});
    const artifacts = Object.fromEntries([
      ['attempt', 'history-attempt.json'], ['observation', 'history-observation.json'],
      ['stdout', 'saved-run-history.stdout'], ['wait', 'saved-run-history.command.json'],
    ].map(([name, file]) => [name, write(history + '/' + file, name === 'wait'
      ? diagnosticWait('saved-run-history') : {source, platform, name})]));
    const stream = 'diagnostic-public-saved-stream';
    mkdirSync(join(directory, stream), {recursive: true});
    const streamWait = write(stream + '/public-saved-stream.command.json', diagnosticWait('public-saved-stream'));
    const diagnosticGates: Parameters<NonNullable<Changes['changeDiagnosticGates']>>[0] = {structure: {...passed}, chunks: {...passed, publicSavedStream: {...passed, artifacts: {wait: streamWait}}},
      history: {...passed, savedRunHistory: {artifacts}},
      boundaries: {...passed, diagnosticProcesses, reopenDiagnostic}};
    changes.changeDiagnosticGates?.(diagnosticGates);
    write('assessment.json', {purpose: 'python-release-performance', latencyProfile: pythonLatencyProfile, sourceSha: source, platform,
      cohortSha256: python, status: 'passed', fullPerformanceAccepted: true, failures: [], missing: [],
      measurementReports, diagnosticReports, gates, runtime, diagnosticGates, sqliteProfileSha256, ...changes.performance});
  };
  const verify = () => verifyPythonReleasePair(artifactRoot, source, packageVersion, selection, node, native);
  writePlatform(platforms[0]);
  await assert.rejects(verify(), {code: 'ENOENT'});
  writePlatform(platforms[1]);
  // The short digest-bound storage fixture deliberately lacks the genuine
  // per-operation controls, wait/phase records and warm sample chronology.
  // It reaches the original assessor but cannot authorize any publisher input.
  await assert.rejects(verify(), /Retained Python Gate B cannot be reproduced on linux-x64/u);
  writePlatform(platforms[0], {
    changeMeasurementSamples: (operation, samples) => {
      if (operation === 'warm-result') for (const sample of samples) sample.wallNs += 300e6;
    },
    changeGates: gates => {
      for (const field of ['medianMs', 'p95Ms', 'maxMs'] as const) gates['warm-result'].summary[field] += 300;
    },
  });
  // Above the original 200 ms and the observed SQLite limit, this still
  // reaches independent full-evidence admission under the Python profile.
  await assert.rejects(verify(), /Retained Python Gate B cannot be reproduced on linux-x64/u);
  writePlatform(platforms[0]);
  for (const [change, error] of ([
    [{producer: {attempt: 1}}, /Foreign wheel producer attempt/u],
    [{producer: {artifactId: '100'}}, /Foreign wheel producer artifact/u],
    [{producer: {artifactName: 'python-wheel-acceptance-darwin-arm64-456-1'}}, /Foreign Python wheel producer artifact name/u],
    [{producer: {producerJob: undefined}}, /Foreign Python wheel producer job name/u],
    [{producer: {producerJob: 'python-wheels (darwin-arm64, different-runner)'}}, /Foreign Python wheel producer job name/u],
    [{producer: {producerJobId: 0}}, /Exact Python wheel producer job ID required/u],
    [{producer: {producerJobId: 201}}, /Both Python platforms need distinct original producer jobs/u],
    [{producer: {repository: 'another/repository'}}, /Python wheel producer repositories differ/u],
    [{archive: {platform: 'linux-x64'}}, /Foreign retained Python release platform/u],
    [{wheel: {package_version: '0.0.2'}}, /Foreign retained Python release version/u],
    [{wheel: {source_sha: 'f'.repeat(40)}}, /Foreign retained Python release source/u],
    [{wheel: {module_sha256: 'e'.repeat(64)}}, /disagree on the Core Wasm module/u],
    [{wheel: {core_abi: 90}}, /disagree on the Core ABI/u],
    [{wheel: {wheels: []}}, /Expected three ordinary wheels/u],
    [{wheel: {wheels: wheelPins(platforms[1]).map((wheel, i) => i === 1
      ? {...wheel, sha256: 'f'.repeat(64)} : wheel)}}, /same actql-sdk wheel bytes/u],
    [{wheel: {wheels: wheelPins(platforms[1]).map((wheel, i) => i === 0
      ? {...wheel, sha256: 'e'.repeat(64)} : wheel)}}, /same actql wheel bytes/u],
    [{wheel: {wheels: wheelPins(platforms[0])}}, /distinct platform runtime wheel filenames/u],
    [{wheel: {wheels: wheelPins(platforms[1]).map((wheel, i) => i === 2
      ? {...wheel, sha256: wheelPins(platforms[0])[2].sha256} : wheel)}}, /distinct platform runtime wheel digests/u],
    [{parity: {registryCloseReturned: false}}, /Incomplete ordinary parity/u],
    [{parity: {selection: 'node-native-only'}}, /Missing mandatory ordinary parity/u],
    [{parity: {nodeTransport: undefined}}, /Ordinary parity lacks the exact locked Node transport/u],
    [{parity: {nodeTransport: {...nodeTransport, integrity: 'sha512-foreign'}}},
      /Ordinary parity lacks the exact locked Node transport/u],
    [{parity: {selection: 'supplemental-corpus'}}, /Missing mandatory ordinary parity/u],
    [{changeParityCorpus: cases => {delete cases['source-free-named-numeric-domains'];}},
      /Missing or foreign original parity case/u],
    [{changeParityCorpus: cases => {delete cases['compat-13'];}}, /Missing or foreign original parity case/u],
    [{changeParityCorpus: cases => {cases['compat-13'].commands[0].args[0] = '/other-install/ordinary-parity-node.mjs';}},
      /Foreign original Node parity fixture path/u],
    [{changeParityCorpus: cases => {delete cases['compat-13'].originalCorpusCase;}},
      /Foreign original parity corpus selection/u],
    [{changeParityCorpus: cases => {cases['compat-13'].originalCorpusCase!.sqlSha256 = '0'.repeat(64);}},
      /Foreign original parity corpus selection/u],
    [{changeTypedParityReceipt: receipt => {receipt.observed[0].description!.columns[1].contract.type = 'string';}},
      /Ordered typed Result differs from the independent oracle/u],
    [{changeTypedParityReceipt: receipt => {receipt.observed[1].description!.resultSchemaCid = 'sha256:' + 'e'.repeat(64);}},
      /Cold typed Result description changed/u],
    [{changeParityReceipt: receipt => {receipt.fixtureSha256 = 'a'.repeat(64);}}, /Foreign ordinary parity fixture/u],
    [{changeParityReceipt: receipt => {delete receipt.sinkOutputs;}}, /Missing original parity sink outputs/u],
    [{changeParityReceipt: receipt => {delete receipt.sinkOutputs!['python-async-original.json.saved.jsonl'];}},
      /Missing or foreign original parity sink path/u],
    [{changeParityReceipt: receipt => {receipt.sinkOutputs!['native-state/saved.jsonl'] = Buffer.from('{"id":2}\n').toString('base64');}},
      /Original parity sink bytes differ from the independent oracle: native-state\/saved.jsonl/u],
    [{changeParityReceipt: receipt => {receipt.observed = [];}}, /Missing original Node and Python parity phases/u],
    [{changeParityReceipt: receipt => {receipt.commands[3].closeObservationAcknowledged = false;}},
      /Missing original parity first-close observation/u],
    [{changeParityReceipt: receipt => {receipt.commands[1].stdinFailure = 'EPIPE';}},
      /Missing original parity first-close observation/u],
    [{changeParityReceipt: receipt => {delete receipt.commands[1].startedAt;}},
      /Missing original parity child clock/u],
    [{changeParityReceipt: receipt => {receipt.commands[1].startedAt = receipt.commands[0].startedAt;}},
      /Cold parity started before its original child exited/u],
    [{changeParityReceipt: receipt => {receipt.commands.at(-2)!.startedAt = receipt.commands.at(-3)!.startedAt;}},
      /Cold Native parity started before its original child exited/u],
    [{changeParityReceipt: receipt => {delete receipt.commands.at(-3)!.stderr;}},
      /Missing original Native close diagnostics/u],
    [{changeParityReceipt: receipt => {
      const child = receipt.commands.at(-2)!;
      child.stderr = child.stderr!.replace('"ends":1', '"ends":0');
    }}, /return from its first Host close/u],
    [{changeParityReceipt: receipt => {
      receipt.commands.at(-2)!.stderr = receipt.commands.at(-3)!.stderr;
    }}, /Saved must use a distinct Native process/u],
    [{changeParityReceipt: receipt => {receipt.native.savedNativePid = receipt.native.savedPid;}},
      /Foreign original Native close process/u],
    [{changeParityReceipt: receipt => {
      receipt.observed[0].ref = {...receipt.observed[0].ref, authorityScopeCid: 'foreign'};
      receipt.observed[1].ref = receipt.observed[0].ref;
    }}, /Missing original parity Run reference/u],
    [{changeParityReceipt: receipt => {receipt.observed[5].ref = {...receipt.observed[5].ref, runDefinitionCid: 'foreign'};}},
      /Cold parity selected a different original Run/u],
    [{changeParityReceipt: receipt => {receipt.commands.at(-2)!.args = receipt.commands.at(-2)!.args.slice(0, 6);}},
      /Foreign ordinary Native Saved command/u],
    [{changeParityReceipt: receipt => {receipt.observed[5].originalDeliveryRecovered = false;}},
      /Missing original parity delivery lookup/u],
    [{changeParityReceipt: receipt => {
      const output = receipt.commands.at(-1)!;
      receipt.native.verification.sha256 = 'a'.repeat(64);
      output.stdout = JSON.stringify(receipt.native.verification);
    }}, /Foreign Native verified digest/u],
    [{changeParityReceipt: receipt => {
      const output = receipt.commands.at(-1)!;
      receipt.native.verification.receipt_cids = [receipt.native.originalDelivery.receipt.result_delivery_receipt_cid];
      output.stdout = JSON.stringify(receipt.native.verification);
    }}, /Foreign Native verified receipt/u],
    [{stagedPython: {interpreter: '/usr/bin/python3'}}, /Foreign staged Python interpreter/u],
    [{stagedPython: {consumer: '/foreign/site-packages'}}, /Foreign staged Python package root/u],
    [{stagedPython: {packageVersion: '0.0.2'}}, /Foreign staged Python release version/u],
    [{changeParityReceipt: receipt => {receipt.commands[2].command = '/usr/bin/python3';}},
      /Foreign ordinary parity executable/u],
    [{changeParityReceipt: receipt => {receipt.commands[5].args[5] = '/other-state';}},
      /Foreign ordinary parity fixture, state, or original path/u],
    [{changeParityReceipt: receipt => {receipt.commands[1].close!.command![6] = '/other-state';}},
      /Foreign state in parity descriptor observation/u],
    [{changeParityReceipt: receipt => {receipt.commands.at(-1)!.command = '/usr/bin/actql';}},
      /Foreign ordinary Native launcher/u],
    [{archive: {producerAcceptanceSha256: 'a'.repeat(64)}}, /Foreign producer wheel acceptance/u],
    [{archive: {producerOrderedAcceptanceSha256: 'a'.repeat(64)}}, /Foreign retained Python measurement: installed-ordinary-python-ordered.stdout/u],
    [{changeOrderedPhases: phases => {phases[1].command.closeObservationAcknowledged = false;}},
      /Missing original same-Host Python first close/u],
    [{acceptance: {ordinary_ordered_python: null}}, /Foreign original ordered Python producer acceptance/u],
    [{archive: {producerReportSha256: 'a'.repeat(64)}}, /Foreign producer pip report/u],
    [{changedModelOriginal: true}, /Foreign retained Python measurement: producer.json/u],
    [{changedSdkWheel: true}, /SHA-256 mismatch/u],
    [{changedFacadeWheel: true}, /Foreign retained Python measurement: actql-0.0.3-py3-none-any.whl/u],
    [{changedSharedManifest: true}, /Foreign retained Python measurement: shared-wheel-cohort.json/u],
    [{sharedOrigin: {artifactId: '104'}}, /Platform consumers did not admit one original shared Python wheel artifact/u],
    [{sharedOrigin: {artifactDigest: '0'.repeat(64)}}, /Invalid artifact ZIP: SHA-256 mismatch/u],
    [{archive: {sdkProducerAudits: {'installed-before.stdout': 'a'.repeat(64), 'installed-after.stdout': 'b'.repeat(64)}}},
      /Foreign retained Python measurement: installed-before.stdout/u],
    [{consumer: {audit: {}}}, /Installed Python SDK runtime binding differs/u],
    [{consumer: {producerReportSha256: 'a'.repeat(64)}}, /Foreign dependency closure/u],
    [{consumer: {consumerReportSha256: 'a'.repeat(64)}}, /Foreign ordinary consumer pip report/u],
    [{stagedPython: {interpreterIdentity: {python: '3.12.10', pythonExecutableSha256: 'a'.repeat(64)}}},
      /Foreign staged Python interpreter identity/u],
    [{changeProducerPip: report => {report.install[0].download_info.archive_info.hashes.sha256 = '0'.repeat(64);}},
      /Foreign actql wheel digest in Python producer pip report/u],
    [{changeConsumerPip: report => {report.install[2].download_info.archive_info.hashes.sha256 = '0'.repeat(64);}},
      /Foreign actql-local-runtime wheel digest in Python consumer pip report/u],
    [{changeConsumerPip: report => {report.environment.platform_machine = 'x86_64';}}, /Foreign Python consumer pip report platform/u],
    [{changeConsumerPip: report => {report.environment.python_version = '3.13';}}, /used a different Python binding/u],
    [{changeConsumerPip: report => {report.install.pop();}}, /Missing original dependency wheels in Python consumer pip report/u],
    [{changeConsumerPip: report => {report.install.at(-1)!.download_info.archive_info.hashes.sha256 = 'e'.repeat(64);}},
      /Ordinary consumer used different dependency wheels/u],
    [{changeConsumerPip: report => {report.install.at(-1)!.metadata.version = '0.28.2';}},
      /Ordinary consumer used different dependency wheels/u],
    [{changeConsumerPip: report => {
      report.install.at(-1)!.download_info.url = report.install.at(-1)!.download_info.url.replace('/aa/bb/', '/ab/bc/');
    }}, /Ordinary consumer used different dependency wheels/u],
    [{changeConsumerPip: report => {
      const dependency = report.install.at(-1)!;
      report.install.push({...dependency, metadata: {...dependency.metadata, name: 'HTTPX'}});
    }}, /Duplicate httpx in Python consumer pip report/u],
    [{acceptance: {normal_wheel_install: false}}, /Original ordinary wheel installation did not pass/u],
    [{acceptance: {platform: 'linux-x64'}}, /Foreign producer acceptance platform/u],
    [{performance: {purpose: 'priority-transition-only'}}, /Expected Python Gate B/u],
    [{performance: {missing: ['original raw samples']}}, /Incomplete Python Gate B/u],
    [{performance: {measurementReports: {}}}, /Unexpected release input fields/u],
    [{performance: {sqliteProfileSha256: 'd'.repeat(64)}}, /Foreign retained Python SQLite profile/u],
    [{sqliteProfile: {status: 'incomplete', missing: ['matched durable work']}}, /Incomplete retained Python SQLite profile/u],
    [{freeze: {profileSha256: 'd'.repeat(64)}}, /Foreign Python SQLite freeze profile/u],
    [{freeze: {interpreter: '/usr/bin/python3'}}, /Foreign Python SQLite freeze interpreter/u],
    [{freeze: {collectionSha256: 'e'.repeat(64)}}, /Foreign retained Python SQLite control collection/u],
    [{collection: {interpreter: '/usr/bin/python3'}}, /Foreign Python SQLite control collection interpreter/u],
    [{collection: {startedNs: 999, completedNs: 998}}, /Python SQLite controls did not finish before their profile freeze/u],
    [{collection: {completedNs: 1001}}, /Python SQLite controls did not finish before their profile freeze/u],
    [{collectedFiles: {'warm-result': {observationSha256: 'e'.repeat(64), receiptSha256: 'f'.repeat(64)}}},
      /Python SQLite profile differs from collected files/u],
    [{physicalStatusFormat: 'warm-result'}, /Unexpected release input fields/u],
    [{physicalFreshFormat: true, missingCollectionStart: true}, {code: 'ENOENT'}],
    [{physicalFreshFormat: true, foreignFreshCohort: true}, /Foreign or ambiguous original SQLite fresh release control/u],
    [{physicalFreshFormat: true, physicalFreshReceiptSha256: 'e'.repeat(64)}, /Foreign retained physical SQLite fresh Run control/u],
    [{physicalFreshFormat: true}, /Foreign physical SQLite replay source, interpreter or runtime/u],
    [{physicalResultFormat: true, missingCollectionStart: true}, {code: 'ENOENT'}],
    [{physicalResultFormat: true, changedCollectionStart: true},
      /Foreign retained Python measurement: collection-start.json/u],
    [{physicalResultFormat: true, foreignCollectionStart: true}, /Foreign original Python SQLite collection start/u],
    [{physicalResultFormat: true, changedResultReceipt: true}, /Foreign or ambiguous original SQLite Result child receipt/u],
    [{physicalResultFormat: true, physicalResultReceiptSha256: 'e'.repeat(64)},
      /Foreign retained physical SQLite Result control/u],
    [{physicalResultFormat: true}, /Foreign physical SQLite replay source, interpreter or runtime/u],
    [{physicalStatusFormat: 'warm-status', missingCollectionStart: true}, {code: 'ENOENT'}],
    [{physicalStatusFormat: 'warm-status', changedCollectionStart: true},
      /Foreign retained Python measurement: collection-start.json/u],
    [{physicalStatusFormat: 'warm-status', foreignCollectionStart: true}, /Foreign original Python SQLite collection start/u],
    [{physicalStatusFormat: 'warm-status', physicalStatusReceiptSha256: 'e'.repeat(64)},
      /Foreign retained physical SQLite status control/u],
    [{physicalStatusFormat: 'warm-status', statusObservation: 'invalid'}, /Foreign public SQLite observation/u],
    [{physicalStatusFormat: 'warm-status', statusObservation: 'foreign-diagnostic'}, /Foreign owned SQLite status observation/u],
    [{physicalStatusFormat: 'warm-status', statusObservation: 'diagnostic'}, /Foreign physical SQLite replay source, interpreter or runtime/u],
    [{physicalStatusFormat: 'warm-status'}, /Foreign physical SQLite replay source, interpreter or runtime/u],
    [{timingWait: (operation, label) => operation === 'warm-result' && label === '0' ? {startedNs: 999} : {}},
      /Python public timing did not follow its SQLite profile freeze: warm-result\/0/u],
    [{timingWait: (operation, label) => operation === 'warm-result' && label === '0' ? {wallNs: 2} : {}},
      /Python timing differs from its original wait: warm-result\/0/u],
    [{timingWait: (operation, label, timing) => operation === 'cold-existing' && label === '0'
      ? {startedNs: timing.startedNs - 2, endedNs: timing.endedNs - 2} : {}}, /Python isolated waits overlap or are out of order: cold-existing\/0/u],
    [{timingWait: (operation, label, timing) => operation === 'warm-result' && label === '0'
      ? {startedNs: timing.startedNs - 2, endedNs: timing.endedNs - 2} : {}}, /Python isolated waits overlap or are out of order: warm-result\/0/u],
    [{measurementOrder: operations.map(operation => operation === 'warm-union' ? 'warm-decimal-sum'
      : operation === 'warm-decimal-sum' ? 'warm-union' : operation)},
    /Python isolated waits overlap or are out of order: warm-decimal-sum\/0/u],
    [{changeSqliteOperations: operations => {operations['warm-result'].acceptanceEligible = false;}},
      /Unmatched durable work in retained Python SQLite profile: warm-result/u],
    [{changeGates: gates => {gates['first-init'].target.p95Ms = 20_000;}},
      /Foreign Python p95 target: first-init/u],
    [{changeGates: gates => {gates['first-init'].summary.maxMs = 8001;}},
      /Retained Python public latency exceeds the absolute limit: first-init/u],
    [{changeGates: gates => {gates['warm-result'].summary.medianMs = 5;}},
      /Retained Python latency summary differs from original samples: warm-result/u],
    [{changeGates: gates => {gates['warm-status'].summary.p95Ms = 8;}},
      /Retained Python latency summary differs from original samples: warm-status/u],
    [{changeSqliteSamples: (operation, samples) => {
      if (operation === 'warm-result') for (const row of samples) row.wallNs += 1_000_000;
    }}, /Frozen Python SQLite limit differs from original control: warm-result\/medianMs/u],
    [{changeGates: gates => {gates['cold-existing'].summary.count = 31;}},
      /Incomplete Python measurement child receipts: cold-existing/u],
    [{changeMeasurementSamples: (operation, samples) => {
      if (operation === 'warm-result') samples.at(-1)!.wallNs = 201_000_000;
    }}, /Retained Python latency summary differs from original samples: warm-result/u],
    [{changeMeasurementSamples: (operation, samples) => {
      if (operation === 'first-init') samples[5].verified = false;
    }}, /Incomplete retained Python sample: first-init\/5/u],
    ...['saved-run-history', 'saved-continuation', 'publication-reply-loss', 'reopen/seed', 'reopen/0', 'public-saved-stream']
      .map<[Changes, RegExp]>(name => [{diagnosticWait: (selected, clock) => selected === name
        ? {startedNs: 2_000_002, endedNs: 2_000_002 + clock.wallNs} : {}},
      /Python diagnostic did not finish before original public timing/u]),
    [{diagnosticWait: name => name === 'saved-run-history' ? {wallNs: 0} : {}},
      /Invalid retained Python diagnostic wait/u],
    [{changeDiagnosticGates: gates => {gates.chunks = {status: 'passed', failures: [], missing: ['256 KiB']};}},
      /Incomplete retained Python chunks evidence/u],
    [{performance: {runtime: {moduleSha256: module, imageSha256: '6'.repeat(64)}}},
      /Foreign performance Python module or AOT image/u],
    [{stagedPython: {runtime: {moduleSha256: module, imageSha256: '6'.repeat(64)}}},
      /Foreign staged Python module or AOT image/u],
    [{performance: {cohortSha256: 'd'.repeat(64)}}, /Foreign performance wheel cohort/u],
  ] satisfies [Changes, RegExp | {code: string}][])) {
    writePlatform(platforms[1], change);
    await assert.rejects(verify(), error);
  }
  writePlatform(platforms[1]);
  const warmStream = 'measurements/warm-result/0-samples.jsonl';
  rmSync(join(artifactRoot, platforms[1], warmStream));
  await assert.rejects(verify(), {code: 'ENOENT'});
  writePlatform(platforms[1]);
  const coldWait = 'measurements/cold-existing/seed.command.json';
  writeFileSync(join(artifactRoot, platforms[1], coldWait), readFileSync(join(artifactRoot, platforms[0], coldWait)));
  await assert.rejects(verify(), /Foreign retained Python measurement: seed\.command\.json/u);
  writePlatform(platforms[1]);

  const diagnosticReport = 'measurements/warm-result/diagnostics.json';
  rmSync(join(artifactRoot, platforms[1], diagnosticReport));
  await assert.rejects(verify(), {code: 'ENOENT'});
  writePlatform(platforms[1]);
  const savedHistoryStdout = 'diagnostic-saved-run-history/saved-run-history.stdout';
  writeFileSync(join(artifactRoot, platforms[1], savedHistoryStdout),
    readFileSync(join(artifactRoot, platforms[0], savedHistoryStdout)));
  await assert.rejects(verify(), /Foreign retained Python measurement: saved-run-history\.stdout/u);
  writePlatform(platforms[1]);

  const boundaryStdout = 'diagnostic-saved-continuation/saved-continuation.stdout';
  rmSync(join(artifactRoot, platforms[1], boundaryStdout));
  await assert.rejects(verify(), {code: 'ENOENT'});
  writePlatform(platforms[1]);
  writeFileSync(join(artifactRoot, platforms[1], boundaryStdout), readFileSync(join(artifactRoot, platforms[0], boundaryStdout)));
  await assert.rejects(verify(), /Foreign retained Python measurement: saved-continuation\.stdout/u);
  writePlatform(platforms[1]);

  const reopenWait = 'diagnostic-reopen/0.command.json';
  writeFileSync(join(artifactRoot, platforms[1], reopenWait), readFileSync(join(artifactRoot, platforms[0], reopenWait)));
  await assert.rejects(verify(), /Foreign retained Python measurement: 0\.command\.json/u);
  writePlatform(platforms[1]);

  const retainedHistory = 'public-history/async-cancelled/history-acceptance.json';
  rmSync(join(artifactRoot, platforms[1], retainedHistory));
  await assert.rejects(verify(), {code: 'ENOENT'});
  writePlatform(platforms[1], {publicHistoryEvents: (name, depth, stage, events) => {
    if (name === 'async-cancelled' && depth === 1000 && stage === 'saved') events.at(-1)!.first_close = false;
  }});
  await assert.rejects(verify(), /Incomplete public history terminal or first close/u);
  writePlatform(platforms[1], {publicHistoryWait: (name, depth, stage, wait) => {
    if (name === 'sync-completed' && depth === 20 && stage === 'fresh') wait.command[0] = '/foreign/bin/python';
  }});
  await assert.rejects(verify(), /Foreign public history command or wait/u);
  writePlatform(platforms[1]);
  const waitPath = join(artifactRoot, platforms[1], 'public-history/sync-completed/0-fresh/wait.json');
  writeFileSync(waitPath, Buffer.concat([readFileSync(waitPath), Buffer.from('\n')]));
  await assert.rejects(verify(), /Foreign public history wait bytes/u);
  writePlatform(platforms[1], {publicHistoryWait: (name, depth, stage, wait) => {
    if (name === 'async-cancelled' && depth === 1000 && stage === 'saved') wait.endedNs = 2_000_002;
  }});
  await assert.rejects(verify(), /Public history did not finish in order before original public timing/u);
  writePlatform(platforms[1], {publicHistoryWait: (name, depth, stage, wait) => {
    if (name === 'sync-completed' && depth === 20 && stage === 'fresh') wait.startedNs -= 11;
  }});
  await assert.rejects(verify(), /Public history did not finish in order before original public timing/u);
  writePlatform(platforms[1]);
  const pythonJob = jobs['python-ordinary'];
  const historyStep = scriptedStep(pythonJob.steps.find(step => step.run?.includes('--history "$facade" "$kind"')));
  const timedStep = scriptedStep(pythonJob.steps.find(step => step.id === 'collect'));
  const assessmentStep = scriptedStep(pythonJob.steps.find(step => step.id === 'assess'));
  const diagnosticStep = scriptedStep(pythonJob.steps.find(step => step.name === 'Diagnose the first failed public operation on the original installed wheel'));
  const archiveStep = pythonJob.steps.find(step => step.name === 'Retain original wheel proofs, parity and raw measurements');
  assert.equal(pythonJob['timeout-minutes'], 100);
  assert(archiveStep && historyStep && pythonJob.steps.indexOf(historyStep) < pythonJob.steps.indexOf(timedStep)
      && pythonJob.steps.indexOf(timedStep) < pythonJob.steps.indexOf(assessmentStep)
      && pythonJob.steps.indexOf(assessmentStep) < pythonJob.steps.indexOf(diagnosticStep)
      && pythonJob.steps.indexOf(diagnosticStep) < pythonJob.steps.indexOf(archiveStep));
  assert.match(historyStep.run, /--installed "\$PYTHON_RC\/consumer"/u);
  assert(!historyStep['continue-on-error']);
  assert(archiveStep.with.path.includes('public-history/*/*/stdout.jsonl'));
  assert(archiveStep.with.path.includes('public-history/*/*/wait.json'));
  assert(!archiveStep.with.path.includes('public-history/**'));

  const fileMock = scriptedStep(pythonJob.steps.find(step => step.run?.includes('verify-python-file-mock.py retain')));
  const archiveBind = scriptedStep(pythonJob.steps.find(step => step.run?.includes('extract-python-process-artifact')));
  assert(fileMock && archiveBind && !fileMock['continue-on-error']);
  assert(pythonJob.steps.indexOf(archiveBind) < pythonJob.steps.indexOf(fileMock) &&
      pythonJob.steps.indexOf(fileMock) < pythonJob.steps.indexOf(historyStep));
  for (const value of ['"$PYTHON_RC/wheels.zip"', '"$PYTHON_RC/archive.json"', '"$SELECTED_SOURCE"',
    '"$SELECTED_PLATFORM"', '"$SELECTED_VERSION"']) assert(fileMock.run.includes(value));
  assert(archiveStep.with.path.includes('packages/file-mock/**/*.json'));
  assert(!archiveStep.with.path.includes('python-rc/wheels.zip'));

  const savedControl = 'sqlite-controls/warm-result/result/receipt.json';
  rmSync(join(artifactRoot, platforms[1], savedControl));
  await assert.rejects(verify(), {code: 'ENOENT'});
  writePlatform(platforms[1]);
  const statusControl = 'sqlite-controls/warm-status/status/receipt.json';
  writeFileSync(join(artifactRoot, platforms[1], savedControl),
    readFileSync(join(artifactRoot, platforms[1], statusControl)));
  await assert.rejects(verify(), /Foreign retained Python measurement: receipt\.json/u);
  writePlatform(platforms[1]);

  const job = jobs['release-check'];
  const selected = job.steps.slice(1), download = selected.filter(step => isAction(step, 'download-artifact'));
  assert.deepEqual(download.map(step => step.with.name), platforms.map(platform =>
    `python-release-rc-${sourceRef}-\${{ github.run_id }}-\${{ github.run_attempt }}-${platform}`));
  assert(selected.every(step => step.if === "\${{ needs.source.outputs.package-version == '0.0.3' }}"));
  const check = scriptedStep(selected.find(step => step.run?.includes('verify-pair')));
  const prepare = scriptedStep(selected.find(step => step.run === 'npm ci'));
  assert(prepare && selected.indexOf(prepare) < selected.indexOf(check));
  assert(check.run.includes('node scripts/python-release-candidate.mjs verify-pair'));
  assert(check.run.includes('test "$(git rev-parse HEAD)" = "$SELECTED_SOURCE"'));
  const context = {needs: {source: {outputs: {sha: source, 'package-version': packageVersion}},
    'node-packages': {outputs: {'manifest-sha256': node}}, 'native-packages': {outputs: {'manifest-sha256': native}}},
    inputs: {'python-wheel-cohort': JSON.stringify(selection)}};
  const result = run(check, context, {RUNNER_TEMP: root});
  assert.ifError(result.error);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Retained Python Gate B cannot be reproduced on linux-x64/u);
  assert.equal(readFileSync(join(root, 'python-release-pair.json'), 'utf8'), '');
  writePlatform(platforms[0], {performance: {status: 'incomplete', fullPerformanceAccepted: false}});
  const refused = run(check, context, {RUNNER_TEMP: root});
  assert.ifError(refused.error);
  assert.notEqual(refused.status, 0);
  assert.match(refused.stderr, /Incomplete Python Gate B/u);
});

test('Python RC diagnoses one failed operation on the same installation and retains unfinished phase traces', t => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'actql-python-rc-diagnostic-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const checkout = join(root, 'checkout'), evidence = join(root, 'python-rc');
  const venv = join(evidence, 'consumer', 'venv'), sitePackages = join(venv, 'site-packages');
  const python = join(venv, 'bin', 'python'), source = 'a'.repeat(40);
  mkdirSync(join(checkout, 'scripts'), {recursive: true});
  symlinkSync(fileURLToPath(new URL('./operation-performance-python-input.mjs', import.meta.url)),
    join(checkout, 'scripts', 'operation-performance-python-input.mjs'));
  mkdirSync(join(venv, 'bin'), {recursive: true});
  writeFileSync(join(evidence, 'consumer.json'), JSON.stringify({sitePackages}));
  writeFileSync(python, `#!/bin/sh
operation= mode=
while [ "$#" -gt 0 ]; do
  case "$1" in
    --operation) operation="$2"; shift ;;
    --mode) mode="$2"; shift ;;
  esac
  shift
done
printf '%s:%s\\n' "$operation" "$mode" >> "$PYTHON_RC/final-calls.txt"
case "$operation" in cold-existing|warm-result) exit 1 ;; esac
`, {mode: 0o700});
  writeFileSync(join(checkout, 'scripts', 'local-checks-guard.mjs'), `
    import {writeFile} from 'node:fs/promises';
    export async function runLocalCheck(config) {
      await writeFile(process.env.PYTHON_RC + '/diagnostic-guard.json', JSON.stringify(config));
      return 124;
    }
  `);
  const job = jobs['python-ordinary'];
  const collect = scriptedStep(job.steps.find(step => step.id === 'collect'));
  const assessment = scriptedStep(job.steps.find(step => step.id === 'assess'));
  const history = scriptedStep(job.steps.find(step => step.run?.includes('--observe-saved-run-history')));
  const stream = scriptedStep(job.steps.find(step => step.run?.includes('--observe-public-saved-stream')));
  const diagnostic = scriptedStep(job.steps.find(step => step.run?.includes("'Retain the original public operation phase trace'")));
  const retain = action(job, 'upload-artifact');
  assert(job.steps.indexOf(collect) < job.steps.indexOf(assessment));
  assert(job.steps.indexOf(assessment) < job.steps.indexOf(diagnostic));
  assert(job.steps.indexOf(diagnostic) < job.steps.indexOf(retain));
  const selectDiagnostic = diagnostic.if!.slice(3, -2);
  for (const [collect, assess, cancelled, expected] of [
    ['failure', 'failure', false, true], ['failure', 'skipped', false, true],
    ['success', 'failure', false, true], ['success', 'success', false, false],
    ['skipped', 'failure', false, false], ['failure', 'failure', true, false],
  ]) {
    const selected = runInNewContext(selectDiagnostic,
      {cancelled: () => cancelled, steps: {collect: {outcome: collect}, assess: {outcome: assess}}});
    assert.equal(selected, expected, `${collect}/${assess}/${cancelled}`);
  }
  assert.equal(assessment.id, 'assess');
  assert.equal(typeof diagnostic['timeout-minutes'], 'number');
  assert(diagnostic['timeout-minutes']! * 60 > 300 + 5);
  assert.equal(diagnostic['continue-on-error'], undefined);
  assert.equal(retain.if, 'always()');
  assert(retain.with.path.includes('/python-rc/diagnostic/measurements/*.stdout'));
  assert(retain.with.path.includes('/python-rc/diagnostic/_build/local-checks/attempts/*/summary.json'));
  for (const root of ['saved-history-control', 'saved-stream-control', 'diagnostic']) {
    assert(retain.with.path.split('\n').includes(
      '${{ runner.temp }}/python-rc/' + root + '/_build/local-checks/attempts/*/output.log'));
  }
  assert(retain.with.path.includes('/python-rc/active-operation.txt'));
  assert(retain.with.path.includes('/python-rc/first-failed-operation.txt'));

  const environment = {PYTHON_RC: evidence, SELECTED_SOURCE: source, SELECTED_PLATFORM: 'darwin-arm64', SELECTED_VERSION: '0.0.3'};
  const failedCollection = {steps: {collect: {outcome: 'failure'}}};
  const completedCollection = {steps: {collect: {outcome: 'success'}}};
  const historyStop = run(history, {}, environment, checkout);
  assert.equal(historyStop.status, 124, historyStop.stderr);
  const historyConfig = JSON.parse(readFileSync(join(evidence, 'diagnostic-guard.json'), 'utf8'));
  assert.equal(historyConfig.root, join(evidence, 'saved-history-control'));
  assert.equal(historyConfig.timeoutSeconds, 270);
  assert.equal(historyConfig.graceSeconds, 5);
  assert.deepEqual(historyConfig.steps[0].args, ['-I', '-B', join(checkout, 'scripts', 'benchmark-ordinary-processes.py'),
    '--adapter', 'python', '--manifest', join(evidence, 'packages', 'cohort', 'cohort.json'),
    '--consumer', sitePackages, '--venv', venv, '--source', source, '--operation', 'warm-result',
    '--mode', 'diagnostic', '--load', 'isolated', '--observe-saved-run-history',
    '--output', join(evidence, 'diagnostic-saved-run-history')]);
  assert.equal(historyConfig.steps[0].command, python);

  const streamStop = run(stream, {}, environment, checkout);
  assert.equal(streamStop.status, 124, streamStop.stderr);
  const streamConfig = JSON.parse(readFileSync(join(evidence, 'diagnostic-guard.json'), 'utf8'));
  assert.equal(streamConfig.root, join(evidence, 'saved-stream-control'));
  assert.equal(streamConfig.timeoutSeconds, 270);
  assert.equal(streamConfig.graceSeconds, 5);
  assert.equal(streamConfig.steps[0].command, python);
  assert.deepEqual(streamConfig.steps[0].args, historyConfig.steps[0].args.slice(0, -3).concat(
    ['--observe-public-saved-stream', '--output', join(evidence, 'diagnostic-public-saved-stream')]));


  const absent = run(diagnostic, failedCollection, environment, checkout);
  assert.equal(absent.status, 1);
  assert.match(absent.stderr, /No public operation entered/u);
  assert(!existsSync(join(evidence, 'diagnostic')));
  writeFileSync(join(evidence, 'active-operation.txt'), 'warm-select\n');
  const interrupted = run(diagnostic, failedCollection, environment, checkout);
  assert.equal(interrupted.status, 124, interrupted.stderr);
  const interruptedConfig = JSON.parse(readFileSync(join(evidence, 'diagnostic-guard.json'), 'utf8'));
  assert.equal(interruptedConfig.steps[0].args[interruptedConfig.steps[0].args.indexOf('--operation') + 1], 'warm-select');
  rmSync(join(evidence, 'diagnostic'), {recursive: true});
  for (const selected of ['0.0.2', '0.0.1']) {
    const result = run(collect, {}, {...environment, SELECTED_VERSION: selected}, checkout);
    assert.equal(result.status, 1, result.stderr);
    const calls = readFileSync(join(evidence, 'final-calls.txt'), 'utf8').trimEnd().split('\n');
    assert.deepEqual(calls, pythonMeasuredOrder.filter(operation => operation !== 'cold-new-run').map(operation => operation + ':final'));
    rmSync(join(evidence, 'final-calls.txt'));
  }
  const result = run(collect, {}, environment, checkout);
  assert.equal(result.error, undefined);
  assert.equal(result.status, 1, result.stderr);
  const finalCalls = readFileSync(join(evidence, 'final-calls.txt'), 'utf8').trimEnd().split('\n');
  assert.deepEqual(finalCalls, pythonMeasuredOrder.map(operation => operation + ':final'));
  assert.equal(readFileSync(join(evidence, 'first-failed-operation.txt'), 'utf8'), 'cold-existing\n');
  assert(!existsSync(join(evidence, 'active-operation.txt')));
  const stopped = run(diagnostic, failedCollection, environment, checkout);
  assert.equal(stopped.error, undefined);
  assert.equal(stopped.status, 124, stopped.stderr);
  const config = JSON.parse(readFileSync(join(evidence, 'diagnostic-guard.json'), 'utf8'));
  assert.equal(config.root, join(evidence, 'diagnostic'));
  assert.equal(config.timeoutSeconds, 300);
  assert.equal(config.graceSeconds, 5);
  assert.deepEqual(config.steps[0].args, ['-I', '-B', join(checkout, 'scripts', 'benchmark-ordinary-processes.py'),
    '--adapter', 'python', '--manifest', join(evidence, 'packages', 'cohort', 'cohort.json'),
    '--consumer', sitePackages, '--venv', venv, '--source', source, '--operation', 'cold-existing',
    '--mode', 'diagnostic', '--load', 'isolated', '--output', join(evidence, 'diagnostic', 'measurements')]);
  assert.equal(config.steps[0].command, python);

  rmSync(join(evidence, 'diagnostic'), {recursive: true});
  const assessmentFile = join(evidence, 'assessment.json');
  const incomplete = {purpose: 'python-release-performance', status: 'incomplete',
    sourceSha: source, platform: 'darwin-arm64'};
  writeFileSync(assessmentFile, JSON.stringify(incomplete));
  const missing = run(diagnostic, completedCollection, environment, checkout);
  assert.equal(missing.status, 0, missing.stderr);
  assert(!existsSync(join(evidence, 'diagnostic')));
  const latency = {operation: 'warm-status', p95Ms: 201, maxMs: 211};
  const exceeded = {...incomplete, status: 'failed', firstLatencyFailure: latency};
  writeFileSync(assessmentFile, JSON.stringify({...exceeded, sourceSha: 'b'.repeat(40)}));
  const foreign = run(diagnostic, completedCollection, environment, checkout);
  assert.notEqual(foreign.status, 0);
  assert.match(foreign.stderr, /Foreign Python phase diagnosis assessment/u);
  assert(!existsSync(join(evidence, 'diagnostic')));
  writeFileSync(assessmentFile, JSON.stringify(exceeded));
  const slow = run(diagnostic, completedCollection, environment, checkout);
  assert.equal(slow.status, 124, slow.stderr);
  const slowConfig = JSON.parse(readFileSync(join(evidence, 'diagnostic-guard.json'), 'utf8'));
  assert.equal(slowConfig.timeoutSeconds, 300);
  assert.equal(slowConfig.steps.length, 1);
  assert.equal(slowConfig.steps[0].command, python);
  assert.equal(slowConfig.steps[0].args[slowConfig.steps[0].args.indexOf('--operation') + 1], 'warm-status');
  assert.equal(readFileSync(assessmentFile, 'utf8'), JSON.stringify(exceeded));
});

test('the Python release assessor refuses absent or foreign evidence without using Gate A', () => {
  const sha = 'a'.repeat(40), manifestSha256 = 'b'.repeat(64);
  const stage = {sourceSha: sha, python: {manifestSha256}};
  const missing = assessPythonReleaseMeasurements(stage, 'linux-x64', {}, undefined);
  assert.equal(missing.status, 'incomplete');
  assert.equal(missing.publicLatency.status, 'incomplete');
  assert.deepEqual(missing.publicLatency.operations['warm-result'],
    {status: 'incomplete', failures: [], missing: ['original ordinary report']});
  assert(missing.publicLatency.missing.includes('original installed Python interpreter identity'));
  assert(missing.publicLatency.missing.includes('exact Python wheel Core Wasm module and platform AOT image'));
  assert(!missing.publicLatency.missing.some(reason => reason.includes('SQLite')));
  assert.equal(missing.fullPerformanceAccepted, false);
  assert(missing.missing.some(value => value.startsWith('cold-existing:')));
  assert(!missing.missing.some(value => value.startsWith('cold-new-run:')));
  for (const packageVersion of ['0.0.1', '0.0.2', '0.0.3']) {
    const selected = assessPythonReleaseMeasurements({...stage, python: {...stage.python, packageVersion}}, 'linux-x64', {}, undefined);
    assert.equal(Object.hasOwn(selected.publicLatency.operations, 'cold-new-run'), packageVersion === '0.0.3');
    assert.equal(selected.diagnosticGates.structure.missing.includes('cold-new-run'), packageVersion === '0.0.3');
  }
  assert(missing.missing.some(value => value.startsWith('warm-result:')));
  assert(missing.missing.includes('original installed Python interpreter identity'));
  assert.throws(() => assessPythonReleaseMeasurements(stage, 'linux-x64',
    {'warm-result': {sourceSha: 'f'.repeat(40), cohortSha256: manifestSha256, executionPath: 'python-sdk'}}, undefined),
    /Foreign Python ordinary release report/u);
});

test('Python final process evidence binds the protocol, each waited interpreter and the original close', t => {
  const runtime = {moduleSha256: 'd'.repeat(64), imageSha256: 'e'.repeat(64)};
  const stage = {sourceSha: 'a'.repeat(40), python: {
    manifestSha256: 'b'.repeat(64), packageVersion: '0.0.3', interpreter: '/isolated/venv/bin/python', runtime,
    interpreterIdentity: {python: '3.12.10', pythonExecutableSha256: 'c'.repeat(64)}}};
  const environment = {platform: 'linux', architecture: 'x86_64', ...stage.python.interpreterIdentity};
  const hash = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const resultHash = hash([{id: 1}]);
  const original = {namespaceId: 'original', authorityScopeCid: 'sha256:' + 'd'.repeat(64),
    runDefinitionCid: 'sha256:' + 'e'.repeat(64)};

  type Timing = {kind: string; startNs: number; observedNs: number; endNs: number;
    closeStartNs?: number; closeEndNs?: number; publicReturnNs?: number};
  type ObservationSample = {iteration: number; pid: number; wallNs: number; originalRun?: typeof original;
    actualSha256: string; completed: boolean; verified: boolean; publicTiming: Timing;
    statusRevision?: number; cpuUserUs?: number; cpuSystemUs?: number; cpuScope?: string;
    peakRssBytes?: number; rssScope?: string};
  type SeriesSample = ObservationSample & {cohortSha256: string; fixtureSha256: string; environmentSha256: string;
    historyProtocolSha256: string; stateId: string; hostId?: string};
  type Phase = {phase: string; event: string; monotonicNs: number};

  const coldStore = {device: '1', inode: '2'};
  const coldRef = (iteration: number) => ({...original, runDefinitionCid: 'sha256:' + iteration.toString(16).padStart(64, '0')});
  const issuance = (reference: typeof original, index: number) => ({reference,
    run: {key: 'namespace:11:client_runs:sha256:' + index.toString(16).padStart(64, '0'), generation: '3', sha256: '1'.repeat(64)},
    locator: {key: 'namespace:26:client_run_reference_index:' + createHash('sha256').update(
      [reference.namespaceId, reference.authorityScopeCid, reference.runDefinitionCid].join('\0')).digest('hex'),
      generation: '0', sha256: '2'.repeat(64)},
    submission: {key: 'namespace:24:client_submitted_intents:sha256:' + index.toString(16).padStart(64, '0'),
      generation: '2', sha256: '3'.repeat(64)}});
  const closedDelivery = (count: number, run = 0) => {
    const cid = (position: number) => 'sha256:' + (run * 1000 + position).toString(16).padStart(64, '0');
    const carrier = {device: '5', inode: String(run + 20), indexCid: cid(100), runReceiptCid: cid(101), bindingCid: cid(102),
      materialCid: cid(103), manifestCid: cid(104), artifactCid: cid(105), physicalBytes: 10,
      physicalSha256: resultHash, sealedRecordSha256: 'b'.repeat(64)};
    const attempts = Array.from({length: count}, (_, index) => ({attemptCid: cid(index * 10 + 201),
      recordCid: cid(index * 10 + 202), receiptCid: cid(index * 10 + 203), grantCid: cid(index * 10 + 204),
      egressAdmissionCid: cid(index * 10 + 205), custodySha256: 'c'.repeat(64),
      artifactCid: carrier.artifactCid, manifestCid: carrier.manifestCid}));
    return {carrier, attempts, counts: {clockRecords: count, attemptLocators: count, terminalHeads: count}};
  };

  function makeReport(name: string, count = 30) {
    const protocol = {adapter: 'python', operation: name, fixture: 'SELECT 1 AS id', resultName: 'answer'};
    const binding = {cohortSha256: stage.python.manifestSha256, fixtureSha256: ordinarySeedCaseSha256(name),
      environmentSha256: hash(environment), historyProtocolSha256: hash(protocol)};
    const resources = {wallNs: 1e6, cpuUserUs: 1, cpuSystemUs: 0, cpuScope: 'actual child',
      peakRssBytes: 4096, rssScope: 'child high water'};
    const timing: Timing = {kind: 'process-result-close', startNs: 1, observedNs: 10,
      closeStartNs: 20, closeEndNs: 30, endNs: 31};
    const state = '/isolated/existing-state';
    const phases = (operation: string): Phase[] => ([['import', 1, 2], ['open', 3, 4],
      operation === 'cold-existing' ? ['attach-original', 5, 7] : [operation === 'cold-new-run' ? 'new-result' : 'seed-result', 5, 10],
      ['close', 20, 30]] satisfies [string, number, number][]).flatMap(([phase, entered, returned]) =>
      [{phase, event: 'entered', monotonicNs: entered}, {phase, event: 'returned', monotonicNs: returned}]);
    const child = (operation: string, pid: number, stateId: string) => ({...resources, pid, originalRun: original,
      actualSha256: resultHash, publicTiming: {...timing}, cleanup: {closed: true}, samples: [] as ObservationSample[], phases: phases(operation) as Phase[] | undefined,
      route: {operation, stateId, fixture: protocol.fixture, resultName: protocol.resultName,
        fixtureSha256: ordinarySeedCaseSha256(operation)},
      command: {executable: stage.python.interpreter, pid, code: 0, wallNs: resources.wallNs,
        startedNs: 1, endedNs: 1 + resources.wallNs,
        cpuUserUs: resources.cpuUserUs, cpuSystemUs: resources.cpuSystemUs, cpuScope: resources.cpuScope,
        childReportedMaximumRssBytes: resources.peakRssBytes, memoryScope: resources.rssScope,
        args: ['-I', '-B', '/source/scripts/benchmark-ordinary-processes.py', '--sample', '/isolated/config.json']}});
    const cold = name === 'cold-existing', coldNew = name === 'cold-new-run';
    const observations: ReturnType<typeof child>[] = [], samples: SeriesSample[] = [];
    for (let iteration = 0; iteration < count; iteration++) {
      const stateId = cold || coldNew ? state : '/isolated/new-state-' + iteration;
      const pid = 100 + iteration;
      const sample = {...resources, ...binding, pid, iteration, stateId, completed: true, verified: true,
        publicTiming: {...timing}, actualSha256: resultHash, originalRun: original};
      const observed = child(name, pid, stateId);
      if (coldNew) sample.originalRun = observed.originalRun = coldRef(iteration);
      if (cold) observed.samples.push({iteration: 0, pid, wallNs: 2, originalRun: original,
        actualSha256: resultHash, completed: true, verified: true,
        publicTiming: {kind: 'public-result', startNs: 8, publicReturnNs: 9, observedNs: 10, endNs: 10}});
      observations.push(observed);
      samples.push(sample);
    }
    const seedRows = issuance(original, 0);
    const seedSnapshot = {client_runs: [seedRows.run], client_run_reference_index: [seedRows.locator],
      client_submitted_intents: [seedRows.submission]};
    const refs = [original, ...observations.map(({originalRun}) => originalRun)];
    return {sourceSha: stage.sourceSha, executionPath: 'python-sdk', ...binding, environment, protocol, observations,
      ...(cold || coldNew ? {seed: child('first-init', 99, state)} : {}),
      ...(cold ? {coldSavedPopulation: {sameRun: true, newRuns: 0, seedPid: 99, reopenedPid: 99 + count,
        seedClosed: true, reopenedClosed: true, originalRun: original, reopenedRun: original,
        beforeStore: coldStore, afterStore: coldStore, before: seedSnapshot, after: seedSnapshot,
        deliveries: {before: closedDelivery(1), after: closedDelivery(count + 1)}}} : {}),
      ...(coldNew ? {coldNewRunSeedStore: coldStore, coldNewRunInventory: {status: 'observed', store: coldStore,
        lineage: refs.map(issuance), acknowledgements: refs.map((reference, run) => ({reference, ...closedDelivery(1, run)}))}} : {}),
      cleanup: {closed: true}, installedPayloadsUnchanged: true,
      functional: {rows: [{operation: name, completed: true, actualSha256: resultHash, expectedSha256: resultHash}]},
      latency: [{operation: name, ...binding, mode: 'final', load: 'isolated', profiled: false, samples}] as
        [{operation: string; mode: string; load: string; profiled: boolean; samples: SeriesSample[]} & typeof binding]};
  }
  type BaseReport = ReturnType<typeof makeReport>;
  type ObservedChild = BaseReport['observations'][number] & {seedStatusRevision?: number};
  type Report = Omit<BaseReport, 'observations' | 'seed'> & {
    observations: ObservedChild[];
    seed?: Omit<ObservedChild, 'actualSha256'> & {actualSha256?: string};
    reopen?: typeof runtime & {boundary: typeof boundary};
    boundaries?: {sourceSha: string; cohortSha256: string; environmentSha256: string;
      historyProtocolSha256: string; rows: (typeof boundary)[]};
    warmRunInventory?: {status: string; store: {device: string; inode: string}; lineage?: (typeof lineage)[number][]};
    failedObservation?: ObservedChild;
    firstFailure?: {name: string; message: string};
  };
  function originalFiles(observation: ObservedChild | NonNullable<Report['seed']>) {
    const {command, wallNs, cpuUserUs, cpuSystemUs, cpuScope, peakRssBytes, rssScope, ...child} = observation;
    return {sample: Buffer.from(JSON.stringify(child)), wait: Buffer.from(JSON.stringify(command))};
  }
  type ChildFiles = ReturnType<typeof originalFiles>;
  const assess = (name: string, report: Report, children?: ReadonlyMap<string, ChildFiles>) =>
    assessPythonReleaseMeasurements(stage, 'linux-x64', {[name]: report}, undefined, {[name]: {children}});
  const processFiles = (report: Report) => new Map(report.observations.map((child, index) => [String(index), originalFiles(child)]));

  const name = 'first-init', report = makeReport(name);
  let changed: Report = structuredClone(report);
  changed.observations[1].pid = changed.observations[1].command.pid = changed.latency[0].samples[1].pid = 100;
  const repeated = assess(name, changed).gates[name];
  assert.equal(repeated.status, 'failed');
  assert.match(repeated.process!.failures.join(' '), /distinct successful original Python child/u);
  const accepted = assess(name, report, processFiles(report));
  assert.equal(accepted.gates[name].process!.status, 'passed');
  assert.equal(accepted.gates[name].status, 'passed');
  assert.equal(accepted.publicLatency.operations[name].status, 'passed');
  assert.equal(accepted.publicLatency.status, 'incomplete');
  assert.equal(accepted.fullPerformanceAccepted, false);
  changed = structuredClone(report);
  const shiftedWait = changed.observations[0].command;
  shiftedWait.startedNs++;
  shiftedWait.endedNs++;
  const shifted = assess(name, changed, processFiles(changed)).gates[name];
  assert.match(shifted.process!.failures.join(' '), /public clock escaped the original Python wait/u);
  changed = structuredClone(report);
  Reflect.deleteProperty(changed.observations[0].command, 'startedNs');
  assert.match(assess(name, changed, processFiles(changed)).gates[name].process!.missing.join(' '),
    /original Python launch and exit clocks/u);
  changed = structuredClone(report);
  changed.observations[0].command.endedNs--;
  assert.match(assess(name, changed, processFiles(changed)).gates[name].process!.failures.join(' '),
    /public clock escaped the original Python wait/u);
  changed = structuredClone(report);
  changed.latency[0].samples[0].wallNs = ++changed.observations[0].wallNs;
  assert.match(assess(name, changed, processFiles(changed)).gates[name].process!.failures.join(' '),
    /cold timing differs from the original launch-to-exit wait/u);
  for (const identity of [{python: '3.12.11'}, {pythonExecutableSha256: 'a'.repeat(64)}]) {
    const foreign = structuredClone(report);
    Object.assign(foreign.environment, identity);
    foreign.environmentSha256 = foreign.latency[0].environmentSha256 = hash(foreign.environment);
    for (const row of foreign.latency[0].samples) row.environmentSha256 = foreign.environmentSha256;
    assert.throws(() => assess(name, foreign, processFiles(foreign)), /Foreign installed Python measurement interpreter/u);
  }
  changed = structuredClone(report);
  delete changed.observations[0].phases;
  assert.match(assess(name, changed).gates[name].process!.missing.join(' '), /original public phase clocks/u);
  changed = structuredClone(report);
  changed.observations[0].phases!.at(-2)!.monotonicNs++;
  assert.match(assess(name, changed).gates[name].process!.failures.join(' '), /public phase order or clocks differ/u);
  const belowMinimum = assess(name, makeReport(name, 29)).gates[name];
  assert(belowMinimum.missing.includes('30 successful raw samples'));
  assert.equal(belowMinimum.summary.p95Ms, null);
  const additional = makeReport(name, 31);
  const aboveMinimum = assess(name, additional, processFiles(additional)).gates[name];
  assert.equal(aboveMinimum.status, 'passed');
  assert.equal(aboveMinimum.summary.count, 31);
  assert.equal(aboveMinimum.summary.p95Ms, 1);
  function setColdWall(candidate: Report, index: number, wallNs: number) {
    candidate.latency[0].samples[index].wallNs = candidate.observations[index].wallNs = wallNs;
    const wait = candidate.observations[index].command;
    wait.wallNs = wallNs;
    wait.endedNs = wait.startedNs + wallNs;
  }
  const border = makeReport(name, 32);
  for (let index = 29; index < 32; index++) {
    setColdWall(border, index, (index === 31 ? 8000 : 5000) * 1e6);
  }
  const atLimits = assess(name, border, processFiles(border));
  assert.equal(atLimits.latencyProfile, pythonLatencyProfile);
  assert.equal(atLimits.gates[name].status, 'passed');
  assert.deepEqual([atLimits.gates[name].summary.p95Ms, atLimits.gates[name].summary.maxMs], [5000, 8000]);
  assert.equal(atLimits.firstLatencyFailure, undefined);
  const tooLong = structuredClone(border);
  setColdWall(tooLong, 31, 8001e6);
  const aboveMax = assess(name, tooLong, processFiles(tooLong));
  assert(aboveMax.gates[name].failures.includes('public E2E observed max exceeds 8000ms'));
  assert(!aboveMax.gates[name].failures.includes('public E2E p95 exceeds 5000ms'));
  assert.deepEqual(aboveMax.firstLatencyFailure, {operation: name, p95Ms: 5000, maxMs: 8001});
  const slowTail = makeReport(name, 32);
  for (let index = 29; index < 32; index++) {
    setColdWall(slowTail, index, 5001e6);
  }
  const allAttempts = assess(name, slowTail).gates[name];
  assert.equal(allAttempts.summary.count, 32);
  assert.equal(allAttempts.summary.p95Ms, 5001);
  assert.equal(allAttempts.summary.maxMs, 5001);
  assert.equal(allAttempts.status, 'failed');
  assert.equal(assess(name, slowTail).firstLatencyFailure, undefined);
  const verifiedSlow = assess(name, slowTail, processFiles(slowTail));
  assert.deepEqual(verifiedSlow.firstLatencyFailure, {operation: 'first-init', p95Ms: 5001, maxMs: 5001});
  assert.equal(verifiedSlow.publicLatency.status, 'failed');
  assert(verifiedSlow.publicLatency.operations[name].failures.includes('public E2E p95 exceeds 5000ms'));
  assert.equal(verifiedSlow.fullPerformanceAccepted, false);
  const diagnosticSlow = structuredClone(slowTail);
  diagnosticSlow.latency[0].mode = 'diagnostic';
  assert.equal(assess(name, diagnosticSlow, processFiles(diagnosticSlow)).firstLatencyFailure, undefined);
  const wrongResult = structuredClone(slowTail);
  wrongResult.functional.rows[0].actualSha256 = '9'.repeat(64);
  assert.equal(assess(name, wrongResult, processFiles(wrongResult)).firstLatencyFailure, undefined);
  assert.equal(accepted.firstLatencyFailure, undefined);
  changed = structuredClone(report);
  changed.observations = [];
  assert.equal(assess(name, changed).gates[name].status, 'incomplete');
  changed = structuredClone(report);
  const nativeClock = {kind: 'cli-result-exit', startNs: 1, exitNs: 9, observedNs: 10, endNs: 11};
  changed.observations[0].publicTiming = changed.latency[0].samples[0].publicTiming = nativeClock;
  assert.match(assess(name, changed).gates[name].process!.failures.join(' '), /public Result and original close/u);
  changed = structuredClone(report);
  changed.observations[0].cleanup.closed = false;
  assert.equal(assess(name, changed).gates[name].status, 'failed');
  changed = structuredClone(report);
  changed.protocol.operation = 'warm-select';
  const protocolHash = hash(changed.protocol);
  changed.historyProtocolSha256 = changed.latency[0].historyProtocolSha256 = protocolHash;
  for (const row of changed.latency[0].samples) row.historyProtocolSha256 = protocolHash;
  assert.throws(() => assess(name, changed), /Foreign Python platform or protocol/u);
  changed = structuredClone(report);
  changed.protocol.fixture = 'SELECT 99 AS id';
  changed.historyProtocolSha256 = changed.latency[0].historyProtocolSha256 = hash(changed.protocol);
  for (const row of changed.latency[0].samples) row.historyProtocolSha256 = changed.historyProtocolSha256;
  assert.throws(() => assess(name, changed), /Foreign Python platform or protocol/u);
  changed = structuredClone(report);
  changed.latency[0].fixtureSha256 = '0'.repeat(64);
  for (const row of changed.latency[0].samples) row.fixtureSha256 = changed.latency[0].fixtureSha256;
  assert.throws(() => assess(name, changed), /Foreign Python workload identity/u);
  changed = structuredClone(report);
  const wrongOutput = hash([{id: 99}]);
  changed.functional.rows[0].actualSha256 = changed.functional.rows[0].expectedSha256 = wrongOutput;
  for (const row of changed.latency[0].samples) row.actualSha256 = wrongOutput;
  for (const child of changed.observations) child.actualSha256 = wrongOutput;
  assert.match(assess(name, changed).failures.join(' '), /independent typed result oracle differs/u);

  const cold: Report = makeReport('cold-existing');
  assert.equal(assess('cold-existing', cold).gates['cold-existing'].process!.status, 'passed');
  const assessCold = (value: Report) => assess('cold-existing', value).gates['cold-existing'].process!;
  const withoutSavedPopulation = structuredClone(cold);
  delete withoutSavedPopulation.coldSavedPopulation;
  assert.match(assessCold(withoutSavedPopulation).missing.join(' '), /cold Saved Run and durable acknowledgements/u);
  for (const packageVersion of ['0.0.1', '0.0.2', undefined]) {
    const old = {...stage, python: {...stage.python, packageVersion}};
    const children = processFiles(withoutSavedPopulation).set('seed', originalFiles(withoutSavedPopulation.seed!));
    const previous = assessPythonReleaseMeasurements(old, 'linux-x64', {'cold-existing': withoutSavedPopulation},
      undefined, {'cold-existing': {children}});
    assert.equal(previous.gates['cold-existing'].status, 'passed');
    assert.equal(Object.hasOwn(previous.publicLatency.operations, 'cold-new-run'), false);
  }
  const coldNew: Report = makeReport('cold-new-run');
  const assessColdNew = (value: Report) => assess('cold-new-run', value,
    processFiles(value).set('seed', originalFiles(value.seed!))).gates['cold-new-run'];
  assert.equal(assessColdNew(coldNew).status, 'passed');
  assert.deepEqual([assessColdNew(coldNew).target.p95Ms, assessColdNew(coldNew).target.maxMs], [2000, 4000]);
  changed = structuredClone(coldNew);
  changed.observations[0].originalRun = changed.latency[0].samples[0].originalRun = original;
  assert.match(assessColdNew(changed).failures.join(' '), /did not issue a distinct Run/u);
  changed = structuredClone(coldNew);
  changed.coldNewRunInventory!.acknowledgements.pop();
  assert.match(assessColdNew(changed).failures.join(' '), /acknowledgement differs/u);
  for (const role of ['recordCid', 'receiptCid', 'grantCid', 'egressAdmissionCid'] as const) {
    changed = structuredClone(coldNew);
    const [seed, sample] = changed.coldNewRunInventory!.acknowledgements;
    sample.attempts[0][role] = seed.attempts[0][role];
    assert.match(assessColdNew(changed).failures.join(' '), /acknowledgement differs/u);
  }
  changed = structuredClone(coldNew);
  changed.coldNewRunInventory!.acknowledgements[1].carrier.physicalSha256 = wrongOutput;
  assert.match(assessColdNew(changed).failures.join(' '), /acknowledgement differs/u);
  changed = structuredClone(coldNew);
  changed.coldNewRunInventory!.store = {...coldStore, inode: '90'};
  assert.match(assessColdNew(changed).failures.join(' '), /changed its seeded Store/u);
  changed = structuredClone(cold);
  changed.coldSavedPopulation!.newRuns = 1;
  assert.match(assessCold(changed).failures.join(' '), /changed its seed/u);
  changed = structuredClone(cold);
  changed.coldSavedPopulation!.deliveries.before.carrier.physicalBytes++;
  changed.coldSavedPopulation!.deliveries.after.carrier.physicalBytes++;
  assert.match(assessCold(changed).failures.join(' '), /changed its seed/u);
  changed = structuredClone(cold);
  delete changed.seed!.actualSha256;
  assert.match(assessCold(changed).missing.join(' '), /cold seed: original Result digest/u);
  changed = structuredClone(cold);
  changed.seed!.actualSha256 = wrongOutput;
  assert.match(assessCold(changed).failures.join(' '), /cold seed: independent Result oracle differs/u);
  changed = structuredClone(cold);
  changed.seed!.samples = [changed.observations[0].samples[0]];
  assert.match(assessCold(changed).failures.join(' '), /cold seed: unexpected additional Result observation/u);
  changed = structuredClone(cold);
  changed.observations[1].originalRun = {...original, namespaceId: 'replacement'};
  assert.match(assessCold(changed).failures.join(' '), /different original Run/u);
  changed = structuredClone(cold);
  changed.latency[0].samples[1].originalRun = {...original, namespaceId: 'replacement'};
  assert.match(assessCold(changed).failures.join(' '), /measurement used a different original Run/u);
  changed = structuredClone(cold);
  delete changed.latency[0].samples[1].originalRun;
  assert.match(assessCold(changed).missing.join(' '), /measurement original Run reference/u);
  changed = structuredClone(cold);
  changed.observations[1].samples[0].publicTiming = {kind: 'public-result', startNs: 30, observedNs: 32, endNs: 32};
  assert.match(assessCold(changed).failures.join(' '), /Result clock differs from the original process/u);

  const diagnostic: Report = makeReport('cold-existing', 1);
  diagnostic.latency[0].mode = 'diagnostic';
  const [reopened] = diagnostic.observations;
  const cwd = '/isolated/diagnostic-reopen', state = join(cwd, 'existing-state');
  for (const [label, child, start] of [['seed', diagnostic.seed!, 1], ['0', reopened, 3]] as const) {
    child.route.stateId = state;
    Object.assign(child.command, {cwd, startedNs: start, endedNs: start + 1});
    child.command.args[4] = join(cwd, label + '-config.json');
  }
  diagnostic.latency[0].samples[0].stateId = state;
  const locator = createHash('sha256').update(Object.values(original).join('\0')).digest('hex');
  const inventory = Object.fromEntries(Object.entries({client_runs: 'run', client_submitted_intents: 'submission',
    client_run_reference_index: locator}).map(([role, key]) => [role,
    [{key: `namespace:${role.length}:${role}:${key}`, generation: '0', sha256: 'd'.repeat(64)}]]));
  const store = {device: '1', inode: '2'};
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const manifestCid = cid('1'), artifactCid = cid('2');
  const originalDelivery = {manifestCid, artifactCid, attemptCid: cid('3'), recordCid: cid('4'),
    receiptCid: cid('5'), grantCid: cid('6'), egressAdmissionCid: cid('7'), custodySha256: '3'.repeat(64)};
  const savedDelivery = {manifestCid, artifactCid, attemptCid: cid('8'), recordCid: cid('9'),
    receiptCid: cid('a'), grantCid: cid('b'), egressAdmissionCid: cid('c'), custodySha256: '4'.repeat(64)};
  const carrier = {manifestCid, artifactCid, indexCid: cid('d'), runReceiptCid: cid('e'), bindingCid: cid('f'),
    materialCid: cid('0'), physicalBytes: 10, physicalSha256: '1'.repeat(64), sealedRecordSha256: '2'.repeat(64),
    device: '1', inode: '3'};
  const delivery = (attempts: (typeof originalDelivery)[]) => ({attempts, carrier, counts: {clockRecords: attempts.length,
    attemptLocators: attempts.length, terminalHeads: attempts.length}});
  const boundary: {case: string; sameRun: boolean; newRuns: number; seedPid: number; reopenedPid: number;
    seedClosed: boolean; reopenedClosed: boolean; originalRun: typeof original; reopenedRun: typeof original;
    before: typeof inventory; after: typeof inventory; beforeStore: typeof store; afterStore: typeof store;
    deliveries: {before?: ReturnType<typeof delivery>; after: ReturnType<typeof delivery>}} = {case: 'reopen-cache-miss', sameRun: true, newRuns: 0, seedPid: diagnostic.seed!.pid, reopenedPid: reopened.pid,
    seedClosed: true, reopenedClosed: true, originalRun: original, reopenedRun: original, before: inventory, after: inventory,
    beforeStore: store, afterStore: store,
    deliveries: {before: delivery([originalDelivery]),
      after: delivery([savedDelivery, originalDelivery])}};
  diagnostic.reopen = {...runtime, boundary};
  const coldRoute = 'cold-existing';
  const {sourceSha, cohortSha256, environmentSha256, historyProtocolSha256} = cold;
  cold.boundaries = {sourceSha, cohortSha256, environmentSha256, historyProtocolSha256, rows: [boundary]};
  const diagnosticFiles = new Map([['seed', originalFiles(diagnostic.seed!)], ['0', originalFiles(reopened)]]);
  const reopenGate = (measurements: Buffer | undefined, children: ReadonlyMap<string, ChildFiles>) => {
    const originals = {boundaryDiagnostics: {reopen: {measurements, children}}} as
      NonNullable<Parameters<typeof assessPythonReleaseMeasurements>[4]>;
    return assessPythonReleaseMeasurements(stage, 'linux-x64', {[coldRoute]: cold},
      undefined, originals).diagnosticGates.boundaries;
  };
  const diagnosticBytes = Buffer.from(JSON.stringify(diagnostic));
  assert(reopenGate(undefined, diagnosticFiles).missing.includes('reopen-cache-miss'));
  assert(reopenGate(diagnosticBytes, new Map([['seed', diagnosticFiles.get('seed')!]])).missing.includes('reopen-cache-miss'));
  const reopenResult = reopenGate(diagnosticBytes, diagnosticFiles);
  assert.equal(reopenResult.reopenDiagnostic!.status, 'passed', reopenResult.reopenDiagnostic!.failures.join(' '));
  assert(!reopenResult.missing.includes('reopen-cache-miss'));
  const checkDeliveryBoundary = (change: (value: typeof boundary) => void) => {
    const changed = structuredClone(boundary);
    change(changed);
    cold.boundaries!.rows = [changed];
    try {
      const bytes = Buffer.from(JSON.stringify({...diagnostic, reopen: {...runtime, boundary: changed}}));
      return reopenGate(bytes, diagnosticFiles);
    } finally {
      cold.boundaries!.rows = [boundary];
    }
  };
  assert(checkDeliveryBoundary(value => delete value.deliveries.before).missing.includes('reopen-cache-miss'));
  assert.match(checkDeliveryBoundary(value => { value.deliveries.after.carrier = {...carrier, inode: '4'}; })
    .failures.join(' '), /changed the seed carrier/u);
  assert.match(checkDeliveryBoundary(value => {
    const before = value.deliveries.before!.attempts[0];
    const seed = value.deliveries.after.attempts[1];
    value.deliveries.after.attempts[1] = {...seed, custodySha256: '5'.repeat(64)};
    assert.equal(before.custodySha256, originalDelivery.custodySha256);
  }).failures.join(' '), /changed the seed carrier or original delivery/u);
  const foreignReopen = structuredClone(diagnostic);
  foreignReopen.reopen!.imageSha256 = 'f'.repeat(64);
  assert.throws(() => reopenGate(Buffer.from(JSON.stringify(foreignReopen)), diagnosticFiles),
    /Foreign cold Saved reopen cohort, protocol or runtime/u);
  const wrongWait = new Map(diagnosticFiles);
  wrongWait.set('0', {...wrongWait.get('0')!, wait: diagnosticFiles.get('seed')!.wait});
  assert.match(reopenGate(diagnosticBytes, wrongWait).failures.join(' '), /differs from the original wait receipt/u);
  delete cold.boundaries;

  const root = mkdtempSync(join(tmpdir(), 'actql-rc-python-process-files-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const staging = join(root, 'staging.json');
  writeFileSync(staging, JSON.stringify(stage));
  const cli = () => {
    const result = spawnSync(process.execPath, [fileURLToPath(new URL('./operation-performance.mjs', import.meta.url)),
      '--python-release', staging, '--platform', 'linux-x64', '--measurements', root], {encoding: 'utf8', timeout: 10000});
    assert.ifError(result.error);
    assert.equal(result.status, 1, result.stderr);
    const receipt: ReturnType<typeof assessPythonReleaseMeasurements> = JSON.parse(result.stdout);
    assert.equal(receipt.fullPerformanceAccepted, false);
    return receipt;
  };
  const coldDirectory = join(root, 'cold-existing'), coldReport = join(coldDirectory, 'measurements.json');
  const coldFiles = () => cli().gates['cold-existing'].coldProcessReceipts!;
  mkdirSync(coldDirectory);
  writeFileSync(coldReport, JSON.stringify(cold));
  assert.match(coldFiles().missing.join(' '), /cold child seed: original child and wait receipts/u);
  const originals = processFiles(cold).set('seed', originalFiles(cold.seed!));
  for (const [label, files] of originals) {
    writeFileSync(join(coldDirectory, label + '-child.json'), files.sample);
    writeFileSync(join(coldDirectory, label + '.command.json'), files.wait);
  }
  const qualifiedCold = cli().gates['cold-existing'];
  assert.equal(qualifiedCold.status, 'passed');
  assert.equal(cli().publicLatency.operations['cold-existing'].status, 'passed');
  assert.equal(Object.keys(qualifiedCold.coldProcessReceipts!.receipts!).length, 31);
  assert.equal(qualifiedCold.coldProcessReceipts!.receipts!.seed.sampleSha256,
    createHash('sha256').update(originals.get('seed')!.sample).digest('hex'));
  const extraColdWait = join(coldDirectory, '30.command.json'), extraColdChild = join(coldDirectory, '31-child.json');
  writeFileSync(extraColdWait, originals.get('0')!.wait);
  writeFileSync(extraColdChild, originals.get('0')!.sample);
  const unreportedCold = cli();
  assert.equal(unreportedCold.gates['cold-existing'].status, 'failed');
  assert.equal(unreportedCold.publicLatency.operations['cold-existing'].status, 'failed');
  assert.deepEqual(unreportedCold.gates['cold-existing'].coldProcessReceipts?.unreportedReceipts, [
    {label: '30', waitSha256: createHash('sha256').update(originals.get('0')!.wait).digest('hex')},
    {label: '31', sampleSha256: createHash('sha256').update(originals.get('0')!.sample).digest('hex')},
  ]);
  rmSync(extraColdWait);
  rmSync(extraColdChild);
  assert.equal(cli().gates['cold-existing'].status, 'passed');
  const firstSaved = join(coldDirectory, '0-child.json'), firstCommand = join(coldDirectory, '0.command.json');
  writeFileSync(firstSaved, originals.get('1')!.sample);
  assert.match(coldFiles().failures.join(' '), /cold child 0: differs from the original child receipt/u);
  writeFileSync(firstSaved, originals.get('0')!.sample);
  writeFileSync(firstCommand, '{');
  assert.match(coldFiles().failures.join(' '), /cold child 0: invalid receipt JSON/u);
  writeFileSync(firstCommand, originals.get('0')!.wait);
  changed = structuredClone(cold);
  changed.latency[0].samples[0].cpuUserUs = changed.observations[0].cpuUserUs = 99;
  writeFileSync(coldReport, JSON.stringify(changed));
  assert.match(coldFiles().failures.join(' '), /cold child 0: differs from the original wait receipt/u);
  writeFileSync(coldReport, JSON.stringify(cold));

  const warm: Report = makeReport('warm-select');
  const child = warm.observations[0];
  warm.observations = [child];
  const observation = {iteration: 0, pid: child.pid, wallNs: 1, originalRun: {...original, runDefinitionCid: 'sha256:' + 'f'.repeat(64)},
    cpuUserUs: child.cpuUserUs, cpuSystemUs: child.cpuSystemUs, cpuScope: child.cpuScope,
    peakRssBytes: child.peakRssBytes, rssScope: child.rssScope, completed: true, verified: true,
    publicTiming: {kind: 'public-result', startNs: 11, publicReturnNs: 11, observedNs: 12, endNs: 12}, actualSha256: resultHash};
  child.samples = [observation];
  warm.latency[0].samples = [{...warm.latency[0].samples[0], ...observation, hostId: String(child.pid)}];
  assert.equal(assess('warm-select', warm).gates['warm-select'].process!.status, 'passed');
  const status = structuredClone(warm);
  const statusName = 'warm-status';
  status.protocol.operation = statusName;
  status.historyProtocolSha256 = hash(status.protocol);
  status.fixtureSha256 = ordinarySeedCaseSha256(statusName);
  const statusSeries = status.latency[0];
  Object.assign(statusSeries, {operation: statusName, fixtureSha256: status.fixtureSha256,
    historyProtocolSha256: status.historyProtocolSha256});
  const statusChild = status.observations[0];
  statusChild.route.operation = statusName;
  statusChild.route.fixtureSha256 = status.fixtureSha256;
  statusChild.phases!.splice(-2, 0, ...['entered', 'returned'].map(event =>
    ({phase: 'seed-status', event, monotonicNs: 10})));
  statusChild.seedStatusRevision = 7;
  const statusHash = hash({status: 'succeeded'});
  const statusRow = {originalRun: original, statusRevision: 7, actualSha256: statusHash};
  Object.assign(statusChild.samples[0], statusRow);
  Object.assign(statusSeries.samples[0], statusRow, {fixtureSha256: status.fixtureSha256,
    historyProtocolSha256: status.historyProtocolSha256});
  for (const sample of [statusChild.samples[0], statusSeries.samples[0]]) sample.publicTiming.kind = 'public-status';
  const statusProcess = (candidate: Report) => assess(statusName, candidate).gates[statusName].process!;
  assert.equal(statusProcess(status).status, 'passed');
  const absentStatus = structuredClone(status);
  delete absentStatus.observations[0].seedStatusRevision;
  delete absentStatus.observations[0].samples[0].statusRevision;
  assert.deepEqual(statusProcess(absentStatus).missing,
    ['warm process: original seed status revision', 'sample 0: original returned status revision']);
  const changedStatus = structuredClone(status);
  changedStatus.observations[0].samples[0].statusRevision = changedStatus.latency[0].samples[0].statusRevision = 8;
  assert.deepEqual(statusProcess(changedStatus).failures, ['sample 0: original status revision changed']);
  changedStatus.observations[0].samples[0].statusRevision = 7;
  assert.deepEqual(statusProcess(changedStatus).failures, ['sample 0: status revision differs from the original child']);

  const statusDirectory = join(root, statusName);
  mkdirSync(statusDirectory);
  function statusSequence(startNs: number) {
    const candidate = structuredClone(status);
    const child = candidate.observations[0];
    const series = candidate.latency[0];
    const second = {...child.samples[0], iteration: 1,
      publicTiming: {kind: 'public-status', startNs, publicReturnNs: startNs, observedNs: startNs + 1, endNs: startNs + 1}};
    child.samples.push(second);
    series.samples.push({...series.samples[0], ...second});
    const binding = Object.fromEntries((['cohortSha256', 'fixtureSha256', 'environmentSha256',
      'historyProtocolSha256', 'operation', 'mode'] as const).map(key => [key, series[key]]));
    writeFileSync(join(statusDirectory, 'measurements.json'), JSON.stringify(candidate));
    writeFileSync(join(statusDirectory, '0-samples.jsonl'), child.samples.map(row =>
      JSON.stringify({...binding, sourceSha: stage.sourceSha, ...row}) + '\n').join(''));
    const files = originalFiles(child);
    writeFileSync(join(statusDirectory, '0-child.json'), files.sample);
    writeFileSync(join(statusDirectory, '0.command.json'), files.wait);
    return cli().gates[statusName];
  }
  assert.equal(statusSequence(12).warmSampleStream!.status, 'passed');
  const overlapping = statusSequence(11);
  assert.equal(overlapping.process!.status, 'passed');
  assert.equal(overlapping.warmProcessReceipts!.status, 'passed');
  assert.deepEqual(overlapping.warmSampleStream!.failures, ['warm JSONL row 1: public timing overlaps an earlier operation']);
  assert.equal(overlapping.status, 'failed');
  rmSync(statusDirectory, {recursive: true});
  changed = structuredClone(warm);
  changed.observations[0].samples[0].publicTiming.publicReturnNs = changed.latency[0].samples[0].publicTiming.publicReturnNs = 13;
  assert.match(assess('warm-select', changed).gates['warm-select'].process!.failures.join(' '),
    /differs from the original Python child observation/u);

  const route = join(root, 'warm-select');
  const reportPath = join(route, 'measurements.json'), rawPath = join(route, '0-samples.jsonl');
  mkdirSync(route);
  writeFileSync(reportPath, JSON.stringify(warm));
  const stream = () => cli().gates['warm-select'].warmSampleStream!;
  const binding = Object.fromEntries((['cohortSha256', 'fixtureSha256', 'environmentSha256', 'historyProtocolSha256',
    'operation', 'mode'] as const).map(key => [key, warm.latency[0][key]]));
  const row = {...binding, sourceSha: stage.sourceSha, ...observation};
  const line = JSON.stringify(row) + '\n';
  assert.match(stream().missing.join(' '), /original warm JSONL/u);
  writeFileSync(rawPath, line);
  assert.deepEqual(stream(), {status: 'passed', failures: [], missing: [],
    streamSha256: createHash('sha256').update(line).digest('hex'), completeRows: 1});
  assert.match(cli().gates['warm-select'].warmProcessReceipts!.missing.join(' '), /warm child 0: original child and wait receipts/u);
  const warmFiles = originalFiles(child);
  writeFileSync(join(route, '0-child.json'), warmFiles.sample);
  writeFileSync(join(route, '0.command.json'), warmFiles.wait);
  assert.equal(cli().gates['warm-select'].warmProcessReceipts!.status, 'passed');
  const history = () => cli().gates['warm-select'].warmRunHistory!;
  assert(history().missing.includes('closed original SQLite Run and locator inventory'));
  const qualifiedPublic = structuredClone(warm);
  const qualifiedChild = qualifiedPublic.observations[0];
  const qualifiedSeries = qualifiedPublic.latency[0];
  qualifiedChild.samples = Array.from({length: 100}, (_, iteration) => {
    const startNs = 11 + 2 * iteration;
    return {...observation, iteration,
      originalRun: {...original, runDefinitionCid: 'sha256:' + (iteration + 1).toString(16).padStart(64, '0')},
      publicTiming: {kind: 'public-result', startNs, publicReturnNs: startNs, observedNs: startNs + 1, endNs: startNs + 1}};
  });
  qualifiedSeries.samples = qualifiedChild.samples.map(sample => ({...warm.latency[0].samples[0], ...sample}));
  Object.assign(qualifiedChild.publicTiming, {closeStartNs: 220, closeEndNs: 230, endNs: 231});
  qualifiedChild.phases!.at(-2)!.monotonicNs = 220;
  qualifiedChild.phases!.at(-1)!.monotonicNs = 230;
  const publicStream = qualifiedChild.samples.map(sample => JSON.stringify({...binding, sourceSha: stage.sourceSha, ...sample}) + '\n');
  writeFileSync(reportPath, JSON.stringify(qualifiedPublic));
  writeFileSync(rawPath, publicStream.join(''));
  writeFileSync(join(route, '0-child.json'), originalFiles(qualifiedChild).sample);
  const qualified = cli();
  assert.deepEqual(qualified.publicLatency.operations['warm-select'], {status: 'passed', failures: [], missing: []});
  assert.equal(qualified.gates['warm-select'].status, 'incomplete');
  assert(qualified.gates['warm-select'].missing.includes('same-candidate Python SQLite control for warm-select'));
  assert.equal(qualified.publicLatency.status, 'incomplete');
  assert.equal(qualified.fullPerformanceAccepted, false);
  const extraWarmChild = join(route, '1-child.json');
  writeFileSync(extraWarmChild, warmFiles.sample);
  const unreportedWarm = cli();
  assert.equal(unreportedWarm.publicLatency.operations['warm-select'].status, 'failed');
  assert.match(unreportedWarm.gates['warm-select'].warmProcessReceipts!.failures.join(' '), /child 1: unreported original receipt/u);
  rmSync(extraWarmChild);
  writeFileSync(rawPath, publicStream.slice(0, -1).join(''));
  assert.equal(cli().publicLatency.operations['warm-select'].status, 'incomplete');
  writeFileSync(rawPath, line);
  writeFileSync(join(route, '0-child.json'), warmFiles.sample);
  const progressed = structuredClone(warm);
  const second = {...observation, iteration: 1,
    originalRun: {...original, runDefinitionCid: 'sha256:' + '7'.repeat(64)},
    publicTiming: {kind: 'public-result', startNs: 13, publicReturnNs: 13, observedNs: 14, endNs: 14}};
  progressed.observations[0].samples.push(second);
  progressed.latency[0].samples.push({...warm.latency[0].samples[0], ...second});
  const warmRunRefs = [original, observation.originalRun, second.originalRun];
  const lineage = warmRunRefs.map((ref, i) => ({
    reference: ref,
    run: {key: 'namespace:11:client_runs:sha256:' + String(i).repeat(64), generation: '3', sha256: 'a'.repeat(64)},
    submission: {key: 'namespace:24:client_submitted_intents:sha256:' + String(i).repeat(64),
      generation: '2', sha256: 'c'.repeat(64)},
    locator: {key: 'namespace:26:client_run_reference_index:' + createHash('sha256')
      .update([ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid].join('\0')).digest('hex'),
    generation: '0', sha256: 'b'.repeat(64)},
  }));
  progressed.warmRunInventory = {status: 'observed', store: {device: '4', inode: '9'}, lineage};
  writeFileSync(reportPath, JSON.stringify(progressed));
  writeFileSync(rawPath, line + JSON.stringify({...row, ...second}) + '\n');
  writeFileSync(join(route, '0-child.json'), originalFiles(progressed.observations[0]).sample);
  assert.deepEqual(history().positions, [
    {iteration: 0, issuedBefore: 1, sqliteControlPresentAtPosition: false},
    {iteration: 1, issuedBefore: 2, sqliteControlPresentAtPosition: false},
  ]);
  assert.equal(history().closedRuns, 3);
  assert.deepEqual(history().unmatched, [0, 1]);
  for (const forgedLineage of [
    [{...lineage[0], locator: lineage[1].locator}, {...lineage[1], locator: lineage[0].locator}, lineage[2]],
    [{...lineage[0], submission: lineage[1].submission}, ...lineage.slice(1)],
    lineage.slice(0, -1),
  ]) {
    progressed.warmRunInventory.lineage = forgedLineage;
    writeFileSync(reportPath, JSON.stringify(progressed));
    assert.match(history().failures.join(' '), /closed SQLite inventory differs/u);
  }
  delete progressed.warmRunInventory.lineage;
  writeFileSync(reportPath, JSON.stringify(progressed));
  assert(history().missing.includes('closed original SQLite Run, locator and submitted intent association'));
  writeFileSync(rawPath, line);
  writeFileSync(join(route, '0-child.json'), warmFiles.sample);
  changed = structuredClone(warm);
  changed.observations[0].phases![3].monotonicNs++;
  writeFileSync(reportPath, JSON.stringify(changed));
  const forgedPhase = cli().gates['warm-select'];
  assert.equal(forgedPhase.process!.status, 'passed');
  assert.match(forgedPhase.warmProcessReceipts!.failures.join(' '), /differs from the original child receipt/u);
  writeFileSync(reportPath, JSON.stringify(warm));
  writeFileSync(rawPath, line.trimEnd());
  assert.match(stream().missing.join(' '), /incomplete row/u);
  writeFileSync(rawPath, line + '{');
  const truncatedStream = stream();
  assert('completeRows' in truncatedStream);
  assert.equal(truncatedStream.completeRows, 1);
  assert.equal(stream().status, 'incomplete');
  writeFileSync(rawPath, line + '{\n');
  assert.match(stream().failures.join(' '), /row 1: invalid JSON/u);
  writeFileSync(rawPath, JSON.stringify({...row, mode: 'diagnostic'}) + '\n');
  assert.match(stream().failures.join(' '), /foreign sample provenance/u);
  writeFileSync(rawPath, JSON.stringify({...row, pid: row.pid + 1}) + '\n');
  assert.match(stream().failures.join(' '), /invalid sample order or process/u);
  writeFileSync(rawPath, JSON.stringify({...row, wallNs: row.wallNs + 1}) + '\n');
  assert.match(stream().failures.join(' '), /differs from the collected observation/u);
  const failed = structuredClone(warm);
  failed.observations = [];
  failed.failedObservation = structuredClone(child);
  failed.failedObservation.cleanup.closed = false;
  failed.firstFailure = {name: 'ValueError', message: 'public close failed'};
  failed.cleanup.closed = false;
  writeFileSync(reportPath, JSON.stringify(failed));
  writeFileSync(rawPath, line);
  const failedReceipt = cli();
  assert.equal(failedReceipt.gates['warm-select'].warmSampleStream!.status, 'passed');
  assert.match(failedReceipt.failures.join(' '), /original close or package verification failed/u);

  const assessWarm = () => assess('warm-select', warm).gates['warm-select'].process!;
  child.route.resultName = 'other';
  assert.match(assessWarm().failures.join(' '), /different public route/u);
  child.route.resultName = warm.protocol.resultName;
  child.samples[0].originalRun = warm.latency[0].samples[0].originalRun = original;
  assert.match(assessWarm().failures.join(' '), /no fresh Run in the original authority/u);
  child.samples[0].originalRun = warm.latency[0].samples[0].originalRun = {...original,
    authorityScopeCid: 'sha256:' + '9'.repeat(64), runDefinitionCid: 'sha256:' + 'f'.repeat(64)};
  assert.match(assessWarm().failures.join(' '), /no fresh Run in the original authority/u);
  child.samples[0].originalRun = warm.latency[0].samples[0].originalRun = {...original, runDefinitionCid: 'sha256:' + 'f'.repeat(64)};
  child.samples = [{...observation, wallNs: 5}];
  assert.match(assess('warm-select', warm).gates['warm-select'].process!.failures.join(' '),
    /differs from the original Python child observation/u);
});

test('Python release diagnostics use the shared validators and retain each original route protocol', t => {
  const runtime = {moduleSha256: 'd'.repeat(64), imageSha256: 'e'.repeat(64)};
  const interpreter = '/consumer/venv/bin/python';
  const interpreterIdentity = {python: '3.12.10', pythonExecutableSha256: 'c'.repeat(64)};
  const stage = {sourceSha: 'a'.repeat(40), python: {manifestSha256: 'b'.repeat(64), runtime, interpreter, interpreterIdentity}};
  const environment = {platform: 'linux', architecture: 'x86_64', ...interpreterIdentity};
  const sha = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const fixtureSha256 = ordinarySeedCaseSha256('warm-result');
  function measured(operation: string) {
    const protocol = {adapter: 'python', operation, fixture: 'SELECT 1 AS id', resultName: 'answer'};
    const binding = {sourceSha: stage.sourceSha, cohortSha256: stage.python.manifestSha256,
      environmentSha256: sha(environment), historyProtocolSha256: sha(protocol)};
    type Bound<T> = typeof binding & T;
    type DiagnosticRoute = {
      warmDeliveryInventory?: {status: string; reason: string};
      comparison?: {baseline: {protocol: {binding: string}}; profile: object};
      structure?: Bound<{operations: {id: string; operation: string; unrelatedRunRows: number}[]}>;
      history?: Bound<{rows: {operation: string; size: number; fixtureSha256: string; supported: boolean; databaseReads: number}[]}>;
      chunks?: Bound<{rows: ReturnType<typeof chunk>[] }>;
      boundaries?: Bound<{rows?: readonly object[]; protocol?: object; processPid?: number; observed?: {pid: number}}>;
    };
    return {report: {...binding, executionPath: 'python-sdk', environment, protocol,
      latency: [{...binding, fixtureSha256: ordinarySeedCaseSha256(operation), operation, mode: 'diagnostic', samples: []}]} as typeof binding & DiagnosticRoute &
        {executionPath: string; environment: typeof environment; protocol: typeof protocol; latency: unknown[]}, binding};
  }
  const warm = measured('warm-result'), cold = measured('cold-existing');
  const reports: Record<string, typeof warm.report> = {'warm-result': warm.report, 'cold-existing': cold.report};
  type Retained = NonNullable<Parameters<typeof assessPythonReleaseMeasurements>[4]>;
  type Files = {stdout: Buffer; stderr: Buffer; wait: Buffer};
  const retained: {boundaryDiagnostics: Record<string, Files>;
    journalRowTransport?: Retained['journalRowTransport']; publicSavedStream?: Retained['publicSavedStream']} =
    {boundaryDiagnostics: {}};
  const assess = () => assessPythonReleaseMeasurements(stage, 'linux-x64', reports, undefined, retained as Retained);
  const originalProcess = (operation: string, observed: {pid: number}) => {
    const saved = operation === 'warm-result';
    const cwd = '/scratch/diagnostic-' + (saved ? 'saved-continuation' : 'publication-reply-loss');
    const state = join(cwd, 'state');
    const fixture = saved ? 'python-local-saved-continuation.py' : 'python-local-public-success-abi.py';
    const args = ['-I', '-B', '/checkout/scripts/fixtures/' + fixture,
      ...(saved ? [state, '--installed-continuation', stage.sourceSha] : [stage.sourceSha, state, 'installed-commit-unknown'])];
    const stdout = JSON.stringify(observed) + '\n', stderr = '';
    return {stdout: Buffer.from(stdout), stderr: Buffer.from(stderr), wait: Buffer.from(JSON.stringify({
      pid: observed.pid, code: 0, executable: interpreter, cwd, args, stdout, stderr,
    }))};
  };
  const absent = assess();
  assert(absent.gates['warm-result'].missing.includes('same-candidate Python SQLite control for warm-result'));
  assert(absent.gates['warm-result'].missing.includes('closed original SQLite delivery inventory'));
  assert(!absent.gates['warm-result'].missing.includes('measured fixed SQLite comparison profile'));
  warm.report.warmDeliveryInventory = {status: 'invalid', reason: 'Sealed carrier differs from the original durable binding'};
  const invalidDelivery = assess();
  assert(invalidDelivery.gates['warm-result'].missing.includes('same-candidate Python SQLite control for warm-result'));
  assert.equal(invalidDelivery.gates['warm-result'].warmDeliveryPopulation!.status, 'failed');
  const invalidPopulation = invalidDelivery.gates['warm-result'].warmDeliveryPopulation;
  assert(invalidPopulation && 'reason' in invalidPopulation);
  assert.equal(invalidPopulation.reason, warm.report.warmDeliveryInventory.reason);
  assert(invalidDelivery.failures.includes('warm-result: invalid closed SQLite original delivery custody'));
  delete warm.report.warmDeliveryInventory;
  assert(!absent.gates['cold-existing'].missing.some(reason => reason.includes('SQLite control')));
  for (const gate of ['structure', 'history', 'chunks', 'boundaries'] as const) {
    assert.equal(absent.diagnosticGates[gate].status, 'incomplete');
  }
  assert.equal(absent.fullPerformanceAccepted, false);
  const component = {source: stage.sourceSha, module: runtime.moduleSha256, image: runtime.imageSha256, pid: 42,
    scope: 'installed-journal-row-transport-component', sqliteClosed: true,
    rows: [1024, 16384, 262144].map(bytes => ({
      bytes, bodySha256: createHash('sha256').update(Buffer.from(Array.from({length: bytes}, (_, index) => index % 256))).digest('hex'),
      bodyBlocks: Array.from({length: Math.ceil(bytes / 16384)}, (_, index) => [index * 16384, Math.min(bytes, 16384)]),
      keyBlocks: [[0, 3]], scalarCalls: [], imports: [
        ['_journal_current', 0], ['_journal_query_header', 0], ['_journal_copy_row', 0], ['_journal_current', 0]],
    }))};
  const journalFiles = (observed: typeof component, args = ['--installed-diagnostic', stage.sourceSha]) => {
    const stdout = JSON.stringify(observed) + '\n';
    const wait = {code: 0, pid: observed.pid, cwd: '/scratch/diagnostic-journal-row-transport', executable: interpreter,
      args: ['-I', '-B', '/checkout/packages/python-sdk/tests/test_local_journal_row_transport.py', ...args], stdout, stderr: ''};
    return {stdout: Buffer.from(stdout), stderr: Buffer.alloc(0), wait: Buffer.from(JSON.stringify(wait)),
      observation: Buffer.from(JSON.stringify({sourceSha: stage.sourceSha, cohortSha256: stage.python.manifestSha256,
        environment, observed}))};
  };
  retained.journalRowTransport = journalFiles(component);
  const journal = assess().diagnosticGates.chunks;
  const journalTransport = journal.installedJournalTransport;
  assert(journalTransport && 'ordinaryRouteEligible' in journalTransport);
  assert.equal(journalTransport.status, 'passed');
  assert.equal(journalTransport.ordinaryRouteEligible, false);
  assert.equal(journal.status, 'incomplete');
  const diagnosticOnly = assessPythonReleaseMeasurements(stage, 'linux-x64', {}, undefined, retained as Retained);
  assert.deepEqual(diagnosticOnly.diagnosticGates.chunks, journal);
  assert.equal(diagnosticOnly.fullPerformanceAccepted, false);
  retained.journalRowTransport = journalFiles(component, ['--installed-diagnostic', 'f'.repeat(40)]);
  assert.throws(assess, /Foreign original Python journal transport process/u);
  const changedComponent = structuredClone(component);
  changedComponent.rows[2].bodyBlocks[2][0]++;
  retained.journalRowTransport = journalFiles(changedComponent);
  assert.throws(assess, /Invalid original Python journal transport bytes/u);
  delete retained.journalRowTransport;
  type StreamRun = {namespaceId: string; authorityScopeCid: string; runDefinitionCid: string};
  type StreamEvidence = {phase: 'seed'; bytes: number; query: string} | {phase: 'saved'; bytes: number; originalRun: StreamRun}
    | {phase: 'closed'; bytes: number; originalRun: StreamRun; attemptId: string; rows: number; physicalBytes: number;
      physicalSha256: string; deliveredSha256: string; chunkBytes: number; completionMarkers: number;
      segments: {physicalBytes: number; wireBytes: number; eof: boolean; inputBlocks?: number[][]; outputBlocks?: number[][]}[];
      firstClose: boolean; delivery: {kind: string; attempt: {attempt_id: string}; record: {state: string};
        hostReleaseReceipt: {run_definition_cid: string; delivered_byte_count: number; delivered_sha256: string}};
      hostImports?: Record<string, number>; scalarBufferExports?: Record<string, number>;
      transportObserver?: string; transportOverflow?: boolean};
  const closedEvent = (events: StreamEvidence[], index: number) => {
    const event = events[index];
    assert(event.phase === 'closed');
    return event;
  };
  const streamFiles = (makeChanges: (events: StreamEvidence[]) => void = () => {}) => {
    const sizes = [1024, 16384, 262144], cwd = '/scratch/diagnostic-public-saved-stream';
    const attempt = {sourceSha: stage.sourceSha, cohortSha256: stage.python.manifestSha256,
      environment, operation: 'warm-result', interpreter};
    const identity = {source: stage.sourceSha, module: runtime.moduleSha256, image: runtime.imageSha256, pid: 82,
      phase: 'installed', scope: 'public-saved-jsonl-stream', operation: 'warm-result', sizes};
    const textDigest = (value: string) => createHash('sha256').update(value).digest('hex');
    const events = sizes.flatMap<StreamEvidence>((bytes, index) => {
      const value = 'x'.repeat(bytes - 9), object = JSON.stringify({s: value});
      const originalRun = {namespaceId: 'local', authorityScopeCid: 'sha256:' + 'a'.repeat(64),
        runDefinitionCid: 'sha256:' + String(index + 1).repeat(64)};
      const attemptId = 'delivery-' + bytes, deliveredSha256 = textDigest(object + '\n');
      const segments = Array.from({length: Math.ceil((bytes + 1) / 16384)}, (_, part) => ({
        physicalBytes: Math.min(16384, bytes + 1 - part * 16384),
        wireBytes: Math.min(16384, bytes - part * 16384), eof: bytes + 1 - part * 16384 <= 16384,
      }));
      return [{phase: 'seed', bytes, query: `SELECT REPEAT('x', ${value.length}) AS s`},
        {phase: 'saved', bytes, originalRun}, {phase: 'closed', bytes, originalRun, attemptId, rows: 1,
          physicalBytes: bytes + 1, physicalSha256: textDigest('[' + object + ']'), deliveredSha256, chunkBytes: 16384,
          completionMarkers: 1, segments, firstClose: true, delivery: {kind: 'found', attempt: {attempt_id: attemptId},
            record: {state: 'succeeded'}, hostReleaseReceipt: {run_definition_cid: originalRun.runDefinitionCid,
              delivered_byte_count: bytes, delivered_sha256: deliveredSha256}}}];
    });
    makeChanges(events);
    const stdout = [identity, ...events].map(event => JSON.stringify(event)).join('\n') + '\n';
    const wait = {code: 0, pid: identity.pid, cwd, executable: interpreter, stdout, stderr: '',
      args: ['-I', '-B', '/checkout/scripts/fixtures/python-local-saved-continuation.py', join(cwd, 'state'),
        '--observe-public-stream', stage.sourceSha]};
    return {stdout: Buffer.from(stdout), stderr: Buffer.alloc(0), wait: Buffer.from(JSON.stringify(wait)),
      attempt: Buffer.from(JSON.stringify(attempt)), observation: Buffer.from(JSON.stringify({...attempt, process: identity}))};
  };
  type StreamInspection = {
    progress?: {completed: {bytes: number; firstClose: boolean}[]; lastReportedPhase: object};
    rows?: {bytes: number; physicalBytes: number; chunks: number; transfer: {scalarCalls: number}}[];
  };
  type ChunkEvidence = ReturnType<typeof assess>['diagnosticGates']['chunks'];
  const inspectStream = (evidence: ChunkEvidence) =>
    evidence.publicSavedStream as ChunkEvidence['publicSavedStream'] & StreamInspection;
  const completeStream = streamFiles();
  retained.publicSavedStream = {...completeStream, wait: undefined};
  assert(assess().diagnosticGates.chunks.publicSavedStream.missing.includes('original Saved stream wait'));
  retained.publicSavedStream = completeStream;
  const observedStream = assess().diagnosticGates.chunks;
  const records = completeStream.stdout.toString('utf8').trimEnd().split('\n');
  const partialStream = {...completeStream, observation: undefined, wait: undefined,
    stdout: Buffer.from(records.slice(0, 8).join('\n') + '\n{"phase":"sav')};
  retained.publicSavedStream = partialStream;
  const incompleteStream = inspectStream(assess().diagnosticGates.chunks);
  assert.equal(incompleteStream.status, 'incomplete');
  assert.equal(incompleteStream.rows, undefined);
  assert.deepEqual(incompleteStream.progress!.completed.map(row => [row.bytes, row.firstClose]), [[1024, true], [16384, true]]);
  assert.deepEqual(incompleteStream.progress!.lastReportedPhase, {phase: 'seed', bytes: 262144});
  assert(incompleteStream.missing.includes('original Saved stream wait'));
  const foreign = JSON.parse(records[0]);
  foreign.image = 'f'.repeat(64);
  retained.publicSavedStream = {...partialStream,
    stdout: Buffer.from([JSON.stringify(foreign), ...records.slice(1, 8)].join('\n') + '\n')};
  assert.throws(assess, /Foreign public Saved stream observation/u);
  retained.publicSavedStream = completeStream;
  assert.equal(observedStream.publicSavedStream.status, 'passed');
  assert.deepEqual(inspectStream(observedStream).rows!.map(({bytes, physicalBytes, chunks}) => [bytes, physicalBytes, chunks]),
    [[1024, 1025, 1], [16384, 16385, 2], [262144, 262145, 17]]);
  assert(observedStream.missing.includes('original public Saved stream host and scalar call counters'));
  const bulkBlocks = (length: number) => Array.from({length: Math.ceil(length / 16384)}, (_, index) => {
    const start = index * 16384, bytes = Math.min(length - start, 16384);
    return [start, bytes, bytes];
  });
  const countStreamCalls = (events: StreamEvidence[]) => {
    for (const row of events.filter(event => event.phase === 'closed')) {
      for (const segment of row.segments) {
        segment.inputBlocks = bulkBlocks(segment.physicalBytes);
        segment.outputBlocks = bulkBlocks(segment.wireBytes);
      }
      row.hostImports = {input_copy: row.segments.reduce((count, segment) => count + segment.inputBlocks!.length, 0),
        journal_copy_row: row.segments.length + 1};
      row.scalarBufferExports = {fill: 0, read_packed: 0};
      row.transportObserver = 'cpython-local-code-monitor';
      row.transportOverflow = false;
    }
  };
  retained.publicSavedStream = streamFiles(countStreamCalls);
  const countedStream = assess().diagnosticGates.chunks;
  assert.equal(countedStream.publicSavedStream.transport.status, 'passed');
  assert.deepEqual(inspectStream(countedStream).rows!.map(row => row.transfer.scalarCalls), [0, 0, 0]);
  assert(!countedStream.missing.includes('original public Saved stream host and scalar call counters'));
  assert(countedStream.missing.includes('original Python streaming series'));
  for (const [mutate, expected] of ([
    [events => {closedEvent(events, 8).hostImports!.input_byte = 4;}, /made scalar byte transfers/u],
    [events => {closedEvent(events, 8).scalarBufferExports!.read_packed = 1;}, /made scalar byte transfers/u],
    [events => {closedEvent(events, 8).segments[0].inputBlocks![0][0] = 1;}, /lacks the exact bounded bulk transfers/u],
    [events => {closedEvent(events, 8).segments[0].outputBlocks![0][2] = 0;}, /lacks the exact bounded bulk transfers/u],
    [events => {closedEvent(events, 8).hostImports!.input_copy = 0;}, /lacks the exact bounded bulk transfers/u],
    [events => {closedEvent(events, 8).transportOverflow = true;}, /trace overflowed/u],
  ] satisfies [mutate: (value: StreamEvidence[]) => void, expected: RegExp][])) {
    retained.publicSavedStream = streamFiles(events => {countStreamCalls(events); mutate(events);});
    const result = assess().diagnosticGates.chunks;
    assert.equal(result.publicSavedStream.transport.status, 'failed');
    assert(result.failures.some(reason => expected.test(reason)));
  }
  retained.publicSavedStream = {...streamFiles(countStreamCalls), wait: undefined};
  assert.equal(assess().diagnosticGates.chunks.publicSavedStream.transport.status, 'incomplete');
  for (const [mutate, expected] of ([
    [events => {closedEvent(events, 5).segments[1].wireBytes = 1;}, /Invalid original public Saved stream transfer/u],
    [events => {closedEvent(events, 2).delivery.hostReleaseReceipt.delivered_byte_count = 1025;}, /Foreign original public Saved stream receipt/u],
  ] satisfies [mutate: (value: StreamEvidence[]) => void, expected: RegExp][])) {
    retained.publicSavedStream = streamFiles(mutate);
    assert.throws(assess, expected);
  }
  delete retained.publicSavedStream;
  warm.report.comparison = {baseline: {protocol: {binding: 'node:sqlite DatabaseSync'}}, profile: {}};
  assert.throws(assess, /Use the separately bound Python SQLite control/u);
  delete warm.report.comparison;

  warm.report.structure = {...warm.binding,
    operations: [{id: 'result-physical-work', operation: 'warm-result', unrelatedRunRows: 1}]};
  warm.report.history = {...warm.binding,
    rows: [{operation: 'warm-result', size: 1, fixtureSha256, supported: true, databaseReads: 2},
      {operation: 'warm-result', size: 10, fixtureSha256, supported: true, databaseReads: 3}]};
  const chunk = (bytes: number) => ({bytes, chunkBytes: 16384, chunks: Math.ceil(bytes / 16384),
    rows: 1, boundaries: 1, hostCalls: Math.ceil(bytes / 16384) + 2, scalarByteCalls: 0, complete: true, overflow: false});
  warm.report.chunks = {...warm.binding, rows: [chunk(1024), chunk(16384)]};
  cold.report.chunks = {...cold.binding, rows: [chunk(262144)]};
  cold.report.boundaries = {...cold.binding, rows: [{case: 'send-reply-lost', outcome: 'unknown', blindResends: 1}]};
  const checked = assess();
  assert.match(checked.failures.join(' '), /structure: warm-result: result-physical-work: unrelatedRunRows is not zero/u);
  assert.match(checked.failures.join(' '), /history: history warm-result 10: target databaseReads changed/u);
  assert.match(checked.failures.join(' '), /boundaries: send-reply-lost: blindResends/u);
  assert.equal(checked.diagnosticGates.chunks.status, 'incomplete', 'different protocols cannot complete one streaming suite');
  warm.report.chunks.rows.push({...chunk(262144), scalarByteCalls: 1});
  delete cold.report.chunks;
  assert.match(assess().failures.join(' '), /chunks: warm-result: 262144: scalar byte calls remain/u);
  warm.report.chunks.rows[2].scalarByteCalls = 0;
  assert.equal(assess().diagnosticGates.chunks.status, 'incomplete');

  for (const key of Object.keys(warm.binding)) {
    const actual: NonNullable<ReturnType<typeof measured>['report']['boundaries']> = cold.report.boundaries!;
    cold.report.boundaries = {...actual, [key]: 'd'.repeat(64)};
    assert.throws(assess, /Foreign Python cold-existing boundaries evidence/u);
    cold.report.boundaries = actual;
  }
  const history = warm.report.history;
  warm.report.history = {...history, rows: [{...history.rows[0], operation: 'warm-select'}]};
  assert.throws(assess, /Foreign Python warm-result history route/u);
  warm.report.history = history;

  const root = mkdtempSync(join(tmpdir(), 'actql-rc-python-diagnostics-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const staging = join(root, 'staging.json'), directory = join(root, 'measurements');
  const route = join(directory, 'cold-existing'), sidecar = join(route, 'diagnostics.json');
  mkdirSync(route, {recursive: true});
  writeFileSync(staging, JSON.stringify(stage));
  const {boundaries, ...measurement} = cold.report;
  const cli = () => spawnSync(process.execPath, [fileURLToPath(new URL('./operation-performance.mjs', import.meta.url)),
    '--python-release', staging, '--platform', 'linux-x64', '--measurements', directory], {encoding: 'utf8', timeout: 10000});
  writeFileSync(join(route, 'measurements.json'), '[]');
  const wrongMeasurement = cli();
  assert.ifError(wrongMeasurement.error);
  assert.equal(wrongMeasurement.status, 2);
  assert.match(wrongMeasurement.stderr, /Expected a Python cold-existing measurement object/u);
  writeFileSync(join(route, 'measurements.json'), JSON.stringify(measurement));
  writeFileSync(sidecar, JSON.stringify({boundaries}));
  const original = cli();
  assert.ifError(original.error);
  assert.equal(original.status, 1);
  const result: {fullPerformanceAccepted: boolean; diagnosticReports: Record<string,string>; failures: string[]} =
    JSON.parse(original.stdout);
  assert.equal(result.fullPerformanceAccepted, false);
  assert.equal(result.diagnosticReports['cold-existing'], createHash('sha256').update(readFileSync(sidecar)).digest('hex'));
  assert.match(result.failures.join(' '), /boundaries: send-reply-lost: blindResends/u);
  const ref = {namespaceId: 'local', authorityScopeCid: 'sha256:' + 'a'.repeat(64), runDefinitionCid: 'sha256:' + 'c'.repeat(64)};
  const locator = createHash('sha256').update(Object.values(ref).join('\0')).digest('hex');
  const before = Object.fromEntries(Object.entries({client_runs: 'run', client_submitted_intents: 'request',
    client_run_reference_index: locator}).map(([role, key]) => [role,
    [{key: `namespace:${role.length}:${role}:${key}`, generation: '0', sha256: 'd'.repeat(64)}]]));
  const store = {device: '1', inode: '2'};
  const reopen = {case: 'reopen-cache-miss', sameRun: true, newRuns: 0, seedPid: 100, reopenedPid: 101,
    seedClosed: true, reopenedClosed: true, originalRun: ref, reopenedRun: ref, before, after: before,
    beforeStore: store, afterStore: store};
  writeFileSync(sidecar, JSON.stringify({boundaries: {...boundaries, rows: [reopen]}}));
  const verifiedReopen = cli();
  assert.equal(verifiedReopen.status, 1);
  const reopenResult: ReturnType<typeof assess> = JSON.parse(verifiedReopen.stdout);
  const reopenGate = reopenResult.diagnosticGates.boundaries;
  assert.deepEqual(reopenGate.failures, []);
  assert(reopenGate.missing.includes('reopen-cache-miss'));
  assert(reopenGate.missing.includes('original cold Saved reopen diagnostic report'));
  writeFileSync(sidecar, JSON.stringify({boundaries: {...boundaries, rows: [{...reopen, afterStore: {...store, inode: '3'}}]}}));
  const forged = cli();
  assert.equal(forged.status, 2);
  assert.match(forged.stderr, /Saved boundary contradicts/u);
  writeFileSync(sidecar, JSON.stringify({boundaries}));
  writeFileSync(join(route, 'measurements.json'), JSON.stringify(cold.report));
  const duplicate = cli();
  assert.equal(duplicate.status, 2);
  assert.match(duplicate.stderr, /Duplicate Python cold-existing boundaries/u);
  rmSync(sidecar);
  const inline = cli();
  assert.equal(inline.status, 2);
  assert.match(inline.stderr, /Python cold-existing boundaries requires a separate diagnostic report/u);

  const protocol = {kind: 'installed-python-saved-continuation/4', facade: 'AsyncClient', resultName: 'answer',
    valueBytes: 16512, stopPhases: ['core', 'hash', 'response-before-confirm', 'missing-configuration', 'changed-payload']};
  const stopped = (attemptId: string, transferOffset: number) => ({attemptId, transferOffset, cancellingBefore: 0, cancellingAfter: 1,
    sameAdvance: true, advanceDone: true, termination: 'StopAsyncIteration', rowsYielded: 0, delivery: 'not_found',
    scopeRetired: true, carrierReleased: true, originalStatus: 'succeeded'});
  const physical = [{s: 'x'.repeat(protocol.valueBytes)}], delivered = JSON.stringify(physical[0]) + '\n';
  const deliveredSha256 = createHash('sha256').update(delivered).digest('hex');
  const artifact = 'sha256:' + 'f'.repeat(64);
  const attempt = (id: string, cid: string) => ({attempt_id: id, delivery_attempt_cid: cid, run_definition_cid: ref.runDefinitionCid,
    result_name: 'answer', result_artifact_cid: artifact});
  const pending = {kind: 'found', attempt: attempt('stream-stop', 'original-attempt'),
    record: {delivery_attempt_cid: 'original-attempt', state: 'streaming', sequence: 0, confirmed_byte_count: 0,
      exposure: 'exact', cleanup_owner_cids: []}, hostReleaseReceipt: null as Record<string, unknown> | null};
  const truncation = {refusal: {code: 'IncompleteResultStream', rows: 0, attemptId: 'stream-stop'} as
    {code?: string; rows: number; attemptId: string},
    offer: {sourceBytes: 16384, sourceEof: false, prefixBytes: 0, output: 20},
    closed: Object.fromEntries(['response', 'file', 'chunk', 'input', 'output', 'clock', 'stream', 'saved'].map(name => [name, true])),
    delivery: pending, deliveryAfterReadback: structuredClone(pending)};
  const read = (id: string) => ({attemptId: id, delivery: {kind: 'found', attempt: attempt(id, `digest-${id}`),
    record: {state: 'succeeded'}, hostReleaseReceipt: {run_definition_cid: ref.runDefinitionCid,
      result_artifact_cid: artifact, delivered_byte_count: delivered.length, delivered_sha256: deliveredSha256}}});
  const file = (inode: string) => ({device: '1', inode, mode: 0o600, bytes: 3, sha256: 'a'.repeat(64)});
  const missingConfiguration = {'state/account.json': file('3'), 'state/client.sqlite3': file('4')};
  const beforeConfiguration = {'source/account.json': file('2'), ...missingConfiguration};
  const configuration = {path: 'source/account.json', code: 'LocalClientInitializationCleanupPending',
    originalChain: [['LocalProductCleanupPending', null], ['LocalInstallationCleanupPending', null],
      ['LocalOriginalAcquisitionError', null], ['FileNotFoundError', 2]],
    calls: Object.fromEntries(['bootstrapReservation', 'bootstrapProduction', 'hostBinding', 'submissionAuthority', 'issueEpoch',
      'readGrant', 'keyGeneration'].map(name => [name, 0])),
    before: beforeConfiguration, missing: missingConfiguration, refused: structuredClone(missingConfiguration),
    restored: structuredClone(beforeConfiguration), savedRun: ref, rows: physical,
    failedReopenClose: true, savedClose: true};
  const selected = {name: 'payload-' + 'b'.repeat(64), device: '1', inode: '2',
    bytes: JSON.stringify(physical).length, sha256: sha(physical)};
  const damaged = {...selected, sha256: sha([{s: 'y' + 'x'.repeat(protocol.valueBytes - 1)}])};
  const changedPayload = {selected, damaged, observed: damaged, restored: selected, offset: 7,
    code: 'ClientTransportUnknown', digestErrors: ['Saved Local payload content differs from its recorded digest'],
    rowsYielded: 0, delivery: {kind: 'not_found'}, attemptId: 'changed-payload', originalStatus: 'succeeded',
    payloadClosed: true, firstClose: true, savedRun: ref, rows: physical, savedClose: true};
  const observed = {source: stage.sourceSha, pid: 321, module: 'd'.repeat(64), image: 'e'.repeat(64), rows: 1,
    bytes: delivered.length, sha256: deliveredSha256,
    physical_bytes: JSON.stringify(physical).length, physical_sha256: sha(physical),
    first_close: true, successful_reads: [read('read-1'), read('read-2')],
    boundary: {protocol, originalRun: ref, attachedRun: ref, truncation, configuration, changedPayload,
      stops: {core: stopped('stopped-1', 0), hash: stopped('stopped-2', 16384)}}};
  const valid = {...warm.binding, protocol, historyProtocolSha256: sha(protocol), processPid: 321, observed};
  warm.report.boundaries = structuredClone(valid);
  const missingOriginal = assess().diagnosticGates.boundaries;
  assert(missingOriginal.missing.includes('cancel-or-budget'));
  assert(missingOriginal.missing.includes('original Python warm-result diagnostic wait'));
  const originalSaved = originalProcess('warm-result', observed);
  retained.boundaryDiagnostics['warm-result'] = {...originalSaved, stdout: Buffer.from('{}\n')};
  assert.throws(assess, /Foreign original Python warm-result diagnostic process/u);
  retained.boundaryDiagnostics['warm-result'] = originalSaved;
  const cancellation = assess();
  const continuation = cancellation.diagnosticGates.boundaries.diagnosticProcesses['warm-result'];
  assert('files' in continuation && continuation.files !== null && typeof continuation.files === 'object'
    && 'stdout' in continuation.files);
  assert.equal(continuation.files.stdout, createHash('sha256').update(originalSaved.stdout).digest('hex'));
  assert(!cancellation.diagnosticGates.boundaries.missing.includes('cancel-or-budget'));
  assert(!cancellation.diagnosticGates.boundaries.missing.includes('chunk-interrupted'));
  assert(!cancellation.diagnosticGates.boundaries.missing.includes('configuration-missing'));
  assert(!cancellation.diagnosticGates.boundaries.missing.includes('used-row-tamper'));
  assert.equal(cancellation.fullPerformanceAccepted, false);
  warm.report.boundaries.historyProtocolSha256 = warm.binding.historyProtocolSha256;
  assert.throws(assess, /Foreign Python Saved continuation protocol/u);
  for (const [alter, reason] of ([
    [value => {value.boundary.stops.hash.delivery = 'found';}, /cancellation contradicts/u],
    [value => {value.successful_reads[1].attemptId = 'stream-stop';}, /cancellation contradicts/u],
    [value => {delete value.boundary.truncation.refusal.code;}, /refusal or physical close/u],
    [value => {value.boundary.truncation.closed.file = false;}, /refusal or physical close/u],
    [value => {value.boundary.truncation.delivery.hostReleaseReceipt = {};}, /original unconfirmed attempt/u],
    [value => {value.boundary.truncation.deliveryAfterReadback.record.confirmed_byte_count = 1;}, /original unconfirmed attempt/u],
    [value => {value.successful_reads[0].delivery.attempt.result_artifact_cid = 'foreign';}, /same original/u],
    [value => {value.boundary.configuration.calls.readGrant = 1;}, /configuration refusal, no new authority/u],
    [value => {value.boundary.configuration.calls.keyGeneration = 1;}, /configuration refusal, no new authority/u],
    [value => {value.boundary.configuration.failedReopenClose = false;}, /configuration refusal, no new authority/u],
    [value => {value.boundary.configuration.refused['state/client.sqlite3'].sha256 = 'b'.repeat(64);}, /changed the original installation/u],
    [value => {value.boundary.configuration.restored['source/account.json'].inode = '9';}, /changed the original installation/u],
    [value => {value.boundary.configuration.savedRun = {...ref, runDefinitionCid: 'sha256:' + 'd'.repeat(64)};}, /Saved read after configuration restoration/u],
    [value => {value.boundary.changedPayload.observed = {...damaged, inode: '7'};}, /selected original or restoration/u],
    [value => {value.boundary.changedPayload.restored = {...selected, sha256: damaged.sha256};}, /selected original or restoration/u],
    [value => {value.boundary.changedPayload.digestErrors = [];}, /refusal, delivery or physical close/u],
    [value => {value.boundary.changedPayload.rowsYielded = 1;}, /refusal, delivery or physical close/u],
    [value => {value.boundary.changedPayload.delivery = {kind: 'found'};}, /refusal, delivery or physical close/u],
    [value => {value.boundary.changedPayload.attemptId = 'read-2';}, /refusal, delivery or physical close/u],
    [value => {value.boundary.changedPayload.payloadClosed = false;}, /refusal, delivery or physical close/u],
    [value => {value.boundary.changedPayload.savedRun = {...ref, runDefinitionCid: 'sha256:' + '0'.repeat(64)};}, /Saved read after payload restoration/u],
  ] satisfies [alter: (value: typeof observed) => void, reason: RegExp][])) {
    const modified = structuredClone(valid);
    alter(modified.observed);
    warm.report.boundaries = modified;
    assert.throws(assess, reason);
  }
  for (const row of [
    {case: 'cancel-or-budget', additionalWorkStopped: true, cleanupPossible: true, overwrittenAsSuccess: false},
    {case: 'chunk-interrupted', incompleteRejected: true, resourcesAccounted: true},
    {case: 'configuration-missing', outcome: 'rejected', regrants: 0, rekeys: 0},
    {case: 'used-row-tamper', outcome: 'rejected'},
  ]) {
    warm.report.boundaries = {...warm.binding, rows: [row]};
    assert.throws(assess, /requires its observed continuation protocol/u);
  }
  delete warm.report.boundaries;
  delete cold.report.boundaries;
  const select = measured('warm-select');
  reports['warm-select'] = select.report;
  const publicationProtocol = {kind: 'installed-python-publication-reply-loss/1', facade: 'AsyncClient', resultName: 'answer',
    fixture: 'WITH seed AS (SELECT 41 AS n) FROM seed |> SELECT n |> RESULT answer'};
  const originalLoss = {
    ...select.binding, protocol: publicationProtocol, historyProtocolSha256: sha(publicationProtocol), processPid: 843,
    observed: {source: stage.sourceSha, module: 'd'.repeat(64), image: 'e'.repeat(64), pid: 843,
      boundary: {protocol: publicationProtocol},
      originalPublicationWrites: 1, atomicPrecommitObservations: 2, reissued: [] as string[][],
      publication: [{sqliteTransactionOpen: false, retainedOriginal: true, sameUnknown: true, outcome: 'LocalStorageCommitUnknown'}],
      originalRun: ref as Omit<typeof ref, 'runDefinitionCid'> & {runDefinitionCid: string | string[]},
      savedRun: ref as Omit<typeof ref, 'runDefinitionCid'> & {runDefinitionCid: string | string[]},
      terminal: 'succeeded', savedTerminal: 'succeeded',
      liveResult: [{n: 41}], savedResult: [{n: 41}], firstClose: true, savedClose: true},
  };
  select.report.boundaries = originalLoss;
  const originalCommit = originalProcess('warm-select', originalLoss.observed);
  retained.boundaryDiagnostics['warm-select'] = {...originalCommit, wait: originalSaved.wait};
  assert.throws(assess, /Foreign original Python warm-select diagnostic process/u);
  retained.boundaryDiagnostics['warm-select'] = originalCommit;
  const committed = assess();
  assert(!committed.diagnosticGates.boundaries.missing.includes('commit-unknown'));
  assert(committed.diagnosticGates.boundaries.missing.includes('send-reply-lost'));
  assert.equal(committed.fullPerformanceAccepted, false);
  for (const [alter, reason] of ([
    [value => {value.observed.originalPublicationWrites = 2;}, /write or uncertainty/u],
    [value => {value.observed.publication[0].sqliteTransactionOpen = true;}, /write or uncertainty/u],
    [value => {value.observed.reissued = [['compute', 'start']];}, /write or uncertainty/u],
    [value => {value.processPid = 844;}, /publication process evidence/u],
    [value => {value.observed.image = '6'.repeat(64);}, /Foreign Python warm-select boundary module or AOT image/u],
    [value => {value.observed.savedResult = [{n: 42}];}, /readback or first close/u],
    [value => {
      const malformed = {...value.observed.originalRun, runDefinitionCid: [value.observed.originalRun.runDefinitionCid as string]};
      value.observed.originalRun = value.observed.savedRun = malformed;
    }, /readback or first close/u],
    [value => {value.observed.savedClose = false;}, /readback or first close/u],
  ] satisfies [alter: (value: typeof originalLoss) => void, reason: RegExp][])) {
    const modified = structuredClone(originalLoss);
    alter(modified);
    select.report.boundaries = modified;
    assert.throws(assess, reason);
  }
  select.report.boundaries = {...select.binding, rows: [{case: 'commit-unknown', outcome: 'unknown', blindResends: 0}]};
  assert.throws(assess, /requires its observed original COMMIT protocol/u);
});

test('Python Saved history requires the original process, fixed target and actual physical counts', () => {
  const interpreter = '/consumer/venv/bin/python';
  const runtime = {moduleSha256: 'f'.repeat(64), imageSha256: '1'.repeat(64)};
  const stage = {sourceSha: 'a'.repeat(40), python: {manifestSha256: 'b'.repeat(64), interpreter, runtime}};
  const environment = {platform: 'linux', architecture: 'x86_64'};
  const sha = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const fixture = {operation: 'warm-result', text: 'SELECT 1 AS id', resultName: 'answer', options: {}, expected: [{id: 1}]};
  const protocol = {adapter: 'python', operation: fixture.operation, fixture: fixture.text, resultName: fixture.resultName};
  const binding = {sourceSha: stage.sourceSha, cohortSha256: stage.python.manifestSha256,
    environmentSha256: sha(environment), historyProtocolSha256: sha(protocol)};
  const report = {...binding, executionPath: 'python-sdk', environment, protocol,
    latency: [{...binding, operation: fixture.operation, fixtureSha256: sha(fixture), mode: 'diagnostic', samples: []}]};
  const targetRun = 'sha256:' + 'd'.repeat(64);
  const targetRow = {generation: '3', sha256: 'e'.repeat(64)};
  const identity = {phase: 'installed', pid: 45, source: stage.sourceSha,
    module: 'f'.repeat(64), image: '1'.repeat(64), query: fixture.text, resultName: fixture.resultName, levels: [1, 10]};
  const closed = {phase: 'closed', firstClose: true};
  type SettingsInventory = {factSha256: string; sqliteGeneration: string; members: number;
    completeScans: number; unmatchedScopes: number; comparedRows: number; trailingChecks: number};
  const event = (size: number) => ({phase: 'observed', size, targetRun, targetRow, retainedRuns: size + 1,
    rows: [{id: 1}], executedSelects: 9, boundedBodySelects: 5, bodyReadPorts: 5,
    targetRunBodyReads: 3, unrelatedRunBodyReads: 0, physicalNamespaces: {client_runs: 3, client_local_settings: 2}});
  type HistoryMeasurement = ReturnType<typeof event> & {settingsInventory?: SettingsInventory};
  type HistoryEvidence = {stdout: Buffer; wait?: Buffer; attempt?: Buffer; observation: Buffer};
  const build = (alter: (rows: HistoryMeasurement[]) => void = () => {}): HistoryEvidence => {
    const measurements = [event(1), event(10)];
    alter(measurements);
    const events: object[] = [identity];
    let completed = 0;
    for (const measurement of measurements) {
      const {size} = measurement;
      events.push({phase: 'populate', size, completed});
      while (completed < size) events.push({phase: 'populated', size, completed: ++completed});
      events.push({phase: 'read', size}, measurement);
    }
    events.push(closed);
    const raw = events.map(value => JSON.stringify(value)).join('\n') + '\n';
    const wait = {pid: identity.pid, code: 0, executable: interpreter, cwd: '/diagnostic', stdout: raw,
      args: ['-I', '-B', '/checkout/scripts/fixtures/python-local-saved-run-history.py', '/diagnostic/state',
        stage.sourceSha, '1', '10']};
    return {stdout: Buffer.from(raw), wait: Buffer.from(JSON.stringify(wait)), attempt: attemptBytes(attempt),
      observation: Buffer.from(JSON.stringify({...binding, environment, operation: fixture.operation, fixture,
        process: identity, cleanup: closed, measurements}))};
  };
  const assess = (savedRunHistory: NonNullable<Parameters<typeof assessPythonReleaseMeasurements>[4]>['savedRunHistory']) => assessPythonReleaseMeasurements(stage, 'linux-x64', {'warm-result': report},
    undefined, {savedRunHistory} as NonNullable<Parameters<typeof assessPythonReleaseMeasurements>[4]>);
  const attempt = {kind: 'ordinary-python-saved-history-attempt', ...binding, environment, interpreter,
    operation: fixture.operation, fixture, moduleSha256: runtime.moduleSha256, imageSha256: runtime.imageSha256,
    levels: identity.levels};
  const attemptBytes = (value: unknown) => Buffer.from(JSON.stringify(value));
  type HistoryDiagnostic = {
    levels?: number[];
    ordinaryRouteEligible: boolean;
    profiledPhysicalReads?: {missing: string[]; failures: string[]};
    profiledSettingsInventory?: {failures: string[]; operations: {fullCallsByKind: Record<string, number>}[]};
    progress?: {requestedLevels: number[]; processPid: number; lastReportedPhase: object; waitExitCode?: number};
  };
  const historyDiagnostic = (gate: ReturnType<typeof assess>['diagnosticGates']['history']) => {
    assert(gate.savedRunHistory && typeof gate.savedRunHistory === 'object');
    return gate.savedRunHistory as HistoryDiagnostic;
  };
  const valid = assess(build());
  const missingAttempt = build();
  delete missingAttempt.attempt;
  assert(assess(missingAttempt).diagnosticGates.history.missing.includes('original Saved Run history attempt'));
  const originalModule = identity.module;
  identity.module = '9'.repeat(64);
  assert.throws(() => assess(build()), /Foreign Python Saved Run history process module or AOT image/u);
  identity.module = originalModule;
  assert.equal(valid.fullPerformanceAccepted, false);
  const gate = valid.diagnosticGates.history;
  assert.equal(gate.status, 'incomplete');
  assert.deepEqual(historyDiagnostic(gate).levels, [1, 10]);
  assert.equal(historyDiagnostic(gate).ordinaryRouteEligible, false);
  assert.deepEqual(gate.failures, []);
  for (const size of [1, 10, 100, 1000]) assert(gate.missing.includes('history warm-result ' + size));
  const diagnostic = historyDiagnostic(gate).profiledPhysicalReads;
  assert(diagnostic);
  for (const detail of ['history warm-result 1: sqlPrepares', 'history warm-result 10: unrelatedEffectRows']) {
    assert(diagnostic.missing.includes(detail), detail);
  }
  assert(!diagnostic.missing.some(reason => ['databaseReads', 'targetRowsRead', 'unrelatedRunRows'].some(key => reason.endsWith(key))));
  const drift = assess(build(rows => {rows[1].executedSelects++;})).diagnosticGates.history;
  assert.deepEqual(drift.failures, []);
  assert(historyDiagnostic(drift).profiledPhysicalReads?.failures.includes(
    'history warm-result 10: target databaseReads changed with unrelated history'));
  const scope = assess(build(rows => {rows[1].unrelatedRunBodyReads++; rows[1].physicalNamespaces.client_runs++; rows[1].physicalNamespaces.client_local_settings--;}))
    .diagnosticGates.history;
  assert.deepEqual(scope.failures, []);
  assert(historyDiagnostic(scope).profiledPhysicalReads?.failures.includes('history warm-result 10: unrelatedRunRows is not zero'));
  const settings = (scan: (rows: HistoryMeasurement[]) => void) => build(rows => {
    for (const row of rows) {
      row.boundedBodySelects = row.bodyReadPorts = 7;
      row.settingsInventory = {factSha256: '2'.repeat(64), sqliteGeneration: '0', members: 1,
        completeScans: 2, unmatchedScopes: 0, comparedRows: 2, trailingChecks: 2};
    }
    scan(rows);
  });
  const repeated = assess(settings(() => {})).diagnosticGates;
  const settingsChecks = historyDiagnostic(repeated.history).profiledSettingsInventory;
  assert(settingsChecks);
  assert(settingsChecks.failures.includes(
    'warm-result history 1 settings membership: configuration-inventory must run once per unchanged fact'));
  assert(settingsChecks.operations.some(row => row.fullCallsByKind['configuration-inventory'] === 2));
  assert(repeated.structure.missing.includes('warm-result'));
  assert(historyDiagnostic(repeated.history).profiledPhysicalReads?.missing.includes(
    'history warm-result 1: fullConfigurationInventories'));
  assert.throws(() => assess(settings(rows => {rows[1].settingsInventory!.trailingChecks = 1;})), /settings inventory counts/u);
  assert.throws(() => assess(settings(rows => {rows[1].settingsInventory!.factSha256 = '3'.repeat(64);})), /original settings inventory changed/u);
  assert.throws(() => assess(settings(rows => {delete rows[1].settingsInventory;})), /observation coverage changed/u);
  assert.throws(() => assess(build(rows => {rows[1].targetRow = {...targetRow, generation: '4'};})), /original Saved target changed/u);
  assert.throws(() => assess(build(rows => {rows[1].bodyReadPorts--;})), /Invalid original Saved Run history SQLite counters/u);
  const tampered = build();
  tampered.stdout = Buffer.concat([tampered.stdout, Buffer.from('\n')]);
  assert.throws(() => assess(tampered), /original successful interpreter wait/u);
  const partial = build();
  delete partial.wait;
  const pending = assess(partial).diagnosticGates.history;
  assert.equal(pending.status, 'incomplete');
  assert(pending.missing.includes('original Saved Run history observation, stdout and wait receipt'));
  assert(pending.missing.includes('history warm-result 1'));

  const lines = build().stdout.toString('utf8').split('\n');
  const population = lines.findIndex(line => line.includes('"phase":"populate","size":10'));
  const prefix = lines.slice(0, population + 1).join('\n') + '\n';
  const timed = {attempt: attemptBytes(attempt), stdout: Buffer.from(prefix + '{"phase":')};
  const incomplete = assess(timed).diagnosticGates.history;
  assert.equal(incomplete.status, 'incomplete');
  assert.deepEqual(historyDiagnostic(incomplete).progress, {requestedLevels: [1, 10], processPid: identity.pid,
    lastReportedPhase: {phase: 'populate', size: 10, completed: 1}});
  assert.equal(Object.hasOwn(historyDiagnostic(incomplete), 'levels'), false);
  assert.equal(Object.hasOwn(historyDiagnostic(incomplete), 'firstClose'), false);
  assert(incomplete.missing.includes('history warm-result 1'));
  const wait = {...JSON.parse(build().wait!.toString('utf8')), code: -15, stdout: prefix};
  const stopped = historyDiagnostic(assess({...timed, stdout: Buffer.from(prefix), wait: attemptBytes(wait)}).diagnosticGates.history);
  assert.equal(stopped.progress?.waitExitCode, -15);
  assert.throws(() => assess({...timed, attempt: attemptBytes({...attempt, cohortSha256: '0'.repeat(64)})}), /Foreign .* history attempt/u);
  assert.throws(() => assess({...timed, attempt: attemptBytes({...attempt, imageSha256: '0'.repeat(64)})}), /Foreign Python Saved Run history attempt module or AOT image/u);
  assert.throws(() => assess({...timed, stdout: Buffer.from(prefix), wait: attemptBytes({...wait, pid: 0})}), /original interpreter wait/u);
});

function ownedSqliteStatusObservation(sourceSha: string, platform: string, cohortSha256: string,
                                     interpreter: string,
                                     interpreterIdentity: {python: string; pythonExecutableSha256: string}) {
  const snapshot = {databaseSha256: '4'.repeat(64), totalChanges: 69, inTransaction: false, transactionControlEpoch: 368};
  const environment = platform === 'linux-x64' ? {platform: 'linux', architecture: 'x86_64'} :
    {platform: 'darwin', architecture: 'arm64'};
  return {kind: 'ordinary-python-sqlite-owned-status-envelope', sourceSha, platform, interpreter,
    cohortSha256, seedFixtureSha256: ordinarySeedCaseSha256('warm-select'),
    environment: {...environment, ...interpreterIdentity},
    original: {firstClose: true, status: 'succeeded', statusRevision: 3, sqliteVersion: '3.50.4',
      transactionControlAttempts: 2, before: {...snapshot}, after: {...snapshot, transactionControlEpoch: 370},
      settings: {journal_mode: 'delete', synchronous: 3},
      ref: {namespaceId: 'local', authorityScopeCid: 'sha256:' + '5'.repeat(64), runDefinitionCid: 'sha256:' + '6'.repeat(64)}},
    acceptanceEligible: false, missing: ['per-group SQLite read and write correspondence',
      'physical current Account and policy correspondence', 'same-condition SQLite replay populations']};
}

test('owned SQLite status evidence is retained without admitting an absent replay', () => {
  const sourceSha = '1'.repeat(40), platform = 'darwin-arm64';
  const interpreter = '/original/consumer/venv/bin/python';
  const interpreterIdentity = {python: '3.12.10', pythonExecutableSha256: '2'.repeat(64)};
  const stage = {sourceSha, python: {interpreter, interpreterIdentity, manifestSha256: '3'.repeat(64)}};
  const observation = ownedSqliteStatusObservation(sourceSha, platform, stage.python.manifestSha256,
    interpreter, interpreterIdentity);
  const control = (record = observation, receipt: {status?: object} = {}) => ({retained: {'warm-status': {
    observationText: JSON.stringify(record), ...receipt}}});
  const assessed = assessPythonReleaseMeasurements(stage, platform, {}, control());
  assert.equal(assessed.fullPerformanceAccepted, false);
  assert.equal(assessed.publicLatency.status, 'incomplete');
  assert.equal(assessed.pythonSqliteControls['warm-statusObservation']?.transactionControlAttempts, 2);
  assert(assessed.missing.includes('warm-status: same-condition SQLite replay populations'));
  assert.equal(assessed.pythonSqliteControls['warm-status'], undefined);
  const profile = freezePythonSqliteProfile(stage, platform, control());
  assert.equal(profile.status, 'incomplete');
  assert.equal(profile.operations['warm-status'], undefined);
  const invalidObservations: [change: (record: typeof observation) => void, error: RegExp][] = [
    [record => {record.interpreter = '/foreign/python';}, /Foreign owned SQLite status observation/u],
    [record => {record.seedFixtureSha256 = '0'.repeat(64);}, /Foreign owned SQLite status observation/u],
    [record => {record.acceptanceEligible = true;}, /must retain missing comparison work/u],
    [record => {record.original.firstClose = false;}, /Incomplete owned SQLite status/u],
    [record => {record.original.after.totalChanges++;}, /Owned status changed durable state/u],
    [record => {record.original.transactionControlAttempts++;}, /transaction-control evidence/u],
  ];
  for (const [change, error] of invalidObservations) {
    const changed = structuredClone(observation);
    change(changed);
    assert.throws(() => assessPythonSqliteControls(stage, platform, control(changed)), error);
  }
  assert.throws(() => assessPythonSqliteControls(stage, platform, control(observation, {status: {}})),
    /Unmatched owned SQLite diagnostic operation/u);
});

function originalSqliteHostFiles() {
  const member = (digit: string) => ({length: 24, sha256: digit.repeat(64)});
  const adopted = member('1'), account = member('2'), policy = member('3');
  const fences = {
    'namespace:21:client_local_adoption:adoption': {...adopted, generation: '0'},
    'namespace:21:client_local_settings:manifest': {...member('4'), generation: '0'},
    'namespace:21:client_local_settings:file:policy.json': {...policy, generation: '0'},
    'submission-epoch-authority': {...member('5'), generation: '17'},
  };
  const groups = {
    source: {observations: 2, members: {'account.json': account, 'policy.json': policy}},
    state: {observations: 3, members: {'account.json': account, 'configuration-custody.json': member('6'),
      'initialization.json': member('7'), 'journal-custody.json': adopted}},
  };
  return {fences, groups, member};
}

test('same-install SQLite status replay keeps its matched read positions and zero durable writes diagnostic', async t => {
  const sourceSha = '1'.repeat(40), platform = 'darwin-arm64';
  const hash = (digit: string) => digit.repeat(64);
  const stage = {sourceSha, python: {interpreter: '/stage/consumer/venv/bin/python', manifestSha256: hash('2'),
    runtime: {moduleSha256: hash('3'), imageSha256: hash('4')}}};
  const census = {count: 2, sequenceSha256: hash('5'), countsByTemplateSha256: {[hash('6')]: 2}};
  type Census = typeof census;
  type CurrentFiles = {groups: ReturnType<typeof originalSqliteHostFiles>['groups']; bodyReadCalls: number; bodyReadBytes: number};
  type NeededSQLite = {durableWrites: number; ownedReadTransactions: number; revision: number; materializedSha256: string;
    roleCounts: Record<string, number>; readStatementCensus: Census};
  type Position = {iteration: number; readStatementCensus: Census; fileReadCalls: number;
    originalOwnerReadGroups: {transactionScope: string; calls: number; kind?: string; afterCommits?: number; requestedRoles?: readonly string[]}[]; ownedReadCallsByScope: {read: number};
    ownedReadTransactions: number; neededSQLite?: NeededSQLite; currentFiles?: CurrentFiles};
  const original = {
    kind: 'ordinary-python-owned-status-replay/1', operation: 'warm-status',
    source: sourceSha, cohortSha256: stage.python.manifestSha256, platform, interpreter: stage.python.interpreter,
    ...stage.python.runtime, stageSha256: hash('7'), fixtureSha256: ordinarySeedCaseSha256('warm-status'),
    mode: 'untimed owner observation', acceptanceEligible: false, firstClose: true, replayFirstClose: true,
    closedDatabaseSha256: hash('8'), durableStateSha256: hash('9'), durableWrites: 0, terminalAcknowledgements: 1,
    seedAcknowledgementSha256: hash('c'), sqliteVersion: '3.50.4',
    connectionConditions: {settings: {journal_mode: 'delete', synchronous: 3}, connectionConditions: {
      transactionControl: 'explicit-sql', isolationLevel: null, statementCacheEntries: 128, checkSameThread: false,
      timeoutSeconds: 1}},
    originalRun: {namespaceId: 'local', authorityScopeCid: 'sha256:' + hash('a'), runDefinitionCid: 'sha256:' + hash('b')},
    status: 'succeeded', statusRevision: 0,
    positions: [0, 1].map(iteration => ({iteration, readStatementCensus: census, fileReadCalls: 0,
      originalOwnerReadGroups: [{transactionScope: 'read', calls: 2}], ownedReadCallsByScope: {read: 2},
      ownedReadTransactions: 1})),
  };
  type Wait = {pid: number; clock: string; code: number; executable: string; startedNs: string | number; endedNs: string};
  type Scope = {authorityScopeCid: string; accountConfigurationCid: string};
  type DiagnosticControl = {kind: string; purpose: string; acceptanceEligible: boolean; profiled: boolean; closed: boolean;
    durableWrites: number; readTransactionsPerPosition: number; roleCounts: Record<string, number>; source: string;
    cohortSha256: string; platform: string; moduleSha256: string; imageSha256: string; fixtureSha256: string;
    sqliteVersion: string; settings: typeof original.connectionConditions.settings;
    connectionConditions: typeof original.connectionConditions.connectionConditions;
    environment: {platform: string; architecture: string; pythonExecutableSha256: string; python?: string};
    specificationSha256: string; snapshotSha256: string; originalStateSha256: string;
    samples: {iteration: number; wallNs: number; cpuUserUs: number; cpuSystemUs: number; revision: number;
      materializedSha256: string}[]};
  type ChildControl = {kind: string; receiptText: string; wait?: Wait & {receiptSha256: string}};
  type Observation = Omit<typeof original, 'positions'> & {positions: Position[];
    currentFences?: ReturnType<typeof originalSqliteHostFiles>['fences'];
    currentFileOwnersSha256?: string; currentScope?: Scope; matchedStatusControl?: DiagnosticControl | ChildControl};
  const data: Observation = original;
  const root = mkdtempSync(join(tmpdir(), 'actql-rc-status-owner-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const directory = join(root, 'sqlite-controls');
  mkdirSync(join(directory, 'warm-status'), {recursive: true});
  const text = JSON.stringify(data);
  writeFileSync(join(directory, 'warm-status', 'physical-owner-replay.json'), text);
  const controls = await readPythonSqliteControls(directory);
  assert.equal(controls.ownedStatusReplayText, text);
  const diagnostics = assessPythonSqliteControls(stage, platform, controls);
  assert.deepEqual(diagnostics['warm-statusPhysicalReplay'], {
    observationSha256: createHash('sha256').update(text).digest('hex'), durableWrites: 0,
    statusRevision: 0, acceptanceEligible: false,
    positionFacts: [0, 1].map(iteration => ({iteration, readTransactions: 1, resultBearingStatements: 2, observedFileReads: 0})),
  });
  assert.equal(diagnostics['warm-status'], undefined);
  assert.equal(freezePythonSqliteProfile(stage, platform, controls).status, 'incomplete');
  const currentStatus = structuredClone(data);
  currentStatus.kind = 'ordinary-python-owned-status-replay/2';
  const {fences, groups: currentGroups, member} = originalSqliteHostFiles();
  const measuredPosition = (position: Position) => {
    position.readStatementCensus = {count: 77, sequenceSha256: hash('5'), countsByTemplateSha256: {[hash('6')]: 77}};
    position.neededSQLite = {durableWrites: 0, ownedReadTransactions: 1, revision: 0,
      materializedSha256: createHash('sha256').update('{"status":"succeeded"}').digest('hex'),
      roleCounts: {target: 7, 'metadata-batch': 1, inventory: 12},
      readStatementCensus: {count: 20, sequenceSha256: hash('e'), countsByTemplateSha256: {[hash('f')]: 20}}};
  };
  currentStatus.currentFences = fences;
  for (const position of currentStatus.positions) {
    measuredPosition(position);
    position.fileReadCalls = 1;
    position.currentFiles = {groups: currentGroups, bodyReadCalls: 1, bodyReadBytes: 24};
  }
  const assessCurrent = (value: Observation) => assessPythonSqliteControls(stage, platform,
    {ownedStatusReplayText: JSON.stringify(value)})['warm-statusPhysicalReplay']!;
  for (const [kind, namespaces, roles, count] of [
    ['installation-fence-comparison', ['client_local_adoption', 'client_local_settings', 'unclassified'],
      {target: 7, 'installation-fences': 1}, 8],
    ['installation-inventory-comparison', ['client_local_adoption', 'client_local_settings'],
      {target: 7, 'metadata-batch': 1, 'installation-inventory': 1}, 9],
    ['ordered-inventory-comparison', ['client_local_adoption'],
      {target: 7, 'metadata-batch': 1, 'adoption-inventory': 1, inventory: 3}, 12],
  ] as const) {
    const bounded = structuredClone(currentStatus);
    for (const position of bounded.positions) {
      position.originalOwnerReadGroups[0] = {kind, transactionScope: 'read', afterCommits: 0, calls: 2, requestedRoles: namespaces};
      position.neededSQLite!.roleCounts = {...roles};
      position.neededSQLite!.readStatementCensus = {count, sequenceSha256: hash('e'),
        countsByTemplateSha256: {[hash('f')]: count}};
    }
    const readback = assessCurrent(bounded);
    assert(readback.positionFacts.every(position => position.neededSQLite!.resultBearingStatements === count));
    assert.equal(readback.acceptanceEligible, false);
    const foreign = structuredClone(bounded);
    foreign.positions[1].originalOwnerReadGroups[0].kind = 'foreign-comparison';
    assert.throws(() => assessCurrent(foreign), /(?:inventory comparison|metadata and complete Host inventory|ordered Host namespace comparison)/u);
    const foreignNamespace = structuredClone(bounded);
    foreignNamespace.positions[1].originalOwnerReadGroups[0].requestedRoles = ['unclassified'];
    assert.throws(() => assessCurrent(foreignNamespace), /(?:inventory comparison|metadata and complete Host inventory|ordered Host namespace comparison)/u);
    const missing = structuredClone(bounded);
    missing.positions[1].neededSQLite!.roleCounts.target--;
    assert.throws(() => assessCurrent(missing), /(?:Missing exact targets|metadata and complete Host inventory)/u);
  }
  const currentReadback = assessCurrent(currentStatus);
  assert.equal(currentReadback.acceptanceEligible, false);
  for (const position of currentReadback.positionFacts) {
    assert.deepEqual(position.currentHostFiles, {
      memberSha256: createHash('sha256').update(JSON.stringify({
        source: currentGroups.source.members, state: currentGroups.state.members,
      })).digest('hex'),
      observations: {source: 2, state: 3}, bodyReadCalls: 1, bodyReadBytes: 24,
    });
  }
  for (const [mutate, error] of ([
    [value => {for (const position of value.positions) delete position.neededSQLite;}, /Needed SQLite status work/u],
    [value => {delete value.currentFences;}, /Expected current Host fences/u],
    [value => {delete value.positions[0].currentFiles;}, /Missing physical Host files/u],
    [value => {value.positions[0].currentFiles!.groups.source.observations = 0;}, /Unmatched original physical Host file/u],
    [value => {value.positions[0].currentFiles!.groups.source.members['policy.json'] = member('f');},
      /Unmatched original physical Host file/u],
    [value => {value.positions[0].fileReadCalls = 0;}, /Unmatched physical Host file body read population/u],
    [value => {value.positions[1].currentFiles = structuredClone(value.positions[1].currentFiles!);
      value.positions[1].currentFiles!.groups.state.members['initialization.json'] = member('f');},
      /Original physical Host file membership or bytes changed/u],
  ] satisfies [ mutate: (value: Observation) => void, error: RegExp ][])) {
    const changed = structuredClone(currentStatus);
    mutate(changed);
    assert.throws(() => assessCurrent(changed), error);
  }
  for (const mutate of ([
    value => {value.cohortSha256 = hash('f');},
    value => {value.fixtureSha256 = hash('f');},
    value => {value.durableWrites = 1;},
    value => {value.terminalAcknowledgements++;},
    value => {value.connectionConditions.settings.journal_mode = 'wal';},
    value => {value.replayFirstClose = false;},
    value => {value.positions.pop();},
    value => {value.positions[0].iteration = 1;},
    value => {value.positions[0].readStatementCensus.count++;},
    value => {value.positions[0].originalOwnerReadGroups[0].transactionScope = 'write';},
    value => {value.positions[0].ownedReadCallsByScope.read--;},
  ] satisfies ((value: Observation) => void)[])) {
    const altered = structuredClone(data);
    mutate(altered);
    assert.throws(() => assessPythonSqliteControls(stage, platform, {ownedStatusReplayText: JSON.stringify(altered)}));
  }
  const joined = structuredClone(data);
  for (const position of joined.positions) measuredPosition(position);
  const compare = (value: Observation) => assessPythonSqliteControls(stage, platform, {ownedStatusReplayText: JSON.stringify(value)});
  assert(compare(joined)['warm-statusPhysicalReplay']!.positionFacts.every(position =>
    position.neededSQLite!.resultBearingStatements === 20 && position.neededSQLite!.durableWrites === 0));
  assert.equal(freezePythonSqliteProfile(stage, platform, {ownedStatusReplayText: JSON.stringify(joined)}).status, 'incomplete');
  for (const mutate of ([
    value => {delete value.positions[0].neededSQLite;},
    value => {value.positions[0].neededSQLite!.roleCounts.target--;},
    value => {value.positions[0].neededSQLite!.roleCounts.cancellation = 1;},
    value => {value.positions[0].neededSQLite!.ownedReadTransactions = 2;},
    value => {value.positions[0].neededSQLite!.revision++;},
    value => {value.positions[0].neededSQLite!.materializedSha256 = hash('d');},
  ] satisfies ((value: Observation) => void)[])) {
    const altered = structuredClone(joined);
    mutate(altered);
    assert.throws(() => compare(altered));
  }
  const measured = structuredClone(joined) as Observation & {matchedStatusControl: DiagnosticControl};
  measured.matchedStatusControl = {kind: 'ordinary-python-needed-sqlite-status-control/1',
    purpose: 'diagnostic', acceptanceEligible: false, profiled: false, closed: true,
    durableWrites: 0, readTransactionsPerPosition: 1, roleCounts: measured.positions[0].neededSQLite!.roleCounts,
    source: measured.source, cohortSha256: measured.cohortSha256, platform, moduleSha256: measured.moduleSha256,
    imageSha256: measured.imageSha256, fixtureSha256: measured.fixtureSha256, sqliteVersion: measured.sqliteVersion,
    settings: measured.connectionConditions.settings, connectionConditions: measured.connectionConditions.connectionConditions,
    environment: {platform: 'darwin', architecture: 'arm64', pythonExecutableSha256: hash('7')},
    specificationSha256: hash('7'), snapshotSha256: hash('8'), originalStateSha256: measured.durableStateSha256,
    samples: [0, 1, 2].map(iteration => ({iteration, wallNs: 500_000, cpuUserUs: 7, cpuSystemUs: 1, revision: 0,
      materializedSha256: measured.positions[0].neededSQLite!.materializedSha256}))};
  assert.equal(compare(measured)['warm-statusPhysicalReplay']!.matchedStatusControl!.summary.count, 3);
  assert.equal(freezePythonSqliteProfile(stage, platform, {ownedStatusReplayText: JSON.stringify(measured)}).status, 'incomplete');
  for (const mutate of ([
    value => {value.matchedStatusControl.profiled = true;},
    value => {value.matchedStatusControl.durableWrites = 1;},
    value => {value.matchedStatusControl.samples.pop();},
    value => {value.matchedStatusControl.samples[1].revision = 1;},
    value => {value.matchedStatusControl.originalStateSha256 = hash('e');},
    value => {value.matchedStatusControl.environment.architecture = 'x86_64';},
  ] satisfies ((value: typeof measured) => void)[])) {
    const altered = structuredClone(measured);
    mutate(altered);
    assert.throws(() => compare(altered));
  }
  const observed = structuredClone(currentStatus) as Observation & {matchedStatusControl: ChildControl};
  const clockBase = 9_100_000_000_000_000n;
  const time = (offset: number) => String(clockBase + BigInt(offset));
  const clock = 'python.perf_counter_ns';
  const child = {...measured.matchedStatusControl, kind: 'ordinary-python-needed-sqlite-status-child/1',
    pid: 1234, clock, stageSha256: observed.stageSha256, originalRun: observed.originalRun,
    samples: measured.matchedStatusControl.samples.map((sample, index) => ({...sample,
      startedNs: time(10 + index * 600_000), endedNs: time(10 + index * 600_000 + sample.wallNs)}))};
  const retainChild = (receipt: object, previousWait: Wait) => {
    const receiptText = JSON.stringify(receipt, null, 2);
    return {kind: 'ordinary-python-needed-sqlite-status-control/2', receiptText,
      wait: {...previousWait, receiptSha256: createHash('sha256').update(receiptText).digest('hex')}};
  };
  observed.matchedStatusControl = retainChild(child, {pid: child.pid, clock, code: 0,
    executable: stage.python.interpreter, startedNs: time(0), endedNs: time(2_000_000)});
  const matched = assessCurrent(observed).matchedStatusControl!;
  assert.equal(matched.summary.count, 3);
  assert.deepEqual(matched.childWait, {pid: child.pid, clock, startedNs: time(0), endedNs: time(2_000_000),
    receiptSha256: observed.matchedStatusControl.wait!.receiptSha256});
  assert.equal(freezePythonSqliteProfile(stage, platform, {ownedStatusReplayText: JSON.stringify(observed)}).status,
    'incomplete');
  for (const mutate of ([
    value => {value.receiptText += '\n';},
    value => {delete value.wait;},
    value => {value.wait!.code = 1;},
    value => {value.wait!.pid++;},
    value => {value.wait!.executable = '/foreign/python';},
    value => {value.wait!.clock = 'wall';},
    value => {value.wait!.startedNs = time(11);},
    value => {value.wait!.endedNs = time(1_700_000);},
    value => {value.wait!.startedNs = Number(value.wait!.startedNs);},
  ] satisfies ((value: ChildControl) => void)[])) {
    const altered = structuredClone(observed);
    mutate(altered.matchedStatusControl);
    assert.throws(() => assessCurrent(altered), /SQLite status/u);
  }
  for (const mutate of ([
    value => {value.originalRun.runDefinitionCid = 'sha256:' + hash('f');},
    value => {value.stageSha256 = hash('f');},
    value => {value.samples[1].startedNs = time(499_999); value.samples[1].endedNs = time(999_999);},
    value => {value.samples[1].wallNs++;},
    value => {value.samples.reverse();},
    value => {value.samples.push(value.samples[2]);},
    value => {value.acceptanceEligible = true;},
  ] satisfies ((value: typeof child) => void)[])) {
    const altered = structuredClone(observed);
    const changed = structuredClone(child);
    mutate(changed);
    altered.matchedStatusControl = retainChild(changed, observed.matchedStatusControl.wait!);
    assert.throws(() => assessCurrent(altered), /SQLite status/u);
  }
  const hostBacked = structuredClone(observed);
  hostBacked.currentFileOwnersSha256 = hash('d');
  for (const position of hostBacked.positions) {
    position.fileReadCalls = 0;
    Object.assign(position.currentFiles!, {bodyReadCalls: 0, bodyReadBytes: 0});
  }
  type RunRead = {principalId: string; connection: string; resource: string; operation: string;
    transactionScope: string; entryId: string};
  type HostCurrent = {files: {memberSha256: string; ownerSha256: string}; sourceChecksPerPosition: number;
    stateChecksPerPosition: number; firstClose: boolean; closedDatabaseSha256: string; runRead?: RunRead};
  const physical: typeof child & {hostCurrent?: HostCurrent} = {...child, kind: 'ordinary-python-needed-sqlite-status-child/2',
    hostCurrent: {files: {memberSha256: currentReadback.positionFacts[0].currentHostFiles!.memberSha256,
      ownerSha256: hostBacked.currentFileOwnersSha256!}, sourceChecksPerPosition: 1, stateChecksPerPosition: 1,
    firstClose: true, closedDatabaseSha256: hostBacked.closedDatabaseSha256}};
  hostBacked.matchedStatusControl = retainChild(physical, observed.matchedStatusControl.wait!);
  assert.deepEqual(assessCurrent(hostBacked).matchedStatusControl!.hostCurrent, physical.hostCurrent);
  assert.equal(freezePythonSqliteProfile(stage, platform, {ownedStatusReplayText: JSON.stringify(hostBacked)}).status,
    'incomplete');
  for (const mutate of ([
    value => {delete value.hostCurrent;},
    value => {value.kind = child.kind;},
    value => {value.hostCurrent!.files.ownerSha256 = hash('f');},
    value => {value.hostCurrent!.files.memberSha256 = hash('f');},
    value => {value.hostCurrent!.closedDatabaseSha256 = hash('f');},
    value => {value.hostCurrent!.stateChecksPerPosition = 0;},
    value => {value.hostCurrent!.firstClose = false;},
  ] satisfies ((value: typeof physical) => void)[])) {
    const altered = structuredClone(hostBacked);
    const changed = structuredClone(physical);
    mutate(changed);
    altered.matchedStatusControl = retainChild(changed, observed.matchedStatusControl.wait!);
    assert.throws(() => assessCurrent(altered), /SQLite status.*Host file/u);
  }
  const missedBodyRead = structuredClone(hostBacked);
  missedBodyRead.positions[0] = structuredClone(observed.positions[0]);
  assert.throws(() => assessCurrent(missedBodyRead), /SQLite status.*Host file/u);
  const release = structuredClone(hostBacked);
  release.currentScope = {authorityScopeCid: release.originalRun.authorityScopeCid, accountConfigurationCid:
    'sha256:' + hash('c')};
  type ReleaseSample = (typeof physical.samples)[number] & {runRead?: string};
  type ReleaseChild = Omit<typeof physical, 'samples'> & {packageVersion: string; currentScope?: Scope; samples: ReleaseSample[]};
  const releaseChild: ReleaseChild = {...physical, purpose: 'release-control', packageVersion: '0.0.3',
    currentScope: release.currentScope, environment: {...physical.environment, python: '3.12.12'},
    samples: Array.from({length: 100}, (_, iteration) => ({...physical.samples[0], iteration,
      startedNs: time(10 + iteration * 600_000), endedNs: time(510_010 + iteration * 600_000), wallNs: 510_000}))};
  const wait = {...observed.matchedStatusControl.wait!, endedNs: time(61_000_000)};
  release.matchedStatusControl = retainChild(releaseChild, wait);
  const pinned = {...stage, python: {...stage.python,
    interpreterIdentity: {python: '3.12.12', pythonExecutableSha256: hash('7')}}};
  const releaseText = JSON.stringify(release);
  writeFileSync(join(directory, 'warm-status', 'physical-owner-replay.json'), releaseText);
  const held = await readPythonSqliteControls(directory);
  assert.deepEqual(held.files['warm-status'], {format: 'physical-owner-status',
    observationSha256: createHash('sha256').update(releaseText).digest('hex'),
    receiptSha256: release.matchedStatusControl.wait!.receiptSha256});
  const formal = assessPythonSqliteControls(pinned, platform, held)['warm-status']!;
  assert('summary' in formal && 'statusRevision' in formal);
  assert.equal(formal.summary.count, 100);
  assert.equal(formal.statusRevision, 0);
  assert.equal(formal.acceptanceEligible, false);
  const profile = freezePythonSqliteProfile(pinned, platform, held);
  assert.equal(profile.status, 'incomplete');
  assert.equal(profile.operations['warm-status']!.acceptanceEligible, false);
  assert(profile.missing.includes('warm-status: same-candidate explicit policy refusal correspondence'));
  assert(profile.missing.includes('warm-status: same-candidate original cancellation correspondence'));
  assert(!profile.missing.includes('warm-status: original SQLite observation and control receipt bytes'));
  assert.throws(() => assessPythonSqliteControls(stage, platform, held), /staged v0.0.3/u);
  for (const [mutate, failure] of ([
    [value => {value.samples.pop();}, /Incomplete original SQLite status control samples/u],
    [value => {value.packageVersion = '0.0.1';}, /staged v0.0.3/u],
    [value => {value.currentScope = {...value.currentScope!, authorityScopeCid: 'sha256:' + hash('f')};},
      /protection scope/u],
    [value => {delete value.currentScope;}, /protection scope/u],
    [value => {value.environment.pythonExecutableSha256 = hash('f');}, /installed Python SQLite control interpreter/u],
  ] satisfies [ mutate: (value: ReleaseChild) => void, failure: RegExp ][])) {
    const changed = structuredClone(releaseChild);
    mutate(changed);
    const value = {...release, matchedStatusControl: retainChild(changed, wait)};
    assert.throws(() => assessPythonSqliteControls(pinned, platform, {ownedStatusReplayText: JSON.stringify(value)}),
      failure);
  }
  const selected = {sourceSha, platform, manifestSha256: pinned.python.manifestSha256, version: '0.0.3'};
  const encode = (value: unknown) => Buffer.from(JSON.stringify(value) + '\n');
  const phases = Object.fromEntries(pythonCancellationPhaseFiles.map((file, index) => {
    const [facade, , phase] = file.slice(0, -'.stdout'.length).split('-');
    const initial = phase === 'initial';
    return [file, encode({case: 'cancellation', mode: 'local', version: selected.version, actualCases: 1,
      facade, phase, pid: 701 + index, admitted_inflight: initial, original_cancel_accepted: true,
      cancel_lookup_same: true, original_run_reused: !initial, same_host_healthy_after_cancel: initial,
      saved_read_only: !initial, first_close: true, closed: true, reported_physical_stop: 'confirmed'})];
  }));
  const acceptance = encode({source_sha: sourceSha, platform, package_version: selected.version,
    cohort_sha256: selected.manifestSha256, normal_wheel_install: true, public_local_accepted: true,
    installed_active_cancellation: true, cancelled_saved_recovery: true, first_cancel_case_close: true,
    steps: pythonCancellationPhaseFiles.map(file => ({name: file.slice(0, -'.stdout'.length), exit_code: 0, timed_out: false}))});
  const proof = verifyPythonCancellationPhases(acceptance, phases, selected);
  const packages = join(root, 'packages');
  mkdirSync(packages);
  writeFileSync(join(root, 'archive.json'), encode({...selected, producerAcceptanceSha256: proof.acceptanceSha256,
    producerCancellation: proof}));
  writeFileSync(join(packages, 'acceptance.json'), acceptance);
  for (const [file, bytes] of Object.entries(phases)) writeFileSync(join(packages, file), bytes);
  const originalCancellation = await readPythonSqliteControls(directory);
  const cancelledStatus = assessPythonSqliteControls(pinned, platform, originalCancellation)['warm-status'];
  assert(cancelledStatus && 'cancellation' in cancelledStatus);
  assert.deepEqual(cancelledStatus.cancellation, proof);
  const withCancellation = freezePythonSqliteProfile(pinned, platform, originalCancellation);
  assert.equal(withCancellation.status, 'incomplete');
  assert(withCancellation.missing.includes('warm-status: same-candidate explicit policy refusal correspondence'));
  assert(!withCancellation.missing.includes('warm-status: same-candidate original cancellation correspondence'));
  const fixtureSha = (file: string) => createHash('sha256')
    .update(readFileSync(new URL(`./fixtures/${file}.json`, import.meta.url))).digest('hex');
  const candidateDefinitionCid = 'sha256:' + createHash('sha256').update('unissued-status-control').digest('hex');
  const accountDigests = {
    allow: 'b115583570cc5c8c66a91bc088db4d48b0f7334f3c1d232aa9f60162b3cb2302',
    deny: '596aa3bfbea41bf66dc131f67d22cc9fec110c63a2dd43a3d219d1634e01a43e',
  };
  const statusPolicies = Object.fromEntries(Object.entries(accountDigests).map(([policy, accountSha256], index) => {
    const process = (phase: string, pid: number) => ({phase, policy, pid, wait: {pid, code: 0}, firstClose: true, accountSha256});
    return [policy, {accountSha256, peer: {tcp: 0, tls: 0, trust_alerts: 0, ambiguous_handshake_failures: 0,
      application_connections: 0, posts: 0, partial_responses: 0, request_hashes: [], rejected: []},
    bootstrap: {...process('bootstrap', 301 + index * 2), zeroInitialRunAndDelivery: true, storeSha256: hash('3')},
    status: {...process('status', 302 + index * 2), ref: {namespaceId: 'local',
      authorityScopeCid: 'sha256:' + hash(index ? 'a' : 'b'), runDefinitionCid: candidateDefinitionCid},
    scopedCandidateAbsent: true, writes: 0, sourceOpens: 0, closedDatabaseSha256: hash('4'),
    beforeDurableSha256: hash('5'), afterDurableSha256: hash('5'),
    outcome: {code: 'ClientTransportUnknown', chain: [{type: 'LocalCoreError', operation: 'produce_submission_lookup',
      code: index ? -32 : -31}]}}}];
  }));
  const policyReceipt = {kind: 'ordinary-python-status-policy-control/1', source: sourceSha, platform,
    packageVersion: '0.0.3', cohortSha256: selected.manifestSha256, interpreter: pinned.python.interpreter,
    fixtureSha256: fixtureSha('python-portable-model-source-case'),
    workloadSha256: fixtureSha('python-ordinary-operation-cases'), request: 'run/read', candidateDefinitionCid,
    formalAcceptance: false, policies: statusPolicies};
  const policyPath = join(directory, 'warm-status', 'policy.json');
  const policyText = JSON.stringify(policyReceipt);
  writeFileSync(policyPath, policyText);
  const withPolicy = await readPythonSqliteControls(directory);
  assert.equal(withPolicy.ownedStatusPolicyText, policyText);
  const policyStatus = assessPythonSqliteControls(pinned, platform, withPolicy)['warm-status'];
  assert(policyStatus && 'policy' in policyStatus);
  assert.deepEqual(policyStatus.policy,
    {receiptSha256: createHash('sha256').update(policyText).digest('hex'), processCount: 4, formalAcceptance: false});
  const withBoth = freezePythonSqliteProfile(pinned, platform, withPolicy);
  assert.equal(withBoth.status, 'incomplete');
  assert(!withBoth.missing.includes('warm-status: same-candidate explicit policy refusal correspondence'));
  assert(withBoth.missing.includes('warm-status: effective Run read Account decision in the measured status control'));
  assert(!withBoth.missing.includes('warm-status: same-candidate original cancellation correspondence'));
  const account = {length: 525, sha256: 'aaa4d96c987f84530038f7a3e41fec16e094a8df585a5ec604d69bab646fb78e'};
  const accountBound = structuredClone(release);
  accountBound.currentScope!.accountConfigurationCid = `sha256:${account.sha256}`;
  for (const {currentFiles} of accountBound.positions) {
    const {groups} = currentFiles!;
    groups.source.members['account.json'] = account;
    groups.state.members['account.json'] = account;
  }
  const accountChild = structuredClone(releaseChild);
  accountChild.currentScope = accountBound.currentScope;
  const {source, state} = accountBound.positions[0].currentFiles!.groups;
  accountChild.hostCurrent!.files.memberSha256 = createHash('sha256')
    .update(JSON.stringify({source: source.members, state: state.members})).digest('hex');
  accountChild.hostCurrent!.runRead = {principalId: 'local-cli', connection: 'local', resource: 'run', operation: 'read',
    transactionScope: 'read', entryId: 'local-run-control'};
  for (const sample of accountChild.samples) sample.runRead = 'local-run-control';
  const measureWithAccount = (observation: Observation, receipt: ReleaseChild) => JSON.stringify({...observation,
    matchedStatusControl: retainChild(receipt, wait)});
  const eligibleText = measureWithAccount(accountBound, accountChild);
  const observationPath = join(directory, 'warm-status', 'physical-owner-replay.json');
  writeFileSync(observationPath, eligibleText);
  const observedAccount = await readPythonSqliteControls(directory);
  const withAccount = assessPythonSqliteControls(pinned, platform, observedAccount);
  assert.equal(withAccount['warm-statusPhysicalReplay']!.matchedStatusControl!.runReadVerified, true);
  const accountStatus = withAccount['warm-status'];
  assert(accountStatus && 'summary' in accountStatus);
  assert.equal(accountStatus.summary.count, 100);
  assert.equal(withAccount['warm-status']!.acceptanceEligible, true);
  assert.deepEqual(withAccount['warm-status']!.missing, []);
  assert.equal(freezePythonSqliteProfile(pinned, platform, observedAccount).operations['warm-status']!.acceptanceEligible,
    true);
  for (const files of [undefined, {...observedAccount.files,
    'warm-status': {...observedAccount.files['warm-status'], receiptSha256: hash('f')}}]) {
    const unbound = freezePythonSqliteProfile(pinned, platform, {...observedAccount, files});
    assert.equal(unbound.operations['warm-status']!.acceptanceEligible, false);
    assert(unbound.missing.includes('warm-status: original SQLite observation and control receipt bytes'));
  }
  for (const missingControl of ['ownedStatusPolicyText', 'ownedStatusCancellation'] as const) {
    const incomplete = {...observedAccount};
    delete incomplete[missingControl];
    assert.equal(assessPythonSqliteControls(pinned, platform, incomplete)['warm-status']!.acceptanceEligible, false);
  }
  for (const change of ([
    value => {delete value.hostCurrent!.runRead;},
    value => {value.hostCurrent!.runRead!.transactionScope = 'outside';},
    value => {value.hostCurrent!.runRead!.operation = 'publish';},
    value => {value.hostCurrent!.runRead!.principalId = 'foreign';},
    value => {delete value.samples[99].runRead;},
    value => {value.samples[42].runRead = 'foreign';},
  ] satisfies ((value: ReleaseChild) => void)[])) {
    const changed = structuredClone(accountChild);
    change(changed);
    assert.throws(() => assessPythonSqliteControls(pinned, platform, {...observedAccount,
      ownedStatusReplayText: measureWithAccount(accountBound, changed)}), /status run\/read Account or transaction/u);
  }
  const foreignAccount = structuredClone(accountBound);
  const foreignChild = structuredClone(accountChild);
  foreignAccount.currentScope!.accountConfigurationCid = foreignChild.currentScope!.accountConfigurationCid = 'sha256:' + hash('f');
  assert.throws(() => assessPythonSqliteControls(pinned, platform, {...observedAccount,
    ownedStatusReplayText: measureWithAccount(foreignAccount, foreignChild)}), /status run\/read Account or transaction/u);
  for (const [mutate, failure] of ([
    [value => {value.packageVersion = '0.0.1';}, /Foreign installed Python Run status policy control/u],
    [value => {value.policies.deny.status.outcome.chain[0].code = -31;}, /explicit read refusal/u],
    [value => {value.policies.deny.status.firstClose = false;}, /first close/u],
    [value => {value.policies.deny.status.pid = 302; value.policies.deny.status.wait.pid = 302;}, /first close/u],
    [value => {value.policies.deny.status.accountSha256 = value.policies.allow.accountSha256;}, /Foreign Account/u],
    [value => {value.policies.deny.status.ref.authorityScopeCid = value.policies.allow.status.ref.authorityScopeCid;}, /original Store/u],
    [value => {value.policies.deny.status.writes = 1;}, /original Store/u],
    [value => {value.policies.deny.status.afterDurableSha256 = hash('f');}, /original Store/u],
  ] satisfies [ mutate: (value: typeof policyReceipt) => void, failure: RegExp ][])) {
    const changed = structuredClone(policyReceipt);
    mutate(changed);
    assert.throws(() => assessPythonSqliteControls(pinned, platform,
      {...withPolicy, ownedStatusPolicyText: JSON.stringify(changed)}), failure);
  }
  for (const change of ([
    value => {value.first_close = false;},
    value => {value.pid = 701;},
    value => {value.reported_physical_stop = 'unknown';},
  ] satisfies ((value: {first_close: boolean; pid: number; reported_physical_stop: string}) => void)[])) {
    const file = pythonCancellationPhaseFiles[1];
    const row: {first_close: boolean; pid: number; reported_physical_stop: string} =
      JSON.parse(phases[file].toString('utf8'));
    change(row);
    writeFileSync(join(packages, file), encode(row));
    await assert.rejects(readPythonSqliteControls(directory), /foreign original Python cancellation phase/u);
  }
  const file = pythonCancellationPhaseFiles[1];
  writeFileSync(join(packages, file), Buffer.concat([phases[file], Buffer.from(' ')]));
  await assert.rejects(readPythonSqliteControls(directory), /Foreign original Python cancellation phase digests/u);
});

test('fresh SQLite owner replay binds the existing corpus SQL, Parameters and closed Run positions', async t => {
  type Work = Record<string, number>;
  type Case = {text: string; options: object; expected: Record<string, unknown>[]; sqlite: {text: string; bindings: unknown[]}};
  const casebook: {queries: Record<string, Case>; resultName: string; seed: {expected: object[]};
    sqliteDurableWork: {issuance: Work[]; publication: {terminal: Work}; delivery: Work[]}} =
    JSON.parse(readFileSync(new URL('./fixtures/python-ordinary-operation-cases.json', import.meta.url), 'utf8'));
  const operation = 'warm-parameters', selected = casebook.queries[operation];
  const replayKey = `${operation}PhysicalReplay` as const;
  type Comparisons = ReturnType<typeof assessPythonSqliteControls>;
  type FreshReplay = Extract<NonNullable<Comparisons[typeof replayKey]>, {matchedFreshControl?: object}>;
  const physical = (comparisons: Comparisons): FreshReplay => {
    const replay = comparisons[replayKey];
    assert(replay && 'positionFacts' in replay);
    return replay as FreshReplay;
  };
  const selectedControl = (comparisons: Comparisons) => {
    const control = comparisons[operation];
    assert(control && 'summary' in control);
    return control;
  };
  const hash = (digit: string) => digit.repeat(64);
  const cid = (digit: string) => 'sha256:' + hash(digit);
  const digest = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const reference = (digit: string) => ({namespaceId: 'local', authorityScopeCid: cid('a'), runDefinitionCid: cid(digit)});
  const sourceSha = '1'.repeat(40), platform = 'darwin-arm64';
  const stage = {sourceSha, python: {interpreter: '/stage/consumer/venv/bin/python', manifestSha256: hash('2'),
    runtime: {moduleSha256: hash('3'), imageSha256: hash('4')}}};
  const {issuance, publication, delivery} = casebook.sqliteDurableWork;
  const writeGroups: Work[] = [{...issuance[0], client_submitted_intent_usage: 1}, issuance[1], {payload_record: 1},
    {publication_contract: 1, public_index: 1}, publication.terminal, {...delivery[0], ...delivery[1]}, delivery[2]];
  const saved = digest(selected.expected);
  const delivered = createHash('sha256').update(selected.expected.map(row => JSON.stringify(row) + '\n').join('')).digest('hex');
  const sequence = {count: 10, sequenceSha256: hash('d'), countsByTemplateSha256: {[hash('e')]: 10}};
  const positions = [hash('5'), hash('6'), hash('7')];
  const original = {kind: 'ordinary-python-public-owner-structure/2', operation,
    source: sourceSha, cohortSha256: stage.python.manifestSha256, platform, interpreter: stage.python.interpreter,
    ...stage.python.runtime, stageSha256: hash('8'), fixtureSha256: digest({operation, text: selected.text,
      resultName: casebook.resultName, options: selected.options, expected: selected.expected}), sqliteQuerySha256: digest(selected.sqlite),
    mode: 'untimed owner observation', acceptanceEligible: false, firstClose: true, replayFirstClose: true,
    closedDatabaseSha256: hash('8'), positionCount: 2, terminalAcknowledgements: 3,
    seed: {run: reference('0'), submissionRowSha256: hash('1'), rowsSha256: digest(casebook.seed.expected)},
    observations: [0, 1].map(iteration => ({iteration, run: reference(String(iteration + 1)),
      submissionRowSha256: hash(String(iteration + 2)), rowsSha256: saved, sealedPayloadSha256: saved,
      replayTapeSha256: hash('8'), writeGroups, originalReadStatementCensus: sequence,
      originalOwnerReadGroups: [{transactionScope: 'read', calls: 10}],
      terminalAck: {attemptCid: cid(String(iteration + 3)), receiptCid: cid(String(iteration + 5)), custodySha256: hash('8')}})),
    replayedPositions: [0, 1].map(iteration => ({iteration, beforeSha256: positions[iteration], afterSha256: positions[iteration + 1],
      durableWritesByGroup: writeGroups.map(group => Object.values(group).reduce((sum, count) => sum + count, 0)),
      reopenedSha256: saved, deliveredSha256: delivered, readStatementCensus: sequence,
      ownedReadTransactions: 1, ownedReadCallsByScope: {read: 10}}))};
  const directory = mkdtempSync(join(tmpdir(), 'actql-rc-fresh-owner-'));
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  mkdirSync(join(directory, operation));
  const text = JSON.stringify(original);
  writeFileSync(join(directory, operation, 'physical-owner-replay.json'), text);
  const controls = await readPythonSqliteControls(directory);
  assert.deepEqual(controls.ownedFreshReplayByOperation, {[operation]: text});
  const compared = assessPythonSqliteControls(stage, platform, controls);
  assert.equal(physical(compared).acceptanceEligible, false);
  assert.equal(compared[operation], undefined);
  assert.equal(freezePythonSqliteProfile(stage, platform, controls).status, 'incomplete');
  for (const mutate of ([
    value => {value.operation = 'warm-join';},
    value => {value.sqliteQuerySha256 = digest({...selected.sqlite, bindings: [8]});},
    value => {value.observations[0].rowsSha256 = value.seed.rowsSha256;},
    value => {value.observations[1].submissionRowSha256 = value.observations[0].submissionRowSha256;},
    value => {value.replayedPositions[1].beforeSha256 = hash('f');},
    value => {value.replayedPositions[1].deliveredSha256 = hash('f');},
  ] satisfies ((value: typeof original) => void)[])) {
    const altered = structuredClone(original);
    mutate(altered);
    assert.throws(() => assessPythonSqliteControls(stage, platform,
      {ownedFreshReplayByOperation: {[operation]: JSON.stringify(altered)}}));
  }

  const {groups: originalGroups, fences: originalFences, member} = originalSqliteHostFiles();
  const groups = originalGroups as typeof originalGroups & {source: {members: Record<string, ReturnType<typeof member>>}};
  const fences = originalFences as typeof originalFences & Record<string, {generation: string; length: number; sha256: string}>;
  const accountEntry = (entry_id: string, resource: string, operation: string[]) => ({connection: {any_of: ['local']}, entry_id,
    exclusions: [], operation: {any_of: operation}, outcome: 'allow', principal: {any_of: ['local-cli']},
    resource: {any_of: [resource]}});
  const account = JSON.stringify({account_id: 'local-cli', entries: [accountEntry('local-result-original-read', 'result', ['read']),
    accountEntry('local-run-control', 'run', ['cancel', 'publish', 'read', 'submit'])], version: 'actql-execution-account-config/0.1'});
  const accountFile = {length: Buffer.byteLength(account), sha256: createHash('sha256').update(account).digest('hex')};
  groups.source.members['account.json'] = groups.state.members['account.json'] = accountFile;
  for (const [name, digit] of [['result-policy.json', 'b'], ['sdk-read.json', 'c']] as const) {
    groups.source.members[name] = member(digit);
    fences[`namespace:21:client_local_settings:file:${name}`] = {...member(digit), generation: '0'};
  }
  groups.source.observations = groups.state.observations = 4;
  type Member = ReturnType<typeof member>;
  type Fence = Member & {generation: string};
  type Conditions = {settings: {journal_mode: string; synchronous: number}; connectionConditions: {
    transactionControl: string; isolationLevel: null; statementCacheEntries: number; checkSameThread: boolean; timeoutSeconds: number}};
  type CurrentFiles = {groups: typeof groups; bodyReadCalls: number; bodyReadBytes: number};
  type FileCheck = {afterCommits: number; transactionScope: string; source: number; state: number};
  type FileEvent = {site: string; action: string; afterCommits: number; owner?: string; offset?: number; readBytes?: number};
  type StoreIdentity = {device: string; inode: string};
  type Publication = {publicationRequestCid: string; publicationAttemptCid: string; publicationPolicyCid: string;
    publicationTargetCid: string; publicIndexEntryCid: string; storeIdentity: StoreIdentity};
  type Ack = (typeof original.observations)[number]['terminalAck'] & {attemptIdSha256?: string;
    authority?: {publicIndexEntryCid: string; authorizationContextCid: string; dataCeilingCid: string}};
  type ReadGroup = {transactionScope: string; calls: number};
  type Census = {count: number; sequenceSha256: string; countsByTemplateSha256: Record<string, number>};
  type BaseReplay = Omit<(typeof original.replayedPositions)[number], 'ownedReadCallsByScope' | 'readStatementCensus'> & {
    ownedReadCallsByScope: Record<string, number>; readStatementCensus: Census};
  type ReducedReplay = BaseReplay & {programSha256: string; removedReadCallsByScope: Record<string, number>};
  type RequestConstruction = {callerRequestId: string; scopeCid: string; checkedProgramDefinitionCid: string;
    requestSha256: string; submissionIntentSha256: string};
  type PriorCommit = {priorCommits: number};
  type ScopeCounts = {source: number; state: number};
  type ReadScopes = Record<string, {batches: number; reads: number}>;
  type Inventory = {boundariesSha256: string; planSha256: string;
    groups?: ReadScopes; groupsByScope?: Record<string, ReadScopes>};
  type Transaction = {count: number; priorCommits: number};
  type StableReadSnapshots = {readMethods: Record<string, number>; removedTransactions: Transaction[];
    retainedTransactions?: Transaction[]; retainedEpochReads: number; writeSelectedProgramSha256: string; inventory?: Inventory};
  type StableWriteReads = {adjacentProgramSha256: string; adjacentRemovedByScope: Record<string, number>;
    writeGroups: (PriorCommit & {count: number; method: string; phase: string})[]};
  type Decision = {runRead: string; namedResult: string; originalResultRead: string};
  type DeliveryAuthority = PriorCommit & {phase: string; fences: {checks: number; afterWrites: number}; currentRows: number;
    currentRowsSha256: string; writeReadback: {rows: number; sharesTerminalRecordWithHead: boolean; evidenceSha256: string};
    accountDecisions?: Decision};
  type PublicationAuthority = PriorCommit & {fences: {checks: number; afterWrites: number}; currentRows: number; taskChunks: number;
    authorityRowsSha256: string; factSha256: string};
  type SinkData = {kind: string; afterCommits: number; afterCarrierClose: boolean; bytes: number; sha256: string};
  type SinkConfirm = {kind: string; afterCommits: number; afterCarrierClose: boolean; attemptIdSha256?: string; rows: number};
  type Sink = {data: SinkData[]; terminal: SinkData; confirmed: SinkConfirm;
    returned: SinkConfirm & {rowsSha256: string; retainedBytes: number}};
  type PostCommitChecks = {afterFiles: ScopeCounts; authorize: number; metadata: number[];
    reservation: number; row: number};
  type SourceObservation = (typeof original.observations)[number];
  type Observation = Omit<SourceObservation, 'originalOwnerReadGroups' | 'terminalAck'> & {
    originalOwnerReadGroups?: ReadGroup[]; packedOriginalOwnerReadGroups?: ReturnType<typeof packReadGroups>;
    terminalAck: Ack; currentFiles?: CurrentFiles; currentFileChecks?: FileCheck[]; epochTransition?: {before: Fence; after: Fence};
    resultAuthority?: typeof authority & {requestScopeCid: string; requestSha256: string; expiresAt: string};
    storedPublication?: Publication; productPrecommit?: (PriorCommit & {phase: string; preparedWrites: number; origin: string})[];
    fileEvents?: FileEvent[]; publicSink?: Sink; reducedReplay?: ReducedReplay; requestConstruction?: RequestConstruction;
    deliveryAuthority?: DeliveryAuthority[]; publicationAuthority?: PublicationAuthority;
    publisherRowsSha256?: string; postPublisher?: PostCommitChecks;
    deliveryRowsSha256?: string[]; postDelivery?: PostCommitChecks[];
    publisherCommit?: (PriorCommit & {preparedWrites: number; fact: {namespaceId: string; runDefinitionCid: string;
      authorityScopeCid: string; requestCid: string; indexCid: string; stage: string; allowed: boolean}})[];
    stableWriteReads?: StableWriteReads; stableReadSnapshots?: StableReadSnapshots;
    currentReadBatches?: PriorCommit & {count: number; planSha256: string};
    sealedReopenRead?: PriorCommit & {readOrdinal: number; method: string; readSha256: string; sealedRecordSha256: string;
      capacitySha256?: string};
    issuanceAuthority?: (PriorCommit & {afterFiles: ScopeCounts; beforeFiles: ScopeCounts; epoch: Fence; fenceSha256: string; phase: string})[];
    runStartAuthority?: (PriorCommit & {afterFiles: ScopeCounts; beforeFiles: ScopeCounts; afterRunSha256: string; beforeRunSha256: string;
      fenceSha256: string; generation: number; phase: string; readsSha256: string})[];
    payloadAuthority?: (PriorCommit & {afterFiles: ScopeCounts; beforeFiles: ScopeCounts; fenceSha256: string | null; phase: string;
      readsSha256: string; writesSha256: string})[];
  };
  type FreshReport = Omit<typeof original, 'observations' | 'replayedPositions'> & {
    observations: Observation[]; replayedPositions: BaseReplay[]; purpose?: string; packageVersion?: string; sqliteVersion?: string;
    account?: string; currentAuthority?: typeof authority; currentFileOwnersSha256?: string; currentFences?: typeof fences;
    connectionConditions?: Conditions; reducedReplayFirstClose?: boolean; matchedFreshControl?: ReturnType<typeof retain>;
  };
  const measured: FreshReport = structuredClone(original);
  const authority = {authorityScopeCid: original.seed.run.authorityScopeCid, accountConfigurationCid: `sha256:${accountFile.sha256}`,
    adoptionCid: cid('1'), readOriginalCid: cid('c'), policyCid: cid('b'), format: 'jsonl', sink: 'sdk-rows',
    principalId: 'local-cli', connection: 'local', purpose: 'python-local-read', maxBytes: 65536, maxUses: 1};
  Object.assign(measured, {kind: 'ordinary-python-public-owner-structure/3', account, currentAuthority: authority,
    currentFileOwnersSha256: hash('8'), currentFences: fences});
  const epochKey = 'submission-epoch-authority';
  let clock = fences[epochKey];
  for (const [index, position] of measured.observations.entries()) {
    position.writeGroups = [{[epochKey]: 1}, ...position.writeGroups];
    measured.replayedPositions[index].durableWritesByGroup.unshift(1);
    const commits = position.writeGroups.length;
    position.currentFiles = {groups: structuredClone(groups), bodyReadCalls: 0, bodyReadBytes: 0};
    position.currentFileChecks = ([[1, 'read'], [commits - 2, 'write'], [commits - 1, 'write'], [commits, 'read']] satisfies [number, string][])
      .map(([afterCommits, transactionScope]) => ({afterCommits, transactionScope, source: 1, state: 1}));
    const successor = {...member(index ? 'f' : 'e'), generation: String(18 + index)};
    position.epochTransition = {before: clock, after: successor};
    clock = successor;
    const expiresAt = '2026-11-28T08:00:00.000Z';
    const originalCid = (subject: string) => `sha256:${digest([subject, index])}`;
    position.resultAuthority = {...authority, requestScopeCid: originalCid('request-scope'),
      requestSha256: digest(['request', index]), expiresAt};
    const publicIndexEntryCid = originalCid('index');
    position.storedPublication = {publicationRequestCid: originalCid('request'), publicationAttemptCid: originalCid('attempt'),
      publicationPolicyCid: authority.accountConfigurationCid, publicationTargetCid: cid('f'), publicIndexEntryCid,
      storeIdentity: {device: '700', inode: '17'}};
    Object.assign(position.terminalAck, {attemptIdSha256: digest(['delivery', index]), authority: {publicIndexEntryCid,
      authorizationContextCid: originalCid('authorization'), dataCeilingCid: 'sha256:' + digest({data_policy_cids: [authority.policyCid],
        domain: 'python_local_read.data_ceiling', expires_at: expiresAt, max_bytes: authority.maxBytes, max_uses: 1,
        read_original_cid: authority.readOriginalCid})}});
  }
  const assess = (report: object) => assessPythonSqliteControls(stage, platform,
    {ownedFreshReplayByOperation: {[operation]: JSON.stringify(report)}});
  const observed = assess(measured);
  assert.equal(observed[operation], undefined);
  assert.equal(physical(observed).acceptanceEligible, false);
  const [first, second] = physical(observed).positionFacts;
  assert.equal(first.currentFileMembersSha256, second.currentFileMembersSha256);
  for (const [mutate, error] of ([
    [value => {value.currentAuthority!.connection = 'foreign';}, /fresh Run Account/u],
    [value => {value.observations[1].epochTransition!.before = fences[epochKey];}, /Submission clock/u],
    [value => {value.observations[1].epochTransition!.after.generation = '20';}, /Submission clock/u],
    [value => {value.observations[0].currentFileChecks![1].transactionScope = 'outside';}, /delivery commits/u],
    [value => {value.observations[0].currentFileChecks![0].afterCommits = 2;}, /delivery commits/u],
    [value => {value.observations[1].storedPublication!.storeIdentity.inode = '18';}, /publication Store changed/u],
    [value => {value.observations[1].terminalAck.authority!.dataCeilingCid = cid('f');}, /delivered Result authority/u],
    [value => {value.observations[1].terminalAck.authority!.publicIndexEntryCid = cid('f');}, /delivered Result authority/u],
  ] satisfies [(value: FreshReport) => void, RegExp][])) {
    const altered = structuredClone(measured);
    mutate(altered);
    assert.throws(() => assess(altered), error);
  }
  const withSink = structuredClone(measured);
  withSink.kind = 'ordinary-python-public-owner-structure/4';
  for (const position of withSink.observations) {
    const completed = position.writeGroups.length;
    const sizes = position.writeGroups.slice(-2).map(group => Object.values(group).reduce((sum, count) => sum + count, 0));
    position.productPrecommit = [
      {phase: 'first', priorCommits: completed - 2, preparedWrites: sizes[0], origin: 'saved'},
      {phase: 'terminal', priorCommits: completed - 1, preparedWrites: sizes[1], origin: 'saved'},
    ];
    position.fileEvents = [
      {owner: 'payload', site: 'read_original', action: 'pread', afterCommits: completed - 2,
        offset: 0, readBytes: Buffer.byteLength(JSON.stringify(selected.expected))},
      {owner: 'payload', site: 'close_original', action: 'close', afterCommits: completed},
    ];
    const bytes = Buffer.byteLength(selected.expected.map(row => JSON.stringify(row) + '\n').join(''));
    const confirmed = {kind: 'current-confirmed', afterCommits: completed, afterCarrierClose: true,
      attemptIdSha256: position.terminalAck.attemptIdSha256, rows: selected.expected.length};
    position.publicSink = {data: [{kind: 'data', afterCommits: completed - 1, afterCarrierClose: false, bytes, sha256: delivered}],
      terminal: {kind: 'marker', afterCommits: completed, afterCarrierClose: false, bytes: 1,
        sha256: createHash('sha256').update(Buffer.from([0x1e])).digest('hex')}, confirmed,
      returned: {...confirmed, kind: 'aggregate-return', rowsSha256: saved, retainedBytes: bytes}};
  }
  assert.equal(physical(assess(withSink)).positionFacts[0].publicSink!.rowsSha256, saved);
  for (const [mutate, error] of ([
    [value => {value.productPrecommit![0].origin = 'live';}, /Result precommit/u],
    [value => {value.productPrecommit![1].priorCommits--;}, /Result precommit/u],
    [value => {value.fileEvents![1].afterCommits--;}, /sealed carrier/u],
    [value => {value.publicSink!.data[0].afterCommits--;}, /data and marker/u],
    [value => {value.publicSink!.confirmed.afterCarrierClose = false;}, /confirm its own current reader/u],
    [value => {value.publicSink!.returned.attemptIdSha256 = hash('9');}, /confirm its own current reader/u],
  ] satisfies [(value: Observation) => void, RegExp][])) {
    const altered = structuredClone(withSink);
    mutate(altered.observations[1]);
    assert.throws(() => assess(altered), error);
  }

  Object.assign(withSink, {packageVersion: '0.0.1', sqliteVersion: '3.50.4', connectionConditions: {
    settings: {journal_mode: 'delete', synchronous: 3}, connectionConditions: {transactionControl: 'explicit-sql',
      isolationLevel: null, statementCacheEntries: 128, checkSameThread: false, timeoutSeconds: 1},
  }});
  const environment = {platform: 'darwin', architecture: 'arm64', python: '3.12.12', pythonExecutableSha256: hash('9')};
  const observedSink = physical(assess(withSink)).positionFacts.map(value => value.publicSink);
  const time = (offset: number) => String(9_100_000_000_000_000n + BigInt(offset));
  const childWait = {pid: 909, code: 0, executable: stage.python.interpreter, clock: 'python.perf_counter_ns',
    startedNs: time(0), endedNs: time(100)};
  type FreshSample = {iteration: number; startedNs: string; endedNs: string; wallNs: number;
    cpuUserUs: number; cpuSystemUs: number; beforeSha256: string; afterSha256: string; durableWritesByGroup: number[];
    programSha256: string; guardedCommits: number[]; custodySha256: string; publicSink?: FreshReplay['positionFacts'][number]['publicSink'];
    accountDecisions?: (PriorCommit & {transactionScope: string; runSubmit?: string; runPublish?: string; runRead?: string;
      namedResult?: string; originalResultRead?: string})[];
    requestConstruction?: RequestConstruction; requestBeforeCommit?: number; deliveryAuthority?: DeliveryAuthority[];
    publicationAuthority?: PublicationAuthority; stableWriteReadsSha256?: string; stableReadSnapshotsSha256?: string;
    retainedEpochReads?: number; boundedInventoryBatches?: number; boundedWriteInventoryBatches?: number;
    issuanceAuthoritySha256?: string; runStartAuthoritySha256?: string; payloadAuthoritySha256?: string;
    retainedReadTransactionsSha256?: string; sealedReopenReadSha256?: string;
    sealedReopenSnapshot?: PriorCommit & {readOrdinal: number; fileOwnersSha256?: string};
    terminalAckRead?: PriorCommit & {transactionBoundaries: number; startedNs: string; endedNs: string}};
  type FreshChild = Partial<Conditions> & Record<string, unknown> & {
    kind: string; purpose: string; acceptanceEligible: boolean; profiled: boolean; firstClose: boolean;
    pid: number; clock: string; seedRun: ReturnType<typeof reference>; specificationSha256: string; snapshotSha256: string;
    closedReplayDatabaseSha256: string; storeIdentity: StoreIdentity; environment: typeof environment; packageVersion?: string;
    samples: FreshSample[];
  };
  const child: FreshChild = {kind: 'ordinary-python-sqlite-fresh-owner-child/1', purpose: 'diagnostic',
    acceptanceEligible: false, profiled: false, firstClose: true, pid: childWait.pid, clock: childWait.clock,
    seedRun: withSink.seed.run, specificationSha256: hash('a'), snapshotSha256: hash('b'), closedReplayDatabaseSha256: hash('c'),
    storeIdentity: withSink.observations[0].storedPublication!.storeIdentity, environment,
    ...Object.fromEntries((['source', 'platform', 'cohortSha256', 'stageSha256', 'operation', 'moduleSha256', 'imageSha256',
      'fixtureSha256', 'sqliteQuerySha256', 'sqliteVersion', 'packageVersion'] as const).map(field => [field, withSink[field]])),
    ...withSink.connectionConditions,
    samples: withSink.replayedPositions.map((replay, index) => ({iteration: index,
      startedNs: time(10 + index * 30), endedNs: time(25 + index * 30), wallNs: 15, cpuUserUs: 0, cpuSystemUs: 0,
      beforeSha256: replay.beforeSha256, afterSha256: replay.afterSha256, durableWritesByGroup: replay.durableWritesByGroup,
      programSha256: withSink.observations[index].replayTapeSha256, guardedCommits: [1, 2, 4, 6, 7],
      custodySha256: withSink.observations[index].terminalAck.custodySha256, publicSink: observedSink[index]}))};
  const retain = (value: object) => {
    const receiptText = JSON.stringify(value);
    return {kind: 'ordinary-python-sqlite-fresh-owner-control/1', collectorPid: 910,
      wait: {...childWait, receiptSha256: createHash('sha256').update(receiptText).digest('hex')},
      restoredDatabaseSha256: withSink.closedDatabaseSha256, receiptText};
  };
  withSink.matchedFreshControl = retain(child);
  const result = assess(withSink);
  assert.equal(physical(result).matchedFreshControl!.summary.count, 2);
  assert.equal(physical(result).matchedFreshControl!.acceptanceEligible, false);
  assert.equal(result[operation], undefined);
  for (const [mutate, error] of ([
    [value => {value.profiled = true;}, /original installation/u],
    [value => {value.storeIdentity.inode = '13';}, /physical Store/u],
    [value => {value.samples[1].beforeSha256 = hash('a');}, /original work or delivery/u],
    [value => {value.samples[0].guardedCommits.pop();}, /original work or delivery/u],
    [value => {value.samples[1].startedNs = time(24); value.samples[1].endedNs = time(39);}, /original child wait/u],
  ] satisfies [(value: FreshChild) => void, RegExp][])) {
    const altered = structuredClone(child);
    mutate(altered);
    assert.throws(() => assess({...withSink, matchedFreshControl: retain(altered)}), error);
  }
  assert.throws(() => assess({...withSink, matchedFreshControl: {...withSink.matchedFreshControl, collectorPid: childWait.pid}}),
    /child wait/u);
  assert.throws(() => assess({...withSink, matchedFreshControl: {...withSink.matchedFreshControl, restoredDatabaseSha256: hash('f')}}),
    /restored Store/u);

  const reduced = structuredClone(withSink);
  reduced.reducedReplayFirstClose = true;
  const reducedChild = structuredClone(child);
  reducedChild.kind = 'ordinary-python-sqlite-fresh-owner-child/2';
  const reducedTape = hash('d');
  for (const [index, replay] of reduced.replayedPositions.entries()) {
    reduced.observations[index].reducedReplay = {...structuredClone(replay), ownedReadCallsByScope: {read: 8},
      programSha256: reducedTape, removedReadCallsByScope: {read: 2},
      readStatementCensus: {count: 8, sequenceSha256: hash('e'), countsByTemplateSha256: {[hash('e')]: 8}}};
    reducedChild.samples[index].programSha256 = reducedTape;
  }
  reduced.matchedFreshControl = {...retain(reducedChild), kind: 'ordinary-python-sqlite-fresh-owner-control/2'};
  const selectedReplay = physical(assess(reduced));
  assert.equal(selectedReplay.matchedFreshControl!.summary.count, 2);
  assert.equal(selectedReplay.acceptanceEligible, false);
  assert.deepEqual(selectedReplay.positionFacts[1].reducedReplay,
    {programSha256: reducedTape, removedCalls: 2, resultBearingStatements: 8});
  for (const [mutate, error] of ([
    [value => {value.reducedReplayFirstClose = false;}, /original first close/u],
    [value => {value.observations[0].reducedReplay!.afterSha256 = hash('9');}, /original transition/u],
    [value => {value.observations[0].reducedReplay!.ownedReadTransactions++;}, /transaction boundaries/u],
    [value => {value.observations[1].reducedReplay!.durableWritesByGroup.pop();}, /original writes/u],
    [value => {value.observations[1].reducedReplay!.removedReadCallsByScope.read = 3;}, /account for every original read/u],
    [value => {value.observations[1].reducedReplay!.removedReadCallsByScope.outside = 1;}, /Foreign read scope/u],
    [value => {value.observations[1].reducedReplay!.programSha256 = value.observations[1].replayTapeSha256;}, /selection differs/u],
  ] satisfies [(value: FreshReport) => void, RegExp][])) {
    const altered = structuredClone(reduced);
    mutate(altered);
    assert.throws(() => assess(altered), error);
  }
  const wrongTape = structuredClone(reducedChild);
  wrongTape.samples[0].programSha256 = withSink.observations[0].replayTapeSha256;
  assert.throws(() => assess({...reduced,
    matchedFreshControl: {...retain(wrongTape), kind: 'ordinary-python-sqlite-fresh-owner-control/2'}}), /original work or delivery/u);
  const authorized = structuredClone(reducedChild);
  authorized.kind = 'ordinary-python-sqlite-fresh-owner-child/3';
  for (const sample of authorized.samples) sample.accountDecisions = [
    {priorCommits: 0, transactionScope: 'outside', runSubmit: 'local-run-control'},
    {priorCommits: 4, transactionScope: 'write', runPublish: 'local-run-control'},
    {priorCommits: 6, transactionScope: 'write', runRead: 'local-run-control',
      namedResult: 'no_match', originalResultRead: 'local-result-original-read'},
  ];
  const decide = (value: FreshChild) => assess({...reduced,
    matchedFreshControl: {...retain(value), kind: 'ordinary-python-sqlite-fresh-owner-control/3'}});
  assert.equal(physical(decide(authorized)).matchedFreshControl!.accountDecisionsVerified, true);
  assert.equal(decide(authorized)[operation], undefined);
  for (const mutate of ([
    value => {delete value[0].runSubmit;},
    value => {value[1].priorCommits = 5;},
    value => {value[1].transactionScope = 'read';},
    value => {value[2].namedResult = 'allow';},
    value => {value[2].originalResultRead = 'local-run-control';},
    value => {value.push(value[2]);},
  ] satisfies ((value: NonNullable<FreshSample["accountDecisions"]>) => void)[])) {
    const altered = structuredClone(authorized);
    mutate(altered.samples[1].accountDecisions!);
    assert.throws(() => decide(altered), /Account decisions differ/u);
  }
  const constructed = structuredClone(authorized);
  constructed.kind = 'ordinary-python-sqlite-fresh-owner-child/4';
  const replay = structuredClone(reduced);
  for (const [index, sample] of constructed.samples.entries()) {
    const observation = replay.observations[index];
    const callerRequestId = cid(String(index + 5));
    const scopeCid = 'sha256:' + digest({authority_scope_cid: observation.run.authorityScopeCid,
      caller_request_id: callerRequestId, version: 'actql-logical-request/0.1'});
    sample.requestConstruction = observation.requestConstruction = {callerRequestId, scopeCid,
      checkedProgramDefinitionCid: cid('7'), requestSha256: hash('8'), submissionIntentSha256: hash('9')};
    sample.requestBeforeCommit = 2;
  }
  const construct = (value: FreshChild, structural = replay) => assess({...structural,
    matchedFreshControl: {...retain(value), kind: 'ordinary-python-sqlite-fresh-owner-control/4'}});
  assert.equal(physical(construct(constructed)).matchedFreshControl!.requestConstructionVerified, true);
  for (const mutate of ([
    value => {delete value.samples[0].requestConstruction;},
    value => {value.samples[0].requestConstruction!.requestSha256 = hash('a');},
    value => {value.samples[1].requestBeforeCommit!++;},
  ] satisfies ((value: FreshChild) => void)[])) {
    const altered = structuredClone(constructed);
    mutate(altered);
    assert.throws(() => construct(altered), /Request differs/u);
  }
  const duplicate = structuredClone(constructed), duplicateOriginal = structuredClone(replay);
  duplicate.samples[1].requestConstruction = duplicateOriginal.observations[1].requestConstruction =
    duplicate.samples[0].requestConstruction;
  assert.throws(() => construct(duplicate, duplicateOriginal), /Request differs/u);

  const release: FreshReport = {...replay, purpose: 'release-population', packageVersion: '0.0.3', positionCount: 100,
    terminalAcknowledgements: 101, observations: [], replayedPositions: []};
  const releaseChild: FreshChild = {...constructed, purpose: 'release-control', packageVersion: '0.0.3', samples: []};
  const releaseStage = {...stage, python: {...stage.python, interpreterIdentity: {
    python: environment.python, pythonExecutableSha256: environment.pythonExecutableSha256}}};
  const packReadGroups = (groups: ReadGroup[]) => {
    const raw = Buffer.from(JSON.stringify(groups));
    return {encoding: 'deflate-raw/base64url', bytes: raw.length, sha256: digest(groups),
      body: deflateRawSync(raw).toString('base64url')};
  };
  let previousEpoch = fences[epochKey];
  for (let iteration = 0; iteration < 100; iteration++) {
    const id = (subject: string) => digest([subject, iteration]);
    const identity = (subject: string) => 'sha256:' + id(subject);
    const observation = structuredClone(replay.observations[0]);
    const beforeSha256 = digest(['state', iteration]), afterSha256 = digest(['state', iteration + 1]);
    const position = {...replay.replayedPositions[0], iteration, beforeSha256, afterSha256};
    const publicIndexEntryCid = identity('index');
    observation.iteration = iteration;
    observation.run.runDefinitionCid = identity('run');
    observation.submissionRowSha256 = id('submission');
    observation.replayTapeSha256 = id('tape');
    const nextEpoch = {...previousEpoch, generation: String(18 + iteration), sha256: id('epoch')};
    observation.epochTransition = {before: previousEpoch, after: nextEpoch};
    previousEpoch = nextEpoch;
    observation.resultAuthority!.requestScopeCid = identity('scope');
    Object.assign(observation.storedPublication!, {publicationRequestCid: identity('publication-request'),
      publicationAttemptCid: identity('publication-attempt'), publicIndexEntryCid});
    Object.assign(observation.terminalAck, {attemptCid: identity('delivery'), receiptCid: identity('receipt'),
      attemptIdSha256: id('attempt-id'), custodySha256: id('custody')});
    observation.terminalAck.authority!.publicIndexEntryCid = publicIndexEntryCid;
    for (const event of [observation.publicSink!.confirmed, observation.publicSink!.returned]) {
      event.attemptIdSha256 = observation.terminalAck.attemptIdSha256;
    }
    Object.assign(observation.reducedReplay!, {iteration, beforeSha256, afterSha256, programSha256: id('reduced')});
    observation.packedOriginalOwnerReadGroups = packReadGroups(observation.originalOwnerReadGroups!);
    delete observation.originalOwnerReadGroups;
    const callerRequestId = identity('caller');
    Object.assign(observation.requestConstruction!, {callerRequestId, requestSha256: id('request'),
      scopeCid: 'sha256:' + digest({authority_scope_cid: observation.run.authorityScopeCid,
        caller_request_id: callerRequestId, version: 'actql-logical-request/0.1'})});
    release.observations.push(observation);
    release.replayedPositions.push(position);
    releaseChild.samples.push({...constructed.samples[0], iteration, beforeSha256, afterSha256,
      programSha256: observation.reducedReplay!.programSha256, custodySha256: observation.terminalAck.custodySha256,
      requestConstruction: observation.requestConstruction, startedNs: time(10 + iteration * 30), endedNs: time(25 + iteration * 30)});
  }
  const releaseEvidence = (structural: FreshReport, receipt: FreshChild) => {
    const envelope = retain(receipt);
    envelope.kind = receipt.kind.replace('-child/', '-control/');
    envelope.wait.endedNs = time(3100);
    return {...structural, matchedFreshControl: envelope};
  };
  const releaseAssessment = (structural: FreshReport, receipt: FreshChild) => assessPythonSqliteControls(releaseStage, platform,
    {ownedFreshReplayByOperation: {[operation]: JSON.stringify(releaseEvidence(structural, receipt))}});
  const releaseProof = releaseAssessment(release, releaseChild);
  assert.equal(physical(releaseProof).matchedFreshControl!.purpose, 'release-control');
  assert.equal(physical(releaseProof).matchedFreshControl!.summary.count, 100);
  assert.equal(physical(releaseProof).positionFacts[99].originalRunsBefore, 100);
  assert.equal(selectedControl(releaseProof).summary.count, 100);
  assert.equal(selectedControl(releaseProof).acceptanceEligible, false);
  assert.deepEqual(selectedControl(releaseProof).missing,
    ['same-transaction indispensable publication and delivery authority correspondence for the fresh Run']);
  const protocol = {adapter: 'python', operation, fixture: selected.text, resultName: casebook.resultName};
  const binding = {cohortSha256: releaseStage.python.manifestSha256, fixtureSha256: release.fixtureSha256,
    environmentSha256: digest(environment), historyProtocolSha256: digest(protocol)};
  const measuredPublic = {sourceSha, executionPath: 'python-sdk', ...binding, environment, protocol,
    latency: [{...binding, operation, mode: 'final', profiled: false, load: 'isolated',
      samples: [{...binding, iteration: 0, pid: 7, hostId: 'original-host', wallNs: 20_000, completed: true,
        verified: true, actualSha256: saved, cpuUserUs: 10, cpuSystemUs: 0, cpuScope: 'actual child'}]}]};
  const publicGate = assessPythonReleaseMeasurements(releaseStage, platform, {[operation]: measuredPublic},
    {ownedFreshReplayByOperation: {[operation]: JSON.stringify(releaseEvidence(release, releaseChild))}}).gates[operation];
  assert.equal(publicGate.warmRunHistory!.status, 'incomplete');
  assert.equal(publicGate.pythonSqliteControl!.summary.count, 100);
  assert.equal(publicGate.pythonSqliteControl!.publicSampleCount, undefined);
  assert.equal(publicGate.pythonSqliteControl!.publicRelativeToPhysicalControl, undefined);
  for (const [mutate, error] of ([
    [(value, receipt) => {value.observations.pop(); value.replayedPositions.pop(); value.positionCount--;
      value.terminalAcknowledgements--; receipt.samples.pop();}, /release SQLite fresh population/u],
    [(value, receipt) => {const tape = receipt.samples[0].programSha256;
      value.observations[99].reducedReplay!.programSha256 = receipt.samples[99].programSha256 = tape;}, /Repeated release SQLite/u],
    [value => {delete value.observations[30].packedOriginalOwnerReadGroups;}, /packed release SQLite fresh read census/u],
    [value => {value.observations[30].packedOriginalOwnerReadGroups!.sha256 = hash('f');}, /changed its expanded bytes/u],
    [value => {value.observations[30].packedOriginalOwnerReadGroups = packReadGroups([{transactionScope: 'read', calls: 9}]);},
      /read transaction evidence differs/u],
    [(value, receipt) => {receipt.purpose = 'diagnostic';}, /Measured fresh SQLite replay differs/u],
  ] satisfies [(value: FreshReport, receipt: FreshChild) => void, RegExp][])) {
    const structural = structuredClone(release), raw = structuredClone(releaseChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), error);
  }
  const releasePath = join(directory, operation, 'physical-owner-replay.json');
  const report = releaseEvidence(release, releaseChild);
  const reportText = JSON.stringify(report) + '\n';
  writeFileSync(releasePath, reportText);
  const gathered = await readPythonSqliteControls(directory);
  const pin = {format: 'physical-owner-fresh', observationSha256: createHash('sha256').update(reportText).digest('hex'),
    receiptSha256: report.matchedFreshControl!.wait.receiptSha256};
  assert.deepEqual(gathered.files[operation], pin);
  const profile = freezePythonSqliteProfile(releaseStage, platform, gathered);
  assert.equal(profile.status, 'incomplete');
  assert.equal(profile.operations[operation]!.observationSha256, pin.observationSha256);
  assert.equal(profile.operations[operation]!.acceptanceEligible, false);
  assert(profile.missing.includes(`${operation}: ${selectedControl(releaseProof).missing[0]}`));
  const deliveryRelease = structuredClone(release), deliveryChild = structuredClone(releaseChild);
  deliveryChild.kind = 'ordinary-python-sqlite-fresh-owner-child/5';
  const permission = {runRead: 'local-run-control', namedResult: 'no_match', originalResultRead: 'local-result-original-read'};
  for (const [index, sample] of deliveryChild.samples.entries()) {
    const start = sample.durableWritesByGroup.length - 2;
    const phases = ['first', 'terminal'].map((phase, ordinal) => ({phase, priorCommits: start + ordinal,
      fences: {checks: 2, afterWrites: 1}, currentRows: 11, currentRowsSha256: digest([index, phase, 'authority']),
      writeReadback: {rows: sample.durableWritesByGroup[start + ordinal] - ordinal,
        sharesTerminalRecordWithHead: ordinal === 1, evidenceSha256: digest([index, phase, 'readback'])}}));
    deliveryRelease.observations[index].deliveryAuthority = phases;
    sample.deliveryAuthority = phases.map(phase => ({...phase, accountDecisions: permission}));
  }
  const withDelivery = releaseAssessment(deliveryRelease, deliveryChild);
  assert.equal(physical(withDelivery).matchedFreshControl!.deliveryAuthorityVerified, true);
  assert.deepEqual(selectedControl(withDelivery).missing,
    ['same-transaction indispensable publication authority correspondence for the fresh Run']);
  for (const mutate of ([
    (_structural, raw) => {delete raw.samples[0].deliveryAuthority![1].accountDecisions;},
    (_structural, raw) => {raw.samples[99].deliveryAuthority![1].currentRowsSha256 = hash('0');},
    (structural, raw) => {
      structural.observations[0].deliveryAuthority![1].writeReadback.rows = 0;
      raw.samples[0].deliveryAuthority![1].writeReadback.rows = 0;
    },
  ] satisfies ((value: FreshReport, receipt: FreshChild) => void)[])) {
    const structural = structuredClone(deliveryRelease), raw = structuredClone(deliveryChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), /delivery authority differs/u);
  }
  const latestReport = releaseEvidence(deliveryRelease, deliveryChild);
  writeFileSync(releasePath, JSON.stringify(latestReport));
  const withDeliveryArchive = await readPythonSqliteControls(directory);
  assert.equal(withDeliveryArchive.files[operation].receiptSha256, latestReport.matchedFreshControl!.wait.receiptSha256);
  assert.equal(freezePythonSqliteProfile(releaseStage, platform, withDeliveryArchive).status, 'incomplete');
  const publisherRelease = structuredClone(deliveryRelease), publisherChild = structuredClone(deliveryChild);
  publisherChild.kind = 'ordinary-python-sqlite-fresh-owner-child/6';
  for (const [index, sample] of publisherChild.samples.entries()) {
    const original = publisherRelease.observations[index];
    const {run: ref, storedPublication: publication} = original;
    assert(publication);
    const fact = {allowed: true, authorityScopeCid: ref.authorityScopeCid, indexCid: publication.publicIndexEntryCid,
      namespaceId: ref.namespaceId, requestCid: publication.publicationRequestCid, runDefinitionCid: ref.runDefinitionCid,
      stage: 'commit'};
    const priorCommits = sample.accountDecisions![1].priorCommits;
    original.publisherCommit = [{priorCommits, preparedWrites: sample.durableWritesByGroup[priorCommits], fact}];
    sample.publicationAuthority = original.publicationAuthority = {priorCommits, fences: {checks: 2, afterWrites: 1},
      currentRows: 7, taskChunks: 1, authorityRowsSha256: digest([index, 'publish']), factSha256: digest(fact)};
  }
  const withPublisher = releaseAssessment(publisherRelease, publisherChild);
  assert.equal(physical(withPublisher).matchedFreshControl!.publicationAuthorityVerified, true);
  assert.deepEqual(selectedControl(withPublisher).missing, ['independently required reads and transaction boundaries for the fresh Run']);
  for (const mutate of ([
    value => {value.observations[0].publisherCommit![0].fact.namespaceId = 'foreign';},
    value => {value.observations[0].publisherCommit![0].preparedWrites--;},
    (value, raw) => {value.observations[0].publicationAuthority!.taskChunks = raw.samples[0].publicationAuthority!.taskChunks = 4;},
    (_value, raw) => {raw.samples[99].publicationAuthority!.authorityRowsSha256 = hash('0');},
  ] satisfies ((value: FreshReport, receipt: FreshChild) => void)[])) {
    const structural = structuredClone(publisherRelease), raw = structuredClone(publisherChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), /publication authority differs/u);
  }
  const publisherReport = releaseEvidence(publisherRelease, publisherChild);
  writeFileSync(releasePath, JSON.stringify(publisherReport));
  const publisherArchive = await readPythonSqliteControls(directory);
  assert.equal(publisherArchive.files[operation].receiptSha256, publisherReport.matchedFreshControl!.wait.receiptSha256);
  assert.equal(freezePythonSqliteProfile(releaseStage, platform, publisherArchive).status, 'incomplete');
  const stableRelease = structuredClone(publisherRelease), stableChild = structuredClone(publisherChild);
  stableChild.kind = 'ordinary-python-sqlite-fresh-owner-child/7';
  for (const [index, sample] of stableChild.samples.entries()) {
    const original = stableRelease.observations[index];
    original.packedOriginalOwnerReadGroups = packReadGroups([
      {transactionScope: 'read', calls: 8}, {transactionScope: 'write', calls: 2}]);
    stableRelease.replayedPositions[index].ownedReadCallsByScope = {read: 8, write: 2};
    original.reducedReplay!.ownedReadCallsByScope = {read: 6, write: 1};
    original.reducedReplay!.removedReadCallsByScope = {read: 2, write: 1};
    original.stableWriteReads = {adjacentProgramSha256: digest(['adjacent', index]), adjacentRemovedByScope: {read: 2},
      writeGroups: [{count: 1, method: 'first_metadata_fence_difference', phase: 'during',
        priorCommits: sample.durableWritesByGroup.length - 2}]};
    sample.stableWriteReadsSha256 = digest(original.stableWriteReads);
  }
  const stableReport = releaseEvidence(stableRelease, stableChild);
  assert.equal(physical(releaseAssessment(stableRelease, stableChild)).matchedFreshControl!.stableWriteReadsVerified, true);
  for (const [mutate, error] of ([
    [(original, _sample) => {original.stableWriteReads!.writeGroups[0].phase = 'after';}, /crossed an original write phase/u],
    [(original, sample) => {const proof = original.stableWriteReads!; proof.writeGroups[0].count++;
      sample.stableWriteReadsSha256 = digest(proof);}, /does not account for all removed reads/u],
    [(_original, sample) => {sample.stableWriteReadsSha256 = hash('0');}, /does not account for all removed reads/u],
  ] satisfies [(value: Observation, receipt: FreshSample) => void, RegExp][])) {
    const structural = structuredClone(stableRelease), raw = structuredClone(stableChild);
    mutate(structural.observations[0], raw.samples[0]);
    assert.throws(() => releaseAssessment(structural, raw), error);
  }
  writeFileSync(releasePath, JSON.stringify(stableReport));
  const stableArchive = await readPythonSqliteControls(directory);
  assert.equal(stableArchive.files[operation].receiptSha256, stableReport.matchedFreshControl!.wait.receiptSha256);
  assert.equal(freezePythonSqliteProfile(releaseStage, platform, stableArchive).status, 'incomplete');
  const snapshotRelease = structuredClone(stableRelease), snapshotChild = structuredClone(stableChild);
  snapshotChild.kind = 'ordinary-python-sqlite-fresh-owner-child/8';
  for (const [index, sample] of snapshotChild.samples.entries()) {
    const original = snapshotRelease.observations[index];
    snapshotRelease.replayedPositions[index].ownedReadTransactions = 2;
    original.reducedReplay!.ownedReadCallsByScope.read = 5;
    original.reducedReplay!.removedReadCallsByScope.read = 3;
    original.stableReadSnapshots = {readMethods: {read_row: 1}, removedTransactions: [{count: 1, priorCommits: 2}],
      retainedEpochReads: 0, writeSelectedProgramSha256: digest(['write selection', index])};
    sample.stableReadSnapshotsSha256 = digest(original.stableReadSnapshots);
    sample.retainedEpochReads = original.stableReadSnapshots!.retainedEpochReads;
  }
  const snapshot = physical(releaseAssessment(snapshotRelease, snapshotChild));
  assert(snapshot.matchedFreshControl!.stableReadSnapshotsVerified);
  assert.equal(snapshot.positionFacts[0].stableReadSnapshots!.removedTransactions, 1);
  for (const [mutate, error] of ([
    [value => {value.replayedPositions[1].ownedReadTransactions = 3;}, /transaction boundaries/u],
    [value => {value.observations[0].stableReadSnapshots!.removedTransactions[0].priorCommits = 99;}, /Foreign fresh SQLite read transaction group/u],
    [value => {value.observations[0].stableReadSnapshots!.retainedEpochReads = 1;}, /Invalid fresh SQLite stable read snapshot/u],
    [(_value, raw) => {raw.samples[0].stableReadSnapshotsSha256 = hash('0');}, /read snapshot selection differs/u],
    [(_value, raw) => {delete raw.samples[0].retainedEpochReads;}, /verify each retained outside epoch read/u],
  ] satisfies [(value: FreshReport, receipt: FreshChild) => void, RegExp][])) {
    const structural = structuredClone(snapshotRelease), raw = structuredClone(snapshotChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), error);
  }
  const snapshotReport = releaseEvidence(snapshotRelease, snapshotChild);
  writeFileSync(releasePath, JSON.stringify(snapshotReport));
  const snapshotArchive = await readPythonSqliteControls(directory);
  assert.equal(snapshotArchive.files[operation].receiptSha256, snapshotReport.matchedFreshControl!.wait.receiptSha256);
  const inventoryRelease = structuredClone(snapshotRelease), inventoryChild = structuredClone(snapshotChild);
  inventoryChild.kind = 'ordinary-python-sqlite-fresh-owner-child/9';
  const inventoryTemplate = '34a22e2a1f74852b92ced2e74ae1b05bbab4c54ef40afbc98896b2caf6275e8f';
  for (const [index, sample] of inventoryChild.samples.entries()) {
    const original = inventoryRelease.observations[index];
    original.stableReadSnapshots!.inventory = {boundariesSha256: digest([4, 12]),
      groups: {client_local_adoption: {batches: 1, reads: 2}, client_local_settings: {batches: 1, reads: 2}},
      planSha256: digest([[0, 2], [2, 2]])};
    original.reducedReplay!.readStatementCensus = {count: 4, sequenceSha256: hash('e'),
      countsByTemplateSha256: {[inventoryTemplate]: 2, [hash('e')]: 2}};
    sample.boundedInventoryBatches = 2;
    sample.stableReadSnapshotsSha256 = digest(Object.fromEntries(Object.entries(original.stableReadSnapshots!).sort()));
  }
  const inventory = physical(releaseAssessment(inventoryRelease, inventoryChild));
  assert.equal(inventory.positionFacts[0].stableReadSnapshots!.inventory!.coalescedStatements, 2);
  for (const [mutate, error] of ([
    [value => {const templates = value.observations[0].reducedReplay!.readStatementCensus.countsByTemplateSha256;
      delete templates[inventoryTemplate]; templates[hash('e')] = 4;}, /executed statement census/u],
    [value => {value.observations[0].stableReadSnapshots!.inventory!.groups!.client_local_adoption.reads++;}, /inventory cursor count/u],
    [(_value, raw) => {delete raw.samples[0].boundedInventoryBatches;}, /verify each selected inventory batch/u],
  ] satisfies [(value: FreshReport, receipt: FreshChild) => void, RegExp][])) {
    const structural = structuredClone(inventoryRelease), raw = structuredClone(inventoryChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), error);
  }
  const inventoryReport = releaseEvidence(inventoryRelease, inventoryChild);
  writeFileSync(releasePath, JSON.stringify(inventoryReport));
  const inventoryArchive = await readPythonSqliteControls(directory);
  assert.equal(inventoryArchive.files[operation].receiptSha256, inventoryReport.matchedFreshControl!.wait.receiptSha256);
  const scopedRelease = structuredClone(inventoryRelease), scopedChild = structuredClone(inventoryChild);
  scopedChild.kind = 'ordinary-python-sqlite-fresh-owner-child/10';
  for (const [index, sample] of scopedChild.samples.entries()) {
    const original = scopedRelease.observations[index], full = scopedRelease.replayedPositions[index];
    original.packedOriginalOwnerReadGroups = packReadGroups([
      {transactionScope: 'read', calls: 8}, {transactionScope: 'write', calls: 3}]);
    full.ownedReadCallsByScope.write = 3;
    original.originalReadStatementCensus = full.readStatementCensus = {count: 11, sequenceSha256: hash('d'),
      countsByTemplateSha256: {[hash('e')]: 11}};
    original.reducedReplay!.ownedReadCallsByScope.write = 2;
    original.reducedReplay!.readStatementCensus.countsByTemplateSha256 = {[inventoryTemplate]: 3, [hash('e')]: 1};
    const {boundariesSha256, groups, planSha256} = original.stableReadSnapshots!.inventory!;
    original.stableReadSnapshots!.inventory = {boundariesSha256,
      groupsByScope: {read: groups!, write: {client_local_settings: {batches: 1, reads: 2}}}, planSha256};
    sample.boundedInventoryBatches = 3;
    sample.boundedWriteInventoryBatches = 1;
    sample.stableReadSnapshotsSha256 = digest(Object.fromEntries(Object.entries(original.stableReadSnapshots!).sort()));
  }
  const scopedInventory = physical(releaseAssessment(scopedRelease, scopedChild));
  assert.equal(scopedInventory.positionFacts[0].stableReadSnapshots!.inventory!.writeBatches, 1);
  for (const [mutate, error] of ([
    [value => {value.observations[0].stableReadSnapshots!.inventory!.groupsByScope!.outside = {};}, /inventory transaction scope/u],
    [value => {value.observations[0].stableReadSnapshots!.inventory!.groupsByScope!.write.client_local_settings.reads = 3;},
      /inventory exceeds its transaction scope/u],
    [(_value, raw) => {raw.samples[0].boundedWriteInventoryBatches = 0;}, /original write scope/u],
  ] satisfies [(value: FreshReport, receipt: FreshChild) => void, RegExp][])) {
    const structural = structuredClone(scopedRelease), raw = structuredClone(scopedChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), error);
  }
  const scopedReport = releaseEvidence(scopedRelease, scopedChild);
  writeFileSync(releasePath, JSON.stringify(scopedReport));
  const scopedArchive = await readPythonSqliteControls(directory);
  assert.equal(scopedArchive.files[operation].receiptSha256, scopedReport.matchedFreshControl!.wait.receiptSha256);
  const issuanceRelease = structuredClone(scopedRelease), issuanceChild = structuredClone(scopedChild);
  issuanceChild.kind = 'ordinary-python-sqlite-fresh-owner-child/11';
  for (const [index, sample] of issuanceChild.samples.entries()) {
    const original = issuanceRelease.observations[index];
    const stages = [['submission', 'client_submitted_intent_custody'], ['run', 'client_run_reference_index']];
    original.issuanceAuthority = stages.map(([phase, role]) => {
      const priorCommits = original.writeGroups.findIndex(group => Object.hasOwn(group, role));
      const post = Number(phase === 'run');
      original.currentFileChecks!.push({afterCommits: priorCommits, transactionScope: 'write', source: 1 + post, state: 1 + post});
      original.currentFiles!.groups.source.observations += 1 + post;
      original.currentFiles!.groups.state.observations += 1 + post;
      const {generation, length, sha256} = original.epochTransition!.after;
      return {afterFiles: {source: post, state: post}, beforeFiles: {source: 1, state: 1}, epoch: {generation, length, sha256},
        fenceSha256: digest([index, phase]), phase, priorCommits};
    });
    original.currentFileChecks!.sort((left, right) => left.afterCommits - right.afterCommits);
    sample.issuanceAuthoritySha256 = digest(original.issuanceAuthority);
  }
  assert(physical(releaseAssessment(issuanceRelease, issuanceChild)).matchedFreshControl!.issuanceAuthorityVerified);
  for (const [mutate, error] of ([
    [value => {value.observations[0].issuanceAuthority![0].priorCommits++;}, /issuance epoch, transaction or Host checks differ/u],
    [value => {value.observations[0].issuanceAuthority![1].epoch.sha256 = hash('f');}, /issuance epoch, transaction or Host checks differ/u],
    [value => {value.observations[0].issuanceAuthority![0].beforeFiles.state = 0;}, /file checks differ across the write boundary/u],
    [(_value, raw) => {raw.samples[0].issuanceAuthoritySha256 = hash('0');}, /did not verify original issuance/u],
  ] satisfies [(value: FreshReport, receipt: FreshChild) => void, RegExp][])) {
    const structural = structuredClone(issuanceRelease), raw = structuredClone(issuanceChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), error);
  }
  const issuanceReport = releaseEvidence(issuanceRelease, issuanceChild);
  writeFileSync(releasePath, JSON.stringify(issuanceReport));
  const issuanceArchive = await readPythonSqliteControls(directory);
  assert.equal(issuanceArchive.files[operation].receiptSha256, issuanceReport.matchedFreshControl!.wait.receiptSha256);
  const startRelease = structuredClone(issuanceRelease), startChild = structuredClone(issuanceChild);
  startChild.kind = 'ordinary-python-sqlite-fresh-owner-child/12';
  for (const [index, sample] of startChild.samples.entries()) {
    const original = startRelease.observations[index], full = startRelease.replayedPositions[index];
    const issued = sample.requestBeforeCommit!, count = 3;
    const shifted = (commit: number) => commit > issued ? commit + count : commit;
    original.writeGroups = [...original.writeGroups.slice(0, issued + 1), {client_runs: 1}, {client_runs: 1},
      {client_runs: 1}, ...original.writeGroups.slice(issued + 1)];
    const writes = original.writeGroups.map(group => Object.values(group).reduce((sum, value) => sum + value, 0));
    full.durableWritesByGroup = original.reducedReplay!.durableWritesByGroup = sample.durableWritesByGroup = writes;
    sample.guardedCommits = sample.guardedCommits.map(shifted);
    sample.accountDecisions = sample.accountDecisions!.map(decision => ({...decision, priorCommits: shifted(decision.priorCommits)}));
    for (const entry of [...original.deliveryAuthority!, ...sample.deliveryAuthority!, ...original.publisherCommit!,
      original.publicationAuthority!, sample.publicationAuthority!, ...original.productPrecommit!,
      ...original.stableWriteReads!.writeGroups]) entry.priorCommits = shifted(entry.priorCommits);
    const sink = original.publicSink!;
    for (const entry of [...original.fileEvents!, ...original.currentFileChecks!, ...sink.data, sink.terminal, sink.confirmed, sink.returned]) {
      entry.afterCommits = shifted(entry.afterCommits);
    }
    original.runStartAuthority = ['bind', 'reserve', 'claim'].map((phase, ordinal) => {
      const priorCommits = issued + ordinal + 1;
      original.currentFileChecks!.push({afterCommits: priorCommits, transactionScope: 'write', source: 1, state: 1});
      return {afterFiles: {source: 0, state: 0}, afterRunSha256: digest(['start', index, ordinal + 1]),
        beforeFiles: {source: 1, state: 1}, beforeRunSha256: digest(['start', index, ordinal]),
        fenceSha256: digest(['fence', index, ordinal]), generation: ordinal + 1, phase, priorCommits,
        readsSha256: digest(['reads', index, ordinal])};
    });
    original.currentFileChecks!.sort((left, right) => left.afterCommits - right.afterCommits);
    original.currentFiles!.groups.source.observations += count;
    original.currentFiles!.groups.state.observations += count;
    sample.stableWriteReadsSha256 = digest(original.stableWriteReads);
    sample.runStartAuthoritySha256 = digest(original.runStartAuthority);
  }
  assert(physical(releaseAssessment(startRelease, startChild)).matchedFreshControl!.runStartAuthorityVerified);
  for (const [mutate, error] of ([
    [value => {value.observations[0].runStartAuthority![1].phase = 'claim';}, /ordered CAS or current rows/u],
    [value => {value.observations[0].runStartAuthority![2].beforeRunSha256 = hash('0');}, /ordered CAS or current rows/u],
    [(_value, raw) => {delete raw.samples[0].runStartAuthoritySha256;}, /did not verify the original Run start/u],
  ] satisfies [(value: FreshReport, receipt: FreshChild) => void, RegExp][])) {
    const structural = structuredClone(startRelease), raw = structuredClone(startChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), error);
  }
  const startReport = releaseEvidence(startRelease, startChild);
  writeFileSync(releasePath, JSON.stringify(startReport));
  const startArchive = await readPythonSqliteControls(directory);
  assert.equal(startArchive.files[operation].receiptSha256, startReport.matchedFreshControl!.wait.receiptSha256);
  const payloadRelease = structuredClone(startRelease), payloadChild = structuredClone(startChild);
  payloadChild.kind = 'ordinary-python-sqlite-fresh-owner-child/13';
  for (const [index, sample] of payloadChild.samples.entries()) {
    const original = payloadRelease.observations[index], full = payloadRelease.replayedPositions[index];
    const start = original.writeGroups.findIndex(group => group.payload_record);
    const payload = {payload_record: 1}, allocation = {publication_payload_allocation: 1};
    const authority = [payload, {physical_capacity_reservation: 1, physical_capacity_namespace_usage: 1,
      physical_capacity_store_usage: 1}, payload, payload, allocation, allocation, payload, payload];
    const shift = authority.length - 1;
    const shifted = (commit: number) => commit > start ? commit + shift : commit;
    original.writeGroups = [...original.writeGroups.slice(0, start), ...authority, ...original.writeGroups.slice(start + 1)];
    const writes = original.writeGroups.map(group => Object.values(group).reduce((sum, value) => sum + value, 0));
    full.durableWritesByGroup = original.reducedReplay!.durableWritesByGroup = sample.durableWritesByGroup = writes;
    sample.guardedCommits = sample.guardedCommits.map(shifted);
    sample.accountDecisions = sample.accountDecisions!.map(decision => ({...decision, priorCommits: shifted(decision.priorCommits)}));
    for (const entry of [...original.deliveryAuthority!, ...sample.deliveryAuthority!, ...original.publisherCommit!,
      original.publicationAuthority!, sample.publicationAuthority!, ...original.productPrecommit!,
      ...original.stableWriteReads!.writeGroups]) entry.priorCommits = shifted(entry.priorCommits);
    const sink = original.publicSink!;
    for (const entry of [...original.fileEvents!, ...original.currentFileChecks!, ...sink.data, sink.terminal, sink.confirmed, sink.returned]) {
      entry.afterCommits = shifted(entry.afterCommits);
    }
    const phases = ['intent', 'capacity', 'reserved', 'writing', 'allocation-intent', 'allocation-owned', 'writer-owned', 'sealed'];
    original.payloadAuthority = phases.map((phase, ordinal) => {
      const priorCommits = start + ordinal;
      original.currentFileChecks!.push({afterCommits: priorCommits, transactionScope: 'write', source: 1, state: 1});
      return {afterFiles: {source: 0, state: 0}, beforeFiles: {source: 1, state: 1},
        fenceSha256: [0, 4, 5].includes(ordinal) ? digest(['payload-fence', index, ordinal]) : null,
        phase, priorCommits, readsSha256: digest(['payload-read', index, ordinal]),
        writesSha256: digest(['payload-write', index, ordinal])};
    });
    original.currentFileChecks!.sort((left, right) => left.afterCommits - right.afterCommits);
    original.currentFiles!.groups.source.observations += phases.length;
    original.currentFiles!.groups.state.observations += phases.length;
    const carrier: [string, string, number][] = [['sync_area_creation', 'fsync', 5], ['sync_creation', 'fsync', 6],
      ['advance_snapshot', 'pread', 7], ['read_reader', 'pread', 8]];
    original.fileEvents!.unshift(...carrier.map(([site, action, ordinal]) => ({site, action, afterCommits: start + ordinal})));
    sample.stableWriteReadsSha256 = digest(original.stableWriteReads);
    sample.payloadAuthoritySha256 = digest(original.payloadAuthority);
  }
  assert(physical(releaseAssessment(payloadRelease, payloadChild)).matchedFreshControl!.payloadAuthorityVerified);
  for (const [mutate, error] of ([
    [value => {value.observations[0].payloadAuthority![1].phase = 'sealed';}, /ordered write, readback or current fence/u],
    [value => {value.observations[0].payloadAuthority![4].fenceSha256 = null;}, /ordered write, readback or current fence/u],
    [value => {value.observations[0].fileEvents![2].afterCommits++;}, /carrier crossed/u],
    [(_value, raw) => {delete raw.samples[0].payloadAuthoritySha256;}, /did not verify original payload authority/u],
  ] satisfies [(value: FreshReport, receipt: FreshChild) => void, RegExp][])) {
    const structural = structuredClone(payloadRelease), raw = structuredClone(payloadChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), error);
  }
  const payloadReport = releaseEvidence(payloadRelease, payloadChild);
  writeFileSync(releasePath, JSON.stringify(payloadReport));
  const payloadArchive = await readPythonSqliteControls(directory);
  assert.equal(payloadArchive.files[operation].receiptSha256, payloadReport.matchedFreshControl!.wait.receiptSha256);
  const boundariesRelease = structuredClone(payloadRelease), boundariesChild = structuredClone(payloadChild);
  boundariesChild.kind = 'ordinary-python-sqlite-fresh-owner-child/14';
  const hashSnapshots = (position: Observation) => digest(Object.fromEntries(Object.entries(position.stableReadSnapshots!).sort()));
  for (const [index, sample] of boundariesChild.samples.entries()) {
    const original = boundariesRelease.observations[index], full = boundariesRelease.replayedPositions[index];
    original.reducedReplay!.ownedReadTransactions = full.ownedReadTransactions;
    original.reducedReplay!.ownedReadCallsByScope.read++;
    original.reducedReplay!.removedReadCallsByScope.read--;
    original.reducedReplay!.readStatementCensus.count++;
    original.reducedReplay!.readStatementCensus.countsByTemplateSha256[hash('e')]++;
    original.stableReadSnapshots!.readMethods = {};
    original.stableReadSnapshots!.removedTransactions = [];
    original.stableReadSnapshots!.retainedTransactions = [{count: 1, priorCommits: 2}, {count: 1, priorCommits: 4}];
    original.stableReadSnapshots!.writeSelectedProgramSha256 = sample.programSha256;
    sample.stableReadSnapshotsSha256 = hashSnapshots(original);
    sample.retainedReadTransactionsSha256 = digest(original.stableReadSnapshots!.retainedTransactions);
  }
  const boundariesProof = physical(releaseAssessment(boundariesRelease, boundariesChild));
  assert(boundariesProof.matchedFreshControl!.separateReadTransactionsVerified);
  assert.equal(boundariesProof.positionFacts[0].stableReadSnapshots!.removedTransactions, 0);
  for (const [mutate, error] of ([
    [value => {value.observations[0].stableReadSnapshots!.retainedTransactions!.reverse();}, /read transaction group/u],
    [value => {value.observations[0].stableReadSnapshots!.retainedTransactions![0].count++;}, /original read transaction population/u],
    [value => {const snapshots = value.observations[0].stableReadSnapshots!;
      snapshots.readMethods = {read_row: 1};
      snapshots.removedTransactions = [{count: 1, priorCommits: 2}];
      snapshots.writeSelectedProgramSha256 = hash('0');}, /cannot remove separate original read transactions/u],
    [(_value, raw) => {delete raw.samples[0].retainedReadTransactionsSha256;}, /preserve the original read transaction boundaries/u],
    [value => {value.observations[0].stableReadSnapshots!.retainedTransactions![0].priorCommits--;}, /snapshot selection differs/u],
  ] satisfies [(value: FreshReport, receipt: FreshChild) => void, RegExp][])) {
    const structural = structuredClone(boundariesRelease), raw = structuredClone(boundariesChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), error);
  }
  const boundariesReport = releaseEvidence(boundariesRelease, boundariesChild);
  writeFileSync(releasePath, JSON.stringify(boundariesReport));
  const boundariesArchive = await readPythonSqliteControls(directory);
  assert.equal(boundariesArchive.files[operation].receiptSha256, boundariesReport.matchedFreshControl!.wait.receiptSha256);
  const sealedRelease = structuredClone(boundariesRelease), sealedChild = structuredClone(boundariesChild);
  sealedChild.kind = 'ordinary-python-sqlite-fresh-owner-child/15';
  const hashSealedRead = (read: NonNullable<FreshReport['observations'][number]['sealedReopenRead']>) =>
    digest({capacitySha256: read.capacitySha256, method: read.method, priorCommits: read.priorCommits,
      readOrdinal: read.readOrdinal, readSha256: read.readSha256, sealedRecordSha256: read.sealedRecordSha256});
  for (const [index, sample] of sealedChild.samples.entries()) {
    const original = sealedRelease.observations[index];
    const priorCommits = original.writeGroups.length - 2;
    original.stableReadSnapshots!.retainedTransactions![1].priorCommits = priorCommits;
    sample.stableReadSnapshotsSha256 = hashSnapshots(original);
    sample.retainedReadTransactionsSha256 = digest(original.stableReadSnapshots!.retainedTransactions);
    original.sealedReopenRead = {priorCommits, readOrdinal: 1, method: 'read_row',
      readSha256: hash('a'), sealedRecordSha256: hash('b')};
    sample.sealedReopenReadSha256 = hashSealedRead(original.sealedReopenRead);
  }
  const sealedProof = releaseAssessment(sealedRelease, sealedChild);
  assert(physical(sealedProof).matchedFreshControl!.sealedReopenReadVerified);
  assert.equal(selectedControl(sealedProof).acceptanceEligible, false);
  for (const mutate of ([
    (value, raw) => {const read = value.observations[0].sealedReopenRead!;
      read.priorCommits--; raw.samples[0].sealedReopenReadSha256 = hashSealedRead(read);},
    (value, raw) => {const read = value.observations[0].sealedReopenRead!;
      read.readOrdinal++; raw.samples[0].sealedReopenReadSha256 = hashSealedRead(read);},
    (value, raw) => {const read = value.observations[0].sealedReopenRead!;
      read.method = 'read_header'; raw.samples[0].sealedReopenReadSha256 = hashSealedRead(read);},
    (value, raw) => {raw.samples[0].sealedReopenReadSha256 = digest(value.observations[0].sealedReopenRead);},
    (_value, raw) => {delete raw.samples[0].sealedReopenReadSha256;},
  ] satisfies ((value: FreshReport, receipt: FreshChild) => void)[])) {
    const structural = structuredClone(sealedRelease), raw = structuredClone(sealedChild);
    mutate(structural, raw);
    assert.throws(() => releaseAssessment(structural, raw), /verify its exact sealed payload/u);
  }
  const sealedReport = releaseEvidence(sealedRelease, sealedChild);
  writeFileSync(releasePath, JSON.stringify(sealedReport));
  const sealedArchive = await readPythonSqliteControls(directory);
  assert.equal(sealedArchive.files[operation].receiptSha256, sealedReport.matchedFreshControl!.wait.receiptSha256);
  const acknowledgementChild = structuredClone(sealedChild);
  acknowledgementChild.kind = 'ordinary-python-sqlite-fresh-owner-child/16';
  for (const [index, sample] of acknowledgementChild.samples.entries()) {
    sample.terminalAckRead = {
      priorCommits: sealedRelease.observations[index].writeGroups.length, transactionBoundaries: 2,
      startedNs: String(BigInt(sample.endedNs) - 1n), endedNs: sample.endedNs,
    };
  }
  const acknowledged = releaseAssessment(sealedRelease, acknowledgementChild);
  assert.deepEqual(physical(acknowledged).matchedFreshControl?.terminalAckReadback, {
    includedInSample: true, additionalReadTransactionsPerPosition: 1, wallNs: Array(100).fill(1),
  });
  assert.equal(selectedControl(acknowledged).acceptanceEligible, false);
  for (const [mutate, error] of ([
    [sample => {delete sample.terminalAckRead;}, /separate read-only transaction/u],
    [sample => {sample.terminalAckRead!.priorCommits--;}, /separate read-only transaction/u],
    [sample => {sample.terminalAckRead!.transactionBoundaries = 4;}, /separate read-only transaction/u],
    [sample => {sample.terminalAckRead!.endedNs = String(BigInt(sample.endedNs) + 1n);}, /escapes its measured position/u],
    [sample => {sample.terminalAckRead!.startedNs = sample.terminalAckRead!.endedNs;}, /escapes its measured position/u],
  ] satisfies [(sample: FreshSample) => void, RegExp][])) {
    const raw = structuredClone(acknowledgementChild);
    mutate(raw.samples[0]);
    assert.throws(() => releaseAssessment(sealedRelease, raw), error);
  }
  const acknowledgementReport = releaseEvidence(sealedRelease, acknowledgementChild);
  writeFileSync(releasePath, JSON.stringify(acknowledgementReport));
  const acknowledgementArchive = await readPythonSqliteControls(directory);
  assert.equal(acknowledgementArchive.files[operation].receiptSha256, acknowledgementReport.matchedFreshControl!.wait.receiptSha256);
  assert.equal(physical(acknowledged).matchedFreshControl?.sealedReopenSnapshotVerified, undefined);
  const sealedReopenSnapshotChild = structuredClone(acknowledgementChild);
  sealedReopenSnapshotChild.kind = 'ordinary-python-sqlite-fresh-owner-child/17';
  for (const [index, sample] of sealedReopenSnapshotChild.samples.entries()) {
    const {priorCommits, readOrdinal} = sealedRelease.observations[index].sealedReopenRead!;
    sample.sealedReopenSnapshot = {priorCommits, readOrdinal};
  }
  const sealedReopenSnapshotProof = releaseAssessment(sealedRelease, sealedReopenSnapshotChild);
  assert.equal(physical(sealedReopenSnapshotProof).matchedFreshControl?.sealedReopenSnapshotVerified, true);
  assert.equal(selectedControl(sealedReopenSnapshotProof).acceptanceEligible, false);
  for (const mutate of [
    (sample: FreshSample) => {delete sample.sealedReopenSnapshot;},
    (sample: FreshSample) => {sample.sealedReopenSnapshot!.readOrdinal++;},
    (sample: FreshSample) => {sample.sealedReopenSnapshot!.priorCommits--;},
  ]) {
    const raw = structuredClone(sealedReopenSnapshotChild);
    mutate(raw.samples[0]);
    assert.throws(() => releaseAssessment(sealedRelease, raw), /in the original read transaction/u);
  }
  const sealedReopenSnapshotReport = releaseEvidence(sealedRelease, sealedReopenSnapshotChild);
  writeFileSync(releasePath, JSON.stringify(sealedReopenSnapshotReport));
  const sealedReopenSnapshotArchive = await readPythonSqliteControls(directory);
  assert.equal(sealedReopenSnapshotArchive.files[operation].receiptSha256, sealedReopenSnapshotReport.matchedFreshControl!.wait.receiptSha256);
  const wrongVersion = {...sealedReopenSnapshotChild, kind: acknowledgementChild.kind};
  assert.throws(() => releaseAssessment(sealedRelease, wrongVersion), /Undeclared fresh SQLite sealed reopen transaction/u);
  assert.equal(physical(sealedReopenSnapshotProof).matchedFreshControl?.sealedReopenCapacityVerified, undefined);
  const reservationRelease = structuredClone(sealedRelease), reservationChild = structuredClone(sealedReopenSnapshotChild);
  reservationChild.kind = 'ordinary-python-sqlite-fresh-owner-child/18';
  const sealedExtent = Buffer.byteLength(JSON.stringify(selected.expected));
  for (const [index, sample] of reservationChild.samples.entries()) {
    const read = reservationRelease.observations[index].sealedReopenRead!;
    read.capacitySha256 = digest(['tuple', [sealedExtent, 1]]);
    sample.sealedReopenReadSha256 = hashSealedRead(read);
  }
  const reservationProof = releaseAssessment(reservationRelease, reservationChild);
  assert.equal(physical(reservationProof).matchedFreshControl?.sealedReopenCapacityVerified, true);
  assert.equal(selectedControl(reservationProof).acceptanceEligible, false);
  for (const capacity of [undefined, digest(null), digest(['tuple', [sealedExtent + 1, 1]]), digest(['tuple', [sealedExtent, 2]])]) {
    const structural = structuredClone(reservationRelease), raw = structuredClone(reservationChild);
    const read = structural.observations[0].sealedReopenRead!;
    if (capacity === undefined) delete read.capacitySha256;
    else read.capacitySha256 = capacity;
    raw.samples[0].sealedReopenReadSha256 = hashSealedRead(read);
    assert.throws(() => releaseAssessment(structural, raw), /verify the original sealed payload reservation/u);
  }
  const reservationReport = releaseEvidence(reservationRelease, reservationChild);
  writeFileSync(releasePath, JSON.stringify(reservationReport));
  const reservationArchive = await readPythonSqliteControls(directory);
  assert.equal(reservationArchive.files[operation].receiptSha256, reservationReport.matchedFreshControl!.wait.receiptSha256);
  assert.equal(physical(reservationProof).matchedFreshControl?.sealedReopenFileCurrentVerified, undefined);
  const fileCurrentChild = structuredClone(reservationChild);
  fileCurrentChild.kind = 'ordinary-python-sqlite-fresh-owner-child/19';
  assert(typeof reservationRelease.currentFileOwnersSha256 === 'string');
  for (const sample of fileCurrentChild.samples) {
    sample.sealedReopenSnapshot!.fileOwnersSha256 = reservationRelease.currentFileOwnersSha256;
  }
  const fileCurrentProof = releaseAssessment(reservationRelease, fileCurrentChild);
  assert.equal(physical(fileCurrentProof).matchedFreshControl?.sealedReopenFileCurrentVerified, true);
  assert.equal(selectedControl(fileCurrentProof).acceptanceEligible, false);
  for (const change of [
    (sample: FreshSample) => {delete sample.sealedReopenSnapshot!.fileOwnersSha256;},
    (sample: FreshSample) => {sample.sealedReopenSnapshot!.fileOwnersSha256 = hash('f');},
    (sample: FreshSample) => {sample.sealedReopenSnapshot!.readOrdinal++;},
  ]) {
    const changed = structuredClone(fileCurrentChild);
    change(changed.samples[0]);
    assert.throws(() => releaseAssessment(reservationRelease, changed), /original Host files in the sealed reopen transaction/u);
  }
  assert.throws(() => releaseAssessment(reservationRelease, {...fileCurrentChild, kind: reservationChild.kind}),
    /exact sealed payload in the original read transaction/u);
  const fileCurrentReport = releaseEvidence(reservationRelease, fileCurrentChild);
  writeFileSync(releasePath, JSON.stringify(fileCurrentReport));
  const fileCurrentArchive = await readPythonSqliteControls(directory);
  assert.equal(fileCurrentArchive.files[operation].receiptSha256, fileCurrentReport.matchedFreshControl!.wait.receiptSha256);
  const batchedRelease = structuredClone(reservationRelease), batchedChild = structuredClone(fileCurrentChild);
  batchedChild.kind = 'ordinary-python-sqlite-fresh-owner-child/20';
  assert(typeof batchedRelease.currentFileOwnersSha256 === 'string');
  for (const [index, sample] of batchedChild.samples.entries()) {
    const observation = batchedRelease.observations[index];
    const priorCommits = observation.writeGroups.findIndex(group => Object.hasOwn(group, 'payload_record'));
    const proof = {count: 1, planSha256: hash('a'), priorCommits};
    const snapshots = observation.stableReadSnapshots!;
    snapshots.retainedTransactions![0].priorCommits = priorCommits;
    sample.stableReadSnapshotsSha256 = hashSnapshots(observation);
    observation.currentReadBatches = proof;
    sample.retainedReadTransactionsSha256 = digest({currentReadBatches: proof,
      fileOwnersSha256: batchedRelease.currentFileOwnersSha256,
      retainedTransactions: snapshots.retainedTransactions!.map(({count, priorCommits}) => ({count, priorCommits}))});
  }
  const batchedProof = releaseAssessment(batchedRelease, batchedChild);
  assert.equal(physical(batchedProof).matchedFreshControl?.currentReadBatchesVerified, true);
  assert.equal(selectedControl(batchedProof).acceptanceEligible, false);
  for (const change of [
    (position: Observation) => {delete position.currentReadBatches;},
    (position: Observation) => {position.currentReadBatches!.count++;},
    (position: Observation) => {position.currentReadBatches!.priorCommits++;},
    (position: Observation) => {position.currentReadBatches!.planSha256 = hash('e');},
  ]) {
    const changed = structuredClone(batchedRelease);
    change(changed.observations[0]);
    assert.throws(() => releaseAssessment(changed, batchedChild), /Host inventories in their original read transactions/u);
  }
  const changedBatchChild = structuredClone(batchedChild);
  changedBatchChild.samples[0].retainedReadTransactionsSha256 = hash('f');
  assert.throws(() => releaseAssessment(batchedRelease, changedBatchChild), /Host inventories in their original read transactions/u);
  const undeclaredBatch = structuredClone(reservationRelease);
  undeclaredBatch.observations[0].currentReadBatches = batchedRelease.observations[0].currentReadBatches!;
  assert.throws(() => releaseAssessment(undeclaredBatch, fileCurrentChild), /Undeclared fresh SQLite Host read batches/u);
  const batchedReport = releaseEvidence(batchedRelease, batchedChild);
  writeFileSync(releasePath, JSON.stringify(batchedReport));
  assert.equal((await readPythonSqliteControls(directory)).files[operation].receiptSha256,
    batchedReport.matchedFreshControl!.wait.receiptSha256);
  const orderedRelease = structuredClone(batchedRelease), orderedChild = structuredClone(batchedChild);
  orderedChild.kind = 'ordinary-python-sqlite-fresh-owner-child/21';
  for (const [index, sample] of orderedChild.samples.entries()) {
    const observation = orderedRelease.observations[index];
    observation.publisherRowsSha256 = observation.publicationAuthority!.authorityRowsSha256;
    observation.postPublisher = {afterFiles: {source: 1, state: 1}, authorize: 81, metadata: [86, 88], reservation: 98, row: 93};
    const bound = digest({originalRowsSha256: observation.publisherRowsSha256, postPublisher: observation.postPublisher});
    observation.publicationAuthority!.authorityRowsSha256 = bound;
    sample.publicationAuthority!.authorityRowsSha256 = bound;
  }
  const orderedProof = releaseAssessment(orderedRelease, orderedChild);
  assert.equal(physical(orderedProof).matchedFreshControl?.publisherAfterAuthorizationVerified, true);
  assert.equal(selectedControl(orderedProof).acceptanceEligible, false);
  for (const change of [
    (position: Observation) => {position.postPublisher!.row = position.postPublisher!.authorize;},
    (position: Observation) => {position.postPublisher!.reservation = position.postPublisher!.row;},
    (position: Observation) => {position.postPublisher!.afterFiles.source = 0;},
    (position: Observation) => {position.postPublisher!.metadata.reverse();},
    (position: Observation) => {position.postPublisher!.metadata = [];},
    (position: Observation) => {position.publisherRowsSha256 = hash('f');},
  ]) {
    const changed = structuredClone(orderedRelease);
    change(changed.observations[0]);
    assert.throws(() => releaseAssessment(changed, orderedChild), /original physical checks after authorization/u);
  }
  const undeclaredPublisher = structuredClone(batchedRelease);
  undeclaredPublisher.observations[0].postPublisher = orderedRelease.observations[0].postPublisher!;
  assert.throws(() => releaseAssessment(undeclaredPublisher, batchedChild), /Undeclared fresh SQLite post-publisher checks/u);
  const orderedReport = releaseEvidence(orderedRelease, orderedChild);
  writeFileSync(releasePath, JSON.stringify(orderedReport));
  assert.equal((await readPythonSqliteControls(directory)).files[operation].receiptSha256,
    orderedReport.matchedFreshControl!.wait.receiptSha256);
  const deliveryOrderedRelease = structuredClone(orderedRelease), deliveryOrderedChild = structuredClone(orderedChild);
  deliveryOrderedChild.kind = 'ordinary-python-sqlite-fresh-owner-child/22';
  for (const [index, sample] of deliveryOrderedChild.samples.entries()) {
    const observation = deliveryOrderedRelease.observations[index];
    observation.deliveryRowsSha256 = observation.deliveryAuthority!.map(entry => entry.currentRowsSha256);
    observation.postDelivery = [201, 301].map(authorize =>
      ({afterFiles: {source: 1, state: 1}, authorize, metadata: [authorize + 1], reservation: authorize + 3, row: authorize + 4}));
    for (const [ordinal, postDelivery] of observation.postDelivery.entries()) {
      const bound = digest({originalRowsSha256: observation.deliveryRowsSha256[ordinal], postDelivery});
      observation.deliveryAuthority![ordinal].currentRowsSha256 = bound;
      sample.deliveryAuthority![ordinal].currentRowsSha256 = bound;
    }
  }
  const deliveryOrderedProof = releaseAssessment(deliveryOrderedRelease, deliveryOrderedChild);
  assert.equal(physical(deliveryOrderedProof).matchedFreshControl?.deliveryAfterValidationVerified, true);
  assert.equal(selectedControl(deliveryOrderedProof).acceptanceEligible, false);
  for (const change of [
    (position: Observation) => {delete position.postDelivery;},
    (position: Observation) => {position.postDelivery!.reverse();},
    (position: Observation) => {position.postDelivery![0].afterFiles.state = 0;},
    (position: Observation) => {position.postDelivery![1].metadata = [];},
    (position: Observation) => {position.postDelivery![0].reservation = position.postDelivery![0].authorize;},
    (position: Observation) => {position.deliveryRowsSha256![1] = hash('f');},
  ]) {
    const changed = structuredClone(deliveryOrderedRelease);
    change(changed.observations[0]);
    assert.throws(() => releaseAssessment(changed, deliveryOrderedChild), /original physical checks after validation/u);
  }
  const switchedDelivery = structuredClone(deliveryOrderedRelease), switchedChild = structuredClone(deliveryOrderedChild);
  const switched = switchedDelivery.observations[0];
  switched.postDelivery!.reverse();
  for (const [ordinal, postDelivery] of switched.postDelivery!.entries()) {
    const bound = digest({originalRowsSha256: switched.deliveryRowsSha256![ordinal], postDelivery});
    switched.deliveryAuthority![ordinal].currentRowsSha256 = bound;
    switchedChild.samples[0].deliveryAuthority![ordinal].currentRowsSha256 = bound;
  }
  assert.throws(() => releaseAssessment(switchedDelivery, switchedChild), /changed the order of its delivery validations/u);
  const undeclaredDelivery = structuredClone(orderedRelease);
  undeclaredDelivery.observations[0].postDelivery = deliveryOrderedRelease.observations[0].postDelivery!;
  assert.throws(() => releaseAssessment(undeclaredDelivery, orderedChild), /Undeclared fresh SQLite post-delivery checks/u);
  const deliveryOrderedReport = releaseEvidence(deliveryOrderedRelease, deliveryOrderedChild);
  writeFileSync(releasePath, JSON.stringify(deliveryOrderedReport));
  assert.equal((await readPythonSqliteControls(directory)).files[operation].receiptSha256,
    deliveryOrderedReport.matchedFreshControl!.wait.receiptSha256);
  writeFileSync(releasePath, JSON.stringify(releaseEvidence(release, {...releaseChild, cohortSha256: hash('f')})));
  await assert.rejects(readPythonSqliteControls(directory), /Foreign or ambiguous original SQLite fresh release control/u);
  writeFileSync(releasePath, reportText);
  writeFileSync(join(directory, operation, 'observation.json'), '{}');
  await assert.rejects(readPythonSqliteControls(directory), /Foreign or ambiguous original SQLite fresh release control/u);
});

test('same-install SQLite Result replay requires ordered durable work and distinct same-original acknowledgements', async t => {
  const hash = (digit: string) => digit.repeat(64);
  const cid = (digit: string) => 'sha256:' + hash(digit);
  const sourceSha = '1'.repeat(40), platform = 'darwin-arm64';
  const stage = {sourceSha, python: {interpreter: '/stage/consumer/venv/bin/python', manifestSha256: hash('2'),
    runtime: {moduleSha256: hash('3'), imageSha256: hash('4')}}};
  const checksum = (raw: string | Buffer) => createHash('sha256').update(raw).digest('hex');
  type TerminalAuthority = {authorizationContextCid: string; dataCeilingCid: string; publicIndexEntryCid: string};
  type Acknowledgement = {attemptCid: string; receiptCid: string; manifestCid: string; artifactCid: string;
    custodySha256: string; recordCid: string; grantCid?: string; egressAdmissionCid: string;
    authority?: TerminalAuthority; attemptIdSha256?: string};
  type Census = {count: number; sequenceSha256: string; countsByTemplateSha256: Record<string, number>};
  type CurrentFiles = {groups: ReturnType<typeof originalSqliteHostFiles>['groups']; bodyReadCalls: number; bodyReadBytes: number};
  type ReadGroups = {transactionScope: string; calls: number; kind?: string; afterCommits?: number}[];
  type ReducedReads = {programSha256: string; beforeSha256: string; afterSha256: string; deliveredSha256: string;
    ownedReadCallsByScope: Record<string, number>; removedReadCallsByScope: Record<string, number>; readStatementCensus: Census};
  type FileBoundary = {boundary: string; transactionScope: string; source: number; state: number};
  type WriteFence = {checks: number; afterWrites: number};
  type WriteReadback = {rows: number; sharesTerminalRecordWithHead: boolean; evidenceSha256: string};
  type Precommit = {phase: string; priorCommits: number; preparedWrites: number; origin?: string};
  const carrier = {physicalBytes: 10, physicalSha256: checksum('[{"id":1}]'),
    sealedRecordSha256: hash('5'), manifestCid: cid('6'), artifactCid: cid('7')};
  const acknowledgement = (attempt: string, receipt: string): Acknowledgement => ({attemptCid: cid(attempt), receiptCid: cid(receipt),
    manifestCid: carrier.manifestCid, artifactCid: carrier.artifactCid, custodySha256: hash('8'),
    recordCid: 'sha256:' + checksum('record:' + attempt), grantCid: 'sha256:' + checksum('grant:' + attempt),
    egressAdmissionCid: 'sha256:' + checksum('egress:' + attempt)});
  const writeRoles = [{client_local_read_evidence: 1, publication_contract: 3, delivery_attempt: 1,
    result_read_grant_usage: 1, delivery_record_head: 1}, {publication_contract: 2, delivery_record_head: 1}];
  const fileReads = [{stream: 'retained-0', action: 'pread', site: 'read_original', afterCommits: 0, readBytes: 10,
    requestedBytes: 10, offset: 0}, {stream: 'retained-0', action: 'close', site: 'close_original', afterCommits: 2},
    {stream: 'allocation', action: 'close', site: 'close', afterCommits: 2}];
  const digests = [hash('9'), hash('a'), hash('b')];
  const data = {kind: 'ordinary-python-owned-result-replay/1', operation: 'warm-result',
    source: sourceSha, cohortSha256: stage.python.manifestSha256, platform, interpreter: stage.python.interpreter,
    ...stage.python.runtime, stageSha256: hash('5'), fixtureSha256: ordinarySeedCaseSha256('warm-result'),
    mode: 'untimed owner observation', acceptanceEligible: false, firstClose: true, replayFirstClose: true,
    closedDatabaseSha256: hash('8'), terminalAcknowledgements: 3, carrier,
    seedAcknowledgement: acknowledgement('1', '2'), sqliteVersion: '3.50.4',
    connectionConditions: {settings: {journal_mode: 'delete', synchronous: 3}, connectionConditions: {
      transactionControl: 'explicit-sql', isolationLevel: null, statementCacheEntries: 64, checkSameThread: false,
      timeoutSeconds: 1}},
    originalRun: {namespaceId: 'local', authorityScopeCid: cid('a'), runDefinitionCid: cid('b')},
    positions: [0, 1].map(iteration => ({iteration, beforeSha256: digests[iteration], afterSha256: digests[iteration + 1],
      writeRoles, durableWritesByGroup: [7, 3], deliveredSha256: checksum('{"id":1}\n'), fileReads,
      terminalAck: acknowledgement(String(3 + iteration), String(5 + iteration)),
      readStatementCensus: {count: 44, sequenceSha256: hash('c'), countsByTemplateSha256: {[hash('d')]: 44}},
      ownedReadTransactions: 5, ownedReadCallsByScope: {outside: 1, read: 30, write: 13}}))};
  const directory = mkdtempSync(join(tmpdir(), 'actql-rc-result-owner-'));
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  mkdirSync(join(directory, 'warm-result'));
  const text = JSON.stringify(data);
  writeFileSync(join(directory, 'warm-result', 'physical-owner-replay.json'), text);
  const controls = await readPythonSqliteControls(directory);
  assert.equal(controls.ownedResultReplayText, text);
  const assessment = assessPythonSqliteControls(stage, platform, controls);
  const comparisonForResult = (comparisons: ReturnType<typeof assessPythonSqliteControls>) => {
    const comparison = comparisons['warm-result'];
    assert(comparison && 'summary' in comparison);
    return comparison;
  };
  assert.deepEqual(assessment['warm-resultPhysicalReplay']!.positionFacts, [0, 1].map(iteration => ({iteration,
    resultBearingStatements: 44, readTransactions: 5, durableWritesByGroup: [7, 3], fileReads: 1})));
  assert.equal(assessment['warm-result'], undefined);
  assert.equal(freezePythonSqliteProfile(stage, platform, controls).status, 'incomplete');
  const {fences, groups, member} = originalSqliteHostFiles();
  type OriginalPosition = (typeof data.positions)[number] & {currentFiles?: CurrentFiles};
  const selected: Omit<typeof data, 'positions'> & {positions: OriginalPosition[];
    currentFences: typeof fences} = {...structuredClone(data), kind: 'ordinary-python-owned-result-replay/2', currentFences: fences};
  for (const position of selected.positions) {
    position.currentFiles = {groups: structuredClone(groups), bodyReadCalls: 0, bodyReadBytes: 0};
  }
  const assessCurrent = (value: object) => assessPythonSqliteControls(stage, platform,
    {ownedResultReplayText: JSON.stringify(value)})['warm-resultPhysicalReplay']!;
  const current = assessCurrent(selected);
  const snapshots = checksum(JSON.stringify({source: groups.source.members, state: groups.state.members}));
  assert.equal(current.acceptanceEligible, false);
  for (const position of current.positionFacts) {
    assert.equal(position.fileReads, 1);
    assert.deepEqual(position.currentHostFiles, {memberSha256: snapshots,
      observations: {source: 2, state: 3}, bodyReadCalls: 0, bodyReadBytes: 0});
  }
  for (const [mutate, error] of ([
    [value => {delete value.positions[1].currentFiles;}, /Missing physical Host files/u],
    [value => {value.positions[1].currentFiles!.groups.state.members['account.json'] = member('e');},
      /Unmatched original physical Host file/u],
    [value => {value.positions[1].currentFiles!.groups.state.members['initialization.json'] = member('e');},
      /Original physical Host file membership or bytes changed/u],
    [value => {value.positions[0].currentFiles!.bodyReadCalls = 1;}, /Unmatched physical Host file body read population/u],
    [value => {value.positions[0].terminalAck = value.seedAcknowledgement;}, /repeated original Result/u],
  ] satisfies [(value: typeof selected) => void, RegExp][])) {
    const altered = structuredClone(selected);
    mutate(altered);
    assert.throws(() => assessCurrent(altered), error);
  }
  const ledger = (index: number) => checksum('state:' + index);
  for (const [purpose, packageVersion, count] of [['diagnostic', '0.0.1', 3], ['release-population', '0.0.3', 100]] as const) {
    const population = {...selected, kind: 'ordinary-python-owned-result-replay/5', purpose, packageVersion,
      reducedReplayFirstClose: true,
      initialStateSha256: ledger(0), finalStateSha256: ledger(count), terminalAcknowledgements: count + 1,
      positions: Array.from({length: count}, (_, index) => {
        const original = structuredClone(selected.positions[0]) as OriginalPosition & {currentFiles: CurrentFiles};
        const terminalAck = acknowledgement('3', '5');
        for (const field of ['attemptCid', 'receiptCid', 'recordCid', 'grantCid', 'egressAdmissionCid'] as const) {
          terminalAck[field] = 'sha256:' + checksum(field + ':' + index);
        }
        return {...original, iteration: index, beforeSha256: ledger(index), afterSha256: ledger(index + 1),
          deliveriesBefore: index + 1, deliveriesAfter: index + 2, replayTapeSha256: checksum('tape:' + index),
          originalReadStatementCensus: original.readStatementCensus,
          originalOwnerReadGroups: (Object.entries(original.ownedReadCallsByScope)
            .map(([transactionScope, calls]) => ({transactionScope, calls})) as ReadGroups),
          reducedReadReplay: {programSha256: checksum('selected-tape:' + index),
            beforeSha256: ledger(index), afterSha256: ledger(index + 1), deliveredSha256: original.deliveredSha256,
            ownedReadCallsByScope: {outside: 1, read: 25, write: 13}, removedReadCallsByScope: {read: 5},
            readStatementCensus: {count: 39, sequenceSha256: hash('e'), countsByTemplateSha256: {[hash('d')]: 39}}},
          terminalAck, terminalReadback: {acknowledgement: {...terminalAck}, readStatementCensus: {
            count: 8, sequenceSha256: hash('f'), countsByTemplateSha256: {[hash('d')]: 8}}}};
      })};
    type PopulationPosition = (typeof population.positions)[number];
    type Population = Omit<typeof population, 'positions'> & {positions: (Omit<PopulationPosition,
      'reducedReadReplay' | 'terminalReadback'> & {reducedReadReplay?: ReducedReads;
        terminalReadback?: PopulationPosition['terminalReadback']})[]};
    const observed = assessCurrent(population);
    assert.equal(observed.positionFacts.length, count);
    assert.equal(observed.positionFacts[0].deliveriesBefore, 1);
    assert.equal(observed.positionFacts.at(-1)!.deliveriesAfter, count + 1);
    assert.equal(observed.positionFacts.at(-1)!.replayTapeSha256, checksum('tape:' + (count - 1)));
    assert.deepEqual(observed.positionFacts.at(-1)!.reducedReadReplay, {
      programSha256: checksum('selected-tape:' + (count - 1)), removedCalls: 5, resultBearingStatements: 39});
    assert(observed.positionFacts.every(position => position.terminalReadStatements === 8));
    assert.equal(observed.releasePopulation, purpose === 'release-population' ? true : undefined);
    assert.equal(observed.acceptanceEligible, false);
    assert.equal(assessPythonSqliteControls(stage, platform,
      {ownedResultReplayText: JSON.stringify(population)})['warm-result'], undefined);
    for (const [mutate, error] of ([
      [value => {value.positions.pop();}, /Incomplete original same-Run/u],
      [value => {value.terminalAcknowledgements--;}, /Incomplete original same-Run/u],
      [value => {value.finalStateSha256 = ledger(0);}, /closed endpoints/u],
      [value => {value.positions[1].beforeSha256 = ledger(0);}, /original durable operation order/u],
      [value => {value.positions[1].deliveriesBefore--;}, /changed delivery history/u],
      [value => {value.positions[1].replayTapeSha256 = value.positions[0].replayTapeSha256;}, /repeated a tape/u],
      [value => {value.positions[1].originalReadStatementCensus = {...value.positions[1].readStatementCensus,
        sequenceSha256: hash('f')};}, /result-bearing statement sequence/u],
      [value => {value.positions[1].originalOwnerReadGroups[0].calls++;}, /read transaction evidence/u],
      [value => {value.positions[1].terminalAck = value.positions[0].terminalAck;}, /repeated original Result/u],
      [value => {value.reducedReplayFirstClose = false;}, /Missing first close/u],
      [value => {delete value.positions[0].reducedReadReplay;}, /differs from the original transition/u],
      [value => {value.positions[0].reducedReadReplay!.deliveredSha256 = hash('f');}, /differs from the original transition/u],
      [value => {value.positions[0].reducedReadReplay!.afterSha256 = ledger(0);}, /differs from the original transition/u],
      [value => {value.positions[0].reducedReadReplay!.removedReadCallsByScope.read++;}, /account for every original read/u],
      [value => {value.positions[0].reducedReadReplay!.ownedReadCallsByScope.extra = 1;}, /Foreign read scope/u],
      [value => {const replay = value.positions[0].reducedReadReplay!;
        delete replay.ownedReadCallsByScope.outside; replay.removedReadCallsByScope.outside = 1;}, /Foreign read scope/u],
      [value => {value.positions[1].reducedReadReplay!.programSha256 = value.positions[0].reducedReadReplay!.programSha256;},
        /Repeated SQLite Result reduced replay tape/u],
      [value => {delete value.positions[0].terminalReadback;}, /Indexed SQLite Result terminal readback/u],
      [value => {value.positions[1].terminalReadback!.acknowledgement = value.positions[0].terminalReadback!.acknowledgement;},
        /Indexed SQLite Result terminal readback/u],
      [value => {value.positions[0].terminalReadback!.readStatementCensus.count = 7;}, /Indexed SQLite Result terminal readback/u],
      [value => {delete value.positions[0].terminalAck.grantCid;}, /Foreign or repeated original Result/u],
    ] satisfies [(value: Population) => void, RegExp][])) {
      const changed = structuredClone(population);
      mutate(changed);
      assert.throws(() => assessCurrent(changed), error);
    }
    const interpreterIdentity = {python: '3.12.12', pythonExecutableSha256: hash('e')};
    const timedStage = {...stage, python: {...stage.python, interpreterIdentity}};
    const assessTimed = (value: object) => assessPythonSqliteControls(timedStage, platform,
      {ownedResultReplayText: JSON.stringify(value)})['warm-resultPhysicalReplay']!;
    const start = 9_100_000_000_000_000n;
    const measured = {kind: 'ordinary-python-sqlite-result-child/1', profiled: false, firstClose: true,
      acceptanceEligible: false, pid: 7654, clock: 'python.perf_counter_ns', packageVersion,
      purpose: purpose === 'release-population' ? 'release-control' : 'diagnostic',
      environment: {platform: 'darwin', architecture: 'arm64', ...interpreterIdentity},
      specificationSha256: hash('a'), snapshotSha256: hash('b'),
      ...Object.fromEntries((['source', 'platform', 'cohortSha256', 'stageSha256', 'moduleSha256', 'imageSha256',
        'fixtureSha256', 'originalRun', 'sqliteVersion'] as const).map(key => [key, population[key]])),
      ...population.connectionConditions,
      samples: population.positions.map((position, iteration) => ({iteration,
        startedNs: String(start + BigInt(iteration * 20) + 1n), endedNs: String(start + BigInt(iteration * 20) + 11n),
        wallNs: 10, cpuUserUs: 1, cpuSystemUs: 0, programSha256: position.reducedReadReplay!.programSha256,
        beforeSha256: position.beforeSha256, afterSha256: position.afterSha256, deliveredSha256: position.deliveredSha256,
        custodySha256: position.terminalAck.custodySha256, durableWritesByGroup: position.durableWritesByGroup}))};
    const timed = (receipt: object, changedWait: {receiptSha256?: string; endedNs?: string} = {}) => {
      const receiptText = JSON.stringify(receipt);
      return {...population, kind: 'ordinary-python-owned-result-replay/6', matchedResultControl: {
        kind: 'ordinary-python-sqlite-result-control/1', receiptText, wait: {
          executable: stage.python.interpreter, pid: measured.pid, code: 0, clock: measured.clock,
          receiptSha256: checksum(receiptText), startedNs: String(start), endedNs: String(start + BigInt(count * 20)),
          ...changedWait}}};
    };
    const timedReport = assessTimed(timed(measured));
    assert.equal(timedReport.matchedResultControl!.summary.count, count);
    assert.equal(timedReport.matchedResultControl!.childWait.pid, measured.pid);
    assert.equal(timedReport.matchedResultControl!.acceptanceEligible, false);
    for (const mutate of ([
      value => {value.firstClose = false;},
      value => {value.profiled = true;},
      value => {value.samples.pop();},
      value => {value.samples[1].programSha256 = value.samples[0].programSha256;},
      value => {value.samples[1].startedNs = value.samples[0].startedNs;},
      value => {value.samples[0].durableWritesByGroup = [8, 3];},
    ] satisfies ((value: typeof measured) => void)[])) {
      const altered = structuredClone(measured);
      mutate(altered);
      assert.throws(() => assessTimed(timed(altered)), /SQLite Result/u);
    }
    assert.throws(() => assessTimed(timed(measured, {receiptSha256: hash('f')})), /SQLite Result child wait/u);
    assert.throws(() => assessTimed(timed(measured, {endedNs: String(start + 5n)})), /original waited position/u);
    const currentBoundaries = [{boundary: 'before-carrier', transactionScope: 'read', source: 1, state: 1},
      {boundary: 'before-first-commit', transactionScope: 'write', source: 1, state: 1},
      {boundary: 'after-carrier-close', transactionScope: 'outside', source: 0, state: 1}];
    type PhysicalPosition = PopulationPosition & {currentFileBoundaries?: FileBoundary[]};
    const physicalCurrent: Omit<ReturnType<typeof timed>, 'positions'> & {positions: PhysicalPosition[]} = {...timed(measured), kind: 'ordinary-python-owned-result-replay/7',
      positions: population.positions.map(position => ({...position, currentFileBoundaries: currentBoundaries}))};
    assert.deepEqual(assessTimed(physicalCurrent).positionFacts[0].currentFileBoundaries, currentBoundaries);
    for (const mutate of ([
      value => {delete value.positions[0].currentFileBoundaries;},
      value => {value.positions[0].currentFileBoundaries![1].boundary = 'after-foreign-commit';},
      value => {value.positions[0].currentFileBoundaries![1].transactionScope = 'foreign';},
      value => {value.positions[0].currentFileBoundaries!.push(value.positions[0].currentFileBoundaries![2]);},
      value => {value.positions[0].currentFileBoundaries!.reverse();},
      value => {value.positions[0].currentFileBoundaries![0].source = 0;},
      value => {value.positions[0].currentFileBoundaries![0].state = 0;
        value.positions[0].currentFileBoundaries![1].state = 2;},
    ] satisfies ((value: typeof physicalCurrent) => void)[])) {
      const altered = structuredClone(physicalCurrent);
      mutate(altered);
      assert.throws(() => assessTimed(altered), /Result Host file boundar/u);
    }
    const fileChecks = ['before-carrier', 'before-first-commit', 'before-terminal-commit', 'after-carrier-close'];
    const withFiles = {...measured, kind: 'ordinary-python-sqlite-result-child/2',
      hostCurrent: {files: {memberSha256: snapshots, ownerSha256: hash('a')}, firstClose: true,
        durableWrites: 0, closedDatabaseSha256: population.closedDatabaseSha256},
      samples: measured.samples.map(sample => ({...sample, hostFileChecks: fileChecks}))};
    type SinkEvent = {kind: string; afterCommits: number; afterCarrierClose: boolean; bytes: number; sha256: string};
    type SinkReturn = {kind: string; afterCommits: number; afterCarrierClose: boolean; attemptIdSha256: string; rows: number};
    type Sink = {data: SinkEvent[]; terminal: SinkEvent; confirmed: SinkReturn;
      returned: SinkReturn & {rowsSha256: string; retainedBytes: number}};
    type TimedPosition = PhysicalPosition & {publicSink?: Sink; productPrecommit?: Precommit[]; writeFenceChecks?: WriteFence[];
      writeReadback?: WriteReadback[]; writeAuthorityChecks?: number[]};
    type AuthorityRow = {key: string; generation: string; bytes: number; bodySha256: string; exactReadSha256: string; pointReadSha256: string};
    type FileTimedReport = Omit<ReturnType<typeof timed>, 'positions' | 'carrier'> & {
      positions: TimedPosition[]; carrier: typeof carrier & {indexCid?: string; runReceiptCid?: string; bindingCid?: string; materialCid?: string};
      currentFileOwnersSha256: string; resultAuthority?: typeof originalAuthority;
      currentAuthorityRows?: Record<string, AuthorityRow>; account?: string; storedPublication?: {
        publicationRequestCid: string; publicationAttemptCid: string; publicationPolicyCid: string; publicationTargetCid: string;
        publicIndexEntryCid: string; storeIdentity: {device: string; inode: string};
      };
    };
    const fileTiming = (receipt: object): FileTimedReport => ({...timed(receipt), kind: 'ordinary-python-owned-result-replay/8',
      currentFileOwnersSha256: hash('a'), positions: population.positions.map(position => {
        const currentFiles = structuredClone(position.currentFiles!);
        currentFiles.groups.source.observations = currentFiles.groups.state.observations = fileChecks.length;
        return {...position, currentFiles, currentFileBoundaries: fileChecks.map((boundary, index) => ({
          boundary, transactionScope: index === 1 || index === 2 ? 'write' : 'read', source: 1, state: 1}))};
      })});
    assert.deepEqual(assessTimed(fileTiming(withFiles)).matchedResultControl!.hostCurrent!.checkpoints, fileChecks);
    for (const change of ([
      value => {value.hostCurrent!.files.ownerSha256 = hash('b');},
      value => {value.hostCurrent!.files.memberSha256 = hash('b');},
      value => {value.hostCurrent!.closedDatabaseSha256 = hash('b');},
      value => {value.hostCurrent!.firstClose = false;},
      value => {value.hostCurrent!.durableWrites = 1;},
      value => {value.samples[0].hostFileChecks = fileChecks.slice(1);},
      value => {value.samples[1].hostFileChecks = [...fileChecks].reverse();},
    ] satisfies ((value: typeof withFiles) => void)[])) {
      const changed = structuredClone(withFiles);
      change(changed);
      assert.throws(() => assessTimed(fileTiming(changed)), /Measured SQLite Result Host file/u);
    }
    const unfencedCommit = fileTiming(withFiles);
    unfencedCommit.positions[0].currentFileBoundaries![2].transactionScope = 'outside';
    assert.throws(() => assessTimed(unfencedCommit), /original read, commits or close/u);
    const authorityMembers = {'sdk-read.json': member('6'), 'result-policy.json': member('7')};
    const authorityFences: typeof fences & Record<string, (typeof fences)[keyof typeof fences]> = {...fences, ...Object.fromEntries(Object.entries(authorityMembers).map(([name, file]) =>
      ['namespace:21:client_local_settings:file:' + name, {...file, generation: '0'}]))};
    const authorityFiles = checksum(JSON.stringify({source: {...groups.source.members, ...authorityMembers},
      state: groups.state.members}));
    const originalAuthority = {authorityScopeCid: population.originalRun.authorityScopeCid,
      accountConfigurationCid: 'sha256:' + groups.source.members['account.json'].sha256,
      adoptionCid: 'sha256:' + fences['namespace:21:client_local_adoption:adoption'].sha256,
      readOriginalCid: 'sha256:' + authorityFences['namespace:21:client_local_settings:file:sdk-read.json'].sha256,
      policyCid: 'sha256:' + authorityFences['namespace:21:client_local_settings:file:result-policy.json'].sha256,
      requestScopeCid: cid('d'), requestSha256: hash('2'), format: 'jsonl', sink: 'sdk-rows',
      principalId: 'local-cli', connection: 'local', purpose: 'python-local-read', maxBytes: 65536, maxUses: 1,
      expiresAt: '2030-01-01T01:00:00.000Z'};
    const indexCid = cid('e');
    const ceiling = 'sha256:' + checksum(JSON.stringify({data_policy_cids: [originalAuthority.policyCid],
      domain: 'python_local_read.data_ceiling', expires_at: originalAuthority.expiresAt,
      max_bytes: originalAuthority.maxBytes, max_uses: 1, read_original_cid: originalAuthority.readOriginalCid}));
    const terminalAuthority = (index: number) => ({authorizationContextCid: 'sha256:' + checksum('context:' + index),
      dataCeilingCid: ceiling, publicIndexEntryCid: indexCid});
    const authorityReport = (receipt: object, parent = originalAuthority) => {
      const result = fileTiming(receipt);
      result.kind = 'ordinary-python-owned-result-replay/9';
      result.resultAuthority = parent;
      result.currentFences = authorityFences;
      result.carrier = {...result.carrier, indexCid};
      result.seedAcknowledgement = {...result.seedAcknowledgement, authority: terminalAuthority(-1)};
      result.positions = result.positions.map((position, index) => {
        const terminalAck = {...position.terminalAck, authority: terminalAuthority(index)};
        Object.assign(position.currentFiles!.groups.source.members, authorityMembers);
        return {...position, terminalAck, terminalReadback: {...position.terminalReadback, acknowledgement: terminalAck}};
      });
      return result;
    };
    const authorized = {...withFiles, kind: 'ordinary-python-sqlite-result-child/3', resultAuthority: originalAuthority,
      hostCurrent: {...withFiles.hostCurrent, files: {...withFiles.hostCurrent!.files, memberSha256: authorityFiles}},
      samples: withFiles.samples.map((sample, index) => ({...sample, terminalAuthority: terminalAuthority(index)}))};
    assert.deepEqual(assessTimed(authorityReport(authorized)).matchedResultControl!.resultAuthority, originalAuthority);
    const foreignCurrent = {...originalAuthority, accountConfigurationCid: cid('5')};
    assert.throws(() => assessTimed(authorityReport({...authorized, resultAuthority: foreignCurrent}, foreignCurrent)),
      /Result Account or policy authority/u);
    const foreignPolicy = {...originalAuthority, policyCid: cid('5')};
    assert.throws(() => assessTimed(authorityReport({...authorized, resultAuthority: foreignPolicy}, foreignPolicy)),
      /Result Account or policy authority/u);
    const wrongCeiling = authorityReport(authorized);
    wrongCeiling.positions[0].terminalAck.authority!.dataCeilingCid = cid('5');
    assert.throws(() => assessTimed(wrongCeiling), /Result terminal authority/u);
    const reusedContext = authorityReport(authorized);
    reusedContext.positions[0].terminalAck.authority!.authorizationContextCid = reusedContext.seedAcknowledgement.authority!.authorizationContextCid;
    assert.throws(() => assessTimed(reusedContext), /repeated original Result terminal authority/u);
    const wrongChild = structuredClone(authorized);
    wrongChild.samples[0].terminalAuthority.publicIndexEntryCid = cid('5');
    assert.throws(() => assessTimed(authorityReport(wrongChild)), /changed its original terminal authority/u);
    const decoded = {wireBytes: 9, wireSha256: checksum('{"id":1}\n'), rows: 1,
      rowsSha256: checksum('[{"id":1}]'), retainedBytes: 15};
    const expectedMarker = {kind: 'marker', afterCommits: 2, afterCarrierClose: false,
      bytes: 1, sha256: checksum(Buffer.from([0x1e]))};
    const sinkReport = (receipt: object) => {
      const selected = authorityReport(receipt);
      selected.kind = 'ordinary-python-owned-result-replay/10';
      selected.seedAcknowledgement.attemptIdSha256 = checksum('reader:seed');
      for (const [index, position] of selected.positions.entries()) {
        position.terminalAck.attemptIdSha256 = checksum('reader:' + index);
        const confirmed = {kind: 'current-confirmed', afterCommits: 2, afterCarrierClose: true,
          attemptIdSha256: position.terminalAck.attemptIdSha256, rows: 1};
        position.publicSink = {data: [{kind: 'data', afterCommits: 1, afterCarrierClose: false,
          bytes: decoded.wireBytes, sha256: decoded.wireSha256}], terminal: {...expectedMarker}, confirmed,
          returned: {...confirmed, kind: 'aggregate-return', rowsSha256: decoded.rowsSha256, retainedBytes: decoded.retainedBytes}};
      }
      return selected;
    };
    const withSink = {...authorized, kind: 'ordinary-python-sqlite-result-child/4',
      samples: authorized.samples.map(sample => ({...sample, publicSink: {...decoded}}))};
    assert.deepEqual(assessTimed(sinkReport(withSink)).positionFacts[0].publicSink, decoded);
    for (const mutate of ([
      value => {value.positions[0].publicSink!.data[0].afterCommits = 0;},
      value => {value.positions[0].publicSink!.terminal.afterCommits = 1;},
      value => {value.positions[0].publicSink!.terminal.sha256 = hash('0');},
      value => {value.positions[0].publicSink!.confirmed.afterCarrierClose = false;},
      value => {value.positions[0].publicSink!.returned.attemptIdSha256 = checksum('reader:seed');},
      value => {value.positions[0].publicSink!.returned.rowsSha256 = hash('0');},
    ] satisfies ((value: ReturnType<typeof sinkReport>) => void)[])) {
      const changed = sinkReport(withSink);
      mutate(changed);
      assert.throws(() => assessTimed(changed), /Original Result public sink/u);
    }
    const wrongDecode = structuredClone(withSink);
    wrongDecode.samples[0].publicSink!.retainedBytes++;
    assert.throws(() => assessTimed(sinkReport(wrongDecode)), /Measured SQLite Result sink/u);
    const storeIdentity = {device: '2', inode: '39'};
    const restoredStore = {storeIdentity, snapshotSha256: withSink.snapshotSha256,
      closedReplayDatabaseSha256: hash('f'), restoredDatabaseSha256: population.closedDatabaseSha256};
    const sameStoreChild = {...withSink, kind: 'ordinary-python-sqlite-result-child/5',
      hostCurrent: {...withSink.hostCurrent, closedDatabaseSha256: undefined, sameConnection: true,
        storeIdentity, durableWrites: count * 10, initialDatabaseSha256: restoredStore.snapshotSha256,
        closedReplayDatabaseSha256: restoredStore.closedReplayDatabaseSha256}};
    const sameStoreReport = (receipt: object, restoration = restoredStore) => ({...sinkReport(receipt),
      kind: 'ordinary-python-owned-result-replay/11', sameStoreRestore: restoration});
    const sameStoreControl = assessTimed(sameStoreReport(sameStoreChild)).matchedResultControl;
    assert(sameStoreControl && sameStoreControl.hostCurrent && 'sameConnection' in sameStoreControl.hostCurrent);
    assert.equal(sameStoreControl.hostCurrent.sameConnection, true);
    assert.equal(sameStoreControl.hostCurrent!.durableWrites, count * 10);
    assert.deepEqual(sameStoreControl.hostCurrent!.store, restoredStore);
    assert.equal(sameStoreControl.acceptanceEligible, false);
    for (const mutate of ([
      value => {value.sameConnection = false;},
      value => {value.storeIdentity.inode = '40';},
      value => {value.durableWrites--;},
      value => {value.initialDatabaseSha256 = hash('0');},
      value => {value.closedReplayDatabaseSha256 = hash('0');},
    ] satisfies ((value: typeof sameStoreChild.hostCurrent) => void)[])) {
      const changed = structuredClone(sameStoreChild);
      mutate(changed.hostCurrent!);
      assert.throws(() => assessTimed(sameStoreReport(changed)), /Measured SQLite Result did not retain the same Store/u);
    }
    assert.throws(() => assessTimed(sameStoreReport(sameStoreChild, {...restoredStore, restoredDatabaseSha256: hash('0')})),
      /Measured SQLite Result did not retain the same Store/u);
    const overflowIdentity = {device: '18446744073709551616', inode: '39'};
    assert.throws(() => assessTimed(sameStoreReport({...sameStoreChild,
      hostCurrent: {...sameStoreChild.hostCurrent, storeIdentity: overflowIdentity}},
    {...restoredStore, storeIdentity: overflowIdentity})), /Measured SQLite Result did not retain the same Store/u);
    const precommitReport = () => {
      const result = sameStoreReport(sameStoreChild);
      result.kind = 'ordinary-python-owned-result-replay/12';
      for (const position of result.positions) {
        position.productPrecommit = [
          {phase: 'first', priorCommits: 0, preparedWrites: 7},
          {phase: 'terminal', priorCommits: 1, preparedWrites: 3},
        ];
      }
      return result;
    };
    const withPrecommit = assessTimed(precommitReport());
    assert.deepEqual(withPrecommit.positionFacts[0].productPrecommit, precommitReport().positions[0].productPrecommit!);
    assert.equal(withPrecommit.matchedResultControl!.productPrecommitReplayed, false);
    assert.equal(withPrecommit.matchedResultControl!.acceptanceEligible, false);
    for (const mutate of ([
      value => {delete value.positions[0].productPrecommit;},
      value => {value.positions[0].productPrecommit!.reverse();},
      value => {value.positions[1].productPrecommit![0].priorCommits = 1;},
      value => {value.positions[1].productPrecommit![1].preparedWrites = 2;},
      value => {value.kind = 'ordinary-python-owned-result-replay/11';},
    ] satisfies ((value: ReturnType<typeof precommitReport>) => void)[])) {
      const changed = precommitReport();
      mutate(changed);
      assert.throws(() => assessTimed(changed), /Original Result precommit validations/u);
    }
    const writeFenceChecks = [{checks: 2, afterWrites: 1}, {checks: 2, afterWrites: 1}];
    const writeFenceReport = (childChecks = writeFenceChecks) => {
      const result = structuredClone(precommitReport());
      result.kind = 'ordinary-python-owned-result-replay/13';
      const receipt = JSON.parse(result.matchedResultControl!.receiptText);
      receipt.kind = 'ordinary-python-sqlite-result-child/6';
      for (const sample of receipt.samples) sample.writeFenceChecks = childChecks;
      result.matchedResultControl!.receiptText = JSON.stringify(receipt);
      result.matchedResultControl!.wait.receiptSha256 = checksum(result.matchedResultControl!.receiptText);
      for (const position of result.positions) {
        position.writeFenceChecks = structuredClone(writeFenceChecks);
        const observed = position.originalOwnerReadGroups.find(group => group.transactionScope === 'write')!;
        observed.calls -= 6;
        position.originalOwnerReadGroups.push(...[0, 1].map(afterCommits =>
          ({kind: 'metadata-fence-comparison', transactionScope: 'write', afterCommits, calls: 3})));
      }
      return result;
    };
    const fencedResult = assessTimed(writeFenceReport());
    assert.equal(fencedResult.matchedResultControl!.writeFencesVerified, true);
    assert.equal(fencedResult.matchedResultControl!.acceptanceEligible, false);
    assert.deepEqual(fencedResult.positionFacts[0].writeFenceChecks, writeFenceChecks);
    assert.throws(() => assessTimed(writeFenceReport([{checks: 2, afterWrites: 0}, writeFenceChecks[1]])),
      /Measured SQLite Result write fences/u);
    for (const mutate of ([
      value => {delete value.positions[0].writeFenceChecks;},
      value => {value.positions[0].writeFenceChecks![0].afterWrites = 0;},
      value => {value.positions[0].writeFenceChecks![0].checks = 4;},
      value => {value.positions[1].originalOwnerReadGroups.at(-1)!.afterCommits = 0;},
    ] satisfies ((value: ReturnType<typeof writeFenceReport>) => void)[])) {
      const changed = writeFenceReport();
      mutate(changed);
      assert.throws(() => assessTimed(changed), /Original Result write fences/u);
    }
    const stagedReadbackReport = () => {
      const result = writeFenceReport();
      result.kind = 'ordinary-python-owned-result-replay/14';
      const receipt = JSON.parse(result.matchedResultControl!.receiptText);
      receipt.kind = 'ordinary-python-sqlite-result-child/7';
      for (const [index, position] of result.positions.entries()) {
        position.writeReadback = [7, 2].map((rows, group) => ({rows, sharesTerminalRecordWithHead: group === 1,
          evidenceSha256: checksum(`readback:${index}:${group}`)}));
        receipt.samples[index].writeReadback = position.writeReadback;
      }
      result.matchedResultControl!.receiptText = JSON.stringify(receipt);
      result.matchedResultControl!.wait.receiptSha256 = checksum(result.matchedResultControl!.receiptText);
      return result;
    };
    const staged = assessTimed(stagedReadbackReport());
    assert.equal(staged.matchedResultControl!.writeReadbackVerified, true);
    assert.equal(staged.matchedResultControl!.acceptanceEligible, false);
    assert.deepEqual(staged.positionFacts[0].writeReadback, stagedReadbackReport().positions[0].writeReadback!);
    for (const mutate of ([
      value => {delete value.positions[0].writeReadback;},
      value => {value.positions[0].writeReadback![1].rows = 3;},
      value => {value.positions[0].writeReadback![1].sharesTerminalRecordWithHead = false;},
      value => {value.positions[1].writeReadback![0].evidenceSha256 = value.positions[1].writeReadback![1].evidenceSha256;},
    ] satisfies ((value: ReturnType<typeof stagedReadbackReport>) => void)[])) {
      const changed = stagedReadbackReport();
      mutate(changed);
      assert.throws(() => assessTimed(changed), /Original Result staged rows/u);
    }
    const repeated = stagedReadbackReport();
    repeated.positions[1].writeReadback = repeated.positions[0].writeReadback;
    assert.throws(() => assessTimed(repeated), /Repeated original Result staged row evidence/u);
    const crossed = stagedReadbackReport();
    const crossedReceipt = JSON.parse(crossed.matchedResultControl!.receiptText);
    crossedReceipt.samples[0].writeReadback = crossedReceipt.samples[1].writeReadback;
    crossed.matchedResultControl!.receiptText = JSON.stringify(crossedReceipt);
    crossed.matchedResultControl!.wait.receiptSha256 = checksum(crossed.matchedResultControl!.receiptText);
    assert.throws(() => assessTimed(crossed), /Measured SQLite Result staged rows/u);

    const currentAuthorityReport = () => {
      const result = stagedReadbackReport();
      result.kind = 'ordinary-python-owned-result-replay/15';
      const {carrier, originalRun} = result;
      Object.assign(carrier, {runReceiptCid: cid('4'), bindingCid: cid('5'), materialCid: cid('6')});
      const contract = 'namespace:20:publication_contract:';
      const indexKey = checksum(JSON.stringify({authority_scope_cid: originalRun.authorityScopeCid,
        namespace_id: originalRun.namespaceId, run_definition_cid: originalRun.runDefinitionCid,
        version: 'actql-public-index-key/0.1'}));
      const keys = {run: 'namespace:11:client_runs:' + result.resultAuthority!.requestScopeCid,
        submission: 'namespace:24:client_submitted_intents:fixture-submission',
        indexPointer: 'namespace:12:public_index:' + indexKey, index: contract + carrier.indexCid,
        runReceipt: contract + carrier.runReceiptCid, binding: contract + carrier.bindingCid,
        manifest: contract + carrier.manifestCid, artifact: contract + carrier.artifactCid,
        payload: 'namespace:14:payload_record:' + carrier.materialCid};
      result.currentAuthorityRows = Object.fromEntries(Object.entries(keys).map(([role, key]) => {
        const bytes = 71;
        const bodySha256 = role === 'indexPointer' ? checksum(carrier.indexCid!)
          : role === 'payload' ? carrier.sealedRecordSha256 : checksum(role);
        const bound = [0, ['blob', bytes, bodySha256], 'blob', bytes];
        return [role, {key, generation: '0', bytes, bodySha256,
          exactReadSha256: checksum(JSON.stringify(['tuple', [key, ...bound]])),
          pointReadSha256: checksum(JSON.stringify(['tuple', bound]))}];
      }));
      const receipt = JSON.parse(result.matchedResultControl!.receiptText);
      receipt.kind = 'ordinary-python-sqlite-result-child/8';
      receipt.currentAuthorityRowsSha256 = checksum(JSON.stringify(result.currentAuthorityRows!));
      const addReadCensus = (census: Census, added: number) => ({...census, count: census.count + added,
        countsByTemplateSha256: {...census.countsByTemplateSha256, [checksum('current authority read')]: added}});
      for (const [index, position] of result.positions.entries()) {
        position.writeAuthorityChecks = [9, 9];
        receipt.samples[index].writeAuthorityChecks = [9, 9];
        position.originalOwnerReadGroups.find(group => group.transactionScope === 'write')!.calls += 18;
        position.ownedReadCallsByScope.write += 18;
        position.reducedReadReplay!.ownedReadCallsByScope.write += 18;
        position.readStatementCensus = addReadCensus(position.readStatementCensus, 18);
        position.originalReadStatementCensus = addReadCensus(position.originalReadStatementCensus, 18);
        position.reducedReadReplay!.readStatementCensus = addReadCensus(position.reducedReadReplay!.readStatementCensus, 18);
      }
      result.matchedResultControl!.receiptText = JSON.stringify(receipt);
      result.matchedResultControl!.wait.receiptSha256 = checksum(result.matchedResultControl!.receiptText);
      return result;
    };
    const authorityChecked = assessTimed(currentAuthorityReport());
    assert.equal(authorityChecked.matchedResultControl!.currentAuthorityVerified, true);
    assert.deepEqual(authorityChecked.positionFacts[0].writeAuthorityChecks, [9, 9]);
    assert.equal(authorityChecked.matchedResultControl!.acceptanceEligible, false);
    for (const [mutate, error] of ([
      [value => {delete value.currentAuthorityRows!.index;}, /Foreign original Result current authority row set/u],
      [value => {value.currentAuthorityRows!.run.generation = '1';}, /authority row digest differs/u],
      [value => {value.currentAuthorityRows!.indexPointer.key += '0';}, /Invalid original Result current authority row/u],
      [value => {value.positions[0].writeAuthorityChecks![1] = 8;}, /current authority row checks in write order/u],
      [value => {
        const receipt = JSON.parse(value.matchedResultControl!.receiptText);
        receipt.currentAuthorityRowsSha256 = hash('c');
        value.matchedResultControl!.receiptText = JSON.stringify(receipt);
        value.matchedResultControl!.wait.receiptSha256 = checksum(value.matchedResultControl!.receiptText);
      }, /Measured SQLite Result changed the original current publication authority rows/u],
      [value => {
        const receipt = JSON.parse(value.matchedResultControl!.receiptText);
        receipt.samples[0].writeAuthorityChecks![0] = 8;
        value.matchedResultControl!.receiptText = JSON.stringify(receipt);
        value.matchedResultControl!.wait.receiptSha256 = checksum(value.matchedResultControl!.receiptText);
      }, /Measured SQLite Result current authority row checks differ/u],
    ] satisfies [(value: ReturnType<typeof currentAuthorityReport>) => void, RegExp][])) {
      const changed = currentAuthorityReport();
      mutate(changed);
      assert.throws(() => assessTimed(changed), error);
    }

    const savedAccountReport = () => {
      const result = currentAuthorityReport();
      result.kind = 'ordinary-python-owned-result-replay/16';
      const accountRule = (entry_id: string, resource: string, operations: string[]) => ({
        connection: {any_of: ['local']}, entry_id, exclusions: [], operation: {any_of: operations},
        outcome: 'allow', principal: {any_of: ['local-cli']}, resource: {any_of: [resource]},
      });
      result.account = JSON.stringify({account_id: 'local-cli',
        entries: [accountRule('local-result-original-read', 'result', ['read']),
          accountRule('local-run-control', 'run', ['cancel', 'publish', 'read', 'submit'])],
        version: 'actql-execution-account-config/0.1'});
      const accountSha256 = checksum(result.account!);
      result.resultAuthority = {...result.resultAuthority!, accountConfigurationCid: 'sha256:' + accountSha256};
      result.storedPublication = {publicationRequestCid: 'sha256:' + checksum('fixture publication request'),
        publicationAttemptCid: 'sha256:' + checksum('fixture publication attempt'),
        publicationPolicyCid: result.resultAuthority!.accountConfigurationCid, publicationTargetCid: cid('9'),
        publicIndexEntryCid: result.carrier.indexCid!, storeIdentity: result.sameStoreRestore.storeIdentity};
      for (const [role, id] of [['publicationRequest', result.storedPublication!.publicationRequestCid],
        ['publicationAttempt', result.storedPublication!.publicationAttemptCid]]) {
        const key = 'namespace:20:publication_contract:' + id;
        const bytes = 71;
        const bodySha256 = checksum(role);
        const bound = [0, ['blob', bytes, bodySha256], 'blob', bytes];
        result.currentAuthorityRows![role] = {key, generation: '0', bytes, bodySha256,
          exactReadSha256: checksum(JSON.stringify(['tuple', [key, ...bound]])),
          pointReadSha256: checksum(JSON.stringify(['tuple', bound]))};
      }
      const receipt = JSON.parse(result.matchedResultControl!.receiptText);
      Object.assign(receipt, {kind: 'ordinary-python-sqlite-result-child/9', resultAuthority: result.resultAuthority,
        currentAuthorityRowsSha256: checksum(JSON.stringify(result.currentAuthorityRows!)),
        accountSha256, storedPublication: result.storedPublication});
      const addPublicationReads = (census: Census) => ({...census, count: census.count + 4,
        countsByTemplateSha256: {...census.countsByTemplateSha256, [checksum('publication original read')]: 4}});
      for (const [index, position] of result.positions.entries()) {
        for (const role of ['source', 'state'] as const) {
          position.currentFiles!.groups[role].members['account.json'] = {length: result.account!.length, sha256: accountSha256};
        }
        for (const phase of position.productPrecommit!) phase.origin = 'saved';
        position.writeAuthorityChecks = [11, 11];
        receipt.samples[index].writeAuthorityChecks = [11, 11];
        receipt.samples[index].accountChecks = fileChecks.map(boundary => ({boundary, decisions: {
          runRead: 'local-run-control', namedResult: 'no_match', originalResultRead: 'local-result-original-read'}}));
        position.originalOwnerReadGroups.find(group => group.transactionScope === 'write')!.calls += 4;
        position.ownedReadCallsByScope.write += 4;
        position.reducedReadReplay!.ownedReadCallsByScope.write += 4;
        position.readStatementCensus = addPublicationReads(position.readStatementCensus);
        position.originalReadStatementCensus = addPublicationReads(position.originalReadStatementCensus);
        position.reducedReadReplay!.readStatementCensus = addPublicationReads(position.reducedReadReplay!.readStatementCensus);
      }
      const first = result.positions[0].currentFiles!.groups;
      receipt.hostCurrent!.files.memberSha256 = checksum(JSON.stringify({source: first.source.members, state: first.state.members}));
      result.matchedResultControl!.receiptText = JSON.stringify(receipt);
      result.matchedResultControl!.wait.receiptSha256 = checksum(result.matchedResultControl!.receiptText);
      return result;
    };
    const saved = assessTimed(savedAccountReport());
    assert.equal(saved.matchedResultControl!.savedAccountVerified, true);
    assert.equal(saved.matchedResultControl!.acceptanceEligible, false);
    assert.deepEqual(saved.positionFacts[0].writeAuthorityChecks, [11, 11]);
    for (const [mutate, error] of ([
      [value => {value.account = value.account! + ' ';}, /Account does not authorize/u],
      [value => {value.positions[0].productPrecommit![0].origin = 'live';}, /precommit validations differ/u],
      [value => {value.storedPublication!.publicationPolicyCid = cid('1');}, /Foreign original saved Result publication/u],
      [value => {value.storedPublication!.storeIdentity = {device: '38', inode: '40'};}, /Foreign original saved Result publication/u],
      [value => {delete value.currentAuthorityRows!.publicationAttempt;}, /Foreign original Result current authority row set/u],
      [value => {
        const receipt = JSON.parse(value.matchedResultControl!.receiptText);
        receipt.samples[0].accountChecks[1].decisions.namedResult = 'denied';
        value.matchedResultControl!.receiptText = JSON.stringify(receipt);
        value.matchedResultControl!.wait.receiptSha256 = checksum(value.matchedResultControl!.receiptText);
      }, /Account did not authorize its original byte/u],
    ] satisfies [(value: ReturnType<typeof savedAccountReport>) => void, RegExp][])) {
      const changed = savedAccountReport();
      mutate(changed);
      assert.throws(() => assessTimed(changed), error);
    }

    if (purpose === 'release-population') {
      const selected = join(directory, 'matched-release');
      const evidence = join(selected, 'warm-result', 'physical-owner-replay.json');
      mkdirSync(dirname(evidence), {recursive: true});
      const report = currentAuthorityReport();
      const reportText = JSON.stringify(report) + '\n';
      writeFileSync(evidence, reportText);
      const controls = await readPythonSqliteControls(selected);
      const pin = {format: 'physical-owner-result', observationSha256: checksum(reportText),
        receiptSha256: checksum(report.matchedResultControl!.receiptText)};
      assert.deepEqual(controls.files['warm-result'], pin);
      const comparison = comparisonForResult(assessPythonSqliteControls(timedStage, platform, controls));
      assert.equal(comparison.summary.count, 100);
      assert.equal(comparison.acceptanceEligible, false);
      assert.deepEqual(comparison.replayPopulation, {before: {clockRecords: 1, attemptLocators: 1, terminalHeads: 1},
        after: {clockRecords: 101, attemptLocators: 101, terminalHeads: 101}});
      const profile = freezePythonSqliteProfile(timedStage, platform, controls);
      assert.equal(profile.status, 'incomplete');
      assert.equal(profile.operations['warm-result']!.acceptanceEligible, false);
      assert.equal(profile.operations['warm-result']!.observationSha256, pin.observationSha256);
      const policyMissing = 'warm-result: same-candidate named Result policy correspondence';
      const deliveryMissing = 'warm-result: same-transaction independent effective Account and original committed publication correspondence';
      assert(profile.missing.includes(policyMissing));
      assert(profile.missing.includes(deliveryMissing));
      const canonicalAccounts = {
        allow: 'b115583570cc5c8c66a91bc088db4d48b0f7334f3c1d232aa9f60162b3cb2302',
        deny: 'd8d963094e1695e7904d42dd78bf08dcf2138d591478db81321cd945de6771d4',
      };
      const seedRowsSha = checksum('[{"id":1}]');
      const counts = (value: number) => Object.fromEntries(['client_local_read_evidence', 'delivery_attempt',
        'delivery_record_head', 'result_read_grant_usage'].map(role => [role, value]));
      const phase = (policy: string, label: string, pid: number) => ({pid, phase: label, policy, firstClose: true, wait: {pid, code: 0}});
      const policies = Object.fromEntries((['allow', 'deny'] as const).map((policy, index) => {
        const allowed = policy === 'allow';
        const accountSha256 = canonicalAccounts[policy];
        const pid = 100 + index * 3;
        const ref = {namespaceId: 'local', authorityScopeCid: cid('a'), runDefinitionCid: cid(allowed ? 'b' : 'c')};
        const delivery = allowed ? {rows: 1, rowsSha256: seedRowsSha} :
          {code: 'ClientTransportUnknown', rowsYielded: 0,
            chain: [{type: 'LocalCoreError', operation: 'produce_submission_lookup', code: -32}]};
        const observed = (label: string, iteration: number) => ({...phase(policy, label, pid + iteration + 1), ref, revision: 0,
          status: 'succeeded', sourceOpens: 0, delivery, closedDatabaseSha256: hash('d'), writes: allowed ? 10 : 0,
          beforeDurableSha256: hash('a'), afterDurableSha256: hash(allowed ? 'b' : 'a'),
          beforeCounts: counts(allowed ? iteration : 0), afterCounts: counts(allowed ? iteration + 1 : 0),
          sealed: {name: 'answer', bytes: 10, sha256: seedRowsSha, inode: 1000 + index}});
        return [policy, {accountSha256, coldPeerUnchanged: true, peer: {
          tcp: 0, tls: 0, trust_alerts: 0, ambiguous_handshake_failures: 0, application_connections: 0,
          posts: 0, partial_responses: 0, request_hashes: [], rejected: [],
        }, bootstrap: {...phase(policy, 'bootstrap', pid), accountSha256, zeroInitialRunAndDelivery: true,
          storeSha256: hash('d')}, warm: observed('warm', 0), cold: observed('cold', 1)}];
      }));
      const policyReceipt = {kind: 'ordinary-python-result-policy-control/1', source: timedStage.sourceSha,
        cohortSha256: timedStage.python.manifestSha256, interpreter: timedStage.python.interpreter, platform,
        packageVersion: '0.0.3', formalAcceptance: false, query: 'SELECT 1 AS id', resultName: 'answer', policies,
        fixtureSha256: checksum(readFileSync(new URL('./fixtures/python-portable-model-source-case.json', import.meta.url))),
        workloadSha256: checksum(readFileSync(new URL('./fixtures/python-ordinary-operation-cases.json', import.meta.url)))};
      const policyPath = join(dirname(evidence), 'policy.json');
      const policyText = JSON.stringify(policyReceipt);
      writeFileSync(policyPath, policyText);
      const originalWithPolicy = await readPythonSqliteControls(selected);
      assert.equal(originalWithPolicy.ownedResultPolicyText, policyText);
      assert.deepEqual(originalWithPolicy.files['warm-result'], pin);
      assert.deepEqual(comparisonForResult(assessPythonSqliteControls(timedStage, platform, originalWithPolicy)).policy,
        {receiptSha256: checksum(policyText), processCount: 6, formalAcceptance: false});
      const profileWithPolicy = freezePythonSqliteProfile(timedStage, platform, originalWithPolicy);
      assert.equal(profileWithPolicy.status, 'incomplete');
      assert.equal(profileWithPolicy.operations['warm-result']!.acceptanceEligible, false);
      assert.notEqual(profileWithPolicy.controlsSha256, profile.controlsSha256);
      assert(!profileWithPolicy.missing.includes(policyMissing));
      assert(profileWithPolicy.missing.includes(deliveryMissing));

      const savedReport = savedAccountReport();
      const savedText = JSON.stringify(savedReport) + '\n';
      writeFileSync(evidence, savedText);
      const savedControls = await readPythonSqliteControls(selected);
      const savedPin = {format: 'physical-owner-result', observationSha256: checksum(savedText),
        receiptSha256: checksum(savedReport.matchedResultControl!.receiptText)};
      assert.deepEqual(savedControls.files['warm-result'], savedPin);
      const savedComparison = comparisonForResult(assessPythonSqliteControls(timedStage, platform, savedControls));
      assert.equal(savedComparison.summary.count, 100);
      assert.equal(savedComparison.acceptanceEligible, true);
      assert.deepEqual(savedComparison.missing, []);
      const savedProfile = freezePythonSqliteProfile(timedStage, platform, savedControls);
      assert.equal(savedProfile.status, 'incomplete');
      assert.equal(savedProfile.operations['warm-result']!.acceptanceEligible, true);
      assert(!savedProfile.missing.some(reason => reason.startsWith('warm-result:')));
      for (const changed of [{observationSha256: hash('e')}, {receiptSha256: hash('f')}]) {
        const unbound = freezePythonSqliteProfile(timedStage, platform, {...savedControls,
          files: {...savedControls.files, 'warm-result': {...savedControls.files['warm-result'], ...changed}}});
        assert.equal(unbound.operations['warm-result']!.acceptanceEligible, false);
        assert(unbound.missing.includes('warm-result: original SQLite observation and control receipt bytes'));
      }
      const {ownedResultPolicyText, ...withoutPolicy} = savedControls;
      assert.equal(ownedResultPolicyText, policyText);
      const without = comparisonForResult(assessPythonSqliteControls(timedStage, platform, withoutPolicy));
      assert.equal(without.acceptanceEligible, false);
      assert.deepEqual(without.missing, ['same-candidate named Result policy correspondence']);
      writeFileSync(evidence, reportText);

      for (const [mutate, error] of ([
        [value => {value.packageVersion = '0.0.1';}, /Foreign installed Python Result policy/u],
        [value => {value.policies.deny.accountSha256 = value.policies.allow.accountSha256;}, /Foreign Account/u],
        [value => {value.policies.deny.warm.writes = 1;}, /durable SQLite Result policy/u],
        [value => {value.policies.deny.cold.delivery.rowsYielded = 1;}, /Deny did not refuse/u],
        [value => {value.policies.allow.cold.wait.pid = value.policies.allow.warm.pid;}, /policy process and first close/u],
        [value => {value.policies.deny.cold.ref = {...value.policies.deny.cold.ref, runDefinitionCid: cid('d')};}, /Foreign original Run/u],
      ] satisfies [(value: typeof policyReceipt) => void, RegExp][])) {
        const foreign = structuredClone(policyReceipt);
        mutate(foreign);
        assert.throws(() => assessPythonSqliteControls(timedStage, platform,
          {...originalWithPolicy, ownedResultPolicyText: JSON.stringify(foreign)}), error);
      }
      writeFileSync(policyPath, policyText);
      for (const mutate of ([
        value => {delete value.matchedResultControl;},
        value => {value.matchedResultControl!.receiptText += '\n';},
        value => {
          const receipt = JSON.parse(value.matchedResultControl!.receiptText);
          receipt.purpose = 'diagnostic';
          value.matchedResultControl!.receiptText = JSON.stringify(receipt);
          value.matchedResultControl!.wait.receiptSha256 = checksum(value.matchedResultControl!.receiptText);
        },
      ] satisfies ((value: Omit<typeof report, "matchedResultControl"> & {matchedResultControl?: typeof report.matchedResultControl}) => void)[])) {
        const changed = structuredClone(report);
        mutate(changed);
        writeFileSync(evidence, JSON.stringify(changed));
        await assert.rejects(readPythonSqliteControls(selected), /release SQLite Result child receipt|original SQLite Result child receipt/u);
      }
      writeFileSync(evidence, reportText);
      writeFileSync(join(dirname(evidence), 'observation.json'), '{}');
      await assert.rejects(readPythonSqliteControls(selected), /ambiguous original SQLite Result child receipt/u);
      assert.throws(() => assessCurrent({...population, packageVersion: '0.0.1'}), /population version/u);
      const original = JSON.stringify(population);
      const collector = fileURLToPath(new URL('./collect-python-sqlite-owner-replay.py', import.meta.url));
      const encoded = spawnSync('python3', ['-I', '-B', '-c', `
import json, runpy, sys
script = runpy.run_path(sys.argv[1])
encode = script['encode_owner_replay']
select = script['omit_repeated_owned_reads']
def row(scope, proof='b'*64):
    return ['owned-read', scope, 'read_row', ['target', 12], {}, proof]
start, once, stop = ['begin-read'], row('read'), ['end-read']
write, checked, update, commit = ['begin'], row('write'), ['compare-replace'], ['commit']
carrier, outside = ['physical-file-owner', {'action': 'pread'}], row('outside')
program = [outside, outside, start, once, once, stop, start, once, carrier, once, stop,
           write, checked, checked, update, checked, checked, commit]
assert select(program) == ([outside, outside, start, once, stop, start, once, carrier, once, stop,
                            write, checked, update, checked, commit], {'read': 1, 'write': 2})
try:
    select([start, once, row('read', 'a'*64), stop])
except ValueError as error:
    assert 'changed within an unchanged read sequence' in str(error)
else:
    raise AssertionError('Different physical return was treated as a repeated read')
fresh = script['select_fresh_comparison_reads']
fresh_reads = [start, row('read'), row('read'), row('read'), stop, start, row('read'), stop]
work = dict(issuance=[], publication=[], delivery=[], ownedReadTransactions=2)
reduced, removed, _, retained = fresh(fresh_reads, work, [2])
assert reduced == [*fresh_reads[:3], *fresh_reads[4:]] and removed == {'read': 1}
assert retained['retainedTransactions'] == [{'priorCommits': 0, 'count': 2}]
for malformed, cuts, refusal in [
    (fresh_reads, [2, 2], 'Invalid original SQLite inventory boundaries'),
    (fresh_reads[:-1], [2], 'did not close its original transaction'),
    ([*fresh_reads[:2], row('outside'), *fresh_reads[3:]], [2], 'outside its original transaction scope'),
]:
    try:
        fresh(malformed, work, cuts)
    except ValueError as error:
        assert refusal in str(error)
    else:
        raise AssertionError('Foreign fresh SQLite read boundary was accepted')
bind_saved = script['bind_saved_comparison_reads']
saved_return = script['require_saved_comparison_return']
digest_read = script['capture']._physical_read_digest
sqlite_digest = script['digest']
source_method = 'matches_saved_delivery_source'
index_body = b'sha256:' + b'1'*64
source_checks = [['commit'], ['owned-read', 'read', source_method,
                  (('original-run', 3, 90), ('original-index', 0, index_body)), {}, digest_read(True)]]
saved_rows = {'run': {'key': 'original-run', 'generation': '3', 'bytes': 90},
              'indexPointer': {'key': 'original-index', 'generation': '0',
                               'bytes': len(index_body), 'bodySha256': sqlite_digest(index_body)}}
selected = bind_saved(source_checks, saved_rows, 1)
assert selected == {(source_method, digest_read(True)): True}
assert bind_saved([['begin-read'], ['end-read']], {}, 0) == {}
import sqlite3
with sqlite3.connect(':memory:') as physical:
    physical.execute('BEGIN')
    saved_return(physical, True, selected[source_method, digest_read(True)])
    for value in (False, 1):
        try:
            saved_return(physical, value, True)
        except ValueError as error:
            assert 'different original authority' in str(error)
        else:
            raise AssertionError('A changed Saved source result was timed as successful')
try:
    bind_saved(source_checks[1:], saved_rows, 1)
except ValueError as error:
    assert 'escaped its original published Run' in str(error)
else:
    raise AssertionError('Saved source admitted before its publication')
from benchmark_python_sqlite_status import ADOPTION_PREFIX, SETTINGS_PREFIX, EPOCH_KEY, namespace_upper
merged_method = 'observe_installation_fences'
adoption_key, settings_key = ADOPTION_PREFIX + 'adoption', SETTINGS_PREFIX + 'manifest'
members = ((adoption_key, 0, b'adopted'), (settings_key, 0, b'settings'), (EPOCH_KEY, 1, b'epoch'))
fences = {key: dict(generation=str(generation), length=len(body), sha256=sqlite_digest(body))
          for key, generation, body in members}
merged = (members, 128, (ADOPTION_PREFIX, namespace_upper(ADOPTION_PREFIX)),
          (SETTINGS_PREFIX, namespace_upper(SETTINGS_PREFIX)), 1)
def install_fence(arguments=merged, value=(None, True), scope='write'):
    return ['owned-read', scope, merged_method, arguments, {}, digest_read(value)]
fence_plan = script['result_write_fence_plan']
fence_return = script['require_result_write_fence']
first, final = install_fence(), install_fence()
write_group = [['begin'], first, ['insert'], final, ['commit']]
assert fence_plan(write_group * 2, fences, [1, 1]) == [{'checks': 2, 'afterWrites': 1}] * 2
for incorrect, refusal in (
    (install_fence((members[:-1], *merged[1:])), 'complete namespaces'),
    (install_fence(((*members[:2], (EPOCH_KEY, 1, b'other')), *merged[1:])), 'complete namespaces'),
    (install_fence((members, 1, *merged[2:])), 'complete namespaces'),
    (install_fence((*merged[:3], (SETTINGS_PREFIX, 'foreign;'), 1)), 'complete namespaces'),
    (install_fence((*merged[:-1], 2)), 'complete namespaces'),
    (install_fence(value=(None, False)), 'complete namespaces'),
    (install_fence(value=('changed', False)), 'complete namespaces'),
    (install_fence(scope='read'), 'after its writes'),
):
    try:
        fence_plan([*write_group[:3], incorrect, write_group[-1]], fences, [1])
    except ValueError as error:
        assert refusal in str(error)
    else:
        raise AssertionError('Incomplete or foreign SQLite installation fence satisfied the write group')
with sqlite3.connect(':memory:') as physical:
    physical.execute('BEGIN')
    fence_return(physical, (None, True), merged_method)
    for wrong in ((None, 1), (None, False), ('changed', False), (), None):
        try:
            fence_return(physical, wrong, merged_method)
        except ValueError as error:
            assert 'fence changed before COMMIT' in str(error)
        else:
            raise AssertionError('Measured SQLite installation fence accepted a foreign return')
    physical.rollback()
    try:
        fence_return(physical, (None, True), merged_method)
    except ValueError as error:
        assert 'fence changed before COMMIT' in str(error)
    else:
        raise AssertionError('SQLite installation fence was accepted outside its transaction')
read_bundle = 'read_target_body_bundle'
bounds = ((('namespace:14:payload_record:target', 32, 6),), 1024)
bundle = [(0, 1, 3, 3, 33, b'abc')]
proof = script['capture']._owned_read_digest(read_bundle, bundle, bounds)
bundle_tape = [['begin-read'], ['owned-read', 'read', read_bundle, bounds, {}, proof], ['end-read']]
bind_bundles = script['bind_body_bundle_returns']
assert bind_bundles(bundle_tape, {proof: bundle}) == {proof: tuple(bundle)}
for returns, refusal in (({}, 'Missing original SQLite bundle rows'),
                         ({proof: [(0, 1, 3, 3, 33, b'xyz')]}, 'does not match its recorded digest')):
    try:
        bind_bundles(bundle_tape, returns)
    except ValueError as error:
        assert refusal in str(error)
    else:
        raise AssertionError('A missing or changed SQLite bundle was retained')
row_key = bounds[0][0][0]
placed = [['begin'], ['compare-replace', row_key, 2, 3, b'abc'],
          ['owned-read', 'write', read_bundle, bounds, {}, proof], ['commit']]
row_read = script['result_row_digest'](row_key, 3, b'abc', 'read_row')
authority = {'target': {'key': row_key, 'pointReadSha256': row_read}}
selected_returns = bind_bundles(placed, {proof: bundle})
assert script['result_write_readback_plan'](placed, [1], selected_returns) == [{row_key: proof}]
assert script['result_current_authority_plan'](placed, [1], authority, selected_returns) == [
    {row_key: (read_bundle, proof)},
]
short_window = (bounds[0], 1)
geometry = [(0, 1, 3, 3, 33, None)]
geometry_proof = script['capture']._owned_read_digest(read_bundle, geometry, short_window)
clipped = [*placed[:2], ['owned-read', 'write', read_bundle, short_window, {}, geometry_proof], placed[-1]]
try:
    script['result_write_readback_plan'](clipped, [1], bind_bundles(clipped, {geometry_proof: geometry}))
except ValueError as error:
    assert 'did not read its staged delivery rows' in str(error)
else:
    raise AssertionError('SQLite geometry alone was accepted as staged body')
exact_run_key = 'namespace:11:client_runs:sha256:' + '2'*64
exact_index_key = 'namespace:12:public_index:' + '3'*64
run_body = b'{"selected":"original"}'
exact_source = ((exact_run_key, 3, run_body), (exact_index_key, 0, index_body))
closed_exact = {'run': dict(key=exact_run_key, generation='3', bytes=len(run_body), bodySha256=sqlite_digest(run_body)),
                'indexPointer': {**saved_rows['indexPointer'], 'key': exact_index_key}}
exact_check = ['owned-read', 'write', source_method, (exact_source,), {}, digest_read(True)]
verify_read = script['capture'].validate_owned_read
assert verify_read(exact_check[1:], 'write')[2] == (exact_source,)
assert bind_saved([['commit'], exact_check], closed_exact, 1) == {(source_method, digest_read(True)): True}
source_bundle = 'read_saved_target_body_bundle'
fused_arguments = (exact_source, *bounds)
fused_proof = script['capture']._owned_read_digest(source_bundle, bundle, fused_arguments)
fused = ['owned-read', 'write', source_bundle, fused_arguments, {}, fused_proof]
assert bind_saved([['commit'], fused], closed_exact, 1) == {}
assert bind_bundles([fused], {fused_proof: bundle}) == {fused_proof: tuple(bundle)}
assert list(script['delivery_read_witnesses'](source_bundle, fused_arguments, {}, fused_proof,
    bind_bundles([fused], {fused_proof: bundle}))) == [(row_key, row_read)]
absent_proof = digest_read(None)
absent = [*fused[:-1], absent_proof]
assert bind_bundles([absent], {absent_proof: None}) == {absent_proof: None}
assert list(script['delivery_read_witnesses'](source_bundle, fused_arguments, {}, absent_proof,
    {absent_proof: None})) == []
for name, (key, generation, body) in zip(('run', 'indexPointer'), exact_source):
    closed_exact[name]['pointReadSha256'] = script['result_row_digest'](key, generation, body, 'read_row')
authority_plan = script['result_current_authority_plan']
record_readback = script['record_delivery_readback']
source_keys = {exact_run_key, exact_index_key}
for check, returned, retained in ((exact_check, True, {}), (fused, bundle, {fused_proof: tuple(bundle)})):
    program = [*placed[:2], check, placed[-1]]
    accepted, = authority_plan(program, [1], closed_exact, retained)
    assert accepted == {key: (check[2], check[-1]) for key in source_keys}
    with sqlite3.connect(':memory:') as physical:
        physical.execute('BEGIN IMMEDIATE')
        rows, authority = set(), set()
        record_readback(physical, returned, check[1:], retained, {}, accepted, rows, authority)
        assert rows == set() and authority == source_keys
        physical.rollback()
        try:
            record_readback(physical, returned, check[1:], retained, {}, accepted, set(), set())
        except ValueError as error:
            assert 'outside its original transaction' in str(error)
        else:
            raise AssertionError('Saved source witness escaped its original SQLite transaction')
legacy = [*exact_check[:3], ((exact_run_key, 3, len(run_body)), exact_source[1]), {}, digest_read(True)]
false_exact = [*exact_check[:-1], digest_read(False)]
for program, retained in (
    ([*placed[:2], legacy, placed[-1]], {}),
    ([*placed[:2], false_exact, placed[-1]], {}),
    ([*placed[:2], absent, placed[-1]], {absent_proof: None}),
    ([placed[0], exact_check, *placed[1:2], placed[-1]], {}),
    ([*placed[:2], [exact_check[0], 'read', *exact_check[2:]], placed[-1]], {}),
):
    try:
        authority_plan(program, [1], closed_exact, retained)
    except ValueError as error:
        assert 'missed a current authority row' in str(error)
    else:
        raise AssertionError('Legacy, false or misplaced Saved source comparison discharged original authority')
changed_at_same_extent = (run_body[:-2] + b'!}')
assert len(changed_at_same_extent) == len(run_body) and changed_at_same_extent != run_body
for event, refusal, available in (
    ([*exact_check[:3], (((exact_run_key, 3, changed_at_same_extent), exact_source[1]),), {}, digest_read(True)],
     'changed the exact retained Run body', 1),
    ([*fused[:3], ( ((exact_run_key, 3, changed_at_same_extent), exact_source[1]), *bounds), {}, fused_proof],
     'changed the exact retained Run body', 1),
    ([*fused[:3], ((exact_source[0], (exact_index_key, 1, index_body)), *bounds), {}, fused_proof],
     'selected a foreign Run or index', 1),
    (fused, 'escaped its original published Run transaction', 2),
):
    try:
        bind_saved([['commit'], event], closed_exact, available)
    except ValueError as error:
        assert refusal in str(error)
    else:
        raise AssertionError('Changed, foreign or early Saved SQLite source was accepted')
for returns in ({}, {absent_proof: bundle}):
    try:
        bind_bundles([absent], returns)
    except ValueError:
        pass
    else:
        raise AssertionError('Absent Saved source returned materialized rows')
authorize = script['authorize_standard_run']
read, run = script['standard_source_free_account_entries']()
assert authorize([read, run], 'submit') == authorize([read, run], 'publish') == 'local-run-control'
for record, refusal in [({**run, 'operation': {'any_of': ['read']}}, 'has no run/submit'),
                        ({**run, 'outcome': 'deny'}, 'denies run/submit')]:
    try:
        authorize([read, record], 'submit')
    except ValueError as error:
        assert refusal in str(error)
    else:
        raise AssertionError('Run Read or explicit denial authorized Submit')
sys.stdout.buffer.write(encode(json.load(sys.stdin), 'warm-result'))
`, collector], {input: original, encoding: 'utf8', timeout: 10000, maxBuffer: 4 * 1024 ** 2});
      assert.equal(encoded.status, 0, encoded.stderr);
      assert.equal(encoded.stdout, original + '\n');
    }
  }
  for (const mutate of ([
    value => {value.positions[1].beforeSha256 = hash('f');},
    value => {value.positions[0].writeRoles[1].delivery_record_head++;},
    value => {value.positions[0].terminalAck = value.seedAcknowledgement;},
    value => {value.positions[0].terminalAck.manifestCid = cid('e');},
    value => {value.positions[0].fileReads[0].readBytes!--;},
    value => {value.positions[0].fileReads.pop();},
    value => {value.positions[0].fileReads[1].stream = 'retained-5';},
    value => {const files = value.positions[0].fileReads;
      files.splice(2, 0, {...files[0], stream: 'retained-2'}, {...files[1], stream: 'retained-2'});},
    value => {const files = value.positions[0].fileReads;
      files[1].afterCommits = 0;
      files.splice(2, 0, {...files[0]}, {...files[1]});},
    value => {value.carrier.physicalSha256 = hash('f');},
  ] satisfies ((value: typeof data) => void)[])) {
    const altered = structuredClone(data);
    mutate(altered);
    assert.throws(() => assessPythonSqliteControls(stage, platform, {ownedResultReplayText: JSON.stringify(altered)}));
  }
});

test('Python SQLite controls bind the observed wheel and work counts while retaining missing public work', () => {
  const sourceSha = 'a'.repeat(40), platform = 'linux-x64', cohortSha256 = 'b'.repeat(64);
  const interpreterSha256 = 'c'.repeat(64), referenceSha256 = 'd'.repeat(64), databaseSha256 = 'e'.repeat(64);
  const environment = {platform: 'linux', architecture: 'x86_64', pythonExecutableSha256: interpreterSha256};
  const settings = {journal_mode: 'delete', synchronous: 3};
  const connectionConditions = {transactionControl: 'explicit-sql', isolationLevel: null,
    statementCacheEntries: 0, checkSameThread: false, timeoutSeconds: 1};
  const targetReads = {'target-locator': {observedLookups: 1, bodyLimit: 1048576},
    'target-submission': {observedLookups: 3, bodyLimit: 1048576},
    'target-original-run': {observedLookups: 3, bodyLimit: 1048576}};
  const taskReads = Object.fromEntries([0, 1, 2, 3].map(index =>
    [`task-${index}`, {observedLookups: 3, bodyLimit: 1048576}]));
  const cancellationReads = Object.fromEntries(['issued-point', 'custody-first', 'custody-end', 'operations-empty',
    'originals-empty'].map(role => [role, {observedLookups: 3, bodyLimit: 1048576}]));
  const adoption = 'namespace:21:client_local_adoption:', settingsNamespace = 'namespace:21:client_local_settings:';
  const adoptionKey = adoption + 'adoption', settingsKey = settingsNamespace + 'manifest', epoch = 'submission-epoch-authority';
  const current = {
    fences: Object.fromEntries([adoptionKey, settingsKey, epoch].map(key =>
      [key, {generation: key === epoch ? '5' : '0', length: 90, sha256: '6'.repeat(64)}])),
    lookups: Object.fromEntries(['point:' + adoptionKey, 'point:' + settingsKey, 'point:' + epoch,
      'start:' + adoption, 'start:' + settingsNamespace, 'next:' + adoptionKey, 'next:' + settingsKey]
      .map(key => [key, {observedLookups: 3, snapshotLookups: 2, bodyLimit: 1048576}])),
    files: {groups: {
      source: {observations: 2, members: {'account.json': {length: 90, sha256: '6'.repeat(64)}}},
      state: {observations: 2, members: Object.fromEntries(['account.json', 'configuration-custody.json',
        'initialization.json', 'journal-custody.json'].map(name => [name, {length: 90, sha256: '6'.repeat(64)}]))},
    }, bodyReadCalls: 0, bodyReadBytes: 0},
  };
  const observation = {kind: 'ordinary-python-sqlite-observation', sourceSha, platform, cohortSha256,
    firstClose: true, referenceSha256, databaseSha256, payloadSha256: createHash('sha256').update('[{"id":1}]').digest('hex'),
    sqliteBinding: 'sqlite3.Connection', sqliteVersion: '3.50.4', environment, settings, connectionConditions,
    retainedOperation: 'warm-status', fixtureBindings: {'warm-status': ordinarySeedCaseSha256('warm-status')},
    status: {status: 'succeeded', statusRevision: 7, durableWrites: 0, freshSnapshots: 1, targetReads, taskReads, cancellationReads, current}};
  const observationText = JSON.stringify(observation) + '\n';
  const observationSha256 = createHash('sha256').update(observationText).digest('hex');
  const savedStatusSha256 = createHash('sha256').update('{"status":"succeeded"}').digest('hex');
  const status = {kind: 'ordinary-python-sqlite-status-control', sourceSha, platform, cohortSha256,
    observationSha256, originalSha256: referenceSha256, originalDatabaseSha256: databaseSha256,
    interpreterSha256, environment, settings, connectionConditions,
    sqliteBinding: observation.sqliteBinding, sqliteVersion: observation.sqliteVersion,
    preparation: 'one-shot', closed: true, profiled: false, acceptanceEligible: true,
    counts: {freshSnapshots: 1, indexedReads: 3, taskLookups: 4, cancellationLookups: 4, currentLookups: 5, durableWrites: 0},
    roles: {'target-locator': 64, 'target-submission': 128, 'target-original-run': 256},
    statusRevision: 7, targetReads, taskReads, cancellationReads, current,
    samples: Array.from({length: 100}, (_, iteration) => ({iteration, wallNs: iteration < 94 ? 1000 : 4000,
      cpuUserUs: 1, cpuSystemUs: 0, statusRevision: 7, materializedSha256: savedStatusSha256}))};
  const stage = {sourceSha, python: {manifestSha256: cohortSha256}};
  type SqliteInput = Awaited<ReturnType<typeof readPythonSqliteControls>>['retained'][string];
  const retained = (operation: string, selected: SqliteInput) => ({retained: {[operation]: selected}});
  const comparator = (comparisons: ReturnType<typeof assessPythonSqliteControls>, operation: string) => {
    const selected = comparisons[operation];
    assert(selected && 'summary' in selected);
    return selected;
  };
  const assess = (changed: Record<string, unknown>) => assessPythonSqliteControls(stage, platform,
    retained('warm-status', {observationText, status: {...status, ...changed}}));
  const accepted = comparator(assess({}), 'warm-status');
  assert.equal(accepted.summary.count, 100);
  assert.equal(accepted.acceptanceEligible, false);
  assert.deepEqual(accepted.connectionConditions, connectionConditions);
  assert.deepEqual(accepted.observedTargetReads, targetReads);
  assert.deepEqual(accepted.observedTaskReads, taskReads);
  assert.deepEqual(accepted.observedCancellationReads, cancellationReads);
  assert.deepEqual(accepted.observedCurrent, current);
  assert.equal(accepted.statusRevision, 7);
  assert(accepted.missing.includes('unprofiled original public status transaction evidence'));
  const ordinaryStatus = {
    status: 'succeeded', statusRevision: 7, referenceSha256, startedNs: 100, endedNs: 101,
    before: {totalChanges: 11, transactionEpoch: 14, outerTransactionEpoch: 12, inTransaction: false, databaseSha256},
    after: {totalChanges: 11, transactionEpoch: 16, outerTransactionEpoch: 14, inTransaction: false, databaseSha256},
  };
  const assessOrdinary = (ordinary: typeof ordinaryStatus | null, sqliteTrace?: typeof ownerTrace) => {
    const original = JSON.stringify({...observation, status: {...observation.status, ordinaryStatus: ordinary, sqliteTrace}}) + '\n';
    return comparator(assessPythonSqliteControls(stage, platform, retained('warm-status', {observationText: original,
      status: {...status, observationSha256: createHash('sha256').update(original).digest('hex')}})), 'warm-status');
  };
  const ordinary = assessOrdinary(ordinaryStatus);
  assert.deepEqual(ordinary.ordinaryStatus, {...ordinaryStatus, transactionBoundaries: 2, outerTransactionBoundaries: 2});
  assert.equal(ordinary.acceptanceEligible, false);
  assert(!ordinary.missing.includes('unprofiled original public status transaction evidence'));
  assert(ordinary.missing.includes('original installed SQLite owner trace'));
  const ownerTrace = {mode: 'installed-sqlite-owner-return', statements: 16,
    before: {totalChanges: 11, transactionEpoch: 16, outerTransactionEpoch: 14, statementEpoch: 82},
    after: {totalChanges: 11, transactionEpoch: 18, outerTransactionEpoch: 16, statementEpoch: 84}};
  const withOwnerTrace = assessOrdinary(ordinaryStatus, ownerTrace);
  assert(!withOwnerTrace.missing.includes('original installed SQLite owner trace'));
  assert.deepEqual(withOwnerTrace.sqliteTrace, {...ownerTrace,
    transactionBoundaries: 2, outerTransactionBoundaries: 2, ownedStatements: 2});
  assert.equal(withOwnerTrace.acceptanceEligible, false);
  for (const trace of [{...ownerTrace, mode: 'replacement-sqlite-callback'},
    {...ownerTrace, after: {...ownerTrace.after, totalChanges: 12}},
    {...ownerTrace, after: {...ownerTrace.before}},
    {...ownerTrace, after: {...ownerTrace.after, statementEpoch: 81}}])
    assert.throws(() => assessOrdinary(ordinaryStatus, trace), /[Ii]nstalled SQLite owner trace/u);
  const differentSnapshot = assessOrdinary({...ordinaryStatus,
    after: {...ordinaryStatus.after, transactionEpoch: 18, outerTransactionEpoch: 16}});
  assert(differentSnapshot.missing.includes('SQLite replay snapshot envelope matching the unprofiled public status'));
  const foreignDatabase = '2'.repeat(64);
  const differentDatabase = assessOrdinary({...ordinaryStatus,
    before: {...ordinaryStatus.before, databaseSha256: foreignDatabase},
    after: {...ordinaryStatus.after, databaseSha256: foreignDatabase}});
  assert(differentDatabase.missing.includes('SQLite replay database bytes matching the unprofiled public status'));
  for (const changed of [
    null,
    {...ordinaryStatus, referenceSha256: '0'.repeat(64)},
    {...ordinaryStatus, statusRevision: 8},
    {...ordinaryStatus, endedNs: 99},
    {...ordinaryStatus, after: {...ordinaryStatus.after, totalChanges: 12}},
    {...ordinaryStatus, after: {...ordinaryStatus.after, transactionEpoch: 15}},
    {...ordinaryStatus, after: {...ordinaryStatus.after, inTransaction: true}},
    {...ordinaryStatus, after: {...ordinaryStatus.after, databaseSha256: '1'.repeat(64)}},
  ]) assert.throws(() => assessOrdinary(changed), /Invalid unprofiled original public status observation/u);
  assert.throws(() => assess({statusRevision: 8}), /status revision differs/u);
  const wrongRevision = status.samples.map((sample, index) => index === 0 ? {...sample, statusRevision: 8} : sample);
  assert.throws(() => assess({samples: wrongRevision}), /status revision differs/u);
  const absentRevision = status.samples.map(({statusRevision, ...sample}) => sample);
  assert.throws(() => assess({samples: absentRevision}), /status revision differs/u);
  assert.match(accepted.missing[0], /current Account/u);
  assert(accepted.missing.includes('same-candidate physical current file checks outside SQLite'));
  const wrong = status.samples.map((sample, index) => index === 0 ? {...sample, materializedSha256: '0'.repeat(64)} : sample);
  assert.throws(() => assess({samples: wrong}), /did not materialize the expected saved outcome/u);
  const protocol = {adapter: 'python', operation: 'warm-status', fixture: 'SELECT 1 AS id', resultName: 'answer'};
  const evidenceDigest = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
  const binding = {cohortSha256, environmentSha256: evidenceDigest(environment), historyProtocolSha256: evidenceDigest(protocol)};
  const fixtureSha256 = ordinarySeedCaseSha256('warm-status');
  const sample = {...binding, fixtureSha256, iteration: 0, wallNs: 1e6, pid: 42, hostId: '42', stateId: '/state',
    cpuUserUs: 1, cpuSystemUs: 0, cpuScope: 'actual retained Host', peakRssBytes: 4096, rssScope: 'process high water',
    completed: true, verified: true, statusRevision: 7, actualSha256: evidenceDigest({status: 'succeeded'}),
    publicTiming: {kind: 'public-status', startNs: 0, observedNs: 1e6, endNs: 1e6}};
  const report = {sourceSha, executionPath: 'python-sdk', environment, protocol, ...binding,
    observations: [{seedStatusRevision: 7}], latency: [{operation: 'warm-status', fixtureSha256, ...binding,
      mode: 'diagnostic', load: 'isolated', samples: [sample]}]};
  const controls = retained('warm-status', {observationText, status});
  const statusEnvironment = (environment: typeof observation.environment & {python?: string; osRelease?: string}) => {
    const rebound = JSON.stringify({...observation, environment});
    return retained('warm-status', {observationText: rebound, status: {...status, environment,
      interpreterSha256: environment.pythonExecutableSha256,
      observationSha256: createHash('sha256').update(rebound).digest('hex')}});
  };
  assert.throws(() => freezePythonSqliteProfile(stage, platform, statusEnvironment({...environment, architecture: 'arm64'})),
    /Foreign Python SQLite control platform/u);
  const interpreterIdentity = {python: '3.12.10', pythonExecutableSha256: interpreterSha256};
  const staged = {...stage, python: {...stage.python, interpreterIdentity}};
  const stagedEnvironment = {...environment, ...interpreterIdentity};
  assert.equal(freezePythonSqliteProfile(staged, platform, statusEnvironment(stagedEnvironment)).status, 'incomplete');
  for (const change of [{python: '3.12.11'}, {pythonExecutableSha256: 'f'.repeat(64)}]) {
    assert.throws(() => freezePythonSqliteProfile(staged, platform, statusEnvironment({...stagedEnvironment, ...change})),
      /Foreign installed Python SQLite control interpreter/u);
  }
  const profile = freezePythonSqliteProfile(stage, platform, controls);
  assert.equal(profile.status, 'incomplete');
  assert.equal(profile.operations['warm-status']!.ratio, 3);
  assert(profile.missing.includes('warm-status: original SQLite observation and control receipt bytes'));
  assert.equal(profile.operations['warm-status']!.acceptanceEligible, false);
  const evaluate = (profile?: ReturnType<typeof freezePythonSqliteProfile>) => assessPythonReleaseMeasurements(stage, platform, {'warm-status': report}, controls, {}, profile);
  const gate = evaluate(profile).gates['warm-status'];
  assert(evaluate().missing.includes('Python SQLite comparison profile fixed before public timing'));
  const changedProfile = structuredClone(profile);
  changedProfile.operations['warm-status']!.p95Ms *= 2;
  assert.throws(() => evaluate(changedProfile), /differs from original controls/u);
  assert.equal(gate.pythonSqliteControl!.summary.count, 100);
  assert.equal(gate.pythonSqliteControl!.publicSampleCount, 1);
  report.observations[0].seedStatusRevision = sample.statusRevision = 8;
  const mismatched = evaluate(profile).gates['warm-status'];
  assert(mismatched.missing.includes('matching public and SQLite status revision'));
  assert.equal(mismatched.pythonSqliteControl!.publicSampleCount, undefined);
  report.observations[0].seedStatusRevision = sample.statusRevision = 7;
  assert.deepEqual(gate.pythonSqliteControl!.publicRelativeToPhysicalControl, {
    medianMs: {publicMs: 1, sqliteMs: 0.001, ratio: 1000, deltaMs: 0.999},
    p95Ms: {publicMs: null, sqliteMs: 0.004, ratio: null, deltaMs: null},
  });
  assert.deepEqual(gate.pythonSqliteControl!.diagnosticProfile, {
    ratio: 3, noise: 'matched baseline p95 minus median', noiseMs: 0.003, medianMs: 0.006, p95Ms: 0.015,
  });
  assert.equal(gate.pythonSqliteControl!.acceptanceEligible, false);
  assert.equal(gate.status, 'incomplete');
  assert(gate.missing.includes('same-candidate current Account, policy and control correspondence'));
  assert(!gate.missing.includes('same-candidate Python SQLite control for warm-status'));
  assert(!gate.missing.includes('measured fixed SQLite comparison profile'));
  assert.throws(() => assess({settings: {...settings, journal_mode: 'wal'}}), /conditions differ/u);
  assert.throws(() => assess({connectionConditions: {...connectionConditions, statementCacheEntries: 128}}), /conditions differ/u);
  assert.throws(() => assessPythonSqliteControls(stage, platform, retained('warm-status', {
    observationText: JSON.stringify({...observation, connectionConditions: undefined}),
  })), /Unmatched original Python SQLite connection conditions/u);
  assert.throws(() => assessPythonSqliteControls(stage, platform, retained('warm-result', {observationText, status})),
    /Foreign Python SQLite workload identity/u);
  assert.throws(() => assessPythonSqliteControls(stage, platform, retained('warm-status', {
    observationText: JSON.stringify({...observation, result: {resultName: 'answer'}}),
  })), /Unexpected combined Python SQLite controls/u);
  assert.throws(() => assess({interpreterSha256: '1'.repeat(64)}), /Foreign SQLite control/u);
  assert.throws(() => assess({counts: {...status.counts, indexedReads: 4}}), /durable work differs/u);
  assert.throws(() => assess({counts: {...status.counts, taskLookups: 3}}), /durable work differs/u);
  assert.throws(() => assess({counts: {...status.counts, cancellationLookups: 5}}), /durable work differs/u);
  assert.throws(() => assess({counts: {...status.counts, currentLookups: 7}}), /durable work differs/u);
  assert.throws(() => assess({counts: {...status.counts, durableWrites: 1}}), /durable work differs/u);
  assert.throws(() => assess({roles: {...status.roles, 'target-original-run': 1048577}}), /observed status lookups/u);
  assert.throws(() => assess({targetReads: {...targetReads,
    'target-original-run': {observedLookups: 1, bodyLimit: 1048576}}}), /observed status lookups/u);
  assert.throws(() => assess({taskReads: {...taskReads, 'task-3': undefined}}), /observed original task slot lookups/u);
  assert.throws(() => assess({current: {...current, lookups: {...current.lookups,
    ['point:' + epoch]: {observedLookups: 3, snapshotLookups: 0, bodyLimit: 1048576}}}}), /observed physical Host lookups/u);
  const unrelatedAccount = structuredClone(observation);
  unrelatedAccount.status.current.files.groups.state.members['account.json'].sha256 = '7'.repeat(64);
  const differentText = JSON.stringify(unrelatedAccount);
  assert.throws(() => assessPythonSqliteControls(stage, platform, retained('warm-status', {observationText: differentText,
    status: {...status, observationSha256: createHash('sha256').update(differentText).digest('hex'),
      current: unrelatedAccount.status.current}})), /original physical Host file observation/u);
  assert.throws(() => assess({cancellationReads: {...cancellationReads, 'originals-empty': undefined}}),
    /observed empty cancellation lookups/u);
  assert.throws(() => assess({samples: status.samples.slice(1)}), /Incomplete SQLite control/u);
  const payloadRead = {owner: 'payload', action: 'pread', readBytes: 10, requestedBytes: 10, offset: 0};
  const payloadClose = {owner: 'payload', action: 'close', afterCommits: 3};
  const savedDigest = createHash('sha256').update('{"id":1}\n').digest('hex');
  const admission = {...current, phaseFenceReads: [50, 0, 30, 5],
    lookups: Object.fromEntries(Object.entries(current.lookups).map(([role, value]) =>
      [role, {...value, snapshotLookups: value.observedLookups}]))};
  const population = (count: number) => ({clockRecords: count, attemptLocators: count, terminalHeads: count});
  const cid = (key: string | [string, number]) => 'sha256:' + evidenceDigest(key);
  const publication = {artifactCid: cid('artifact'), manifestCid: cid('manifest')};
  const carrier = {...publication, indexCid: cid('index'), runReceiptCid: cid('Run receipt'),
    bindingCid: cid('binding'), materialCid: cid('material'), physicalBytes: 10,
    physicalSha256: observation.payloadSha256, sealedRecordSha256: evidenceDigest('physical record'),
    device: '1', inode: '2'};
  const deliveryRoles = ['attemptCid', 'recordCid', 'receiptCid', 'grantCid', 'egressAdmissionCid'] as const;
  const attempt = (index: number) => ({...publication, custodySha256: evidenceDigest(['custody', index]),
    ...Object.fromEntries(deliveryRoles.map(role => [role, cid([role, index])])) as Record<(typeof deliveryRoles)[number], string>});
  const seed = attempt(1), selected = attempt(2);
  const originalDurablePopulation = {before: {counts: population(1), attempts: [seed], carrier},
    after: {counts: population(2), attempts: [{...seed}, selected], carrier: {...carrier}},
    completedAttemptCid: selected.attemptCid};
  const delivery = {resultName: 'answer', deliveryAttemptCid: selected.attemptCid, commitWriteGroups: [1, 6, 3], durableWrites: 10,
    deliveredBytes: 9, deliveredSha256: savedDigest,
    initialDatabaseSha256: 'f'.repeat(64), population: {before: population(1), after: population(2)},
    current: admission,
    sink: [{event: 'offer', afterCommits: 2, bytes: 9, sha256: savedDigest},
      {event: 'accept', afterCommits: 2, bytes: 9}, {event: 'terminal-readback', afterCommits: 3}],
    lookupKey: 'namespace:16:delivery_attempt:' + 'a'.repeat(64),
    clockKey: 'namespace:26:client_local_read_evidence:sha256:' + 'b'.repeat(64),
    payloadOperations: [{...payloadRead, stream: 'reader-1', afterCommits: 0},
      {...payloadRead, stream: 'reader-2', afterCommits: 2},
      {...payloadClose, stream: 'reader-2'}, {...payloadClose, stream: 'reader-1'}]};
  const savedSamples = status.samples.map(row => ({...row, deliveredSha256: savedDigest}));
  const savedReplayTransactions = ['BEGIN', 'ROLLBACK',
    'BEGIN IMMEDIATE', 'COMMIT', 'BEGIN IMMEDIATE', 'COMMIT', 'BEGIN IMMEDIATE', 'COMMIT'];
  type Delivery = Omit<typeof delivery, 'current'> & {current: Omit<typeof admission, 'files'> & {files?: typeof admission.files};
    sqliteTrace?: typeof ownerTrace};
  const savedControl = (observed: Delivery = delivery, bound = observed, replayed = delivery.payloadOperations, replayStart = 1,
    custody: typeof originalDurablePopulation | null = originalDurablePopulation, samples = savedSamples, transactions = savedReplayTransactions) => {
    const observationText = JSON.stringify({...observation, retainedOperation: 'warm-result', status: undefined,
      fixtureBindings: {'warm-result': ordinarySeedCaseSha256('warm-result')}, result: observed});
    const result = {...status, samples, originalDurablePopulation: custody, kind: 'ordinary-python-sqlite-delivery-control',
      observationSha256: createHash('sha256').update(observationText).digest('hex'),
      originalReferenceSha256: referenceSha256, originalPayloadSha256: observation.payloadSha256,
      counts: {commits: 3, durableWritesByGroup: [1, 6, 3], currentLookups: 5},
      observedDelivery: bound, replayedPayloadOperations: replayed, replayedTransactionBoundaries: transactions,
      initialDatabaseSha256: delivery.initialDatabaseSha256,
      replayPopulation: {before: population(replayStart), after: population(replayStart + status.samples.length)},
      deliveredBytes: delivery.deliveredBytes, deliveredSha256: delivery.deliveredSha256};
    return comparator(assessPythonSqliteControls(stage, platform, retained('warm-result', {observationText, result})), 'warm-result');
  };
  assert.deepEqual(savedControl().observedDelivery, delivery);
  assert.equal(savedControl().acceptanceEligible, false);
  assert.deepEqual(savedControl().replayPopulation, {before: population(1), after: population(101)});
  const resultOwner = {...ownerTrace, statements: 100, after: {totalChanges: 21, transactionEpoch: 70,
    outerTransactionEpoch: 68, statementEpoch: 146}};
  const observedOwner = savedControl({...delivery, sqliteTrace: resultOwner});
  const trace = observedOwner.sqliteTrace;
  assert(trace && typeof trace === 'object' && 'outerTransactionBoundaries' in trace);
  assert.equal(trace.outerTransactionBoundaries, 54);
  assert.deepEqual(observedOwner.replayedTransactionBoundaries, savedReplayTransactions);
  assert(observedOwner.missing.includes('SQLite replay transaction envelope matching the original public Saved delivery'));
  assert.throws(() => savedControl(delivery, delivery, delivery.payloadOperations, 1, originalDurablePopulation,
    savedSamples, savedReplayTransactions.slice(2)), /Saved replay transaction envelope differs/u);
  for (const mutate of ([
    value => { value.after.attempts[0].custodySha256 = savedDigest; },
    value => { value.after.carrier.inode = '3'; },
    value => { value.completedAttemptCid = seed.attemptCid; },
  ] satisfies ((value: typeof originalDurablePopulation) => void)[])) {
    const changed = structuredClone(originalDurablePopulation); mutate(changed);
    assert.throws(() => savedControl(delivery, delivery, delivery.payloadOperations, 1, changed),
      /verified original seed, Saved attempt or sealed carrier/u);
  }
  assert.throws(() => savedControl(delivery, delivery, delivery.payloadOperations, 1, null),
    /verified original seed, Saved attempt or sealed carrier/u);
  assert.throws(() => savedControl(delivery, delivery, delivery.payloadOperations, 1, originalDurablePopulation,
    [{...savedSamples[0], deliveredSha256: 'f'.repeat(64)}, ...savedSamples.slice(1)]),
  /samples did not materialize and commit/u);
  assert.throws(() => savedControl(delivery, delivery, delivery.payloadOperations, 2),
    /different original delivery population/u);
  assert.throws(() => savedControl({...delivery, initialDatabaseSha256: databaseSha256}),
    /different original delivery population/u);
  assert.throws(() => savedControl({...delivery, payloadOperations: delivery.payloadOperations.slice(1)}),
    /observed Saved delivery/u);
  assert.throws(() => savedControl(delivery, delivery, delivery.payloadOperations.slice(1)), /observed Saved delivery/u);
  const earlyClose = delivery.payloadOperations.map(row => row.action === 'close' ? {...row, afterCommits: 2} : row);
  const premature = {...delivery, payloadOperations: earlyClose};
  assert.throws(() => savedControl(premature, premature, earlyClose), /observed Saved delivery/u);
  assert.throws(() => savedControl({...delivery, sink: delivery.sink.filter(event => event.event !== 'accept')}),
    /observed Saved delivery/u);
  assert.throws(() => savedControl({...delivery, sink: [...delivery.sink.slice(0, 2),
    {event: 'terminal-readback', afterCommits: 2}]}), /observed Saved delivery/u);
  assert.throws(() => savedControl({...delivery, current: {...admission, phaseFenceReads: [0, 50, 30, 5]}}),
    /pre-delivery Host snapshot/u);
  assert.throws(() => savedControl({...delivery, current: {...admission, files: undefined}}),
    /original physical Host file observation/u);
  assert.throws(() => savedControl(delivery, {...delivery, lookupKey: delivery.lookupKey.replace(/a{64}$/u, 'f'.repeat(64))}),
    /observed Saved delivery/u);
  assert.throws(() => savedControl({...delivery, deliveredSha256: '0'.repeat(64)}), /observed Saved delivery/u);
  const warmStart = {
    seedRun: {namespaceId: 'fixture', authorityScopeCid: 'sha256:' + '1'.repeat(64), runDefinitionCid: 'sha256:' + '2'.repeat(64)},
    newRun: {namespaceId: 'fixture', authorityScopeCid: 'sha256:' + '1'.repeat(64), runDefinitionCid: 'sha256:' + '3'.repeat(64)},
  };
  const freshObservation = {...observation, status: undefined, retainedOperation: undefined, freshOperation: 'warm-select',
    fixtureBindings: {'warm-select': ordinarySeedCaseSha256('warm-select')},
    freshRun: {status: 'succeeded', warmStart, issuance: [
      {client_submitted_intent_custody: 1, client_submitted_intents: 1},
      {client_run_custody: 1, client_runs: 1, client_submitted_intents: 1,
        client_task_run_materials: 1, client_run_reference_index: 1},
    ], publication: [{publication_contract: 2, public_index: 1}, {client_submitted_intents: 1}], delivery: [
        {client_local_read_evidence: 1}, {publication_contract: 3, delivery_attempt: 1, result_read_grant_usage: 1, delivery_record_head: 1},
        {publication_contract: 2, delivery_record_head: 1},
      ]}};
  const fresh = assessPythonSqliteControls(stage, platform,
    {freshRuns: {'warm-select': {observationText: JSON.stringify(freshObservation)}}})['warm-selectObservation'];
  assert(fresh && 'phases' in fresh);
  assert.equal(fresh.acceptanceEligible, false);
  const phases = fresh.phases as Record<'issuance' | 'publication' | 'delivery', {observedWrites: number}>;
  assert.equal(phases.issuance.observedWrites, 7);
  assert.equal(phases.publication.observedWrites, 4);
  assert.equal(phases.delivery.observedWrites, 10);
  for (const [phase, index, role, expected] of [
    ['issuance', 1, 'client_run_reference_index', /issuance differs from the original Run/u],
    ['publication', 0, 'public_index', /publication differs from the original Result/u],
    ['delivery', 1, 'delivery_attempt', /delivery differs from the original delivery roles/u],
  ] as const) {
    const changed = structuredClone(freshObservation);
    const group: Record<string, number | undefined> = changed.freshRun[phase][index];
    group.foreign_row = group[role];
    delete group[role];
    assert.throws(() => assessPythonSqliteControls(stage, platform,
      {freshRuns: {'warm-select': {observationText: JSON.stringify(changed)}}}), expected);
  }

  const operations = [{owner: 'payload', action: 'write', writtenBytes: 10}, {owner: 'payload', action: 'fsync'}];
  const replay = {initialDatabaseSha256: '1'.repeat(64), deliveredDatabaseSha256: '2'.repeat(64), replaySha256: '3'.repeat(64)};
  const freshText = JSON.stringify({...freshObservation, freshRun: {...freshObservation.freshRun, ...replay,
    deliveredSha256: delivery.deliveredSha256, payloadOperations: operations}});
  const freshReceipt = {kind: 'ordinary-python-sqlite-fresh-run-control', sourceSha, platform, cohortSha256, operation: 'warm-select',
    observationSha256: createHash('sha256').update(freshText).digest('hex'), originalDatabaseSha256: databaseSha256,
    originalPayloadSha256: observation.payloadSha256, originalReferenceSha256: referenceSha256,
    ...replay, environment, settings, connectionConditions,
    sqliteBinding: observation.sqliteBinding, sqliteVersion: observation.sqliteVersion,
    operations, durableWritesByGroup: [2, 5, 3, 1, 1, 6, 3], profiled: false, closed: true, acceptanceEligible: false,
    queryControl: {text: 'SELECT 1 AS id', bindings: []},
    warmStart: {...warmStart, originalRunsBefore: 1, originalRunsAfter: 2, retainedSeedSha256: '6'.repeat(64)},
    samples: status.samples.map(sample => ({...sample, reopenedSha256: observation.payloadSha256,
      materializedSha256: observation.payloadSha256, deliveredSha256: delivery.deliveredSha256,
      retainedSeedSha256: '6'.repeat(64)}))};
  const freshRun = (change: Record<string, unknown>, observationText = freshText) => comparator(
    assessPythonSqliteControls(stage, platform,
      {freshRuns: {'warm-select': {observationText, freshRun: {...freshReceipt, ...change}}}}), 'warm-select');
  assert.equal(freshRun({}).summary.count, 100);
  assert.equal(freshRun({}).acceptanceEligible, false);
  assert.deepEqual(freshRun({}).durableWritesByGroup, [2, 5, 3, 1, 1, 6, 3]);
  assert.deepEqual(freshRun({}).warmStart, freshReceipt.warmStart);
  assert.match(freshRun({}).missing[0], /public Account, policy and typed original/u);
  const freshProtocol = {...protocol, operation: 'warm-select'};
  const freshBinding = {...binding, historyProtocolSha256: evidenceDigest(freshProtocol)};
  const freshFixture = ordinarySeedCaseSha256('warm-select');
  const freshSample = {...sample, ...freshBinding, fixtureSha256: freshFixture, actualSha256: evidenceDigest([{id: 1}]),
    publicTiming: {...sample.publicTiming, kind: 'public-result'}};
  const freshSeries = {...report.latency[0], ...freshBinding, operation: 'warm-select',
    fixtureSha256: freshFixture, samples: [freshSample]};
  const freshControls = {freshRuns: {'warm-select': {observationText: freshText, freshRun: freshReceipt}}};
  assert.equal(freezePythonSqliteProfile(stage, platform, {...controls, ...freshControls}).status, 'incomplete');
  assert.throws(() => freezePythonSqliteProfile(stage, platform, {
    ...statusEnvironment({...environment, osRelease: 'foreign-kernel'}), ...freshControls,
  }), /Mixed Python SQLite control environments/u);
  const assessFresh = (load: string) => assessPythonReleaseMeasurements(stage, platform, {'warm-select': {
    ...report, ...freshBinding, protocol: freshProtocol, latency: [{...freshSeries, load}],
  }}, freshControls).gates['warm-select'];
  const freshGate = assessFresh('isolated');
  assert.equal(freshGate.status, 'incomplete');
  assert.deepEqual(freshGate.pythonSqliteControl!.diagnosticProfile, gate.pythonSqliteControl!.diagnosticProfile);
  assert.equal(freshGate.pythonSqliteControl!.publicRelativeToPhysicalControl, undefined);
  assert.throws(() => assessFresh('concurrent'), /measurement conditions differ/u);
  assert.throws(() => freshRun({originalReferenceSha256: '1'.repeat(64)}), /Foreign fresh Run SQLite control/u);
  assert.throws(() => freshRun({replaySha256: '4'.repeat(64)}), /Foreign fresh Run SQLite control/u);
  assert.throws(() => freshRun({}, JSON.stringify({...freshObservation, fixtureBindings: {'warm-select': '4'.repeat(64)}})),
    /Foreign Python SQLite workload identity/u);
  assert.throws(() => freshRun({}, JSON.stringify({...freshObservation,
    freshRun: {...freshObservation.freshRun, warmStart: {seedRun: warmStart.newRun, newRun: warmStart.newRun}}})),
  /a distinct completed seed/u);
  assert.throws(() => freshRun({warmStart: {...freshReceipt.warmStart, originalRunsBefore: 0}}),
    /did not retain the original completed seed/u);
  assert.throws(() => freshRun({samples: [{...freshReceipt.samples[0], retainedSeedSha256: '0'.repeat(64)}, ...freshReceipt.samples.slice(1)]}),
    /Incomplete fresh Run durable work/u);
  assert.throws(() => freshRun({settings: {...settings, synchronous: 2}}), /Fresh Run SQLite conditions differ/u);
  assert.throws(() => freshRun({connectionConditions: {...connectionConditions, isolationLevel: 'DEFERRED'}}),
    /Fresh Run SQLite conditions differ/u);
  assert.throws(() => freshRun({durableWritesByGroup: [2, 3]}), /Incomplete fresh Run durable work, reopen or delivery/u);
  assert.throws(() => freshRun({operations: operations.slice(1)}), /Incomplete fresh Run durable work, reopen or delivery/u);
  assert.throws(() => freshRun({samples: [{...freshReceipt.samples[0], reopenedSha256: '1'.repeat(64)}, ...freshReceipt.samples.slice(1)]}),
    /Incomplete fresh Run durable work, reopen or delivery/u);
  assert.throws(() => freshRun({samples: [{...freshReceipt.samples[0], deliveredSha256: '1'.repeat(64)}, ...freshReceipt.samples.slice(1)]}),
    /Incomplete fresh Run durable work, reopen or delivery/u);
  assert.throws(() => freshRun({}, JSON.stringify({...freshObservation,
    freshRun: {...freshObservation.freshRun, issuance: [{client_runs: 0}]}})), /Invalid fresh Run SQLite transaction groups/u);

  const operation = 'warm-parameters';
  const parameterCase = {operation, text: 'SELECT @id AS id', resultName: 'answer',
    options: {parameters: {id: 7}, parameterDeclarations: {id: {type: 'number'}}}, expected: [{id: 7}]};
  const parameterFixture = evidenceDigest(parameterCase);
  const payloadSha256 = evidenceDigest(parameterCase.expected);
  const deliveredSha256 = createHash('sha256').update('{"id":7}\n').digest('hex');
  const retainedFresh: typeof freshObservation & {freshRun: typeof freshObservation.freshRun & {deliveredSha256: string}} =
    JSON.parse(freshText);
  const parameterObservation = {...retainedFresh, freshOperation: operation, payloadSha256,
    fixtureBindings: {[operation]: parameterFixture}, status: undefined, result: undefined};
  parameterObservation.freshRun.deliveredSha256 = deliveredSha256;
  const parameterText = JSON.stringify(parameterObservation);
  const parameterReceipt = {...freshReceipt, operation, originalPayloadSha256: payloadSha256,
    observationSha256: createHash('sha256').update(parameterText).digest('hex'),
    queryControl: {text: 'SELECT ? AS id', bindings: [7]},
    samples: freshReceipt.samples.map(row => ({...row, materializedSha256: payloadSha256,
      reopenedSha256: payloadSha256, deliveredSha256}))};
  const parameterControl = (receipt: unknown, observationText = parameterText) => assessPythonSqliteControls(stage, platform,
    {freshRuns: {[operation]: {observationText, freshRun: receipt}}});
  const parameter = parameterControl(parameterReceipt);
  const selectedParameter = comparator(parameter, operation);
  assert.equal(selectedParameter.fixtureSha256, parameterFixture);
  assert.equal(selectedParameter.summary.count, 100);
  assert.deepEqual(selectedParameter.queryControl, {text: 'SELECT ? AS id', bindings: [7]});
  assert.equal(selectedParameter.acceptanceEligible, false);
  assert.equal(parameter['warm-select'], undefined);
  assert.throws(() => parameterControl(freshReceipt), /Foreign fresh Run SQLite control/u);
  assert.throws(() => parameterControl(parameterReceipt, freshText), /Foreign Python SQLite workload identity/u);
  assert.throws(() => parameterControl({...parameterReceipt, samples: freshReceipt.samples}),
    /Incomplete fresh Run durable work/u);
  assert.throws(() => parameterControl({...parameterReceipt, queryControl: {text: 'SELECT ? AS id', bindings: [1]}}),
    /Incomplete fresh Run durable work/u);
  assert.throws(() => parameterControl({...parameterReceipt, samples: [
    {...parameterReceipt.samples[0], materializedSha256: observation.payloadSha256}, ...parameterReceipt.samples.slice(1),
  ]}), /Incomplete fresh Run durable work/u);
});

test('published acceptance is manual and reuses pinned original RCs without building or publishing', t => {
  assert.deepEqual(Object.keys(publicWorkflow.on), ['workflow_dispatch']);
  const inputs = publicWorkflow.on.workflow_dispatch.inputs;
  assert.deepEqual(new Set(Object.keys(inputs)), new Set(['candidate_sha', 'candidate_run_id', 'candidate_run_attempt',
    'node_artifact_id', 'native_artifact_id', 'node_manifest_sha256', 'native_manifest_sha256',
    'candidate_version', 'reviewed_fixed_set']));
  const {candidate_version: candidateVersion, reviewed_fixed_set: reviewedFixedSet, ...originalInputs} = inputs;
  for (const input of Object.values(originalInputs)) {assert.equal(input.required, true); assert.equal(input.type, 'string');}
  assert.deepEqual(candidateVersion.options, ['0.0.2', '0.0.3']);
  assert.equal(candidateVersion.default, '0.0.2');
  assert.equal(reviewedFixedSet.required, false);
  assert.equal(publicWorkflow.permissions.actions, 'read'); assert.equal(publicWorkflow.permissions.contents, 'read');
  for (const [name, job] of Object.entries(publicWorkflow.jobs)) for (const step of job.steps) {
    if (isAction(step, 'checkout')) {
      assert.equal(step.with.ref, '${{ needs.candidate.outputs.sha }}');
      assert.equal(step.with['persist-credentials'], false);
    }
    assert(!/\b(?:npm publish|npm dist-tag|git push|moon build)\b|scripts\/(?:produce-native|build-runtime-packages|packed-client-packages)/u
      .test(step.run ?? ''), name);
    assert.notEqual(step.uses, './.github/actions/setup-toolchain', 'Public consumption has no compiler setup');
  }
  for (const [name, artifact] of [['node-public', 'node'], ['native-public', 'native']]) {
    const download = action(publicWorkflow.jobs[name], 'download-artifact');
    assert.equal(download.with['artifact-ids'], `\${{ needs.candidate.outputs.${artifact}-artifact-id }}`);
    assert.equal(download.with['run-id'], '${{ needs.candidate.outputs.run-id }}');
    assert.equal(download.with.repository, '${{ github.repository }}');
    assert.equal(download.with['github-token'], '${{ github.token }}');
    assert.equal(action(publicWorkflow.jobs[name], 'upload-artifact').if, 'always()');
  }
  assert.deepEqual(new Set(publicWorkflow.jobs['node-public'].strategy.matrix.node), new Set(['22.22.0', '24']));
  assert.deepEqual(new Set(publicWorkflow.jobs['node-public'].strategy.matrix.target), new Set(['linux-x64', 'darwin-arm64']));
  assert.deepEqual(new Set(publicWorkflow.jobs['native-public'].strategy.matrix.include.map(row => row.target)),
    new Set(['linux-x64-gnu', 'darwin-arm64']));
  assert.deepEqual(publicWorkflow.jobs['python-public'].strategy.matrix.include.map(row => row.target),
    ['linux-x64', 'darwin-arm64']);
  assert.equal(publicWorkflow.jobs['python-public'].if, "${{ needs.candidate.outputs.version == '0.0.3' }}");
  const node = calls(publicWorkflow.jobs['node-public'], 'test-package-release-readme.mjs');
  assert(node.run.includes('--public-registry "$MANIFEST_SHA256"'));
  assert.equal(node.env.MANIFEST_SHA256, '${{ needs.candidate.outputs.node-manifest-sha256 }}');
  const native = calls(publicWorkflow.jobs['native-public'], 'test-native-cli-public-install.mjs');
  assert(native.run.includes('"$MANIFEST_SHA256" "$RUNNER_TEMP/native-public-receipt.json"'));
  assert.equal(native.env.MANIFEST_SHA256, '${{ needs.candidate.outputs.native-manifest-sha256 }}');
  const python = calls(publicWorkflow.jobs['python-public'], 'test-python-release-install.mjs');
  for (const [name, step] of [['node', node], ['native', native], ['python', python]] as const) {
    const job = publicWorkflow.jobs[name + '-public'];
    const downloads = job.steps.filter(value => isAction(value, 'download-artifact'));
    const fixed = downloads.find(value => value.with['artifact-ids'] === '${{ needs.candidate.outputs.fixed-artifact-id }}');
    assert(fixed, 'Missing reviewed fixed-set download');
    assert.equal(fixed.with['run-id'], '${{ needs.candidate.outputs.fixed-run-id }}');
    assert.equal(fixed.with.repository, '${{ needs.candidate.outputs.fixed-repository }}');
    assert.equal(fixed.with.path, '${{ runner.temp }}/public-fixed-set');
    assert.equal(step.env.FIXED_SHA256, '${{ needs.candidate.outputs.fixed-manifest-sha256 }}');
    assert.equal(step.env.FIXED_TARGET, '${{ needs.candidate.outputs.fixed-' + name + '-target }}');
    assert(step.run.includes('"$RUNNER_TEMP/public-fixed-set" "$FIXED_SHA256"'));
  }
  const scratch = mkdtempSync(join(tmpdir(), 'actql-published-consumers-'));
  t.after(() => rmSync(scratch, {recursive: true, force: true}));
  const digest = 'd'.repeat(64), source = 'a'.repeat(40);
  writeFileSync(join(scratch, 'node'), '#!/bin/sh\nif [ "$1" = -p ]; then echo linux-x64; else printf "%s\\n" "$@"; fi\n',
    {mode: 0o700});
  writeFileSync(join(scratch, 'git'), '#!/bin/sh\nprintf "%s\\n" "$SOURCE_SHA"\n', {mode: 0o700});
  writeFileSync(join(scratch, 'python'), '#!/bin/sh\nprintf "%s\\n" "$RUNNER_TEMP/selected-python"\n', {mode: 0o700});
  const environment = {PATH: scratch + ':' + process.env.PATH, RUNNER_TEMP: scratch};
  for (const version of ['0.0.2', '0.0.3']) {
    const outputs = {sha: source, version, 'fixed-manifest-sha256': digest,
      'fixed-node-target': 'node', 'fixed-native-target': 'native', 'fixed-python-target': 'python',
      'node-manifest-sha256': 'b'.repeat(64), 'native-manifest-sha256': 'c'.repeat(64)};
    const context = {needs: {candidate: {outputs}}, matrix: {target: 'linux-x64'}};
    for (const [name, step] of [['node', node], ['native', native]] as const) {
      const invoked = run(step, context, environment);
      assert.equal(invoked.status, 0, invoked.stderr);
      const args = invoked.stdout.trimEnd().split('\n');
      if (version === '0.0.2') assert(!args.includes('--release-set'));
      else assert.deepEqual(args.slice(-5), ['--release-set', join(scratch, 'public-fixed-set'),
        digest, '--target', name]);
    }
    if (version === '0.0.3') {
      const invoked = run(python, context, environment);
      assert.equal(invoked.status, 0, invoked.stderr);
      assert.deepEqual(readFileSync(join(scratch, 'python-public-receipt.json'), 'utf8').trimEnd().split('\n'),
        ['scripts/test-python-release-install.mjs', join(scratch, 'public-fixed-set'), digest, 'python',
          join(scratch, 'selected-python'), join(scratch, 'python-public-consumer')]);
      assert.notEqual(run(python, {...context, matrix: {target: 'darwin-arm64'}}, environment).status, 0);
    }
  }
  const gate = publicWorkflow.jobs.pubcheck;
  assert.deepEqual(gate.needs, ['candidate', 'node-public', 'native-public', 'python-public']);
  for (const version of ['0.0.2', '0.0.3']) {
    const needs: WorkflowNeeds = Object.fromEntries(gate.needs.map(name => [name, {result: 'success'}]));
    needs.candidate.outputs = {version};
    if (version === '0.0.2') needs['python-public'].result = 'skipped';
    assert.equal(run(gate.steps[0], {needs}).status, 0);
    for (const name of gate.needs) {
      const failed = structuredClone(needs);
      failed[name].result = 'cancelled';
      assert.notEqual(run(gate.steps[0], {needs: failed}).status, 0);
    }
  }
});

test('the actual public metadata recipe rejects wrong source run artifacts and latest before emitting consumer inputs', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-public-metadata-contract-'));
  t.after(() => rmSync(root, {recursive: true}));
  const sha = 'a'.repeat(40), runId = '123', attempt = '2', repository = 'actql/actql';
  const base = `https://api.github.com/repos/${repository}`;
  const runUrl = `${base}/actions/runs/${runId}/attempts/${attempt}`;
  const urls = [`${base}/actions/artifacts/11`, `${base}/actions/artifacts/12`];
  const fixtures: ApiFixtures = {[runUrl]: {id: 123, run_attempt: 2, status: 'completed', conclusion: 'success', head_sha: sha,
    repository: {full_name: repository}, head_repository: {full_name: repository},
    path: '.github/workflows/release-candidate.yml', event: 'pull_request'}};
  for (const [index, kind] of ['node', 'native'].entries()) fixtures[urls[index]] = {id: 11 + index,
    name: `${kind === 'node' ? 'node-release-rc' : 'native-public-0.0.2'}-${sha}-${runId}-${attempt}`,
    workflow_run: {id: 123, head_sha: sha}, expired: false, size_in_bytes: 1234, digest: `sha256:${'d'.repeat(64)}`};
  const names = ['@actql/client-wire', '@actql/sdk', '@actql/local-node', '@actql/node',
    'actql', '@actql/cli-linux-x64-gnu', '@actql/cli-darwin-arm64'];
  const tags = names.map(name => `https://registry.npmjs.org/-/package/${encodeURIComponent(name)}/dist-tags`);
  for (const url of tags) fixtures[url] = {latest: '0.0.2'};
  const preload = join(root, 'fetch.cjs');
  writeFileSync(preload, `const fs=require('node:fs'),assert=require('node:assert/strict');
    const replies=JSON.parse(fs.readFileSync(process.env.FETCH_FIXTURE));
    globalThis.fetch=async(url,options)=>{assert(Object.hasOwn(replies,String(url)));
      if(String(url).startsWith('https://registry.npmjs.org/'))assert.equal(options.headers.authorization,undefined);
      else assert.equal(options.headers.authorization,'Bearer fixture-read-token');
      return new Response(JSON.stringify(replies[String(url)]),{status:200});};\n`);
  const step = scriptedStep(publicWorkflow.jobs.candidate.steps.find(value => value.env?.CANDIDATE_RUN_ID));
  const context = {inputs: {candidate_sha: sha, candidate_run_id: runId, candidate_run_attempt: attempt,
    node_artifact_id: '11', native_artifact_id: '12', node_manifest_sha256: 'b'.repeat(64),
    native_manifest_sha256: 'c'.repeat(64), candidate_version: '0.0.2', reviewed_fixed_set: ''},
    github: {token: 'fixture-read-token'}};
  const mutations: (null | ((value: ApiFixtures) => void))[] = [null, value => {value[runUrl].conclusion = 'failure';},
    value => {value[runUrl].head_sha = 'e'.repeat(40);}, value => {value[urls[0]].workflow_run!.id = 124;},
    value => {value[urls[1]].expired = true;}, value => {value[urls[0]].name += '-different-attempt';},
    value => {value[tags.at(-1)!].latest = '0.0.1';}];
  for (const [index, mutate] of mutations.entries()) {
    const directory = join(root, String(index)); mkdirSync(directory);
    const responses = structuredClone(fixtures); mutate?.(responses);
    const fixturePath = join(directory, 'responses.json'), output = join(directory, 'outputs');
    writeFileSync(fixturePath, JSON.stringify(responses)); writeFileSync(output, '');
    const result = run(step, context, {NODE_OPTIONS: `--require=${preload}`, FETCH_FIXTURE: fixturePath,
      RUNNER_TEMP: directory, GITHUB_OUTPUT: output, GITHUB_REPOSITORY: repository});
    assert.equal(result.error, undefined);
    if (mutate === null) {
      assert.equal(result.status, 0, result.stderr);
      const report: {sourceSha: string; latest: {name: string}[]} = JSON.parse(readFileSync(join(directory, 'public-inputs.json'), 'utf8'));
      assert.deepEqual(report.latest.map(row => row.name), names);
      assert.equal(report.sourceSha, sha); assert.match(readFileSync(output, 'utf8'), /node-artifact-id=11/u);
    } else {
      assert.notEqual(result.status, 0); assert.equal(readFileSync(output, 'utf8'), '');
      assert.equal(existsSync(join(directory, 'public-inputs.json')), false);
    }
  }
});

test('published v0.0.3 binds the approved producer attempt and all three original cohort digests', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-public-reviewed-set-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const source = 'a'.repeat(40), node = 'b'.repeat(64), native = 'c'.repeat(64);
  const hash = (bytes: string | Buffer) => createHash('sha256').update(bytes).digest('hex');
  const pair = '{"candidatePythonPair":true}\n', targets = {node: 'node', native: 'native', python: 'python'};
  const nodeNames = ['@actql/client-wire', '@actql/sdk', '@actql/local-node', '@actql/node'];
  const nativeNames = ['actql', '@actql/cli-linux-x64-gnu', '@actql/cli-darwin-arm64'];
  const upper = {schemaVersion: 'actql-release-set/0.1', release: {version: '0.0.3'}, acceptance: 'unaccepted',
    request: {source: {commit: source}, targets: Object.entries(targets).map(([kind, id]) => ({id,
      platforms: ['linux-x64' + (kind === 'native' ? '-gnu' : ''), 'darwin-arm64']}))},
    cohorts: [{targetId: 'node', kind: 'node-npm', sha256: node}, {targetId: 'native', kind: 'native-npm', sha256: native},
      {targetId: 'python', kind: 'python-wheel-pair', sha256: hash(pair)}],
    artifacts: [...nodeNames.map(name => ({targetId: 'node', name})), ...nativeNames.map(name => ({targetId: 'native', name}))]};
  const upperText = JSON.stringify(upper) + '\n';
  const approved = {repository: 'actql/release-authorization', workflow: '.github/workflows/reviewed-freeze.yml',
    workflowSha: 'f'.repeat(40), runId: '345', attempt: '4', jobId: '91', uploadStep: 'Upload reviewed fixed set',
    artifactId: '14', artifactName: 'reviewed-fixed-set', archiveSha256: 'd'.repeat(64),
    manifestSha256: hash(upperText), pythonPairArtifactId: '13', targets};
  const repo = 'actql/actql', api = 'https://api.github.com/repos/';
  const rc = api + repo, protectedApi = api + approved.repository;
  const rcRun = rc + '/actions/runs/123/attempts/2', fixedRun = protectedApi + '/actions/runs/345/attempts/4';
  const jobUrl = protectedApi + '/actions/jobs/91', fixedArtifact = protectedApi + '/actions/artifacts/14';
  const candidate = {id: 123, run_attempt: 2, status: 'completed', conclusion: 'success',
    head_sha: source, repository: {full_name: repo}, head_repository: {full_name: repo},
    path: '.github/workflows/release-candidate.yml', event: 'workflow_dispatch'};
  const upstream = {id: 345, run_attempt: 4, status: 'completed', conclusion: 'success', head_sha: approved.workflowSha,
    repository: {id: 12345, full_name: approved.repository}, head_repository: {full_name: approved.repository}, path: approved.workflow};
  const artifact = (id: number, name: string, run: number, head: string) => ({id, name, workflow_run: {id: run, head_sha: head},
    expired: false, size_in_bytes: 100, digest: 'sha256:' + approved.archiveSha256});
  const reviewed = {...artifact(14, approved.artifactName, 345, approved.workflowSha), created_at: '2026-11-27T00:01:10Z'};
  Object.assign(reviewed.workflow_run, {repository_id: 12345, head_repository_id: 12345});
  const responses: ApiFixtures = {[rcRun]: candidate, [fixedRun]: upstream, [fixedArtifact]: reviewed,
    [jobUrl]: {id: 91, run_id: 345, run_attempt: 4, head_sha: approved.workflowSha, status: 'completed', conclusion: 'success',
      steps: [{name: approved.uploadStep, status: 'completed', conclusion: 'success',
        started_at: '2026-11-27T00:01:00Z', completed_at: '2026-11-27T00:01:20Z'}]},
    ...Object.fromEntries(['node-release-rc-', 'native-public-0.0.3-', 'python-release-pair-'].map((prefix, index) => [
      rc + '/actions/artifacts/' + (11 + index), artifact(11 + index, prefix + source + '-123-2', 123, source),
    ]))};
  const registry = Object.fromEntries([...nodeNames, ...nativeNames].map(name =>
    [`https://registry.npmjs.org/-/package/${encodeURIComponent(name)}/dist-tags`, {latest: '0.0.3'}]));
  const preload = join(root, 'fetch.cjs');
  writeFileSync(preload, `const fs=require('node:fs'),assert=require('node:assert/strict');
    const replies=JSON.parse(fs.readFileSync(process.env.FETCH_FIXTURE));
    globalThis.fetch=async(url,options)=>{assert(Object.hasOwn(replies,String(url)),String(url));
      if(String(url).startsWith('https://registry.npmjs.org/'))assert.equal(options.headers.authorization,undefined);
      else assert.equal(options.headers.authorization,'Bearer fixture-read-token');
      return new Response(JSON.stringify(replies[String(url)]),{status:200});};\n`);
  const steps = publicWorkflow.jobs.candidate.steps;
  const verify = scriptedStep(steps.find(step => step.id === 'verify'));
  const bind = scriptedStep(steps.find(step => step.id === 'fixed'));
  const context = {inputs: {candidate_sha: source, candidate_run_id: '123', candidate_run_attempt: '2',
    node_artifact_id: '11', native_artifact_id: '12', node_manifest_sha256: node, native_manifest_sha256: native,
    candidate_version: '0.0.3', reviewed_fixed_set: JSON.stringify(approved)}, github: {token: 'fixture-read-token'}};
  const variants: (null | ((value: ApiFixtures) => void))[] = [null, value => {value[rcRun].event = 'pull_request';},
    value => {value[jobUrl].run_attempt = 1;}, value => {value[fixedRun].path = candidate.path;},
    value => {value[fixedArtifact].created_at = '2026-11-27T00:00:00Z';},
    value => {value[fixedArtifact].digest = 'sha256:' + '0'.repeat(64);},
    value => {value[rc + '/actions/artifacts/13'].name += '-another-attempt';}];
  for (const [index, mutate] of variants.entries()) {
    const scratch = join(root, String(index)); mkdirSync(scratch);
    const fixture = join(scratch, 'fixture.json'), outputs = join(scratch, 'outputs');
    writeFileSync(outputs, '');
    const replies = structuredClone(responses); mutate?.(replies);
    writeFileSync(fixture, JSON.stringify(replies));
    const env = {NODE_OPTIONS: `--require=${preload}`, FETCH_FIXTURE: fixture, RUNNER_TEMP: scratch,
      GITHUB_OUTPUT: outputs, GITHUB_REPOSITORY: repo};
    const result = run(verify, context, env);
    if (mutate) {
      assert.notEqual(result.status, 0);
      assert.equal(readFileSync(outputs, 'utf8'), '');
      assert.equal(existsSync(join(scratch, 'public-origin.json')), false);
      continue;
    }
    assert.equal(result.status, 0, result.stderr);
    assert.match(readFileSync(outputs, 'utf8'), /fixed-artifact-id=14/u);
    assert.equal(existsSync(join(scratch, 'public-inputs.json')), false);
    const bound = join(scratch, 'public-fixed-set'), paired = join(scratch, 'public-python-pair');
    mkdirSync(bound); mkdirSync(paired);
    writeFileSync(join(bound, 'release-set.json'), upperText);
    writeFileSync(join(paired, 'python-release-pair.json'), pair + ' ');
    assert.notEqual(run(bind, {}, env).status, 0);
    assert.equal(existsSync(join(scratch, 'public-inputs.json')), false);
    writeFileSync(join(paired, 'python-release-pair.json'), pair);
    writeFileSync(join(bound, 'release-set.json'), upperText + ' ');
    assert.notEqual(run(bind, {}, env).status, 0);
    writeFileSync(join(bound, 'release-set.json'), upperText);
    writeFileSync(fixture, JSON.stringify(registry));
    const success = run(bind, {}, env);
    assert.equal(success.status, 0, success.stderr);
    const admitted = JSON.parse(readFileSync(join(scratch, 'public-inputs.json'), 'utf8'));
    assert.equal(admitted.fixedManifestSha256, approved.manifestSha256);
    assert.equal(admitted.candidatePythonPairSha256, hash(pair));
    assert.equal(admitted.protectedOrigin.job.run_attempt, 4);
    const missing = structuredClone(context);
    missing.inputs.reviewed_fixed_set = '';
    assert.notEqual(run(verify, missing, env).status, 0);
  }
});
