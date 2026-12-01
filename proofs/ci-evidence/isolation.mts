// The first isolated executor is restricted to the existing JS mutation action.
// Build an immutable scratch image from staged bytes, not a mutable registry tag
// or host bind mounts. This preparation alone does not authorize evidence reuse.
import assert from 'node:assert/strict';
import {constants, openSync, closeSync, readSync, fstatSync, lstatSync, mkdirSync,
  writeFileSync, chmodSync, utimesSync, opendirSync, readlinkSync, symlinkSync, realpathSync} from 'node:fs';
import type {BigIntStats} from 'node:fs';
import {join, dirname, relative, isAbsolute} from 'node:path';
import {createHash} from 'node:crypto';
import {encode} from '../bounded-session/action-inputs.mjs';
import {hash, mutationInventoryOriginal, mutationInventoryRuntime, mutationObservationOriginal, mutationObservationRuntime,
  boundedMutationOriginal, boundedMutationRuntime, mutationSnapshotPaths, mutationSourceInputs,
  pipelineInventoryBoundary, proofEvidenceTypeScript, type SourceTree} from './inputs.mjs';
import {snapshotDirectories as pipelineDirectories, snapshotFilePaths, runtimeEmit, pipelineTypeScriptEmits,
  scratchCompilerConfigs, scratchOriginal, scratchRuntime, resourceOriginal, resourceRuntime} from '../relation-pipeline/inventory.mjs';
export {mutationSnapshotExtras} from './inputs.mjs';

type Profile = 'session' | 'pipeline-pristine' | 'pipeline-fixed-js';
type Environment = Readonly<Record<string, string>>;
type StagedFile = {mode: number; bytes: number; digest: string};
type SourceStage = {files: (StagedFile & {path: string})[]; bytes: number};
type EmitOutput = ReturnType<typeof pipelineTypeScriptEmits>[number];
type StageOptions = {tree: SourceTree; destination: string; maxBytes?: number};
type CopyOptions = {source: string; target: string; budget: {remaining: number}};
type DistributionOptions = Pick<CopyOptions, 'source' | 'budget'> & {
  destination: string; maxEntries?: number; excludedFiles?: readonly string[];
};
type DistributionEntry = {path: string; mode: number} & ({kind: 'symlink'; target: string} |
  {kind: 'directory'; members: string[]} | ({kind: 'file'} & StagedFile));
type Distribution = {records: DistributionEntry[]; excludedFiles: string[]; digest: string};
type RunIdentity = {imageId: string; cidFile: string; owner: string};
type ImageObservation = {Id?: string; Os?: string; Architecture?: string; Config?: {
  Labels?: Record<string, string>; Env?: unknown; User?: string; WorkingDir?: string; Entrypoint?: unknown;
  Cmd?: unknown; Volumes?: unknown; Healthcheck?: unknown; OnBuild?: unknown; ExposedPorts?: unknown;
}};
type ImageInspection = Pick<RunIdentity, 'imageId' | 'owner'> & {image: ImageObservation};

export const isolatedEnvironment: Environment = Object.freeze({HOME: '/tmp/home', TMPDIR: '/tmp',
  PATH: '/runtime/moonbit/bin:/runtime', MOON_HOME: '/runtime/moonbit',
  LANG: 'C', LC_ALL: 'C', TZ: 'UTC'});
const inventoryBoundaries = [pipelineInventoryBoundary, ...pipelineInventoryBoundary.dependencies];
export const isolatedSourceFiles: readonly string[] = Object.freeze(['proofs/ci-evidence/isolated-mutations.mjs',
  'proofs/ci-evidence/isolation.mjs', 'proofs/ci-evidence/isolated-runtime.mjs',
  'proofs/ci-evidence/runtime.mjs', 'proofs/ci-evidence/inputs.mjs',
  'proofs/ci-evidence/package-configurations.mjs',
  'proofs/ci-evidence/isolated-contract.mjs',
  mutationInventoryRuntime, mutationObservationRuntime,
  ...inventoryBoundaries.map(({path}) => path)]);
const child = isolatedSourceFiles[0];
function selectedEvidenceTypeScript(tree: SourceTree) {
  return proofEvidenceTypeScript.filter(({path, authoredPath}) => {
    if (!tree.entries.has(authoredPath)) return false;
    assert(!tree.entries.has(path), `Ambiguous authored proof evidence input: ${path}`);
    return true;
  });
}
function selectedIsolatedSourceFiles(tree: SourceTree) {
  const typed = new Map([...inventoryBoundaries.filter(({authoredPath}) => tree.entries.has(authoredPath)),
    ...selectedEvidenceTypeScript(tree)]
    .map(({path, authoredPath}) => [path, authoredPath]));
  if (tree.entries.has(mutationInventoryOriginal)) {
    assert(!tree.entries.has(mutationInventoryRuntime), 'Ambiguous authored mutation inventory');
    typed.set(mutationInventoryRuntime, mutationInventoryOriginal);
  }
  if (tree.entries.has(mutationObservationOriginal)) {
    assert(!tree.entries.has(mutationObservationRuntime), 'Ambiguous authored mutation observation');
    typed.set(mutationObservationRuntime, mutationObservationOriginal);
  }
  if (typed.size === 0) return isolatedSourceFiles;
  return [...isolatedSourceFiles.map(file => typed.get(file) ?? file), ...scratchCompilerConfigs, 'package-lock.json'];
}
export const pipelineChild = 'proofs/ci-evidence/isolated-pipeline-pristine.mjs';
export const pipelineFixedJsChild = 'proofs/ci-evidence/isolated-pipeline-fixed-js.mjs';
export function isolatedChild(profile: Profile = 'session'): string {
  assert(['session', 'pipeline-pristine', 'pipeline-fixed-js'].includes(profile), 'Unregistered isolated execution profile');
  return profile === 'session' ? child : profile === 'pipeline-pristine' ? pipelineChild : pipelineFixedJsChild;
}
function selectedPipelineChild(tree: SourceTree, profile: Exclude<Profile, 'session'>) {
  const runtime = isolatedChild(profile);
  const authored = runtime.replace(/\.mjs$/u, '.mts');
  if (!tree.entries.has(authored)) return {path: runtime};
  assert(!tree.entries.has(runtime), `Ambiguous authored isolated child: ${runtime}`);
  return {path: authored, runtime};
}

// OrbStack's amd64 execution exposes this actual libuv setting. Bind it only
// in the local diagnostic; never erase it or expand the Actions environment.
export const localIsolatedEnvironment: Environment = Object.freeze({...isolatedEnvironment, UV_USE_IO_URING: '0'});
// The pinned Moon runner writes its selected workspace's own database and
// all_pkgs.json. Installed core contributes prebuilt .mi/.core inputs, not the
// build owner's database or bundle metadata. Keep those four files physically
// unavailable in this isolated executor; do not normalize their recorded bytes.
export const isolatedCoreBuildMetadata: readonly string[] = Object.freeze([
  'lib/core/_build/.moon_db',
  ...['js', 'wasm', 'native'].map(target => `lib/core/_build/${target}/release/bundle/all_pkgs.json`),
]);
const safe = (path: unknown): path is string => typeof path === 'string' && /^[A-Za-z0-9_.\/-]+$/u.test(path) &&
  !isAbsolute(path) && !path.split('/').some(part => ['', '.', '..'].includes(part));
const stable = (a: BigIntStats, b: BigIntStats): boolean =>
  (['dev', 'ino', 'mode', 'size', 'mtimeNs', 'ctimeNs'] as const).every(key => a[key] === b[key]);

export function mutationSourcePaths(tree: SourceTree): string[] {
  assert(!(tree.entries.has(resourceOriginal) && tree.entries.has(resourceRuntime)), 'Ambiguous authored Node Resource bridge');
  const paths = [...new Set(mutationSourceInputs(tree).paths.concat(
    [...tree.entries.keys()].filter(path => path.startsWith('proofs/bounded-session/')),
    mutationSnapshotPaths(tree), selectedIsolatedSourceFiles(tree)))].sort();
  const mutation = tree.entries.has(boundedMutationOriginal) ? boundedMutationOriginal : boundedMutationRuntime;
  assert(paths.includes(mutation), 'Missing original mutation executor');
  for (const path of paths) {
    const entry = tree.entries.get(path);
    assert(safe(path) && entry?.kind === 'blob' && ['100644', '100755'].includes(entry.mode), 'Unsupported isolated source path/kind/mode');
  }
  return paths;
}

export function stageMutationSource({tree, destination, maxBytes = 128 * 1024 * 1024}: StageOptions): SourceStage {
  return stageSource({tree, destination, maxBytes, paths: mutationSourcePaths(tree), emitted: proofRuntimeEmits(tree, 'session')});
}

// This first pipeline profile retains its entire current snapshot. It does not
// borrow Session's smaller dependency closure or claim narrowed reuse inputs.
export function pipelinePristineSourcePaths(tree: SourceTree): string[] { return pipelineSourcePaths(tree, 'pipeline-pristine'); }
export function pipelineFixedJsSourcePaths(tree: SourceTree): string[] { return pipelineSourcePaths(tree, 'pipeline-fixed-js'); }
function pipelineSourcePaths(tree: SourceTree, profile: Exclude<Profile, 'session'>): string[] {
  assert(!(tree.entries.has(resourceOriginal) && tree.entries.has(resourceRuntime)), 'Ambiguous authored Node Resource bridge');
  const generated = 'src/query_integration/relation_pipeline_batch_wbtest.mbt';
  assert(!(tree.entries.has(scratchOriginal) && tree.entries.has(scratchRuntime)), 'Ambiguous authored pipeline scratch input');
  const paths = [...new Set([...tree.entries.keys()].filter(path =>
    pipelineDirectories.some(directory => path.startsWith(`${directory}/`)) && path !== generated)
    .concat(snapshotFilePaths(path => tree.entries.has(path)), selectedIsolatedSourceFiles(tree), selectedPipelineChild(tree, profile).path))].sort();
  assert(paths.includes('proofs/relation-pipeline/pristine-replay.mts'), 'Missing registered pristine executor');
  assert(!paths.includes('proofs/relation-pipeline/pristine-replay.mjs'), 'Ambiguous authored pristine executor');
  for (const directory of pipelineDirectories)
    assert(paths.some(path => path.startsWith(`${directory}/`)), 'Missing pipeline snapshot root');
  for (const path of paths) {
    const entry = tree.entries.get(path);
    assert(safe(path) && entry?.kind === 'blob' && ['100644', '100755'].includes(entry.mode), 'Unsupported pipeline source path/kind/mode');
  }
  return paths;
}

export function stagePipelinePristineSource({tree, destination, maxBytes = 128 * 1024 * 1024}: StageOptions): SourceStage {
  const paths = pipelinePristineSourcePaths(tree);
  return stageSource({tree, destination, maxBytes, paths, emitted: proofRuntimeEmits(tree, 'pipeline-pristine')});
}
export function stagePipelineFixedJsSource({tree, destination, maxBytes = 128 * 1024 * 1024}: StageOptions): SourceStage {
  const paths = pipelineFixedJsSourcePaths(tree);
  return stageSource({tree, destination, maxBytes, paths, emitted: proofRuntimeEmits(tree, 'pipeline-fixed-js')});
}

// The runtime members are derived from exact authored Git inputs before
// constructing either image. No build output is read from the checkout.
export function proofRuntimeEmits(tree: SourceTree, profile: Profile): EmitOutput[] {
  const entries: EmitOutput[] = [];
  if (profile !== 'session') {
    if (tree.entries.has(scratchOriginal)) entries.push(runtimeEmit(tree, scratchOriginal, scratchRuntime));
    const child = selectedPipelineChild(tree, profile);
    if (child.runtime) entries.push(runtimeEmit(tree, child.path, child.runtime));
  }
  entries.push(...pipelineTypeScriptEmits(tree, profile === 'session' ? 'inventory' : 'pipeline'));
  if (tree.entries.has(mutationInventoryOriginal))
    entries.push(runtimeEmit(tree, mutationInventoryOriginal, mutationInventoryRuntime));
  if (tree.entries.has(mutationObservationOriginal))
    entries.push(runtimeEmit(tree, mutationObservationOriginal, mutationObservationRuntime));
  for (const {path, authoredPath} of selectedEvidenceTypeScript(tree))
    entries.push(runtimeEmit(tree, authoredPath, path));
  if (tree.entries.has(resourceOriginal))
    entries.push(runtimeEmit(tree, resourceOriginal, resourceRuntime));
  return entries;
}

function stageSource({tree, destination, maxBytes, paths, emitted = []}:
  Required<StageOptions> & {paths: readonly string[]; emitted?: readonly EmitOutput[]}): SourceStage {
  assert(Number.isSafeInteger(maxBytes) && maxBytes > 0, 'Invalid source byte bound');
  const files = [];
  tree.prefetch?.(paths);
  let bytes = 0;
  const derivedByPath = new Map(emitted.map(entry => [entry.path, entry]));
  for (const path of [...paths, ...derivedByPath.keys()].sort()) {
    const derived = derivedByPath.get(path);
    const data = derived ? derived.bytes : tree.read(path);
    const mode = derived ? derived.mode : Number.parseInt(tree.entries.get(path)!.mode.slice(-3), 8);
    bytes += data.length; assert(bytes <= maxBytes, 'Isolated source exceeds bounded size');
    const target = join(destination, 'source', path);
    mkdirSync(dirname(target), {recursive: true}); writeFileSync(target, data, {flag: 'wx', mode});
    chmodSync(target, mode); utimesSync(target, 0, 0);
    files.push({path: `source/${path}`, mode, bytes: data.length, digest: hash(data)});
  }
  return {files, bytes};
}

// Read a stable regular file through an exclusive destination. Never copy
// devices, follow a link here, or read more than the explicitly bounded size.
export function copyRegular({source, target, budget}: CopyOptions): StagedFile {
  assert(Number.isSafeInteger(budget?.remaining) && budget.remaining >= 0, 'Invalid runtime byte budget');
  const before = lstatSync(source, {bigint: true});
  assert(before.isFile() && before.size <= BigInt(budget.remaining), 'Missing/nonregular/oversized runtime input');
  const fd = openSync(source, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
  let output: number | undefined;
  const digest = createHash('sha256'), mode = Number(before.mode & 0o777n);
  try {
    assert(stable(before, fstatSync(fd, {bigint: true})), 'Runtime input changed before read');
    mkdirSync(dirname(target), {recursive: true});
    output = openSync(target, constants.O_WRONLY | constants.O_CREAT | constants.O_EXCL, mode);
    const chunk = Buffer.alloc(1024 * 1024), size = Number(before.size);
    let count = 0, n;
    while ((n = readSync(fd, chunk, 0, Math.min(chunk.length, size - count + 1), null)) > 0) {
      count += n; assert(count <= size, 'Runtime input grew'); digest.update(chunk.subarray(0, n));
      // Node's writeFileSync on an owned descriptor writes all buffer bytes.
      writeFileSync(output, chunk.subarray(0, n));
    }
    assert(count === size && stable(before, fstatSync(fd, {bigint: true})) &&
      stable(before, lstatSync(source, {bigint: true})), 'Runtime input changed during read');
    budget.remaining -= count;
    return {mode, bytes: count, digest: digest.digest('hex')};
  } finally {
    closeSync(fd); if (output !== undefined) closeSync(output);
    if (output !== undefined) { chmodSync(target, mode); utimesSync(target, 0, 0); }
  }
}

// Preserve in-distribution symlinks and bind their exact targets. Every chain
// must terminate inside the staged installation; outside/dangling/cyclic links
// fail preparation instead of becoming a cleared unresolved label.
export function stageDistribution({source, destination, budget, maxEntries = 30000, excludedFiles = []}: DistributionOptions): Distribution {
  assert(Number.isSafeInteger(maxEntries) && maxEntries > 0, 'Invalid distribution entry bound');
  assert(Array.isArray(excludedFiles) && excludedFiles.every(path => safe(path)) &&
    new Set(excludedFiles).size === excludedFiles.length, 'Invalid distribution exclusions');
  const exclusions = new Set(excludedFiles), excluded: string[] = [];
  assert(lstatSync(source).isDirectory(), 'Distribution root must be a real directory');
  // Parent aliases such as macOS /var -> /private/var do not constitute a
  // distribution escape. Compare physical roots after rejecting a linked root.
  const root = realpathSync(source), records: DistributionEntry[] = [], links: {path: string; resolved: string}[] = [];
  function visit(path: string): void {
    assert(records.length < maxEntries, 'Distribution entry bound exceeded');
    const from = path ? join(root, path) : root, to = path ? join(destination, path) : destination;
    const before = lstatSync(from, {bigint: true}), mode = Number(before.mode & 0o777n);
    if (exclusions.has(path)) {
      assert(before.isFile(), 'Excluded distribution input must be a regular file');
      excluded.push(path);
      return;
    }
    if (before.isSymbolicLink()) {
      const target = readlinkSync(from), resolved = realpathSync(from), inside = relative(root, resolved);
      assert(!isAbsolute(target) && inside && !inside.startsWith('../') && !isAbsolute(inside), 'Distribution link escapes the staged root');
      mkdirSync(dirname(to), {recursive: true}); symlinkSync(target, to);
      records.push({path, kind: 'symlink', mode, target}); links.push({path, resolved: inside});
    } else if (before.isDirectory()) {
      mkdirSync(to, {recursive: true}); chmodSync(to, mode);
      const directory = opendirSync(from), members = [];
      try {
        let entry;
        while ((entry = directory.readSync()) !== null) {
          assert(members.length < maxEntries, 'Distribution membership bound exceeded'); members.push(entry.name);
        }
      } finally { directory.closeSync(); }
      members.sort(); records.push({path, kind: 'directory', mode,
        members: members.filter(member => !exclusions.has(path ? `${path}/${member}` : member))});
      for (const member of members) { assert(safe(member), 'Unreviewed distribution path'); visit(path ? `${path}/${member}` : member); }
    } else {
      assert(before.isFile(), 'Nonregular distribution entry');
      records.push({path, kind: 'file', ...copyRegular({source: from, target: to, budget})});
    }
    assert(stable(before, lstatSync(from, {bigint: true})), 'Distribution changed during staging');
  }
  visit('');
  for (const link of links) {
    assert(records.some(record => record.path === link.resolved && ['file', 'directory'].includes(record.kind)), 'Unstaged link target');
    assert.equal(relative(realpathSync(destination), realpathSync(join(destination, link.path))), link.resolved, 'Staged link changed resolution');
  }
  return {records, excludedFiles: excluded.sort(), digest: hash(encode(records))};
}

// ldd is an explicit trusted extraction step for already pinned executables.
// Unknown output and nonstandard library locations are not guessed away. The
// staged image has no other host library/configuration mounts or network.
export function loaderPaths(output: string): string[] {
  const paths = new Set<string>();
  for (const raw of output.split('\n').filter(line => line.trim())) {
    const line = raw.trim();
    if (/^linux-vdso\.so\.\d+ \(0x[0-9a-f]+\)$/u.test(line)) continue;
    const library = /^(?:[A-Za-z0-9_.+-]+ => )?(\/(?:usr\/)?lib(?:64)?\/[A-Za-z0-9_./+-]+) \(0x[0-9a-f]+\)$/u.exec(line);
    assert(library && !library[1].split('/').includes('..'), 'Unresolved/unsupported ELF loader input');
    paths.add(library[1]);
  }
  assert(paths.size > 0, 'Missing ELF loader inputs');
  return [...paths].sort();
}

export function isolatedRunArguments({imageId, cidFile, owner}: RunIdentity): string[] {
  assert(/^sha256:[a-f0-9]{64}$/u.test(imageId), 'Use an inspected immutable image ID');
  assert(typeof cidFile === 'string' && isAbsolute(cidFile), 'Use an owned absolute CID file');
  assert(typeof owner === 'string' && /^[0-9]+:[0-9]+:[0-9]+$/u.test(owner), 'Use the actual run/attempt/job owner');
  return runArguments({imageId, cidFile, owner, label: 'org.actql.ci.owner'});
}

export function localIsolatedRunArguments({imageId, cidFile, owner, profile = 'session'}:
  RunIdentity & {profile?: Profile}): string[] {
  assert(/^sha256:[a-f0-9]{64}$/u.test(imageId), 'Use an inspected immutable image ID');
  assert(typeof cidFile === 'string' && isAbsolute(cidFile), 'Use an owned absolute CID file');
  assert(/^local-[a-f0-9]{32}$/u.test(owner), 'Use a distinct local owner');
  return runArguments({imageId, cidFile, owner, label: 'org.actql.local.owner', profile});
}

function runArguments({imageId, cidFile, owner, label, profile = 'session'}:
  RunIdentity & {label: string; profile?: Profile}): string[] {
  return ['run', '--rm', '--platform=linux/amd64', '--pull=never', '--read-only', '--network=none', '--cap-drop=ALL',
    '--security-opt=no-new-privileges', '--user=1000:1000', '--hostname=actql-session',
    '--label', `${label}=${owner}`, '--cidfile', cidFile, '--tmpfs', '/tmp:rw,nosuid,nodev,mode=1777',
    '--tmpfs', '/workspace:rw,nosuid,nodev,mode=1777', '--workdir=/workspace',
    '--entrypoint=/runtime/node', imageId, `/source/${isolatedChild(profile)}`];
}

export function scratchDockerfile(): string { return dockerfile(isolatedEnvironment); }
export function localScratchDockerfile(profile: Profile = 'session'): string { return dockerfile(localIsolatedEnvironment, profile); }
function dockerfile(environment: Environment, profile: Profile = 'session'): string {
  return ['FROM scratch', 'COPY root/ /', ...Object.entries(environment).map(([name, value]) => `ENV ${name}=${value}`),
    'USER 1000:1000', 'WORKDIR /workspace', `ENTRYPOINT ["/runtime/node", "/source/${isolatedChild(profile)}"]`, ''].join('\n');
}

// The build instruction bytes are not a substitute for inspecting the image
// actually produced. Refuse extra ENV, startup hooks and automatically mounted
// volumes before running any command from that image. Never print ENV values.
export function checkImageDefinition({image, imageId, owner}: ImageInspection): true {
  assert(/^sha256:[a-f0-9]{64}$/u.test(imageId) && /^[0-9]+:[0-9]+:[0-9]+$/u.test(owner), 'Invalid image identity/owner');
  return imageDefinition({image, imageId, owner, label: 'org.actql.ci.owner', environment: isolatedEnvironment});
}

export function checkLocalImageDefinition({image, imageId, owner, profile = 'session'}:
  ImageInspection & {profile?: Profile}): true {
  assert(/^sha256:[a-f0-9]{64}$/u.test(imageId) && /^local-[a-f0-9]{32}$/u.test(owner), 'Invalid local image identity/owner');
  assert(!image.Config?.Labels?.['org.actql.ci.owner'], 'Local image cannot carry Actions authority');
  return imageDefinition({image, imageId, owner, label: 'org.actql.local.owner', environment: localIsolatedEnvironment, profile});
}

function imageDefinition({image, imageId, owner, label, environment, profile = 'session'}:
  ImageInspection & {label: string; environment: Environment; profile?: Profile}): true {
  assert.equal(image.Id, imageId); assert.equal(image.Os, 'linux'); assert.equal(image.Architecture, 'amd64');
  const config = image.Config;
  assert(config?.Labels?.[label] === owner, 'Wrong built image owner');
  // Builders can retain the position of an existing default PATH when ENV
  // replaces its value. Order is not a dependency when all names are unique;
  // exact sorted entries still reject extra, missing, duplicate or changed ENV.
  assert(Array.isArray(config.Env) && config.Env.every(value => typeof value === 'string') &&
    encode([...config.Env].sort()) === encode(Object.entries(environment).map(([name, value]) => `${name}=${value}`).sort()),
  'Unexpected built image environment');
  assert(config.User === '1000:1000' && config.WorkingDir === '/workspace', 'Changed image user/workdir');
  assert(encode(config.Entrypoint) === encode(['/runtime/node', `/source/${isolatedChild(profile)}`]), 'Changed image entrypoint');
  for (const field of ['Cmd', 'Volumes', 'Healthcheck', 'OnBuild', 'ExposedPorts'] as const) {
    assert(config[field] === undefined || config[field] === null, 'Unreviewed image startup/configuration');
  }
  return true;
}
