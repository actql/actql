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
  for (const mutate of [f => f.profile.samples.push(99),
    f => f.profile.nodes[3].children = [2],
    f => f.profile.nodes.push({...f.profile.nodes[1]})] satisfies ((f: ReturnType<typeof profileFixture>) => void)[]) {
    const f = profileFixture(); mutate(f);
    assert.throws(() => summarizeNodeWaitProfile(f.profile, f.consumer, f.packages));
  }
});

test('original producer and digest precede exact-source checkout and the one consumer', () => {
  const steps = workflow.jobs['node-wait-cpu'].steps;
  const bind = steps.find(step => step.name === 'Verify the original producer source and exact artifact archive')!;
  const consume = steps.find(step => step.name === 'Sample one installed wait with unchanged normal packages')!;
  const prepare = steps.findIndex(step => step.run?.includes('npm run build:typescript'));
  const verify = bind.run!.indexOf('diagnostic.mjs" artifact');
  assert.match(driver, /inspectPerformancePackageProducer\(\{\s*\.\.\.options,\s*packages,\s*adapter:\s*'node'\s*\}\)/u);
  assert(driver.includes("assert.equal(binding.sourceSha, process.env.PACKAGE_BUILD_SOURCE_SHA)"));
  assert(driver.includes("verifyNodeWaitArchive(result, producer, options.expectedDigest)"));
  assert(driver.includes('normalLifecycle: true'));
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
  assert.match(actor, /report\.stream = \{\s*rows, eof: true, exact: true\s*\}/u);
  assert(actor.includes("span('FIRST-close', () => client.close())"));
  assert.match(actor, /report\.aliveScopedFD, \{\s*before: 0, after: 0\s*\}/u);
  assert.doesNotMatch(actor, /client\.attach|client\.approve|client\.cancel|startSource.*retry/u);
});
