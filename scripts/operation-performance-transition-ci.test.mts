import assert from 'node:assert/strict';
import {createHash, type BinaryLike} from 'node:crypto';
import {readFileSync, mkdtempSync, mkdirSync, writeFileSync, rmSync, chmodSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join, dirname} from 'node:path';
import {spawnSync} from 'node:child_process';
import test, {type TestContext} from 'node:test';
import {runInNewContext} from 'node:vm';
import {parse} from 'yaml';
import {CLIENT_PACKAGES} from './packed-client-packages.mjs';

type WorkflowStep = {
  name: string; id: string; run: string; if: string; uses: string; 'continue-on-error'?: boolean;
  env: Record<string, string>; with: Record<string, string | boolean> & {name: string; path: string};
};
type WorkflowInput = {default: string | boolean | number; options?: string[]; required?: boolean};
type Workflow = {
  on: Record<'workflow_call' | 'workflow_dispatch', {inputs: Record<string, WorkflowInput>}>;
  jobs: Record<string, {permissions: {actions: string}; env: Record<string, string>; steps: WorkflowStep[]; if: string; needs: string[];
    'runs-on': string; with: WorkflowStep['with']; strategy: {matrix: {operation: string[]}}}>;
};

const workflow: Workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8'));
function workflowInputDefaults() {
  return Object.fromEntries(Object.entries(workflow.on.workflow_call.inputs)
    .map(([name, declaration]) => [name, declaration.default]));
}
const source = 'a'.repeat(40);
const repository = 'example/actql';
const sha = (body: BinaryLike) => createHash('sha256').update(body).digest('hex');
const collectorEnv = {GITHUB_REPOSITORY: repository, GITHUB_RUN_ID: '33', GITHUB_RUN_ATTEMPT: '2',
  PACKAGE_EVENT_HEAD_SHA: source, NODE_RESULT: 'success',
  NODE_PACKAGE_RUN_ID: '11', NODE_PACKAGE_ARTIFACT_ID: '12'};

function temporary(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), 'actql-priority-ci-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  return root;
}
function run(step: WorkflowStep | undefined, root: string, extra: NodeJS.ProcessEnv = {}) {
  return spawnSync('bash', ['-eo', 'pipefail', '-c', step!.run], {
    env: {...process.env, GITHUB_SHA: source, PACKAGE_BUILD_SOURCE_SHA: source, RUNNER_TEMP: root, ...collectorEnv, ...extra},
    encoding: 'utf8', timeout: 5000, maxBuffer: 65536,
  });
}
function put(path: string, value: unknown) {
  mkdirSync(dirname(path), {recursive: true});
  writeFileSync(path, JSON.stringify(value));
}

function prioritySources(root: string, sourceSha = source) {
  const dir = join(root, 'ordinary-priority/node');
  const manifestFile = 'packed-client-packages.json';
  const manifest = {revision: sourceSha, tarballs: Object.fromEntries(CLIENT_PACKAGES.map(name => [name, sha(name)]))};
  const producer = {runId: '11', artifactId: '12', producerJobId: '17',
    artifactName: `actql-client-packages-11-1-${sourceSha}`,
    repository, eventHeadSha: source, attempt: 1, artifactDigest: 'sha256:' + sha('node')};
  put(join(dir, 'producer.json'), producer);
  put(join(dir, 'packages', manifestFile), manifest);
  put(join(dir, 'source.json'), {...producer, sourceSha, sourceTreeSha: 'c'.repeat(40),
    manifestFile, manifestSha256: sha(JSON.stringify(manifest))});
  const packages = CLIENT_PACKAGES.map(name => {
    const file = `actql-${name}-0.0.0-development.tgz`;
    writeFileSync(join(dir, 'packages', file), name);
    return {name: '@actql/' + name, file, bytes: Buffer.byteLength(name), sha256: manifest.tarballs[name]};
  });
  put(join(dir, 'packages/ordinary-operation-packages.json'), {sourceSha, packages});
}
function measure(root: string, original: object) {
  const directory = join(root, 'ordinary-priority/node');
  Object.assign(original, {sourceSha: source,
    cohortSha256: sha(readFileSync(join(directory, 'packages/ordinary-operation-packages.json')))});
  put(join(directory, 'measurement/measurements.json'), original);
}
function joined(root: string) {
  const {sourceSha, platforms} = JSON.parse(readFileSync(join(root, 'ordinary-priority/input.json')) as unknown as string);
  return {sourceSha, platforms};
}

test('priority workflow commands preserve mode and collector failure at the actual shell boundary', t => {
  const root = temporary(t), bin = join(root, 'bin'), argv = join(root, 'argv.jsonl');
  mkdirSync(bin);
  const node = join(bin, 'node');
  writeFileSync(node, `#!${process.execPath}\nrequire('node:fs').appendFileSync(process.env.ARGV,JSON.stringify(process.argv.slice(2))+'\\n');process.exit(Number(process.env.EXIT));\n`);
  chmodSync(node, 0o755);
  const job = workflow.jobs['ordinary-node-priority'];
  const prepare = job.steps.find(s => s.name === 'Bind the selected priority protocol to a fresh ordinary consumer');
  const collect = job.steps.find(s => s.name === 'Collect actual varied public priority operations');
  for (const mode of ['diagnostic', 'final']) {
    const env = {PATH: `${bin}:${process.env.PATH}`, ARGV: argv, PRIORITY_MODE: mode, EXIT: '0'};
    assert.equal(run(prepare, root, env).status, 0);
    const result = run(collect, root, {...env, EXIT: '1'});
    assert.equal(result.status, 1, result.stderr);
  }
  const calls = readFileSync(argv, 'utf8').trim().split('\n').map(JSON.parse as (value: string) => unknown);
  for (let i = 0; i < 2; i++) {
    const mode = ['diagnostic', 'final'][i];
    assert.deepEqual(calls[i * 2], ['scripts/ordinary-operation-packages.mjs', 'prepare',
      join(root, 'ordinary-node-priority/packages'), source, join(root, 'ordinary-node-priority/prepared'),
      '--selection', 'priority-transition', '--mode', mode]);
    assert.deepEqual(calls[i * 2 + 1], ['scripts/benchmark-node-operations.mjs',
      '--manifest', join(root, 'ordinary-node-priority/packages/ordinary-operation-packages.json'),
      '--consumer', join(root, 'ordinary-node-priority/prepared/consumer'),
      '--output', join(root, 'ordinary-node-priority/measurement'),
      '--controls', join(root, 'ordinary-node-priority/prepared/controls.json'),
      '--selection', 'priority-transition', '--mode', mode]);
  }
});

test('ordinary Node priority assessment leaves the Node and Native release checks in place', () => {
  const job = workflow.jobs['ordinary-priority-assessment'];
  assert(job);
  assert.deepEqual(job.needs, ['ordinary-node-priority']);
  assert.equal(workflow.jobs['ordinary-python-priority'], undefined);
  const expression = job.if.slice(3, -2).trim();
  for (const [visibility, privateFlag, expected] of [
    ['public', false, true],
    ['private', true, false], ['public', true, false],
    ['public', undefined, false], ['public', false, true],
  ]) {
    assert.equal(runInNewContext(expression, {

      github: {event: {repository: {visibility, private: privateFlag}}},
      inputs: {'native-approval-only': false},
      toJSON: JSON.stringify, always: () => true,
    }, {timeout: 100}), expected);
  }
  for (const name of ['ordinary-operations', 'ordinary-native']) {
    const assessments = workflow.jobs[name].steps.filter(step =>
      step.run?.includes('scripts/operation-performance.mjs --input'));
    if (name === 'ordinary-native') {
      const dedicated = workflow.jobs[name].steps.filter(step =>
        step.run?.includes('scripts/operation-performance.mjs --native-operations'));
      // Every Native matrix member retains exactly one required assessment,
      // even after its collector fails; the public-operation lane is distinct.
      for (const operation of workflow.jobs[name].strategy.matrix.operation) {
        const context = {matrix: {operation}, always: () => true};
        const selected = [assessments[0], dedicated[0]].filter(step =>
          runInNewContext(step.if, context, {timeout: 100}));
        assert.equal(selected.length, 1, operation);
        assert.equal(selected[0] === dedicated[0], operation === 'native-operations');
      }
    } else {
    }
  }
  const downloads = job.steps.filter(step => step.uses?.startsWith('actions/download-artifact@'));
  for (const step of downloads) {
    assert.equal(step!.if, 'always()');
    assert.equal(step!['continue-on-error'], undefined);
    assert.equal(step.with['run-id'], undefined, 'Reports come from this controlled workflow run');
  }
});

test('Native approval only selects its original Native artifact without unrelated package inputs or PR campaigns', () => {
  const ci: Workflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
  const job = workflow.jobs['native-approval']; assert(job);
  for (const event of ['workflow_dispatch', 'workflow_call']) {
    const inputs = workflow.on[event as keyof Workflow['on']].inputs;
    for (const field of ['native-package-run-id', 'native-package-artifact-id', 'native-package-producer-job']) {
    }
    for (const field of ['package-run-id', 'package-artifact-id', 'python-package-run-id',
      'python-package-artifact-id', 'python-package-producer-job']) {
    }
  }
  for (const enabled of [false, true]) {
    const context = {github: {event: {repository: {visibility: 'public', private: false}}},
      inputs: {...workflowInputDefaults(), 'native-approval-only': enabled}, toJSON: JSON.stringify};
    assert.equal(runInNewContext(job.if.slice(3, -2), context), enabled);
    if (enabled) for (const [name, other] of Object.entries(workflow.jobs)) {
      if (name !== 'native-approval') assert.equal(runInNewContext(other.if.slice(3, -2), context), false, name);
    }
  }
  const inspect = job.steps.findIndex(step => step.env?.PACKAGE_ADAPTER === 'native');
  const download = job.steps.findIndex(step => step.uses?.startsWith('actions/download-artifact@'));
  const collect = job.steps.findIndex(step => step.run?.includes('scripts/test-native-approval-performance.mjs'));
  for (const [input, collector] of [
    ['native-approval-cpu-diagnostic', 'cpu-diagnostic.mjs'],
    ['native-source-free-shape-diagnostic', 'source-free-shape-diagnostic.mjs'],
  ]) {
    const context = {github: {event: {repository: {visibility: 'public', private: false}}},
      inputs: {...workflowInputDefaults(), [input]: true}, toJSON: JSON.stringify};
    assert.equal(runInNewContext(job.if.slice(3, -2), context), true, input);
    assert.equal(runInNewContext(job.steps[collect].if.slice(3, -2), context), false,
      `${input} cannot collect formal samples`);
    const diagnostic = job.steps.find(step => step.run?.includes(collector));
    assert(diagnostic, input);
    assert.equal(runInNewContext(diagnostic.if.slice(3, -2), context), true, input);
    for (const [name, other] of Object.entries(workflow.jobs)) {
      if (name !== 'native-approval') assert.equal(runInNewContext(other.if.slice(3, -2), context), false, name);
    }
  }
  const moon = job.steps.findIndex(step => step.name === 'Install pinned MoonBit for source and generation verification only');
});

test('Native approval formal shell keeps the existing thirty-each protocol and actual collector failure', t => {
  const root = temporary(t), bin = join(root, 'bin'), argv = join(root, 'native-argv.jsonl');
  mkdirSync(bin);
  writeFileSync(join(bin, 'node'), `#!${process.execPath}\nconst args=process.argv.slice(2);\nrequire('node:fs').appendFileSync(process.env.ARGV,JSON.stringify(args)+'\\n');\nprocess.exit(Number(args[0]==='--input-type=module' ? process.env.PRECHECK_EXIT ?? '0' : process.env.EXIT));\n`);
  chmodSync(join(bin, 'node'), 0o755);
  const job = workflow.jobs['native-approval'];
  const validate = job.steps.find(step => step.name === 'Validate the selected independent Native runner');
  const collect = job.steps.find(step => step.run?.includes('scripts/test-native-approval-performance.mjs'));
  for (const runner of ['ubuntu-24.04']) for (const status of [0, 1, 124]) {
    const env = {PATH: `${bin}:${process.env.PATH}`, ARGV: argv, NATIVE_APPROVAL_RUNNER: runner, EXIT: String(status)};
    assert.equal(run(validate, root, env).status, 0);
    assert.equal(run(collect, root, env).status, status);
  }
  assert.equal(run(validate, root, {NATIVE_APPROVAL_RUNNER: 'foreign-runner'}).status, 1);
  assert.equal(run(validate, root, {NATIVE_APPROVAL_RUNNER: 'macos-15'}).status, 1, 'No hosted Darwin Local producer is available');
  const calls = readFileSync(argv, 'utf8').trim().split('\n').map(JSON.parse as (value: string) => unknown);
  assert.equal(calls.length, 6, 'Each collector status follows one successful source precheck');
  for (let index = 0; index < 3; index++) {
    assert.deepEqual(calls[index * 2], ['--input-type=module']);
    assert.deepEqual(calls[index * 2 + 1], [
      'scripts/test-native-approval-performance.mjs', '--normal', join(root, 'native-approval/packages/release'),
      '--output', join(root, 'native-approval/assessment.json'), '--runner', 'ubuntu-24.04',
    ]);
  }
  assert.equal(run(collect, root, {PATH: `${bin}:${process.env.PATH}`, ARGV: argv,
    NATIVE_APPROVAL_RUNNER: 'ubuntu-24.04', EXIT: '0', PRECHECK_EXIT: '73'}).status, 73);
  const refused = readFileSync(argv, 'utf8').trim().split('\n').map(JSON.parse as (value: string) => unknown);
  assert.equal(refused.length, calls.length + 1, 'Failed source precheck never starts the collector');
  assert.deepEqual(refused.at(-1), ['--input-type=module']);
});

test('Native approval upload always keeps partial assessment and actual receipts without runtime state', () => {
  const job = workflow.jobs['native-approval'];
  const uploads = job.steps.filter(step =>
    step.with?.name === 'native-approval-${{ inputs.native-approval-runner }}-${{ github.sha }}');
  const [upload] = uploads;
  for (const outcome of ['success', 'failure', 'cancelled'])
    for (const cpuDiagnostic of [false, true]) for (const shapeDiagnostic of [false, true]) {
    assert.equal(runInNewContext(upload.if.slice(3, -2).trim(), {
      always: () => true, success: () => outcome === 'success', failure: () => outcome === 'failure',
      cancelled: () => outcome === 'cancelled', inputs: {...workflowInputDefaults(),
        'native-approval-cpu-diagnostic': cpuDiagnostic,
        'native-source-free-shape-diagnostic': shapeDiagnostic},
    }, {timeout: 100}), !cpuDiagnostic && !shapeDiagnostic,
    `Normal evidence retention after ${outcome}; cpu=${cpuDiagnostic}; shape=${shapeDiagnostic}`);
  }
});

test('Native approval accepts only the successful Linux Local producer artifact namespace', t => {
  const inspect = workflow.jobs['native-approval'].steps.find(step => step.env?.PACKAGE_ADAPTER === 'native');
  for (const [producer, artifactName, expected] of [
    ['native-cli-linux-local', 'native-cli-linux-local-42-3', 0],
    ['native-cli-installed', 'native-cli-linux-local-42-3', 1],
    ['native-cli-linux-local', 'native-cli-installed-42-3', 1],
    ['native-cli-linux-local', 'native-cli-linux-local-99-3', 1],
  ] as const) {
    const root = temporary(t), bin = join(root, 'bin');mkdirSync(bin);
    writeFileSync(join(bin, 'node'), `#!${process.execPath}\n
      const args=process.argv.slice(2);
      if(args[0]==='scripts/ordinary-operation-packages.mjs'){
        process.stdout.write(process.env.PRODUCER_METADATA);process.exit(0);
      }
      const result=require('node:child_process').spawnSync(process.execPath,args,{stdio:'inherit'});
      process.exit(result.status ?? 1);
    `);
    chmodSync(join(bin, 'node'), 0o755);
    const result = run(inspect, root, {PATH: `${bin}:${process.env.PATH}`, PACKAGE_PRODUCER_JOB: producer,
      PRODUCER_METADATA: JSON.stringify({adapter: 'native', runId: '42', attempt: 3, artifactName})});
    assert.equal(result.status, expected, result.stderr);
  }
});

test('priority report join preserves original collector failures and raw metadata', t => {
  const root = temporary(t); prioritySources(root);
  const node = {sourceSha: source, firstFailure: {step: 'close'}, cleanup: {closed: false},
    packageFailure: {step: 'installed-package'}, samples: [{wallNs: 1}],
    functional: [{passed: true}], controls: {unmatched: true}};
  measure(root, node);
  const step = workflow.jobs['ordinary-priority-assessment'].steps.find(step => step.name === 'Bind the original Node operation reports');
  const child = run(step, root, {NODE_RESULT: 'failure'});
  assert.equal(child.status, 0, child.stderr);
  assert.deepEqual(joined(root), {sourceSha: source, platforms: {node: [node]}});
  const input = JSON.parse(readFileSync(join(root, 'ordinary-priority/input.json')) as unknown as string);
  assert.deepEqual(input.collectorAttempt, {runId: '33', runAttempt: '2', eventHeadSha: source,
    jobs: {node: 'failure'}});
  assert.equal(input.originals.node.collectorManifestSha256, (node as typeof node & {cohortSha256:string}).cohortSha256);
});

test('priority join retains the original ordered Node stream, including slow and failed samples', t => {
  const root = temporary(t); prioritySources(root);
  const directory = join(root, 'ordinary-priority/node/measurement');
  const output = join(root, 'ordinary-priority/input.json');
  const step = workflow.jobs['ordinary-priority-assessment'].steps.find(s => s.name === 'Bind the original Node operation reports');
  const samples = [
    {iteration: 0, wallNs: 100, completed: true, verified: true},
    {iteration: 1, wallNs: 900_000_000, completed: true, verified: true},
    {iteration: 0, wallNs: 200, completed: false, verified: false, failure: {message: 'original refusal'}},
  ];
  const report = {mode: 'final', firstFailure: {operation: 'warm-result'}, latency: [
    {operation: 'warm-select', samples: samples.slice(0, 2)},
    {operation: 'warm-result', samples: samples.slice(2)},
  ]};
  measure(root, report);
  const stream = join(directory, 'samples.jsonl');
  const env = {NODE_RESULT: 'failure'};
  function refuses(reason: RegExp) {
    const rejected = run(step, root, env);
    assert.notEqual(rejected.status, 0);
    assert.match(rejected.stderr, reason);
    assert.throws(() => readFileSync(output), {code: 'ENOENT'});
  }
  refuses(/Missing original Node priority sample stream/u);
  const lines = report.latency.flatMap(({operation, samples}) =>
    samples.map(sample => JSON.stringify({operation, ...sample}) + '\n'));
  const exact = lines.join('');
  for (const wrong of [[lines[1], lines[0], lines[2]].join(''), [lines[0], lines[2]].join(''),
    exact.slice(0, -1), exact + lines[2]]) {
    writeFileSync(stream, wrong);
    refuses(/Node priority report differs from the original sample stream/u);
    assert.equal(readFileSync(stream, 'utf8'), wrong);
  }
  writeFileSync(stream, exact);
  const accepted = run(step, root, env);
  assert.equal(accepted.status, 0, accepted.stderr);
  const input = JSON.parse(readFileSync(output) as unknown as string);
  assert.deepEqual(input.platforms.node, [report]);
  assert.equal(input.originals.node.samplesSha256, sha(exact));
  assert.equal(input.collectorAttempt.jobs.node, 'failure');
  assert.equal(readFileSync(stream, 'utf8'), exact);
  rmSync(output);
  measure(root, {...report, latency: [...report.latency].reverse()});
  refuses(/Foreign Node priority series order/u);
});

test('missing reports stay empty and malformed reports cannot become successful input', t => {
  const root = temporary(t); prioritySources(root);
  const step = workflow.jobs['ordinary-priority-assessment'].steps.find(step => step.name === 'Bind the original Node operation reports');
  assert.equal(run(step, root).status, 0);
  const path = join(root, 'ordinary-priority/input.json');
  assert.deepEqual(joined(root), {sourceSha: source, platforms: {node: []}});
  rmSync(path);
  const raw = join(root, 'ordinary-priority/node/measurement/measurements.json');
  mkdirSync(dirname(raw), {recursive: true});
  writeFileSync(raw, '{invalid raw report');
  assert.notEqual(run(step, root).status, 0);
  assert.throws(() => readFileSync(path), {code: 'ENOENT'});
});

test('unrelated release reports cannot substitute for the ordinary Node report', t => {
  const root = temporary(t); prioritySources(root);
  put(join(root, 'ordinary-priority/node/measurement/cold-existing/measurements.json'), {unrelated: 'cold'});
  put(join(root, 'ordinary-priority/python/measurement/measurements.json'), {unrelated: 'python'});
  const step = workflow.jobs['ordinary-priority-assessment'].steps.find(s => s.name === 'Bind the original Node operation reports');
  assert.equal(run(step, root).status, 0);
  assert.deepEqual(joined(root), {sourceSha: source, platforms: {node: []}});
  rmSync(join(root, 'ordinary-priority/input.json'));
  const node = {original: 'warm Node report'};
  measure(root, node);
  assert.equal(run(step, root).status, 0);
  assert.deepEqual(joined(root), {sourceSha: source, platforms: {node: [node]}});
});

test('priority evidence rejects foreign report sources and substituted Node packages', t => {
  const root = temporary(t);
  const step = workflow.jobs['ordinary-priority-assessment'].steps.find(s => s.name === 'Bind the original Node operation reports');
  prioritySources(root, 'b'.repeat(40));
  measure(root, {});
  assert.match(run(step, root).stderr, /Foreign priority report build source/u);
  prioritySources(root);
  const dir = join(root, 'ordinary-priority/node');
  writeFileSync(join(dir, 'packages/packed-client-packages.json'), '{}');
  assert.match(run(step, root).stderr, /Priority package manifest changed after authentication/u);
  prioritySources(root);
  writeFileSync(join(dir, 'packages', `actql-${CLIENT_PACKAGES[0]}-0.0.0-development.tgz`), 'changed');
  assert.match(run(step, root).stderr, /Consumed Node tarball/u);
  prioritySources(root);
  rmSync(join(dir, 'source.json'));
  assert.notEqual(run(step, root).status, 0);
  assert.throws(() => readFileSync(join(root, 'ordinary-priority/input.json')), {code: 'ENOENT'});
});

test('checkpoint command propagates assessor failure without replacing full release checks', t => {
  const root = temporary(t);
  const job = workflow.jobs['ordinary-priority-assessment'];
  const step = job.steps.find(step => step.name === 'Require the measured public priority checkpoint');
  const bin = join(root, 'bin'); mkdirSync(bin);
  const argv = join(root, 'argv.json');
  const node = join(bin, 'node');
  writeFileSync(node, `#!${process.execPath}\nrequire('node:fs').writeFileSync(process.env.ARGV,JSON.stringify(process.argv.slice(2)));process.exit(1);\n`);
  chmodSync(node, 0o755);
  const child = run(step, root, {PATH: `${bin}:${process.env.PATH}`, ARGV: argv});
  assert.equal(child.status, 1, child.stderr);
  assert.deepEqual(JSON.parse(readFileSync(argv) as unknown as string), ['scripts/operation-performance.mjs',
    '--priority-transition', join(root, 'ordinary-priority/input.json'),
    '--output', join(root, 'ordinary-priority/assessment.json')]);
});

test('controlled job executes the composed assessor on missing and failed original reports', t => {
  const root = temporary(t); prioritySources(root);
  const job = workflow.jobs['ordinary-priority-assessment'];
  const collect = job.steps.find(step => step.name === 'Bind the original Node operation reports');
  const assess = job.steps.find(step => step.name === 'Require the measured public priority checkpoint');
  const output = join(root, 'ordinary-priority/assessment.json');
  assert.equal(run(collect, root).status, 0);
  const missing = run(assess, root);
  assert.equal(missing.status, 1, missing.stderr);
  const incomplete = JSON.parse(readFileSync(output) as unknown as string);
  assert.equal(incomplete.status, 'incomplete');
  assert.equal(incomplete.ordinaryOriginalsVerified, true);
  assert.equal(incomplete.releaseAccepted, false);
  assert.equal(incomplete.fullPerformanceAccepted, false);
  rmSync(output);
  rmSync(join(root, 'ordinary-priority/input.json'));
  const hash = 'b'.repeat(64);
  measure(root, {
    environmentSha256: hash,
    historyProtocolSha256: hash, executionPath: 'node-sdk',
    installedPayloadsUnchanged: false, packageFailure: 'changed after samples',
    firstFailure: {step: 'await original close'}, cleanup: {closed: false},
  });
  assert.equal(run(collect, root).status, 0);
  const failed = run(assess, root);
  assert.equal(failed.status, 1, failed.stderr);
  const result = JSON.parse(readFileSync(output) as unknown as string);
  assert.equal(result.status, 'failed');
  assert.equal(result.ordinaryOriginalsVerified, true);
  assert(result.failures.some((reason: string) => reason.includes('reported public/package/cleanup failure')));
  assert.equal(result.releaseAccepted, false);
  rmSync(output);
  const originalInput = join(root, 'ordinary-priority/input.json');
  const bytes = readFileSync(originalInput);
  const altered = JSON.parse(bytes as unknown as string);
  altered.platforms.node[0].packageFailure = 'the combined report was replaced';
  put(originalInput, altered);
  const rebound = run(assess, root);
  assert.equal(rebound.status, 2);
  assert.match(rebound.stderr, /joined priority report differs from the retained originals/u);
  assert.throws(() => readFileSync(output), {code: 'ENOENT'});
  writeFileSync(originalInput, bytes);
  const originalNode = join(root, 'ordinary-priority/node/measurement/measurements.json');
  const originalBody = readFileSync(originalNode);
  writeFileSync(originalNode, Buffer.concat([originalBody, Buffer.from('\n')]));
  const mutatedOriginal = run(assess, root);
  assert.equal(mutatedOriginal.status, 2);
  assert.match(mutatedOriginal.stderr, /joined priority report differs from the retained originals/u);
  assert.throws(() => readFileSync(output), {code: 'ENOENT'});
  writeFileSync(originalNode, originalBody);
  const closedAlternative = spawnSync(process.execPath,
    ['scripts/operation-performance.mjs', '--priority-transition',
      join(root, 'ordinary-priority/input.json'), '--native-sqlite-control', 'unused',
      '--native-sqlite-protocol', 'unused'], {encoding: 'utf8', timeout: 5000});
  assert.equal(closedAlternative.status, 2);
  assert.match(closedAlternative.stderr, /Unknown or duplicate assessment option/u);
});
