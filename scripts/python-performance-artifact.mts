import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {parseDocument} from 'yaml';
import {openArtifactZip} from './ci-artifact-reader.mjs';
import {releaseVersion} from './release-version.mjs';

type Wheel = {distribution: string; file: string; bytes: number; sha256: string};
type Producer = {
  adapter: string; artifactName: string; artifactDigest: string; runId: string;
  attempt: number; eventHeadSha: string; artifactId?: string; sourceSignatureVerified?: true;
};
const sha256 = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
const productDistributions = ['actql', 'actql-local-runtime', 'actql-sdk'];
const sourceSha = /^[a-f0-9]{40}$/u;
const dataSha = /^[a-f0-9]{64}$/u;
const platformName = '(linux-x64|darwin-arm64)';
const MiB = 1024 ** 2;
const runtimePrefix = 'actql_local_runtime/';
const sdkBindingMember = 'actql_sdk/_local_release_binding.json';
const notice = 'OPENSSL-LICENSE';
const cryptoLibrary: Readonly<Record<string, string>> = Object.freeze({
  'linux-x64': 'libactql_portable_crypto.so', 'darwin-arm64': 'libactql_portable_crypto.dylib',
});
export const pythonModelRuntimeFiles = Object.freeze({
  runtimeProducer: 'artifact/producer.json', originalManifest: 'artifact/artifact.json',
  cryptoProducer: 'model-crypto/producer.json', installedManifest: 'artifact/installed-runtime.json',
});
export const pythonSdkProducerAuditFiles = ['installed-before.stdout', 'installed-after.stdout'] as const;
export const pythonOrderedAcceptanceFile = 'installed-ordinary-python-ordered.stdout';
export const pythonOrderedAcceptanceLimit = 1024 ** 2;
export const pythonCancellationPhaseFiles = ['sync-cancellation-initial.stdout', 'sync-cancellation-resume.stdout',
  'async-cancellation-initial.stdout', 'async-cancellation-resume.stdout'] as const;
export const pythonCancellationPhaseLimit = 16 * 1024;
export const pythonSharedWheelFiles = ['shared-wheel-cohort.json', 'shared-wheel-artifact-origin.json'] as const;
type RuntimeFiles = Record<keyof typeof pythonModelRuntimeFiles, Buffer>;
type SharedWheelFiles = readonly [Uint8Array, Uint8Array];
type Member = {file: string; bytes: number; sha256: string};
const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});

function record(value: unknown): Record<string, unknown> {
  assert(value !== null && typeof value === 'object' && !Array.isArray(value), 'Expected an original Python Model runtime record');
  return value as Record<string, unknown>;
}

export function verifyPythonCancellationPhases(acceptance: Uint8Array, files: Readonly<Record<string, Uint8Array>>,
    selected: {sourceSha: string; platform: string; manifestSha256: string; version: string}) {
  const accepted = record(JSON.parse(decoder.decode(acceptance)));
  assert(accepted.source_sha === selected.sourceSha && accepted.platform === selected.platform &&
    accepted.cohort_sha256 === selected.manifestSha256 && accepted.package_version === selected.version &&
    accepted.normal_wheel_install === true && accepted.public_local_accepted === true &&
    accepted.installed_active_cancellation === true && accepted.cancelled_saved_recovery === true &&
    accepted.first_cancel_case_close === true && Array.isArray(accepted.steps),
  'Foreign or incomplete ordinary Python cancellation acceptance');
  assert.deepEqual(Object.keys(files).sort(), [...pythonCancellationPhaseFiles].sort(),
    'Missing or foreign ordinary Python cancellation phases');
  const steps = accepted.steps.map(record);
  const pids = new Set<number>(), stopBefore = new Map<string, unknown>();
  const phases: Record<string, string> = {};
  for (const file of pythonCancellationPhaseFiles) {
    const name = file.slice(0, -'.stdout'.length);
    const initial = file.endsWith('-initial.stdout');
    const facade = file.startsWith('sync-') ? 'sync' : 'async', phase = initial ? 'initial' : 'resume';
    const matchingSteps = steps.filter(step => step.name === name);
    assert(matchingSteps.length === 1 && matchingSteps[0]!.exit_code === 0 && matchingSteps[0]!.timed_out === false,
      `Missing successful original Python cancellation step: ${name}`);
    const bytes = files[file]!;
    assert(bytes.byteLength > 0 && bytes.byteLength <= pythonCancellationPhaseLimit,
      `Unbounded original Python cancellation phase: ${name}`);
    const observed = record(JSON.parse(decoder.decode(bytes)));
    const {pid, reported_physical_stop: stop} = observed;
    assert(observed.mode === 'local' && observed.version === selected.version && observed.case === 'cancellation' &&
      observed.actualCases === 1 && observed.facade === facade && observed.phase === phase &&
      typeof pid === 'number' && Number.isSafeInteger(pid) && pid > 0 && !pids.has(pid) &&
      (stop === 'unknown' || stop === 'confirmed') &&
      (initial || stopBefore.get(facade) !== 'confirmed' || stop === 'confirmed') &&
      observed.admitted_inflight === initial && observed.original_cancel_accepted === true &&
      observed.cancel_lookup_same === true && observed.original_run_reused === !initial &&
      observed.same_host_healthy_after_cancel === initial && observed.saved_read_only === !initial &&
      observed.first_close === true && observed.closed === true,
    `Incomplete or foreign original Python cancellation phase: ${name}`);
    if (initial) stopBefore.set(facade, stop);
    pids.add(pid);
    phases[file] = sha256(bytes);
  }
  return {sourceSha: selected.sourceSha, platform: selected.platform, cohortSha256: selected.manifestSha256,
    version: selected.version, acceptanceSha256: sha256(acceptance), phases};
}

function originalMember(file: string, value: unknown, maximum: number): Member {
  const {bytes, sha256} = record(value);
  assert(typeof bytes === 'number' && Number.isSafeInteger(bytes) && bytes > 0 && bytes <= maximum &&
    typeof sha256 === 'string' && dataSha.test(sha256), `Invalid Python Model runtime member identity: ${file}`);
  return {file, bytes, sha256};
}

export async function readPythonSdkRuntimeBinding(directory: string, sdk: Member, cohort: Record<string, unknown>,
    {requirePairedRuntime = false} = {}) {
  return (await readOriginalSdkRuntimeBinding(directory, sdk, cohort, requirePairedRuntime)).identity;
}

async function readOriginalSdkRuntimeBinding(directory: string, sdk: Member, cohort: Record<string, unknown>,
    requirePairedRuntime: boolean) {
  const wheel = await openArtifactZip(join(directory, sdk.file), {expectedSha256: sdk.sha256});
  try {
    assert.equal(wheel.compressedBytes, sdk.bytes, 'Wrong original Python SDK wheel length');
    const entry = wheel.entries.find(value => value.path === sdkBindingMember);
    assert(entry && entry.bytes > 0 && entry.bytes <= 65536, 'Missing or oversized Python SDK runtime binding member');
    const bytes = await wheel.read(sdkBindingMember);
    const wire = decoder.decode(bytes);
    const binding = record(JSON.parse(wire));
    assert.equal(binding.source_sha, cohort.source_sha, 'Foreign Python SDK runtime binding source');
    assert.equal(binding.package_version, cohort.package_version, 'Foreign Python SDK runtime binding version');
    assert.equal(binding.core_abi, cohort.core_abi, 'Foreign Python SDK runtime binding Core ABI');
    if (requirePairedRuntime || Object.hasOwn(binding, 'artifact_sha256_by_platform')) {
      // JSON.parse admits the syntax. Check the original text for duplicate
      // decoded names before relying on the parsed binding or platform table.
      const document = parseDocument(wire, {schema: 'json', uniqueKeys: true});
      assert(!document.errors.some(error => error.code === 'DUPLICATE_KEY'),
        'Duplicate Python SDK runtime binding field');
      assert.equal(document.errors.length, 0, 'Invalid shared Python SDK runtime binding document');
      assert.deepEqual(Object.keys(binding).sort(),
        ['artifact_sha256_by_platform', 'core_abi', 'package_version', 'runtime_allocation', 'source_sha'],
        'Expected the original shared Python SDK binding fields');
      assert.equal(binding.runtime_allocation, 'platform', 'Expected platform-owned Python runtime allocation');
      const artifacts = record(binding.artifact_sha256_by_platform);
      assert.deepEqual(Object.keys(artifacts).sort(), ['darwin-arm64', 'linux-x64'],
        'Expected both original Python SDK runtime platforms');
      assert(Object.values(artifacts).every(value => typeof value === 'string' && dataSha.test(value)),
        'Missing version-staged Python SDK runtime digest');
      assert.notEqual(artifacts['darwin-arm64'], artifacts['linux-x64'],
        'Both Python SDK runtime platforms require distinct artifact identities');
      const platform = cohort.platform;
      assert(typeof platform === 'string' && Object.hasOwn(artifacts, platform), 'Foreign Python SDK execution platform');
      assert.equal(artifacts[platform], cohort.artifact_sha256,
        'Foreign Python SDK runtime binding for the selected platform');
    }
    return {binding, identity: {member: sdkBindingMember, bytes: bytes.length, sha256: sha256(bytes), wheel_sha256: sdk.sha256}};
  } finally {await wheel.close();}
}

function sharedWheelRecord(bytes: Uint8Array, file: string, fields: readonly string[]) {
  assert(bytes.length > 0 && bytes.length <= 65536, `Invalid Python shared wheel evidence size: ${file}`);
  const wire = decoder.decode(bytes);
  const value = record(JSON.parse(wire));
  const document = parseDocument(wire, {schema: 'json', uniqueKeys: true});
  assert.equal(document.errors.length, 0, `Invalid or duplicate Python shared wheel evidence: ${file}`);
  assert.deepEqual(Object.keys(value).sort(), fields, `Unexpected Python shared wheel evidence fields: ${file}`);
  return value;
}

export async function verifyPythonSharedWheelOriginal(directory: string, sdk: Member, cohort: Record<string, unknown>,
    [manifestBytes, originBytes]: SharedWheelFiles, producer: Record<string, unknown>, selectedVersion: string) {
  const manifest = sharedWheelRecord(manifestBytes, pythonSharedWheelFiles[0],
    ['binding', 'package_version', 'release_version', 'source_sha', 'wheels']);
  const origin = sharedWheelRecord(originBytes, pythonSharedWheelFiles[1],
    ['artifactDigest', 'artifactId', 'runAttempt', 'runId', 'source']);
  const {source, runId, runAttempt, artifactId, artifactDigest} = origin;
  assert(source === cohort.source_sha && source === producer.eventHeadSha &&
    manifest.source_sha === source, 'Foreign original Python shared wheel source');
  assert(typeof runId === 'string' && /^[1-9][0-9]*$/u.test(runId) && runId === producer.runId &&
    typeof runAttempt === 'string' && /^[1-9][0-9]*$/u.test(runAttempt) && runAttempt === String(producer.attempt),
    'Foreign original Python shared wheel run or attempt');
  assert(typeof producer.artifactId === 'string' && /^[1-9][0-9]*$/u.test(producer.artifactId) &&
    typeof artifactId === 'string' && /^[1-9][0-9]*$/u.test(artifactId) && artifactId !== producer.artifactId &&
    typeof artifactDigest === 'string' && dataSha.test(artifactDigest), 'Invalid original Python shared wheel artifact identity');
  assert(manifest.release_version === selectedVersion && manifest.package_version === cohort.package_version,
    'Foreign original Python shared wheel version');
  assert(Array.isArray(cohort.wheels));
  const pureWheels = cohort.wheels.map(record).filter(wheel => wheel.distribution !== 'actql-local-runtime');
  assert.equal(pureWheels.length, 2, 'Expected both installed pure Python wheel identities');
  assert(Array.isArray(manifest.wheels) && manifest.wheels.length === 2, 'Expected both original shared Python wheels');
  const sharedWheels = manifest.wheels.map(record);
  assert.deepEqual(sharedWheels.map(wheel => wheel.distribution).sort(), ['actql', 'actql-sdk'],
    'Unexpected original shared Python wheel roles');
  for (const wheel of sharedWheels) {
    assert.deepEqual(wheel, pureWheels.find(value => value.distribution === wheel.distribution),
      'Original shared Python wheel differs from the admitted wheel');
  }
  const runtime = await readOriginalSdkRuntimeBinding(directory, sdk, cohort, true);
  assert.deepEqual(manifest.binding, runtime.binding, 'Original Python shared manifest differs from the actual SDK wheel binding');
  return {sdkRuntimeBinding: runtime.identity, sharedWheelOriginal: {
    artifactId, artifactDigest, runId, runAttempt, manifestSha256: sha256(manifestBytes), originSha256: sha256(originBytes),
  }};
}

// Used both at the exact platform ZIP and on the same originals carried by
// that RC platform's receipt. The wheel itself is inspected at ingress.
export function pythonModelRuntimeProvenance(cohortInput: unknown, files: RuntimeFiles) {
  const cohort = record(cohortInput);
  const {source_sha: source, platform, package_version: version} = cohort;
  assert(typeof source === 'string' && sourceSha.test(source) && typeof platform === 'string' &&
    Object.hasOwn(cryptoLibrary, platform) && version === '0.0.3', 'Foreign Python Model runtime cohort');
  assert(typeof cohort.core_abi === 'number' && Number.isSafeInteger(cohort.core_abi) && cohort.core_abi > 0 &&
    [cohort.module_sha256, cohort.image_sha256, cohort.engine_recipe_sha256].every(pin =>
      typeof pin === 'string' && dataSha.test(pin)), 'Missing Python Model runtime ABI or component pins');
  const {runtimeProducer, originalManifest, cryptoProducer, installedManifest} = files;
  for (const [body, maximum] of [[runtimeProducer, 2 * MiB], [originalManifest, 65536],
    [cryptoProducer, 2 * MiB], [installedManifest, 65536]] as const) {
    assert(body.length > 0 && body.length <= maximum, 'Missing or oversized Python Model runtime evidence');
  }
  const parse = (body: Buffer) => record(JSON.parse(decoder.decode(body)));
  const runtime = parse(runtimeProducer), original = parse(originalManifest), crypto = parse(cryptoProducer),
    installed = parse(installedManifest);
  const runtimeManifestSha256 = sha256(originalManifest), installedManifestSha256 = sha256(installedManifest),
    cryptoProducerSha256 = sha256(cryptoProducer);
  const projection = record(cohort.release_metadata), image = record(original.compiled_image);
  assert(runtime.scope === 'ordinary_platform_components_only' && runtime.source_sha === source &&
    runtime.package_version === original.package_version && runtime.core_abi === cohort.core_abi &&
    runtime.artifact_sha256 === runtimeManifestSha256 && projection.source_artifact_sha256 === runtimeManifestSha256 &&
    projection.source_package_version === original.package_version && projection.version === version &&
    original.source_sha === source && original.platform === platform && original.core_abi === cohort.core_abi &&
    image.source_sha === source && image.package_version === original.package_version &&
    record(original.module).sha256 === cohort.module_sha256 && image.module_sha256 === cohort.module_sha256 &&
    image.sha256 === cohort.image_sha256 && image.platform === platform && image.core_abi === cohort.core_abi &&
    record(original.engine_recipe).sha256 === cohort.engine_recipe_sha256 &&
    installedManifestSha256 === cohort.artifact_sha256, 'Foreign Python Model runtime manifest or release projection');
  assert.deepEqual(runtime.artifact, original, 'Python runtime producer artifact differs from its original manifest');
  assert.deepEqual(installed, {...original, package_version: version, compiled_image: {...image, package_version: version}},
    'Version staging changed original Python Model runtime members');
  assert(runtime.model_crypto_receipt_sha256 === cryptoProducerSha256 && crypto.source === source &&
    crypto.target === platform && crypto.loaded === false, 'Foreign Python Model crypto producer');
  const descriptor = record(original.model_crypto);
  const library = originalMember(cryptoLibrary[platform]!, crypto.library, 16 * MiB);
  const legal = originalMember(notice, crypto.notice, MiB);
  assert.deepEqual(descriptor.library, library, 'Python Model crypto library differs from its original producer');
  assert.equal(descriptor.notice_sha256, legal.sha256, 'Python Model crypto notice differs from its original producer');
  assert(Array.isArray(cohort.wheels));
  const runtimeWheels = cohort.wheels.map(record).filter(wheel => wheel.distribution === 'actql-local-runtime');
  const wheel = record(runtimeWheels[0]);
  assert(runtimeWheels.length === 1 && typeof wheel.file === 'string' && /^[A-Za-z0-9_.+-]+[.]whl$/u.test(wheel.file),
    'Expected the original Python runtime wheel');
  return {source, platform, packageVersion: version, runtimeProducerSha256: sha256(runtimeProducer), runtimeManifestSha256,
    installedManifestSha256, cryptoProducerSha256, wheel: originalMember(wheel.file, wheel, 256 * MiB), library, notice: legal};
}

export async function extractPythonPerformanceArtifact(
    {archive, producer, output, expectedVersion}:
      {archive: string; producer: Producer; output: string; expectedVersion?: string}) {
  assert.equal(producer.adapter, 'python');
  assert.match(producer.artifactDigest, /^sha256:[a-f0-9]{64}$/u);
  assert.match(producer.eventHeadSha, sourceSha);
  assert.match(producer.runId, /^[1-9][0-9]*$/u);
  assert(Number.isSafeInteger(producer.attempt) && producer.attempt > 0, 'Exact producer attempt required');
  const name = new RegExp(`^python-wheel-acceptance-${platformName}-${producer.runId}-${producer.attempt}$`, 'u');
  const match = name.exec(producer.artifactName);
  assert(match, 'Expected the selected original Python wheel acceptance artifact');

  const zip = await openArtifactZip(archive, {expectedSha256: producer.artifactDigest});
  try {
    const smallMember = async (entry: string, maximum = 4 * MiB) => {
      const info = zip.entries.find(member => member.path === entry);
      assert(info && info.bytes <= maximum, `Missing or oversized Python producer member: ${entry}`);
      return zip.read(entry);
    };
    const manifest = await smallMember('cohort/cohort.json');
    const acceptance = await smallMember('acceptance.json');
    const pipReport = await smallMember('pip-report.json');
    const cohort = JSON.parse(manifest.toString('utf8')) as {
      source_sha: string; platform: string; package_version?: string; wheels: Wheel[];
    };
    const observed = JSON.parse(acceptance.toString('utf8')) as {
      source_sha: string; platform: string; package_version?: string; cohort_sha256: string;
      normal_wheel_install: unknown; public_local_accepted?: unknown;
    };
    if (expectedVersion !== undefined) {
      const version = releaseVersion(expectedVersion);
      assert(version.line === '0.0' && !version.prerelease, 'Expected the selected stable Python release version');
      assert.equal(cohort.package_version, version.pythonVersion, 'Ordinary Python wheel differs from the selected RC version');
      assert.equal(observed.package_version, version.pythonVersion, 'Ordinary Python acceptance differs from the selected RC version');
    }
    const manifestSha256 = sha256(manifest);
    assert.match(cohort.source_sha, sourceSha);
    if (producer.sourceSignatureVerified === true) {
      assert.equal(cohort.source_sha, producer.eventHeadSha, 'Foreign signed Python wheel archive source');
    }
    assert.equal(cohort.platform, match[1], 'Python archive platform differs from the producer artifact');
    assert.equal(observed.source_sha, cohort.source_sha, 'Normal acceptance belongs to another source');
    assert.equal(observed.platform, cohort.platform, 'Normal acceptance belongs to another platform');
    assert.equal(observed.cohort_sha256, manifestSha256, 'Normal acceptance belongs to another cohort');
    assert.equal(observed.normal_wheel_install, true, 'Ordinary wheel install did not pass');
    if (expectedVersion !== undefined) {
      assert.equal(observed.public_local_accepted, true, 'Ordinary Python public Local acceptance did not pass');
    }

    assert.deepEqual(cohort.wheels.map(wheel => wheel.distribution).sort(), productDistributions);
    assert.equal(new Set(cohort.wheels.map(wheel => wheel.file)).size, productDistributions.length);
    const wheels: {file: string; body: Buffer}[] = [];
    for (const wheel of cohort.wheels) {
      assert.match(wheel.file, /^[A-Za-z0-9_.+-]+[.]whl$/u);
      assert.match(wheel.sha256, dataSha);
      const body = await zip.read(`cohort/wheels/${wheel.file}`);
      assert.equal(body.length, wheel.bytes, 'Python wheel length differs from the original manifest');
      assert.equal(sha256(body), wheel.sha256, 'Python wheel SHA-256 differs from the original manifest');
      wheels.push({file: wheel.file, body});
    }

    const ordered = expectedVersion === '0.0.3'
      ? await smallMember(pythonOrderedAcceptanceFile, pythonOrderedAcceptanceLimit) : undefined;
    const cancellation = expectedVersion === '0.0.3' ? Object.fromEntries(await Promise.all(
      pythonCancellationPhaseFiles.map(async file => [file, await smallMember(file, pythonCancellationPhaseLimit)] as const)))
      : undefined;
    const cancellationProof = cancellation === undefined ? undefined : verifyPythonCancellationPhases(acceptance, cancellation, {
      sourceSha: cohort.source_sha, platform: cohort.platform, manifestSha256, version: '0.0.3'});
    const ordinaryModelRelease = cohort.package_version === '0.0.3';
    const sharedFiles = ordinaryModelRelease && expectedVersion !== undefined ? [
      await smallMember(pythonSharedWheelFiles[0], 65536), await smallMember(pythonSharedWheelFiles[1], 65536),
    ] as const : undefined;
    const runtimeOriginals = ordinaryModelRelease ? {
      runtimeProducer: await smallMember(pythonModelRuntimeFiles.runtimeProducer, 2 * MiB),
      originalManifest: await smallMember(pythonModelRuntimeFiles.originalManifest, 65536),
      cryptoProducer: await smallMember(pythonModelRuntimeFiles.cryptoProducer, 2 * MiB),
    } : undefined;
    if (ordinaryModelRelease) assert.equal(cohort.source_sha, producer.eventHeadSha, 'Foreign Python Model runtime source');
    await mkdir(output);
    await mkdir(join(output, 'cohort', 'wheels'), {recursive: true});
    const write = (file: string, bytes: Buffer) => writeFile(join(output, file), bytes, {flag: 'wx'});
    for (const {file, body} of wheels) await write(`cohort/wheels/${file}`, body);
    let modelRuntime;
    if (runtimeOriginals) {
      const runtime = cohort.wheels.find(wheel => wheel.distribution === 'actql-local-runtime')!;
      const wheel = await openArtifactZip(join(output, 'cohort', 'wheels', runtime.file), {expectedSha256: runtime.sha256});
      try {
        const embeddedPath = runtimePrefix + 'artifact.json';
        assert(wheel.entries.some(member => member.path === embeddedPath && member.bytes > 0 && member.bytes <= 65536),
          'Missing or oversized Python runtime wheel manifest');
        const files = {...runtimeOriginals, installedManifest: await wheel.read(embeddedPath)};
        modelRuntime = pythonModelRuntimeProvenance(cohort, files);
        for (const {file, bytes, sha256} of [modelRuntime.library, modelRuntime.notice]) {
          const member = runtimePrefix + file;
          assert(wheel.entries.some(entry => entry.path === member && entry.bytes === bytes),
            `Missing or different Python Model runtime wheel member: ${file}`);
          assert.equal(await wheel.digest(member), sha256, `Different Python Model runtime wheel member bytes: ${file}`);
        }
        await mkdir(join(output, 'artifact'));
        await mkdir(join(output, 'model-crypto'));
        for (const key of Object.keys(pythonModelRuntimeFiles) as Array<keyof RuntimeFiles>) {
          await write(pythonModelRuntimeFiles[key], files[key]);
        }
      } finally {await wheel.close();}
    }
    const wheelDirectory = join(output, 'cohort', 'wheels');
    const sdk = cohort.wheels.find(wheel => wheel.distribution === 'actql-sdk')!;
    const shared = sharedFiles ? await verifyPythonSharedWheelOriginal(wheelDirectory, sdk, cohort, sharedFiles, producer,
      expectedVersion!) : undefined;
    const sdkRuntimeBinding = shared?.sdkRuntimeBinding ??
      (ordinaryModelRelease ? await readPythonSdkRuntimeBinding(wheelDirectory, sdk, cohort) : undefined);
    if (sharedFiles) {
      for (const [index, file] of pythonSharedWheelFiles.entries()) await write(file, sharedFiles[index]!);
    }
    const sdkProducerAudits = sdkRuntimeBinding ? Object.fromEntries(await Promise.all(pythonSdkProducerAuditFiles.map(async file => {
      const raw = await smallMember(file, 65536);
      const audit = record(JSON.parse(decoder.decode(raw)));
      assert.deepEqual(audit.sdk_runtime_binding, sdkRuntimeBinding, `Foreign producer SDK runtime binding: ${file}`);
      await write(file, raw);
      return [file, sha256(raw)] as const;
    }))) : undefined;
    await write('cohort/cohort.json', manifest);
    await write('acceptance.json', acceptance);
    await write('pip-report.json', pipReport);
    if (ordered) await write(pythonOrderedAcceptanceFile, ordered);
    if (cancellation) for (const [file, body] of Object.entries(cancellation)) await write(file, body);
    return {sourceSha: cohort.source_sha, platform: cohort.platform, archiveSha256: zip.sha256,
      manifestSha256, producerReportSha256: sha256(pipReport), producerAcceptanceSha256: sha256(acceptance),
      ...(modelRuntime ? {modelRuntime} : {}), ...(sdkRuntimeBinding ? {sdkRuntimeBinding, sdkProducerAudits} : {}),
      ...(shared ? {sharedWheelOriginal: shared.sharedWheelOriginal} : {}),
      ...(ordered ? {producerOrderedAcceptanceSha256: sha256(ordered)} : {}),
      ...(cancellationProof ? {producerCancellation: cancellationProof} : {})};
  } finally {
    await zip.close();
  }
}
