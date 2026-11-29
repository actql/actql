import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
import {pathToFileURL} from 'node:url';
import {join} from 'node:path';
import {runInNewContext} from 'node:vm';
import {parse} from 'yaml';
import {verifyNodeWaitArchive, summarizeNodeWaitProfile} from './test-node-wait-cpu-diagnostic.mjs';

type Step = {name?: string; uses?: string; run?: string; if?: string;
  env?: Record<string, string>; with?: Record<string, string | boolean>};
type Workflow = {on: Record<string, {inputs: Record<string, {type: string; default: boolean | string; required?: boolean}>}>;
  jobs: Record<string, {if: string; steps: Step[]; permissions: unknown; 'runs-on': string; 'timeout-minutes': number}>};
const workflow = parse(readFileSync(new URL('../.github/workflows/performance-matrix.yml', import.meta.url), 'utf8')) as Workflow;
const driver = readFileSync(new URL('./test-node-wait-cpu-diagnostic.mjs', import.meta.url), 'utf8');
const actor = readFileSync(new URL('./fixtures/node-wait-cpu.actor.mjs', import.meta.url), 'utf8');
const hash = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');

test('CPU archive requires both original metadata digest and exact downloaded ZIP bytes', () => {
  const bytes = Buffer.from('original archive fixture'), expected = hash(bytes);
  verifyNodeWaitArchive(bytes, {artifactDigest: 'sha256:' + expected}, expected);
  assert.throws(() => verifyNodeWaitArchive(Buffer.from('changed archive fixture'),
    {artifactDigest: 'sha256:' + expected}, expected));
  assert.throws(() => verifyNodeWaitArchive(bytes, {artifactDigest: 'sha256:' + 'a'.repeat(64)}, expected));
  assert.throws(() => verifyNodeWaitArchive(Buffer.alloc(0), {artifactDigest: 'sha256:' + expected}, expected));
});

function profileFixture() {
  const consumer = '/private/selected-consumer';
  const url = pathToFileURL(join(consumer, 'node_modules/@actql/local-node/runtime.js')).href;
  const frame = (functionName: string, url = '') => ({functionName, url, lineNumber: 3, columnNumber: 7});
  return {consumer, packages: [{name: '@actql/local-node', files: [{path: 'runtime.js', sha256: 'b'.repeat(64)}]}],
    profile: {nodes: [
      {id: 1, callFrame: frame('(root)'), children: [2, 3]},
      {id: 2, callFrame: frame('originalExport', url), children: [4]},
      {id: 3, callFrame: frame('secret/state/key', 'file:///private/foreign/state/key')},
      {id: 4, callFrame: frame('originalRow', url)},
    ], samples: [4, 4, 2, 3]}};
}

test('CPU projection keeps exact installed member attribution and separates self from inclusive samples', () => {
  const f = profileFixture(), result = summarizeNodeWaitProfile(f.profile, f.consumer, f.packages);
  assert.equal(result.samples, 4); assert.equal(result.mainThreadOnly, true);
  assert.equal(result.topSelf.find(row => row.functionName === 'originalExport')!.samples, 1);
  const inclusive = result.topInclusive.find(row => row.functionName === 'originalExport')!;
  assert.equal(inclusive.samples, 3); assert.equal(inclusive.share, 0.75);
  assert.equal(inclusive.member, 'runtime.js'); assert.equal(inclusive.sha256, 'b'.repeat(64));
  assert.equal(inclusive.line, 3); assert.equal(inclusive.column, 7);
  assert.doesNotMatch(JSON.stringify(result), /private|foreign|state\/key|file:\/\//u);
});

test('CPU projection refuses unknown sample identities and cyclic parent chains', () => {
  const mutations: ((f: ReturnType<typeof profileFixture>) => void)[] = [f => f.profile.samples.push(99),
    f => f.profile.nodes[3].children = [2],
    f => f.profile.nodes.push({...f.profile.nodes[1]})];
  for (const mutate of mutations) {
    const f = profileFixture(); mutate(f);
    assert.throws(() => summarizeNodeWaitProfile(f.profile, f.consumer, f.packages));
  }
});

test('Node CPU mode is explicit and keeps default and Native job selection unchanged', () => {
  for (const event of ['workflow_dispatch', 'workflow_call']) {
    const inputs = workflow.on[event].inputs;
    assert(Object.keys(inputs).length <= 25);
    assert.equal(inputs['node-wait-cpu-diagnostic'].type, 'boolean');
    assert.equal(inputs['node-wait-cpu-diagnostic'].default, false);
    for (const name of ['node-wait-event-head', 'node-wait-build-source', 'node-wait-archive-sha256']) {
      assert.equal(inputs[name].type, 'string'); assert.equal(inputs[name].default, '');
    }
  }
  for (const mode of ['normal', 'native-approval-only', 'native-approval-cpu-diagnostic', 'node', 'node-and-native']) {
    const inputs = {'node-wait-cpu-diagnostic': mode.startsWith('node'),
      'native-approval-only': mode === 'native-approval-only' || mode === 'node-and-native',
      'native-approval-cpu-diagnostic': mode === 'native-approval-cpu-diagnostic'};
    const selected = Object.entries(workflow.jobs).filter(([, job]) => runInNewContext(
      job.if.slice(3, -2).replaceAll('needs.registered-cases', "needs['registered-cases']"),
      {inputs, github: {event: {repository: {visibility: 'public', private: false}}},
        toJSON: JSON.stringify, always: () => true, needs: {'registered-cases': {result: 'success'}}},
    )).map(([name]) => name);
    assert.deepEqual(selected, mode.startsWith('node') ? ['node-wait-cpu'] : mode.startsWith('native')
      ? ['native-approval'] : Object.keys(workflow.jobs).filter(name => !['node-wait-cpu', 'native-approval'].includes(name)));
  }
  const job = workflow.jobs['node-wait-cpu'];
  assert.deepEqual(job.permissions, {contents: 'read', actions: 'read'});
  assert.equal(job['runs-on'], 'ubuntu-24.04'); assert.equal(job['timeout-minutes'], 20);
  assert(job.if.includes("visibility == 'public'"));
  assert.equal(job.steps.find(step => step.uses?.startsWith('actions/checkout@'))!.with!['persist-credentials'], false);
  assert.equal(job.steps.find(step => step.uses?.startsWith('actions/setup-node@'))!.with!['node-version'], '22.22.0');
  assert(!job.steps.some(step => step.uses?.includes('performance-matrix')));
  // The checkout needs its authored tooling emitted before reading artifacts.
  // The diagnostic still cannot build or package the product it measures.
  const body = job.steps.flatMap(step => (step.run ?? '').split('\n'))
    .map(line => line.trim()).filter(line => line !== 'npm run build:typescript').join('\n');
  assert.doesNotMatch(body, /moon build|npm (?:pack|run)|operation-performance\.mjs/u);
  // CI registration, including npm script expansion and non-optional execution,
  // is checked by ordinary-operation-packages.test.mjs's shared inventory.
});

test('Node mode needs no placeholder Native input while selected Native validators still require original fields', () => {
  for (const event of ['workflow_dispatch', 'workflow_call']) {
    for (const name of ['native-package-run-id', 'native-package-artifact-id', 'native-package-producer-job']) {
      assert.equal(workflow.on[event].inputs[name].required, false);
      assert.equal(workflow.on[event].inputs[name].default, '');
    }
  }
  assert(!JSON.stringify(workflow.jobs['node-wait-cpu']).includes('inputs.native-package-'));
  for (const name of ['native-approval', 'ordinary-native']) {
    const steps = workflow.jobs[name].steps;
    const validation = steps.findIndex(step => step.run?.includes('inspect-') && step.env?.PACKAGE_PRODUCER_JOB);
    const download = steps.findIndex(step => step.uses?.startsWith('actions/download-artifact@'));
    assert(validation >= 0 && validation < download);
    for (const [key, value] of [['PACKAGE_RUN_ID', 'native-package-run-id'],
      ['PACKAGE_ARTIFACT_ID', 'native-package-artifact-id'], ['PACKAGE_PRODUCER_JOB', 'native-package-producer-job']]) {
      assert.equal(steps[validation].env![key], '${{ inputs.' + value + ' }}');
    }
  }
});

test('original producer and digest precede exact-source checkout and the one consumer', () => {
  const steps = workflow.jobs['node-wait-cpu'].steps;
  const bind = steps.find(step => step.name === 'Verify the original producer source and exact artifact archive')!;
  const consume = steps.find(step => step.name === 'Sample one installed wait with unchanged normal packages')!;
  assert(steps.indexOf(bind) < steps.indexOf(consume));
  const prepare = steps.findIndex(step => step.run?.includes('npm run build:typescript'));
  assert(prepare >= 0 && prepare < steps.indexOf(bind));
  const verify = bind.run!.indexOf('diagnostic.mjs" artifact');
  assert(verify >= 0 && verify < bind.run!.indexOf('bash scripts/ci-checkout-artifact-source.sh "$source_sha"'));
  assert.equal(bind.env!.PACKAGE_EVENT_HEAD_SHA, '${{ inputs.node-wait-event-head }}');
  assert.equal(bind.env!.PACKAGE_BUILD_SOURCE_SHA, '${{ inputs.node-wait-build-source }}');
  assert.equal(bind.env!.PACKAGE_ARCHIVE_SHA256, '${{ inputs.node-wait-archive-sha256 }}');
  assert(driver.includes("inspectPerformancePackageProducer({ ...options, packages, adapter: 'node' })"));
  assert(driver.includes("assert.equal(binding.sourceSha, process.env.PACKAGE_BUILD_SOURCE_SHA)"));
  assert(driver.includes("verifyNodeWaitArchive(result, producer, options.expectedDigest)"));
  assert(driver.includes('normalLifecycle: true'));
  assert(driver.includes("join(root, 'scripts/fixtures/record-approval/scoped-fds.fixture.mjs')"));
  assert(driver.includes("join(prepared.consumer, 'scoped-fds.fixture.mjs')"));
  assert(actor.includes("new URL('./scoped-fds.fixture.mjs', import.meta.url).href"));
  assert(driver.includes('verifyNodeBenchmarkPackages(prepared.manifest, prepared.manifestPath, prepared.consumer)'));
  assert(driver.includes('assert.deepEqual(checkoutState(root), source)'));
  for (const step of steps.filter(step => step.run)) {
    const shell = spawnSync('bash', ['-n'], {input: step.run, encoding: 'utf8'});
    assert.equal(shell.status, 0, shell.stderr);
  }
});

test('one wait is profiled with existing budgets while original all EOF and first close are retained', () => {
  assert.equal([...actor.matchAll(/client\.startSource\(/gu)].length, 1);
  assert.equal([...actor.matchAll(/run\.wait\(/gu)].length, 1);
  assert.equal([...actor.matchAll(/post\('Profiler.start'\)/gu)].length, 1);
  assert(actor.indexOf("span('profiler-setup'") < actor.indexOf("span('wait-100000'"));
  assert(actor.indexOf("span('profiler-stop'") < actor.indexOf("span('all-100000'"));
  assert(actor.includes('sourceFreeMaxWork: 30000000'));
  assert(actor.includes('retainedBytes: 1073741824, executionBytes: 1073741824'));
  assert(actor.includes('report.stream = { rows, eof: true, exact: true }'));
  assert(actor.includes("span('FIRST-close', () => client.close())"));
  assert(actor.includes('report.aliveScopedFD, { before: 0, after: 0 }'));
  assert.doesNotMatch(actor, /client\.attach|client\.approve|client\.cancel|startSource.*retry/u);
});

test('only sanitized CPU summary and original artifact metadata are uploaded, including incomplete outcomes', () => {
  const upload = workflow.jobs['node-wait-cpu'].steps.at(-1)!;
  const path = upload.with!.path;
  assert(typeof path === 'string');
  assert.equal(upload.if, 'always()');
  assert.deepEqual(path.trim().split('\n'), [
    '${{ runner.temp }}/node-wait-cpu/cpu.json', '${{ runner.temp }}/node-wait-cpu/cpu-pending.json',
    '${{ runner.temp }}/node-wait-cpu/producer.json',
    '${{ runner.temp }}/node-wait-cpu/source.json',
    '${{ runner.temp }}/node-wait-cpu/packages/packed-client-packages.json',
  ]);
  assert.doesNotMatch(path, /cpuprofile|state|original-ref|consumer\.json|\.zip|installed/u);
  assert(driver.includes("report.failure = { stage, name: error.name, code: error.code ?? null }"));
});
