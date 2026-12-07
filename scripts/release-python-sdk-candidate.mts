import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {openArtifactZip} from './ci-artifact-reader.mjs';
import type {ReleaseTarget} from './release-policy.mjs';

export const sdkPlatforms = ['linux-x64', 'darwin-arm64'] as const;
export const sdkCandidateFile = 'python-sdk-candidate.json';
const repository = 'actql/actql';
const receiptFile = 'acceptance.json';
export const maxSdkWheelBytes = 16 * 1024 * 1024;
export const maxSdkCandidateBytes = 65536;
const sha256 = /^[a-f0-9]{64}$/u;
const originalZipName = (platform: SdkPlatform) => `${platform}.zip`;
const hash = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
const utf8 = new TextDecoder('utf-8', {fatal: true});
type SdkPlatform = typeof sdkPlatforms[number];
export type SdkProducerArchives = Record<SdkPlatform, string>;

function fields(value: unknown, keys: readonly string[]): asserts value is Record<string, unknown> {
  assert(value && typeof value === 'object' && !Array.isArray(value), 'Invalid SDK candidate evidence object');
  assert.deepEqual(Object.keys(value).sort(), [...keys].sort(), 'Unexpected SDK candidate evidence fields');
}

function id(value: unknown): asserts value is number {
  assert(typeof value === 'number' && Number.isSafeInteger(value) && value > 0, 'Invalid SDK Actions identity');
}

export function readSdkCandidatePair(bytes: Buffer, source: string, version: string, target: ReleaseTarget) {
  assert.equal(target.ecosystem, 'pypi');
  assert.deepEqual([...target.platforms].sort(), [...sdkPlatforms].sort(), 'The SDK target requires Linux x64 and Darwin arm64');
  const value: unknown = JSON.parse(utf8.decode(bytes));
  fields(value, ['repository', 'sourceSha', 'packageVersion', 'runId', 'attempt', 'producers']);
  assert.equal(value.repository, repository, 'Foreign SDK candidate repository');
  assert.equal(value.sourceSha, source, 'Foreign SDK candidate source');
  assert.equal(value.packageVersion, version, 'Foreign SDK candidate version');
  const {runId, attempt} = value;
  id(runId); id(attempt);
  const producers = value.producers;
  assert(Array.isArray(producers) && producers.length === sdkPlatforms.length, 'Both original SDK platform producers are required');
  const selected = sdkPlatforms.map((platform, index) => {
    const original: unknown = producers[index];
    fields(original, ['platform', 'jobId', 'artifactId', 'archiveSha256']);
    assert.equal(original.platform, platform, 'Foreign SDK producer platform');
    const {jobId, artifactId, archiveSha256} = original;
    id(jobId); id(artifactId);
    assert(typeof archiveSha256 === 'string' && sha256.test(archiveSha256), 'Invalid SDK producer ZIP digest');
    return {platform, jobId, artifactId, archiveSha256, file: originalZipName(platform),
      artifactName: `python-sdk-release-${source}-${runId}-${attempt}-${platform}`};
  });
  for (const field of ['jobId', 'artifactId'] as const)
    assert.equal(new Set(selected.map(item => item[field])).size, selected.length, `SDK producers must have distinct ${field}`);
  return {repository, sourceSha: source, runId, attempt, version, producers: selected};
}

type SdkPair = ReturnType<typeof readSdkCandidatePair>;
type RunIdentity = {id: number; run_attempt: number; head_sha: string; path: string; event: string; status: string;
  repository: {id: number; full_name: string}; head_repository: {id: number; full_name: string}};
type JobIdentity = {id: number; run_id: number; run_attempt: number; head_sha: string; name: string;
  status: string; conclusion: string; steps: {name: string; status: string; conclusion: string}[]};
type ArtifactIdentity = {id: number; name: string; digest: string; expired: boolean;
  workflow_run: {id: number; head_sha: string; repository_id: number; head_repository_id: number}};

export async function verifySdkCandidateOrigin(pair: SdkPair, fetchMetadata: typeof fetch) {
  async function get<T>(path: string): Promise<T> {
    const response = await fetchMetadata(`https://api.github.com/repos/${repository}/actions/${path}`, {
      method: 'GET', headers: {accept: 'application/vnd.github+json'}, credentials: 'omit',
      redirect: 'error', signal: AbortSignal.timeout(30_000),
    });
    assert(response.ok, `Cannot read original SDK Actions metadata: ${response.status}`);
    assert(response.body, 'SDK Actions metadata is missing its body');
    const reader = response.body.getReader(), chunks: Uint8Array[] = [];
    let bytes = 0;
    try {
      while (true) {
        const chunk = await reader.read();
        if (chunk.done) break;
        bytes += chunk.value.length;
        assert(bytes <= 4 * 1024 * 1024, 'SDK Actions metadata exceeds its byte bound');
        chunks.push(chunk.value);
      }
    } catch (error) {
      await reader.cancel().catch(() => {});
      throw error;
    } finally {reader.releaseLock();}
    return JSON.parse(utf8.decode(Buffer.concat(chunks)));
  }

  const run = await get<RunIdentity>(`runs/${pair.runId}/attempts/${pair.attempt}`);
  assert.equal(run.id, pair.runId, 'Foreign SDK Actions run');
  assert.equal(run.run_attempt, pair.attempt, 'Foreign SDK Actions attempt');
  assert.equal(run.head_sha, pair.sourceSha, 'Foreign SDK Actions source');
  assert.equal(run.path.split('@')[0], '.github/workflows/release-candidate.yml', 'Expected the original Release candidate workflow');
  assert.equal(run.event, 'workflow_dispatch', 'SDK acceptance requires a dispatched fixed source');
  assert.equal(run.status, 'completed', 'SDK candidate run has not completed');
  assert.equal(run.repository.full_name, repository, 'Foreign SDK run repository');
  id(run.repository.id);
  assert.equal(run.head_repository.id, run.repository.id, 'Foreign SDK run head repository');

  await Promise.all(pair.producers.map(async producer => {
    const [job, artifact] = await Promise.all([
      get<JobIdentity>(`jobs/${producer.jobId}`),
      get<ArtifactIdentity>(`artifacts/${producer.artifactId}`),
    ]);
    assert.deepEqual([job.id, job.run_id, job.run_attempt, job.head_sha, job.name],
      [producer.jobId, pair.runId, pair.attempt, pair.sourceSha, `Python SDK release consumer (${producer.platform})`],
      'Foreign SDK acceptance job');
    assert(job.status === 'completed' && job.conclusion === 'success', 'SDK platform job did not accept the wheel');
    for (const name of ['Build and accept the candidate actql-sdk wheel', 'Retain the exact accepted SDK wheel']) {
      const steps = job.steps.filter(step => step.name === name);
      assert(steps.length === 1 && steps[0].status === 'completed' && steps[0].conclusion === 'success',
        `Missing successful SDK acceptance step: ${name}`);
    }
    assert.deepEqual([artifact.id, artifact.name, artifact.digest, artifact.expired,
      artifact.workflow_run.id, artifact.workflow_run.head_sha, artifact.workflow_run.repository_id, artifact.workflow_run.head_repository_id],
    [producer.artifactId, producer.artifactName, 'sha256:' + producer.archiveSha256, false,
      pair.runId, pair.sourceSha, run.repository.id, run.repository.id], 'Foreign SDK producer artifact or ZIP digest');
  }));
}

export function readSdkAcceptanceReceipt(value: unknown, platform: SdkPlatform, source: string, version: string, wheel: string) {
  fields(value, ['platform', 'sourceSha', 'packageName', 'packageVersion', 'wheel', 'wheelSha256', 'acceptedPythonVersions']);
  assert.equal(value.platform, platform, 'Foreign SDK receipt platform');
  assert.equal(value.sourceSha, source, 'Foreign SDK receipt source');
  assert.equal(value.packageName, 'actql-sdk', 'Foreign SDK receipt package');
  assert.equal(value.packageVersion, version, 'Foreign SDK receipt version');
  assert.equal(value.wheel, wheel, 'Foreign SDK receipt wheel filename');
  assert(typeof value.wheelSha256 === 'string' && sha256.test(value.wheelSha256), 'Invalid SDK receipt wheel digest');
  assert(Array.isArray(value.acceptedPythonVersions) && value.acceptedPythonVersions.length > 0 &&
    value.acceptedPythonVersions.every(value => typeof value === 'string' && /^3\.[0-9]+\.[0-9]+$/u.test(value)),
  'Missing original SDK Python acceptance versions');
  return value.wheelSha256;
}

export async function readSdkCandidateArchives(pair: SdkPair, paths: SdkProducerArchives) {
  fields(paths, sdkPlatforms);
  const file = `actql_sdk-${pair.version}-py3-none-any.whl`;
  let selected: Buffer | undefined;
  let wheelSha256: string | undefined;
  const archives = [];
  for (const producer of pair.producers) {
    const path = paths[producer.platform];
    assert(typeof path === 'string' && path.length > 0, 'Missing original SDK ZIP path');
    const archive = await openArtifactZip(path, {expectedSha256: producer.archiveSha256,
      limits: {maxCompressedBytes: maxSdkWheelBytes, maxMemberBytes: maxSdkWheelBytes,
        maxTotalBytes: maxSdkWheelBytes + maxSdkCandidateBytes, maxEntries: 4,
        maxJsonBytes: maxSdkCandidateBytes}});
    try {
      assert.deepEqual(archive.entries.map(entry => entry.path).sort(), [receiptFile, file],
        'SDK artifact must contain exactly the original receipt and wheel');
      const receipt = readSdkAcceptanceReceipt(await archive.json(receiptFile), producer.platform, pair.sourceSha, pair.version, file);
      const wheel = await archive.read(file);
      assert(wheel.length > 0 && hash(wheel) === receipt, 'Original SDK wheel digest mismatch');
      if (selected === undefined) {selected = wheel; wheelSha256 = receipt;}
      else assert(receipt === wheelSha256 && selected.equals(wheel), 'Linux and Darwin must accept the identical SDK wheel');
      archives.push({file: producer.file, path, sha256: producer.archiveSha256, bytes: archive.compressedBytes});
    } catch (failure) {
      try {await archive.close();}
      catch (closeFailure) {
        throw new AggregateError([failure, closeFailure], 'SDK producer archive verification and close failed', {cause: failure});
      }
      throw failure;
    }
    await archive.close();
  }
  assert(selected && wheelSha256);
  return {file, wheel: selected, sha256: wheelSha256, archives};
}
