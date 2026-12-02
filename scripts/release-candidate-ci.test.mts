import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test from 'node:test';
import {parse} from 'yaml';

type Step = {
  uses?: string;
  name?: string;
  id?: string;
  run?: string;
  if?: string;
  env: Record<string, string>;
  with: Record<string, string | boolean | number> & {name: string; path: string};
  'continue-on-error'?: boolean;
  'timeout-minutes'?: number;
};
type Job = {
  steps: Step[];
  if: string;
  needs: string[];
  env: Record<string, string>;
  outputs: Record<string, string>;
  permissions?: Record<string, string>;
  'timeout-minutes'?: string | number;
  strategy: {'fail-fast'?: boolean; matrix: {
    include: {target?: string; platform?: string; minutes?: number; runner?: string}[];
    target?: string[];
    node?: string[];
  }};
};
type Workflow = {jobs: Record<string, Job>; permissions: Record<string, string>; concurrency: {group: string}};
type WorkflowInput = {required: boolean; type: string; options?: string[]; default?: string};
type ContextValue = Context | string | number | boolean | undefined;
type Context = {readonly [name: string]: ContextValue};
type DependencyResult = {result: string | undefined; outputs?: Record<string, string>};

const workflow: Workflow & {on: {pull_request: {branches: string[]}}} = parse(readFileSync(new URL('../.github/workflows/release-candidate.yml', import.meta.url), 'utf8'));
const publicWorkflow: Workflow & {on: {workflow_dispatch: {inputs: Record<string, WorkflowInput>}}} = parse(readFileSync(new URL('../.github/workflows/release-public-check.yml', import.meta.url), 'utf8'));
const {jobs} = workflow;
const sourceRef = '${{ needs.source.outputs.sha }}';
const isAction = (step: Step, name: string) => step.uses?.startsWith(`actions/${name}@`);
const action = (job: Job, name: string) => job.steps.find(step => isAction(step, name))!;
const calls = (job: Job, path: string) => job.steps.find(step => step.run?.includes(`scripts/${path}`)) as Step & {run: string};
const render = (text: string, context: Context) => text.replace(/\$\{\{\s*(.*?)\s*\}\}/gu, (_, expression: string) => {
  if (expression === 'toJSON(needs)') return JSON.stringify(context.needs);
  const value = expression.split('||').map(path => path.trim().split('.')
    .reduce<ContextValue>((parent, key) => (parent as Context | undefined)?.[key], context)).find(value => Boolean(value));
  return value === undefined ? '' : String(value);
});
const run = (step: Step | undefined, context: Context, environment: NodeJS.ProcessEnv = {}, cwd?: string) => {
  assert.ok(step?.run);
  return spawnSync('bash', ['-e', '-o', 'pipefail', '-c', step.run], {
    encoding: 'utf8',
    timeout: 10000,
    ...(cwd ? {cwd} : {}),
    env: {...process.env, ...environment,
      ...Object.fromEntries(Object.entries(step.env ?? {}).map(([key, value]) => [key, render(value, context)]))},
  });
};

test('candidate source fixes PR head H and refuses invalid input without selecting event M', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-release-source-contract-'));
  t.after(() => rmSync(root, {recursive: true}));
  const step = jobs.source.steps.find(value => value.env?.CANDIDATE_SHA)!;
  assert.equal(step.env.CANDIDATE_SHA, '${{ github.event.pull_request.head.sha || github.sha }}');
  assert.equal(jobs.source.outputs.sha, '${{ steps.source.outputs.sha }}');
  assert.deepEqual(workflow.on.pull_request.branches, ['main']);
  assert.match(jobs.source.if, /startsWith\(github\.head_ref, 'release\/'\)/u);
  assert.match(jobs.source.if, /github\.event_name == 'workflow_dispatch'/u);
  const source = 'a'.repeat(40), merge = 'b'.repeat(40), output = join(root, 'outputs');
  const environment = {RUNNER_TEMP: root, GITHUB_OUTPUT: output, GITHUB_REPOSITORY: 'actql/actql',
    GITHUB_EVENT_NAME: 'pull_request', GITHUB_RUN_ID: '123', GITHUB_RUN_ATTEMPT: '2'};
  const result = run(step, {github: {event: {pull_request: {head: {sha: source}}}, sha: merge}}, environment);
  assert.equal(result.error, undefined); assert.equal(result.status, 0, result.stderr);
  assert.equal(readFileSync(output, 'utf8'), `sha=${source}\n`);
  const original = readFileSync(join(root, 'release-source.json'));
  assert.equal(JSON.parse(original.toString('utf8')).sourceSha, source); assert.equal(JSON.parse(original.toString('utf8')).eventSha, merge);
  writeFileSync(output, '');
  const refused = run(step, {github: {event: {pull_request: {head: {sha: 'invalid'}}}, sha: merge}}, environment);
  assert.notEqual(refused.status, 0); assert.equal(readFileSync(output, 'utf8'), '');
  assert.deepEqual(readFileSync(join(root, 'release-source.json')), original);
  const dispatched = run(step, {github: {event: {}, sha: merge}}, environment);
  assert.equal(dispatched.status, 0, dispatched.stderr);
  assert.equal(readFileSync(output, 'utf8'), `sha=${merge}\n`);
});

test('every builder and consumer checks out exact H with read-only credentials', () => {
  assert.equal(workflow.permissions.contents, 'read'); assert.equal(workflow.permissions.actions, 'read');
  for (const [name, job] of Object.entries(jobs)) {
    for (const permission of Object.values(job.permissions ?? {})) assert.notEqual(permission, 'write', name);
    for (const step of job.steps ?? []) {
      assert.equal(step['continue-on-error'], undefined, name);
      if (isAction(step, 'checkout')) {
        assert.equal(step.with.ref, name === 'source' ? '${{ steps.source.outputs.sha }}' : sourceRef, name);
        assert.equal(step.with['persist-credentials'], false, name);
      }
      assert(!/\b(?:npm publish|npm dist-tag|git push|gh release create)\b/u.test(step.run ?? ''), name);
    }
  }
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
  const published = action(producer, 'upload-artifact').with.path;
  const publicPaths = render(published, {needs: {source: {outputs: {'package-version': '0.0.2'}}}})
    .split('\n').filter(path => path.endsWith('-0.0.2.tgz'));
  assert.deepEqual(new Set(publicPaths.map(path => path.split('/').at(-1))), new Set([
    'actql-client-wire-0.0.2.tgz', 'actql-sdk-0.0.2.tgz', 'actql-local-node-0.0.2.tgz', 'actql-node-0.0.2.tgz']));
  assert.equal(action(consumer, 'download-artifact').with['artifact-ids'], '${{ needs.node-packages.outputs.artifact-id }}');
  assert.deepEqual(new Set(consumer.strategy.matrix.target), new Set(['linux-x64', 'darwin-arm64']));
  assert.deepEqual(new Set(consumer.strategy.matrix.node), new Set(['22.22.0', '24']));
  assert.equal(consumer.strategy['fail-fast'], false);
  assert(calls(consumer, 'test-package-release-readme.mjs'));
  assert(!consumer.steps.some(step => step.uses === './.github/actions/setup-toolchain'));
  assert(!consumer.steps.some(step => /\bmoon\b|scripts\/(?:build-runtime-packages|packed-client-packages|produce-native)/u.test(step.run ?? '')));
  assert.equal(action(consumer, 'upload-artifact').if, 'always()');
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
  assert.equal(installed.strategy.matrix.include.find(row => row.platform === 'linux-x64-gnu')!.minutes, 60);
  assert.equal(installed.strategy.matrix.include.find(row => row.platform === 'darwin-arm64')!.minutes, 65);
  const evidence = action(installed, 'upload-artifact'); assert.equal(evidence.if, 'always()');
  assert(evidence.with.path.includes('/tmp/actql-native-mock-install-*/commands.json'));
  assert(evidence.with.path.includes('native-installed/release/*.json'));
});

test('both Native RC producers consume the verified Model role from the selected source', t => {
  const job = jobs['native-production'];
  const preparation = calls(job, 'prepare-native-resident-http-component.py');
  const retention = job.steps.find(step => step.run?.includes('model-http/component/build.json'))!;
  const shell = [
    'sudo() { :; }',
    'realpath() { printf "%s\\n" "$1"; }',
    'test() { if [ "$*" = "-x /usr/bin/clang-19" ]; then return 0; fi; builtin test "$@"; }',
    'python3() { if [ "$1" = -c ]; then printf "/tools/%s\\n" "$3"; else printf "%s\\n" "$@"; fi; }',
    'node() { if [ "$1" = -p ]; then printf "linux/x64\\n"; else printf "%s\\n" "$@"; fi; }',
  ].join('\n');
  const scripted = (step: Step, env: NodeJS.ProcessEnv) => spawnSync('bash', ['-eo', 'pipefail', '-c', shell + '\n' + step.run], {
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
    const env = {SELECTED_SOURCE: source, SELECTED_PLATFORM: platform, RUNNER_TEMP: root,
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
    step.with['artifact-ids'] === '${{ needs.node-packages.outputs.artifact-id }}')!;
  assert(installed.steps.indexOf(id) < installed.steps.indexOf(download));
  assert(installed.steps.indexOf(download) < installed.steps.indexOf(binding));
  assert(installed.steps.indexOf(binding) < installed.steps.indexOf(calls(installed, 'test-native-cli-mock-install.mjs')));
  const originalInputs = action(jobs['node-packages'], 'upload-artifact').with.path;
  assert(originalInputs.includes('/node-release-rc/development/packed-client-packages.json'));
  for (const role of ['client-wire', 'sdk', 'local-node', 'node']) {
    assert(render(originalInputs, {needs: {source: {outputs: {'package-version': '0.0.2'}}}})
      .includes(`/node-release-rc/actql-${role}-0.0.2.tgz`));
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
  for (const [name, job] of ['node-check', 'native-check', 'release-check'].map<[string, Job]>(name => [name, jobs[name]])
    .concat([['pubcheck', publicWorkflow.jobs.pubcheck]])) {
    assert.match(job.if, /always\(\)/u);
    const step = job.steps.find(value => value.run);
    const needs: Record<string, DependencyResult> =
      Object.fromEntries(job.needs.map(dependency => [dependency, {result: 'success'}]));
    if (name === 'release-check') needs.source.outputs = {'package-version': '0.0.3'};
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

test('the actual RC version step keeps legacy acceptance and requires the fixed v0.0.3 pair before release construction', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-release-versioned-source-'));
  t.after(() => rmSync(root, {recursive: true}));
  const source = 'b'.repeat(40);
  const version = jobs.source.steps.find(value => value.id === 'version');
  const outputs = join(root, 'outputs'), bin = join(root, 'bin');
  mkdirSync(bin); mkdirSync(join(root, 'scripts')); mkdirSync(join(root, 'release', '0.0.3'), {recursive: true});
  writeFileSync(join(bin, 'git'), `#!/bin/sh\nprintf '%s\\n' '${source}'\n`, {mode: 0o700});
  writeFileSync(join(root, 'scripts', 'release-version.mts'), readFileSync(new URL('./release-version.mts', import.meta.url)));
  const env = {GITHUB_OUTPUT: outputs, PATH: [bin, dirname(process.execPath), process.env.PATH].join(':')};
  const set = (selected: string, tag: string, packageVersion = selected) => {
    const cohort = {packageVersion: selected, registry: 'https://registry.npmjs.org/', access: 'public', tag};
    writeFileSync(join(root, 'package.json'), JSON.stringify({version: packageVersion}));
    writeFileSync(join(root, 'release', 'client-cohort.json'), JSON.stringify(cohort));
    writeFileSync(join(root, 'release', '0.0.3', 'node-cohort.json'), JSON.stringify(cohort));
    writeFileSync(join(root, 'release', '0.0.3', 'native-cli-cohort.json'), JSON.stringify(cohort));
  };
  const call = (event: string, pair = '', eventSource = source) => {
    writeFileSync(outputs, '');
    const result = run(version, {steps: {source: {outputs: {sha: source}}}, inputs: {'python-wheel-cohort': pair}},
      {...env, GITHUB_EVENT_NAME: event, GITHUB_SHA: eventSource}, root);
    return {result, selected: readFileSync(outputs, 'utf8')};
  };
  function accepts(event: string, pair: string, expected: RegExp) {
    const {result, selected} = call(event, pair);
    assert.equal(result.status, 0, result.stderr);
    assert.match(selected, expected);
  }
  function refuses(event: string, pair: string, error: RegExp, eventSource = source) {
    const {result, selected} = call(event, pair, eventSource);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, error);
    assert.equal(selected, '');
  }
  set('0.0.2', 'latest', '0.0.1');
  accepts('workflow_dispatch', '', /^package-version=0\.0\.2\nmode=acceptance\nnpm-tag=latest\n$/u);
  refuses('workflow_dispatch', '{}', /paired Python release input is for v0.0.3/u);
  set('0.0.3', 'verified-rc');
  accepts('pull_request', '', /mode=preparation/u);
  accepts('workflow_dispatch', '{}', /mode=acceptance/u);
  refuses('pull_request', '{}', /only prepares/u);
  refuses('workflow_dispatch', '', /Both same-source ordinary Python wheel artifacts/u);
  refuses('workflow_dispatch', '{}', /Select the fixed candidate source ref/u, 'c'.repeat(40));
  set('0.0.3', 'latest');
  refuses('workflow_dispatch', '{}', /reviewed staging tag/u);
  set('0.0.3', 'verified-rc', '0.0.1');
  refuses('workflow_dispatch', '{}', /versions differ/u);
  for (const job of [jobs['node-native'], jobs['native-production'], jobs['python-ordinary']])
    assert.match(job.if, /needs\.source\.outputs\.mode == 'acceptance'/u);
});

test('the actual Node README route binds the selected version and archive before using the locked transport', t => {
  const job = jobs['node-readme'], readme = calls(job, 'test-package-release-readme.mjs');
  const bind = job.steps.find(step => step.name === 'Bind the consumer to the original release manifest');
  assert.ok(bind);
  const version = '${{ needs.source.outputs.package-version }}';
  assert.equal(bind.env.PACKAGE_VERSION, version);
  assert.equal(readme.env.ACTQL_EXPECTED_RC_NODE_VERSION, version);
  assert(job.steps.indexOf(bind) < job.steps.indexOf(readme));
  assert.match(readme.run, /prepare-packed-client-install-cache\.mjs[^\n]*\nnode scripts\/test-package-release-readme\.mjs/u);
  const root = mkdtempSync(join(tmpdir(), 'actql-readme-current-ingress-'));
  t.after(() => rmSync(root, {recursive: true}));
  const selected = 'a'.repeat(40), directory = join(root, 'node-release-input', 'node-release-rc');
  mkdirSync(directory, {recursive: true});
  for (const [sourceSha, wanted, produced, wrongDigest] of [[selected, '0.0.2', '0.0.2', false],
    [selected, '0.0.3', '0.0.3', false], [selected, '0.0.3', '0.0.2', false],
    ['b'.repeat(40), '0.0.3', '0.0.3', false], [selected, '0.0.3', '0.0.3', true]]) {
    const bytes = Buffer.from(JSON.stringify({sourceSha, cohort: {packageVersion: produced}}));
    const digest = wrongDigest ? 'c'.repeat(64) : createHash('sha256').update(bytes).digest('hex');
    writeFileSync(join(directory, 'release.json'), bytes);
    const actual = run(bind, {needs: {source: {outputs: {sha: selected, 'package-version': wanted}},
      'node-packages': {outputs: {'manifest-sha256': digest}}}}, {RUNNER_TEMP: root});
    assert.equal(actual.status === 0, sourceSha === selected && wanted === produced && !wrongDigest, actual.stderr);
  }
});

test('the actual paired RC consumer selects only its bound platform archive and the Gate B aggregate uses separate artifacts', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-release-pair-selection-'));
  t.after(() => rmSync(root, {recursive: true}));
  const python = jobs['python-ordinary'];
  const extract = calls(python, 'ordinary-operation-packages.mjs extract-python-wheel-pair-member');
  assert.deepEqual(python.strategy.matrix.include.map(row => row.platform), ['linux-x64', 'darwin-arm64']);
  assert.equal(action(python, 'download-artifact').with['artifact-ids'], '${{ needs.source.outputs.python-producers-artifact }}');
  assert(python.steps.indexOf(extract) < python.steps.indexOf(calls(python, 'ordinary-python-consumer.py')));
  const preflight = calls(python, 'python-release-cold-archive.mjs preflight');
  const retained = action(python, 'upload-artifact');
  const retrieveCompanions = python.steps.find(step => step.name === 'Retrieve the two original RC companion archives');
  assert.ok(retrieveCompanions);
  const stage = calls(python, 'python-release-cold-archive.mjs stage-parity');
  assert(python.steps.indexOf(preflight) < python.steps.indexOf(retrieveCompanions));
  assert(python.steps.indexOf(retrieveCompanions) < python.steps.indexOf(stage));
  for (const family of ['NODE', 'NATIVE']) {
    const needs = family.toLowerCase() + '-packages';
    assert.equal(retrieveCompanions.env[family + '_ARTIFACT_ID'], `${'$'}{{ needs.${needs}.outputs.artifact-id }}`);
    assert.equal(stage.env[family + '_ARTIFACT_DIGEST'], `${'$'}{{ needs.${needs}.outputs.artifact-digest }}`);
    assert.equal(stage.env[family + '_MANIFEST_SHA256'], `${'$'}{{ needs.${needs}.outputs.manifest-sha256 }}`);
  }

  assert(python.steps.indexOf(calls(python, 'ordinary-python-consumer.py')) < python.steps.indexOf(preflight));
  const parity = calls(python, 'ordinary-consumer-parity.mjs');
  const controls = calls(python, 'python-release-cold-archive.mjs start-controls');
  assert(python.steps.indexOf(stage) < python.steps.indexOf(parity));
  assert(python.steps.indexOf(parity) < python.steps.indexOf(controls));
  assert(python.steps.indexOf(controls) < python.steps.indexOf(retained));
  assert.match(parity.run, /prepare-packed-client-install-cache[.]mjs[^]*ordinary-consumer-parity[.]mjs[^]*--release-parity/u);
  assert(retained.with.path.includes('/public-parity/release-parity.json'));
  assert.doesNotMatch(retained.with.path, /public-parity\/(?:receipt|workloads)/u);
  assert.equal(preflight['timeout-minutes'], 5);
  assert.match(retained.with.name, /^python-release-install-/u);
  assert.equal(retained.if, '${{ !cancelled() }}');
  for (const member of ['packages/acceptance.json', 'packages/pip-report.json', 'consumer/pip-report.json',
    'packages/sync-cancellation-initial.stdout', 'packages/sync-cancellation-resume.stdout',
    'packages/async-cancellation-initial.stdout', 'packages/async-cancellation-resume.stdout',
    'parity-stage-result.json', 'parity-stage/custody.json', 'parity-stage/staging.json',
    'parity-stage/node/release.json', 'parity-stage/native/release.json',
    'public-short-result.json', 'public-short/active-operation.txt', 'public-short/*/*.command.json',
    'sqlite-control-start-result.json', 'sqlite-status-control-result.json', 'sqlite-warm-status-policy-result.json',
    'sqlite-warm-result-policy-result.json', 'sqlite-controls/collection-start.json',
    'sqlite-controls/warm-status/canonical-status-control.json', 'sqlite-controls/warm-status/control-child.json',
    'sqlite-controls/warm-status/control.command.json', 'sqlite-controls/warm-status/control.stdout',
    'sqlite-controls/warm-status/control.stderr', 'sqlite-controls/warm-status/policy.json',
    'sqlite-controls/warm-result/policy.json']) {
    assert(retained.with.path.includes(member), member);
  }
  assert.doesNotMatch(retained.with.path, /sqlite-controls.*(?:installation|sqlite3|[*])/u);
  const gateEvidence = python.steps.find(step => isAction(step,'upload-artifact') &&
    step.with.name.startsWith('python-release-rc-'));
  assert(gateEvidence);
  for (const file of ['canonical-status-control.json','control-child.json','control.command.json','control.stdout','control.stderr']) {
    assert(gateEvidence.with.path.includes('/sqlite-controls/warm-status/' + file),file);
  }
  assert.doesNotMatch(gateEvidence.with.path, /sqlite-controls[/]warm-status.*(?:installation|sqlite3|[*])/u);
  const combined = jobs['release-check'];
  const gateArchives = combined.steps.filter(step => isAction(step, 'download-artifact'));
  assert.equal(gateArchives.length, 2);
  assert(gateArchives.every(step => /needs\.source\.outputs\.package-version == '0.0.3'/u.test(step.if ?? '')));
  assert(gateArchives.every(step => /^python-release-rc-/.test(step.with.name)));
  const verifyPair = calls(combined, 'python-release-candidate.mjs verify-pair');
  assert(gateArchives.every(step => combined.steps.indexOf(step) < combined.steps.indexOf(verifyPair)));
  assert.equal(verifyPair.env.PRODUCERS_SHA256, '${{ needs.source.outputs.python-producers-sha256 }}');
  for (const family of ['NODE','NATIVE']) {
    const needs = family.toLowerCase() + '-packages';
    assert.equal(verifyPair.env[family+'_ARTIFACT_ID'], `${'$'}{{ needs.${needs}.outputs.artifact-id }}`);
    assert.equal(verifyPair.env[family+'_ARTIFACT_DIGEST'], `${'$'}{{ needs.${needs}.outputs.artifact-digest }}`);
    assert.equal(verifyPair.env[family+'_MANIFEST_SHA256'], `${'$'}{{ needs.${needs}.outputs.manifest-sha256 }}`);
  }
  assert.equal(verifyPair.env.PYTHON_WHEEL_COHORT, undefined);
  assert.match(verifyPair.run, /node scripts\/python-release-cold-archive\.mjs verify-pair[^]*"\$PRODUCERS_SHA256"[^]*node scripts\/python-release-candidate\.mjs verify-pair/u);
  assert.match(action(combined, 'upload-artifact').with.path, /python-release-cold-originals\.json/u);
  const gateCheck = combined.steps.find(step => step.run);
  const needs: Record<string, DependencyResult> =
    Object.fromEntries(combined.needs.map(name => [name, {result: 'success'}]));
  needs['python-ordinary'].result = 'skipped';
  needs.source.outputs = {'package-version': '0.0.2'};
  assert.equal(run(gateCheck, {needs}).status, 0);
  needs.source.outputs['package-version'] = '0.0.3';
  assert.notEqual(run(gateCheck, {needs}).status, 0);
  needs['python-ordinary'].result = 'success';
  delete needs.source.outputs['package-version'];
  assert.notEqual(run(gateCheck, {needs}).status, 0);

  const source = 'b'.repeat(40), rc = join(root, 'python-rc'), bin = join(root, 'bin');
  mkdirSync(rc); mkdirSync(bin); mkdirSync(join(root, 'scripts'));
  const evidence = join(rc, 'python-wheel-producers.json');
  const requests = join(root, 'requests'), argumentsLog = join(root, 'arguments.json');
  writeFileSync(join(bin, 'gh'), '#!/bin/sh\nprintf "%s\\n" "$@" >> "$REQUEST_LOG"\nprintf "original-archive"\n', {mode: 0o700});
  writeFileSync(join(root, 'scripts', 'ordinary-operation-packages.mjs'),
    "import {writeFileSync} from 'node:fs'; writeFileSync(process.env.ARGUMENTS_LOG, JSON.stringify(process.argv.slice(2))); console.log('{}');\n");
  const producers = [{platform: 'linux-x64', artifactId: '11'}, {platform: 'darwin-arm64', artifactId: '12'}];
  const original = Buffer.from(JSON.stringify({sourceSha: source, producers}));
  const goodSha = createHash('sha256').update(original).digest('hex');
  const env = {RUNNER_TEMP: root, GITHUB_REPOSITORY: 'actql/actql', SELECTED_SOURCE: source, SELECTED_VERSION: '0.0.3',
    PATH: [bin, dirname(process.execPath), process.env.PATH].join(':'), REQUEST_LOG: requests, ARGUMENTS_LOG: argumentsLog};
  for (const producer of producers) {
    writeFileSync(requests, ''); writeFileSync(evidence, original);
    const result = run(extract, {}, {...env, SELECTED_PLATFORM: producer.platform, PRODUCERS_SHA256: goodSha}, root);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(readFileSync(requests, 'utf8'), `api\n/repos/actql/actql/actions/artifacts/${producer.artifactId}/zip\n`);
    assert.equal(readFileSync(join(rc, 'wheels.zip'), 'utf8'), 'original-archive');
    assert.deepEqual(JSON.parse(readFileSync(argumentsLog, 'utf8')),
      ['extract-python-wheel-pair-member', source, producer.platform, '0.0.3',
        evidence, goodSha, join(rc, 'wheels.zip'), join(rc, 'packages')]);
  }
  writeFileSync(requests, ''); writeFileSync(evidence, Buffer.concat([original, Buffer.from(' ')]));
  assert.notEqual(run(extract, {}, {...env, SELECTED_PLATFORM: 'linux-x64', PRODUCERS_SHA256: goodSha}, root).status, 0);
  assert.equal(readFileSync(requests, 'utf8'), '');

  writeFileSync(join(bin, 'git'), `#!/bin/sh\nprintf '%s\n' '${source}'\n`, {mode: 0o700});
  writeFileSync(join(bin, 'npm'), '#!/bin/sh\ntest "$1" = ci\n', {mode: 0o700});
  const trace = join(root,'verify-order.jsonl');
  for (const script of ['python-release-cold-archive','python-release-candidate']) {
    writeFileSync(join(root, 'scripts', script + '.mjs'), `
      import {appendFileSync} from 'node:fs';
      appendFileSync(process.env.VERIFY_TRACE, JSON.stringify(['${script}', ...process.argv.slice(2)]) + '\\n');
      if ('${script}' === 'python-release-cold-archive' && process.env.REFUSE_COLD === '1') process.exit(1);
      console.log('{}');`);
  }
  const short = run(preflight, {}, {...env,SELECTED_PLATFORM:'darwin-arm64',PRODUCERS_SHA256:goodSha,VERIFY_TRACE:trace},root);
  assert.equal(short.status,0,short.stderr);
  assert.deepEqual(JSON.parse(readFileSync(trace,'utf8')),
    ['python-release-cold-archive','preflight',rc,source,goodSha,'darwin-arm64']);
  assert(existsSync(join(rc,'public-short-result.json')));
  writeFileSync(trace,'');
  needs.source.outputs = {sha:source,'package-version':'0.0.3','python-producers-sha256':goodSha};
  needs['node-packages'].outputs = {'artifact-id':'13','artifact-digest':'a'.repeat(64),'manifest-sha256':'7'.repeat(64)};
  needs['native-packages'].outputs = {'artifact-id':'14','artifact-digest':'b'.repeat(64),'manifest-sha256':'8'.repeat(64)};
  const tested = {needs,inputs:{'python-wheel-cohort':'{}'}};
  const nativePin = needs['native-packages'].outputs;
  const selectedNativeArtifact = nativePin['artifact-id'];
  nativePin['artifact-id'] = '13';
  assert.notEqual(run(retrieveCompanions,tested,env,root).status,0);
  assert.equal(readFileSync(requests,'utf8'),'');
  nativePin['artifact-id'] = selectedNativeArtifact;
  const companion = run(retrieveCompanions,tested,env,root);
  assert.equal(companion.status,0,companion.stderr);
  assert.equal(readFileSync(requests,'utf8'), 'api\n/repos/actql/actql/actions/artifacts/13/zip\napi\n/repos/actql/actql/actions/artifacts/14/zip\n');
  for (const archive of ['node-release.zip','native-release.zip'])
    assert.equal(readFileSync(join(rc,archive),'utf8'),'original-archive');
  const staged = run(stage,tested,{...env,SELECTED_PLATFORM:'darwin-arm64',PRODUCERS_SHA256:goodSha,VERIFY_TRACE:trace},root);
  assert.equal(staged.status,0,staged.stderr);
  assert.deepEqual(JSON.parse(readFileSync(trace,'utf8')),
    ['python-release-cold-archive','stage-parity',rc,source,goodSha,'darwin-arm64']);
  const stagedEvidence = join(rc,'parity-stage-result.json');
  assert(existsSync(stagedEvidence));
  for (const script of ['prepare-packed-client-install-cache','ordinary-consumer-parity']) {
    writeFileSync(join(root,'scripts',script+'.mjs'),`
      import {appendFileSync} from 'node:fs';
      appendFileSync(process.env.VERIFY_TRACE, JSON.stringify(['${script}', ...process.argv.slice(2),
        process.env.ACTQL_TEST_NPM_CACHE]) + String.fromCharCode(10));`);
  }
  writeFileSync(trace,'');
  const scope = {...env,VERIFY_TRACE:trace};
  assert.notEqual(run(parity,tested,scope,root).status,0);
  assert.equal(readFileSync(trace,'utf8'),'');
  const pin = '4'.repeat(64), cache = join(root,'python-rc-parity-transport-cache');
  writeFileSync(stagedEvidence,JSON.stringify({custodySha256:pin}));
  const parityResult = run(parity,tested,scope,root);
  assert.equal(parityResult.status,0,parityResult.stderr);
  assert.deepEqual(readFileSync(trace,'utf8').trim().split('\n').map(line => JSON.parse(line)),
    [['prepare-packed-client-install-cache',cache,cache],
      ['ordinary-consumer-parity',source,join(rc,'parity-stage/staging.json'),pin,join(rc,'public-parity'),'--release-parity',cache]]);
  writeFileSync(trace,'');
  const verifyEnv = {...env,VERIFY_TRACE:trace};
  const originals = ['python-release-cold-archive','verify-pair',join(root,'python-release-pair'),source,goodSha];
  const forwarded = ['python-release-candidate','verify-pair',join(root,'python-release-pair'),source,'0.0.3',
    goodSha];
  const rejected = run(verifyPair,tested,{...verifyEnv,REFUSE_COLD:'1'},root);
  assert.equal(rejected.status,1,rejected.stderr);
  const steps = () => readFileSync(trace,'utf8').trim().split('\n').map(line => JSON.parse(line));
  assert.deepEqual(steps(),[originals]);
  assert(!existsSync(join(root,'python-release-pair.json')));
  writeFileSync(trace,'');
  const accepted = run(verifyPair,tested,{...verifyEnv,REFUSE_COLD:'0'},root);
  assert.equal(accepted.status,0,accepted.stderr);
  assert.deepEqual(steps(),[originals,forwarded]);
});

test('the retained Python control step uses the selected install and stops on an unbound start or failed control', t => {
  const step = calls(jobs['python-ordinary'], 'python-release-cold-archive.mjs start-controls');
  assert.match(jobs['python-ordinary'].if, /package-version == '0[.]0[.]3' && needs[.]source[.]outputs[.]mode == 'acceptance'/u);
  assert.doesNotMatch(step.run, /freeze-controls| collect | seal |npm |pip /u);
  const root = mkdtempSync(join(tmpdir(), 'actql retained-control-step-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  mkdirSync(join(root, 'scripts'));
  mkdirSync(join(root, 'python-rc'));
  writeFileSync(join(root, 'scripts', 'python-release-cold-archive.mjs'), `
    import {appendFileSync} from 'node:fs';
    const args = process.argv.slice(2);
    appendFileSync(process.env.LAUNCHES, JSON.stringify(args) + '\\n');
    const [command, ...selected] = args;
    if (command === 'start-controls') console.log(JSON.stringify({startSha256: process.env.START_SHA}));
    else if (command === process.env.FAILED_COMMAND) process.exit(1);
    else console.log(JSON.stringify({selected}));
  `);
  const source = 'a'.repeat(40), pin = 'b'.repeat(64), start = 'c'.repeat(64);
  const rc = join(root, 'python-rc'), launches = join(root, 'launches.jsonl');
  const environment = {RUNNER_TEMP: root, SELECTED_SOURCE: source, PRODUCERS_SHA256: pin, LAUNCHES: launches,
    PATH: [dirname(process.execPath), process.env.PATH].join(':')};
  for (const platform of ['linux-x64', 'darwin-arm64']) {
    const selection = [rc, source, pin, platform];
    const runControls = (startSha: string, failed = '') => {
      writeFileSync(launches, '');
      const result = run(step, {}, {...environment, SELECTED_PLATFORM: platform, START_SHA: startSha, FAILED_COMMAND: failed}, root);
      assert.equal(result.error, undefined);
      return {result, invoked: readFileSync(launches,'utf8').trim().split('\n').map(line => JSON.parse(line))};
    };
    const accepted = runControls(start);
    assert.equal(accepted.result.status, 0, accepted.result.stderr);
    assert.deepEqual(accepted.invoked, [['start-controls', ...selection], ['status-control', ...selection, start],
      ['retained-policy', ...selection, 'warm-status', start], ['retained-policy', ...selection, 'warm-result', start]]);
    const unbound = runControls('invalid');
    assert.notEqual(unbound.result.status, 0);
    assert.deepEqual(unbound.invoked, accepted.invoked.slice(0, 1));
    const failed = runControls(start, 'status-control');
    assert.notEqual(failed.result.status, 0);
    assert.deepEqual(failed.invoked, accepted.invoked.slice(0, 2));
  }
});

test('the ordinary Python RC freezes accepted controls before collection and seals only the completed assessment', t => {
  const ordinary = jobs['python-ordinary'];
  const boundary = calls(ordinary, 'python-release-cold-archive.mjs boundary');
  const transport = calls(ordinary, 'python-release-cold-archive.mjs transport');
  const history = calls(ordinary, 'python-release-cold-archive.mjs saved-run-history');
  const freeze = calls(ordinary, 'operation-performance.mjs --freeze-python-sqlite-profile');
  const measure = calls(ordinary, 'python-release-cold-archive.mjs collect');
  const seal = calls(ordinary, 'python-release-cold-archive.mjs seal');
  const installUpload = action(ordinary, 'upload-artifact');
  const formalUpload = ordinary.steps.find(step => isAction(step, 'upload-artifact') && step.with.name.startsWith('python-release-rc-'));
  assert.ok(formalUpload);
  assert(ordinary.steps.indexOf(calls(ordinary, 'python-release-cold-archive.mjs start-controls')) < ordinary.steps.indexOf(boundary));
  assert(ordinary.steps.indexOf(boundary) < ordinary.steps.indexOf(transport));
  assert(ordinary.steps.indexOf(transport) < ordinary.steps.indexOf(history));
  assert(ordinary.steps.indexOf(history) < ordinary.steps.indexOf(freeze));
  assert.match(boundary.run,/for operation in cold-existing warm-select warm-result; do[^]*"\$SELECTED_SOURCE" "\$PRODUCERS_SHA256" "\$SELECTED_PLATFORM" "\$operation"/u);
  assert.match(transport.run,/for diagnostic in journal-row-transport public-saved-stream; do[^]*"\$SELECTED_SOURCE" "\$PRODUCERS_SHA256" "\$SELECTED_PLATFORM" "\$diagnostic"/u);
  assert(ordinary.steps.indexOf(freeze) < ordinary.steps.indexOf(measure));
  assert(ordinary.steps.indexOf(measure) < ordinary.steps.indexOf(seal));
  assert(ordinary.steps.indexOf(seal) < ordinary.steps.indexOf(installUpload));
  assert(ordinary.steps.indexOf(installUpload) < ordinary.steps.indexOf(formalUpload));
  for (const step of [freeze,measure,seal,formalUpload]) assert.equal(step.if,undefined);
  assert.equal(formalUpload.with.name,'python-release-rc-${{ needs.source.outputs.sha }}-${{ github.run_id }}-${{ github.run_attempt }}-${{ matrix.platform }}');
  for (const member of ['cold-originals.json','assessment.json','sqlite-controls/*/physical-owner-replay.json',
    'measurements/*/0-samples.jsonl','measurements/*/*-config.json','diagnostic-public-saved-stream/observation.json']) {
    assert(formalUpload.with.path.includes(member),member);
  }
  assert.doesNotMatch(formalUpload.with.path,/\/venv\b|\.sqlite3\b|\/wheels\//u);
  assert.match(installUpload.with.path,/first-failed-operation[.]txt/u);
  for (const name of ['publication-reply-loss','saved-continuation']) {
    assert(installUpload.with.path.includes('diagnostic-' + name + '/' + name + '.command.json'));
  }

  const root = mkdtempSync(join(tmpdir(),'actql ordinary-gate-b-'));
  t.after(() => rmSync(root,{recursive:true,force:true}));
  const rc = join(root,'python-rc'), scripts = join(root,'scripts'), outputs = join(root,'outputs');
  const launches = join(root,'launches.jsonl'), stage = join(rc,'parity-stage','staging.json');
  const sqlite = join(rc,'sqlite-controls'), profile = join(rc,'sqlite-profile.json');
  const start = join(sqlite,'collection-start.json'), operations = ['cold-existing','warm-select','warm-result'];
  const names = ['reopen','publication-reply-loss','saved-continuation'];
  for (const directory of [scripts,sqlite,dirname(stage),...names.map(name => join(rc,'diagnostic-'+name))]) {
    mkdirSync(directory,{recursive:true});
  }
  writeFileSync(start,'original collection start');
  writeFileSync(stage,'original authenticated stage');
  const fixture = `
    import {appendFileSync,mkdirSync,writeFileSync} from 'node:fs';
    import {join} from 'node:path';
    const args = process.argv.slice(2);
    appendFileSync(process.env.LAUNCHES,JSON.stringify(args)+'\\n');
    const [entry,root] = args;
    const output = args[args.indexOf('--output') + 1];
    if (entry === 'boundary' && args.at(-1) === process.env.BOUNDARY_FAILURE) process.exit(1);
    if (entry === 'transport' && args.at(-1) === process.env.TRANSPORT_FAILURE) process.exit(1);
    if (entry === 'saved-run-history') process.exit(Number(process.env.HISTORY_FAILURE ?? 0));
    if (entry === '--freeze-python-sqlite-profile') {
      writeFileSync(output,'original profile');
      process.exit(Number(process.env.PROFILE_FAILURE));
    }
    if (entry === 'collect') {
      for (const operation of ${JSON.stringify(operations)}) mkdirSync(join(root,'measurements',operation),{recursive:true});
      console.log(JSON.stringify({operations:${JSON.stringify(operations)},firstFailed:process.env.COLLECTION_FAILURE === '1' ? 'warm-result' : null}));
      process.exit(Number(process.env.COLLECTION_FAILURE));
    }
    if (entry === '--python-release') writeFileSync(output,JSON.stringify({status:'passed'}));
    if (entry === 'seal') writeFileSync(join(root,'cold-originals.json'),'sealed');
  `;
  for (const file of ['operation-performance.mjs','python-release-cold-archive.mjs']) {
    writeFileSync(join(scripts,file),fixture);
  }
  const source = 'a'.repeat(40), producer = 'b'.repeat(64), platform = 'darwin-arm64';
  const environment = {RUNNER_TEMP:root,GITHUB_OUTPUT:outputs,SELECTED_SOURCE:source,SELECTED_PLATFORM:platform,
    PRODUCERS_SHA256:producer,PATH:[dirname(process.execPath),process.env.PATH].join(':'),LAUNCHES:launches,
    PROFILE_FAILURE:'0',COLLECTION_FAILURE:'0'};
  const inspect = () => readFileSync(launches,'utf8').trim().split('\n').filter(Boolean).map(value => JSON.parse(value));
  writeFileSync(launches,'');
  const failingBoundary = run(boundary,{}, {...environment,BOUNDARY_FAILURE:'warm-select'},root);
  assert.equal(failingBoundary.status,1,failingBoundary.stderr);
  assert.deepEqual(inspect(),['cold-existing','warm-select','warm-result'].map(operation => ['boundary',rc,source,producer,platform,operation]));
  writeFileSync(launches,'');
  const failingTransport = run(transport,{}, {...environment,TRANSPORT_FAILURE:'journal-row-transport'},root);
  assert.equal(failingTransport.status,1,failingTransport.stderr);
  assert.deepEqual(inspect(),['journal-row-transport','public-saved-stream']
    .map(diagnostic => ['transport',rc,source,producer,platform,diagnostic]));
  for (const name of ['journal-row-transport','public-saved-stream']) {
    const original = 'diagnostic-' + name + '/' + name;
    assert(installUpload.with.path.includes(original + '.stdout'));
    assert(formalUpload.with.path.includes(original + '.stdout'));
  }
  for (const file of ['history-attempt.json','history-observation.json','saved-run-history.command.json',
    'saved-run-history.stdout','saved-run-history.stderr']) {
    assert(installUpload.with.path.includes('diagnostic-saved-run-history/' + file));
    assert(formalUpload.with.path.includes('diagnostic-saved-run-history/' + file));
  }
  writeFileSync(launches,'');
  const failingHistory = run(history,{}, {...environment,HISTORY_FAILURE:'1'},root);
  assert.equal(failingHistory.status,1,failingHistory.stderr);
  assert.deepEqual(inspect(),[['saved-run-history',rc,source,producer,platform]]);
  assert.equal(run(history,{},environment,root).status,0);
  assert.deepEqual(inspect(),Array(2).fill(['saved-run-history',rc,source,producer,platform]));
  writeFileSync(launches,'');
  const refused = run(freeze,{}, {...environment,PROFILE_FAILURE:'1'},root);
  assert.equal(refused.status,1,refused.stderr);
  const profileCommand = ['--freeze-python-sqlite-profile',stage,'--platform',platform,'--sqlite-controls',sqlite,'--output',profile];
  assert.deepEqual(inspect(),[profileCommand]);
  assert(!existsSync(outputs));
  const frozen = run(freeze,{},environment,root);
  assert.equal(frozen.status,0,frozen.stderr);
  const sha = (path: string) => createHash('sha256').update(readFileSync(path)).digest('hex');
  assert.deepEqual(inspect().slice(1),[profileCommand,['freeze-controls',rc,source,producer,platform,sha(profile),sha(start)]]);
  assert.equal(readFileSync(outputs,'utf8'),`profile-sha256=${sha(profile)}\n`);
  const context = {steps:{'freeze-sqlite':{outputs:{'profile-sha256':sha(profile)}}}};
  writeFileSync(launches,'');
  assert.notEqual(run(measure,context,environment,root).status,0);
  assert.deepEqual(inspect(),[]);
  for (const name of names) writeFileSync(join(rc,'diagnostic-'+name,'diagnostics.json'),name);
  const retainedFailure = run(measure,context,{...environment,COLLECTION_FAILURE:'1'},root);
  assert.equal(retainedFailure.status,1,retainedFailure.stderr);
  const measurements = join(rc,'measurements'), assessment = join(rc,'assessment.json');
  const expected = [['collect',rc,source,producer,platform,sha(profile)],['--python-release',stage,
    '--platform',platform,'--measurements',measurements,'--sqlite-controls',sqlite,'--sqlite-profile',profile,
    '--sqlite-profile-sha256',sha(profile),'--saved-run-history',join(rc,'diagnostic-saved-run-history'),'--output',assessment]];
  assert.deepEqual(inspect(),expected);
  assert.equal(JSON.parse(readFileSync(join(rc,'collection-execution.json'),'utf8')).firstFailed,'warm-result');
  assert(!existsSync(join(rc,'cold-originals.json')));
  for (const [index,operation] of operations.entries()) {
    assert.equal(readFileSync(join(measurements,operation,'diagnostics.json'),'utf8'),names[index]);
  }
  rmSync(measurements,{recursive:true});
  rmSync(assessment);
  writeFileSync(launches,'');
  const measured = run(measure,context,environment,root);
  assert.equal(measured.status,0,measured.stderr);
  const sealed = run(seal,{},environment,root);
  assert.equal(sealed.status,0,sealed.stderr);
  assert.deepEqual(inspect(),[...expected,['seal',rc,source,producer,platform]]);
  assert.equal(readFileSync(join(rc,'cold-originals.json'),'utf8'),'sealed');
});

test('published acceptance is manual and reuses pinned original RCs without building or publishing', () => {
  assert.deepEqual(Object.keys(publicWorkflow.on), ['workflow_dispatch']);
  const inputs = publicWorkflow.on.workflow_dispatch.inputs;
  assert.deepEqual(new Set(Object.keys(inputs)), new Set(['candidate_sha', 'candidate_run_id', 'candidate_run_attempt',
    'node_artifact_id', 'native_artifact_id', 'node_manifest_sha256', 'native_manifest_sha256']));
  for (const input of Object.values(inputs)) {assert.equal(input.required, true); assert.equal(input.type, 'string');}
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
  const node = calls(publicWorkflow.jobs['node-public'], 'test-package-release-readme.mjs');
  assert(node.run.includes('--public-registry "$MANIFEST_SHA256"'));
  assert.equal(node.env.MANIFEST_SHA256, '${{ needs.candidate.outputs.node-manifest-sha256 }}');
  const native = calls(publicWorkflow.jobs['native-public'], 'test-native-cli-public-install.mjs');
  assert(native.run.includes('"$MANIFEST_SHA256" "$RUNNER_TEMP/native-public-receipt.json"'));
  assert.equal(native.env.MANIFEST_SHA256, '${{ needs.candidate.outputs.native-manifest-sha256 }}');
});

test('the actual public metadata recipe rejects wrong source run artifacts and latest before emitting consumer inputs', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-public-metadata-contract-'));
  t.after(() => rmSync(root, {recursive: true}));
  const sha = 'a'.repeat(40), runId = '123', attempt = '2', repository = 'actql/actql';
  const base = `https://api.github.com/repos/${repository}`;
  const runUrl = `${base}/actions/runs/${runId}/attempts/${attempt}`;
  const urls = [`${base}/actions/artifacts/11`, `${base}/actions/artifacts/12`];
  type ApiFixture = {
    id?: number; run_attempt?: number; status?: string; conclusion?: string; head_sha?: string;
    repository?: {full_name: string}; head_repository?: {full_name: string}; path?: string; event?: string;
    name?: string; workflow_run?: {id: number; head_sha: string}; expired?: boolean;
    size_in_bytes?: number; digest?: string; latest?: string;
  };
  const fixtures: Record<string, ApiFixture> = {[runUrl]: {id: 123, run_attempt: 2, status: 'completed', conclusion: 'success', head_sha: sha,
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
  const step = publicWorkflow.jobs.candidate.steps.find(value => value.env?.CANDIDATE_RUN_ID)!;
  const context = {inputs: {candidate_sha: sha, candidate_run_id: runId, candidate_run_attempt: attempt,
    node_artifact_id: '11', native_artifact_id: '12', node_manifest_sha256: 'b'.repeat(64),
    native_manifest_sha256: 'c'.repeat(64)}, github: {token: 'fixture-read-token'}};
  const mutations: (null | ((value: typeof fixtures) => void))[] = [null, value => {value[runUrl].conclusion = 'failure';},
    value => {value[runUrl].head_sha = 'e'.repeat(40);}, value => {value[urls[0]].workflow_run!.id = 124;},
    value => {value[urls[1]].expired = true;}, value => {value[urls[0]].name! += '-different-attempt';},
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
      const report = JSON.parse(readFileSync(join(directory, 'public-inputs.json'), 'utf8')) as {latest: {name: string}[]; sourceSha: string};
      assert.deepEqual(report.latest.map(row => row.name), names);
      assert.equal(report.sourceSha, sha); assert.match(readFileSync(output, 'utf8'), /node-artifact-id=11/u);
    } else {
      assert.notEqual(result.status, 0); assert.equal(readFileSync(output, 'utf8'), '');
      assert.equal(existsSync(join(directory, 'public-inputs.json')), false);
    }
  }
});
