import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {constants} from 'node:fs';
import {appendFile, open, readFile, realpath, writeFile} from 'node:fs/promises';
import {basename, dirname, isAbsolute, join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {validRunRefShape} from '../packages/client-wire/client-host.generated.js';
import {validHostReleaseReceipt} from '../packages/client-wire/publication.generated.js';
import {validDeliveryAttemptLookup} from '../packages/client-wire/index.mjs';
import {pythonModelRuntimeFiles, pythonModelRuntimeProvenance, pythonSdkProducerAuditFiles,
  pythonOrderedAcceptanceFile, pythonOrderedAcceptanceLimit, pythonSharedWheelFiles, verifyPythonSharedWheelOriginal} from './python-performance-artifact.mjs';
import {verifyArchivedOrderedPythonAcceptance} from './ordinary-python-ordered-parity.mjs';
import {nativeFirstClosePid} from './native-cli-mock-scenario.mjs';
import {readOrdinaryParityCases, type OrdinaryParityCase} from './ordinary-parity-cases.mjs';
import {readLockedClientTransport} from './prepare-packed-client-install-cache.mjs';
import {openArtifactZip} from './ci-artifact-reader.mjs';
import {inspectPerformancePackageProducer} from './ordinary-performance-producer.mjs';
import {evidenceHash, integer, latencySummary, sqliteComparisonPolicy, sqliteLatencyLimits}
  from './operation-performance-sample-summary.mjs';
import {pythonFreshSqliteOperations, pythonOperationCase, pythonReleaseOperations, pythonWarmOperations,
  readPythonMeasurementOriginal, readPythonSqliteControls}
  from './operation-performance-python-input.mjs';
import {assessPythonOriginalReceipts, assessPythonWarmSampleStream} from './operation-performance-python-samples.mjs';
import {assessPythonProcessEvidence} from './operation-performance-python-process.mjs';
import {assessPythonSqliteControls} from './operation-performance-python-sqlite-controls.mjs';
import {isSeededPythonColdOperation, pythonReleaseLatencyLimits, pythonReleaseLatencyProfile} from './python-release-latency-policy.mjs';

const platforms = ['linux-x64', 'darwin-arm64'];
const sha = /^[a-f0-9]{40}$/u;
const digest = /^[a-f0-9]{64}$/u;
const id = /^[1-9][0-9]*$/u;
const officialDependencyWheel = /^https:\/\/files[.]pythonhosted[.]org\/packages\/[a-f0-9]{2}\/[a-f0-9]{2}\/[a-f0-9]+\/[A-Za-z0-9_.+-]+[.]whl$/u;
const sha256 = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
const sharedUpload = 'shared-wheel-upload.json';
const sharedArchive = 'shared-wheels.zip';
const sharedArchiveLimit = 16 * 1024 ** 2;
const sharedProducerJob = 'python-shared-wheels';

function record(value: unknown): Record<string, unknown> {
  assert(value !== null && typeof value === 'object' && !Array.isArray(value), 'Expected a release input record');
  return value as Record<string, unknown>;
}
function field(value: unknown, pattern: RegExp, description: string): string {
  assert(typeof value === 'string' && pattern.test(value), description);
  return value;
}
function exact(value: Record<string, unknown>, names: readonly string[]) {
  assert.deepEqual(Object.keys(value).sort(), names.toSorted(), 'Unexpected release input fields');
}

export function selectPythonWheel(value: unknown, platform: string) {
  assert(platforms.includes(platform), 'Unsupported Python wheel platform');
  const source = record(value);
  exact(source, ['runId', 'attempt', ...platforms]);
  const runId = field(source.runId, id, 'Exact CI run ID required');
  const attempt = field(source.attempt, id, 'Exact CI run attempt required');
  const wheels = platforms.map(target => {
    const input = record(source[target]);
    exact(input, ['artifactId', 'producerJob']);
    const artifactId = field(input.artifactId, id, 'Exact wheel artifact ID required');
    const producerJob = field(input.producerJob, /^python-wheels \([A-Za-z0-9., _-]+\)$/u,
      'Exact ordinary Python wheel producer job required');
    assert(producerJob.split(/[,()]+/u).some(part => part.trim() === target), 'Foreign producer job platform');
    return {artifactId, producerJob};
  });
  assert.notEqual(wheels[0]!.artifactId, wheels[1]!.artifactId, 'Platforms must select distinct wheel artifacts');
  return {runId, attempt, ...wheels[platforms.indexOf(platform)]!};
}

export async function admitPythonWheelProducers(source: string, selection: unknown, repository: string, token: string,
    fetchMetadata = fetch) {
  assert(sha.test(source), 'Exact Python release source required');
  const choices = platforms.map(platform => selectPythonWheel(selection, platform));
  const producers = await Promise.all(platforms.map(async (platform, index) => {
    const {runId, attempt, artifactId, producerJob} = choices[index]!;
    const producer = await inspectPerformancePackageProducer({
      repository, sourceSha: source, runId, artifactId, producerJob, token, adapter: 'python',
      requireFixedSource: true, requireVerifiedSource: true,
    }, fetchMetadata);
    assert.equal(String(producer.attempt), attempt, 'Foreign ordinary wheel producer attempt');
    assert.equal(producer.artifactName, `python-wheel-acceptance-${platform}-${runId}-${attempt}`,
      'Foreign ordinary wheel producer artifact name');
    return {platform, ...producer};
  }));
  return {sourceSha: source, producers};
}

const read = async (path: string) => {
  const bytes = await readFile(path);
  assert(bytes.length <= 4 * 1024 ** 2, 'Release input exceeds bounded JSON');
  return {value: record(JSON.parse(bytes.toString('utf8'))), digest: sha256(bytes)};
};

async function companion(root: string, kind: string, expectedDigest: string, source: string) {
  const directory = join(root, kind);
  const {value, digest: actual} = await read(join(directory, 'release.json'));
  assert.equal(actual, expectedDigest, `Foreign ${kind} release manifest`);
  assert.equal(value.sourceSha, source, `Foreign ${kind} source`);
  return {directory, manifestSha256: actual, version: record(value.cohort).packageVersion};
}

function wheelRuntime(manifest: Record<string, unknown>) {
  return {
    moduleSha256: field(manifest.module_sha256, digest, 'Exact Core Wasm module required'),
    imageSha256: field(manifest.image_sha256, digest, 'Exact platform AOT image required'),
  };
}

async function validateWheel(root: string, archive: Record<string, unknown>, source: string, platform: string) {
  const producer = (await read(join(root, 'producer.json'))).value;
  assert.equal(producer.eventHeadSha, source, 'Foreign ordinary wheel producer source');
  assert.equal(archive.sourceSha, source, 'Ordinary wheel must be built from the exact RC commit');
  assert.equal(archive.platform, platform, 'Ordinary wheel must match this RC platform');
  assert.equal(`sha256:${archive.archiveSha256}`, producer.artifactDigest, 'Foreign Python wheel archive');
  const directory = join(root, 'packages', 'cohort');
  const {value, digest: actual} = await read(join(directory, 'cohort.json'));
  assert.equal(archive.manifestSha256, actual, 'Foreign wheel manifest');
  assert.equal(value.source_sha, source, 'Foreign wheel source');
  assert.equal(value.platform, platform, 'Foreign wheel platform');
  return {directory, manifestSha256: actual, version: value.package_version, runtime: wheelRuntime(value), cohort: value, producer};
}

type WheelPins = ReturnType<typeof acceptedWheelPins>;
type ReleaseWheel = WheelPins[keyof WheelPins];
type WheelArchive = {platform: string; producerArtifactId: string; wheels: WheelPins};

// Preserve paths inside admitted ordinary archives. The release set verifier
// still has to open those exact archives and hash the actual selected files.
export function pythonPublishWheelOrigins(wheels: readonly ReleaseWheel[], archives: readonly WheelArchive[]) {
  assert.deepEqual(archives.map(value => value.platform), platforms);
  return wheels.map(({distribution, file, bytes, sha256}) => {
    const members = archives.filter(archive => Object.values(archive.wheels).some(wheel =>
      wheel.distribution === distribution && wheel.file === file && wheel.bytes === bytes && wheel.sha256 === sha256))
      .map(({platform, producerArtifactId}) => ({platform, producerArtifactId, member: `cohort/wheels/${file}`}));
    assert.equal(members.length, distribution === 'actql-local-runtime' ? 1 : 2,
      `Missing exact original archive members for ${file}`);
    return {file, members};
  });
}

function selectSharedUpload(archive: Record<string, unknown>, producer: Record<string, unknown>,
    upload: Record<string, unknown>) {
  const original = record(archive.sharedWheelOriginal);
  assert.equal(upload.sourceSignatureVerified, true, 'Missing verified shared Python source signature');
  assert.equal(upload.adapter, 'python', 'Foreign shared Python producer adapter');
  assert.equal(upload.eventHeadSha, producer.eventHeadSha, 'Foreign shared Python upload source');
  assert.equal(upload.repository, producer.repository, 'Foreign shared Python upload repository');
  assert.equal(upload.runId, producer.runId, 'Foreign shared Python upload run');
  assert.equal(upload.attempt, producer.attempt, 'Foreign shared Python upload attempt');
  assert.equal(upload.producerJob, sharedProducerJob, 'Foreign shared Python upload producer job');
  assert(integer(upload.producerJobId) && upload.producerJobId > 0 && upload.producerJobId !== producer.producerJobId,
    'Expected a distinct original shared Python wheel producer job');
  assert.equal(upload.artifactName,
    `python-shared-wheels-${producer.eventHeadSha}-${producer.runId}-${producer.attempt}`,
    'Foreign shared Python upload name');
  assert.equal(upload.artifactId, original.artifactId, 'Foreign shared Python upload artifact ID');
  const expected = field(original.artifactDigest, digest, 'Exact original shared Python archive digest required');
  assert.equal(upload.artifactDigest, `sha256:${expected}`, 'Foreign shared Python upload digest');
  return {artifactDigest: expected, repository: upload.repository, producerJobId: upload.producerJobId,
    artifactName: upload.artifactName};
}

async function verifySharedUpload(root: string, archive: Record<string, unknown>, wheels: WheelPins,
    {artifactDigest, ...identity}: ReturnType<typeof selectSharedUpload>) {
  const original = record(archive.sharedWheelOriginal);
  const manifest = pythonSharedWheelFiles[0];
  const archiveWheelNames = [wheels.sdk, wheels.facade].map(wheel => `wheels/${wheel.file}`);
  const zip = await openArtifactZip(join(root, sharedArchive), {expectedSha256: artifactDigest,
    limits: {maxCompressedBytes: sharedArchiveLimit, maxTotalBytes: sharedArchiveLimit, maxEntries: 8}});
  try {
    assert.deepEqual(zip.entries.map(entry => entry.path).sort(), [manifest, ...archiveWheelNames].sort(),
      'Unexpected original shared Python ZIP members');
    assert(zip.entries.some(entry => entry.path === manifest && entry.bytes > 0 && entry.bytes <= 65536),
      'Missing bounded original shared Python manifest');
    assert.equal(await zip.digest(manifest), original.manifestSha256,
      'Original shared Python upload manifest differs from ordinary wheel acceptance');
    for (const [index, wheel] of [wheels.sdk, wheels.facade].entries()) {
      const name = archiveWheelNames[index]!;
      assert.equal(zip.entries.find(entry => entry.path === name)?.bytes, wheel.bytes, 'Foreign shared Python wheel length');
      assert.equal(await zip.digest(name), wheel.sha256, 'Foreign shared Python wheel bytes');
    }
  } finally {await zip.close();}
  return identity;
}

export async function authenticatePythonSharedUpload(root: string, source: string, platform: string,
    repository: string, token: string, {fetchMetadata = fetch, retrieveArchive = (requestedRepository, artifactId) =>
      execFileSync('gh', ['api', `/repos/${requestedRepository}/actions/artifacts/${artifactId}/zip`],
        {timeout: 60_000, maxBuffer: sharedArchiveLimit, stdio: ['ignore', 'pipe', 'pipe']})}: {
      fetchMetadata?: typeof fetch;
      retrieveArchive?: (repository: string, artifactId: string) => Uint8Array;
    } = {}) {
  assert(isAbsolute(root) && sha.test(source) && platforms.includes(platform), 'Exact shared Python RC source required');
  const archive = (await read(join(root, 'archive.json'))).value;
  const wheel = await validateWheel(root, archive, source, platform);
  assert.equal(wheel.version, '0.0.3', 'Shared Python RC requires the selected v0.0.3 wheel');
  assert.equal(wheel.producer.repository, repository, 'Foreign ordinary Python producer repository');
  const original = record(archive.sharedWheelOriginal);
  const artifactId = field(original.artifactId, id, 'Exact original shared Python upload ID required');
  const runId = field(wheel.producer.runId, id, 'Exact ordinary Python producer run required');
  const upload = await inspectPerformancePackageProducer({repository, sourceSha: source, runId, artifactId,
    token, adapter: 'python', producerJob: sharedProducerJob, requireVerifiedSource: true}, fetchMetadata);
  const selected = selectSharedUpload(archive, wheel.producer, upload);
  const bytes = retrieveArchive(repository, artifactId);
  assert(bytes.length > 0 && bytes.length <= sharedArchiveLimit, 'Invalid shared Python ZIP byte extent');
  await writeFile(join(root, sharedArchive), bytes, {flag: 'wx'});
  const verified = await verifySharedUpload(root, archive, acceptedWheelPins(wheel.cohort.wheels), selected);
  await writeFile(join(root, sharedUpload), JSON.stringify(upload, null, 2) + '\n', {flag: 'wx'});
  return verified;
}

async function verifySdkRuntimeBinding(root: string, wheels: WheelPins, cohort: Record<string, unknown>,
    archive: Record<string, unknown>, installation: Record<string, unknown>, producer: Record<string, unknown>,
    selectedVersion: string) {
  const packages = join(await realpath(root), 'packages');
  const directory = join(packages, 'cohort', 'wheels');
  assert.equal(await realpath(directory), directory, 'Python SDK wheel directory escaped the RC artifact');
  const retained = record(archive.sharedWheelOriginal);
  const original = async (file: string, expected: unknown) => {
    let body: Buffer | undefined;
    await verifyRawMeasurementFile(packages, file, expected, 65536, value => {body = value;});
    assert(body, `Missing original Python shared wheel evidence: ${file}`);
    return body;
  };
  const originals = await Promise.all([
    original(pythonSharedWheelFiles[0], retained.manifestSha256),
    original(pythonSharedWheelFiles[1], retained.originSha256),
  ]);
  const selected = await verifyPythonSharedWheelOriginal(directory, wheels.sdk, cohort, originals, producer, selectedVersion);
  assert.deepEqual(retained, selected.sharedWheelOriginal, 'Retained Python shared wheel original differs');
  const facade = wheels.facade;
  const facadeBytes = await verifyRawMeasurementFile(directory, facade.file, facade.sha256, facade.bytes);
  assert.equal(facadeBytes, facade.bytes, 'Wrong retained Python facade wheel length');
  assert.deepEqual(archive.sdkRuntimeBinding, selected.sdkRuntimeBinding, 'Retained Python SDK binding differs from the admitted wheel');
  const auditPins = record(archive.sdkProducerAudits);
  exact(auditPins, [...pythonSdkProducerAuditFiles]);
  for (const file of pythonSdkProducerAuditFiles) {
    await verifyRawMeasurementFile(packages, file, auditPins[file], 65536, bytes => {
      assert.deepEqual(record(JSON.parse(bytes.toString('utf8'))).sdk_runtime_binding, selected.sdkRuntimeBinding,
        `Foreign retained producer SDK runtime binding: ${file}`);
    });
  }
  assert.deepEqual(record(installation.audit ?? {}).sdk_runtime_binding, selected.sdkRuntimeBinding,
    'Installed Python SDK runtime binding differs from the admitted wheel');
  const upload = (await read(join(root, sharedUpload))).value;
  const sharedWheelUpload = await verifySharedUpload(root, archive, wheels, selectSharedUpload(archive, producer, upload));
  return {...selected, sharedWheelUpload};
}

function verifyReportedWheelPins(report: Record<string, unknown>, wheels: WheelPins, version: string,
    platform: string, origin: 'producer' | 'consumer') {
  const label = `Python ${origin} pip report`;
  assert(report.version === '1' && Array.isArray(report.install) && report.install.length > 0,
    `Incomplete ${label}`);
  const environment = record(report.environment);
  const linux = platform === 'linux-x64';
  assert(environment.sys_platform === (linux ? 'linux' : 'darwin') &&
    environment.platform_machine === (linux ? 'x86_64' : 'arm64'), `Foreign ${label} platform`);
  const interpreter = {
    version: field(environment.python_version, /^\d+\.\d+$/u, `Missing ${label} Python version`),
    binding: field(environment.implementation_name, /^[a-z][a-z0-9_]*$/u, `Missing ${label} Python binding`),
  };
  const pins = new Map<string, WheelPins[keyof WheelPins]>(
    Object.values(wheels).map(wheel => [wheel.distribution, wheel] as const));
  const dependencies = new Map<string, {version: string; url: string; sha256: string}>();
  for (const original of report.install) {
    const item = record(original);
    const metadata = record(item.metadata);
    const name = field(metadata.name, /^[A-Za-z0-9](?:[A-Za-z0-9_.-]*[A-Za-z0-9])?$/u,
      `Invalid wheel distribution in ${label}`).toLowerCase().replace(/[-_.]+/gu, '-');
    const download = record(item.download_info);
    const hashes = record(record(download.archive_info).hashes);
    if (!name.startsWith('actql')) {
      assert(!dependencies.has(name), `Duplicate ${name} in ${label}`);
      assert.equal(item.is_yanked, false, `Yanked ${name} wheel in ${label}`);
      dependencies.set(name, {
        version: field(metadata.version, /^\S+$/u, `Missing ${name} version in ${label}`),
        url: field(download.url, officialDependencyWheel, `Expected the exact official ${name} wheel URL in ${label}`),
        sha256: field(hashes.sha256, digest, `Missing ${name} wheel digest in ${label}`),
      });
      continue;
    }
    const selected = pins.get(name);
    assert(selected, `Foreign or duplicate ${name} in ${label}`);
    assert.equal(metadata.version, version, `Foreign ${name} version in ${label}`);
    assert.equal(item.is_yanked, false, `Yanked ${name} wheel in ${label}`);
    const url = new URL(field(download.url, /^file:\/\/\/[^\r\n]+$/u, `Expected local ${name} wheel in ${label}`));
    assert(!url.host && !url.search && !url.hash && basename(fileURLToPath(url)) === selected.file,
      `Foreign ${name} wheel filename in ${label}`);
    assert.equal(hashes.sha256, selected.sha256, `Foreign ${name} wheel digest in ${label}`);
    pins.delete(name);
  }
  assert.equal(pins.size, 0, `Missing original ActQL wheel in ${label}`);
  assert(dependencies.size > 0, `Missing original dependency wheels in ${label}`);
  return {interpreter, dependencies};
}

export async function verifyOrdinaryPythonInstallation(root: string, archive: Record<string, unknown>,
    source: string, manifestSha256: string, manifest: Record<string, unknown>) {
  const platform = manifest.platform;
  assert(typeof platform === 'string' && platforms.includes(platform), 'Unsupported original Python installation platform');
  const version = field(manifest.package_version, /^\S+$/u, 'Exact original Python installation version required');
  assert.equal(manifest.source_sha, source, 'Foreign Python installation cohort source');
  assert.equal(archive.sourceSha, source, 'Foreign Python installation archive source');
  assert.equal(archive.platform, platform, 'Foreign Python installation archive platform');
  assert.equal(archive.manifestSha256, manifestSha256, 'Foreign Python installation archive cohort');
  const wheels = acceptedWheelPins(manifest.wheels);
  const [acceptance, pip, consumer, installedPip] = await Promise.all([
    read(join(root, 'packages', 'acceptance.json')), read(join(root, 'packages', 'pip-report.json')),
    read(join(root, 'consumer.json')), read(join(root, 'consumer', 'pip-report.json')),
  ]);
  assert.equal(acceptance.digest, archive.producerAcceptanceSha256, 'Foreign producer wheel acceptance');
  assert.equal(acceptance.value.source_sha, source, 'Foreign producer acceptance source');
  assert.equal(acceptance.value.platform, platform, 'Foreign producer acceptance platform');
  assert.equal(acceptance.value.package_version, version, 'Foreign producer acceptance version');
  assert.equal(acceptance.value.cohort_sha256, manifestSha256, 'Foreign producer acceptance cohort');
  assert(acceptance.value.normal_wheel_install === true && acceptance.value.public_local_accepted === true,
    'Original ordinary wheel installation did not pass');
  assert.equal(pip.digest, archive.producerReportSha256, 'Foreign producer pip report');
  assert.equal(consumer.value.producerReportSha256, pip.digest, 'Foreign dependency closure');
  assert.equal(consumer.value.consumerReportSha256, installedPip.digest, 'Foreign ordinary consumer pip report');
  const producer = verifyReportedWheelPins(pip.value, wheels, version, platform, 'producer');
  const installed = verifyReportedWheelPins(installedPip.value, wheels, version, platform, 'consumer');
  assert.deepEqual(installed.interpreter, producer.interpreter, 'Ordinary consumer used a different Python binding');
  assert.deepEqual(installed.dependencies, producer.dependencies, 'Ordinary consumer used different dependency wheels');
  const original = record(consumer.value.interpreterIdentity);
  const interpreterIdentity = {
    python: field(original.python, /^\d+\.\d+\.\d+$/u, 'Exact installed Python version required'),
    pythonExecutableSha256: field(original.pythonExecutableSha256, digest, 'Exact installed Python executable digest required'),
  };
  assert.equal(interpreterIdentity.python, record(installedPip.value.environment).python_full_version,
    'Ordinary Python interpreter version differs from its pip report');
  return {installation: consumer.value, producerAcceptanceSha256: acceptance.digest,
    producerReportSha256: pip.digest, consumerReportSha256: installedPip.digest,
    consumerInstallationSha256: consumer.digest, interpreterIdentity, wheels,
    producerAcceptance: acceptance.value, producerReport: pip.value};
}

async function verifyRetainedOrderedPythonAcceptance(root: string, platform: string, expected: unknown,
    producerAcceptance: Record<string, unknown>, producerReport: Record<string, unknown>) {
  const packages = join(await realpath(root), 'packages');
  assert.equal(await realpath(packages), packages, 'Python ordered evidence directory escaped the RC artifact');
  let transcript: Buffer | undefined;
  await verifyRawMeasurementFile(packages, pythonOrderedAcceptanceFile, expected,
    pythonOrderedAcceptanceLimit, bytes => {transcript = bytes;});
  assert(transcript, 'Missing original ordered Python transcript');
  return verifyArchivedOrderedPythonAcceptance(transcript, producerAcceptance, producerReport, platform);
}

export async function stagePythonRelease(root: string, source: string, platform: string,
    nodeDigest: string, nativeDigest: string, selectedVersion: string) {
  assert(isAbsolute(root) && sha.test(source) && platforms.includes(platform), 'Exact RC source and platform required');
  assert(digest.test(nodeDigest) && digest.test(nativeDigest), 'Exact companion manifest digests required');
  assert.equal(selectedVersion, '0.0.3', 'Python release evidence requires the selected v0.0.3 release');
  const archive = (await read(join(root, 'archive.json'))).value;
  const [node, native, wheel] = await Promise.all([
    companion(root, 'node', nodeDigest, source), companion(root, 'native', nativeDigest, source),
    validateWheel(root, archive, source, platform),
  ]);
  assert.equal(node.version, selectedVersion, 'Node release version differs');
  assert.equal(native.version, selectedVersion, 'Native release version differs');
  assert.equal(wheel.version, selectedVersion, 'Python release version differs');
  const {installation, interpreterIdentity, wheels, producerAcceptance, producerReport} =
    await verifyOrdinaryPythonInstallation(root, archive, source, wheel.manifestSha256, wheel.cohort);
  await verifyRetainedOrderedPythonAcceptance(root, platform, archive.producerOrderedAcceptanceSha256,
    producerAcceptance, producerReport);
  await verifyRetainedModelRuntime(root, archive, wheel.cohort);
  await verifySdkRuntimeBinding(root, wheels, wheel.cohort, archive, installation, wheel.producer, selectedVersion);
  const venv = field(installation.venv, /^\/[^\r\n]+$/u, 'Missing installed Python interpreter');
  const consumer = field(installation.sitePackages, /^\/[^\r\n]+$/u, 'Missing installed Python package root');
  assert.equal(venv, join(root, 'consumer', 'venv'));
  assert(resolve(consumer) === consumer && consumer.startsWith(venv + '/'), 'Python consumer escaped the fresh environment');
  const stage = {sourceSha: source,
    node: {directory: node.directory, manifestSha256: node.manifestSha256, kind: 'release'},
    native: {directory: native.directory, manifestSha256: native.manifestSha256},
    python: {directory: wheel.directory, manifestSha256: wheel.manifestSha256,
      packageVersion: wheel.version, interpreter: join(venv, 'bin', 'python'), consumer, runtime: wheel.runtime, interpreterIdentity}};
  await writeFile(join(root, 'staging.json'), JSON.stringify(stage) + '\n', {flag: 'wx'});
}

function acceptedWheelPins(value: unknown) {
  assert(Array.isArray(value) && value.length === 3, 'Expected three ordinary wheels for this platform');
  const rows = value.map(record);
  const pin = (distribution: 'actql' | 'actql-sdk' | 'actql-local-runtime') => {
    const selected = rows.filter(wheel => wheel.distribution === distribution);
    assert.equal(selected.length, 1, `Expected the original ${distribution} wheel`);
    const {bytes, file, sha256} = selected[0]!;
    assert(typeof bytes === 'number' && Number.isSafeInteger(bytes) && bytes > 0, 'Exact Python wheel length required');
    return {distribution, file: field(file, /^[A-Za-z0-9][A-Za-z0-9._-]*\.whl$/u, 'Exact Python wheel filename required'),
      bytes, sha256: field(sha256, digest, 'Exact Python wheel digest required')};
  };
  const pins = {facade: pin('actql'), sdk: pin('actql-sdk'), runtime: pin('actql-local-runtime')};
  assert.equal(new Set(Object.values(pins).map(wheel => wheel.file)).size, 3, 'Repeated ordinary Python wheel filename');
  return pins;
}

async function verifyRawMeasurementFile(directory: string, file: string, expected: unknown, limit: number,
                                        consume?: (contents: Buffer) => void) {
  const expectedDigest = field(expected, digest, `Missing Python measurement digest: ${file}`);
  const handle = await open(join(directory, file), constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
  try {
    const metadata = await handle.stat();
    assert(metadata.isFile() && metadata.size <= limit, `Invalid retained Python measurement: ${file}`);
    const hash = createHash('sha256');
    const buffer = Buffer.alloc(Math.min(64 * 1024, metadata.size + 1));
    const contents = consume ? Buffer.alloc(metadata.size) : undefined;
    let bytes = 0;
    while (bytes <= metadata.size) {
      const {bytesRead} = await handle.read(buffer, 0, Math.min(buffer.length, metadata.size + 1 - bytes), bytes);
      if (!bytesRead) break;
      contents?.set(buffer.subarray(0, Math.min(bytesRead, metadata.size - bytes)), bytes);
      bytes += bytesRead;
      hash.update(buffer.subarray(0, bytesRead));
    }
    assert.equal(bytes, metadata.size, `Wrong retained Python measurement length: ${file}`);
    assert.equal(hash.digest('hex'), expectedDigest, `Foreign retained Python measurement: ${file}`);
    if (contents) consume?.(contents);
    return bytes;
  } finally {
    await handle.close();
  }
}

async function verifyRetainedModelRuntime(root: string, archive: Record<string, unknown>, cohort: Record<string, unknown>) {
  const selected = record(archive.modelRuntime);
  const packages = join(await realpath(root), 'packages');
  const original = async (name: keyof typeof pythonModelRuntimeFiles, expected: unknown, limit: number) => {
    const path = join(packages, pythonModelRuntimeFiles[name]);
    const directory = dirname(path);
    assert.equal(await realpath(directory), directory, 'Python Model evidence directory escaped the RC artifact');
    let body: Buffer | undefined;
    await verifyRawMeasurementFile(directory, basename(path), expected, limit, value => {body = value;});
    assert(body, 'Missing original Python Model runtime evidence');
    return body;
  };
  const [runtimeProducer, originalManifest, cryptoProducer, installedManifest] = await Promise.all([
    original('runtimeProducer', selected.runtimeProducerSha256, 2 * 1024 ** 2),
    original('originalManifest', selected.runtimeManifestSha256, 65536),
    original('cryptoProducer', selected.cryptoProducerSha256, 2 * 1024 ** 2),
    original('installedManifest', selected.installedManifestSha256, 65536),
  ]);
  const model = pythonModelRuntimeProvenance(cohort, {runtimeProducer, originalManifest, cryptoProducer, installedManifest});
  assert.deepEqual(model, selected, 'Retained Python Model runtime tuple differs from the admitted wheel');
  return model;
}

function milliseconds(value: unknown): value is number {
  return typeof value === 'number' && Number.isFinite(value) && value >= 0;
}

function originalLatency(contents: Buffer, operation: string, assessment: Record<string, unknown>, minimum: number) {
  const report = record(JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(contents)));
  assert(report.sourceSha === assessment.sourceSha && report.cohortSha256 === assessment.cohortSha256 &&
    report.executionPath === 'python-sdk', `Foreign retained Python measurement source or cohort: ${operation}`);
  const protocol = record(report.protocol);
  assert(protocol.adapter === 'python' && protocol.operation === operation, `Foreign retained Python timing route: ${operation}`);
  assert(Array.isArray(report.latency) && report.latency.length === 1, `Expected one retained Python series: ${operation}`);
  const series = record(report.latency[0]);
  assert(series.operation === operation && series.mode === 'final' && series.profiled === false &&
    series.load === 'isolated' && series.stoppedEarly === false && Array.isArray(series.samples),
  `Incomplete retained Python timing series: ${operation}`);
  const samples = series.samples.map((entry, index) => {
    const sample = record(entry);
    const {wallNs, cpuUserUs, cpuSystemUs} = sample;
    assert(sample.iteration === index && sample.completed === true && sample.verified === true &&
      integer(wallNs) && integer(cpuUserUs) && integer(cpuSystemUs),
    `Incomplete retained Python sample: ${operation}/${index}`);
    return {wallNs, cpuUserUs, cpuSystemUs};
  });
  return latencySummary(samples, minimum);
}

async function verifyRetainedMeasurements(root: string, assessment: Record<string, unknown>, profile: Record<string, unknown>,
    version: string, interpreter: string, frozenNs: number) {
  const reports = record(assessment.measurementReports), gates = record(assessment.gates);
  const controls = record(profile.operations);
  const operations = pythonReleaseOperations(version);
  exact(reports, [...operations]);
  exact(gates, [...operations]);
  const measurements = join(await realpath(root), 'measurements');
  // All timed waits on this platform use the same perf_counter_ns clock.
  let previousWaitEnd = frozenNs, firstWaitStart: number | undefined;
  for (const operation of operations) {
    const directory = join(measurements, operation);
    assert.equal(await realpath(directory), directory, 'Python measurement directory escaped its artifact path');
    const maxReport = 16 * 1024 ** 2;
    const gate = record(gates[operation]);
    assert(gate.status === 'passed' && Array.isArray(gate.failures) && gate.failures.length === 0 &&
      Array.isArray(gate.missing) && gate.missing.length === 0, `Incomplete retained Python public operation: ${operation}`);
    const warm = operation.startsWith('warm-');
    const minimum = warm ? 100 : 30;
    let original: ReturnType<typeof latencySummary> | undefined;
    await verifyRawMeasurementFile(directory, 'measurements.json', reports[operation], maxReport, contents => {
      original = originalLatency(contents, operation, assessment, minimum);
    });
    const {count: samples, medianMs, p95Ms, maxMs} = record(gate.summary);
    assert(integer(samples) && samples >= minimum && milliseconds(medianMs) && milliseconds(p95Ms) &&
      milliseconds(maxMs) && medianMs <= p95Ms && p95Ms <= maxMs, `Incomplete retained Python latency summary: ${operation}`);
    const absolute = pythonReleaseLatencyLimits(operation);
    const target = record(gate.target);
    assert.equal(target.p95Ms, absolute.p95Ms, `Foreign Python p95 target: ${operation}`);
    assert.equal(target.maxMs, absolute.maxMs, `Foreign Python maximum target: ${operation}`);
    assert(p95Ms <= absolute.p95Ms && maxMs <= absolute.maxMs,
      `Retained Python public latency exceeds the absolute limit: ${operation}`);
    if (warm) {
      const limits = record(controls[operation]);
      assert(milliseconds(limits.medianMs) && milliseconds(limits.p95Ms) && limits.medianMs <= limits.p95Ms,
        `Retained Python SQLite diagnostic limits differ: ${operation}`);
    }
    const receipts = record(record(gate[warm ? 'warmProcessReceipts' : 'coldProcessReceipts']).receipts);
    const hasSeed = isSeededPythonColdOperation(operation);
    const count = Object.keys(receipts).length - Number(hasSeed);
    assert(warm ? count === 1 : count === samples, `Incomplete Python measurement child receipts: ${operation}`);
    assert(original && original.count === samples && original.medianMs === medianMs && original.p95Ms === p95Ms &&
      original.maxMs === maxMs, `Retained Python latency summary differs from original samples: ${operation}`);
    const labels = Array.from({length: count}, (_, index) => String(index));
    if (hasSeed) labels.unshift('seed');
    exact(receipts, labels);
    if (warm) {
      await verifyRawMeasurementFile(directory, '0-samples.jsonl', record(gate.warmSampleStream).streamSha256, 4 * 1024 ** 2);
    }
    let remaining = maxReport;
    for (const label of labels) {
      const receipt = record(receipts[label]);
      remaining -= await verifyRawMeasurementFile(directory, label + '-child.json', receipt.sampleSha256, remaining);
      remaining -= await verifyRawMeasurementFile(directory, label + '.command.json', receipt.waitSha256, remaining, contents => {
        const wait = record(JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(contents)));
        assert.equal(wait.executable, interpreter, `Foreign Python timing interpreter: ${operation}/${label}`);
        const {startedNs, endedNs, wallNs} = wait;
        assert(integer(startedNs) && integer(endedNs) && startedNs > frozenNs && endedNs >= startedNs,
          `Python public timing did not follow its SQLite profile freeze: ${operation}/${label}`);
        assert.equal(wallNs, endedNs - startedNs, `Python timing differs from its original wait: ${operation}/${label}`);
        assert(startedNs >= previousWaitEnd, `Python isolated waits overlap or are out of order: ${operation}/${label}`);
        firstWaitStart ??= startedNs;
        previousWaitEnd = endedNs;
      });
    }
  }
  assert(firstWaitStart !== undefined, 'Missing original Python public timing');
  return firstWaitStart;
}

function checkDiagnosticWait(contents: Buffer, interpreter: string, firstPublicWait: number, name: string) {
  const {executable, code, startedNs, endedNs, wallNs} =
    record(JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(contents)));
  assert(executable === interpreter && code === 0 && integer(startedNs) && integer(endedNs) &&
    startedNs > 0 && endedNs >= startedNs && wallNs === endedNs - startedNs,
  `Invalid retained Python diagnostic wait: ${name}`);
  assert(endedNs <= firstPublicWait, `Python diagnostic did not finish before original public timing: ${name}`);
}

const pythonShortOperations = ['warm-select', 'warm-result', 'cold-existing', 'first-init'] as const;
type ShortPlatform = {sourceSha: string; cohortSha256: string; interpreter: string; originalRoot: string};

export async function verifyRetainedPythonShortSamples(root: string, selected: ShortPlatform, firstFormalWait: number) {
  const archive = join(await realpath(root), 'public-short');
  assert.equal(await realpath(archive), archive, 'Python short preflight escaped its artifact path');
  assert(integer(firstFormalWait) && firstFormalWait > 0, 'Missing first original Python formal wait');
  let previousWaitEnd = 0;
  const receipts = [];
  for (const operation of pythonShortOperations) {
    const directory = join(archive, operation);
    assert.equal(await realpath(directory), directory, 'Python short preflight operation escaped its artifact path');
    const original = await readPythonMeasurementOriginal(directory, operation);
    assert(original, `Missing original Python short preflight: ${operation}`);
    const {report, measurementSha256, retained} = original;
    const protocol = record(report.protocol);
    assert(report.sourceSha === selected.sourceSha && report.cohortSha256 === selected.cohortSha256 &&
      report.executionPath === 'python-sdk' && protocol.adapter === 'python' && protocol.operation === operation &&
      protocol.releasePreflight === true && report.historyProtocolSha256 === evidenceHash(protocol),
    `Foreign Python short preflight: ${operation}`);
    const childCase = pythonOperationCase(operation);
    const expected = evidenceHash(childCase.expected);
    assert(report.fullAcceptance === false && !report.firstFailure && report.packageFailure == null &&
      record(report.cleanup).closed === true && report.installedPayloadsUnchanged === true,
    `Incomplete Python short preflight: ${operation}`);
    assert(Array.isArray(report.latency) && report.latency.length === 1, `Missing short public series: ${operation}`);
    const series = record(report.latency[0]);
    assert(series.operation === operation && series.cohortSha256 === selected.cohortSha256 &&
      series.fixtureSha256 === evidenceHash(childCase) && series.historyProtocolSha256 === report.historyProtocolSha256 &&
      series.environmentSha256 === report.environmentSha256 && report.environmentSha256 === evidenceHash(report.environment) &&
      series.mode === 'diagnostic' && series.profiled === false && series.load === 'isolated' && series.stoppedEarly === false &&
      Array.isArray(series.samples) && series.samples.length === 3, `Incomplete short public series: ${operation}`);
    const {rows} = record(report.functional);
    assert(Array.isArray(rows) && rows.length === 1, `Missing independent short public Result: ${operation}`);
    const result = record(rows[0]);
    assert(result.operation === operation && result.completed === true && result.expectedSha256 === expected &&
      result.actualSha256 === expected, `Foreign independent short public Result: ${operation}`);
    const {maxMs} = pythonReleaseLatencyLimits(operation);
    for (const [index, candidate] of series.samples.entries()) {
      const sample = record(candidate);
      assert(sample.iteration === index && sample.completed === true && sample.verified === true && sample.actualSha256 === expected &&
        integer(sample.wallNs) && sample.wallNs > 0 && sample.wallNs <= maxMs * 1_000_000,
      `Incomplete or slow original short sample: ${operation}/${index}`);
    }
    const originalReceipts = assessPythonOriginalReceipts(operation, report, retained.children);
    assert.equal(originalReceipts.status, 'passed', `Incomplete short child and wait receipts: ${operation}`);
    const samples = series.samples as Parameters<typeof assessPythonProcessEvidence>[3]['samples'];
    const processEvidence = assessPythonProcessEvidence({python: {interpreter: selected.interpreter}}, operation, report, {samples});
    assert.equal(processEvidence.status, 'passed',
      `Invalid original short process: ${operation}: ${[...processEvidence.failures, ...processEvidence.missing].join(', ')}`);
    const warm = operation.startsWith('warm-');
    const labels = warm ? ['0'] : operation === 'cold-existing' ? ['seed', '0', '1', '2'] : ['0', '1', '2'];
    exact(originalReceipts.receipts, labels);
    let streamSha256: string | undefined;
    if (warm) {
      const stream = assessPythonWarmSampleStream(report, {...series, samples}, retained.stream);
      assert(stream.status === 'passed' && 'completeRows' in stream && stream.completeRows === 3 &&
        'streamSha256' in stream && typeof stream.streamSha256 === 'string', `Invalid original short sample stream: ${operation}`);
      streamSha256 = stream.streamSha256;
    }
    const childDirectory = join(selected.originalRoot, 'public-short', operation);
    for (const label of labels) {
      const waitBytes = retained.children.get(label)?.wait;
      assert(waitBytes, `Missing original short wait: ${operation}/${label}`);
      checkDiagnosticWait(waitBytes, selected.interpreter, firstFormalWait, operation + '/' + label);
      const wait = record(JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(waitBytes)));
      const {startedNs, endedNs} = wait;
      assert(integer(startedNs) && integer(endedNs) && startedNs >= previousWaitEnd &&
        wait.cwd === childDirectory && Array.isArray(wait.args) && wait.args[4] === join(childDirectory, label + '-config.json'),
      `Foreign or overlapping original short wait: ${operation}/${label}`);
      previousWaitEnd = endedNs;
    }
    receipts.push({operation, measurementSha256, receipts: originalReceipts.receipts,
      ...(streamSha256 ? {streamSha256} : {})});
  }
  return receipts;
}

async function verifyRetainedDiagnosticReports(root: string, assessment: Record<string, unknown>,
    version: string, interpreter: string, firstPublicWait: number) {
  const gates = record(assessment.diagnosticGates);
  exact(gates, ['structure', 'history', 'chunks', 'boundaries']);
  for (const [name, entry] of Object.entries(gates)) {
    const gate = record(entry);
    assert(gate.status === 'passed' && Array.isArray(gate.failures) && gate.failures.length === 0 &&
      Array.isArray(gate.missing) && gate.missing.length === 0, `Incomplete retained Python ${name} evidence`);
  }
  const reports = record(assessment.diagnosticReports);
  const operations = pythonReleaseOperations(version);
  exact(reports, [...operations]);
  const parent = await realpath(root);
  for (const operation of operations) {
    const directory = join(parent, 'measurements', operation);
    assert.equal(await realpath(directory), directory, 'Python diagnostic report directory escaped its artifact path');
    await verifyRawMeasurementFile(directory, 'diagnostics.json', reports[operation], 4 * 1024 ** 2);
  }
  const historyDirectory = join(parent, 'diagnostic-saved-run-history');
  assert.equal(await realpath(historyDirectory), historyDirectory, 'Python Saved history directory escaped its artifact path');
  const history = record(record(gates.history).savedRunHistory);
  const files = record(history.artifacts);
  exact(files, ['attempt', 'observation', 'stdout', 'wait']);
  await verifyRawMeasurementFile(historyDirectory, 'history-attempt.json', files.attempt, 4 * 1024 ** 2);
  await verifyRawMeasurementFile(historyDirectory, 'history-observation.json', files.observation, 4 * 1024 ** 2);
  await verifyRawMeasurementFile(historyDirectory, 'saved-run-history.stdout', files.stdout, 4 * 1024 ** 2);
  await verifyRawMeasurementFile(historyDirectory, 'saved-run-history.command.json', files.wait, 16 * 1024 ** 2,
    contents => checkDiagnosticWait(contents, interpreter, firstPublicWait, 'saved-run-history'));

  const stream = record(record(gates.chunks).publicSavedStream);
  assert.equal(stream.status, 'passed', 'Incomplete retained Python Saved stream evidence');
  const streamDirectory = join(parent, 'diagnostic-public-saved-stream');
  assert.equal(await realpath(streamDirectory), streamDirectory, 'Python Saved stream directory escaped its artifact path');
  await verifyRawMeasurementFile(streamDirectory, 'public-saved-stream.command.json', record(stream.artifacts).wait, 16 * 1024 ** 2,
    contents => checkDiagnosticWait(contents, interpreter, firstPublicWait, 'public-saved-stream'));
}

async function verifyRetainedBoundaryDiagnostics(root: string, assessment: Record<string, unknown>,
    interpreter: string, firstPublicWait: number) {
  const gates = record(assessment.diagnosticGates);
  const boundaries = record(gates.boundaries);
  const processes = record(boundaries.diagnosticProcesses);
  const operations = {'warm-select': 'publication-reply-loss', 'warm-result': 'saved-continuation'};
  exact(processes, Object.keys(operations));
  const parent = await realpath(root);
  for (const [operation, name] of Object.entries(operations)) {
    const process = record(processes[operation]);
    assert.equal(process.status, 'passed', `Incomplete Python boundary process evidence: ${operation}`);
    const directory = join(parent, 'diagnostic-' + name);
    assert.equal(await realpath(directory), directory, 'Python diagnostic directory escaped its artifact path');
    const files = record(process.files);
    exact(files, ['stdout', 'stderr', 'wait']);
    await verifyRawMeasurementFile(directory, name + '.stdout', files.stdout, 4 * 1024 ** 2);
    await verifyRawMeasurementFile(directory, name + '.stderr', files.stderr, 4 * 1024 ** 2);
    await verifyRawMeasurementFile(directory, name + '.command.json', files.wait, 16 * 1024 ** 2,
      contents => checkDiagnosticWait(contents, interpreter, firstPublicWait, name));
  }
  const reopen = record(boundaries.reopenDiagnostic);
  assert.equal(reopen.status, 'passed', 'Incomplete Python cold Saved reopen evidence');
  const directory = join(parent, 'diagnostic-reopen');
  assert.equal(await realpath(directory), directory, 'Python reopen diagnostic directory escaped its artifact path');
  let remaining = 16 * 1024 ** 2;
  await verifyRawMeasurementFile(directory, 'measurements.json', reopen.reportSha256, remaining);
  const children = record(reopen.children);
  exact(children, ['seed', '0']);
  for (const label of ['seed', '0']) {
    const child = record(children[label]);
    remaining -= await verifyRawMeasurementFile(directory, label + '-child.json', child.sampleSha256, remaining);
    remaining -= await verifyRawMeasurementFile(directory, label + '.command.json', child.waitSha256, remaining,
      contents => checkDiagnosticWait(contents, interpreter, firstPublicWait, 'reopen/' + label));
  }
}

async function verifyRetainedSqliteControls(root: string, profile: Record<string, unknown>,
    stage: Parameters<typeof assessPythonSqliteControls>[0], platform: string,
    collectionStartedNs: number, collectionCompletedNs: number) {
  const pins = record(profile.controlFiles), operations = record(profile.operations);
  exact(pins, [...pythonWarmOperations]);
  exact(operations, [...pythonWarmOperations]);
  const base = join(await realpath(root), 'sqlite-controls');
  assert.equal(await realpath(base), base, 'Python SQLite control collection escaped its artifact path');
  const maxBytes = 4 * 1024 ** 2;
  const waits = new Map<string, {startedNs: string; endedNs: string}>();
  let controls: Awaited<ReturnType<typeof readPythonSqliteControls>> | undefined;
  for (const operation of pythonWarmOperations) {
    const entry = record(pins[operation]);
    const calibrated = record(operations[operation]);
    const directory = join(base, operation);
    assert.equal(await realpath(directory), directory, 'Python SQLite observation directory escaped its artifact path');
    const status = operation === 'warm-status' && entry.format === 'physical-owner-status';
    const result = operation === 'warm-result' && entry.format === 'physical-owner-result';
    const fresh = pythonFreshSqliteOperations.includes(operation) && entry.format === 'physical-owner-fresh';
    if (status || result || fresh) {
      const role = status ? 'status' : result ? 'Result' : 'fresh Run';
      exact(entry, ['format', 'observationSha256', 'receiptSha256']);
      controls ??= await readPythonSqliteControls(base);
      assert.deepEqual(controls.files[operation], entry, 'Foreign retained physical SQLite ' + role + ' control');
      const {ownedStatusReplayText, ownedStatusCancellation, ownedStatusPolicyText,
        ownedResultReplayText, ownedResultPolicyText, ownedFreshReplayText, ownedFreshReplayByOperation} = controls;
      const observation = controls.retained[operation];
      const replay = status ? ownedStatusReplayText : result ? ownedResultReplayText :
        operation === 'warm-select' ? ownedFreshReplayText : ownedFreshReplayByOperation?.[operation];
      assert(replay !== undefined, 'Missing original SQLite ' + role + ' release control');
      const comparisons = assessPythonSqliteControls(stage, platform, status ? {ownedStatusReplayText: replay,
        ...(observation === undefined ? {} : {retained: {[operation]: observation}}),
        ...(ownedStatusCancellation === undefined ? {} : {ownedStatusCancellation}),
        ...(ownedStatusPolicyText === undefined ? {} : {ownedStatusPolicyText})} :
        result ? {ownedResultReplayText: replay, ...(ownedResultPolicyText === undefined ? {} : {ownedResultPolicyText})} :
          operation === 'warm-select' ? {ownedFreshReplayText: replay} : {ownedFreshReplayByOperation: {[operation]: replay}});
      const statusReplay = comparisons['warm-statusPhysicalReplay']?.matchedStatusControl;
      const resultReplay = comparisons['warm-resultPhysicalReplay'];
      const freshReplay = comparisons[`${operation}PhysicalReplay`];
      const freshControl = freshReplay && 'matchedFreshControl' in freshReplay ? freshReplay.matchedFreshControl : undefined;
      assert(status ? statusReplay?.releasePopulation : result ? resultReplay?.releasePopulation :
        freshControl?.purpose === 'release-control',
        'Missing original release SQLite ' + role + ' population');
      const wait = (status ? statusReplay : result ? resultReplay?.matchedResultControl : freshControl)?.childWait;
      assert(wait && wait.receiptSha256 === entry.receiptSha256 &&
        BigInt(wait.startedNs) >= BigInt(collectionStartedNs) && BigInt(wait.endedNs) <= BigInt(collectionCompletedNs),
      'Python SQLite ' + role + ' child wait escaped its original collection');
      waits.set(operation, wait);
      const original = comparisons[operation];
      assert(original?.acceptanceEligible === true && 'summary' in original &&
        original.observationSha256 === entry.observationSha256,
      `Unmatched durable work in retained Python SQLite profile: ${operation}`);
      assert.deepEqual(calibrated, {observationSha256: original.observationSha256,
        fixtureSha256: original.fixtureSha256, environmentSha256: original.environmentSha256,
        connectionConditions: original.connectionConditions, acceptanceEligible: true, ...sqliteLatencyLimits(original.summary)},
      'Frozen Python SQLite profile differs from the original physical ' + role + ' control');
      continue;
    }
    exact(entry, ['observationSha256', 'receiptSha256']);
    assert(calibrated.acceptanceEligible === true && calibrated.observationSha256 === entry.observationSha256,
      `Unmatched durable work in retained Python SQLite profile: ${operation}`);
    const role = operation === 'warm-status' ? 'status' : operation === 'warm-result' ? 'result' : 'fresh-run';
    const receipt = join(directory, role);
    assert.equal(await realpath(receipt), receipt, 'Python SQLite receipt directory escaped its artifact path');
    await verifyRawMeasurementFile(directory, 'observation.json', entry.observationSha256, maxBytes);
    await verifyRawMeasurementFile(receipt, 'receipt.json', entry.receiptSha256, maxBytes, contents => {
      const raw = record(JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(contents)));
      const kind = role === 'result' ? 'delivery' : role;
      assert(raw.kind === `ordinary-python-sqlite-${kind}-control` && raw.sourceSha === profile.sourceSha &&
        raw.cohortSha256 === profile.cohortSha256 && raw.platform === profile.platform &&
        raw.observationSha256 === entry.observationSha256 && (role !== 'fresh-run' || raw.operation === operation),
      `Foreign retained Python SQLite control: ${operation}`);
      const {minimumSamples} = sqliteComparisonPolicy;
      assert(raw.profiled === false && raw.closed === true && Array.isArray(raw.samples) &&
        raw.samples.length >= minimumSamples, `Incomplete retained Python SQLite control: ${operation}`);
      const samples = raw.samples.map((entry, index) => {
        const {iteration, wallNs, cpuUserUs, cpuSystemUs} = record(entry);
        assert(iteration === index && integer(wallNs) && wallNs > 0 && integer(cpuUserUs) && integer(cpuSystemUs),
          `Invalid retained Python SQLite sample: ${operation}/${index}`);
        return {wallNs, cpuUserUs, cpuSystemUs};
      });
      const limits = sqliteLatencyLimits(latencySummary(samples, minimumSamples));
      for (const [field, value] of Object.entries(limits)) {
        assert.equal(calibrated[field], value, `Frozen Python SQLite limit differs from original control: ${operation}/${field}`);
      }
    });
  }
  let previousEnd = BigInt(collectionStartedNs);
  for (const operation of [...pythonFreshSqliteOperations, 'warm-status', 'warm-result']) {
    const wait = waits.get(operation);
    if (wait === undefined) continue;
    assert(previousEnd <= BigInt(wait.startedNs), `Python SQLite ${operation} child wait escaped its collection order`);
    previousEnd = BigInt(wait.endedNs);
  }
}

function verifySourceFreeParity(parity: Record<string, unknown>, fixture: OrdinaryParityCase, platform: string,
    interpreter: string, parityRoot: string) {
  const expected = record(fixture.value.expected);
  const caseId = field(fixture.value.id, /^[a-z][a-z0-9-]+$/u, 'Missing original parity case ID');
  assert(Array.isArray(expected.rows));
  const resultName = field(expected.resultName, /^.+$/u, 'Missing original parity Result name');
  const resultBody = Buffer.from(expected.rows.map(row => JSON.stringify(row) + '\n').join(''));
  const resultDigest = sha256(resultBody);
  const runtimes = ['node', 'python-sync', 'python-async'];
  function delivered(value: unknown) {
    assert(validHostReleaseReceipt(value), 'Missing original parity delivery receipt');
    assert.equal(value.result_name, resultName, 'Foreign parity delivery Result');
    assert.equal(value.delivered_byte_count, resultBody.length, 'Foreign parity delivery byte count');
    assert.equal(value.delivered_sha256, resultDigest, 'Foreign parity delivery digest');
    return value;
  }
  assert.equal(parity.fixtureSha256, fixture.digest, 'Foreign ordinary parity fixture');
  assert.deepEqual(parity.originalCorpusCase, fixture.original, 'Foreign original parity corpus selection');
  assert(parity.sinkOutputs !== undefined, 'Missing original parity sink outputs');
  const sinks = record(parity.sinkOutputs);
  const outputPaths = [...runtimes.flatMap(runtime => ['run', 'saved'].map(phase =>
    `${runtime}-original.json.${phase}.jsonl`)), 'native-state/rows.jsonl', 'native-state/saved.jsonl'];
  assert.deepEqual(Object.keys(sinks).sort(), outputPaths.sort(), 'Missing or foreign original parity sink path');
  const expectedSink = resultBody.toString('base64');
  for (const path of outputPaths) {
    assert.equal(sinks[path], expectedSink, `Original parity sink bytes differ from the independent oracle: ${path}`);
  }
  assert(Array.isArray(parity.observed) && parity.observed.length === 6, 'Missing original Node and Python parity phases');
  assert(Array.isArray(parity.commands), 'Missing waited ordinary parity commands');
  const observations = parity.observed.map(record);
  const commands = parity.commands.map(record);

  function clock(value: unknown): number {
    const text = field(value, /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/u,
      'Missing original parity child clock');
    const milliseconds = Date.parse(text);
    assert(Number.isFinite(milliseconds) && new Date(milliseconds).toISOString() === text,
      'Invalid original parity child clock');
    return milliseconds;
  }

  function waited(pid: unknown, matches: (args: unknown[]) => boolean):
      Record<string, unknown> & {args: unknown[]; stdout: string; startedMs: number; endedMs: number} {
    assert(typeof pid === 'number' && Number.isSafeInteger(pid) && pid > 0, 'Missing original parity child identity');
    const selected = commands.filter(value => value.pid === pid && Array.isArray(value.args) && matches(value.args));
    assert.equal(selected.length, 1, 'Expected one waited original parity child');
    const command = selected[0]!;
    assert(command.code === 0 && command.signal === null && typeof command.stdout === 'string' &&
      command.spawnFailure === undefined && command.terminationReason === undefined, 'Original parity child did not return');
    const startedMs = clock(command.startedAt), endedMs = clock(command.endedAt);
    assert(startedMs <= endedMs, 'Original parity child ended before it started');
    return {...command, args: command.args as unknown[], stdout: command.stdout, startedMs, endedMs};
  }

  const nodeRun = waited(observations.find(value => value.runtime === 'node' && value.phase === 'run')?.pid,
    args => args.at(-4) === 'run');
  const nodeFixture = field(nodeRun.args[0], /^\/[^\r\n]+$/u, 'Missing original Node parity fixture path');
  const caseRoot = join(parityRoot, caseId);
  assert.equal(nodeFixture, join(parityRoot, 'ordinary-parity-node.mjs'), 'Foreign original Node parity fixture path');
  const node = field(nodeRun.command, /^\/[^\r\n]+$/u, 'Missing original Node parity executable');

  for (const runtime of runtimes) {
    const phases = observations.filter(value => value.runtime === runtime);
    assert.deepEqual(phases.map(value => value.phase), ['run', 'saved'], 'Missing ordered original parity phases');
    const [run, saved] = phases;
    const original = run!.ref;
    assert(validRunRefShape(original), 'Missing original parity Run reference');
    assert.deepEqual(saved!.ref, original, 'Cold parity selected a different original Run');
    assert.notEqual(run!.pid, saved!.pid, 'Cold parity must open in a different process');
    let priorEndMs: number | undefined;
    let originalDelivery: {attemptId: string; receipt: ReturnType<typeof delivered>} | undefined;
    let originalDescription: Record<string, unknown> | undefined;
    for (const [index, value] of phases.entries()) {
      assert.equal(value.stage, 'observed');
      assert.equal(value.fixtureSha256, fixture.digest);
      assert.equal(value.caseId, caseId);
      assert.equal(value.status, expected.status);
      assert.equal(value.resultName, expected.resultName);
      assert.deepEqual(value.rows, expected.rows, 'Ordinary parity rows differ from the independent oracle');
      assert(value.readerComplete === true && value.submissionCalls === (index === 0 ? 1 : 0),
        'Missing original completion or cold non-submission proof');
      assert.equal(value.originalDeliveryRecovered, index === 1, 'Missing original parity delivery lookup');
      const attemptId = field(record(record(value.delivery).attempt).attempt_id, /^.+$/u,
        'Missing original parity delivery attempt');
      assert(validDeliveryAttemptLookup(value.delivery, {attemptId, resultName, runDefinitionCid: original.runDefinitionCid}) &&
        value.delivery.kind === 'found' && value.delivery.record?.state === 'succeeded',
      'Missing original acknowledged parity delivery');
      const receipt = delivered(value.delivery.hostReleaseReceipt);
      if (runtime === 'node' && expected.columns !== undefined) {
        const description = record(value.description);
        assert.deepEqual(description.ref, original, 'Foreign original typed Result reference');
        assert.equal(description.resultName, resultName, 'Foreign original typed Result name');
        assert.deepEqual(description.columns, expected.columns, 'Ordered typed Result differs from the independent oracle');
        assert.equal(description.resultArtifactCid, receipt.result_artifact_cid, 'Foreign original typed Result artifact');
        field(description.resultDefinitionCid, /^sha256:[0-9a-f]{64}$/u, 'Missing original typed Result definition');
        field(description.resultSchemaCid, /^sha256:[0-9a-f]{64}$/u, 'Missing original typed Result schema');
        if (originalDescription) assert.deepEqual(description, originalDescription, 'Cold typed Result description changed');
        originalDescription = description;
      }
      if (originalDelivery === undefined) originalDelivery = {attemptId, receipt};
      else {
        assert.notEqual(attemptId, originalDelivery.attemptId, 'Cold parity reused the original delivery attempt');
        assert.notEqual(receipt.result_delivery_receipt_cid, originalDelivery.receipt.result_delivery_receipt_cid,
          'Cold parity reused the original delivery receipt');
        assert.equal(receipt.result_artifact_cid, originalDelivery.receipt.result_artifact_cid, 'Foreign cold parity artifact');
        assert.equal(receipt.result_manifest_cid, originalDelivery.receipt.result_manifest_cid, 'Foreign cold parity Manifest');
      }
      const state = join(caseRoot, runtime);
      const command = waited(value.pid, args => args.at(-4) === value.phase);
      if (priorEndMs !== undefined) assert(priorEndMs <= command.startedMs, 'Cold parity started before its original child exited');
      priorEndMs = command.endedMs;
      const prefix = runtime === 'node' ? [nodeFixture]
        : ['-I', '-B', join(parityRoot, 'ordinary-parity-python.py'), runtime.slice('python-'.length)];
      assert.equal(command.command, runtime === 'node' ? node : interpreter, 'Foreign ordinary parity executable');
      assert.deepEqual(command.args, [...prefix, value.phase, state, join(caseRoot, 'case.json'),
        join(caseRoot, runtime + '-original.json')], 'Foreign ordinary parity fixture, state, or original path');
      const close = record(command.close);
      assert(close.pid === value.pid && close.aliveAfterClose === true && close.scopedStateFd0 === true &&
        command.closeObservationAcknowledged === true && command.closeObservationFailure === undefined &&
        command.stdinFailure === undefined, 'Missing original parity first-close observation');
      assert(platform === 'darwin-arm64' ? close.exitCode === 1 && close.stdout === '' && close.stderr === ''
        : typeof close.descriptorCount === 'number' && Number.isSafeInteger(close.descriptorCount) && close.descriptorCount >= 0,
      'Foreign parity descriptor observer');
      if (platform === 'darwin-arm64') {
        assert.deepEqual(close.command, ['/usr/sbin/lsof', '-nP', '-a', '-p', String(value.pid), '+D', state, '-F', 'pfn'],
          'Foreign state in parity descriptor observation');
      }
      const events = command.stdout.trimEnd().split('\n').map(line => record(JSON.parse(line)));
      assert.deepEqual(events, [value, {stage: 'closed', pid: value.pid, clientCloseReturned: true, hostCloseReturned: true},
        {stage: 'close-observation-ack', pid: value.pid}], 'Original parity child stdout differs from the observations');
    }
  }

  const native = record(parity.native);
  const nativeRef = field(native.ref, /^sha256:[a-f0-9]{64}$/u, 'Missing original Native parity Run CID');
  assert.equal(native.status, expected.status);
  assert.equal(native.resultName, expected.resultName);
  assert.deepEqual(native.rows, expected.rows);
  assert(native.deliveryStatus === 'delivered' && native.scopedOwnerReopen === true, 'Missing original Native parity delivery/reopen');
  assert.notEqual(native.producerPid, native.savedPid, 'Native parity must reopen under a different launcher');
  const before = waited(native.producerPid, args => args[0] === 'run' && args[1] === 'query.aql');
  const launcher = join(parityRoot, 'node_modules', 'actql', 'bin', 'actql.mjs');
  assert.equal(before.command, launcher, 'Foreign ordinary Native launcher');
  assert.deepEqual(before.args, ['run', 'query.aql', '--format', fixture.value.format, '--output', 'rows.jsonl',
    '--receipt', 'run.json', '--json'], 'Foreign ordinary Native Run command');
  const admitted = record(JSON.parse(before.stdout));
  const nativeRun = record(admitted.run);
  assert(nativeRun.run_id === nativeRef && nativeRun.status === expected.status && admitted.delivery_status === 'delivered',
    'Native parity admission differs from the original waited command');
  const after = waited(native.savedPid, args => args[0] === 'result' && args[1] === nativeRef);
  assert.equal(after.command, launcher, 'Foreign ordinary Native launcher');
  assert(before.endedMs <= after.startedMs, 'Cold Native parity started before its original child exited');
  assert.deepEqual(after.args, ['result', nativeRef, '--result', resultName, '--format', 'jsonl',
    '--output', 'saved.jsonl', '--receipt', 'saved-delivery.json', '--json'], 'Foreign ordinary Native Saved command');
  assert(typeof before.stderr === 'string' && typeof after.stderr === 'string', 'Missing original Native close diagnostics');
  const producerNativePid = nativeFirstClosePid(before.stderr), savedNativePid = nativeFirstClosePid(after.stderr);
  assert.notEqual(producerNativePid, before.pid, 'Expected the Native process below its launcher');
  assert.notEqual(savedNativePid, after.pid, 'Expected the Native process below its launcher');
  assert.notEqual(producerNativePid, savedNativePid, 'Saved must use a distinct Native process');
  assert.deepEqual([native.producerNativePid, native.savedNativePid], [producerNativePid, savedNativePid],
    'Foreign original Native close process');
  const saved = record(JSON.parse(after.stdout));
  assert.equal(record(saved.run).run_id, nativeRef, 'Cold Native parity selected a different original Run');
  assert.equal(saved.delivery_status, 'delivered', 'Cold Native parity did not deliver the original Result');
  const nativeState = join(caseRoot, 'native-state');
  function nativeDelivery(response: Record<string, unknown>, output: string, witnessed: unknown) {
    assert(Array.isArray(response.deliveries) && response.deliveries.length === 1, 'Missing original Native file delivery');
    const result = record(response.deliveries[0]);
    assert.deepEqual(result, witnessed, 'Original Native file delivery differs from the waited command');
    assert.equal(result.run_id, nativeRef, 'Foreign Native file delivery Run');
    assert.equal(result.status, 'delivered', 'Missing original Native file delivery outcome');
    const request = record(result.request);
    assert.equal(request.result, resultName, 'Foreign Native file delivery Result');
    assert.equal(request.format, 'jsonl', 'Foreign Native file delivery format');
    assert.equal(request.path, join(nativeState, output), 'Foreign parity sink destination');
    const receipt = delivered(result.receipt);
    assert.equal(request.result_cid, receipt.result_artifact_cid, 'Foreign Native file delivery artifact');
    return receipt;
  }
  const originalReceipt = nativeDelivery(admitted, 'rows.jsonl', native.originalDelivery);
  const savedReceipt = nativeDelivery(saved, 'saved.jsonl', native.savedDelivery);
  assert.equal(savedReceipt.run_definition_cid, originalReceipt.run_definition_cid, 'Foreign Native Run Definition');
  assert.equal(savedReceipt.result_artifact_cid, originalReceipt.result_artifact_cid, 'Foreign Native Result artifact');
  assert.equal(savedReceipt.result_manifest_cid, originalReceipt.result_manifest_cid, 'Foreign Native Result Manifest');
  assert.notEqual(savedReceipt.result_delivery_receipt_cid, originalReceipt.result_delivery_receipt_cid,
    'Native cold parity reused the original delivery receipt');
  const verifyArgs = ['verify', 'output', 'saved-delivery.json', 'saved.jsonl', '--json'];
  const verification = commands.filter(value => Array.isArray(value.args) && value.args[0] === 'verify');
  assert.equal(verification.length, 1, 'Missing original Native sink verification');
  const verified = waited(verification[0]!.pid, args => args[0] === 'verify');
  assert.equal(verified.command, launcher, 'Foreign ordinary Native launcher');
  assert.deepEqual(verified.args, verifyArgs, 'Foreign ordinary Native verify command');
  assert(after.endedMs <= verified.startedMs, 'Native sink verification started before Saved exited');
  const verifiedOutput = record(JSON.parse(verified.stdout));
  assert.deepEqual(verifiedOutput, native.verification, 'Native sink verification summary differs from the waited command');
  assert.equal(verifiedOutput.verified, true, 'Original Native sink was not verified');
  assert.equal(verifiedOutput.byte_count, resultBody.length, 'Foreign Native verified byte count');
  assert.equal(verifiedOutput.sha256, resultDigest, 'Foreign Native verified digest');
  assert.deepEqual(verifiedOutput.receipt_cids, [savedReceipt.result_delivery_receipt_cid], 'Foreign Native verified receipt');
}

const pythonPublicHistoryDepths = [0, 20, 100, 1000] as const;
type PublicHistoryInput = {
  sourceSha: string; platform: string; packageVersion: string; cohortSha256: string;
  producerReportSha256: string; consumerReportSha256: string; venv: string; audit: unknown;
};

async function verifyRetainedPythonPublicHistory(root: string, selected: PublicHistoryInput,
    firstPublicWait: number) {
  const fixtureSource = await readFile(fileURLToPath(new URL('./fixtures/python-product-installed.py', import.meta.url)));
  const fixtureSha256 = sha256(fixtureSource);
  const consumer = dirname(selected.venv), stageRoot = dirname(consumer);
  const input = {sourceSha: selected.sourceSha, platform: selected.platform, packageVersion: selected.packageVersion,
    producerReportSha256: selected.producerReportSha256, consumerReportSha256: selected.consumerReportSha256,
    cohortSha256: selected.cohortSha256, fixtureSha256, consumer};
  const receipts: Record<string, string> = {};
  let previousHistoryWait = 0;
  for (const facade of ['sync', 'async'] as const) for (const kind of ['completed', 'cancelled'] as const) {
    const name = `${facade}-${kind}`, archived = join(root, 'public-history', name);
    const original = join(stageRoot, 'public-history', name);
    const proof = await read(join(archived, 'history-acceptance.json'));
    const audit = await read(join(archived, 'installed-audit.json'));
    assert.deepEqual(audit.value, selected.audit, 'Foreign public history installation audit');
    const {checkpoints, ...identity} = proof.value;
    assert.deepEqual(identity, {...input, facade, kind, installedAuditSha256: audit.digest},
      'Foreign public history cohort or series');
    assert(Array.isArray(checkpoints), 'Missing public history checkpoints');
    assert.deepEqual(checkpoints.map(checkpoint => record(checkpoint).depth), pythonPublicHistoryDepths,
      'Incomplete public history depths');

    const pids = new Set<number>(), known = new Set<string>();
    let population = 0, originalKey: string | undefined;
    for (const checkpoint of checkpoints.map(record)) {
      exact(checkpoint, ['depth', 'seed', 'fresh', 'saved']);
      const depth = checkpoint.depth;
      assert(integer(depth));
      const seedCount = depth - population;
      for (const [stage, count] of [['seed', seedCount], ['fresh', 1], ['saved', 1]] as const) {
        if (count === 0) {
          assert.equal(checkpoint[stage], null, 'Empty state cannot have a seed process');
          continue;
        }
        const phase = record(checkpoint[stage]);
        exact(phase, ['pid', 'keys', 'stdoutSha256', 'waitSha256', ...(stage === 'fresh' ? ['originalReceiptSha256'] : [])]);
        if (stage === 'fresh') field(phase.originalReceiptSha256, digest, 'Missing original fresh Run receipt');
        const pid = phase.pid;
        assert(integer(pid) && pid > 0 && !pids.has(pid), 'Invalid or reused public history process');
        pids.add(pid);
        assert(Array.isArray(phase.keys), 'Missing original public history identities');
        const keys = phase.keys.map(key => field(key, digest, 'Invalid public history Run identity'));
        assert.equal(keys.length, count, 'Incomplete public history Run identities');

        const directory = join(archived, `${depth}-${stage}`);
        const {value: wait, digest: waitSha256} = await read(join(directory, 'wait.json'));
        assert.equal(waitSha256, phase.waitSha256, 'Foreign public history wait bytes');
        const command = [join(selected.venv, 'bin', 'python'), '-I', '-B', join(original, 'python-product-installed.py'),
          '--version', selected.packageVersion, '--mode', 'local', '--facade', facade, '--history-kind', kind,
          '--history-stage', stage, '--history-count', String(count), '--history-state', join(original, 'state')];
        if (stage !== 'seed') command.push('--receipt', join(original, `original-${stage === 'saved' ? 0 : depth}.json`));
        const {startedNs, endedNs, ...waitIdentity} = wait;
        assert.deepEqual(waitIdentity, {pid, command, code: 0, timedOut: false,
          clock: 'python.perf_counter_ns', timeoutSeconds: stage === 'seed' ? 120 + 5 * count : 180},
          'Foreign public history command or wait');
        assert(integer(startedNs) && integer(endedNs) && startedNs > 0 &&
          startedNs >= previousHistoryWait && endedNs >= startedNs && endedNs <= firstPublicWait,
          'Public history did not finish in order before original public timing');
        previousHistoryWait = endedNs;
        await verifyRawMeasurementFile(directory, 'stdout.jsonl', phase.stdoutSha256, 1024 * 1024, bytes => {
          const lines = bytes.toString('utf8').split('\n');
          assert.equal(lines.pop(), '', 'Incomplete public history stdout');
          const facts = {pid, facade, stage, kind, count};
          const events = [{phase: 'started', ...facts},
            ...(stage === 'seed' ? keys.map((key, index) => ({phase: 'seeded', pid, ordinal: index + 1, key})) : []),
            {phase: 'closed', ...facts, key: stage === 'seed' ? null : keys[0], first_close: true,
              submitted: stage !== 'saved'}];
          assert.deepEqual(lines.map(line => JSON.parse(line)), events, 'Incomplete public history terminal or first close');
        });
        if (stage === 'saved') {
          assert(originalKey && keys[0] === originalKey, 'Saved public history selected another original Run');
        } else {
          for (const key of keys) {
            assert(!known.has(key), 'Public history reused an existing Run');
            known.add(key);
          }
          if (stage === 'fresh' && depth === 0) originalKey = keys[0];
        }
      }
      population = depth + Number(kind === 'completed');
    }
    receipts[name] = proof.digest;
  }
  return receipts;
}

async function readAcceptedPlatform(root: string, source: string, version: string, platform: string,
    selected: ReturnType<typeof selectPythonWheel>, nodeDigest: string, nativeDigest: string, fixtures: readonly OrdinaryParityCase[]) {
  const [producer, archive, wheel, staged, parity, performance] = await Promise.all([
    read(join(root, 'producer.json')), read(join(root, 'archive.json')), read(join(root, 'packages/cohort/cohort.json')),
    read(join(root, 'staging.json')), read(join(root, 'parity/receipt.json')), read(join(root, 'assessment.json')),
  ]);
  const manifest = wheel.value;
  assert.equal(producer.value.adapter, 'python', 'Foreign wheel producer adapter');
  assert.equal(producer.value.eventHeadSha, source, 'Foreign wheel producer source');
  assert.equal(producer.value.runId, selected.runId, 'Foreign wheel producer run');
  assert.equal(String(producer.value.attempt), selected.attempt, 'Foreign wheel producer attempt');
  assert.equal(producer.value.artifactId, selected.artifactId, 'Foreign wheel producer artifact');
  assert.equal(producer.value.producerJob, selected.producerJob, 'Foreign Python wheel producer job name');
  const producerJobId = producer.value.producerJobId;
  assert(integer(producerJobId) && producerJobId > 0, 'Exact Python wheel producer job ID required');
  const producerRepository = field(producer.value.repository, /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/u,
    'Exact Python wheel producer repository required');
  const producerArtifactName = `python-wheel-acceptance-${platform}-${selected.runId}-${selected.attempt}`;
  assert.equal(producer.value.artifactName, producerArtifactName, 'Foreign Python wheel producer artifact name');
  const archiveSha256 = field(archive.value.archiveSha256, digest, 'Exact wheel archive digest required');
  assert.equal(producer.value.artifactDigest, `sha256:${archiveSha256}`, 'Foreign Python wheel archive');
  assert.equal(archive.value.manifestSha256, wheel.digest, 'Foreign retained wheel manifest');
  for (const [actualSource, actualPlatform] of [[archive.value.sourceSha, archive.value.platform],
    [manifest.source_sha, manifest.platform], [performance.value.sourceSha, performance.value.platform]]) {
    assert.equal(actualSource, source, 'Foreign retained Python release source');
    assert.equal(actualPlatform, platform, 'Foreign retained Python release platform');
  }
  assert.equal(manifest.package_version, version, 'Foreign retained Python release version');
  const {installation, producerAcceptanceSha256, producerReportSha256, consumerReportSha256,
    consumerInstallationSha256, interpreterIdentity, wheels, producerAcceptance, producerReport} =
    await verifyOrdinaryPythonInstallation(root, archive.value, source, wheel.digest, manifest);
  const producerOrderedAcceptance = await verifyRetainedOrderedPythonAcceptance(root, platform,
    archive.value.producerOrderedAcceptanceSha256, producerAcceptance, producerReport);
  for (const receipt of [staged.value, parity.value]) {
    assert.equal(receipt.sourceSha, source, 'Foreign public consumer source');
  }
  for (const [kind, expected] of [['node', nodeDigest], ['native', nativeDigest], ['python', wheel.digest]] as const) {
    assert.equal(record(staged.value[kind]).manifestSha256, expected, `Foreign staged ${kind} manifest`);
    assert.equal(record(parity.value.manifests)[kind], expected, `Foreign parity ${kind} manifest`);
  }
  assert.equal(parity.value.selection, 'mandatory', 'Missing mandatory ordinary parity');
  assert.equal(parity.value.nodePackageKind, 'release', 'Ordinary parity must use the original release packages');
  assert(parity.value.valid === true && parity.value.registryCloseReturned === true, 'Incomplete ordinary parity');
  const lockedTransport = await readLockedClientTransport();
  assert.deepEqual(parity.value.nodeTransport, {name: 'undici', version: lockedTransport.specifier.slice('undici@'.length),
    file: lockedTransport.file, integrity: lockedTransport.integrity}, 'Ordinary parity lacks the exact locked Node transport');
  const venv = field(installation.venv, /^\/[^\r\n]+$/u, 'Missing original installed Python environment');
  assert(resolve(venv) === venv && basename(venv) === 'venv' && basename(dirname(venv)) === 'consumer',
    'Foreign ordinary Python environment path');
  const interpreter = join(venv, 'bin', 'python');
  const stagedPython = record(staged.value.python);
  assert.equal(stagedPython.packageVersion, version, 'Foreign staged Python release version');
  assert.equal(stagedPython.interpreter, interpreter, 'Foreign staged Python interpreter');
  assert.deepEqual(stagedPython.interpreterIdentity, interpreterIdentity, 'Foreign staged Python interpreter identity');
  const consumer = field(installation.sitePackages, /^\/[^\r\n]+$/u, 'Missing original installed Python package root');
  assert(resolve(consumer) === consumer && consumer.startsWith(venv + '/'), 'Python consumer escaped the fresh environment');
  assert.equal(stagedPython.consumer, consumer, 'Foreign staged Python package root');
  assert(parity.value.cases !== undefined, 'Missing original parity cases');
  const cases = record(parity.value.cases);
  const caseIds = fixtures.map(fixture => field(fixture.value.id, /^[a-z][a-z0-9-]+$/u, 'Missing original parity case ID'));
  assert.deepEqual(Object.keys(cases).sort(), [...caseIds].sort(), 'Missing or foreign original parity case');
  for (const [index, fixture] of fixtures.entries()) {
    verifySourceFreeParity(record(cases[caseIds[index]!]), fixture, platform, interpreter, join(dirname(dirname(venv)), 'parity'));
  }
  assert.equal(performance.value.purpose, 'python-release-performance', 'Expected Python Gate B evidence');
  assert.equal(performance.value.latencyProfile, pythonReleaseLatencyProfile, 'Foreign Python Gate B latency profile');
  assert.equal(performance.value.cohortSha256, wheel.digest, 'Foreign performance wheel cohort');
  assert(performance.value.status === 'passed' && performance.value.fullPerformanceAccepted === true &&
    Array.isArray(performance.value.failures) && performance.value.failures.length === 0 &&
    Array.isArray(performance.value.missing) && performance.value.missing.length === 0, 'Incomplete Python Gate B');
  const runtime = wheelRuntime(manifest);
  assert.deepEqual(stagedPython.runtime, runtime, 'Foreign staged Python module or AOT image');
  assert.deepEqual(performance.value.runtime, runtime, 'Foreign performance Python module or AOT image');
  const sqliteProfile = await read(join(root, 'sqlite-profile.json'));
  assert.equal(sqliteProfile.digest, performance.value.sqliteProfileSha256, 'Foreign retained Python SQLite profile');
  assert.equal(sqliteProfile.value.purpose, 'python-sqlite-comparison-profile');
  assert.equal(sqliteProfile.value.sourceSha, source);
  assert.equal(sqliteProfile.value.platform, platform);
  assert.equal(sqliteProfile.value.cohortSha256, wheel.digest);
  assert(sqliteProfile.value.status === 'passed' && Array.isArray(sqliteProfile.value.missing) &&
    sqliteProfile.value.missing.length === 0, 'Incomplete retained Python SQLite profile');
  const freeze = await read(join(root, 'sqlite-profile-freeze.json'));
  exact(freeze.value, ['purpose', 'sourceSha', 'platform', 'cohortSha256', 'profileSha256',
    'collectionSha256', 'interpreter', 'clock', 'frozenNs']);
  assert.equal(freeze.value.purpose, 'python-sqlite-profile-freeze');
  assert.equal(freeze.value.sourceSha, source, 'Foreign Python SQLite freeze source');
  assert.equal(freeze.value.platform, platform, 'Foreign Python SQLite freeze platform');
  assert.equal(freeze.value.cohortSha256, wheel.digest, 'Foreign Python SQLite freeze cohort');
  assert.equal(freeze.value.profileSha256, sqliteProfile.digest, 'Foreign Python SQLite freeze profile');
  assert.equal(freeze.value.interpreter, interpreter, 'Foreign Python SQLite freeze interpreter');
  assert.equal(freeze.value.clock, 'python.perf_counter_ns');
  const {frozenNs} = freeze.value;
  assert(integer(frozenNs) && frozenNs > 0, 'Missing original Python SQLite freeze clock');
  const controlsRoot = join(root, 'sqlite-controls');
  const collection = await read(join(controlsRoot, 'collection.json'));
  assert.equal(collection.digest, freeze.value.collectionSha256, 'Foreign retained Python SQLite control collection');
  const controlFiles = record(sqliteProfile.value.controlFiles);
  const physicalControls = record(controlFiles['warm-status']).format === 'physical-owner-status' ||
    record(controlFiles['warm-result']).format === 'physical-owner-result' ||
    pythonFreshSqliteOperations.some(operation => record(controlFiles[operation]).format === 'physical-owner-fresh');
  exact(collection.value, ['purpose', 'sourceSha', 'platform', 'cohortSha256', 'interpreter', 'clock', 'startedNs', 'completedNs',
    'controlFiles', ...(physicalControls ? ['startSha256'] : [])]);
  assert.equal(collection.value.purpose, 'python-sqlite-control-collection');
  for (const key of ['sourceSha', 'platform', 'cohortSha256', 'interpreter', 'clock']) {
    assert.equal(collection.value[key], freeze.value[key], `Foreign Python SQLite control collection ${key}`);
  }
  const {startedNs, completedNs} = collection.value;
  assert(integer(startedNs) && integer(completedNs) && startedNs > 0 &&
    startedNs <= completedNs && completedNs <= frozenNs, 'Python SQLite controls did not finish before their profile freeze');
  assert.deepEqual(collection.value.controlFiles, sqliteProfile.value.controlFiles, 'Python SQLite profile differs from collected files');
  if (physicalControls) {
    assert.equal(await realpath(controlsRoot), controlsRoot, 'Python SQLite control collection escaped its artifact path');
    await verifyRawMeasurementFile(controlsRoot, 'collection-start.json', collection.value.startSha256, 4096, contents => {
      const start = record(JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(contents)));
      assert.deepEqual(start, {purpose: 'python-sqlite-control-collection-start', sourceSha: source, platform,
        cohortSha256: wheel.digest, interpreter, clock: freeze.value.clock, startedNs}, 'Foreign original Python SQLite collection start');
    });
  }
  await verifyRetainedSqliteControls(root, sqliteProfile.value, {sourceSha: source,
    python: {manifestSha256: wheel.digest, interpreter, interpreterIdentity, runtime}}, platform, startedNs, completedNs);
  const firstPublicWait = await verifyRetainedMeasurements(root, performance.value, sqliteProfile.value, version, interpreter, frozenNs);
  await verifyRetainedDiagnosticReports(root, performance.value, version, interpreter, firstPublicWait);
  await verifyRetainedBoundaryDiagnostics(root, performance.value, interpreter, firstPublicWait);
  const coreAbi = manifest.core_abi;
  assert(typeof coreAbi === 'number' && Number.isSafeInteger(coreAbi) && coreAbi > 0, 'Exact Python Core ABI required');
  const modelRuntime = await verifyRetainedModelRuntime(root, archive.value, manifest);
  const publicHistory = await verifyRetainedPythonPublicHistory(root, {sourceSha: source, platform,
    packageVersion: version, cohortSha256: wheel.digest, producerReportSha256, consumerReportSha256,
    venv, audit: installation.audit}, firstPublicWait);
  const shortSelection = {sourceSha: source, cohortSha256: wheel.digest, interpreter, originalRoot: dirname(dirname(venv))};
  return {assessment: performance.value, shortSelection, firstPublicWait, sdkEvidence: {cohort: manifest, archive: archive.value, installation,
    producer: producer.value}, receipt: {
    platform, producerArtifactId: selected.artifactId, producerArtifactName,
    producerJob: selected.producerJob, producerJobId, producerRepository, producerMetadataSha256: producer.digest,
    archiveSha256, manifestSha256: wheel.digest, coreAbi, ...runtime,
    recipeSha256: field(manifest.engine_recipe_sha256, digest, 'Exact platform runtime recipe required'),
    wheels,
    producerAcceptanceSha256, producerReportSha256, consumerReportSha256, consumerInstallationSha256, interpreterIdentity, modelRuntime,
    publicHistory, producerOrderedAcceptance,
    paritySha256: parity.digest, gateBSha256: performance.digest, sqliteProfileSha256: sqliteProfile.digest,
    sqliteProfileFreezeSha256: freeze.digest,
  }};
}

// Reuse the exact producer's Gate B admission of these retained bytes. The
// command reads archived data and its original process receipts without
// invoking a consumer, instantiating Python, or changing the frozen profile.
function verifyReplayedGateB(root: string, platform: string, profileDigest: string, published: Record<string, unknown>) {
  const assess = fileURLToPath(new URL('./operation-performance.mjs', import.meta.url));
  const result = spawnSync(process.execPath, [assess, '--python-release', join(root, 'staging.json'),
    '--platform', platform, '--measurements', join(root, 'measurements'),
    '--sqlite-controls', join(root, 'sqlite-controls'),
    '--sqlite-profile', join(root, 'sqlite-profile.json'), '--sqlite-profile-sha256', profileDigest,
    '--saved-run-history', join(root, 'diagnostic-saved-run-history')],
  {encoding: 'utf8', timeout: 60_000, maxBuffer: 4 * 1024 ** 2});
  assert.ifError(result.error);
  assert(result.status === 0 && result.signal === null,
    `Retained Python Gate B cannot be reproduced on ${platform}: ${result.stderr.trim() || `exit ${result.status}`}`);
  const replayed = record(JSON.parse(result.stdout));
  assert.deepEqual(replayed, published, `Retained Python Gate B differs from original assessment on ${platform}`);
  assert(replayed.status === 'passed' && replayed.fullPerformanceAccepted === true, 'Incomplete replayed Python Gate B');
}

export async function verifyPythonReleasePair(root: string, source: string, version: string,
    selection: unknown, nodeDigest: string, nativeDigest: string) {
  assert(isAbsolute(root) && sha.test(source), 'Exact Python release pair source required');
  assert.equal(version, '0.0.3', 'Python release pair requires the selected v0.0.3 release');
  assert(digest.test(nodeDigest) && digest.test(nativeDigest), 'Exact companion manifest digests required');
  const choices = [selectPythonWheel(selection, platforms[0]!), selectPythonWheel(selection, platforms[1]!)];
  const parityFixtures = await readOrdinaryParityCases();
  const [linuxEvidence, darwinEvidence] = await Promise.all([
    readAcceptedPlatform(join(root, platforms[0]!), source, version, platforms[0]!, choices[0]!,
      nodeDigest, nativeDigest, parityFixtures),
    readAcceptedPlatform(join(root, platforms[1]!), source, version, platforms[1]!, choices[1]!,
      nodeDigest, nativeDigest, parityFixtures),
  ]);
  const linux = linuxEvidence.receipt, darwin = darwinEvidence.receipt;
  assert.equal(linux.producerRepository, darwin.producerRepository, 'Python wheel producer repositories differ');
  assert.notEqual(linux.producerJobId, darwin.producerJobId, 'Both Python platforms need distinct original producer jobs');
  assert.equal(linux.coreAbi, darwin.coreAbi, 'Platform wheels disagree on the Core ABI');
  assert.equal(linux.moduleSha256, darwin.moduleSha256, 'Platform wheels disagree on the Core Wasm module');
  assert.deepEqual(linux.wheels.facade, darwin.wheels.facade, 'Platform consumers did not accept the same actql wheel bytes');
  assert.deepEqual(linux.wheels.sdk, darwin.wheels.sdk, 'Platform consumers did not accept the same actql-sdk wheel bytes');
  assert.notEqual(linux.wheels.runtime.file, darwin.wheels.runtime.file, 'Expected distinct platform runtime wheel filenames');
  assert.notEqual(linux.wheels.runtime.sha256, darwin.wheels.runtime.sha256, 'Expected distinct platform runtime wheel digests');
  const publishWheels = [linux.wheels.facade, linux.wheels.sdk, linux.wheels.runtime, darwin.wheels.runtime];
  assert.equal(new Set(publishWheels.map(wheel => wheel.file)).size, 4, 'Repeated public Python wheel filename');
  const publishWheelOrigins = pythonPublishWheelOrigins(publishWheels, [linux, darwin]);
  const [linuxShared, darwinShared] = await Promise.all([linuxEvidence, darwinEvidence].map(({receipt, sdkEvidence}) =>
    verifySdkRuntimeBinding(join(root, receipt.platform), receipt.wheels, sdkEvidence.cohort,
      sdkEvidence.archive, sdkEvidence.installation, sdkEvidence.producer, version)));
  assert(linuxShared && darwinShared);
  assert.deepEqual(linuxShared.sdkRuntimeBinding, darwinShared.sdkRuntimeBinding,
    'Platform consumers did not admit the same installed SDK runtime binding');
  assert.deepEqual(linuxShared.sharedWheelOriginal, darwinShared.sharedWheelOriginal,
    'Platform consumers did not admit one original shared Python wheel artifact');
  assert.deepEqual(linuxShared.sharedWheelUpload, darwinShared.sharedWheelUpload,
    'Platform consumers did not verify the same original shared Python upload');
  for (const {receipt, assessment} of [linuxEvidence, darwinEvidence]) {
    verifyReplayedGateB(join(root, receipt.platform), receipt.platform, receipt.sqliteProfileSha256, assessment);
  }
  const fileMockVerifier = fileURLToPath(new URL('./verify-python-file-mock.py', import.meta.url));
  const acceptedPlatforms = await Promise.all([linuxEvidence, darwinEvidence].map(async ({receipt, shortSelection, firstPublicWait}) => {
    const platformRoot = join(root, receipt.platform);
    const shortPreflight = await verifyRetainedPythonShortSamples(platformRoot, shortSelection, firstPublicWait);
    const result = spawnSync('python3', ['-I', '-B', fileMockVerifier, 'replay', '--root', platformRoot,
      '--sha256', receipt.archiveSha256, '--source', source, '--platform', receipt.platform, '--version', version],
    {encoding: 'utf8', timeout: 30_000, maxBuffer: 2 * 1024 ** 2});
    assert.ifError(result.error);
    assert(result.status === 0 && result.signal === null,
      `Retained File and signed Mock cannot be reproduced on ${receipt.platform}: ${result.stderr.trim() || `exit ${result.status}`}`);
    return {...receipt, shortPreflight, fileMock: record(JSON.parse(result.stdout))};
  }));
  return {sourceSha: source, packageVersion: version, wheelRunId: choices[0]!.runId, wheelRunAttempt: choices[0]!.attempt,
    companionManifests: {node: nodeDigest, native: nativeDigest}, parityFixtureSha256: parityFixtures[0]!.digest,
    parityCaseDigests: Object.fromEntries(parityFixtures.map(item => [item.value.id, item.digest])),
    platforms: acceptedPlatforms, sdkRuntimeBinding: linuxShared.sdkRuntimeBinding,
    sharedWheelOriginal: linuxShared.sharedWheelOriginal, sharedWheelUpload: linuxShared.sharedWheelUpload,
    publishWheels, publishWheelOrigins};
}

const [command, ...args] = process.argv.slice(2);
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (command === 'admit-wheel-producers') {
    assert.equal(args.length, 1);
    console.log(JSON.stringify(await admitPythonWheelProducers(args[0]!, JSON.parse(process.env.PYTHON_WHEEL_COHORT ?? ''),
      process.env.GITHUB_REPOSITORY!, process.env.GITHUB_TOKEN!)));
  } else if (command === 'select') {
    assert.equal(args.length, 1);
    const selected = selectPythonWheel(JSON.parse(process.env.PYTHON_WHEEL_COHORT ?? ''), args[0]!);
    assert(process.env.GITHUB_ENV);
    await appendFile(process.env.GITHUB_ENV, `PACKAGE_RUN_ID=${selected.runId}\nPACKAGE_RUN_ATTEMPT=${selected.attempt}\nPACKAGE_ARTIFACT_ID=${selected.artifactId}\nPACKAGE_PRODUCER_JOB=${selected.producerJob}\n`);
  } else if (command === 'authenticate-shared') {
    assert.equal(args.length, 3);
    console.log(JSON.stringify(await authenticatePythonSharedUpload(args[0]!, args[1]!, args[2]!,
      process.env.GITHUB_REPOSITORY!, process.env.GITHUB_TOKEN!)));
  } else if (command === 'verify-pair') {
    assert.equal(args.length, 5);
    const pair = await verifyPythonReleasePair(args[0]!, args[1]!, args[2]!,
      JSON.parse(process.env.PYTHON_WHEEL_COHORT ?? ''), args[3]!, args[4]!);
    console.log(JSON.stringify(pair));
  } else {
    assert.equal(command, 'stage');
    assert.equal(args.length, 6);
    await stagePythonRelease(args[0]!, args[1]!, args[2]!, args[3]!, args[4]!, args[5]!);
  }
}
