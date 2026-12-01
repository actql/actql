// Separate CI and local owners of one scratch image and one isolated execution. There are no
// host mounts, inherited container credentials, registry pulls or cache reuse.
// Keep this action comparison-only until runtime closure has been reviewed.
import assert from 'node:assert/strict';
import {spawnSync, type SpawnSyncOptionsWithStringEncoding} from 'node:child_process';
import {mkdirSync, mkdtempSync, readFileSync, writeFileSync, chmodSync, existsSync, realpathSync} from 'node:fs';
import {join} from 'node:path';
import {performance} from 'node:perf_hooks';
import {encode} from '../bounded-session/action-inputs.mjs';
import {hash, type SourceTree} from './inputs.mjs';
import {copyRegular, stageDistribution, stageMutationSource, stagePipelinePristineSource, stagePipelineFixedJsSource, loaderPaths, isolatedEnvironment, localIsolatedEnvironment,
  isolatedRunArguments, localIsolatedRunArguments, scratchDockerfile, localScratchDockerfile, checkImageDefinition, checkLocalImageDefinition, isolatedCoreBuildMetadata} from './isolation.mjs';
import {observeImageRoot, platformInputs, imageRuntime, checkIsolatedInputs, checkIsolatedResult, snapshotFromGit, checkMutationCheckout} from './isolated-runtime.mjs';
import {isolatedExperimentDigest} from './isolated-contract.mjs';
import type {checkPipelinePristineResult, checkPipelineFixedJsResult} from './isolated-pipeline-results.mjs';

type Profile = 'session' | 'pipeline-pristine' | 'pipeline-fixed-js';
type Source = {root: string; tree: SourceTree & {revision?: string}};
type Preparation = Source & {directory: string; owner: string; local?: boolean; profile?: Profile};
type Manifest = Parameters<typeof imageRuntime>[0];
type Runtime = ReturnType<typeof imageRuntime>;
type ImageDefinition = Parameters<typeof checkImageDefinition>[0]['image'];
type Prepared = {owner: string; context: string; runtime: Runtime; manifest: Manifest; sourceBytes: number; preparationMilliseconds: number};
type Execution = {engine: string; local?: boolean; label: string;
  arguments: typeof localIsolatedRunArguments; checkImage: typeof checkLocalImageDefinition};
type ScientificInputs = Parameters<typeof checkIsolatedResult>[0] |
  Parameters<typeof checkPipelinePristineResult>[0] | Parameters<typeof checkPipelineFixedJsResult>[0];
type Completed = {output: string; payload: ScientificInputs['payload']; imageId: string; imageDefinition: ImageDefinition;
  owner: string; arguments: string[]; costs: Record<string,number>};

const jsonBytes = (value: unknown) => Buffer.from(`${encode(value)}\n`);
const command = (program: string, args: readonly string[], options: Omit<SpawnSyncOptionsWithStringEncoding,'encoding'> = {}) => {
  const result = spawnSync(program, args, {encoding: 'utf8', timeout: 120000,
    maxBuffer: 16 * 1024 * 1024, ...options});
  if (result.error || result.status !== 0) process.stderr.write((result.stderr ?? '').slice(-4000));
  assert(!result.error && result.status === 0, `Isolated executor command failed: ${program}`);
  return result.stdout;
};
const ciExecution: Execution = {engine: '/usr/bin/docker', label: 'org.actql.ci.owner', arguments: isolatedRunArguments, checkImage: checkImageDefinition};
const localExecution = (engine: string): Execution => {
  assert(typeof engine === 'string' && engine.startsWith('/') && !engine.includes('\0'), 'Use an explicit Docker executable');
  return {engine, local: true, label: 'org.actql.local.owner', arguments: localIsolatedRunArguments, checkImage: checkLocalImageDefinition};
};

// Static executables need no copied loader. Require an actual ELF64 x86-64
// header with neither INTERP nor DYNAMIC; do not infer this from ldd's label.
export function staticElf(bytes: Buffer): boolean {
  if (bytes.length < 64 || !bytes.subarray(0, 7).equals(Buffer.from([0x7f, 69, 76, 70, 2, 1, 1])) || bytes.readUInt16LE(18) !== 62) return false;
  const offset = bytes.readBigUInt64LE(32), size = bytes.readUInt16LE(54), count = bytes.readUInt16LE(56);
  if (offset > BigInt(bytes.length) || size < 56 || count === 0 || Number(offset) + size * count > bytes.length) return false;
  for (let index = 0; index < count; index++) {
    if ([2, 3].includes(bytes.readUInt32LE(Number(offset) + index * size))) return false;
  }
  return true;
}

export function prepareIsolatedMutation({root, tree, origin, directory}: Source & {origin: {runId: number; runAttempt: number; jobId: number}; directory: string}): Prepared {
  assert.equal(process.env.GITHUB_ACTIONS, 'true', 'Isolation preparation is CI-only');
  assert.equal(process.platform, 'linux'); assert.equal(process.arch, 'x64');
  const owner = `${origin.runId}:${origin.runAttempt}:${origin.jobId}`;
  assert(/^[0-9]+:[0-9]+:[0-9]+$/u.test(owner));
  return prepare({root, tree, directory, owner});
}

// Explicit physical diagnostics confer no Actions origin or reuse authority.
export function prepareLocalIsolatedMutation({root, tree, owner, directory, profile = 'session'}: Omit<Preparation,'local'>): Prepared {
  assert(/^local-[a-f0-9]{32}$/u.test(owner), 'Use a distinct local owner');
  assert.equal(process.platform, 'linux'); assert.equal(process.arch, 'x64');
  return prepare({root, tree, directory, owner, local: true, profile});
}

function prepare({root, tree, directory, owner, local = false, profile = 'session'}: Preparation): Prepared {
  assert(['session', 'pipeline-pristine', 'pipeline-fixed-js'].includes(profile) && (profile === 'session' || local));
  const start = performance.now(), context = mkdtempSync(join(directory, 'isolated-build-'));
  const imageRoot = join(context, 'root'); mkdirSync(imageRoot);
  const stage = profile === 'session' ? stageMutationSource : profile === 'pipeline-pristine' ? stagePipelinePristineSource : stagePipelineFixedJsSource;
  const source = stage({tree, destination: imageRoot});
  const pin = JSON.parse(tree.read('toolchain.json') as unknown as string);
  const moonHome = process.env.MOON_HOME ?? join(root, '.toolchains', `moonbit-${pin.version}`);
  const budget = {remaining: 1024 ** 3};
  copyRegular({source: realpathSync(process.execPath), target: join(imageRoot, 'runtime/node'), budget});
  stageDistribution({source: moonHome, destination: join(imageRoot, 'runtime/moonbit'), budget,
    excludedFiles: isolatedCoreBuildMetadata});
  // The pinned Moon build executor (n2) invokes /bin/sh -c, even for JS
  // compilation. Stage its real bytes and inspect its own ELF dependencies;
  // do not borrow a host mount or silently substitute another shell.
  copyRegular({source: realpathSync('/bin/sh'), target: join(imageRoot, 'bin/sh'), budget});
  const executables = [process.execPath, ...['moon', 'moonc', 'moonrun'].map(name => join(moonHome, 'bin', name)), '/bin/sh'];
  const imageExecutables = ['runtime/node', ...['moon', 'moonc', 'moonrun'].map(name => `runtime/moonbit/bin/${name}`), 'bin/sh'];
  const loaderObservations: Manifest['loaderObservations'] = [], libraries = new Set<string>();
  for (const [index, path] of executables.entries()) {
    const inspected = realpathSync(path), bytes = readFileSync(inspected);
    const result = spawnSync('/usr/bin/ldd', [inspected], {encoding: 'utf8', timeout: 30000, maxBuffer: 1024 * 1024,
      env: {PATH: '/usr/bin:/bin', LANG: 'C', LC_ALL: 'C'}});
    assert(!result.error, 'Loader inspection failed');
    const output = `${result.stdout ?? ''}${result.stderr ?? ''}`;
    const staticallyLinked = staticElf(bytes);
    assert(staticallyLinked ? /^(?:\s*(?:statically linked|not a dynamic executable)\s*)$/u.test(output) : result.status === 0,
      'Unsupported executable loader inspection');
    const paths = staticallyLinked ? [] : loaderPaths(output);
    paths.forEach(path => libraries.add(path));
    loaderObservations.push({executable: imageExecutables[index],
      digest: hash(bytes), static: staticallyLinked, paths});
  }
  for (const library of [...libraries].sort()) copyRegular({source: realpathSync(library), target: join(imageRoot, library.slice(1)), budget});
  const probe = join(imageRoot, 'runtime/actql-write-probe'); writeFileSync(probe, '', {flag: 'wx', mode: 0o666}); chmodSync(probe, 0o666);
  const manifest: Manifest = {version: profile === 'session' ? 'actql-isolated-mutation-inputs/0.1' : `actql-isolated-${profile}-inputs/0.1`, ...(local ? {localDiagnostic: true} : {}),
    ...(profile === 'pipeline-fixed-js' ? {testedRevision: tree.revision} : {}),
    environment: local ? localIsolatedEnvironment : isolatedEnvironment,
    dockerfile: local ? localScratchDockerfile(profile) : scratchDockerfile(), root: observeImageRoot(imageRoot), platformInputs: platformInputs(), loaderObservations,
    sourceSnapshotDigest: snapshotFromGit(tree, profile).digest, toolchainDigest: hash(tree.read('toolchain.json')),
    experimentDigest: profile === 'session' ? isolatedExperimentDigest(tree) : hash(tree.read('proofs/relation-pipeline/regressions.json')),
    hostImage: process.env.ImageVersion ?? 'unrecorded'};
  const runtime = imageRuntime(manifest, {local, profile}); checkIsolatedInputs({runtime, manifest, tree, local, profile});
  mkdirSync(join(imageRoot, 'control')); writeFileSync(join(imageRoot, 'control/inputs.json'), jsonBytes(manifest), {flag: 'wx'});
  writeFileSync(join(context, 'Dockerfile'), manifest.dockerfile, {flag: 'wx'});
  return {owner, context, runtime, manifest, sourceBytes: source.bytes,
    preparationMilliseconds: Math.round(performance.now() - start)};
}

export function executeIsolatedMutation({root, tree, prepared}: Source & {prepared: Prepared}): Promise<Completed> {
  assert.equal(process.env.GITHUB_ACTIONS, 'true', 'Isolated execution is CI-only');
  checkIsolatedInputs({runtime: prepared.runtime, manifest: prepared.manifest, tree});
  return execute({root, tree, prepared, execution: ciExecution});
}

export function executeLocalIsolatedMutation({root, tree, prepared, engine, profile = 'session'}: Source & {prepared: Prepared; engine: string; profile?: Profile}): Promise<Completed> {
  assert(/^local-[a-f0-9]{32}$/u.test(prepared.owner), 'Use a distinct local owner');
  return execute({root, tree, prepared, execution: localExecution(engine), profile});
}

// Used by the real executor after independently checking the image, source and
// requested profile. Scientific validation alone grants no input applicability.
export async function checkIsolatedExecutionResult({profile = 'session', ...inputs}: ScientificInputs & {profile?: Profile}): Promise<true> {
  assert(['session', 'pipeline-pristine', 'pipeline-fixed-js'].includes(profile), 'Unregistered scientific profile');
  if (profile === 'session') return checkIsolatedResult(inputs as Parameters<typeof checkIsolatedResult>[0]);
  const {checkPipelinePristineResult, checkPipelineFixedJsResult} = await import('./isolated-pipeline-results.mjs');
  return profile === 'pipeline-pristine' ? checkPipelinePristineResult(inputs as Parameters<typeof checkPipelinePristineResult>[0]) : checkPipelineFixedJsResult(inputs as Parameters<typeof checkPipelineFixedJsResult>[0]);
}

async function execute({root, tree, prepared, execution, profile = 'session'}: Source & {prepared: Prepared; execution: Execution; profile?: Profile}): Promise<Completed> {
  const inputStarted = performance.now();
  const docker = (args: readonly string[]) => command(execution.engine, args);
  checkIsolatedInputs({runtime: prepared.runtime, manifest: prepared.manifest, tree, local: execution.local === true, profile});
  // Both observations cover the physically staged cohort. The existing
  // collector checks the full tracked checkout independently on every action.
  const before = checkMutationCheckout({root, tree, profile}), tag = `actql-session-${prepared.owner.replaceAll(':', '-')}:latest`;
  const cidFile = join(prepared.context, 'container.id'), iidFile = join(prepared.context, 'image.id');
  const costs = {preparationMilliseconds: prepared.preparationMilliseconds, buildMilliseconds: 0, executionMilliseconds: 0,
    inspectionMilliseconds: 0, closeMilliseconds: 0, inputInspectionMilliseconds: Math.round(performance.now() - inputStarted)};
  let imageId: string | undefined, failure: unknown, answer: Completed | undefined;
  try {
    let start = performance.now();
    assert.equal(readFileSync(join(prepared.context, 'Dockerfile'), 'utf8'), prepared.manifest.dockerfile, 'Changed build instruction bytes');
    assert.equal(encode(JSON.parse(readFileSync(join(prepared.context, 'root/control/inputs.json'), 'utf8'))), encode(prepared.manifest), 'Changed staged control inputs');
    docker(['build', '--platform=linux/amd64', '--network=none', '--pull=false', '--label', `${execution.label}=${prepared.owner}`,
      '--iidfile', iidFile, '--tag', tag, prepared.context]);
    imageId = readFileSync(iidFile, 'utf8').trim();
    assert(/^sha256:[a-f0-9]{64}$/u.test(imageId), 'Missing immutable built image ID');
    const image = JSON.parse(docker(['image', 'inspect', imageId]));
    assert.equal(image.length, 1);
    execution.checkImage({image: image[0], imageId, owner: prepared.owner, profile});
    costs.buildMilliseconds = Math.round(performance.now() - start);
    start = performance.now();
    const args = execution.arguments({imageId, cidFile, owner: prepared.owner, profile});
    const result = spawnSync(execution.engine, args, {encoding: 'utf8', timeout: profile === 'pipeline-fixed-js' ? 15 * 60 * 1000 : 10 * 60 * 1000, maxBuffer: 64 * 1024 * 1024});
    costs.executionMilliseconds = Math.round(performance.now() - start);
    if (result.error || result.status !== 0) process.stderr.write((result.stderr ?? '').slice(-4000));
    assert(!result.error && result.status === 0, 'Original isolated mutation action failed');
    start = performance.now();
    const prefix = profile === 'session' ? 'ACTQL_ISOLATED_MUTATIONS ' : profile === 'pipeline-pristine' ? 'ACTQL_ISOLATED_PIPELINE_PRISTINE ' : 'ACTQL_ISOLATED_PIPELINE_FIXED_JS ', lines = result.stdout.split('\n');
    const records = lines.filter(line => line.startsWith(prefix)); assert.equal(records.length, 1, 'Missing/duplicate actual isolation observation');
    const payload = JSON.parse(records[0].slice(prefix.length));
    await checkIsolatedExecutionResult({profile, payload, manifest: prepared.manifest, before, tree} as ScientificInputs & {profile: Profile});
    assert.equal(checkMutationCheckout({root, tree, profile}).digest, before.digest, 'Host source changed during isolation');
    const output = `${lines.filter(line => !line.startsWith(prefix)).join('\n')}${result.stderr ?? ''}`;
    costs.inspectionMilliseconds = Math.round(performance.now() - start);
    answer = {output, payload, imageId, imageDefinition: image[0], owner: prepared.owner, arguments: args, costs};
  } catch (error) { failure = error; }
  const start = performance.now();
  try {
    // Only a container carrying this owner's label and this immutable image
    // may be closed. Never prune, unlink another CID or remove shared tags.
    if (existsSync(cidFile)) {
      const cid = readFileSync(cidFile, 'utf8').trim(); assert(/^[a-f0-9]{64}$/u.test(cid));
      const inspected = spawnSync(execution.engine, ['container', 'inspect', cid], {encoding: 'utf8', timeout: 30000});
      if (inspected.status === 0) {
        const [container] = JSON.parse(inspected.stdout);
        assert.equal(container.Id, cid); assert.equal(container.Image, imageId);
        assert.equal(container.Config.Labels[execution.label], prepared.owner);
        docker(['container', 'rm', '--force', cid]);
      } else {
        assert(!inspected.error && inspected.status === 1 && /No such (?:object|container)/u.test(inspected.stderr), 'Unable to confirm owned container closure');
      }
    }
    if (imageId) {
      const [image] = JSON.parse(docker(['image', 'inspect', imageId]));
      assert.equal(image.Config.Labels[execution.label], prepared.owner);
      assert.deepEqual(image.RepoTags, [tag], 'Image is referenced by another owner');
      docker(['image', 'rm', imageId]);
    }
  } catch (error) { if (!failure) failure = error; else console.error('Owned isolated executor cleanup also failed'); }
  costs.closeMilliseconds = Math.round(performance.now() - start);
  if (failure) throw failure;
  return answer!;
}
