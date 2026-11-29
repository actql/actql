// Anonymous registry read evidence and exact streamed byte comparison.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {lstat, readFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {publishedVersion, verifyPackageRelease} from './package-release.mjs';
import {verifyNativeCliRelease} from './native-cli-release.mjs';
import {verifyReleaseSet} from './release-set-verification.mjs';
import type {FixedReleaseManifest} from './release-set-verification.mjs';

type RegistryArtifact = {
  name: string;
  version: string;
  bytes: number;
  sha256: string;
  ecosystem: string;
  file: string;
  integrity?: string;
};
type NpmPackage = RegistryArtifact & {ecosystem: 'npm'; integrity: string};
type ManifestPackage = Omit<NpmPackage, 'ecosystem'>;
type VerifiedCohort = {sourceSha: string; packages: readonly ManifestPackage[]};
type VerifyCohort = (directory: string) => Promise<VerifiedCohort>;
type RequestEvidence = {url: string; status: number; bytes?: number; sha256?: string; integrity?: string};
type FetchResponse = typeof fetch;
type RegistryRequest = (url: string, fetchResponse: FetchResponse) => Promise<Response>;
type MetadataReply = {status: 404; body?: never} | {status: 200; body: unknown};
type NpmMetadata = {name?: unknown; version?: unknown; dist?: {integrity?: unknown; tarball?: unknown}};
type ObservationBase = {name: string; version: string; file: string};
type Observation = ObservationBase & {state: 'present' | 'absent' | 'conflict' | 'unknown';
  identity?: ReturnType<typeof identity>};
type Issue = ObservationBase & {state: 'conflict' | 'unknown'; reason: string};
type FixedArtifact = FixedReleaseManifest['artifacts'][number];
type TargetObservation = Observation & Pick<FixedArtifact, 'targetId'>;
type TargetIssue = Issue & Pick<FixedArtifact, 'targetId'>;
type Channel = {targetId: string; name: string; channel: string};
type ChannelObservation = Channel & ({state: 'present'; version: string} | {state: 'absent' | 'unknown'});
type PythonRegistryFile = {filename?: unknown; digests?: {sha256?: unknown}; size?: unknown;
  packagetype?: unknown; yanked?: unknown; url?: unknown};
type PythonRegistryMetadata = {urls?: unknown; info?: {name?: unknown; version?: unknown}};

export class RegistryUnavailable extends Error {}
export class RegistryConflict extends Error {}
export function unavailable(message: string): never {
  throw new RegistryUnavailable(message);
}
export function conflict(message: string): never {
  throw new RegistryConflict(message);
}
export function fields<Value extends object, Key extends keyof Value>(record: Value, names: readonly Key[]): Pick<Value, Key> {
  return Object.fromEntries(names.map(name => [name, record[name]])) as Pick<Value, Key>;
}
export const identity = (artifact: RegistryArtifact) => fields(artifact, ['name', 'version', 'bytes', 'sha256',
  ...(artifact.ecosystem === 'npm' ? ['integrity'] as const : [])]);
export function publicUrl(value: unknown, origin: string) {
  if (typeof value !== 'string' || value !== value.trim() || /[\u0000-\u0020\u007f]/u.test(value))
    unavailable('Registry artifact URL must be literal public text');
  let url;
  try {url = new URL(value);} catch {unavailable('Malformed registry artifact URL');}
  if (url.origin !== origin || url.username || url.password || url.hash || url.search)
    unavailable('Artifact URL is outside the selected public registry origin');
  return url.href;
}

async function get(url: string, fetchResponse: FetchResponse) {
  try {
    return await fetchResponse(url, {method: 'GET', credentials: 'omit', redirect: 'error',
      signal: AbortSignal.timeout(15_000), headers: {accept: 'application/json, application/octet-stream;q=0.8'}});
  } catch {unavailable('Registry GET failed or timed out');}
}

export async function discard(response: Response) {
  try {await response.body?.cancel();} catch {unavailable('Registry response cleanup failed');}
}

async function consume(response: Response, maximum: number, visit: (chunk: Uint8Array) => void,
  overflow: () => never = () => unavailable('Registry response exceeds its selected byte bound')) {
  if (!response.body || !Number.isSafeInteger(maximum) || maximum < 1) unavailable('Registry response body unavailable');
  const reader = response.body.getReader();
  let bytes = 0;
  try {
    while (true) {
      const next = await reader.read();
      if (next.done) break;
      bytes += next.value.byteLength;
      if (bytes > maximum) overflow();
      visit(next.value);
    }
  } catch (failure) {
    if (failure instanceof RegistryUnavailable || failure instanceof RegistryConflict) throw failure;
    unavailable('Registry body was interrupted');
  } finally {
    // Cancel only this own reader; a completed stream is already settled.
    await reader.cancel().catch(() => {});
    reader.releaseLock();
  }
  return bytes;
}

export async function metadata(url: string, fetchResponse: FetchResponse, requests: RequestEvidence[],
  request: RegistryRequest = get): Promise<MetadataReply> {
  const response = await request(url, fetchResponse);
  const record: RequestEvidence = {url, status: response.status};
  requests.push(record);
  if (response.status === 404) {await discard(response); return {status: 404};}
  if (response.status !== 200) {await discard(response); unavailable(`Registry metadata unavailable: HTTP ${response.status}`);}
  const chunks: Buffer[] = [], sha = createHash('sha256');
  const bytes = await consume(response, 4 * 1024 * 1024, chunk => {chunks.push(Buffer.from(chunk)); sha.update(chunk);});
  Object.assign(record, {bytes, sha256: sha.digest('hex')});
  try {return {status: 200, body: JSON.parse(new TextDecoder('utf8', {fatal: true}).decode(Buffer.concat(chunks))) as unknown};}
  catch {unavailable('Registry metadata is not valid JSON');}
}

export async function artifactBytes(url: string, artifact: RegistryArtifact, fetchResponse: FetchResponse, requests: RequestEvidence[]) {
  const response = await get(url, fetchResponse);
  const record: RequestEvidence = {url, status: response.status};
  requests.push(record);
  await artifactBody(response, artifact, record);
}

export async function artifactBody(response: Response, artifact: RegistryArtifact, record: RequestEvidence,
  retain: (chunk: Uint8Array) => void = () => {}) {
  // A missing download after positive metadata is not version absence.
  if (response.status !== 200) {await discard(response); unavailable(`Published artifact unavailable: HTTP ${response.status}`);}
  const sha = createHash('sha256'), sri = createHash('sha512');
  const bytes = await consume(response, artifact.bytes, chunk => {sha.update(chunk); sri.update(chunk); retain(chunk);},
    () => conflict(`Occupied artifact exceeds its fixed length: ${artifact.name}/${artifact.file}`));
  const actual = {bytes, sha256: sha.digest('hex'), integrity: `sha512-${sri.digest('base64')}`};
  Object.assign(record, actual);
  for (const field of ['bytes', 'sha256', ...(artifact.ecosystem === 'npm' ? ['integrity'] as const : [])] as const) {
    if (actual[field] !== artifact[field]) conflict(`Occupied artifact has different ${field}: ${artifact.name}/${artifact.file}`);
  }
}

export async function npmObservation(artifact: NpmPackage, fetchResponse: FetchResponse, requests: RequestEvidence[]) {
  const registry = 'https://registry.npmjs.org/';
  const reply = await metadata(`${registry}${encodeURIComponent(artifact.name)}/${artifact.version}`, fetchResponse, requests);
  const body = reply.body as NpmMetadata | null | undefined;
  if (reply.status === 200 && (typeof body?.name !== 'string' || typeof body?.version !== 'string' ||
      typeof body?.dist?.integrity !== 'string')) unavailable('Incomplete npm version metadata');
  let state;
  try {
    // Preserve the existing exact name/version/SRI owner; no alternate npm
    // identity comparison or command output interpretation is introduced here.
    state = await publishedVersion(artifact, registry, async () => ({status: reply.status, json: async () => reply.body}));
  } catch {conflict(`Occupied npm version differs from its fixed original: ${artifact.name}`);}
  if (state === 'absent') return 'absent';
  let tarball = body?.dist?.tarball;
  // The official npm publisher may record http metadata for its own registry;
  // npm's consumer upgrades that exact host to HTTPS. Never issue an HTTP GET
  // or broaden this into a redirect/foreign-origin/credential exception.
  if (typeof tarball === 'string' && tarball.startsWith('http://registry.npmjs.org/'))
    tarball = `https://${tarball.slice('http://'.length)}`;
  const url = publicUrl(tarball, 'https://registry.npmjs.org');
  await artifactBytes(url, artifact, fetchResponse, requests);
  return 'present';
}

// The existing Node install harness has its complete original RC (including
// development originals), not a newly assembled upper set. Reuse the exact
// same npm identity and streamed-byte owner before its explicit public mode.
export async function observeNpmPackageRelease(directory: string, expectedSha256: string, {fetchResponse = fetch} = {}) {
  return observeNpmCohort(directory, expectedSha256, verifyPackageRelease, 'Node', fetchResponse);
}

export async function observeNativeCliNpmRelease(directory: string, expectedSha256: string, {fetchResponse = fetch} = {}) {
  return observeNpmCohort(directory, expectedSha256, verifyNativeCliRelease, 'Native CLI', fetchResponse);
}

async function observeNpmCohort(directory: string, expectedSha256: string, verify: VerifyCohort, label: string,
  fetchResponse: FetchResponse) {
  assert.match(expectedSha256, /^[a-f0-9]{64}$/u);
  directory = resolve(directory); const path = join(directory, 'release.json');
  const root = await lstat(directory); assert(root.isDirectory() && !root.isSymbolicLink());
  const stat = await lstat(path); assert(stat.isFile() && !stat.isSymbolicLink());
  const original = await readFile(path), sha256 = createHash('sha256').update(original).digest('hex');
  assert.equal(sha256, expectedSha256, `${label} cohort differs from its externally retained manifest digest`);
  const manifest = await verify(directory);
  assert.deepEqual(await readFile(path), original, `${label} cohort changed during original verification`);
  const startedAt = new Date().toISOString();
  const observations: Observation[] = [], issues: Issue[] = [], requests: RequestEvidence[] = [];
  for (const item of manifest.packages) {
    const artifact: NpmPackage = {...item, ecosystem: 'npm'}, base = {name: item.name, version: item.version, file: item.file};
    try {
      const state = await npmObservation(artifact, fetchResponse, requests);
      observations.push({...base, state, ...(state === 'present' ? {identity: identity(artifact)} : {})});
    } catch (failure) {
      if (!(failure instanceof RegistryUnavailable || failure instanceof RegistryConflict)) throw failure;
      const state = failure instanceof RegistryConflict ? 'conflict' : 'unknown';
      observations.push({...base, state}); issues.push({...base, state, reason: failure.message});
    }
  }
  await verify(directory);
  assert.deepEqual(await readFile(path), original, `${label} cohort changed during public observation`);
  const after = await lstat(path); assert(after.isFile() && !after.isSymbolicLink());
  return {schemaVersion: 'actql-npm-public-observation/0.1', manifestSha256: sha256, sourceSha: manifest.sourceSha,
    startedAt, endedAt: new Date().toISOString(), observations, issues, requests,
    qualification: 'anonymous historical npm byte observations only; no install, publisher authority, approval, lock or CAS'};
}

export function normalizedName(value: unknown) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?$/u.test(value) || value !== value.trim())
    unavailable('Malformed PyPI project name');
  return value.toLowerCase().replace(/[-_.]+/gu, '-');
}

export async function pypiObservation(artifact: FixedArtifact, siblings: readonly FixedArtifact[],
  fetchResponse: FetchResponse, requests: RequestEvidence[]) {
  const name = normalizedName(artifact.name);
  const reply = await metadata(`https://pypi.org/pypi/${encodeURIComponent(name)}/${encodeURIComponent(artifact.version)}/json`, fetchResponse, requests);
  if (reply.status === 404) return 'absent';
  const body = reply.body as PythonRegistryMetadata;
  if (!body || typeof body !== 'object' || !Array.isArray(body.urls) ||
      typeof body.info?.name !== 'string' || typeof body.info?.version !== 'string') unavailable('Incomplete PyPI release metadata');
  if (normalizedName(body.info.name) !== name || body.info.version !== artifact.version)
    conflict(`Occupied PyPI release has different name/version: ${artifact.name}`);
  const files: readonly PythonRegistryFile[] = body.urls;
  if (files.length === 0) conflict('Occupied empty PyPI release cannot establish an original same-bytes resume');
  // Inspect all files in this immutable version. A different old placeholder or
  // unselected platform must not become permission to append a new product.
  const seen = new Set();
  for (const item of files) {
    if (!item || typeof item.filename !== 'string' || seen.has(item.filename)) unavailable('Malformed or duplicate PyPI file record');
    seen.add(item.filename);
    const expected = siblings.find(value => value.file === item.filename);
    if (!expected) conflict(`Occupied PyPI release contains an unselected file: ${item.filename}`);
    if (item.digests?.sha256 !== expected.sha256 || item.size !== expected.bytes ||
        item.packagetype !== 'bdist_wheel' || item.yanked !== false)
      conflict(`Occupied PyPI file differs or is yanked: ${item.filename}`);
  }
  const item = files.find(value => value.filename === artifact.file);
  if (!item) return 'absent';
  const url = publicUrl(item.url, 'https://files.pythonhosted.org');
  let filename;
  try {filename = decodeURIComponent(new URL(url).pathname.split('/').at(-1) ?? '');}
  catch {unavailable('Malformed PyPI file URL encoding');}
  if (filename !== artifact.file)
    unavailable('PyPI download URL does not name the original file');
  await artifactBytes(url, artifact, fetchResponse, requests);
  return 'present';
}

export async function observePythonReleaseTarget(directory: string, expectedSha256: string, targetId: string,
  {fetchResponse = fetch}: {fetchResponse?: FetchResponse} = {}) {
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const target = fixed.manifest.request.targets.find(value => value.id === targetId);
  assert(target?.ecosystem === 'pypi', 'Select one complete original Python target');
  const cohort = fixed.manifest.cohorts.find(value => value.targetId === targetId);
  assert(cohort?.kind === 'python-wheels' || cohort?.kind === 'python-wheel-pair');
  const artifacts = fixed.manifest.artifacts.filter(value => value.targetId === targetId);
  const startedAt = new Date().toISOString(), observations: TargetObservation[] = [],
    issues: TargetIssue[] = [], requests: RequestEvidence[] = [];
  for (const artifact of artifacts) {
    const base = fields(artifact, ['targetId', 'file', 'name', 'version']);
    try {
      const state = await pypiObservation(artifact, artifacts.filter(value => value.name === artifact.name), fetchResponse, requests);
      observations.push({...base, state, ...(state === 'present' ? {identity: identity(artifact)} : {})});
    } catch (failure) {
      if (!(failure instanceof RegistryUnavailable || failure instanceof RegistryConflict)) throw failure;
      const state = failure instanceof RegistryConflict ? 'conflict' : 'unknown';
      observations.push({...base, state}); issues.push({...base, state, reason: failure.message});
    }
  }
  await verifyReleaseSet(directory, {expectedSha256});
  return {schemaVersion: 'actql-python-public-observation/0.1', manifestSha256: fixed.sha256, targetId,
    startedAt, endedAt: new Date().toISOString(), observations, issues, requests,
    qualification: 'anonymous selected Python target byte observations only; no public install, runtime, approval or publisher authority'};
}

export async function observeNpmReleaseTarget(directory: string, expectedSha256: string, targetId: string,
  {fetchResponse = fetch}: {fetchResponse?: FetchResponse} = {}) {
  assert.match(expectedSha256, /^[a-f0-9]{64}$/u);
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const target = fixed.manifest.request.targets.find(value => value.id === targetId);
  assert.equal(target?.ecosystem, 'npm');
  const startedAt = new Date().toISOString(), observations: TargetObservation[] = [],
    issues: TargetIssue[] = [], requests: RequestEvidence[] = [];
  for (const artifact of fixed.manifest.artifacts.filter(value => value.targetId === targetId)) {
    const base = fields(artifact, ['targetId', 'file', 'name', 'version']);
    const {ecosystem, integrity} = artifact;
    assert(ecosystem === 'npm' && typeof integrity === 'string');
    try {
      const state = await npmObservation({...artifact, ecosystem, integrity}, fetchResponse, requests);
      observations.push({...base, state, ...(state === 'present' ? {identity: identity(artifact)} : {})});
    } catch (failure) {
      if (!(failure instanceof RegistryUnavailable || failure instanceof RegistryConflict)) throw failure;
      const state = failure instanceof RegistryConflict ? 'conflict' : 'unknown';
      observations.push({...base, state}); issues.push({...base, state, reason: failure.message});
    }
  }
  await verifyReleaseSet(directory, {expectedSha256});
  return {schemaVersion: 'actql-npm-public-target-observation/0.1', manifestSha256: fixed.sha256, targetId,
    startedAt, endedAt: new Date().toISOString(), observations, issues, requests,
    qualification: 'selected original public npm byte observation; no consumer, approval or publisher authority'};
}

export async function observeReleaseChannels(directory: string, expectedSha256: string,
  {fetchResponse = fetch}: {fetchResponse?: FetchResponse} = {}) {
  assert.match(expectedSha256, /^[a-f0-9]{64}$/u);
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const startedAt = new Date().toISOString(), observations: ChannelObservation[] = [],
    issues: (Pick<Channel, 'targetId' | 'name'> & {reason: string})[] = [], requests: RequestEvidence[] = [];
  for (const artifact of fixed.manifest.artifacts.filter(value => value.ecosystem === 'npm')) {
    const target = fixed.manifest.request.targets.find(value => value.id === artifact.targetId);
    assert(target);
    let tags: Record<string, unknown> | undefined;
    try {
      const reply = await metadata(`https://registry.npmjs.org/-/package/${encodeURIComponent(artifact.name)}/dist-tags`, fetchResponse, requests);
      if (reply.status !== 200 || !reply.body || typeof reply.body !== 'object' || Array.isArray(reply.body))
        unavailable('Current npm channel map is unavailable');
      tags = reply.body as Record<string, unknown>;
    } catch (failure) {
      if (!(failure instanceof RegistryUnavailable)) throw failure;
      issues.push({targetId: target.id, name: artifact.name, reason: failure.message});
    }
    for (const channel of target.channels) {
      const base = {targetId: target.id, name: artifact.name, channel};
      if (!tags) observations.push({...base, state: 'unknown'});
      else if (!Object.hasOwn(tags, channel)) observations.push({...base, state: 'absent'});
      else {
        const version = tags[channel];
        if (typeof version === 'string' && version && version === version.trim())
          observations.push({...base, state: 'present', version});
        else observations.push({...base, state: 'unknown'});
      }
    }
  }
  await verifyReleaseSet(directory, {expectedSha256});
  return {schemaVersion: 'actql-release-channels/0.1', manifestSha256: fixed.sha256,
    startedAt, endedAt: new Date().toISOString(), observations, issues, requests,
    qualification: 'anonymous historical channel GETs only; no promotion, approval, public-install acceptance, lock or CAS'};
}
