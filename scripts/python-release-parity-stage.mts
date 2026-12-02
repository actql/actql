import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {openArtifactZip} from './ci-artifact-reader.mjs';
import {verifyOrdinaryParityStage, type StagedPackages} from './ordinary-parity-stage.mjs';

const digest = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
const isDigest = (value: unknown): value is string => typeof value === 'string' && /^[a-f0-9]{64}$/u.test(value);
const companions = {
  node: {
    manifests: ['release.json', 'node-release-rc/release.json'],
    packages: ['@actql/client-wire', '@actql/local-node', '@actql/node', '@actql/sdk'],
  },
  native: {
    manifests: ['release.json', 'release/release.json'],
    packages: ['@actql/cli-darwin-arm64', '@actql/cli-linux-x64-gnu', 'actql'],
  },
} as const;

type Companion = keyof typeof companions;
type Artifact = Readonly<{id: number; archiveSha256: string; manifestSha256: string}>;
type Producer = Artifact & Readonly<{run: number; attempt: number}>;
type Identity = Readonly<{source: string; run: number; attempt: number; selectionSha256: string}>;

async function stageCompanion(root: string, source: string, family: Companion, original: Artifact) {
  const archive = join(root, family + '-release.zip');
  const layout = companions[family];
  const directory = join(root, 'parity-stage', family);
  const zip = await openArtifactZip(archive, {expectedSha256: original.archiveSha256});
  try {
    const members = zip.entries.filter(member => (layout.manifests as readonly string[]).includes(member.path));
    const [member] = members;
    assert(member && members.length === 1 && member.bytes <= 4 * 1024 ** 2, 'Missing unique original ' + family + ' release manifest');
    const bytes = await zip.read(member.path);
    assert.equal(digest(bytes), original.manifestSha256, 'Foreign original ' + family + ' release manifest');
    const manifest = JSON.parse(new TextDecoder('utf8', {fatal: true}).decode(bytes)) as {
      sourceSha: string; cohort?: {packageVersion?: string};
      packages?: readonly {name: string; version: string; file: string; sha256: string; bytes: number}[];
    };
    assert(manifest.sourceSha === source && manifest.cohort?.packageVersion === '0.0.3' &&
      Array.isArray(manifest.packages), 'Foreign source or version for ' + family + ' release manifest');
    assert.deepEqual(manifest.packages.map(item => item.name).sort(), [...layout.packages], 'Foreign ' + family + ' release package inventory');
    assert.equal(new Set(manifest.packages.map(item => item.file)).size, layout.packages.length, 'Repeated ' + family + ' release file');
    const prefix = member.path.slice(0, -'release.json'.length);
    await mkdir(directory, {mode: 0o700});
    await writeFile(join(directory, 'release.json'), bytes, {flag:'wx',mode:0o600});
    for (const item of manifest.packages) {
      assert(item.version === '0.0.3' && typeof item.file === 'string' && /^[A-Za-z0-9_.-]+[.]tgz$/u.test(item.file) &&
        Number.isSafeInteger(item.bytes) && item.bytes > 0 && isDigest(item.sha256), 'Invalid ' + family + ' release member');
      const path = prefix + item.file;
      const selected = zip.entries.find(entry => entry.path === path);
      assert(selected?.bytes === item.bytes, 'Missing original ' + family + ' release member: ' + item.file);
      const payload = await zip.read(path);
      assert.equal(digest(payload), item.sha256, 'Foreign original ' + family + ' release member: ' + item.file);
      await writeFile(join(directory, item.file), payload, {flag:'wx',mode:0o600});
    }
    return {archive, directory, manifestSha256: original.manifestSha256};
  } finally {
    await zip.close();
  }
}

function workflowId(value: string | undefined, label: string) {
  const number = Number(value);
  assert(value && /^[1-9][0-9]*$/u.test(value) && Number.isSafeInteger(number), 'Missing exact ' + label);
  return number;
}

export function releaseParityCompanions(env: NodeJS.ProcessEnv) {
  const rc = {run:workflowId(env.GITHUB_RUN_ID,'RC run'),attempt:workflowId(env.GITHUB_RUN_ATTEMPT,'RC attempt')};
  const artifact = (family: string, id: string | undefined, artifactDigest: string | undefined, manifest: string | undefined) => {
    assert(artifactDigest, 'Missing exact ' + family + ' ZIP digest');
    const archiveSha256 = artifactDigest.replace(/^sha256:/u, '');
    assert(isDigest(archiveSha256) && isDigest(manifest), 'Missing exact ' + family + ' ZIP or manifest digest');
    return {id:workflowId(id,family + ' RC artifact'),archiveSha256,manifestSha256:manifest};
  };
  return {rc, node:artifact('Node',env.NODE_ARTIFACT_ID,env.NODE_ARTIFACT_DIGEST,env.NODE_MANIFEST_SHA256),
    native:artifact('Native',env.NATIVE_ARTIFACT_ID,env.NATIVE_ARTIFACT_DIGEST,env.NATIVE_MANIFEST_SHA256)};
}

export async function stagePythonReleaseParity(root: string, identity: Identity, node: Artifact, native: Artifact,
  python: Producer, installed: {executable: string; sitePackages: string; producerPipReportSha256: string;
    runtime: {moduleSha256: string; imageSha256: string}; interpreterIdentity: Record<string, unknown>}) {
  for (const id of [node.id,native.id,python.id,identity.run,identity.attempt,python.run,python.attempt]) {
    assert(Number.isSafeInteger(id) && id > 0, 'Invalid original parity workflow or artifact identity');
  }
  assert(python.run !== identity.run && new Set([node.id,native.id,python.id]).size === 3,
    'Expected distinct artifacts and the separate ordinary Python workflow');
  const stageDirectory = join(root, 'parity-stage');
  await mkdir(stageDirectory, {mode:0o700});
  const stagedNode = await stageCompanion(root,identity.source,'node',node);
  const stagedNative = await stageCompanion(root,identity.source,'native',native);
  const {source,run,attempt,selectionSha256} = identity;
  const custody = {kind:'release-ordinary-parity-custody/1',source,run,attempt,packageVersion:'0.0.3',
    pythonSelectionSha256:selectionSha256,
    artifacts:{node:{...node,run,attempt},native:{...native,run,attempt},python}};
  const bytes = Buffer.from(JSON.stringify(custody) + '\n');
  const stage: StagedPackages = {
    sourceSha:source,custody:join(stageDirectory,'custody.json'),
    node:{...stagedNode,kind:'release'},native:stagedNative,
    python:{directory:join(root,'packages/cohort'),archive:join(root,'wheels.zip'),manifestSha256:python.manifestSha256,
      interpreter:installed.executable,consumer:installed.sitePackages,pipReport:join(root,'consumer/pip-report.json'),
      producerSelection:join(root,'python-wheel-producers.json'),packageVersion:'0.0.3',
      runtime:installed.runtime,interpreterIdentity:installed.interpreterIdentity},
  };
  await writeFile(stage.custody,bytes,{flag:'wx',mode:0o600});
  const custodySha256 = digest(bytes);
  const {originalPythonReport, ...origin} = await verifyOrdinaryParityStage(stage,custodySha256);
  const producerPipReportSha256 = digest(originalPythonReport);
  assert.equal(producerPipReportSha256, installed.producerPipReportSha256,
    'Installed Python producer report differs from the original selected ZIP member');
  const stagePath = join(stageDirectory,'staging.json');
  await writeFile(stagePath, JSON.stringify(stage) + '\n', {flag:'wx',mode:0o600});
  return {stagePath,custodySha256,origin,producerPipReportSha256};
}
