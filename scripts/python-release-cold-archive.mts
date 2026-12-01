import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {constants} from 'node:fs';
import {mkdir, open, realpath, unlink, writeFile} from 'node:fs/promises';
import {basename, dirname, isAbsolute, join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {assessPythonSavedReopenEvidence, pythonReleaseOperations, verifyRetainedPythonSeededCold}
  from './operation-performance-python-seeded-cold.mjs';
import {pythonReleaseLatencyLimits, pythonReleaseLatencyProfile} from './python-release-latency-policy.mjs';
import {releaseParityCompanions, stagePythonReleaseParity} from './python-release-parity-stage.mjs';
import {evidenceHash, sqliteComparisonPolicy} from './operation-performance-sample-summary.mjs';
import {pythonCancellationPhaseFiles, pythonCancellationPhaseLimit, verifyPythonCancellationPhases} from './python-performance-artifact.mjs';
import operationCases from './fixtures/python-ordinary-operation-cases.json' with {type: 'json'};
import sqliteFormat from './local-sqlite-format.json' with {type: 'json'};

const platforms = ['linux-x64', 'darwin-arm64'] as const;
type Platform = typeof platforms[number];
const limit = 4 * 1024 ** 2;
const sha256 = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
const isDigest = (value: unknown): value is string => typeof value === 'string' && /^[a-f0-9]{64}$/u.test(value);
const producerId = (value: unknown) => typeof value === 'string' && /^[1-9][0-9]*$/u.test(value);

function record(value: unknown) {
  assert(value && typeof value === 'object' && !Array.isArray(value), 'Expected an original Python release evidence object');
  return value as Record<string, unknown>;
}

async function readOriginal(root: string, member: string, maximum: number, minimum = 1) {
  const filename = join(root, member);
  assert.equal(await realpath(dirname(filename)), dirname(filename), 'Original release evidence directory escaped its artifact');
  const handle = await open(filename, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
  try {
    const info = await handle.stat();
    assert(info.isFile() && info.size >= minimum && info.size <= maximum, 'Invalid original release file: ' + member);
    const bytes = Buffer.alloc(info.size + 1);
    let total = 0;
    while (total < bytes.length) {
      const {bytesRead} = await handle.read(bytes, total, bytes.length - total, total);
      if (!bytesRead) break;
      total += bytesRead;
    }
    assert.equal(total, info.size, 'Original release file size changed: ' + member);
    const after = await handle.stat();
    assert(after.size === info.size && after.mtimeMs === info.mtimeMs && after.ctimeMs === info.ctimeMs,
      'Original release file changed: ' + member);
    return bytes.subarray(0, total);
  } finally {
    await handle.close();
  }
}

export async function originalJson(root: string, member: string, maximum = limit) {
  const bytes = await readOriginal(root, member, maximum);
  return {sha256: sha256(bytes), value: record(JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(bytes)))};
}

const productWheels = ['actql', 'actql-local-runtime', 'actql-sdk'] as const;
const officialDependency = /^https:\/\/files[.]pythonhosted[.]org\/packages\/[a-f0-9]{2}\/[a-f0-9]{2}\/[a-f0-9]+\/[A-Za-z0-9_.+-]+[.]whl$/u;

function wheelIdentities(manifest: Record<string, unknown>) {
  const declared = manifest.wheels;
  assert(Array.isArray(declared), 'Expected the original ActQL wheel inventory');
  const wheels = declared.map(record);
  assert.deepEqual(wheels.map(wheel => wheel.distribution).sort(), [...productWheels],
    'Expected exactly the original ActQL wheel distributions');
  assert.equal(new Set(wheels.map(wheel => wheel.file)).size, productWheels.length, 'Repeated original wheel filename');
  return wheels.map(wheel => {
    const {distribution, file, bytes, sha256} = wheel;
    assert(typeof distribution === 'string' && typeof file === 'string' && /^[A-Za-z0-9_.+-]+[.]whl$/u.test(file) &&
      typeof bytes === 'number' && Number.isSafeInteger(bytes) && bytes > 0 && isDigest(sha256),
    'Malformed original ActQL wheel member');
    return {distribution, file, bytes, sha256};
  });
}

function retainedPipWheels(report: Record<string, unknown>, platform: Platform,
  wheels: ReturnType<typeof wheelIdentities>, origin: 'producer' | 'consumer') {
  const environment = record(report.environment), linux = platform === 'linux-x64';
  assert(report.version === '1' && Array.isArray(report.install) && report.install.length > wheels.length &&
    environment.sys_platform === (linux ? 'linux' : 'darwin') &&
    environment.platform_machine === (linux ? 'x86_64' : 'arm64') &&
    environment.implementation_name === 'cpython' && environment.python_version === '3.12' &&
    typeof environment.python_full_version === 'string' && /^3[.]12[.][0-9]+$/u.test(environment.python_full_version),
  'Foreign or incomplete original ' + origin + ' pip report');
  const originalWheels = new Map(wheels.map(wheel => [wheel.distribution,wheel]));
  const seen = new Set<string>();
  const resolutions = report.install.map(item => {
    const entry = record(item), metadata = record(entry.metadata);
    const info = record(entry.download_info), hashes = record(record(info.archive_info).hashes);
    const {url} = info, {version} = metadata, {sha256} = hashes;
    assert(typeof metadata.name === 'string' && typeof version === 'string' && version.length > 0 &&
      typeof url === 'string' && isDigest(sha256) && entry.is_yanked === false, 'Invalid original pip wheel resolution');
    const name = metadata.name.toLowerCase().replace(/[-_.]+/gu, '-');
    assert(/^[a-z0-9]+(?:-[a-z0-9]+)*$/u.test(name) && !seen.has(name), 'Duplicate or invalid original pip wheel name');
    seen.add(name);
    const wheel = originalWheels.get(name);
    if (wheel) {
      const parsed = new URL(url);
      assert(url.startsWith('file:///') && !parsed.hostname && !parsed.search && !parsed.hash &&
        basename(fileURLToPath(parsed)) === wheel.file && version === '0.0.3' && sha256 === wheel.sha256,
      'Original ' + origin + ' pip installed a different ActQL wheel: ' + name);
      originalWheels.delete(name);
    } else {
      assert(!name.startsWith('actql') && officialDependency.test(url), 'Expected the original official dependency wheel URL');
    }
    return {name, version, sha256, url: wheel ? wheel.file : url};
  }).sort((left, right) => left.name.localeCompare(right.name));
  assert.equal(originalWheels.size, 0, 'Missing original ActQL pip wheel');
  return {resolutions, pythonVersion: environment.python_full_version};
}

async function verifyInstalledWheelEvidence(root: string, sourceSha: string, platform: Platform,
  archive: Awaited<ReturnType<typeof originalJson>>, manifest: Awaited<ReturnType<typeof originalJson>>,
  consumer: Awaited<ReturnType<typeof originalJson>>) {
  const acceptancePath = 'packages/acceptance.json';
  const producerPath = 'packages/pip-report.json';
  const consumerPath = 'consumer/pip-report.json';
  const [acceptance, producerReport, consumerReport] = await Promise.all([
    originalJson(root, acceptancePath), originalJson(root, producerPath), originalJson(root, consumerPath),
  ]);
  assert.equal(acceptance.sha256, archive.value.producerAcceptanceSha256, 'Foreign original ordinary wheel acceptance bytes');
  assert(acceptance.value.source_sha === sourceSha && acceptance.value.platform === platform &&
    acceptance.value.package_version === '0.0.3' && acceptance.value.cohort_sha256 === manifest.sha256 &&
    acceptance.value.normal_wheel_install === true && acceptance.value.public_local_accepted === true,
  'Original ordinary wheel acceptance did not pass for this cohort');
  assert.equal(producerReport.sha256, archive.value.producerReportSha256, 'Foreign original producer pip report');
  assert.equal(producerReport.sha256, consumer.value.producerReportSha256, 'Ordinary install used a different producer pip report');
  assert.equal(consumerReport.sha256, consumer.value.consumerReportSha256, 'Foreign original consumer pip report');
  const wheels = wheelIdentities(manifest.value);
  const producer = retainedPipWheels(producerReport.value, platform, wheels, 'producer');
  const installed = retainedPipWheels(consumerReport.value, platform, wheels, 'consumer');
  assert.deepEqual(installed.resolutions, producer.resolutions, 'Ordinary install resolved a different wheel dependency closure');
  assert.equal(installed.pythonVersion, record(consumer.value.interpreterIdentity).python,
    'Ordinary install retained a different Python interpreter version');
  return {wheels, installationFiles: {
    [acceptancePath]: acceptance.sha256, [producerPath]: producerReport.sha256, [consumerPath]: consumerReport.sha256,
  }};
}

async function admittedPythonPlatform(root: string, sourceSha: string, platform: Platform, producerSelectionSha256: string) {
  assert(/^[a-f0-9]{40}$/u.test(sourceSha) && platforms.includes(platform) && isDigest(producerSelectionSha256),
    'Expected the exact source, platform and ordinary wheel selection pin');
  const receipt = await originalJson(root, 'python-wheel-producers.json', 65536);
  assert.equal(receipt.sha256, producerSelectionSha256, 'Foreign authenticated Python wheel selection bytes');
  const selection = receipt.value;
  const {runId, attempt, producers} = selection;
  assert(selection.sourceSha === sourceSha && producerId(runId) && producerId(attempt) && Array.isArray(producers),
    'Foreign authenticated Python wheel selection source or run');
  const ordered = producers.map(record);
  assert.deepEqual(ordered.map(row => row.platform), [...platforms], 'Both original wheel producers are required');
  const [linux, darwin] = ordered;
  assert(linux && darwin && linux.artifactId !== darwin.artifactId && linux.producerJobId !== darwin.producerJobId &&
    linux.artifactDigest !== darwin.artifactDigest && typeof linux.sourceTreeSha === 'string' &&
    /^[a-f0-9]{40}$/u.test(linux.sourceTreeSha) && linux.sourceTreeSha === darwin.sourceTreeSha,
  'Foreign or reused original wheel producer');
  const producer = platform === 'linux-x64' ? linux : darwin;
  assert(producerId(producer.artifactId) && producer.sourceSignatureVerified === true && producer.eventHeadSha === sourceSha &&
    producer.runId === runId && String(producer.attempt) === attempt &&
    producer.artifactName === `python-wheel-acceptance-${platform}-${runId}-${attempt}`,
  'Foreign original wheel producer');
  const [archive, consumer, manifest] = await Promise.all([
    originalJson(root, 'archive.json'), originalJson(root, 'consumer.json'), originalJson(root, 'packages/cohort/cohort.json'),
  ]);
  assert(archive.value.sourceSha === sourceSha && archive.value.platform === platform &&
    isDigest(archive.value.archiveSha256) && `sha256:${archive.value.archiveSha256}` === producer.artifactDigest &&
    archive.value.manifestSha256 === manifest.sha256, 'Foreign extracted original wheel archive');
  assert(manifest.value.source_sha === sourceSha && manifest.value.platform === platform &&
    manifest.value.package_version === '0.0.3', 'Foreign original v0.0.3 wheel manifest');
  const {module_sha256: moduleSha256, image_sha256: imageSha256, core_abi: abi} = manifest.value;
  assert(isDigest(moduleSha256) && isDigest(imageSha256) && typeof abi === 'number' && Number.isSafeInteger(abi) && abi > 0,
    'Missing original Python module, image or ABI');
  const {wheels, installationFiles} = await verifyInstalledWheelEvidence(root, sourceSha, platform, archive, manifest, consumer);
  return {archive, consumer, manifest, runtime: {abi, moduleSha256, imageSha256}, wheels, installationFiles,
    wheelArchiveSha256: archive.value.archiveSha256,
    producer: {id:Number(producer.artifactId),run:Number(runId),attempt:Number(attempt),
      archiveSha256:archive.value.archiveSha256,manifestSha256:manifest.sha256}};
}

async function platformColdArchive(root: string, sourceSha: string, platform: Platform, producerSelectionSha256: string) {
  const {archive, consumer, manifest, runtime, wheels, installationFiles, wheelArchiveSha256} =
    await admittedPythonPlatform(root, sourceSha, platform, producerSelectionSha256);
  const [performance, freeze] = await Promise.all([
    originalJson(root, 'assessment.json'), originalJson(root, 'sqlite-profile-freeze.json'),
  ]);
  const assessed = performance.value;
  assert(assessed.purpose === 'python-release-performance' && assessed.latencyProfile === pythonReleaseLatencyProfile &&
    assessed.sourceSha === sourceSha && assessed.platform === platform && assessed.cohortSha256 === archive.value.manifestSha256 &&
    assessed.status === 'passed' && assessed.fullPerformanceAccepted === true && isDigest(assessed.sqliteProfileSha256),
  'Missing the full passed Python release assessment for this wheel');
  assert.deepEqual([assessed.failures, assessed.missing], [[], []], 'Incomplete Python release assessment');
  assert.deepEqual(assessed.runtime, {moduleSha256: runtime.moduleSha256, imageSha256: runtime.imageSha256}, 'Assessment runtime differs from the accepted wheel');
  const reports = record(assessed.measurementReports);
  assert.deepEqual(Object.keys(reports).sort(), [...pythonReleaseOperations].sort(), 'Missing or foreign Python process report pins');
  const measurementReports = Object.fromEntries(pythonReleaseOperations.map(operation => {
    const digest = reports[operation];
    assert(isDigest(digest), 'Missing original Python process report pin: ' + operation);
    return [operation,digest];
  })) as Record<typeof pythonReleaseOperations[number], string>;
  const venv = consumer.value.venv;
  assert(typeof venv === 'string' && isAbsolute(venv) && resolve(venv) === venv &&
    basename(venv) === 'venv' && basename(dirname(venv)) === 'consumer', 'Missing original installed Python environment');
  const sitePackages = consumer.value.sitePackages;
  assert(typeof sitePackages === 'string' && resolve(sitePackages) === sitePackages &&
    sitePackages.startsWith(venv + '/lib/'), 'Missing original installed Status package directory');
  const input = {root, sourceSha, platform, cohortSha256:manifest.sha256,
    executable:join(venv,'bin','python'), interpreterIdentity:record(consumer.value.interpreterIdentity), runtime};
  const [physical, status] = await Promise.all([
    requireMeasurementProfile(input,assessed.sqliteProfileSha256),
    verifyCanonicalStatusControl({...input,venv,sitePackages}),
  ]);
  assert(status.lastWaitEnd <= BigInt(physical.frozenNs), 'Original Status verification escaped the SQLite freeze');
  const originals = await verifyRetainedPythonSeededCold({sourceSha, platform,
    cohortSha256: manifest.sha256, consumerSha256: consumer.sha256, sqliteProfileSha256: assessed.sqliteProfileSha256,
    sqliteProfileFreezeSha256: freeze.sha256, measurementReports,
  }, (member, maximum) => readOriginal(root, member, maximum));
  assert.equal(originals.frozenNs, physical.frozenNs, 'Cold archive SQLite freeze differs from the measured controls');
  const gates = record(assessed.gates);
  for (const {operation, summary} of originals.operations) {
    const gate = record(gates[operation]);
    assert.equal(gate.status, 'passed', 'Process population did not pass the release assessment: ' + operation);
    const reported = record(gate.summary);
    for (const key of ['count', 'medianMs', 'p95Ms', 'maxMs'] as const) {
      assert.equal(reported[key], summary[key], 'Release summary differs from original Python samples: ' + operation + '/' + key);
    }
  }
  return {producerSelectionSha256, wheelArchiveSha256, assessmentSha256: performance.sha256,
    archiveReceiptSha256: archive.sha256, runtime, wheels, ...originals,
    files: {...originals.files, ...physical.files, ...status.files, ...installationFiles}};
}

type ReleaseControlSource = {
  root: string;
  sourceSha: string;
  platform: Platform;
  cohortSha256: string;
  executable: string;
  interpreterIdentity: Record<string, unknown>;
  runtime: {moduleSha256: unknown; imageSha256: unknown};
};

const freshControls = ['warm-select', ...Object.keys(operationCases.queries)];
const controlOrder = [...freshControls, 'warm-status', 'warm-result'];
const clockName = 'python.perf_counter_ns';
const maxControl = 4 * 1024 ** 2;
const physicalRoles = {
  'warm-status': {format: 'physical-owner-status', field: 'matchedStatusControl', kind: 'ordinary-python-needed-sqlite-status-control/2'},
  'warm-result': {format: 'physical-owner-result', field: 'matchedResultControl', kind: 'ordinary-python-sqlite-result-control/1'},
  fresh: {format: 'physical-owner-fresh', field: 'matchedFreshControl', kind: 'ordinary-python-sqlite-fresh-owner-control/22'},
} as const;

function monotonicNs(value: unknown) {
  assert(typeof value === 'number' && Number.isSafeInteger(value) && value > 0, 'Invalid retained platform monotonic clock');
  return value;
}

async function verifyPhysicalProfile(input: ReleaseControlSource, profileSha256: string, startedNs: number) {
  assert(isDigest(profileSha256), 'Expected the successful SQLite assessor output digest');
  const {root, sourceSha, platform, cohortSha256, executable, interpreterIdentity, runtime} = input;
  const {connectionProfile} = sqliteFormat;
  const expectedSettings = {
    journal_mode: connectionProfile.journalMode,
    locking_mode: connectionProfile.lockingMode,
    synchronous: connectionProfile.synchronous,
  };
  const profile = await originalJson(root, 'sqlite-profile.json');
  const identity = {sourceSha, platform, cohortSha256};
  assert.equal(profile.sha256, profileSha256, 'Foreign successful SQLite profile bytes');
  assert(profile.value.purpose === 'python-sqlite-comparison-profile' && profile.value.status === 'passed' &&
    Object.entries(identity).every(([field, value]) => profile.value[field] === value), 'SQLite profile has not passed for this wheel');
  assert.deepEqual([profile.value.missing, profile.value.failures], [[], []], 'SQLite profile retained unmet work');
  const controlFiles = record(profile.value.controlFiles), operations = record(profile.value.operations);
  assert.deepEqual(Object.keys(controlFiles).sort(), [...controlOrder].sort(), 'Required physical SQLite file inventory differs');
  assert.deepEqual(Object.keys(operations).sort(), [...controlOrder].sort(), 'Required physical SQLite operation inventory differs');
  let previousEnd = BigInt(startedNs);
  const files: Record<string, string> = {};
  for (const operation of controlOrder) {
    const role = operation === 'warm-status' || operation === 'warm-result' ? physicalRoles[operation] : physicalRoles.fresh;
    const pin = record(controlFiles[operation]), assessed = record(operations[operation]);
    assert(pin.format === role.format && isDigest(pin.observationSha256) && isDigest(pin.receiptSha256) &&
      assessed.acceptanceEligible === true && assessed.observationSha256 === pin.observationSha256,
    'Unmatched indispensable SQLite work: ' + operation);
    const member = 'sqlite-controls/' + operation + '/physical-owner-replay.json';
    const raw = await originalJson(root, member, maxControl);
    assert.equal(raw.sha256, pin.observationSha256, 'Foreign physical SQLite observation bytes: ' + operation);
    files[member] = raw.sha256;
    if (role !== physicalRoles.fresh) {
      assert(isDigest(pin.policyReceiptSha256), 'Missing assessed Account policy receipt digest: ' + operation);
      const policyMember = 'sqlite-controls/' + operation + '/policy.json';
      const policy = await originalJson(root, policyMember, 64 * 1024);
      assert.equal(policy.sha256, pin.policyReceiptSha256, 'Foreign Account policy receipt bytes: ' + operation);
      files[policyMember] = policy.sha256;
    }
    if (operation === 'warm-status') {
      const archive = await originalJson(root, 'archive.json');
      assert.deepEqual(record(pin.statusCancellation), record(archive.value.producerCancellation),
        'Foreign selected wheel cancellation binding');
      const acceptance = await readOriginal(root, 'packages/acceptance.json', limit);
      assert.equal(sha256(acceptance), archive.value.producerAcceptanceSha256, 'Foreign original cancellation acceptance bytes');
      const phases = Object.fromEntries(await Promise.all(pythonCancellationPhaseFiles.map(async file =>
        [file, await readOriginal(root, 'packages/' + file, pythonCancellationPhaseLimit)] as const)));
      const proof = verifyPythonCancellationPhases(acceptance, phases, {
        sourceSha, platform, manifestSha256: cohortSha256, version: '0.0.3',
      });
      assert.deepEqual(proof, pin.statusCancellation, 'Foreign original cancellation phase digests');
      for (const file of pythonCancellationPhaseFiles) files['packages/' + file] = proof.phases[file]!;
    }
    const selected = record(raw.value[role.field]), wait = record(selected.wait);
    assert(selected.kind === role.kind && typeof selected.receiptText === 'string' &&
      Buffer.byteLength(selected.receiptText) <= maxControl &&
      sha256(Buffer.from(selected.receiptText)) === pin.receiptSha256 && wait.receiptSha256 === pin.receiptSha256,
    'Foreign physical SQLite child result: ' + operation);
    const measured = record(JSON.parse(selected.receiptText));
    const processStart = wait.startedNs, processEnd = wait.endedNs;
    assert(typeof processStart === 'string' && /^[1-9][0-9]{0,19}$/u.test(processStart) &&
      typeof processEnd === 'string' && /^[1-9][0-9]{0,19}$/u.test(processEnd) &&
      wait.code === 0 && Number.isSafeInteger(wait.pid) && Number(wait.pid) > 0 &&
      wait.executable === executable && wait.clock === clockName && measured.pid === wait.pid &&
      measured.clock === clockName && measured.closed !== false && measured.firstClose !== false &&
      (operation === 'warm-status' ? measured.closed === true : measured.firstClose === true), 'Invalid physical SQLite wait or close: ' + operation);
    const start = BigInt(processStart), end = BigInt(processEnd);
    assert(previousEnd <= start && start < end, 'Physical SQLite wait escaped the original collection: ' + operation);
    previousEnd = end;
    const settings = record(measured.settings), environment = record(measured.environment);
    assert(Object.entries(expectedSettings).every(([field, value]) => settings[field] === value),
      'Different physical SQLite journal, lock or durability: ' + operation);
    assert(measured.source === sourceSha && measured.platform === platform && measured.packageVersion === '0.0.3' &&
      measured.cohortSha256 === cohortSha256 && measured.moduleSha256 === runtime.moduleSha256 && measured.imageSha256 === runtime.imageSha256 &&
      measured.purpose === 'release-control' && measured.profiled === false &&
      Array.isArray(measured.samples) && measured.samples.length >= sqliteComparisonPolicy.minimumSamples &&
      environment.python === interpreterIdentity.python && environment.pythonExecutableSha256 === interpreterIdentity.pythonExecutableSha256,
    'Foreign physical SQLite runtime or required sample set: ' + operation);
    if (role === physicalRoles.fresh) assert.equal(measured.operation, operation, 'Foreign fresh SQLite operation');
  }
  return {controlFiles, lastWaitEnd:previousEnd, files};
}

async function requireMeasurementProfile(input: ReleaseControlSource, profileSha256: string) {
  const [freeze, collected, started] = await Promise.all([
    originalJson(input.root,freezeMember), originalJson(input.root,collectionMember), controlCollectionStart(input),
  ]);
  const frozenNs = monotonicNs(freeze.value.frozenNs);
  const completedNs = monotonicNs(collected.value.completedNs);
  assert(started.startedNs <= completedNs && completedNs <= frozenNs, 'SQLite controls escaped the original collection');
  const {controlFiles,lastWaitEnd,files} = await verifyPhysicalProfile(input,profileSha256,started.startedNs);
  assert.deepEqual(freeze.value, {...collectionIdentity(input),purpose:'python-sqlite-profile-freeze',
    profileSha256,collectionSha256:collected.sha256,frozenNs}, 'Foreign successful SQLite freeze');
  assert(BigInt(completedNs) >= lastWaitEnd, 'Physical SQLite wait escaped the original collection');
  assert.deepEqual(collected.value, {...collectionIdentity(input),purpose:'python-sqlite-control-collection',
    startedNs:started.startedNs,completedNs,startSha256:started.sha256,controlFiles}, 'Foreign original SQLite control collection');
  return {frozenNs, files};
}

const collectionStartMember = 'sqlite-controls/collection-start.json';
const collectionMember = 'sqlite-controls/collection.json';
const freezeMember = 'sqlite-profile-freeze.json';

function collectionIdentity(input: ReleaseControlSource) {
  const {sourceSha,platform,cohortSha256,executable} = input;
  return {sourceSha,platform,cohortSha256,interpreter:executable,clock:clockName};
}

async function controlCollectionStart(input: ReleaseControlSource) {
  const original = await originalJson(input.root,collectionStartMember,4096);
  const startedNs = monotonicNs(original.value.startedNs);
  assert.deepEqual(original.value, {...collectionIdentity(input),purpose:'python-sqlite-control-collection-start',startedNs},
    'Foreign original SQLite collection start');
  return {...original,startedNs};
}

function installedClock(executable: string) {
  const child = spawnSync(executable,['-I','-B','-c','import time; print(time.perf_counter_ns())'],{
    encoding:'utf8',timeout:10_000,maxBuffer:4096,
  });
  assert.ifError(child.error);
  assert(child.status === 0 && child.signal === null && /^[1-9][0-9]*\n$/u.test(child.stdout),
    'Original SQLite collection clock failed');
  return monotonicNs(Number(child.stdout));
}

async function admittedControlSource(directory: string, sourceSha: string, platform: Platform, pin: string) {
  const root = await realpath(directory);
  const {manifest, runtime, executable, interpreterIdentity} = await admittedInstalledPython(root,sourceSha,platform,pin);
  return {root,sourceSha,platform,cohortSha256:manifest.sha256,executable,interpreterIdentity,runtime};
}

export async function startPythonSqliteControlCollection(directory: string, sourceSha: string, platform: Platform, pin: string) {
  const input = await admittedControlSource(directory,sourceSha,platform,pin);
  await mkdir(join(input.root,'sqlite-controls'),{mode:0o700});
  const start = {...collectionIdentity(input),purpose:'python-sqlite-control-collection-start',
    startedNs:installedClock(input.executable)};
  const bytes = Buffer.from(JSON.stringify(start) + '\n');
  await writeFile(join(input.root,collectionStartMember),bytes,{flag:'wx'});
  return {start,startSha256:sha256(bytes)};
}

export async function freezePythonSqliteControlCollection(directory: string, sourceSha: string, platform: Platform,
  pin: string, profileSha256: string, startSha256: string) {
  assert(isDigest(startSha256), 'Expected the original SQLite collection start pin');
  const input = await admittedControlSource(directory,sourceSha,platform,pin);
  const started = await controlCollectionStart(input);
  assert.equal(started.sha256,startSha256, 'Foreign original SQLite collection start bytes');
  const {controlFiles,lastWaitEnd} = await verifyPhysicalProfile(input,profileSha256,started.startedNs);
  const completedNs = installedClock(input.executable);
  assert(BigInt(completedNs) >= lastWaitEnd, 'Physical SQLite wait escaped the original collection');
  const collection = {...collectionIdentity(input),purpose:'python-sqlite-control-collection',
    startedNs:started.startedNs,completedNs,startSha256:started.sha256,controlFiles};
  const bytes = JSON.stringify(collection) + '\n';
  await writeFile(join(input.root,collectionMember),bytes,{flag:'wx'});
  const frozenNs = installedClock(input.executable);
  assert(completedNs <= frozenNs, 'SQLite freeze preceded completion of the original controls');
  const frozen = {...collectionIdentity(input),purpose:'python-sqlite-profile-freeze',
    profileSha256,collectionSha256:sha256(Buffer.from(bytes)),frozenNs};
  await writeFile(join(input.root,freezeMember),JSON.stringify(frozen) + '\n',{flag:'wx'});
  return frozen;
}

const ordinaryPythonTimingScript = () => fileURLToPath(new URL('./benchmark-ordinary-processes.py', import.meta.url));

async function admittedInstalledPython(root: string, sourceSha: string, platform: Platform, producerSelectionSha256: string) {
  const expectedPlatform = process.platform === 'darwin' && process.arch === 'arm64' ? 'darwin-arm64'
    : process.platform === 'linux' && process.arch === 'x64' ? 'linux-x64' : undefined;
  assert(platform === expectedPlatform, 'Public timing requires its original platform host');
  const {consumer, manifest, runtime, producer, installationFiles} = await admittedPythonPlatform(root, sourceSha, platform, producerSelectionSha256);
  const venv = join(root, 'consumer', 'venv'), sitePackages = consumer.value.sitePackages;
  assert(consumer.value.venv === venv && typeof sitePackages === 'string' && sitePackages.startsWith(venv + '/lib/') &&
    resolve(sitePackages) === sitePackages && await realpath(sitePackages) === sitePackages, 'Missing original installed Python environment');
  const executable = join(venv, 'bin', 'python');
  const interpreterIdentity = record(consumer.value.interpreterIdentity);
  const originalInterpreter = await realpath(executable);
  const executableBytes = await readOriginal(dirname(originalInterpreter), basename(originalInterpreter), 128 * 1024 ** 2);
  assert.equal(sha256(executableBytes), interpreterIdentity.pythonExecutableSha256, 'Original installed Python interpreter changed');
  return {manifest, runtime, executable, interpreterIdentity, venv, sitePackages, producer,
    producerPipReportSha256:installationFiles['packages/pip-report.json']};
}

export async function preparePythonReleaseParity(directory: string, sourceSha: string, platform: Platform,
  pin: string, env: NodeJS.ProcessEnv) {
  const {rc,node,native} = releaseParityCompanions(env);
  const root = await realpath(directory);
  const {producer,executable,sitePackages,producerPipReportSha256,runtime,interpreterIdentity} =
    await admittedInstalledPython(root,sourceSha,platform,pin);
  const {moduleSha256,imageSha256} = runtime;
  return stagePythonReleaseParity(root,{source:sourceSha,...rc,selectionSha256:pin},node,native,
    producer,{executable,sitePackages,producerPipReportSha256,runtime:{moduleSha256,imageSha256},interpreterIdentity});
}

const preflightOperations = ['warm-select', 'warm-result', 'cold-existing', 'first-init'] as const;
type PreflightOperation = typeof preflightOperations[number];

async function verifyPreflightOperation(root: string, operation: PreflightOperation,
  selected: Awaited<ReturnType<typeof admittedInstalledPython>>) {
  const {value: report, sha256: reportSha256} = await originalJson(root, 'measurements.json', 4 * 1024 ** 2);
  const {manifest, interpreterIdentity, runtime, executable} = selected;
  assert(report.sourceSha === manifest.value.source_sha && report.cohortSha256 === manifest.sha256 &&
    report.executionPath === 'python-sdk' && report.packageFailure === null && report.installedPayloadsUnchanged === true &&
    !report.firstFailure && record(report.cleanup).closed === true,
  'Foreign or incomplete short public Python report: ' + operation);
  const protocol = record(report.protocol), environment = record(report.environment);
  assert(protocol.releasePreflight === true && protocol.adapter === 'python' && protocol.operation === operation &&
    environment.python === interpreterIdentity.python && environment.pythonExecutableSha256 === interpreterIdentity.pythonExecutableSha256,
  'Foreign short Python operation or interpreter');
  assert.deepEqual(report.runtime, {moduleSha256: runtime.moduleSha256, imageSha256: runtime.imageSha256},
    'Short Python operation used a foreign runtime');
  assert(Array.isArray(report.latency) && report.latency.length === 1, 'Missing short Python series');
  const series = record(report.latency[0]);
  assert(series.operation === operation && series.mode === 'diagnostic' && series.profiled === false &&
    series.load === 'isolated' && series.stoppedEarly === false && series.cohortSha256 === manifest.sha256 &&
    Array.isArray(series.samples) && series.samples.length === 3, 'Incomplete short public samples');
  const {maxMs} = pythonReleaseLatencyLimits(operation);
  const expectedSha256 = sha256(Buffer.from(JSON.stringify(operationCases.seed.expected)));
  const functional = record(report.functional).rows;
  assert(Array.isArray(functional) && functional.length === 1, 'Missing short public oracle');
  const oracle = record(functional[0]);
  assert(oracle.operation === operation && oracle.completed === true &&
    oracle.expectedSha256 === expectedSha256 && oracle.actualSha256 === expectedSha256, 'Short public Result differs');
  for (const [index,value] of series.samples.entries()) {
    const row = record(value), wall = monotonicNs(row.wallNs);
    assert(row.iteration === index && row.completed === true && row.verified === true &&
      row.actualSha256 === expectedSha256 && row.cohortSha256 === manifest.sha256, 'Incomplete short public sample');
    assert(wall <= maxMs * 1_000_000, `Short ${operation} exceeds ${maxMs} ms`);
  }
  const warm = operation.startsWith('warm-');
  assert(Array.isArray(report.observations) && report.observations.length === (warm ? 1 : 3),
    'Missing short public process receipts');
  const observationRows = report.observations.map(record);
  if (operation === 'cold-existing') {
    const seed = record(report.seed), original = record(seed.originalRun);
    assert(observationRows.every(row => row.pid !== seed.pid), 'Short Saved reused the seed process');
    for (const row of observationRows) assert.deepEqual(row.originalRun, original, 'Short Saved changed its original Run');
    observationRows.unshift(seed);
  }
  const pids = new Set<number>();
  let previousWaitEnd = 0;
  for (const [index, observation] of observationRows.entries()) {
    const label = operation !== 'cold-existing' ? String(index) : index === 0 ? 'seed' : String(index - 1);
    const command = (await originalJson(root, label + '.command.json')).value;
    const child = (await originalJson(root, label + '-child.json')).value;
    assert.deepEqual(observation.command, command, 'Short public wait changed: ' + label);
    assert.deepEqual(command.args, ['-I','-B',ordinaryPythonTimingScript(),'--sample',join(root,label + '-config.json')],
      'Short public command did not use the original ordinary collector');
    const pid = command.pid;
    assert(typeof pid === 'number' && Number.isSafeInteger(pid) && pid > 0 && !pids.has(pid) &&
      pid === observation.pid && pid === child.pid && command.executable === executable && command.cwd === root &&
      command.code === 0 && record(child.cleanup).closed === true && !child.failure, 'Short public child or first close failed');
    assert.deepEqual(child.originalRun, observation.originalRun, 'Short public child changed its original Run');
    assert.deepEqual(child.publicTiming, observation.publicTiming, 'Short public child clock changed');
    pids.add(pid);
    assert(monotonicNs(command.startedNs) >= previousWaitEnd, 'Short public process waits overlap');
    const start = monotonicNs(command.processStartedNs), end = monotonicNs(command.processEndedNs);
    previousWaitEnd = monotonicNs(command.endedNs);
    const timing = record(child.publicTiming);
    const clocks = [monotonicNs(command.startedNs),start,
      ...['startNs','observedNs','closeStartNs','closeEndNs','endNs'].map(key => monotonicNs(timing[key])),
      end,previousWaitEnd];
    assert(timing.kind === 'process-result-close' &&
      clocks.every((value, position) => position === 0 || value >= clocks[position-1]!), 'Short public clock escaped its process');
    if (warm) {
      assert(Array.isArray(child.samples) && child.samples.length === series.samples.length, 'Missing original short warm samples');
      for (const [sampleIndex,value] of child.samples.entries()) {
        const original = record(value), collected = record(series.samples[sampleIndex]);
        for (const field of ['iteration','pid','wallNs','actualSha256','publicTiming']) {
          assert.deepEqual(original[field], collected[field], 'Short warm sample differs from original child: ' + field);
        }
        assert(collected.pid === pid && collected.hostId === String(pid), 'Short warm sample used a foreign Host');
      }
    } else if (label !== 'seed') {
      const sample = record(series.samples[Number(label)]);
      assert(sample.pid === pid && sample.wallNs === end - start, 'Short cold duration differs from original wait');
    }
  }
  return {operation, reportSha256, samples: series.samples.length, childProcesses: pids.size};
}

export async function collectPythonReleasePreflight(directory: string, sourceSha: string, platform: Platform, pin: string) {
  const root = await realpath(directory);
  const installed = await admittedInstalledPython(root,sourceSha,platform,pin);
  const measurementRoot = join(root,'public-short'), timingScript = ordinaryPythonTimingScript();
  await mkdir(measurementRoot,{mode:0o700});
  const operations = [];
  const active = join(measurementRoot,'active-operation.txt');
  for (const operation of preflightOperations) {
    const output = join(measurementRoot,operation);
    await writeFile(active,operation + '\n',{flag:'wx'});
    const execution = spawnSync(installed.executable, ['-I','-B',timingScript,'--adapter','python',
      '--manifest',join(root,'packages/cohort/cohort.json'),'--consumer',installed.sitePackages,'--venv',installed.venv,
      '--source',sourceSha,'--operation',operation,'--mode','diagnostic','--load','isolated','--release-preflight',
      '--output',output],{stdio:'inherit',cwd:root});
    if (execution.error) throw execution.error;
    assert(execution.status === 0 && execution.signal === null, 'Short Python operation failed: ' + operation);
    operations.push(await verifyPreflightOperation(output,operation,installed));
    await unlink(active);
  }
  return {purpose:'python-release-public-short',sourceSha,platform,cohortSha256:installed.manifest.sha256,operations};
}

type StatusControlSource = ReleaseControlSource & {venv: string; sitePackages: string};
const statusDirectory = 'sqlite-controls/warm-status';
const statusScriptFile = 'python_sqlite_status_originals.py';

function statusArguments(input: StatusControlSource, script: string) {
  const {venv,sitePackages,sourceSha,cohortSha256,interpreterIdentity} = input;
  const originalRoot = dirname(dirname(venv));
  assert(isDigest(interpreterIdentity.pythonExecutableSha256), 'Expected the installed interpreter digest');
  return ['-I','-B',script,'--manifest',join(originalRoot,'packages/cohort/cohort.json'),
    '--consumer',sitePackages,'--venv',venv,'--source',sourceSha,'--cohort-sha256',cohortSha256,
    '--interpreter-sha256',interpreterIdentity.pythonExecutableSha256,'--output',join(originalRoot,statusDirectory)];
}

export async function collectPythonStatusControl(directory: string, sourceSha: string, platform: Platform,
  pin: string, startSha256: string) {
  assert(isDigest(startSha256), 'Expected the original SQLite collection start pin');
  const root = await realpath(directory);
  const installed = await admittedInstalledPython(root,sourceSha,platform,pin);
  const {manifest, runtime, executable, interpreterIdentity, venv, sitePackages} = installed;
  const input = {root,sourceSha,platform,cohortSha256:manifest.sha256,
    executable,interpreterIdentity,runtime,venv,sitePackages};
  const start = await controlCollectionStart(input);
  assert.equal(start.sha256,startSha256, 'Foreign original SQLite collection start bytes');
  const script = fileURLToPath(new URL('./' + statusScriptFile,import.meta.url));
  const execution = spawnSync(executable,statusArguments(input,script),{stdio:'inherit',cwd:root});
  if (execution.error) throw execution.error;
  assert(execution.status === 0 && execution.signal === null, 'Original ordinary Python Status control failed');
  const status = await verifyCanonicalStatusControl(input);
  assert(status.startSha256 === startSha256, 'Original SQLite collection start changed during Status');
  return {operation:'warm-status',startSha256,observationSha256:status.observationSha256,samples:status.samples};
}

async function verifyCanonicalStatusControl(input: StatusControlSource) {
  const {root,sourceSha,platform,cohortSha256,executable,interpreterIdentity,runtime,venv} = input;
  const members = ['canonical-status-control.json','control-child.json','control.command.json','control.stdout','control.stderr'];
  const [start,originals] = await Promise.all([
    controlCollectionStart(input),
    Promise.all(members.map((member,index) => readOriginal(root,statusDirectory + '/' + member,maxControl,index < 3 ? 1 : 0))),
  ]);
  const [envelope,childOriginal,commandOriginal,stdout,stderr] = originals;
  const receipt = record(JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(envelope)));
  const {kind,receiptText} = receipt;
  const wait = record(receipt.wait);
  assert(kind === 'ordinary-python-canonical-status-control/2' && typeof receiptText === 'string' &&
    childOriginal.equals(Buffer.from(receiptText)) && wait.receiptSha256 === sha256(childOriginal) &&
    wait.executable === executable && wait.code === 0 && wait.clock === clockName &&
    typeof wait.startedNs === 'string' && /^[1-9][0-9]{0,19}$/u.test(wait.startedNs) &&
    typeof wait.endedNs === 'string' && /^[1-9][0-9]{0,19}$/u.test(wait.endedNs) &&
    BigInt(wait.startedNs) >= BigInt(start.startedNs) && BigInt(wait.endedNs) > BigInt(wait.startedNs),
  'Original Status control escaped its selected interpreter or collection start');
  const command = record(JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(commandOriginal)));
  const args = command.args;
  const script = Array.isArray(args) ? args[2] : undefined;
  assert(typeof script === 'string' && isAbsolute(script) && resolve(script) === script &&
    basename(script) === statusScriptFile && basename(dirname(script)) === 'scripts' &&
    command.executable === executable && command.pid === wait.pid && command.code === 0 &&
    command.cwd === join(dirname(dirname(venv)),statusDirectory) &&
    monotonicNs(command.processStartedNs) === Number(wait.startedNs) &&
    monotonicNs(command.processEndedNs) === Number(wait.endedNs) &&
    typeof command.stdout === 'string' && stdout.equals(Buffer.from(command.stdout)) &&
    typeof command.stderr === 'string' && stderr.equals(Buffer.from(command.stderr)),
  'Foreign original Status child wait or output');
  assert.deepEqual(args,[...statusArguments(input,script),'--child'],'Foreign original Status child arguments');
  const measured = record(JSON.parse(receiptText));
  const environment = record(measured.environment);
  assert(measured.kind === 'ordinary-python-canonical-status-child/2' && measured.pid === wait.pid &&
    typeof measured.pid === 'number' && Number.isSafeInteger(measured.pid) && measured.pid > 0 &&
    measured.source === sourceSha && measured.platform === platform && measured.packageVersion === '0.0.3' &&
    measured.cohortSha256 === cohortSha256 && measured.moduleSha256 === runtime.moduleSha256 &&
    measured.imageSha256 === runtime.imageSha256 && measured.closed === true && measured.firstClose === true &&
    measured.clock === clockName && measured.purpose === 'release-control-observation' &&
    environment.python === interpreterIdentity.python &&
    environment.pythonExecutableSha256 === interpreterIdentity.pythonExecutableSha256 &&
    measured.profiled === false && measured.acceptanceEligible === false &&
    Array.isArray(measured.samples) && measured.samples.length === sqliteComparisonPolicy.minimumSamples,
  'Foreign original Status control receipt');
  const work = record(measured.readWork);
  const roles = ['begin-read','read-mark','installation','run','locator','submission','task','cancellation','end-read'];
  assert(work.kind === 'ordinary-python-canonical-status-read-set/1' && work.readTransactions === 1 &&
    work.durableWrites === 0 && typeof work.dataVersion === 'number' && Number.isSafeInteger(work.dataVersion) &&
    typeof work.startedNs === 'number' && Number.isSafeInteger(work.startedNs) &&
    typeof work.endedNs === 'number' && Number.isSafeInteger(work.endedNs) &&
    work.startedNs < work.endedNs && BigInt(work.endedNs) <= BigInt(wait.endedNs) &&
    Array.isArray(work.statements) && work.statements.length === roles.length,
  'Invalid original Status verification read');
  let previousEnd = BigInt(wait.startedNs);
  for (const [iteration,value] of measured.samples.entries()) {
    const sample = record(value);
    assert(sample.iteration === iteration &&
      typeof sample.startedNs === 'number' && Number.isSafeInteger(sample.startedNs) &&
      typeof sample.endedNs === 'number' && Number.isSafeInteger(sample.endedNs) &&
      previousEnd <= BigInt(sample.startedNs) && sample.startedNs < sample.endedNs &&
      sample.wallNs === sample.endedNs - sample.startedNs && sample.dataVersion === work.dataVersion &&
      sample.readTransactions === 1 && sample.durableWrites === 0,
    'Invalid original Status timing sample');
    previousEnd = BigInt(sample.endedNs);
  }
  assert(previousEnd <= BigInt(work.startedNs), 'Original Status verification read overlapped timed samples');
  for (const [ordinal,role] of roles.entries()) {
    const statement = record(work.statements[ordinal]);
    assert(statement.role === role && statement.transactionOpen === (ordinal !== 0) &&
      isDigest(statement.templateSha256), 'Invalid original Status statement order or transaction');
  }
  return {startSha256:start.sha256,observationSha256:sha256(envelope),samples:measured.samples.length,lastWaitEnd:BigInt(wait.endedNs),
    files:Object.fromEntries(members.map((member,index) => [statusDirectory + '/' + member,sha256(originals[index])]))};
}

export async function collectPythonRetainedPolicy(directory: string, sourceSha: string, platform: Platform, pin: string,
  operation: 'warm-status' | 'warm-result', startSha256: string) {
  assert(isDigest(startSha256), 'Expected the original SQLite collection start pin');
  const root = await realpath(directory);
  const installed = await admittedInstalledPython(root,sourceSha,platform,pin);
  const {manifest, runtime, executable, interpreterIdentity, sitePackages} = installed;
  const start = await controlCollectionStart({root,sourceSha,platform,cohortSha256:manifest.sha256,
    executable,interpreterIdentity,runtime});
  assert.equal(start.sha256,startSha256,'Foreign original SQLite policy collection start');
  const output = join(root,'sqlite-controls',operation,'policy.json');
  const script = fileURLToPath(new URL('./collect-python-result-policy.py', import.meta.url));
  const execution = spawnSync(executable,['-I','-B',script,'--manifest',join(root,'packages/cohort/cohort.json'),
    '--consumer',sitePackages,'--source',sourceSha,'--cohort-sha256',manifest.sha256,'--operation',operation,'--output',output],
  {stdio:'inherit',cwd:root});
  if (execution.error) throw execution.error;
  assert(execution.status === 0 && execution.signal === null,'Original retained Python policy control failed: ' + operation);
  const original = await readOriginal(dirname(output),'policy.json',64 * 1024);
  const {verifyPythonResultPolicy,verifyPythonStatusPolicy} = await import('./operation-performance-python-result-policy.mjs');
  const verify = operation === 'warm-status' ? verifyPythonStatusPolicy : verifyPythonResultPolicy;
  return {operation,startSha256,...verify(new TextDecoder('utf-8',{fatal:true}).decode(original),sourceSha,platform,manifest.sha256,executable,true)};
}

export async function collectPythonBoundaryDiagnostic(directory: string, sourceSha: string, platform: Platform, pin: string,
  operation: 'cold-existing' | 'warm-select' | 'warm-result') {
  const root = await realpath(directory);
  const {manifest, runtime, executable, venv, sitePackages} = await admittedInstalledPython(root,sourceSha,platform,pin);
  const {pythonBoundaryDiagnostics} = await import('./operation-performance-python-input.mjs');
  const name = operation === 'cold-existing' ? 'reopen' : pythonBoundaryDiagnostics[operation].name;
  const output = 'diagnostic-' + name;
  const execution = spawnSync(executable,['-I','-B',ordinaryPythonTimingScript(),'--adapter','python',
    '--manifest',join(root,'packages/cohort/cohort.json'),'--consumer',sitePackages,'--venv',venv,'--source',sourceSha,
    '--operation',operation,'--mode','diagnostic','--load','isolated',
    operation === 'cold-existing' ? '--observe-reopen' : '--boundary-diagnostic','--output',join(root,output)],
  {stdio:'inherit',cwd:root});
  if (execution.error) throw execution.error;
  assert(execution.status === 0 && execution.signal === null,'Original Python boundary diagnostic failed: ' + operation);
  const receipt = await originalJson(root,output + '/diagnostics.json');
  const section = record(receipt.value.boundaries);
  if (operation === 'cold-existing') {
    const {value: report} = await originalJson(root,output + '/measurements.json',16 * 1024 ** 2);
    assert.equal(report.cohortSha256,manifest.sha256,'Foreign diagnostic wheel cohort');
    assert.deepEqual(section,{sourceSha,cohortSha256:manifest.sha256,environmentSha256:report.environmentSha256,
      historyProtocolSha256:report.historyProtocolSha256,rows:[record(report.reopen).boundary]},
    'Foreign closed Saved diagnostic boundary');
    const original = await assessPythonSavedReopenEvidence(report,manifest.value,
      async member => (await originalJson(root,output + '/' + member)).value,
      {interpreter:executable,consumer:sitePackages});
    assert.equal(original.status,'passed',original.failures.concat(original.missing).join(': '));
    return {operation,observationSha256:receipt.sha256,original};
  }
  const observed = record(section.observed);
  assert(section.sourceSha === sourceSha && section.cohortSha256 === manifest.sha256 && isDigest(section.environmentSha256) &&
    observed.module === runtime.moduleSha256 && observed.image === runtime.imageSha256,
  'Foreign selected wheel boundary diagnostic');
  const {verifyPythonPublicationReplyLoss,verifyPythonSavedContinuation} =
    await import('./operation-performance-python-boundaries.mjs');
  if (operation === 'warm-select') verifyPythonPublicationReplyLoss(section);
  else verifyPythonSavedContinuation(section,operation);
  const prefix = output + '/' + name;
  const [stdout, stderr, wait] = await Promise.all([
    readOriginal(root,prefix + '.stdout',maxControl), readOriginal(root,prefix + '.stderr',maxControl,0),
    readOriginal(root,prefix + '.command.json',16 * 1024 ** 2),
  ]);
  const {verifyPythonBoundaryOriginals} = await import('./operation-performance-python-diagnostic-originals.mjs');
  const stage = {sourceSha,python:{manifestSha256:manifest.sha256,interpreter:executable,runtime}};
  const original = verifyPythonBoundaryOriginals(stage,operation,observed,{stdout,stderr,wait});
  assert.equal(original.status,'passed','Missing original Python boundary process bytes');
  return {operation,observationSha256:receipt.sha256,original};
}

export async function collectPythonTransportDiagnostic(directory: string, sourceSha: string, platform: Platform, pin: string,
  name: 'journal-row-transport' | 'public-saved-stream') {
  const root = await realpath(directory);
  const {manifest, runtime, executable, venv, sitePackages, interpreterIdentity} =
    await admittedInstalledPython(root,sourceSha,platform,pin);
  const output = 'diagnostic-' + name;
  const execution = spawnSync(executable,['-I','-B',ordinaryPythonTimingScript(),'--adapter','python',
    '--manifest',join(root,'packages/cohort/cohort.json'),'--consumer',sitePackages,'--venv',venv,'--source',sourceSha,
    '--operation','warm-result','--mode','diagnostic','--load','isolated','--transport-diagnostic',name,'--output',join(root,output)],
  {stdio:'inherit',cwd:root});
  if (execution.error) throw execution.error;
  assert(execution.status === 0 && execution.signal === null,'Original Python transport diagnostic failed: ' + name);
  const prefix = output + '/' + name;
  const [observation, stdout, stderr, wait] = await Promise.all([
    readOriginal(root,output + '/observation.json',maxControl), readOriginal(root,prefix + '.stdout',maxControl),
    readOriginal(root,prefix + '.stderr',maxControl,0), readOriginal(root,prefix + '.command.json',16 * 1024 ** 2),
  ]);
  const stage = {sourceSha,python:{manifestSha256:manifest.sha256,interpreter:executable,interpreterIdentity,runtime}};
  const host = platform === 'linux-x64' ? ['linux','x86_64'] as const : ['darwin','arm64'] as const;
  const files = {observation,stdout,stderr,wait};
  if (name === 'journal-row-transport') {
    const {assessPythonJournalRowTransport} = await import('./operation-performance-python-diagnostic-originals.mjs');
    const original = assessPythonJournalRowTransport(stage,host,undefined,files);
    assert(original?.status === 'passed','Original installed Journal component evidence did not pass');
    return {name,original};
  }
  const {assessPythonSavedStream} = await import('./operation-performance-python-stream.mjs');
  const attempt = await readOriginal(root,output + '/attempt.json',maxControl);
  const original = assessPythonSavedStream(stage,host,undefined,{...files,attempt});
  assert(original.status === 'passed' && original.transport.status === 'passed',
    [...original.failures,...original.missing,...original.transport.failures,...original.transport.missing].join(': '));
  return {name,original};
}

export async function collectPythonSavedRunHistory(directory: string, sourceSha: string, platform: Platform, pin: string) {
  const root = await realpath(directory);
  const {manifest, runtime, executable, venv, sitePackages, interpreterIdentity} =
    await admittedInstalledPython(root, sourceSha, platform, pin);
  const output = 'diagnostic-saved-run-history';
  const execution = spawnSync(executable, ['-I','-B',ordinaryPythonTimingScript(),'--adapter','python',
    '--manifest',join(root,'packages/cohort/cohort.json'),'--consumer',sitePackages,'--venv',venv,'--source',sourceSha,
    '--operation','warm-result','--mode','diagnostic','--load','isolated','--observe-saved-run-history','--output',join(root,output)],
  {stdio:'inherit',cwd:root});
  if (execution.error) throw execution.error;
  assert(execution.status === 0 && execution.signal === null, 'Original Python Saved Run history failed');
  const prefix = output + '/saved-run-history';
  const [attempt, observation, stdout, stderr, wait] = await Promise.all([
    readOriginal(root, output + '/history-attempt.json', maxControl),
    readOriginal(root, output + '/history-observation.json', maxControl),
    readOriginal(root, prefix + '.stdout', maxControl), readOriginal(root, prefix + '.stderr', maxControl, 0),
    readOriginal(root, prefix + '.command.json', 16 * 1024 ** 2),
  ]);
  const environment = record(record(JSON.parse(attempt.toString('utf8'))).environment);
  assert(environment.platform === process.platform && environment.architecture === (platform === 'linux-x64' ? 'x86_64' : 'arm64') &&
    environment.python === interpreterIdentity.python && environment.pythonExecutableSha256 === interpreterIdentity.pythonExecutableSha256,
  'Foreign Saved Run history interpreter or platform');
  const report = {sourceSha, cohortSha256:manifest.sha256, environment, environmentSha256:evidenceHash(environment)};
  const {admittedPythonSavedRunHistory} = await import('./operation-performance-python-saved-history.mjs');
  const {historySizes} = await import('./operation-performance.mjs');
  const {rows, receipt} = admittedPythonSavedRunHistory({python:{interpreter:executable,runtime}}, report,
    {attempt,observation,stdout,stderr,wait});
  assert.deepEqual(rows.map(row => row.size), historySizes, 'Missing original Saved Run history depths');
  return {rows, receipt};
}

export async function collectPythonReleaseMeasurements(directory: string, sourceSha: string, platform: Platform,
  producerSelectionSha256: string, profileSha256: string) {
  const root = await realpath(directory);

  const {manifest, runtime, executable, interpreterIdentity, venv, sitePackages} =
    await admittedInstalledPython(root,sourceSha,platform,producerSelectionSha256);
  const {frozenNs} = await requireMeasurementProfile({root, sourceSha, platform, executable, interpreterIdentity, runtime,
    cohortSha256: manifest.sha256}, profileSha256);
  const timingScript = ordinaryPythonTimingScript();
  const measurementRoot = join(root, 'measurements');
  await mkdir(measurementRoot, {mode: 0o700});
  let firstFailed: string | undefined;
  const active = join(root, 'active-operation.txt');
  for (const operation of pythonReleaseOperations) {
    await writeFile(active, operation + '\n', {flag: 'wx'});
    const execution = spawnSync(executable, ['-I', '-B', timingScript, '--adapter', 'python',
      '--manifest', join(root, 'packages/cohort/cohort.json'), '--consumer', sitePackages, '--venv', venv,
      '--source', sourceSha, '--operation', operation, '--mode', 'final', '--load', 'isolated',
      '--output', join(measurementRoot, operation), '--after-sqlite-freeze-ns', String(frozenNs)],
    {stdio: 'inherit', cwd: root});
    if (execution.error) throw execution.error;
    assert(execution.signal === null, 'Public collector terminated during ' + operation);
    if (execution.status !== 0 && firstFailed === undefined) {
      firstFailed = operation;
      await writeFile(join(root, 'first-failed-operation.txt'), operation + '\n', {flag: 'wx'});
    }
    await unlink(active);
  }
  return {operations: pythonReleaseOperations, firstFailed};
}

const manifest = 'cold-originals.json';

export async function sealPythonColdArchive(directory: string, sourceSha: string, platform: Platform, producerSelectionSha256: string) {
  const root = await realpath(directory);
  const original = await platformColdArchive(root, sourceSha, platform, producerSelectionSha256);
  await writeFile(join(root, manifest), JSON.stringify(original, null, 2) + '\n', {flag: 'wx'});
  return original;
}

export async function verifyPythonColdArchives(directory: string, sourceSha: string, producerSelectionSha256: string) {
  const root = await realpath(directory);
  const originals = [];
  for (const platform of platforms) {
    const selected = join(root, platform);
    assert.equal(await realpath(selected), selected, 'Foreign retained platform directory');
    const original = await platformColdArchive(selected, sourceSha, platform, producerSelectionSha256);
    const receipt = await originalJson(selected, manifest);
    assert.deepEqual(receipt.value, original, 'Retained cold original membership or bytes changed: ' + platform);
    originals.push({platform, coldOriginalsSha256: receipt.sha256, cohortSha256: original.cohortSha256,
      assessmentSha256: original.assessmentSha256, runtime: original.runtime, wheels: original.wheels});
  }
  const [linux, darwin] = originals;
  assert(linux && darwin && linux.runtime.abi === darwin.runtime.abi && linux.runtime.moduleSha256 === darwin.runtime.moduleSha256,
    'Retained platform evidence does not share the approved Wasm and ABI');
  for (const distribution of ['actql', 'actql-sdk']) {
    assert.deepEqual(linux.wheels.find(wheel => wheel.distribution === distribution),
      darwin.wheels.find(wheel => wheel.distribution === distribution), 'Retained platform evidence uses a different shared ' + distribution + ' wheel');
  }
  const linuxRuntime = linux.wheels.find(wheel => wheel.distribution === 'actql-local-runtime');
  const darwinRuntime = darwin.wheels.find(wheel => wheel.distribution === 'actql-local-runtime');
  assert(linuxRuntime && darwinRuntime && linuxRuntime.file !== darwinRuntime.file && linuxRuntime.sha256 !== darwinRuntime.sha256,
    'Retained platform evidence reused the platform-specific runtime wheel');
  return {purpose: 'python-seeded-cold-platform-readback', sourceSha, producerSelectionSha256, platforms: originals};
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  try {
    const args = process.argv.slice(2);
    const [command, directory, source, pin, platform, profile, startSha256] = args;
    assert(directory && source && pin, 'Expected the original directory, source and wheel selection pin');
    if ((command === 'start-controls' && args.length === 5 || command === 'freeze-controls' && args.length === 7 && profile && startSha256) &&
        (platform === 'linux-x64' || platform === 'darwin-arm64')) {
      const output = command === 'start-controls'
        ? await startPythonSqliteControlCollection(directory,source,platform,pin)
        : await freezePythonSqliteControlCollection(directory,source,platform,pin,profile!,startSha256!);
      process.stdout.write(JSON.stringify(output) + '\n');
    } else if (command === 'stage-parity' && args.length === 5 &&
        (platform === 'linux-x64' || platform === 'darwin-arm64')) {
      const output = await preparePythonReleaseParity(directory,source,platform,pin,process.env);
      process.stdout.write(JSON.stringify(output) + '\n');
    } else if (command === 'status-control' && args.length === 6 && profile &&
        (platform === 'linux-x64' || platform === 'darwin-arm64')) {
      const output = await collectPythonStatusControl(directory,source,platform,pin,profile);
      process.stdout.write(JSON.stringify(output) + '\n');
    } else if (command === 'retained-policy' && args.length === 7 && startSha256 &&
        (profile === 'warm-status' || profile === 'warm-result') &&
        (platform === 'linux-x64' || platform === 'darwin-arm64')) {
      const output = await collectPythonRetainedPolicy(directory,source,platform,pin,profile,startSha256);
      process.stdout.write(JSON.stringify(output) + '\n');
    } else if (command === 'boundary' && args.length === 6 &&
        (profile === 'cold-existing' || profile === 'warm-select' || profile === 'warm-result') &&
        (platform === 'linux-x64' || platform === 'darwin-arm64')) {
      const output = await collectPythonBoundaryDiagnostic(directory,source,platform,pin,profile);
      process.stdout.write(JSON.stringify(output) + '\n');
    } else if (command === 'transport' && args.length === 6 &&
        (profile === 'journal-row-transport' || profile === 'public-saved-stream') &&
        (platform === 'linux-x64' || platform === 'darwin-arm64')) {
      const output = await collectPythonTransportDiagnostic(directory,source,platform,pin,profile);
      process.stdout.write(JSON.stringify(output) + '\n');
    } else if (command === 'saved-run-history' && args.length === 5 &&
        (platform === 'linux-x64' || platform === 'darwin-arm64')) {
      const output = await collectPythonSavedRunHistory(directory,source,platform,pin);
      process.stdout.write(JSON.stringify(output) + '\n');
    } else if (command === 'collect' && args.length === 6 && profile &&
        (platform === 'linux-x64' || platform === 'darwin-arm64')) {
      const output = await collectPythonReleaseMeasurements(directory, source, platform, pin, profile);
      process.stdout.write(JSON.stringify(output) + '\n');
      if (output.firstFailed !== undefined) process.exitCode = 1;
    } else {
      const output = command === 'preflight' && args.length === 5 && (platform === 'linux-x64' || platform === 'darwin-arm64')
        ? await collectPythonReleasePreflight(directory,source,platform,pin)
        : command === 'seal' && args.length === 5 && (platform === 'linux-x64' || platform === 'darwin-arm64')
          ? await sealPythonColdArchive(directory, source, platform, pin)
        : command === 'verify-pair' && args.length === 4
          ? await verifyPythonColdArchives(directory, source, pin)
          : assert.fail('Expected preflight, stage-parity, start-controls, status-control, retained-policy, boundary, transport, saved-run-history, freeze-controls, collect, seal or verify-pair with the original root, source and wheel selection pin');
      process.stdout.write(JSON.stringify(output) + '\n');
    }
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  }
}
