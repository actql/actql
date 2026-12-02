// Bind existing ecosystem outputs; this layer never builds, authenticates,
// uploads or turns a local record into owner approval.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {constants} from 'node:fs';
import {copyFile, lstat, mkdir, readFile, realpath, writeFile} from 'node:fs/promises';
import {basename, dirname, join, resolve, sep} from 'node:path';
import {fileURLToPath} from 'node:url';
import {admitReleaseRequest} from './release-policy.mjs';
import {releaseVersion} from './release-version.mjs';
import {openPythonReleasePair} from './release-python-wheel-pair.mjs';
import {requireNativeCohortPackageVersions} from './native-cli-artifact-reader.mjs';
import {promotionPlan, nativeLatestPromotionPlan} from './release-channels.mjs';
import {nodeReleaseIncludesProvider} from './package-release.mjs';
import {
  admitReview, checkedBytes, commitText, digest, digestText, exact, filename, hash, literal, originalFile, uniqueList,
  verifyReleaseSet,
} from './release-set-verification.mjs';
export {verifyReleaseSet} from './release-set-verification.mjs';

import type {ReleasePolicy, ReleaseTarget} from './release-policy.mjs';
import type {FixedReleaseManifest} from './release-set-verification.mjs';
import type {verifyNativeCliRelease} from './native-cli-release.mjs';
import type {verifyPublicConsumer, verifyPublicNodeReleaseBinding} from './release-public-install.mjs';
import type {checkPackedProviderObservation} from './test-packed-provider-ai-sdk.mjs';
type Fixed = Awaited<ReturnType<typeof verifyReleaseSet>>;
type FileIdentity = Pick<FixedReleaseManifest['artifacts'][number], 'path' | 'bytes' | 'sha256'>;
type FrozenCohort = FixedReleaseManifest['cohorts'][number];
type ChildManifest = Omit<FrozenCohort, 'originalManifests'> & {originalManifests?: FileIdentity[]};
type ArtifactIdentity = Pick<FixedReleaseManifest['artifacts'][number], 'name' | 'version' | 'bytes' | 'sha256' | 'integrity'>;
type SuppliedObservation = {targetId: string; file: string} & ({state: 'present'; identity: ArtifactIdentity} |
  {state: 'absent' | 'unknown' | 'conflict'});
type SelectedRequest = ReturnType<typeof admitReleaseRequest>;
type OriginalPair = Awaited<ReturnType<typeof openPythonReleasePair>>;
type CohortDescriptor = {targetId: string; directory: string} & (
  {kind: Exclude<FrozenCohort['kind'], 'python-wheel-pair'>} |
  {kind: 'python-wheel-pair'; pairSha256: string; producerArchives: Parameters<typeof openPythonReleasePair>[4]});
type PairDescriptor = Extract<CohortDescriptor, {kind: 'python-wheel-pair'}>;
type FrozenRecord = Omit<FixedReleaseManifest['artifacts'][number], 'targetId' | 'ecosystem' | 'path'>;
type FileRecord = FrozenRecord & {sourceFile: string};
type CohortMaterial = {directory: string; manifestFile: string; bytes: Buffer; qualification: string};
type CohortReadback = CohortMaterial & {
  records: (FrozenRecord & {sourceFile?: string})[];
  originals?: OriginalPair;
};
type CohortInput = CohortReadback & {target: ReleaseTarget; kind: FrozenCohort['kind']};
type PythonCohortReadback = {cohort: {platform: string; wheels: (Pick<FrozenRecord, 'file' | 'bytes' | 'sha256'> &
  {distribution: string})[]}; qualification: string; manifest_sha256: string};
type ReviewInput = {directory: string; expectedSha256: string; reviewFile: string; destination: string};
type PromotionReviewInput = ReviewInput & {planFile: string; channelReportFile: string};
type PromotionPlan =
  (Omit<ReturnType<typeof promotionPlan>, 'schemaVersion'> & {schemaVersion: 'actql-release-promotion-plan/0.1'}) |
  (Omit<ReturnType<typeof nativeLatestPromotionPlan>, 'schemaVersion'> &
    {schemaVersion: 'actql-native-latest-promotion-plan/0.1'});
type PromotionReport = Parameters<typeof promotionPlan>[2] | Parameters<typeof nativeLatestPromotionPlan>[2];
type PromotionEvidence = Omit<FileIdentity, 'path'> & {id: string; targetId: string; file: string;
  kind: 'node-public-install' | 'native-public-install'};
type PromotionReviewRequest = {schemaVersion: string; manifestSha256: string; publicInstallEvidence: PromotionEvidence[];
  limitations: string[]};
type PromotionReviewHeader = {schemaVersion: string; manifestSha256: string; plan: FileIdentity;
  channelReport: FileIdentity; request: FileIdentity; evidence: (FileIdentity & {id: string})[]; acceptance: string};
type NodeInstallation = Awaited<ReturnType<typeof verifyPublicConsumer>>;
type ProviderReceipt = {entry: string; installed: NodeInstallation; phases: {
  case: string; phase: string; status: string; pid: number;
  actual: Parameters<typeof checkPackedProviderObservation>[0]['observation'];
}[]};
type NodePublicReceipt = {
  version: string; sourceSha: string; registry: string; publicRegistryPublication: string;
  releaseSetBinding: Awaited<ReturnType<typeof verifyPublicNodeReleaseBinding>>;
  cohortManifestSha256: string; artifacts: unknown; publicObservationFile: string;
  publicObservationAfterFile: string; publicRuntimeScope: string; node: string; platform: string; arch: string;
  approvalAcceptance: {status: string}; publicPayloads: NodeInstallation[]; providerAcceptance: ProviderReceipt;
};
type NativePublicReceipt = {
  schemaVersion: string; manifestSha256: string; targetId: string; hostTargetId: string; platform: string;
  download: {schemaVersion: string; manifestSha256: string; targetId: string; status: string;
    files: {file: string; expectedBytes: number; retainedBytes: number; expectedSha256: string; status: string}[]};
  installed: {binarySha256: string; binaryBytes: number; payloadFiles: number};
  nativeEnvironment?: {PATH: string}; nodeSupervisor: string;
  records: {args: string[]; stdout: string; code: number; signal: string | null}[];
  acceptedScope: string; unverified: string[];
};

const root = fileURLToPath(new URL('../', import.meta.url));
const json = (value: unknown) => Buffer.from(`${JSON.stringify(value, null, 2)}\n`);
async function readPythonPairCohort(descriptor: PairDescriptor, target: ReleaseTarget, request: SelectedRequest['request']) {
  exact(descriptor, ['targetId', 'kind', 'directory', 'pairSha256', 'producerArchives']);
  digestText(descriptor.pairSha256);
  exact(descriptor.producerArchives, ['linux-x64', 'darwin-arm64']);
  const directory = resolve(descriptor.directory);
  const manifestFile = 'python-release-pair.json';
  const bytes = await checkedBytes(directory, {path: manifestFile, sha256: descriptor.pairSha256}, 4 * 1024 * 1024);
  const originals = await openPythonReleasePair(bytes, request.source.commit, request.version, target,
    descriptor.producerArchives);
  const records = originals.wheels.map(({distribution, ...wheel}) =>
    ({name: distribution, version: request.version, ...wheel}));
  return {directory, manifestFile, bytes, records, originals,
    qualification: 'original paired release evidence and exact ordinary wheel archive bytes'};
}

async function readCohort(descriptor: CohortDescriptor, target: ReleaseTarget, request: SelectedRequest['request'], python: string): Promise<CohortReadback> {
  if (descriptor.kind === 'python-wheel-pair') return readPythonPairCohort(descriptor, target, request);
  exact(descriptor, ['targetId', 'kind', 'directory']);
  const directory = resolve(descriptor.directory);
  assert((await lstat(directory)).isDirectory() && !(await lstat(directory)).isSymbolicLink());
  let manifest, manifestFile: string, records: FileRecord[], qualification: string;
  if (descriptor.kind === 'node-npm' || descriptor.kind === 'native-npm') {
    assert.equal(target.ecosystem, 'npm', 'Native npm launchers are not standalone Native archives');
    manifestFile = 'release.json';
    const bytes = await readFile(await originalFile(directory, manifestFile));
    manifest = descriptor.kind === 'node-npm'
      ? await (await import('./package-release.mjs')).verifyPackageRelease(directory)
      : await (await import('./native-cli-release.mjs')).verifyNativeCliRelease(directory);
    if (descriptor.kind === 'native-npm') requireNativeCohortPackageVersions(manifest as Awaited<ReturnType<typeof verifyNativeCliRelease>>);
    assert.deepEqual(await readFile(await originalFile(directory, manifestFile)), bytes, 'Cohort changed during its existing verifier');
    assert.equal(manifest.sourceSha, request.source.commit);
    assert.equal(manifest.cohort.packageVersion, request.version);
    assert.equal(manifest.cohort.registry, target.destination);
    assert(target.channels.includes(manifest.cohort.tag), 'Original cohort tag is not explicitly selected');
    records = manifest.packages.map(item => ({name: item.name, version: item.version, file: item.file,
      sourceFile: item.file, bytes: item.bytes, sha256: item.sha256, integrity: item.integrity}));
    qualification = 'existing complete ecosystem release verifier; install/platform/public acceptance remains separate';
  } else if (descriptor.kind === 'python-wheels') {
    assert.equal(target.ecosystem, 'pypi'); manifestFile = 'cohort.json';
    assert(request.version !== '0.0.3', 'v0.0.3 Python release requires the original two-platform pair');
    const expected = releaseVersion(request.version);
    const output = JSON.parse(execFileSync(python, [join(root, 'scripts/python_release_cohort.py'),
      '--verify-directory', directory, '--source', request.source.commit, '--version', expected.pythonVersion],
    {encoding: 'utf8', timeout: 60_000, maxBuffer: 4 * 1024 * 1024})) as PythonCohortReadback;
    manifest = output.cohort; qualification = output.qualification;
    assert.equal(hash(await readFile(await originalFile(directory, manifestFile))), output.manifest_sha256);
    assert(target.platforms.includes(manifest.platform), 'Python platform differs from selected target');
    records = manifest.wheels.map(item => ({name: item.distribution, version: expected.pythonVersion,
      file: item.file, sourceFile: `wheels/${item.file}`, bytes: item.bytes, sha256: item.sha256}));
  } else if (descriptor.kind === 'native-standalone') {
    assert.equal(target.ecosystem, 'native'); manifestFile = 'native-standalone.json';
    manifest = await (await import('./native-standalone-release.mjs')).verifyNativeStandalone(directory);
    requireNativeCohortPackageVersions(JSON.parse(manifest.origin.manifest));
    assert.equal(manifest.sourceSha, request.source.commit); assert.equal(manifest.packageVersion, request.version);
    assert.deepEqual(manifest.platforms, target.platforms); assert.deepEqual(manifest.requestedProfiles, target.profiles);
    records = [...manifest.archives, manifest.checksums].map(item => ({name: item.name, version: item.version,
      file: item.file, sourceFile: item.file, bytes: item.bytes, sha256: item.sha256}));
    qualification = manifest.qualification;
  } else throw new Error('No selected existing verifier for this cohort kind');
  assert.deepEqual(records.map(item => item.name), target.packages, 'Target package order must equal the existing complete cohort');
  for (const record of records) {
    filename(record.file); assert(Number.isSafeInteger(record.bytes) && record.bytes > 0);
    assert.match(record.sha256, /^[a-f0-9]{64}$/u);
    const actual = await digest(await originalFile(directory, record.sourceFile));
    assert.equal(actual.bytes, record.bytes); assert.equal(actual.sha256, record.sha256);
    if (target.ecosystem === 'npm') assert.equal(actual.integrity, record.integrity);
  }
  return {directory, manifestFile, bytes: await readFile(await originalFile(directory, manifestFile)), records, qualification};
}

export async function freezeReleaseSet({request, policy, cohorts, destination, python = 'python3'}: {
  request: unknown; policy: ReleasePolicy; cohorts: CohortDescriptor[]; destination: string; python?: string;
}) {
  const selected = admitReleaseRequest(request, policy);
  assert(Array.isArray(cohorts)); assert.equal(cohorts.length, (request as SelectedRequest['request']).targets.length, 'Every selected target needs its original cohort');
  assert.equal(new Set(cohorts.map(value => value.targetId)).size, cohorts.length);
  const inputs: CohortInput[] = [];
  let primary;
  // Full existing verification completes BEFORE creating output or copying.
  try {
    for (const target of (request as SelectedRequest['request']).targets) {
      const descriptor = cohorts.find(value => value.targetId === target.id); assert(descriptor, 'Missing selected cohort');
      inputs.push({target, kind: descriptor.kind, ...(await readCohort(descriptor, target, selected.request, python))});
    }
    return await writeFixedReleaseSet(inputs, selected, policy, destination);
  } catch (error) {
    primary = {error};
    throw error;
  } finally {
    const closed = await Promise.allSettled(inputs.flatMap(input => input.originals ? [input.originals.close()] : []));
    const cleanup = closed.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
    if (primary && cleanup.length) {
      throw new AggregateError([primary.error, ...cleanup], 'Release set preparation and archive close failed',
        {cause: primary.error});
    }
    if (cleanup.length === 1) throw cleanup[0];
    if (cleanup.length > 1) throw new AggregateError(cleanup, 'Failed to close release set archives');
  }
}

async function writeFixedReleaseSet(inputs: CohortInput[], selected: SelectedRequest, policy: ReleasePolicy, destination: string) {
  destination = resolve(destination); await mkdir(destination);
  const groups: FrozenCohort[] = [], artifacts: FixedReleaseManifest['artifacts'] = [];
  for (const input of inputs) {
    const {target, kind, directory, records, bytes, manifestFile, qualification, originals} = input;
    const group = join(destination, target.id); await mkdir(group);
    await writeFile(join(group, manifestFile), bytes, {flag: 'wx'});
    const child: ChildManifest = {targetId: target.id, kind, path: `${target.id}/${manifestFile}`, bytes: bytes.length,
      sha256: hash(bytes), verification: qualification};
    if (originals) {
      const manifests = [];
      for (const {platform, bytes: original} of originals.manifests) {
        await mkdir(join(group, platform));
        const path = `${target.id}/${platform}/cohort.json`;
        await writeFile(join(destination, path), original, {flag: 'wx'});
        manifests.push({path, bytes: original.length, sha256: hash(original)});
      }
      child.originalManifests = manifests;
    }
    groups.push(child as FrozenCohort);
    for (const record of records) {
      const output = join(group, record.file);
      if (originals) await writeFile(output, await originals.readWheel(record.file), {flag: 'wx'});
      else await copyFile(await originalFile(directory, record.sourceFile!), output, constants.COPYFILE_EXCL);
      const actual = await digest(output);
      assert.equal(actual.bytes, record.bytes); assert.equal(actual.sha256, record.sha256);
      if (target.ecosystem === 'npm') assert.equal(actual.integrity, record.integrity);
      const {sourceFile, ...identity} = record;
      artifacts.push({targetId: target.id, ecosystem: target.ecosystem, ...identity, path: `${target.id}/${record.file}`});
    }
    if (originals) await checkedBytes(directory, {path: manifestFile, bytes: bytes.length, sha256: hash(bytes)}, 4 * 1024 * 1024);
    else assert.deepEqual(await readFile(await originalFile(directory, manifestFile)), bytes, 'Original cohort changed while freezing');
  }
  const manifest: FixedReleaseManifest = {schemaVersion: 'actql-release-set/0.1', release: selected.version,
    request: selected.request, policy: structuredClone(policy),
    cohorts: groups, artifacts, acceptance: 'unaccepted',
    qualification: 'frozen existing cohort/artifact identities only; no owner approval, runtime/profile/public install or publication authority'};
  const bytes = json(manifest), manifestSha256 = hash(bytes);
  await writeFile(join(destination, 'release-set.json'), bytes, {flag: 'wx'});
  // Detached digest avoids a self-reference. It is not an approval record.
  await writeFile(join(destination, 'release-set.sha256'), `${manifestSha256}  release-set.json\n`, {flag: 'wx'});
  return {manifest, sha256: manifestSha256};
}

export async function prepareReleaseReview({directory, expectedSha256, reviewFile, destination}: ReviewInput) {
  assert.match(expectedSha256, /^[a-f0-9]{64}$/u);
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  assert(!Object.hasOwn(fixed.manifest, 'review'), 'A review-enriched set cannot be silently enriched again');
  directory = resolve(directory); reviewFile = resolve(reviewFile); destination = resolve(destination);
  const preparation = await checkedBytes(directory, {path: 'release-set.json', sha256: expectedSha256}, 4 * 1024 * 1024);
  const requestBytes = await checkedBytes(dirname(reviewFile), {path: basename(reviewFile)}, 1024 * 1024);
  const request = admitReview(JSON.parse(requestBytes.toString('utf8')), fixed.manifest, expectedSha256), payloads = [];
  for (const item of request.evidence) payloads.push({item, bytes: await checkedBytes(dirname(reviewFile),
    {path: item.file, bytes: item.bytes, sha256: item.sha256}, 64 * 1024 * 1024)});
  // Every supplied file and the original set validate before any destination is
  // created. Partial output on an I/O failure stays original failed evidence.
  await verifyReleaseSet(directory, {expectedSha256});
  await mkdir(destination);
  const children = fixed.manifest.cohorts.flatMap(item => [item, ...(item.originalManifests ?? [])]);
  for (const item of [...children, ...fixed.manifest.artifacts]) {
    const output = join(destination, item.path); await mkdir(dirname(output), {recursive: true});
    await copyFile(await originalFile(directory, item.path), output, constants.COPYFILE_EXCL);
    const actual = await digest(output); assert.equal(actual.bytes, item.bytes); assert.equal(actual.sha256, item.sha256);
  }
  await mkdir(join(destination, 'review/evidence'), {recursive: true});
  const put = async (path: string, bytes: Buffer) => {await writeFile(join(destination, path), bytes, {flag: 'wx'}); return {path, bytes: bytes.length, sha256: hash(bytes)};};
  const review = {preparation: await put('review/preparation.json', preparation), request: await put('review/request.json', requestBytes), evidence: [] as (FileIdentity & {id: string})[]};
  for (const {item, bytes} of payloads) review.evidence.push({id: item.id, ...await put(`review/evidence/${item.id}`, bytes)});
  const manifest = {...fixed.manifest, review}, bytes = json(manifest), sha256 = hash(bytes);
  await writeFile(join(destination, 'release-set.json'), bytes, {flag: 'wx'});
  await writeFile(join(destination, 'release-set.sha256'), `${sha256}  release-set.json\n`, {flag: 'wx'});
  await verifyReleaseSet(directory, {expectedSha256});
  return verifyReleaseSet(destination, {expectedSha256: sha256});
}

function admitPromotionReviewRequest(request: PromotionReviewRequest, fixed: Fixed, plan: PromotionPlan) {
  exact(request, ['schemaVersion', 'manifestSha256', 'publicInstallEvidence', 'limitations']);
  assert.equal(request.schemaVersion, 'actql-release-promotion-review-request/0.1');
  assert.equal(request.manifestSha256, fixed.sha256);
  assert(fixed.review, 'Original proposed promotion scope must already be bound');
  for (const transition of plan.transitions) assert(fixed.review.executionScope.promote.some(value =>
    value.targetId === transition.targetId && value.channel === transition.channel), 'Promotion exceeds the original proposed scope');
  const targets = [...new Set(plan.transitions.map(value => value.targetId))], ids = new Set(), covered = new Set();
  assert(Array.isArray(request.publicInstallEvidence) && request.publicInstallEvidence.length > 0 && request.publicInstallEvidence.length <= 128);
  let total = 0;
  for (const item of request.publicInstallEvidence) {
    exact(item, ['id', 'targetId', 'kind', 'file', 'bytes', 'sha256']);
    assert(typeof item.id === 'string' && /^[a-z][a-z0-9-]{0,63}$/u.test(item.id) && !ids.has(item.id), 'Invalid/duplicate public evidence id');
    ids.add(item.id); assert(targets.includes(item.targetId), 'Public evidence belongs to an unselected promotion target'); covered.add(item.targetId);
    // Each receipt stays with its actual public consumer and child kind.
    // There is no Native-npm/Python-to-Node or generic passed-flag conversion.
    const cohortKind=fixed.manifest.cohorts.find(value=>value.targetId===item.targetId)?.kind;
    assert((item.kind==='node-public-install'&&cohortKind==='node-npm')||
      (item.kind==='native-public-install'&&cohortKind==='native-standalone'),'No matching original public consumer receipt adapter for this evidence kind');
    literal(item.file);
    assert(!item.file.startsWith('/') && !item.file.includes('\\') && item.file.split('/').every(part => part && !['.', '..'].includes(part)));
    assert(Number.isSafeInteger(item.bytes) && item.bytes > 0 && item.bytes <= 64 * 1024 * 1024); digestText(item.sha256);
    total += item.bytes; assert(total <= 256 * 1024 * 1024, 'Public promotion evidence exceeds its existing review byte bound');
  }
  assert.deepEqual([...covered].sort(), targets.sort(), 'Every promoted target needs its original public install evidence');
  assert(Array.isArray(request.limitations)); request.limitations.forEach(literal);
  return structuredClone(request);
}

async function nodePromotionReceiptIdentity(bytes: Buffer, item: PromotionEvidence, fixed: Fixed) {
  const body = JSON.parse(bytes.toString('utf8')) as NodePublicReceipt, target = fixed.manifest.request.targets.find(value => value.id === item.targetId)!;
  const cohort = fixed.manifest.cohorts.find(value => value.targetId === target.id)!;
  const artifacts = fixed.manifest.artifacts.filter(value => value.targetId === target.id), binding = body.releaseSetBinding;
  const includesProvider = nodeReleaseIncludesProvider(artifacts.map(value => {
    assert(value.name.startsWith('@actql/'));
    return value.name.slice('@actql/'.length);
  }));
  assert.equal(body.version, 'actql-release-install-acceptance/0.1');
  assert.equal(body.sourceSha, fixed.manifest.request.source.commit);
  assert.equal(body.registry, 'https://registry.npmjs.org/');
  assert.equal(body.publicRegistryPublication, 'exact-original-bytes-observed-anonymously');
  assert(binding, 'Legacy child-only receipt cannot claim an upper release-set binding');
  assert.equal(binding.manifestSha256, fixed.sha256); assert.equal(binding.targetId, target.id);
  assert.equal(binding.cohortManifestSha256, cohort.sha256); assert.equal(body.cohortManifestSha256, cohort.sha256);
  assert.equal(binding.sourceSha, body.sourceSha); assert.equal(binding.version, fixed.manifest.release.version);
  assert.deepEqual(binding.requestedPlatforms, target.platforms); assert.deepEqual(binding.requestedProfiles, target.profiles);
  assert.deepEqual(binding.artifacts, artifacts.map(({name, version, file, bytes, sha256, integrity}) => ({name, version, file, bytes, sha256, integrity})));
  assert.deepEqual(body.artifacts, artifacts.map(({name, version, sha256, integrity}) => ({name, version, sha256, integrity})));
  for (const field of ['publicObservationFile', 'publicObservationAfterFile', 'publicRuntimeScope', 'node', 'platform', 'arch'] as const) literal(body[field]);
  assert(body.approvalAcceptance && typeof body.approvalAcceptance === 'object'); literal(body.approvalAcceptance.status);
  assert.equal(Object.hasOwn(body, 'providerAcceptance'), includesProvider,
    'Provider acceptance must correspond to the explicit five-package target');
  let declaredNodeSdkInstallations, declaredProviderAcceptance;
  if (includesProvider) {
    assert(Array.isArray(body.publicPayloads) && body.publicPayloads.length === 2,
      'Five-package acceptance requires both original Node and SDK installations');
    declaredNodeSdkInstallations = [
      nodeInstalledReceiptIdentity(body.publicPayloads[0], '@actql/node', artifacts.slice(0, -1), binding.version),
      nodeInstalledReceiptIdentity(body.publicPayloads[1], '@actql/sdk', artifacts.slice(0, 2), binding.version),
    ];
    declaredProviderAcceptance = await nodeProviderReceiptIdentity(body.providerAcceptance, artifacts, binding.version);
  }
  return {id: item.id, targetId: item.targetId, kind: item.kind as 'node-public-install', manifestSha256: binding.manifestSha256,
    cohortManifestSha256: binding.cohortManifestSha256, node: body.node, platform: body.platform, arch: body.arch,
    publicRuntimeScope: body.publicRuntimeScope, declaredApprovalAcceptance: structuredClone(body.approvalAcceptance),
    ...(includesProvider ? {declaredNodeSdkInstallations, declaredProviderAcceptance} : {}),
    qualification: 'original receipt identity correspondence only; actual trusted job, install, rows/current/close/profile and owner acceptance remain unproved'};
}

function nodeInstalledReceiptIdentity(installed: NodeInstallation, entry: string, artifacts: FrozenRecord[], version: string) {
  assert.equal(installed?.entry, entry);
  assert.equal(installed.version, version);
  assert.equal(installed.lockfileVersion, 3);
  assert(Number.isSafeInteger(installed.lockBytes) && installed.lockBytes > 0);
  digestText(installed.lockSha256);
  assert.deepEqual(installed.payloads.map(({name, version, integrity, originalArchiveSha256}) =>
    ({name, version, integrity, sha256: originalArchiveSha256})),
    artifacts.map(({name, version, integrity, sha256}) => ({name, version, integrity, sha256})),
    'Consumer must bind the exact installed archives to the original target');
  return {entry, lockSha256: installed.lockSha256};
}

async function nodeProviderReceiptIdentity(provider: ProviderReceipt, artifacts: FrozenRecord[], version: string) {
  exact(provider, ['entry', 'installed', 'phases']);
  assert.equal(provider.entry, '@actql/provider-ai-sdk');
  const {installed, phases} = provider;
  const identity = nodeInstalledReceiptIdentity(installed, provider.entry, artifacts, version);
  assert.deepEqual(phases.map(value => [value.case, value.phase, value.status]),
    [['usage-reported', 'usage-reported', 'passed'], ['usage-reported', 'cold', 'passed']]);
  const {checkPackedProviderObservation} = await import('./test-packed-provider-ai-sdk.mjs');
  for (const phase of phases)
    checkPackedProviderObservation({caseId: phase.case, phase: phase.phase, pid: phase.pid,
      originalPid: phases[0].pid, observation: phase.actual});
  return {...identity,
    scope: 'one controlled HTTPS call with reported usage, original Saved first in a distinct process with zero egress, and first close'};
}

async function promotionReceiptIdentity(bytes: Buffer,item: PromotionEvidence,fixed: Fixed,directory: string) {
  if(item.kind==='node-public-install')return nodePromotionReceiptIdentity(bytes,item,fixed);
  assert.equal(item.kind,'native-public-install');
  const body=JSON.parse(bytes.toString('utf8')) as NativePublicReceipt,target=fixed.manifest.request.targets.find(value=>value.id===item.targetId)!;
  const cohort=fixed.manifest.cohorts.find(value=>value.targetId===target.id)!;assert.equal(cohort.kind,'native-standalone');
  assert.equal(body.schemaVersion,'actql-native-public-install/0.1');assert.equal(body.manifestSha256,fixed.sha256);assert.equal(body.targetId,target.id);
  const host=fixed.manifest.request.targets.find(value=>value.id===body.hostTargetId);
  assert(host?.ecosystem==='npm'&&host.id!==target.id);assert.equal(fixed.manifest.cohorts.find(value=>value.targetId===host.id)?.kind,'node-npm');
  assert(target.platforms.includes(body.platform));
  const {verifyNativeStandalone}=await import('./native-standalone-release.mjs');
  const standalone=await verifyNativeStandalone(dirname(join(directory,cohort.path)));
  assert.equal(standalone.sourceSha,fixed.manifest.request.source.commit);assert.equal(standalone.packageVersion,fixed.manifest.release.version);
  const artifact=(JSON.parse(standalone.origin.manifest) as Awaited<ReturnType<typeof verifyNativeCliRelease>>).artifacts.find(value=>value.platform===body.platform);
  const archive=standalone.archives.find(value=>value.platform===body.platform);assert(artifact&&archive);
  const artifacts=fixed.manifest.artifacts.filter(value=>value.targetId===target.id);
  assert.equal(body.download?.schemaVersion,'actql-native-public-download/0.1');assert.equal(body.download.manifestSha256,fixed.sha256);
  assert.equal(body.download.targetId,target.id);assert.equal(body.download.status,'verified');
  assert.deepEqual(body.download.files.map(value=>value.file),artifacts.map(value=>value.file));
  for(const [index,value]of body.download.files.entries()){
    assert.equal(value.expectedBytes,artifacts[index].bytes);assert.equal(value.retainedBytes,artifacts[index].bytes);
    assert.equal(value.expectedSha256,artifacts[index].sha256);assert.equal(value.status,'verified');
  }
  assert.equal(body.installed?.binarySha256,artifact.binarySha256);assert.equal(body.installed.binaryBytes,artifact.binaryBytes);
  assert.equal(body.installed.payloadFiles,archive.files.length);assert.equal(body.nativeEnvironment?.PATH,'');
  literal(body.nodeSupervisor);assert(Array.isArray(body.records)&&body.records.length);
  const version=body.records[0];assert.deepEqual(version.args,['--version']);assert.equal(version.stdout,`${standalone.packageVersion}\n`);
  assert.equal(version.code,0);assert.equal(version.signal,null);
  const {nativeStandaloneAcceptanceScope}=await import('./release-native-install.mjs');
  const scope=nativeStandaloneAcceptanceScope();assert.equal(body.acceptedScope,scope.acceptedScope);assert.deepEqual(body.unverified,scope.unverified);
  return {id:item.id,targetId:item.targetId,kind:item.kind,manifestSha256:fixed.sha256,cohortManifestSha256:cohort.sha256,
    hostTargetId:host.id,platform:body.platform,nodeSupervisor:body.nodeSupervisor,nativeBinarySha256:artifact.binarySha256,
    acceptedScope:body.acceptedScope,unverified:structuredClone(body.unverified),
    qualification:'Native public consumer identity/scope correspondence DATA only; actual trusted run, install, close and owner acceptance remain unproved'};
}

function checkedPromotionReviewPlan(fixed: Fixed, plan: PromotionPlan, report: PromotionReport, reportSha256: string) {
  assert(Array.isArray(plan.transitions));
  if(plan.schemaVersion==='actql-native-latest-promotion-plan/0.1'){
    assert.equal(plan.transitions.length,1);const {targetId,before}=plan.transitions[0];
    assert.deepEqual(nativeLatestPromotionPlan(fixed,{targetId,before},report as Parameters<typeof nativeLatestPromotionPlan>[2],reportSha256),plan,'Native Latest plan changed from its exact original report/transition');
    return plan;
  }
  const moves = plan.transitions.map(({targetId, name, channel, expectedVersion}) => ({targetId, name, channel, expectedVersion}));
  assert.deepEqual(promotionPlan(fixed, moves, report as Parameters<typeof promotionPlan>[2], reportSha256), plan,
    'Promotion plan differs from its exact original fixed set, channel report or transition');
  return plan;
}

// Post-publication evidence cannot be inserted into the SAME manifest whose
// digest that receipt names. Keep a distinct external review bundle instead:
// original fixed SHA + exact plan/report + raw public receipts. This supplies
// no approval, current channel proof, CAS, credential or mutation route.
export async function prepareReleasePromotionReview({directory, expectedSha256, planFile, channelReportFile, reviewFile, destination}: PromotionReviewInput) {
  digestText(expectedSha256); directory = resolve(directory); destination = resolve(destination);
  const originalRoot = await realpath(directory), output = join(await realpath(dirname(destination)), basename(destination));
  assert(output !== originalRoot && !output.startsWith(`${originalRoot}${sep}`), 'Post-freeze promotion review must be outside the original fixed set');
  destination = output;
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const read = (file: string, maximum: number) => checkedBytes(dirname(resolve(file)), {path: basename(file)}, maximum);
  const planBytes = await read(planFile, 4 * 1024 * 1024), reportBytes = await read(channelReportFile, 4 * 1024 * 1024);
  const plan = checkedPromotionReviewPlan(fixed, JSON.parse(planBytes.toString('utf8')), JSON.parse(reportBytes.toString('utf8')), hash(reportBytes));
  const requestBytes = await read(reviewFile, 1024 * 1024);
  const request = admitPromotionReviewRequest(JSON.parse(requestBytes.toString('utf8')), fixed, plan), payloads = [];
  for (const item of request.publicInstallEvidence) {
    const bytes = await checkedBytes(dirname(resolve(reviewFile)), {path: item.file, bytes: item.bytes, sha256: item.sha256}, 64 * 1024 * 1024);
    await promotionReceiptIdentity(bytes, item, fixed, directory); payloads.push({item, bytes});
  }
  await verifyReleaseSet(directory, {expectedSha256});
  await mkdir(destination); await mkdir(join(destination, 'evidence'));
  const put = async (path: string, bytes: Buffer) => {await writeFile(join(destination, path), bytes, {flag: 'wx'}); return {path, bytes: bytes.length, sha256: hash(bytes)};};
  const header: PromotionReviewHeader = {schemaVersion: 'actql-release-promotion-review/0.1', manifestSha256: fixed.sha256,
    plan: await put('plan.json', planBytes), channelReport: await put('channel-report.json', reportBytes),
    request: await put('request.json', requestBytes), evidence: [], acceptance: 'unaccepted'};
  for (const {item, bytes} of payloads) header.evidence.push({id: item.id, ...await put(`evidence/${item.id}`, bytes)});
  const bytes = json(header), sha256 = hash(bytes);
  await writeFile(join(destination, 'promotion-review.json'), bytes, {flag: 'wx'});
  await writeFile(join(destination, 'promotion-review.sha256'), `${sha256}  promotion-review.json\n`, {flag: 'wx'});
  await verifyReleaseSet(directory, {expectedSha256});
  return verifyReleasePromotionReview({directory, expectedSha256, reviewDirectory: destination, expectedReviewSha256: sha256});
}

export async function verifyReleasePromotionReview({directory, expectedSha256, reviewDirectory, expectedReviewSha256}: {
  directory: string; expectedSha256: string; reviewDirectory: string; expectedReviewSha256: string;
}) {
  digestText(expectedSha256); digestText(expectedReviewSha256); reviewDirectory = resolve(reviewDirectory);
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const original = await checkedBytes(reviewDirectory, {path: 'promotion-review.json', sha256: expectedReviewSha256}, 4 * 1024 * 1024);
  const header = JSON.parse(original.toString('utf8')) as PromotionReviewHeader;
  exact(header, ['schemaVersion', 'manifestSha256', 'plan', 'channelReport', 'request', 'evidence', 'acceptance']);
  assert.equal(header.schemaVersion, 'actql-release-promotion-review/0.1'); assert.equal(header.manifestSha256, fixed.sha256);
  assert.equal(header.acceptance, 'unaccepted');
  const read = async (record: FileIdentity, path: string, maximum: number) => {
    exact(record, ['path', 'bytes', 'sha256']); assert.equal(record.path, path); digestText(record.sha256);
    assert(Number.isSafeInteger(record.bytes) && record.bytes > 0 && record.bytes <= maximum);
    return checkedBytes(reviewDirectory, record, maximum);
  };
  const planBytes = await read(header.plan, 'plan.json', 4 * 1024 * 1024), reportBytes = await read(header.channelReport, 'channel-report.json', 4 * 1024 * 1024);
  const plan = checkedPromotionReviewPlan(fixed, JSON.parse(planBytes.toString('utf8')), JSON.parse(reportBytes.toString('utf8')), hash(reportBytes));
  const request = admitPromotionReviewRequest(JSON.parse((await read(header.request, 'request.json', 1024 * 1024)).toString('utf8')), fixed, plan);
  assert.deepEqual(header.evidence.map(value => value.id), request.publicInstallEvidence.map(value => value.id));
  const publicEvidence = [];
  for (const [index, item] of request.publicInstallEvidence.entries()) {
    const {id, ...record} = header.evidence[index]; assert.equal(record.bytes, item.bytes); assert.equal(record.sha256, item.sha256);
    publicEvidence.push(await promotionReceiptIdentity(await read(record, `evidence/${id}`, 64 * 1024 * 1024), item, fixed, directory));
  }
  const detached = await checkedBytes(reviewDirectory, {path: 'promotion-review.sha256'}, 128);
  assert.equal(detached.toString('utf8'), `${expectedReviewSha256}  promotion-review.json\n`);
  assert.deepEqual(await checkedBytes(reviewDirectory, {path: 'promotion-review.json', sha256: expectedReviewSha256}, 4 * 1024 * 1024), original);
  await verifyReleaseSet(directory, {expectedSha256});
  return {fixed, header, sha256: expectedReviewSha256, plan, request, publicEvidence, acceptance: 'unaccepted'};
}

export function releasePromotionReviewSummary(checked: Awaited<ReturnType<typeof verifyReleasePromotionReview>>) {
  const escape = (value: unknown) => String(value).replace(/[\\`*_[\]<>|]/gu, '\\$&');
  const candidate = releaseSetSummary(checked.fixed), lines = [candidate.markdown,
    '## Separate post-freeze promotion review', '', `Promotion review SHA256: ${checked.sha256}`,
    `Original fixed manifest SHA256: ${checked.fixed.sha256}`,
    `Plan SHA256: ${checked.header.plan.sha256}`,
    `Channel report SHA256: ${checked.header.channelReport.sha256}`,
    `Request SHA256: ${checked.header.request.sha256}`, 'Acceptance: unaccepted', '',
    'Public receipts refer to the original frozen set; no artifact or original review field was changed.',
    'All receipt claims and identity correspondence remain DATA. No trusted job, actual public install, current value, owner approval, lease or mutation is certified.', '',
    '| Target | Package | Channel | Expected prior version | Proposed version |', '| --- | --- | --- | --- | --- |'];
  for (const item of checked.plan.transitions as (PromotionPlan['transitions'][number] & {
    before?: ReturnType<typeof nativeLatestPromotionPlan>['transitions'][number]['before'];
  })[]) lines.push(`| ${escape(item.targetId)} | ${escape(item.name)} | ${escape(item.channel)} | ${escape(item.before?.state==='unassigned-or-selected'?`conditional: unassigned or release ${item.before.releaseId}`:item.expectedVersion ?? '(absent)')} | ${escape(item.toVersion)} |`);
  lines.push('', '| Public receipt | Target | Kind | Bytes | SHA256 |', '| --- | --- | --- | ---: | --- |');
  for (const item of checked.request.publicInstallEvidence) lines.push(`| ${escape(item.id)} | ${escape(item.targetId)} | ${escape(item.kind)} | ${item.bytes} | ${item.sha256} |`);
  for (const item of checked.publicEvidence) {
    if(item.kind==='native-public-install'){
      lines.push('',`Public Native receipt ${escape(item.id)} (${escape(item.targetId)}):`,
        `Child SHA256: ${item.cohortManifestSha256}; Native binary SHA256: ${item.nativeBinarySha256}`,
        `Declared supervisor/platform/Host: ${escape(JSON.stringify([item.nodeSupervisor,item.platform,item.hostTargetId]))}`,
        `Declared completed scope: ${escape(item.acceptedScope)}`,...item.unverified.map(value=>`- Unverified: ${escape(value)}`));
      continue;
    }
    lines.push('', `Public receipt ${escape(item.id)} (${escape(item.targetId)}):`,
    `Child SHA256: ${item.cohortManifestSha256}; observed Node/OS: ${escape(JSON.stringify([item.node, item.platform, item.arch]))}`,
    `Declared business scope: ${escape(JSON.stringify(item.publicRuntimeScope))}`,
    `Declared approval acceptance (not promoted): ${escape(JSON.stringify(item.declaredApprovalAcceptance))}`);
    if (item.declaredProviderAcceptance) lines.push(
      `Declared Node and SDK installations: ${escape(JSON.stringify(item.declaredNodeSdkInstallations))}`,
      `Declared Provider scope: ${escape(JSON.stringify(item.declaredProviderAcceptance))}`);
  }
  lines.push('', 'Post-freeze limitations (supplied DATA):',
    ...checked.request.limitations.map(value => `- ${escape(value)}`));
  lines.push('', 'A separate protected owner decision must bind this bundle and the original fixed set. Actual channel values must be checked under the exclusive executor before any later mutation.');
  return {manifestSha256: checked.fixed.sha256, promotionReviewSha256: checked.sha256,
    acceptance: 'unaccepted', header: structuredClone(checked.header),
    plan: structuredClone(checked.plan), request: structuredClone(checked.request),
    publicEvidence: structuredClone(checked.publicEvidence), candidate, markdown: `${lines.join('\n')}\n`};
}

export async function readFrozenReleaseArtifact(directory: string, expectedSha256: string, targetId: string, file: string) {
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const artifact = fixed.manifest.artifacts.find(value => value.targetId === targetId && value.file === file);
  assert(artifact, 'Select one exact frozen release artifact');
  const bytes = await checkedBytes(resolve(directory), {path: artifact.path, bytes: artifact.bytes, sha256: artifact.sha256}, artifact.bytes);
  await verifyReleaseSet(directory, {expectedSha256});
  return {artifact: structuredClone(artifact), bytes};
}

// Deterministic proposed Draft metadata from the same fixed presentation DATA.
// This is neither owner approval nor a publication/channel operation.
export function nativeReleaseDraftRequest(fixed: Fixed, targetId: string) {
  const {manifest} = fixed, target = manifest.request.targets.find(value => value.id === targetId);
  assert.equal(target?.ecosystem, 'native'); assert.equal(target.destination, 'https://github.com/actql/actql');
  assert.equal(manifest.request.targets.filter(value => value.ecosystem === 'native').length, 1,
    'One GitHub release must contain its complete selected Native target');
  const artifacts = manifest.artifacts.filter(value => value.targetId === targetId);
  const lines = [`ActQL ${manifest.release.version}`, '', manifest.request.notes.summary, '',
    `Source: ${manifest.request.source.repository}/commit/${manifest.request.source.commit}`,
    `Release-set SHA256: ${fixed.sha256}`, `Platforms: ${target.platforms.join(', ')}`,
    `Requested profiles: ${target.profiles.join(', ')}`, '',
    'Profile/platform availability is limited to the exact bound acceptance evidence; artifact presence alone does not certify support.'];
  for (const field of ['breakingChanges', 'migration', 'knownLimitations'] as const) {
    lines.push('', `${field}:`, ...manifest.request.notes[field].map(value => `- ${value}`));
  }
  lines.push('', 'Artifact SHA256:');
  for (const artifact of artifacts) lines.push(`${artifact.sha256}  ${artifact.file} (${artifact.bytes} bytes)`);
  if (fixed.review) for (const item of fixed.review.acceptance.filter(value => value.targetId === targetId))
    lines.push('', `Supplied ${item.phase}: ${item.status}; original evidence: ${item.evidence.join(', ') || '(none)'}`,
      ...item.limitations.map(value => `- ${value}`));
  const body = `${lines.join('\n')}\n`;
  assert(Buffer.byteLength(body) <= 65536, 'Native release presentation exceeds its finite bound');
  return {tag_name: manifest.release.gitTag, target_commitish: manifest.request.source.commit,
    name: `ActQL ${manifest.release.version}`, body, draft: true, prerelease: manifest.release.prerelease,
    generate_release_notes: false, make_latest: 'false'};
}

// Registry observations are DATA, not approval/currentness or a publication
// command. Real ecosystem reobservation adapters still own their HTTP/auth
// semantics. A timeout/unavailable response cannot be supplied as absence.
export function resumeReleaseSet(fixed: Fixed, observations: unknown) {
  assert.match(fixed.sha256, /^[a-f0-9]{64}$/u);
  assert(Array.isArray(observations) && observations.length === fixed.manifest.artifacts.length);
  const seen = new Set(), plan = [];
  for (const artifact of fixed.manifest.artifacts) {
    const key = `${artifact.targetId}/${artifact.file}`;
    const matches: SuppliedObservation[] = (observations as SuppliedObservation[]).filter(value => value.targetId === artifact.targetId && value.file === artifact.file);
    assert.equal(matches.length, 1, 'Missing or duplicated original registry observation');
    const value = matches[0]; assert(!seen.has(key)); seen.add(key);
    assert(['absent', 'present', 'unknown', 'conflict'].includes(value.state), 'Unknown observation state');
    exact(value, ['targetId', 'file', 'state', ...(value.state === 'present' ? ['identity'] : [])]);
    if (value.state === 'present') {
      exact(value.identity, ['name', 'version', 'bytes', 'sha256', ...(artifact.ecosystem === 'npm' ? ['integrity'] : [])]);
      for (const field of Object.keys(value.identity) as (keyof ArtifactIdentity)[]) assert.deepEqual(value.identity[field], artifact[field],
        `Occupied original artifact differs: ${key}/${field}`);
    }
    plan.push({targetId: artifact.targetId, file: artifact.file,
      action: value.state === 'present' ? 'reuse-identical' : value.state === 'absent' ? 'missing-same-bytes' : `stop-${value.state}`});
  }
  return {manifestSha256: fixed.sha256, blocked: plan.some(value => value.action.startsWith('stop-')), plan,
    qualification: 'supplied registry observation classification only; no upload, approval, retry or version selection'};
}

export function releaseSetSummary(fixed: Fixed) {
  const escape = (value: unknown) => String(value).replace(/[\\`*_[\]<>]/gu, '\\$&');
  const {request, artifacts, acceptance} = fixed.manifest;
  const lines = [`# Candidate release ${escape(request.version)}`, '',
    `Source: ${request.source.commit} (${escape(request.source.branch)})`,
    `Manifest SHA256: ${fixed.sha256}`, `Acceptance: ${acceptance}`, '',
    'This is a fixed local candidate. No owner approval, public install, stage, upload or channel change is established.', '',
    escape(request.notes.summary), '', '| Target | Package | Version | File | Bytes | SHA256 |',
    '| --- | --- | --- | --- | ---: | --- |'];
  for (const item of artifacts) lines.push(`| ${escape(item.targetId)} | ${escape(item.name)} | ${escape(item.version)} | ${escape(item.file)} | ${item.bytes} | ${item.sha256} |`);
  for (const target of request.targets) lines.push('', `Target ${escape(target.id)}: ${escape(target.destination)}`,
    `Platforms: ${target.platforms.map(escape).join(', ')}; profiles: ${target.profiles.map(escape).join(', ')}; channels: ${target.channels.map(escape).join(', ') || '(none)'}`);
  for (const field of ['breakingChanges', 'migration', 'knownLimitations'] as const) {
    lines.push('', `${field}:`);
    for (const value of request.notes[field]) lines.push(`- ${escape(value)}`);
  }
  if (fixed.review) {
    const supplied = fixed.review;
    lines.push('', '## Bound review evidence and proposed scope', '',
      `Original preparation SHA256: ${supplied.manifestSha256}`, '',
      'All provenance, environment and result labels below are supplied review DATA, not independently verified claims or owner approval.',
      'A local build has no hosted immutable artifact ID. A passed label does not promote acceptance. The protected reviewer must inspect the bound original evidence.', '',
      `Proposed publish targets: ${supplied.executionScope.publish.map(escape).join(', ') || '(none)'}`,
      `Proposed identical-missing resume targets: ${supplied.executionScope.resumeIdenticalMissing.map(escape).join(', ') || '(none)'}`,
      `Proposed promotion: ${supplied.executionScope.promote.map(item => `${escape(item.targetId)}/${escape(item.channel)}`).join(', ') || '(none)'}`, '',
      `Previous source: ${supplied.changes.previousSource || '(none supplied)'}`, `Diff evidence: ${escape(supplied.changes.diffEvidence || '(none supplied)')}`);
    for (const item of supplied.provenance) lines.push('', `Build provenance ${escape(item.targetId)} (supplied):`,
      `Recipe: ${escape(item.recipeEvidence)}; toolchain: ${escape(item.toolchainEvidence)}`,
      `Build: ${escape(JSON.stringify(item.build))}`);
    for (const item of supplied.environments) lines.push('', `Environment ${escape(item.targetId)} (declared, not certified):`,
      `Platforms: ${item.platforms.map(escape).join(', ')}; profiles: ${item.profiles.map(escape).join(', ')}`,
      `Node: ${escape(item.node ?? '(not declared)')}; Python: ${escape(item.python ?? '(not declared)')}; ABI: ${escape(item.abi)}`,
      ...item.limitations.map(value => `- ${escape(value)}`));
    for (const item of supplied.acceptance) lines.push('',
      `Reported ${escape(item.targetId)}/${escape(item.phase)}: ${escape(item.status)}; evidence: ${item.evidence.map(escape).join(', ') || '(none)'}`,
      ...item.limitations.map(value => `- ${escape(value)}`));
    lines.push('', '| Evidence | Kind | Bytes | SHA256 |', '| --- | --- | ---: | --- |');
    for (const item of supplied.evidence) lines.push(`| ${escape(item.id)} | ${escape(item.kind)} | ${item.bytes} | ${item.sha256} |`);
    lines.push('', 'Execution remains unavailable without independent owner approval, protected validator/policy and actual current execution checks.');
  } else lines.push('', 'Review evidence and explicit execution scope are not bound. This preparation alone is not a complete approval presentation.');
  return {manifestSha256: fixed.sha256, request: structuredClone(request), artifacts: structuredClone(artifacts),
    acceptance, review: fixed.review ? structuredClone(fixed.review) : null, markdown: `${lines.join('\n')}\n`};
}
