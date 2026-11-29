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
type PythonStage = Stage & Readonly<{interpreter: string; consumer: string; pipReport: string}>;
type NodeStage = Stage & Readonly<{kind?: 'release' | 'development'; observationCatalog?: NodeObservationSelection}>;
export type StagedPackages = Readonly<{sourceSha: string; sourceCheckout?: string; custody: string; node: NodeStage; native: Stage; python: PythonStage}>;

type ArtifactOrigin = Readonly<{id: number; archiveSha256: string; manifestSha256: string}>;
type RetainedCustody = Readonly<{
  source: string; run: number; attempt: number;
  artifacts: Readonly<Record<'node' | 'native' | 'python', ArtifactOrigin>>;
}>;
const isDigest = (value: string) => /^[a-f0-9]{64}$/u.test(value);
const sha = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
const jsonLimit = 8 * 1024 ** 2;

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
  const retained = JSON.parse(record.toString('utf8')) as RetainedCustody;
  assert.equal(retained.source, stage.sourceSha, 'Artifact custody belongs to another checkout');
  for (const id of [retained.run, retained.attempt]) {
    assert(Number.isSafeInteger(id) && id > 0, 'Missing original workflow run or attempt');
  }
  assert(stage.node.kind === undefined || stage.node.kind === 'release' || stage.node.kind === 'development',
    'Unsupported Node package cohort');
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
      origins.push({family, artifactId: original.id, archiveSha256: zip.sha256, manifestSha256: original.manifestSha256,
        archiveMember: member.path});
    } finally { await zip.close(); }
  }
  assert(originalPythonReport, 'Missing original Python pip report');
  return {source: retained.source, run: retained.run, attempt: retained.attempt, custodySha256, artifacts: origins,
    originalPythonReport};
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
