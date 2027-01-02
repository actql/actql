import {workflowCommands} from './fixtures/workflow-commands.fixture.mjs';
import './release-node-local-runtime.test.mjs';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, renameSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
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

test('Linux Native RC selects archive identities from the current source manifests', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-release-archive-selection-'));
  t.after(() => rmSync(root, {recursive: true}));
  const step = jobs['native-production'].steps.find(value =>
    value.name === 'Retain the original official archives with exact byte and SHA256 pins');
  assert.ok(step?.run);
  const [selection, observation] = step.run.split('observed = []');
  assert.ok(observation?.includes("hashlib.sha256(data).hexdigest() == original['sha256']"));
  const result = run({...step, run: selection + "print(json.dumps(selected))\nPY\n"}, {}, {
    RUNNER_TEMP: root, SELECTED_PLATFORM: 'linux-x64-gnu',
  });
  assert.equal(result.status, 0, result.stderr);
  const readSource = (component: string) => JSON.parse(readFileSync(new URL(
    '../packages/python-local-runtime/native/' + component + '/source.json', import.meta.url), 'utf8'));
  const crypto = readSource('crypto-component').source_targets['x86_64-unknown-linux-gnu'];
  assert.deepEqual(JSON.parse(result.stdout), [
    ['sqlite.zip', readSource('sqlite-component').upstream],
    ['libssl-dev.deb', crypto.package],
    ['libssl3t64.deb', crypto.license.package],
  ]);
});

test('Linux Native RC keeps the bounded original component gateway retries', () => {
  const step = jobs['native-production'].steps.find(value =>
    value.name === 'Retain the original official archives with exact byte and SHA256 pins');
  const inline = step?.run?.match(/^python3 - <<'PY'\n([\s\S]+)\nPY\n?$/u);
  assert(inline);
  const fixture = fileURLToPath(new URL('./fixtures/native-component-archive-retry.py', import.meta.url));
  const result = spawnSync('python3', [fixture, 'release-linux'], {
    input: inline[1], encoding: 'utf8', timeout: 20000,
  });
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /^Pinned component archive controls: 11\/11$/mu);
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
  const download = installed.steps.find(step => isAction(step, 'download-artifact') &&
    step.with['artifact-ids'] === '${{ needs.node-packages.outputs.artifact-id }}')!;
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

test('the actual RC version step keeps the fixed v0.0.3 source and release preparation boundary', t => {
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
  const call = (event: string, eventSource = source) => {
    writeFileSync(outputs, '');
    const result = run(version, {steps: {source: {outputs: {sha: source}}}},
      {...env, GITHUB_EVENT_NAME: event, GITHUB_SHA: eventSource}, root);
    return {result, selected: readFileSync(outputs, 'utf8')};
  };
  function accepts(event: string, expected: RegExp) {
    const {result, selected} = call(event);
    assert.equal(result.status, 0, result.stderr);
    assert.match(selected, expected);
  }
  function refuses(event: string, error: RegExp, eventSource = source) {
    const {result, selected} = call(event, eventSource);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, error);
    assert.equal(selected, '');
  }
  set('0.0.2', 'latest', '0.0.1');
  accepts('workflow_dispatch', /^package-version=0\.0\.2\nmode=acceptance\nnpm-tag=latest\n$/u);
  set('0.0.3', 'verified-rc');
  accepts('pull_request', /mode=preparation/u);
  accepts('workflow_dispatch', /mode=acceptance/u);
  refuses('workflow_dispatch', /Select the fixed candidate source ref/u, 'c'.repeat(40));
  set('0.0.3', 'latest');
  refuses('workflow_dispatch', /reviewed staging tag/u);
  set('0.0.3', 'verified-rc', '0.0.1');
  refuses('workflow_dispatch', /versions differ/u);
  for (const job of [jobs['node-native'], jobs['native-production'], jobs['python-sdk']])
    assert.match(job.if, /needs\.source\.outputs\.mode == 'acceptance'/u);
});

test('the actual Node README route binds the selected version and archive before using the locked transport', t => {
  const job = jobs['node-readme'], readme = calls(job, 'test-package-release-readme.mjs');
  const stage = calls(job, 'stage-node-local-runtime.mjs');
  assert.ok(job.needs.includes('native-packages'));
  assert.equal(stage.env.MANIFEST_SHA256, '${{ needs.native-packages.outputs.manifest-sha256 }}');
  assert.equal(stage.env.ACTQL_TEST_NATIVE_LOCAL_CLI, readme.env.ACTQL_TEST_NATIVE_LOCAL_CLI);
  assert.ok(job.steps.some(step =>
    step.with?.['artifact-ids'] === '${{ needs.native-packages.outputs.artifact-id }}'));
  const bind = job.steps.find(step => step.name === 'Bind the consumer to the original release manifest');
  assert.ok(bind);
  const version = '${{ needs.source.outputs.package-version }}';
  assert.equal(readme.env.ACTQL_EXPECTED_RC_NODE_VERSION, version);
  const root = mkdtempSync(join(tmpdir(), 'actql-readme-current-ingress-'));
  t.after(() => rmSync(root, {recursive: true}));
  const commands = workflowCommands(t, ['node']);
  const environment = Object.fromEntries(Object.entries(readme.env).map(([key, value]) => [key,
    render(value, {runner: {temp: commands.root}, needs: {source: {outputs: {'package-version': '0.0.3'}}}})]));
  const observed = commands.run(readme.run, {env: environment, keys: ['ACTQL_EXPECTED_RC_NODE_VERSION']});
  assert.equal(observed.status, 0, observed.stderr);
  const cache = observed.calls.findIndex(call => call.argv.includes('scripts/prepare-packed-client-install-cache.mjs'));
  const read = observed.calls.findIndex(call => call.argv.includes('scripts/test-package-release-readme.mjs'));
  assert(cache >= 0 && read > cache);
  assert.equal(observed.calls[read].env.ACTQL_EXPECTED_RC_NODE_VERSION, '0.0.3');
  for (const [target, platform] of [['linux-x64', 'linux-x64-gnu'], ['darwin-arm64', 'darwin-arm64']]) {
    const native = commands.run(stage.run, {env: {
      TARGET: target, MANIFEST_SHA256: 'b'.repeat(64),
      ACTQL_TEST_NATIVE_LOCAL_CLI: join(commands.root, 'node-readme-native', 'adopt'),
    }, keys: ['ACTQL_TEST_NATIVE_LOCAL_CLI']});
    assert.equal(native.status, 0, native.stderr);
    const staged = native.calls.find(call => call.argv.includes('scripts/stage-node-local-runtime.mjs'));
    assert.ok(staged);
    assert.ok(staged.argv.includes(platform));
    assert.ok(staged.argv.includes(environment.ACTQL_TEST_README_NATIVE_RUNTIME));
  }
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

test('the public Node README stages its authenticated Native adopter before installing', t => {
  const job = publicWorkflow.jobs['node-public'];
  const download = job.steps.find(step => isAction(step, 'download-artifact') &&
    step.with['artifact-ids'] === '${{ needs.candidate.outputs.native-artifact-id }}');
  assert.ok(download);
  assert.equal(download.with['run-id'], '${{ needs.candidate.outputs.run-id }}');
  const readme = calls(job, 'test-package-release-readme.mjs');
  assert.ok(job.steps.indexOf(download) < job.steps.indexOf(readme));
  assert.equal(readme.env.NATIVE_MANIFEST_SHA256, '${{ needs.candidate.outputs.native-manifest-sha256 }}');
  const commands = workflowCommands(t, ['node']);
  const options = {env: {TARGET: 'linux-x64', MANIFEST_SHA256: 'a'.repeat(64),
    NATIVE_MANIFEST_SHA256: 'b'.repeat(64), RELEASE_SET_SHA256: 'c'.repeat(64), NODE_TARGET_ID: 'node'},
  keys: ['ACTQL_TEST_NATIVE_LOCAL_CLI', 'ACTQL_TEST_README_NATIVE_RUNTIME']};
  const freeze = calls(job, 'release.mjs freeze');
  assert.equal(freeze.if, undefined);
  assert.ok(job.steps.indexOf(download) < job.steps.indexOf(freeze));
  assert.ok(job.steps.indexOf(freeze) < job.steps.indexOf(readme));
  assert.equal(job.steps.filter(step => isAction(step, 'download-artifact')).length, 2);

  const observed = commands.run(readme.run, options);
  assert.equal(observed.status, 0, observed.stderr);
  assert.equal(observed.calls.length, 2);
  const [stage, consume] = observed.calls;
  assert.equal(stage.argv[0], 'scripts/stage-node-local-runtime.mjs');
  assert.ok(stage.argv.includes('linux-x64-gnu'));
  assert.ok(stage.argv.includes(options.env.NATIVE_MANIFEST_SHA256));
  assert.equal(stage.env.ACTQL_TEST_NATIVE_LOCAL_CLI, consume.env.ACTQL_TEST_NATIVE_LOCAL_CLI);
  assert.ok(stage.argv.includes(consume.env.ACTQL_TEST_README_NATIVE_RUNTIME));
  assert.ok(consume.argv.includes('--public-registry'));
  assert.ok(consume.argv.includes(options.env.MANIFEST_SHA256));
  assert.deepEqual(consume.argv.slice(-5), ['--release-set', join(commands.root, 'public-fixed-release-set'),
    options.env.RELEASE_SET_SHA256, '--target', options.env.NODE_TARGET_ID]);
  const refused = commands.run(readme.run, {...options, refuse: ['node', ...stage.argv].join(' ')});
  assert.equal(refused.status, 7);
  assert.equal(refused.calls.length, 1);
});

test('the public check freezes the two original npm cohorts and requires the external digest', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-public-freeze-contract-'));
  t.after(() => rmSync(root, {recursive: true}));
  const freeze = calls(publicWorkflow.jobs['node-public'], 'release.mjs freeze');
  const digest = (value: string) => createHash('sha256').update(value).digest('hex');
  const request = JSON.stringify({targets: [
    {id: 'node', ecosystem: 'npm', packages: ['@actql/node']},
    {id: 'cli', ecosystem: 'npm', packages: ['actql']},
  ]});
  const nativeManifest = 'original Native fixture';
  const setManifest = 'fixed release set fixture';
  mkdirSync(join(root, 'scripts'));
  writeFileSync(join(root, 'scripts', 'release.mjs'), `
    import assert from 'node:assert/strict';
    import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
    import {join} from 'node:path';
    const [command, requestFile, cohortFile, destination] = process.argv.slice(2);
    assert.equal(command, 'freeze');
    assert.equal(readFileSync(requestFile, 'utf8'), process.env.RELEASE_REQUEST_JSON);
    const temp = process.env.RUNNER_TEMP;
    assert.deepEqual(JSON.parse(readFileSync(cohortFile, 'utf8')), [
      {targetId: 'node', kind: 'node-npm', directory: join(temp, 'node-public-input', 'node-release-rc')},
      {targetId: 'cli', kind: 'native-npm', directory: join(temp, 'node-public-native-input')},
    ]);
    mkdirSync(destination);
    writeFileSync(join(destination, 'release-set.json'), ${JSON.stringify(setManifest)});
  `);
  for (const failure of ['none', 'native', 'upper', 'foreign-target']) {
    const temp = join(root, failure);
    const native = join(temp, 'node-public-native-input');
    mkdirSync(native, {recursive: true});
    writeFileSync(join(native, 'release.json'), failure === 'native' ? 'changed' : nativeManifest);
    const result = run(freeze, {inputs: {
      release_request_json: request, release_set_sha256: digest(failure === 'upper' ? 'different' : setManifest),
      node_target_id: failure === 'foreign-target' ? 'other' : 'node',
    }, needs: {candidate: {outputs: {'native-manifest-sha256': digest(nativeManifest)}}}}, {RUNNER_TEMP: temp}, root);
    assert.equal(result.status === 0, failure === 'none', result.stderr);
    assert.equal(existsSync(join(temp, 'public-fixed-release-set', 'release-set.json')), ['none', 'upper'].includes(failure));
  }
});

test('v0.0.3 requires the installed SDK on both release runners', () => {
  const sdk = jobs['python-sdk'];
  assert.deepEqual(sdk.needs, ['source']);
  const platforms = sdk.strategy.matrix.include.map(row => row.platform);
  assert.equal(platforms.length, 2);
  assert.deepEqual(new Set(platforms), new Set(['linux-x64', 'darwin-arm64']));
  const accept = sdk.steps.find(step => step.uses === './.github/actions/test-python-sdk-wheel');
  assert(accept);
  assert.equal(accept.with.source, sourceRef);
  assert.equal(accept.with.version, '${{ needs.source.outputs.package-version }}');
  assert.equal(action(sdk, 'checkout').with.ref, sourceRef);
  const retain = action(sdk, 'upload-artifact');
  assert.equal(retain.with.path, accept.with.destination + '/');
  assert.match(retain.with.name, /^python-sdk-release-/u);

  const combined = jobs['release-check'];
  const gate = combined.steps.find(step => step.run);
  const needs: Record<string, DependencyResult> =
    Object.fromEntries(combined.needs.map(name => [name, {result: 'success'}]));
  needs['python-sdk'].result = 'skipped';
  needs['python-native'].result = 'skipped';
  needs.source.outputs = {'package-version': '0.0.2'};
  assert.equal(run(gate, {needs}).status, 0);
  needs.source.outputs['package-version'] = '0.0.3';
  assert.notEqual(run(gate, {needs}).status, 0);
  needs['python-sdk'].result = 'success';
  const missingCrossAcceptance = run(gate, {needs});
  assert.notEqual(missingCrossAcceptance.status, 0);
  assert.match(missingCrossAcceptance.stderr, /PYTHON_NATIVE_RESULT=skipped/u);
  needs['python-native'].result = 'success';
  assert.equal(run(gate, {needs}).status, 0);
});

test('SDK and Native Remote acceptance consumes the two original SDK wheels and the fixed Native and Host inputs', t => {
  const consumer = jobs['python-native'];
  assert.deepEqual(consumer.needs, ['source', 'node-packages', 'native-packages', 'python-sdk']);
  assert.match(consumer.if, /mode == 'acceptance'.*package-version == '0\.0\.3'/u);
  const platforms = consumer.strategy.matrix.include.map(row => row.platform!);
  assert.equal(platforms.length, 2);
  assert.deepEqual(new Set(platforms), new Set(['linux-x64-gnu', 'darwin-arm64']));
  const downloads = consumer.steps.filter(step => isAction(step, 'download-artifact'));
  const sdk = jobs['python-sdk'];
  const retain = action(sdk, 'upload-artifact');
  for (const [platform, artifact] of [['linux-x64', '31'], ['darwin-arm64', '41']]) {
    const output = `${platform.split('-')[0]}-artifact-id`;
    const expression = sdk.outputs[output].replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
      .replace(/\.([a-z]+(?:-[a-z]+)+)/gu, (_, key) => `[${JSON.stringify(key)}]`);
    const selected = Function('matrix', 'steps', `return (${expression});`);
    for (const row of sdk.strategy.matrix.include)
      assert.equal(selected(row, {[retain.id!]: {outputs: {'artifact-id': artifact}}}),
        row.platform === platform ? artifact : '');
  }
  const requireIds = consumer.steps.find(step => step.name === 'Require original Native, Node and SDK artifact IDs');
  const ids = (linux: string, darwin: string) => ({
    'native-packages': {outputs: {'artifact-id': '11'}},
    'node-packages': {outputs: {'artifact-id': '21'}},
    'python-sdk': {outputs: {'linux-artifact-id': linux, 'darwin-artifact-id': darwin}},
  });
  assert.equal(run(requireIds, {needs: ids('31', '41')}).status, 0);
  for (const [linux, darwin] of [['', '41'], ['31', ''], ['31', '31'], ['11', '41'], ['31', '21']] as const) {
    assert.notEqual(run(requireIds, {needs: ids(linux, darwin)}).status, 0);
  }
  const transport = consumer.steps.find(step => step.uses === './.github/actions/prepare-python-native-test-http');
  assert(transport);
  assert.deepEqual(transport.with, {source: sourceRef, platform: '${{ matrix.platform }}', destination: '${{ runner.temp }}/python-native/remote'});
  const preparation: {runs: {steps: Step[]}} = parse(readFileSync(
    new URL('../.github/actions/prepare-python-native-test-http/action.yml', import.meta.url), 'utf8'));
  const producer = preparation.runs.steps.find(step => step.run?.includes('scripts/prepare-native-resident-http-component.py'));
  assert(producer?.run);
  const acceptance = calls(consumer, 'test-native-cli-release-install.mjs');
  const commands = workflowCommands(t, ['node', 'python3', 'xcrun', 'realpath', 'git']);
  const sha = 'a'.repeat(40), native = 'b'.repeat(64), node = 'c'.repeat(64);
  renameSync(join(commands.root, 'bin/python3'), join(commands.root, 'bin/record-python3'));
  commands.install('python3', '#!/bin/sh\n' +
    'if [ "$1" = "-c" ]; then printf "/fixture/bin/%s\\n" "$3"; else exec record-python3 "$@"; fi\n');
  commands.install('git', '#!/bin/sh\nprintf "%s\\n" "$SELECTED_SOURCE"\n');
  commands.install('realpath', '#!/bin/sh\nprintf "%s\\n" "$1"\n');
  commands.install('xcrun', '#!/bin/sh\nprintf "/fixture/%s\\n" "${2:-sdk}"\n');
  mkdirSync(join(commands.root, 'scripts'), {recursive: true});
  writeFileSync(join(commands.root, 'scripts/ci-prepare-test-gnupg.sh'),
    '#!/bin/sh\nprintf "%s\\n" "$1" > "$RUNNER_TEMP/gnupg-root"\n');
  for (const platform of platforms) {
    const ctx = {needs: {
      source: {outputs: {sha}}, 'native-packages': {outputs: {'artifact-id': '11', 'manifest-sha256': native}},
      'node-packages': {outputs: {'artifact-id': '21', 'manifest-sha256': node}},
      'python-sdk': {outputs: {'linux-artifact-id': '31', 'darwin-artifact-id': '41'}},
    }, matrix: {platform}, runner: {temp: commands.root}, github: {run_id: '123'}};
    const resolved = downloads.map(step => ({
      id: render(String(step.with['artifact-ids'] ?? ''), ctx),
      path: render(step.with.path, ctx),
    }));
    assert.equal(resolved.length, 4);
    assert.deepEqual(new Set(resolved.map(({id}) => id)), new Set(['11', '21', '31', '41']));
    assert.equal(new Set(resolved.map(({path}) => path)).size, 4);
    for (const step of downloads.filter(step => ['31', '41'].includes(render(String(step.with['artifact-ids']), ctx))))
      assert.equal(render(String(step.with['run-id']), ctx), '123');
    const root = join(commands.root, 'python-native');
    mkdirSync(root, {recursive: true});
    const env = Object.fromEntries(Object.entries(acceptance.env).map(([key, value]) => [key, render(value, ctx)]));
    const observed = commands.run(acceptance.run, {env});
    assert.equal(observed.status, 0, observed.stderr);
    const [child] = observed.calls.filter(call => call.argv.includes('scripts/test-native-cli-release-install.mjs'));
    assert(child);
    const args = child.argv;
    assert(resolved.some(({id, path}) => id === '11' && args.includes(path)));
    assert(resolved.some(({id, path}) => id === '21' && args.some(arg => arg.startsWith(path + '/'))));
    const sdkArgument = args[args.indexOf('--python-sdk') + 1];
    assert(sdkArgument && resolved.filter(({id, path}) => ['31', '41'].includes(id) && path.startsWith(sdkArgument + '/')).length === 2);
    for (const input of [native, node, join(root, 'remote/preparation.json')]) assert(args.includes(input));
    const prepared = commands.run(producer.run!, {env: {SELECTED_SOURCE: sha, SELECTED_PLATFORM: platform,
      DESTINATION: join(root, 'remote')}});
    assert.equal(prepared.status, 0, prepared.stderr);
    const [physical] = prepared.calls.filter(call => call.argv.includes('scripts/prepare-native-resident-http-component.py'));
    assert(physical);
    assert(!physical.argv.includes('--model-resolver'));
    const toolRoot = platform === 'linux-x64-gnu' ? join(root, 'remote-gnupg/usr/bin') : '/fixture/bin';
    for (const tool of ['gpg', 'gpgv']) assert.equal(physical.argv[physical.argv.indexOf('--' + tool) + 1],
      join(toolRoot, tool));
    rmSync(join(root, 'scratch'), {recursive: true});
  }
  assert.deepEqual(consumer.steps.filter(step => isAction(step, 'upload-artifact')), []);
});

test('the actual public metadata recipe rejects wrong source run artifacts and latest before emitting consumer inputs', t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-public-metadata-contract-'));
  t.after(() => rmSync(root, {recursive: true}));
  const sha = 'a'.repeat(40), runId = '123', attempt = '2', repository = 'actql/actql';
  const request = {schemaVersion: 'actql-release-request/0.1', version: '0.0.3',
    source: {commit: sha}, targets: [{id: 'node', ecosystem: 'npm'}]};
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
    name: `${kind === 'node' ? 'node-release-rc' : `native-public-${request.version}`}-${sha}-${runId}-${attempt}`,
    workflow_run: {id: 123, head_sha: sha}, expired: false, size_in_bytes: 1234, digest: `sha256:${'d'.repeat(64)}`};
  const names = ['@actql/client-wire', '@actql/sdk', '@actql/local-node', '@actql/node',
    'actql', '@actql/cli-linux-x64-gnu', '@actql/cli-darwin-arm64'];
  const tags = names.map(name => `https://registry.npmjs.org/-/package/${encodeURIComponent(name)}/dist-tags`);
  for (const url of tags) fixtures[url] = {latest: request.version};
  const preload = join(root, 'fetch.cjs');
  writeFileSync(preload, `const fs=require('node:fs'),assert=require('node:assert/strict');
    const replies=JSON.parse(fs.readFileSync(process.env.FETCH_FIXTURE));
    globalThis.fetch=async(url,options)=>{assert(Object.hasOwn(replies,String(url)));
      if(String(url).startsWith('https://registry.npmjs.org/'))assert.equal(options.headers.authorization,undefined);
      else assert.equal(options.headers.authorization,'Bearer fixture-read-token');
      return new Response(JSON.stringify(replies[String(url)]),{status:200});};\n`);
  const step = publicWorkflow.jobs.candidate.steps.find(value => value.env?.CANDIDATE_RUN_ID)!;
  const fields = publicWorkflow.on.workflow_dispatch.inputs;
  assert(!Object.hasOwn(fields, 'package_version'));
  for (const name of ['release_request_json', 'release_set_sha256', 'node_target_id']) assert.equal(fields[name].required, true);
  const context = {inputs: {candidate_sha: sha, candidate_run_id: runId, candidate_run_attempt: attempt,
    node_artifact_id: '11', native_artifact_id: '12', node_manifest_sha256: 'b'.repeat(64),
    native_manifest_sha256: 'c'.repeat(64), release_request_json: JSON.stringify(request),
    release_set_sha256: 'f'.repeat(64), node_target_id: 'node'},
  github: {token: 'fixture-read-token'}};
  const mutations: (null | ((value: typeof fixtures) => void))[] = [null, value => {value[runUrl].conclusion = 'failure';},
    value => {value[runUrl].head_sha = 'e'.repeat(40);}, value => {value[urls[0]].workflow_run!.id = 124;},
    value => {value[urls[1]].expired = true;}, value => {value[urls[0]].name! += '-different-attempt';},
    value => {value[tags.at(-1)!].latest = '0.0.1';}];
  const inputChanges = [
    {release_request_json: ''}, {node_target_id: ''}, {node_target_id: 'absent'}, {release_set_sha256: ''},
    {release_request_json: JSON.stringify({...request, version: '0.0.2'})},
    {release_request_json: JSON.stringify({...request, source: {commit: 'e'.repeat(40)}})},
  ];
  const cases = [...mutations.map(mutate => ({mutate, inputs: {}})),
    ...inputChanges.map(inputs => ({mutate: null, inputs}))];
  for (const [index, {mutate, inputs}] of cases.entries()) {
    const directory = join(root, String(index)); mkdirSync(directory);
    const responses = structuredClone(fixtures); mutate?.(responses);
    const fixturePath = join(directory, 'responses.json'), output = join(directory, 'outputs');
    writeFileSync(fixturePath, JSON.stringify(responses)); writeFileSync(output, '');
    const result = run(step, {...context, inputs: {...context.inputs, ...inputs}},
      {NODE_OPTIONS: `--require=${preload}`, FETCH_FIXTURE: fixturePath,
      RUNNER_TEMP: directory, GITHUB_OUTPUT: output, GITHUB_REPOSITORY: repository});
    assert.equal(result.error, undefined);
    if (mutate === null && Object.keys(inputs).length === 0) {
      assert.equal(result.status, 0, result.stderr);
      const report = JSON.parse(readFileSync(join(directory, 'public-inputs.json'), 'utf8'));
      assert.deepEqual(report.latest.map((row: {name: string}) => row.name), names);
      assert.equal(report.sourceSha, sha);
      assert.equal(report.version, request.version);
      assert.deepEqual(report.releaseSet, {sha256: 'f'.repeat(64), targetId: 'node',
        requestSha256: createHash('sha256').update(JSON.stringify(request)).digest('hex')});
      assert.match(readFileSync(output, 'utf8'), /node-artifact-id=11/u);
    } else {
      assert.notEqual(result.status, 0); assert.equal(readFileSync(output, 'utf8'), '');
      assert.equal(existsSync(join(directory, 'public-inputs.json')), false);
    }
  }
  const job = publicWorkflow.jobs['native-public'];
  const code = job.steps.find(step => step.with?.path === 'public-verifier');
  const original = job.steps.find(step => step.with?.path === 'original-candidate');
  assert.equal(code?.with.ref, '${{ github.workflow_sha }}');
  assert.equal(original?.with.ref, '${{ needs.candidate.outputs.sha }}');
  const native = job.steps.find(step => step.run?.includes('--fixture-source'))!;
  const commands = workflowCommands(t, ['node']);
  const current = commands.run(native.run!, {env: {GITHUB_WORKSPACE: commands.root, MANIFEST_SHA256: 'a'.repeat(64)}});
  assert.equal(current.status, 0, current.stderr);
  assert.equal(current.calls[0].argv[0], join(commands.root, 'public-verifier/scripts/test-native-cli-public-install.mjs'));
  assert.equal(current.calls[0].argv.at(-2), '--fixture-source');
  assert.equal(current.calls[0].argv.at(-1), realpathSync(commands.root));
});
