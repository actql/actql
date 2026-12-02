import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createReadStream} from 'node:fs';
import {lstat, readFile, writeFile} from 'node:fs/promises';
import {basename, dirname, isAbsolute, join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {isDeepStrictEqual} from 'node:util';
import {DEFAULT_ARTIFACT_LIMITS} from './ci-artifact-reader.mjs';
import {CLIENT_PACKAGES} from './packed-client-packages.mjs';

const positiveId = (value: unknown) => /^[1-9][0-9]*$/u.test(String(value ?? ''));

type PriorityProducerSelection = {
  repository: unknown;
  sourceSha: unknown;
  eventHeadSha: unknown;
  runId: unknown;
  artifactId: unknown;
  producerJob?: unknown;
};

function bindPriorityProducerLineage(adapter: 'node' | 'python', producerValue: unknown,
  sourceValue: unknown, selection: PriorityProducerSelection) {
  assert(producerValue && typeof producerValue === 'object' && !Array.isArray(producerValue),
    'Missing original priority package producer');
  assert(sourceValue && typeof sourceValue === 'object' && !Array.isArray(sourceValue),
    'Missing original priority build source');
  const producer = producerValue as Record<string, unknown>, source = sourceValue as Record<string, unknown>;
  assert(typeof selection.repository === 'string' && /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/u.test(selection.repository),
    'Exact priority repository required');
  assert(typeof selection.sourceSha === 'string' && /^[a-f0-9]{40}$/u.test(selection.sourceSha),
    'Exact priority build source required');
  assert(typeof selection.eventHeadSha === 'string' && /^[a-f0-9]{40}$/u.test(selection.eventHeadSha),
    'Exact priority event head required');
  assert(typeof selection.runId === 'string' && positiveId(selection.runId) &&
    typeof selection.artifactId === 'string' && positiveId(selection.artifactId),
    'Exact selected priority producer run and artifact required');
  assert.equal(source.sourceSha, selection.sourceSha, 'Foreign priority package build source');
  assert(typeof source.sourceTreeSha === 'string' && /^[a-f0-9]{40}$/u.test(source.sourceTreeSha),
    'Missing original priority package source tree');
  for (const field of ['repository', 'eventHeadSha', 'runId', 'artifactId'] as const)
    assert.equal(producer[field], selection[field], 'Foreign selected priority producer ' + field);
  for (const field of ['repository', 'eventHeadSha', 'runId', 'artifactId', 'attempt',
    'producerJobId', 'artifactName', 'artifactDigest', 'adapter', 'producerJob'] as const)
    assert.equal(source[field], producer[field], 'Priority source and producer differ in ' + field);
  const jobId = producer.producerJobId;
  assert(typeof producer.attempt === 'number' && Number.isSafeInteger(producer.attempt) && producer.attempt > 0 &&
    (typeof jobId === 'string' || typeof jobId === 'number' && Number.isSafeInteger(jobId)) && positiveId(jobId),
    'Missing original priority producer attempt or job');
  assert(typeof producer.artifactDigest === 'string' && /^sha256:[a-f0-9]{64}$/u.test(producer.artifactDigest),
    'Missing original priority producer artifact digest');
  assert(typeof source.manifestSha256 === 'string' && /^[a-f0-9]{64}$/u.test(source.manifestSha256),
    'Missing original priority package manifest digest');

  if (adapter === 'node') {
    assert.equal(producer.adapter, undefined, 'Expected the original Client package producer');
    assert.equal(producer.producerJob, undefined, 'Expected the original Client package job selection');
    assert.equal(source.manifestFile, 'packed-client-packages.json');
    assert.equal(producer.artifactName, `actql-client-packages-${selection.runId}-${producer.attempt}-${selection.sourceSha}`,
      'Foreign original Node priority artifact name');
    return;
  }
  assert.equal(producer.adapter, 'python', 'Expected the original Python wheel producer');
  assert(typeof selection.producerJob === 'string' && selection.producerJob.length > 0,
    'Exact selected Python priority producer job required');
  assert.equal(producer.producerJob, selection.producerJob, 'Foreign selected Python priority producer job');
  assert.equal(source.manifestFile, 'cohort.json');
  const platform = (['linux-x64', 'darwin-arm64'] as const).find(candidate =>
    producer.artifactName === `python-wheel-acceptance-${candidate}-${selection.runId}-${producer.attempt}`);
  assert(platform, 'Foreign original Python priority artifact name');
  return platform;
}

type Evidence = Record<string, unknown>;
type Adapter = 'node' | 'python';
const adapters = ['node', 'python'] as const;
const digest = (body: Buffer) => createHash('sha256').update(body).digest('hex');
const sha = /^[a-f0-9]{64}$/u;

function record(value: unknown): Evidence {
  assert(value !== null && typeof value === 'object' && !Array.isArray(value), 'Expected an original priority record');
  return value as Evidence;
}

function rows(value: unknown): Evidence[] {
  assert(Array.isArray(value), 'Expected original priority rows');
  return value.map(record);
}

async function read(path: string, optional = false) {
  try {
    const info = await lstat(path);
    assert(info.isFile() && info.size > 0 && info.size <= 16 * 1024 ** 2, 'Expected bounded priority evidence: ' + path);
    return await readFile(path);
  } catch (error) {
    if (optional && (error as NodeJS.ErrnoException).code === 'ENOENT') return undefined;
    throw error;
  }
}

async function readRecord(path: string) {
  return record(JSON.parse((await read(path))!.toString('utf8')));
}

async function verifyNodePrioritySamples(directory: string, report: Evidence) {
  const operations = ['warm-select', 'warm-result'];
  const series = report.latency === undefined ? [] : rows(report.latency);
  const expected = series.flatMap((entry, index) => {
    const operation = operations[index];
    assert(operation !== undefined && entry.operation === operation, 'Foreign Node priority series order');
    return rows(entry.samples).map(sample => {
      assert(!Object.hasOwn(sample, 'operation'), 'Foreign operation inside an original Node priority sample');
      return JSON.stringify({operation, ...sample}) + '\n';
    });
  });
  const original = await read(join(directory, 'samples.jsonl'), true);
  if (original === undefined) {
    assert.equal(expected.length, 0, 'Missing original Node priority sample stream');
    return {};
  }
  assert(original.equals(Buffer.from(expected.join(''))), 'Node priority report differs from the original sample stream');
  return {samplesSha256: digest(original)};
}

async function verifyPythonPriorityChild(directory: string, report: Evidence) {
  const command = await readRecord(join(directory, 'priority.command.json'));
  assert.deepEqual(command, report.command, 'Foreign original Python priority wait');
  for (const stream of ['stdout', 'stderr']) {
    const body = await readFile(join(directory, 'priority.' + stream));
    assert(body.length <= 4 * 1024 ** 2);
    assert.equal(command[stream], body.toString('utf8'), 'Foreign original Python priority child output');
  }
  assert.equal(command.code, 0, 'Unsuccessful Python priority child');
  const config = await readRecord(join(directory, 'priority-config.json'));
  assert(typeof command.cwd === 'string' && isAbsolute(command.cwd));
  assert(typeof config.venv === 'string' && isAbsolute(config.venv));
  assert.equal(command.executable, join(config.venv, 'bin/python'), 'Foreign Python priority interpreter');
  assert.equal(config.selection, 'priority-transition');
  assert.equal(config.mode, report.mode);
  assert.equal(config.resultPath, join(command.cwd, 'priority-child.json'));
  assert.equal(config.stateId, join(command.cwd, 'new-state'));
  assert(Array.isArray(command.args) && command.args.length === 5);
  const script = command.args[2];
  assert(typeof script === 'string' && isAbsolute(script) &&
    basename(script) === 'benchmark-ordinary-processes.py' && basename(dirname(script)) === 'scripts');
  assert.deepEqual(command.args, ['-I', '-B', script, '--sample', join(command.cwd, 'priority-config.json')]);
  const childBytes = (await read(join(directory, 'priority-child.json')))!;
  const child = record(JSON.parse(childBytes.toString('utf8')));
  assert(typeof child.pid === 'number' && Number.isSafeInteger(child.pid) && child.pid > 0 &&
    typeof child.hostId === 'string' && child.hostId.length > 0);
  assert.equal(child.pid, command.pid, 'Foreign Python priority child PID');
  assert.equal(child.stateId, config.stateId, 'Foreign Python priority child state');
  assert.deepEqual(child.environment, report.observedEnvironment);
  assert.equal(report.environmentSha256, digest(Buffer.from(JSON.stringify(child.environment))));
  for (const key of ['cleanup', 'savedOriginals', 'publicCallAttempts', 'firstQuery', 'firstFailure', 'stoppedAt',
    'moduleImportAndOpen', 'priorityTiming']) assert.deepEqual(child[key], report[key], 'Changed Python priority child ' + key);
  const timing = record(child.priorityTiming);
  assert([command.startedNs, timing.openStartNs, timing.closedNs, command.endedNs]
    .every(value => typeof value === 'number' && Number.isSafeInteger(value)), 'Missing original Python priority wait bounds');
  assert(Number(command.startedNs) <= Number(timing.openStartNs) &&
    Number(timing.closedNs) <= Number(command.endedNs), 'Python priority timing escaped the original child wait');
  const originalCalls = record(child.publicCallAttempts);
  assert.equal(originalCalls.open, 1);
  assert.equal(originalCalls.close, 1);
  assert.equal(record(child.cleanup).closed, true);
  assert.equal(child.sampleStreamFailure, undefined, 'Incomplete original Python priority stream');
  const binding = {cohortSha256: report.cohortSha256, environmentSha256: report.environmentSha256,
    historyProtocolSha256: report.historyProtocolSha256};
  const first = record(child.firstQuery);
  const originalSamples = [{operation: 'first-query', ...first}];
  const expected = rows(child.latency).map(series => {
    const samples = rows(series.samples).map(sample => {
      originalSamples.push({operation: String(series.operation), ...sample});
      return {...sample, ...binding, fixtureSha256: series.fixtureSha256};
    });
    return {...series, ...binding, mode: report.mode, firstQuery: first, profiled: false,
      load: 'isolated', samples};
  });
  for (const sample of originalSamples.map(record)) {
    assert.equal(sample.pid, child.pid);
    assert.equal(sample.hostId, child.hostId);
    assert.equal(sample.stateId, child.stateId);
  }
  assert.deepEqual(expected, report.latency, 'Python priority report changed the waited child samples');
  const raw = (await read(join(directory, 'priority-samples.jsonl')))!;
  const lines = raw.toString('utf8').split('\n');
  assert.equal(lines.pop(), '', 'Incomplete Python priority sample stream');
  assert.deepEqual(lines.map(line => JSON.parse(line)), originalSamples, 'Changed original Python priority sample stream');
  const custody = await readRecord(join(directory, 'priority-durable-originals.json'));
  assert.deepEqual(custody, report.durableOriginals, 'Changed original Python priority durable custody');
  assert.equal(custody.childSha256, digest(childBytes), 'Durable custody belongs to another Python priority child');
  return {childSha256: digest(childBytes), samplesSha256: digest(raw)};
}

export async function bindOrdinaryPriorityEvidence(root: string, env: NodeJS.ProcessEnv) {
  const eventHeadSha = env.PACKAGE_EVENT_HEAD_SHA;
  const collectorAttempt = {runId: env.GITHUB_RUN_ID, runAttempt: env.GITHUB_RUN_ATTEMPT,
    eventHeadSha, jobs: {node: env.NODE_RESULT, python: env.PYTHON_RESULT}};
  const platforms: Record<Adapter, Evidence[]> = {node: [], python: []};
  const originals: Partial<Record<Adapter, Evidence>> = {};
  let sourceSha: string | undefined;
  let treeSha: string | undefined;
  for (const adapter of adapters) {
    const directory = join(root, adapter);
    const raw = await read(join(directory, 'measurement/measurements.json'), true);
    const source = await read(join(directory, 'source.json'), true);
    if (source === undefined) {
      assert.equal(raw, undefined, 'Unbound original priority report: ' + adapter);
      assert.notEqual(collectorAttempt.jobs[adapter], 'success', 'Missing successful collector source: ' + adapter);
      continue;
    }
    const binding = record(JSON.parse(source.toString('utf8')));
    assert(typeof binding.sourceSha === 'string' && typeof binding.sourceTreeSha === 'string');
    const producer = await readRecord(join(directory, 'producer.json'));
    const producerPlatform = bindPriorityProducerLineage(adapter, producer, binding, {
      repository: env.GITHUB_REPOSITORY, sourceSha: binding.sourceSha, eventHeadSha,
      runId: adapter === 'node' ? env.NODE_PACKAGE_RUN_ID : env.PYTHON_PACKAGE_RUN_ID,
      artifactId: adapter === 'node' ? env.NODE_PACKAGE_ARTIFACT_ID : env.PYTHON_PACKAGE_ARTIFACT_ID,
      ...(adapter === 'python' ? {producerJob: env.PYTHON_PACKAGE_PRODUCER_JOB} : {}),
    });
    sourceSha ??= binding.sourceSha;
    treeSha ??= binding.sourceTreeSha;
    assert.equal(binding.sourceSha, sourceSha, 'Different priority adapter build sources');
    assert.equal(binding.sourceTreeSha, treeSha, 'Different priority adapter source trees');
    if (raw === undefined) continue;
    const report = record(JSON.parse(raw.toString('utf8')));
    assert.equal(report.sourceSha, sourceSha, 'Foreign priority report build source');
    const original = (await read(join(directory, 'packages', String(binding.manifestFile))))!;
    assert.equal(digest(original), binding.manifestSha256, 'Priority package manifest changed after authentication');
    const manifest = record(JSON.parse(original.toString('utf8')));
    let collectorManifestSha256 = digest(original);
    let measuredOriginal;
    if (adapter === 'node') {
      assert.equal(manifest.revision, sourceSha);
      const originalTars = record(manifest.tarballs);
      const derived = (await read(join(directory, 'packages/ordinary-operation-packages.json')))!;
      const consumed = record(JSON.parse(derived.toString('utf8')));
      assert.equal(consumed.sourceSha, sourceSha);
      assert.deepEqual(Object.keys(originalTars).sort(), [...CLIENT_PACKAGES].sort());
      const consumedPackages = rows(consumed.packages);
      assert.equal(consumedPackages.length, CLIENT_PACKAGES.length);
      for (const name of CLIENT_PACKAGES) {
        const found = consumedPackages.filter(item => item.name === '@actql/' + name);
        assert.equal(found.length, 1, 'Absent or repeated consumed Node tarball ' + name);
        const pkg = found[0]!;
        assert(typeof pkg.sha256 === 'string' && sha.test(pkg.sha256));
        assert.equal(pkg.sha256, originalTars[name], 'Consumed Node tarball differs from original ' + name);
        const file = `actql-${name}-0.0.0-development.tgz`;
        assert.equal(pkg.file, file);
        const archive = join(directory, 'packages', file);
        const info = await lstat(archive);
        assert(info.isFile() && info.size > 0 && info.size <= DEFAULT_ARTIFACT_LIMITS.maxMemberBytes &&
          info.size === pkg.bytes, 'Consumed Node tarball byte count differs from original ' + name);
        const hash = createHash('sha256');
        for await (const chunk of createReadStream(archive)) hash.update(chunk);
        assert.equal(hash.digest('hex'), pkg.sha256, 'Consumed Node tarball bytes changed ' + name);
      }
      collectorManifestSha256 = digest(derived);
      measuredOriginal = await verifyNodePrioritySamples(join(directory, 'measurement'), report);
    } else {
      assert.equal(manifest.source_sha, sourceSha);
      assert.equal(manifest.platform, producerPlatform);
      assert.equal(report.packageVersion, manifest.package_version, 'Foreign original Python priority package version');
      if (collectorAttempt.jobs.python === 'success') measuredOriginal = await verifyPythonPriorityChild(join(directory, 'measurement'), report);
    }
    assert.equal(report.cohortSha256, collectorManifestSha256, 'Priority report belongs to a different package cohort');
    platforms[adapter].push(report);
    originals[adapter] = {producer, sourceTreeSha: treeSha, originalManifestSha256: digest(original),
      collectorManifestSha256, reportSha256: digest(raw), ...measuredOriginal};
  }
  assert(sourceSha !== undefined, 'Missing original priority build source');
  return {sourceSha, collectorAttempt, platforms, originals};
}

export async function verifyOrdinaryPriorityEvidence(root: string, input: unknown, env: NodeJS.ProcessEnv) {
  const joined = record(input);
  if (joined.collectorAttempt === undefined || joined.originals === undefined) return false;
  const original = await bindOrdinaryPriorityEvidence(root, env);
  assert(isDeepStrictEqual(joined, original), 'The joined priority report differs from the retained originals');
  return true;
}

const [root, output] = process.argv.slice(2);
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  assert(root && output && isAbsolute(root) && isAbsolute(output));
  const result = await bindOrdinaryPriorityEvidence(root, process.env);
  await writeFile(output, JSON.stringify(result, null, 2) + '\n', {flag: 'wx'});
}
