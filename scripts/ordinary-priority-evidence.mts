import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createReadStream} from 'node:fs';
import {lstat, readFile, writeFile} from 'node:fs/promises';
import {isAbsolute, join} from 'node:path';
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
};

function bindPriorityProducerLineage(producerValue: unknown, sourceValue: unknown,
  selection: PriorityProducerSelection) {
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

  assert.equal(producer.adapter, undefined, 'Expected the original Client package producer');
  assert.equal(producer.producerJob, undefined, 'Expected the original Client package job selection');
  assert.equal(source.manifestFile, 'packed-client-packages.json');
  assert.equal(producer.artifactName, `actql-client-packages-${selection.runId}-${producer.attempt}-${selection.sourceSha}`,
    'Foreign original Node priority artifact name');
}

type Evidence = Record<string, unknown>;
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

export async function bindOrdinaryPriorityEvidence(root: string, env: NodeJS.ProcessEnv) {
  const eventHeadSha = env.PACKAGE_EVENT_HEAD_SHA;
  const collectorAttempt = {runId: env.GITHUB_RUN_ID, runAttempt: env.GITHUB_RUN_ATTEMPT,
    eventHeadSha, jobs: {node: env.NODE_RESULT}};
  const directory = join(root, 'node');
  const binding = await readRecord(join(directory, 'source.json'));
  const {sourceSha, sourceTreeSha} = binding;
  assert(typeof sourceSha === 'string' && typeof sourceTreeSha === 'string');
  const producer = await readRecord(join(directory, 'producer.json'));
  bindPriorityProducerLineage(producer, binding, {
    repository: env.GITHUB_REPOSITORY, sourceSha, eventHeadSha,
    runId: env.NODE_PACKAGE_RUN_ID, artifactId: env.NODE_PACKAGE_ARTIFACT_ID,
  });
  const raw = await read(join(directory, 'measurement/measurements.json'), true);
  if (raw === undefined) return {sourceSha, collectorAttempt, platforms: {node: []}, originals: {}};
  const report = record(JSON.parse(raw.toString('utf8')));
  assert.equal(report.sourceSha, sourceSha, 'Foreign priority report build source');
  const original = (await read(join(directory, 'packages', String(binding.manifestFile))))!;
  assert.equal(digest(original), binding.manifestSha256, 'Priority package manifest changed after authentication');
  const manifest = record(JSON.parse(original.toString('utf8')));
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
  const collectorManifestSha256 = digest(derived);
  const measuredOriginal = await verifyNodePrioritySamples(join(directory, 'measurement'), report);
  assert.equal(report.cohortSha256, collectorManifestSha256, 'Priority report belongs to a different package cohort');
  const node = {producer, sourceTreeSha, originalManifestSha256: digest(original),
    collectorManifestSha256, reportSha256: digest(raw), ...measuredOriginal};
  return {sourceSha, collectorAttempt, platforms: {node: [report]}, originals: {node}};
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
