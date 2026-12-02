import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {userInfo} from 'node:os';
import {isAbsolute, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {openArtifactZip} from './ci-artifact-reader.mjs';
import type {NodeObservationSelection} from './ordinary-parity-workload-process.mjs';

type Stage = Readonly<{directory: string; manifestSha256: string; archive: string}>;
type PythonStage = Stage & Readonly<{
  interpreter: string; consumer: string; pipReport: string; producerSelection?: string;
  packageVersion?: '0.0.3'; runtime?: Readonly<{moduleSha256: string; imageSha256: string}>;
  interpreterIdentity?: Readonly<Record<string, unknown>>;
}>;
type NodeStage = Stage & Readonly<{kind?: 'release' | 'development'; observationCatalog?: NodeObservationSelection}>;
export type StagedPackages = Readonly<{sourceSha: string; sourceCheckout?: string; custody: string; node: NodeStage; native: Stage; python: PythonStage}>;

type ArtifactOrigin = Readonly<{id: number; archiveSha256: string; manifestSha256: string}>;
type Family = 'node' | 'native' | 'python';
type RunAttempt = Readonly<{run: number; attempt: number}>;
type RetainedCustody = RunAttempt & Readonly<{
  source: string; kind?: never; artifacts: Readonly<Record<Family, ArtifactOrigin>>;
}>;
type ReleaseCustody = RunAttempt & Readonly<{
  kind: 'release-ordinary-parity-custody/1'; source: string; packageVersion: '0.0.3';
  pythonSelectionSha256: string; artifacts: Readonly<Record<Family, ArtifactOrigin & RunAttempt>>;
}>;
const isDigest = (value: string) => /^[a-f0-9]{64}$/u.test(value);
const sha = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
const jsonLimit = 8 * 1024 ** 2;

const originalId = (value: unknown): value is number => typeof value === 'number' && Number.isSafeInteger(value) && value > 0;

async function readReleasePythonOrigin(stage: StagedPackages, retained: ReleaseCustody) {
  const original = retained.artifacts.python;
  const selectedPlatform = process.platform === 'linux' && process.arch === 'x64' ? 'linux-x64'
    : process.platform === 'darwin' && process.arch === 'arm64' ? 'darwin-arm64' : undefined;
  assert(selectedPlatform, 'No ordinary Python release platform on this host');
  assert(stage.python.producerSelection && isAbsolute(stage.python.producerSelection) &&
    isDigest(retained.pythonSelectionSha256), 'Missing authenticated ordinary Python producer selection');
  const bytes = await readFile(stage.python.producerSelection);
  assert(bytes.length > 0 && bytes.length <= 65536 && sha(bytes) === retained.pythonSelectionSha256,
    'Authenticated ordinary Python producer selection changed');
  const selection = JSON.parse(bytes.toString('utf8')) as {
    sourceSha: string; runId: string; attempt: string; producers: readonly {
      platform: string; adapter: string; artifactId: string; artifactDigest: string; artifactName: string;
      runId: string; attempt: number; sourceSignatureVerified: boolean; eventHeadSha: string;
      sourceTreeSha: string; producerJobId: number;
    }[];
  };
  assert(selection.sourceSha === retained.source && selection.runId === String(original.run) &&
    selection.attempt === String(original.attempt) && Array.isArray(selection.producers),
  'Foreign ordinary Python selection source, run or attempt');
  assert.deepEqual(selection.producers.map(producer => producer.platform), ['linux-x64', 'darwin-arm64'],
    'Expected both approved ordinary Python platform producers');
  const trees = new Set<string>(), artifacts = new Set<string>();
  const archives = new Set<string>(), jobs = new Set<number>();
  for (const producer of selection.producers) {
    assert(producer.adapter === 'python' && producer.runId === selection.runId &&
      String(producer.attempt) === selection.attempt && producer.eventHeadSha === retained.source &&
      producer.sourceSignatureVerified === true && typeof producer.sourceTreeSha === 'string' &&
      /^[a-f0-9]{40}$/u.test(producer.sourceTreeSha) && typeof producer.artifactId === 'string' &&
      /^[1-9][0-9]*$/u.test(producer.artifactId) && typeof producer.artifactDigest === 'string' &&
      /^sha256:[a-f0-9]{64}$/u.test(producer.artifactDigest) &&
      originalId(producer.producerJobId) &&
      producer.artifactName === `python-wheel-acceptance-${producer.platform}-${original.run}-${original.attempt}`,
    'Foreign signed ordinary Python platform artifact');
    trees.add(producer.sourceTreeSha);
    artifacts.add(producer.artifactId);
    archives.add(producer.artifactDigest);
    jobs.add(producer.producerJobId);
  }
  assert(trees.size === 1 && artifacts.size === 2 && archives.size === 2 && jobs.size === 2,
    'Foreign or repeated ordinary Python producer');
  const producer = selection.producers.find(candidate => candidate.platform === selectedPlatform);
  assert(producer?.artifactId === String(original.id) && producer.artifactDigest === 'sha256:' + original.archiveSha256,
    'Foreign selected ordinary Python platform archive');
  return selectedPlatform;
}

export async function originalOrdinaryManifest(value: Stage, name: string) {
  assert(isAbsolute(value.directory) && isDigest(value.manifestSha256), 'Missing staged manifest identity');
  const path = join(value.directory, name);
  const bytes = await readFile(path);
  assert(bytes.length <= jsonLimit, 'Staged manifest exceeds input bound');
  assert.equal(sha(bytes), value.manifestSha256, 'Authenticated manifest changed');
  return {path, bytes};
}

export async function verifyOrdinaryParityStage(stage: StagedPackages, custodySha256: string) {
  assert(isAbsolute(stage.custody) && isDigest(custodySha256), 'Expected independently retained artifact custody');
  assert.match(stage.sourceSha, /^[a-f0-9]{40}$/u);
  const record = await readFile(stage.custody);
  assert(record.length <= jsonLimit, 'Artifact custody exceeds input bound');
  assert.equal(sha(record), custodySha256, 'Retained artifact custody changed');
  const retained = JSON.parse(record.toString('utf8')) as RetainedCustody | ReleaseCustody;
  assert.equal(retained.source, stage.sourceSha, 'Artifact custody belongs to another checkout');
  assert(originalId(retained.run) && originalId(retained.attempt), 'Missing original workflow run or attempt');
  assert(stage.node.kind === undefined || stage.node.kind === 'release' || stage.node.kind === 'development',
    'Unsupported Node package cohort');
  assert(retained.kind === undefined || retained.kind === 'release-ordinary-parity-custody/1', 'Unsupported artifact custody kind');
  const release = retained.kind === 'release-ordinary-parity-custody/1' ? retained : undefined;
  let releasePlatform: string | undefined;
  if (release) {
    assert(release.packageVersion === '0.0.3' && stage.node.kind === 'release',
      'Release parity requires the v0.0.3 release packages');
    for (const family of ['node', 'native'] as const) {
      const origin = release.artifacts[family];
      assert(origin?.run === release.run && origin.attempt === release.attempt,
        'Foreign companion release workflow attempt: ' + family);
    }
    const python = release.artifacts.python;
    assert(python && originalId(python.run) && originalId(python.attempt) && python.run !== release.run,
      'Expected the separately admitted ordinary Python producer workflow attempt');
    releasePlatform = await readReleasePythonOrigin(stage, release);
  } else assert.equal(stage.python.producerSelection, undefined, 'Ordinary Python producer selection requires release custody');

  const nodeDevelopment = stage.node.kind === 'development';
  const spec = {
    node: nodeDevelopment
      ? {name: 'packed-client-packages.json', paths: ['packed-client-packages.json'], source: 'revision'}
      : {name: 'release.json', paths: ['release.json', 'node-release-rc/release.json'], source: 'sourceSha'},
    native: {name: 'release.json', paths: ['release/release.json', 'release.json'], source: 'sourceSha'},
    python: {name: 'cohort.json', paths: ['cohort/cohort.json', 'cohort.json'], source: 'source_sha'},
  } as const;
  const ids = new Set<number>();
  const origins = [];
  let originalPythonReport: Buffer | undefined;
  for (const family of ['node', 'native', 'python'] as const) {
    const value = stage[family];
    const original = retained.artifacts[family];
    assert(original && isAbsolute(value.archive) && isDigest(original.archiveSha256),
      `Missing retained archive for ${family}`);
    assert(Number.isSafeInteger(original.id) && original.id > 0 && !ids.has(original.id),
      'Duplicate or invalid original artifact ID');
    ids.add(original.id);
    assert.equal(value.manifestSha256, original.manifestSha256, `Staged ${family} manifest differs from custody`);
    const layout = spec[family];
    const {bytes} = await originalOrdinaryManifest(value, layout.name);
    const manifest = JSON.parse(bytes.toString('utf8')) as Record<string, unknown>;
    assert.equal(manifest[layout.source], stage.sourceSha, `Original ${family} manifest belongs to another checkout`);
    if (release) {
      const cohort = manifest.cohort as {packageVersion?: unknown} | undefined;
      assert.equal(family === 'python' ? manifest.package_version : cohort?.packageVersion,
        release.packageVersion, 'Foreign release manifest version: ' + family);
      if (family === 'python') assert.equal(manifest.platform, releasePlatform, 'Foreign ordinary Python release platform');
    }
    const zip = await openArtifactZip(value.archive, {expectedSha256: original.archiveSha256});
    try {
      const members = zip.entries.filter(({path}) => (layout.paths as readonly string[]).includes(path));
      const member = members[0];
      assert(members.length === 1 && member && member.bytes === bytes.length, `Missing unique original ${family} manifest`);
      assert.equal(await zip.digest(member.path), original.manifestSha256, `Original ${family} manifest bytes differ`);
      if (family === 'python') {
        const report = zip.entries.find(entry => entry.path === 'pip-report.json');
        assert(report && report.bytes <= jsonLimit, 'Missing bounded original Python pip report');
        originalPythonReport = await zip.read(report.path);
      }
      const location = release?.artifacts[family];
      origins.push({family, artifactId: original.id, archiveSha256: zip.sha256, manifestSha256: original.manifestSha256,
        archiveMember: member.path, ...(location ? {run: location.run, attempt: location.attempt} : {})});
    } finally { await zip.close(); }
  }
  assert(originalPythonReport, 'Missing original Python pip report');
  return {source: retained.source, run: retained.run, attempt: retained.attempt, custodySha256, artifacts: origins,
    ...(release ? {kind: release.kind, packageVersion: release.packageVersion,
      pythonSelectionSha256: release.pythonSelectionSha256} : {}), originalPythonReport};
}

// The same admission is used before and after ordinary workloads.
export function verifyOrdinaryInstalledEnvironment(python: PythonStage, originalPythonReport: Buffer) {
  assert(isAbsolute(python.interpreter) && isAbsolute(python.consumer) && isAbsolute(python.pipReport));
  const account = userInfo();
  assert.equal(account.uid, process.getuid?.(), 'The installed Node worker must resolve its actual user');
  assert(account.username.length > 0, 'The installed Node worker has no account name');
  const verifier = fileURLToPath(new URL('./benchmark-ordinary-processes.py', import.meta.url));
  const checked = execFileSync(python.interpreter, ['-I', '-B', '-c',
    'import json, pathlib, runpy, sys\n'
    + 'runner, installed_report, consumer = sys.argv[1:]\n'
    + 'verify = runpy.run_path(runner)["verify_python_dependency_cohort"]\n'
    + 'print(json.dumps(verify(sys.stdin.buffer.read(8 * 1024 ** 2 + 1), '
    + 'pathlib.Path(installed_report), pathlib.Path(consumer))))',
    verifier, python.pipReport, python.consumer], {encoding: 'utf8', input: originalPythonReport});
  const pythonDependencies = JSON.parse(checked) as {dependencyPackages: number;
    originalPipReportSha256: string; installedPipReportSha256: string};
  assert.equal(pythonDependencies.originalPipReportSha256, sha(originalPythonReport), 'Python original pip report changed');
  return {nodeUid: account.uid, pythonDependencies};
}
