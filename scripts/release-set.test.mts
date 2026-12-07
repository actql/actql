import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdtemp, mkdir, readFile, writeFile, rm, cp, rename, symlink} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {before, after, type TestContext} from 'node:test';
import {writeInertSdkCandidate} from './fixtures/release-python-wheels.mjs';
import {admitCohort, stagePackage} from './package-release.mjs';
import {freezeReleaseSet, verifyReleaseSet, resumeReleaseSet, releaseSetSummary} from './release-set.mjs';
import {runRelease} from './release.mjs';
import type {ReleasePolicy, ReleaseRequest} from './release-policy.mjs';
import type {FixedReleaseManifest} from './release-set-verification.mjs';

type FreezeOptions = Parameters<typeof freezeReleaseSet>[0];
type CohortDescriptor = FreezeOptions['cohorts'][number];
type Artifact = FixedReleaseManifest['artifacts'][number];

const policy: ReleasePolicy = JSON.parse(await readFile(new URL('../release/policy.json', import.meta.url), 'utf8'));
const source = 'a'.repeat(40), version = '0.0.7'; // Synthetic, not a selected product release.
const sha = (bytes: string | Uint8Array) => createHash('sha256').update(bytes).digest('hex');
let scratch: string, nodeDirectory: string, sdk: Awaited<ReturnType<typeof writeInertSdkCandidate>>;
const request = (python = false): ReleaseRequest => ({schemaVersion: 'actql-release-request/0.1',
  releaseId: 'synthetic-fixed-bytes', version: python ? '0.0.7-rc.1' : version,
  source: {repository: 'https://github.com/actql/actql', commit: source, branch: 'main'},
  targets: [python ? {id: 'python', ecosystem: 'pypi', packages: ['actql-sdk'],
    platforms: ['linux-x64', 'darwin-arm64'], profiles: ['remote'], destination: 'https://upload.pypi.org/legacy/', channels: []}
    : {id: 'node', ecosystem: 'npm', packages: ['@actql/client-wire', '@actql/sdk', '@actql/local-node', '@actql/node'],
      platforms: ['linux-x64-gnu'], profiles: ['local'], destination: 'https://registry.npmjs.org/', channels: ['candidate-synthetic']}],
  notes: {summary: 'Synthetic archive metadata only', breakingChanges: [], migration: [],
    knownLimitations: ['No engine, Source, normal install, platform or public acceptance']}});
const descriptor = (python: boolean): CohortDescriptor => python ? sdk.descriptor :
  {targetId: 'node', kind: 'node-npm', directory: nodeDirectory};

before(async () => {
  scratch = await mkdtemp(join(tmpdir(), 'actql-release-set-'));
  nodeDirectory = join(scratch, 'original-node'); await mkdir(nodeDirectory);
  const development = join(nodeDirectory, 'development'); await mkdir(development);
  const cohort = admitCohort({version: 'actql-package-release-cohort/0.1', packageVersion: version,
    registry: 'https://registry.npmjs.org/', access: 'public', tag: 'candidate-synthetic',
    packages: ['client-wire', 'sdk', 'local-node', 'node']});
  const license = join(scratch, 'LICENSE'); await writeFile(license, 'Synthetic fixture only\n');
  const packages: Awaited<ReturnType<typeof stagePackage>>[] = [], tarballs: Record<string, string> = {};
  for (const [index, name] of cohort.packages.entries()) {
    const directory = join(scratch, `package-${name}`); await mkdir(directory);
    await writeFile(join(directory, 'package.json'), JSON.stringify({name: `@actql/${name}`,
      version: '0.0.0-development', private: true, type: 'module', files: ['index.mjs', 'index.d.ts'],
      exports: {'.': {types: './index.d.ts', default: './index.mjs'}},
      dependencies: index ? {[`@actql/${cohort.packages[index - 1]}`]: '0.0.0-development'} : {}}));
    await writeFile(join(directory, 'index.mjs'), 'export const fixture = 19;\n');
    await writeFile(join(directory, 'index.d.ts'), 'export declare const fixture: number;\n');
    execFileSync('npm', ['pack', '--ignore-scripts', '--json', '--pack-destination', development,
      '--cache', join(scratch, 'cache')], {cwd: directory, encoding: 'utf8', stdio: 'pipe'});
    const item = await stagePackage({archive: join(development, `actql-${name}-0.0.0-development.tgz`),
      destination: nodeDirectory, name, cohort, license});
    packages.push(item); tarballs[name] = item.originalSha256;
  }
  await writeFile(join(development, 'packed-client-packages.json'), JSON.stringify({revision: source, tarballs}));
  await writeFile(join(nodeDirectory, 'release.json'), JSON.stringify({version: 'actql-package-release/0.1',
    sourceSha: source, preparedAt: '2000-01-01T00:00:00.000Z', cohort,
    recipeSha256: 'b'.repeat(64), cohortSha256: 'c'.repeat(64), toolchain: {fixture: true},
    generation: 'normal-prepack-then-metadata-and-license-only', packages}));
  // Same original independently authored metadata; no engine or image.
  sdk = await writeInertSdkCandidate(join(scratch, 'original-python'), 'python3');
});
after(async () => {if (scratch) await rm(scratch, {recursive: true, force: true});});

async function freeze(t: TestContext, python = false) {
  const destination = join(scratch, `fixed-${crypto.randomUUID()}`);
  const fixed = await freezeReleaseSet({request: request(python), policy, cohorts: [descriptor(python)], destination, fetchPythonCandidateMetadata: sdk.fetchPythonCandidateMetadata});
  return {destination, fixed};
}

test('actual Node release verifier feeds a fixed upper set without rebuilding its original archives', async t => {
  const original = await readFile(join(nodeDirectory, 'release.json'));
  const {destination, fixed} = await freeze(t);
  assert.equal(fixed.manifest.artifacts.length, 4);
  assert(!Object.hasOwn(fixed.manifest, 'sha256'));
  assert.equal(sha(await readFile(join(destination, 'release-set.json'))), fixed.sha256);
  assert.deepEqual(await verifyReleaseSet(destination, {expectedSha256: fixed.sha256}), fixed);
  assert.deepEqual(await readFile(join(nodeDirectory, 'release.json')), original);
  assert.equal(fixed.manifest.acceptance, 'unaccepted');
});

test('actual Python wheel metadata checker uses the common RC version and preserves packaging-only scope', async t => {
  const {destination, fixed} = await freeze(t, true);
  assert.equal(fixed.manifest.artifacts.length, 1);
  const [artifact] = fixed.manifest.artifacts;
  assert.equal(artifact.version, '0.0.7rc1');
  assert.deepEqual(await readFile(join(destination, artifact.path)), sdk.wheel);
  assert.match(fixed.manifest.cohorts[0].verification, /public install and owner approval remain separate/u);
  assert.deepEqual(await verifyReleaseSet(destination, {expectedSha256: fixed.sha256}), fixed);
});

test('wrong source or incomplete target cohort refuses before creating output', async () => {
  const value = request(); value.source.commit = 'b'.repeat(40);
  const destination = join(scratch, 'must-not-create');
  await assert.rejects(freezeReleaseSet({request: value, policy, cohorts: [descriptor(false)], destination}));
  await assert.rejects(readFile(join(destination, 'release-set.json')), {code: 'ENOENT'});
  await assert.rejects(freezeReleaseSet({request: request(), policy, cohorts: [], destination}));
});

test('fixed artifact tamper and missing bytes remain failures, never absence or rebuild permission', async t => {
  const {destination, fixed} = await freeze(t);
  const path = join(destination, fixed.manifest.artifacts[0].path);
  const original = await readFile(path); await writeFile(path, 'changed');
  await assert.rejects(verifyReleaseSet(destination, {expectedSha256: fixed.sha256}));
  await writeFile(path, original); await rm(path);
  await assert.rejects(verifyReleaseSet(destination, {expectedSha256: fixed.sha256}), {code: 'ENOENT'});
});

test('changed request or detached digest cannot reuse the externally retained original manifest identity', async t => {
  const {destination, fixed} = await freeze(t);
  const changed = structuredClone(fixed.manifest); changed.request.targets[0].channels = ['latest'];
  const bytes = Buffer.from(JSON.stringify(changed)); await writeFile(join(destination, 'release-set.json'), bytes);
  await writeFile(join(destination, 'release-set.sha256'), `${sha(bytes)}  release-set.json\n`);
  await assert.rejects(verifyReleaseSet(destination, {expectedSha256: fixed.sha256}), /externally retained digest/u);
});

test('an upper artifact identity cannot diverge from its complete original child manifest', async t => {
  const {destination, fixed} = await freeze(t);
  const changed = structuredClone(fixed.manifest); changed.artifacts[0].name = '@actql/wrong';
  const bytes = Buffer.from(JSON.stringify(changed)); await writeFile(join(destination, 'release-set.json'), bytes);
  await writeFile(join(destination, 'release-set.sha256'), `${sha(bytes)}  release-set.json\n`);
  await assert.rejects(verifyReleaseSet(destination, {expectedSha256: sha(bytes)}), /original child manifest/u);
});

test('symlinked frozen payload refuses even if it resolves to identical original bytes', async t => {
  const {destination, fixed} = await freeze(t);
  const item = fixed.manifest.artifacts[0], path = join(destination, item.path);
  const keep = join(scratch, `kept-${crypto.randomUUID()}`); await rename(path, keep); await symlink(keep, path);
  await assert.rejects(verifyReleaseSet(destination, {expectedSha256: fixed.sha256}), /symlink/u);
});

test('same-bytes resume classification distinguishes confirmed, absent, unknown and conflict without executing', async t => {
  const {destination, fixed} = await freeze(t);
  type Observation = {targetId: string; file: string; state: 'absent' | 'present' | 'unknown';
    identity?: Pick<Artifact, 'name' | 'version' | 'bytes' | 'sha256' | 'integrity'>};
  const observations: Observation[] = fixed.manifest.artifacts.map(item => ({targetId: item.targetId, file: item.file, state: 'absent'}));
  const first = fixed.manifest.artifacts[0];
  observations[0] = {targetId: first.targetId, file: first.file,
    state: 'present', identity: Object.fromEntries((['name', 'version', 'bytes', 'sha256', 'integrity'] as const).map(k => [k, first[k]])) as
      NonNullable<Observation['identity']>};
  const plan = resumeReleaseSet(await verifyReleaseSet(destination, {expectedSha256: fixed.sha256}), observations);
  assert.deepEqual(plan.plan.map(item => item.action), ['reuse-identical', 'missing-same-bytes', 'missing-same-bytes', 'missing-same-bytes']);
  assert.equal(plan.blocked, false);
  observations[1].state = 'unknown'; assert.equal(resumeReleaseSet(fixed, observations).blocked, true);
  observations[0].identity!.sha256 = 'f'.repeat(64); assert.throws(() => resumeReleaseSet(fixed, observations), /differs/u);
});

test('unverified Native archives cannot inherit another verifier', async () => {
  const native = request(); native.targets[0] = {...native.targets[0], ecosystem: 'native', destination: 'https://github.com/actql/actql'};
  await assert.rejects(freezeReleaseSet({request: native, policy, cohorts: [{...descriptor(false), kind: 'native-standalone'}], destination: join(scratch, 'no-standalone')}), /native-standalone[.]json/u);
});

test('human summary comes from the fixed manifest and new external CLI operations stay unavailable', async t => {
  const {destination, fixed} = await freeze(t);
  const summary = releaseSetSummary(fixed); assert.equal(summary.manifestSha256, fixed.sha256);
  assert(summary.markdown.includes(source)); assert(summary.markdown.includes(fixed.manifest.artifacts[0].sha256));
  assert.deepEqual(await runRelease(['verify', destination, fixed.sha256]), fixed);
  for (const operation of ['stage','publish','promote','resume']) {
    await assert.rejects(runRelease([operation, 'absent']), /External release operation is unavailable/u);
  }
});

test('original cohort tag must be explicitly included before freeze and on cold verification', async t => {
  const {destination, fixed} = await freeze(t);
  const value = request(); value.targets[0].channels = ['latest'];
  await assert.rejects(freezeReleaseSet({request: value, policy, cohorts: [descriptor(false)],
    destination: join(scratch, 'undeclared-tag')}), /cohort tag/u);
  const changed = structuredClone(fixed.manifest); changed.request = value;
  const bytes = Buffer.from(JSON.stringify(changed)); await writeFile(join(destination, 'release-set.json'), bytes);
  await writeFile(join(destination, 'release-set.sha256'), `${sha(bytes)}  release-set.json\n`);
  await assert.rejects(verifyReleaseSet(destination, {expectedSha256: sha(bytes)}), /cohort tag/u);
});

test('SDK freeze refuses altered provenance and missing platform acceptance before creating output', async () => {
  const input = {request: request(true), policy, cohorts: [sdk.descriptor], fetchPythonCandidateMetadata: sdk.fetchPythonCandidateMetadata};
  const reject = async (change: Partial<FreezeOptions>, message: RegExp) => {
    const destination = join(scratch, crypto.randomUUID());
    await assert.rejects(freezeReleaseSet({...input, ...change, destination}), message);
    await assert.rejects(readFile(join(destination, 'release-set.json')), {code: 'ENOENT'});
  };
  const requestOnePlatform = request(true);
  requestOnePlatform.targets[0].platforms = ['linux-x64'];
  await reject({request: requestOnePlatform}, /requires Linux x64 and Darwin arm64/u);
  await reject({cohorts: [{...sdk.descriptor, pairSha256: 'f'.repeat(64)}]}, /SDK candidate selection SHA-256 mismatch/u);
  const changedPair = await mkdtemp(join(scratch, 'changed-sdk-selection-'));
  for (const [changes, message] of [
    [{producers: sdk.pair.producers.slice(0, 1)}, /Both original SDK platform producers are required/u],
    [{repository: 'other/actql'}, /Foreign SDK candidate repository/u],
  ] as const) {
    const bytes = JSON.stringify({...sdk.pair, ...changes});
    await writeFile(join(changedPair, 'python-sdk-candidate.json'), bytes);
    await reject({cohorts: [{...sdk.descriptor, directory: changedPair, pairSha256: sha(bytes)}]}, message);
  }
  await reject({cohorts: [{...sdk.descriptor, producerArchives: {...sdk.descriptor.producerArchives,
    'darwin-arm64': sdk.descriptor.producerArchives['linux-x64']}}]}, /Invalid artifact ZIP: SHA-256 mismatch/u);
  for (const [path, changes, message] of [
    ['runs/70/attempts/3', {run_attempt: 2}, /Foreign SDK Actions attempt/u],
    ['runs/70/attempts/3', {head_sha: 'b'.repeat(40)}, /Foreign SDK Actions source/u],
    ['runs/70/attempts/3', {event: 'pull_request'}, /requires a dispatched fixed source/u],
    ['runs/70/attempts/3', {repository: {id: 61, full_name: 'other/actql'}}, /Foreign SDK run repository/u],
    ['runs/70/attempts/3', {head_repository: {id: 62, full_name: 'fork/actql'}}, /Foreign SDK run head repository/u],
    ['jobs/81', {id: 80}, /Foreign SDK acceptance job/u],
    ['jobs/81', {conclusion: 'failure'}, /SDK platform job did not accept the wheel/u],
    ['jobs/81', {steps: []}, /Missing successful SDK acceptance step/u],
    ['artifacts/91', {id: 90}, /Foreign SDK producer artifact/u],
    ['artifacts/91', {digest: 'sha256:' + 'f'.repeat(64)}, /Foreign SDK producer artifact/u],
    ['artifacts/91', {expired: true}, /Foreign SDK producer artifact/u],
    ['artifacts/91', {workflow_run: {id: 70, head_sha: source, repository_id: 61, head_repository_id: 62}},
      /Foreign SDK producer artifact/u],
  ] as const) {
    const original = sdk.metadata.get(path);
    try {
      sdk.metadata.set(path, {...original as object, ...changes});
      await reject({}, message);
    } finally {sdk.metadata.set(path, original);}
  }
});

test('SDK freeze refuses surplus wheels, false receipt claims and different platform wheels', async () => {
  const cases: [Parameters<typeof writeInertSdkCandidate>[2], RegExp][] = [
    [{extraMember: true}, /exactly the original receipt and wheel/u],
    [{changeReceipt: (platform, receipt) => platform === 'darwin-arm64' ? {...receipt, sourceSha: 'b'.repeat(40)} : receipt},
      /Foreign SDK receipt source/u],
    [{changeReceipt: (_platform, receipt) => ({...receipt, platform: 'linux-x64'})}, /Foreign SDK receipt platform/u],
    [{changeReceipt: (_platform, receipt) => ({...receipt, packageVersion: '0.0.8'})}, /Foreign SDK receipt version/u],
    [{changeReceipt: (_platform, receipt) => ({...receipt, wheelSha256: 'f'.repeat(64)})}, /Original SDK wheel digest mismatch/u],
    [{changeDarwin: wheel => Buffer.concat([wheel, Buffer.from('different')])}, /Linux and Darwin must accept the identical SDK wheel/u],
    [{invalidRecord: true}, /Wheel original digest mismatch/u],
    [{nativeMember: true}, /Unexpected SDK wheel members/u],
  ];
  for (const [options, message] of cases) {
    const candidate = await writeInertSdkCandidate(join(scratch, crypto.randomUUID()), 'python3', options);
    const destination = join(scratch, crypto.randomUUID());
    await assert.rejects(freezeReleaseSet({request: request(true), policy, cohorts: [candidate.descriptor],
      destination, fetchPythonCandidateMetadata: candidate.fetchPythonCandidateMetadata}), message);
    await assert.rejects(readFile(join(destination, 'release-set.json')), {code: 'ENOENT'});
  }
});

test('fixed SDK verification refuses a missing platform archive and a surplus wheel', async t => {
  const {destination, fixed} = await freeze(t, true);
  const darwin = join(destination, 'python', 'darwin-arm64.zip');
  const original = await readFile(darwin);
  await rm(darwin);
  await assert.rejects(verifyReleaseSet(destination, {expectedSha256: fixed.sha256}), {code: 'ENOENT'});
  await writeFile(darwin, original);
  await writeFile(join(destination, 'python', 'surplus.whl'), 'unselected');
  await assert.rejects(verifyReleaseSet(destination, {expectedSha256: fixed.sha256}), /exactly its original acceptance ZIPs and SDK wheel/u);
});

test('fixed header binds the explicit release line and every version projection', async t => {
  const {destination, fixed} = await freeze(t);
  assert.deepEqual(fixed.manifest.release, {version: '0.0.7', pythonVersion: '0.0.7',
    line: '0.0', gitTag: 'v0.0.7', prerelease: false});
  assert.deepEqual(await verifyReleaseSet(destination, {expectedSha256: fixed.sha256}), fixed);
  const changed = structuredClone(fixed.manifest); (changed.release as {line: string}).line = '0.1';
  const bytes = Buffer.from(JSON.stringify(changed)); await writeFile(join(destination, 'release-set.json'), bytes);
  await writeFile(join(destination, 'release-set.sha256'), `${sha(bytes)}  release-set.json\n`);
  await assert.rejects(verifyReleaseSet(destination, {expectedSha256: sha(bytes)}), /Release header differs/u);
});
