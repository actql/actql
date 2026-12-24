// Normal installed export resolution only. This creates no Host, reader,
// authority or package installation, and never falls back to checkout code.
import assert from 'node:assert/strict';
import {createHash, type BinaryLike} from 'node:crypto';
import {realpath, readFile, lstat, mkdtemp, rm} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {dirname, isAbsolute, join, relative, sep} from 'node:path';
import {pathToFileURL} from 'node:url';
import {tmpdir} from 'node:os';
import {CLIENT_PACKAGES} from '../../packed-client-packages.mjs';
import {unpack, inventory} from '../../package-release.mjs';

import type {BenchmarkPackageManifest} from '../../node-benchmark-evidence.mjs';
import type {HostInstallation} from '@actql/local-node';

// Historical external-loader fixture input. The adopted SDK refuses inline arrays.
export type ExternalRestFixtureInstallation = Pick<HostInstallation, 'authorization' | 'directory' | 'sourceProfilePath'> &
  Readonly<{sourceProfilePaths?: readonly [string, string, ...string[]]}>;

type ArchiveOffer = Pick<BenchmarkPackageManifest['packages'][number], 'name' | 'file' | 'bytes' | 'sha256' | 'integrity'>;
type ModuleSelection = {consumerRoot: string} & ({builtin: 'notion'; connectorPackage?: never} |
  {builtin?: never; connectorPackage: string});
type ModulePaths = Readonly<{node: string; host: string; sdk: string; connector: string | undefined}>;
type LoadedModules = Readonly<{
  connect(input: import('@actql/node').NodeConnectionOptions | string): ReturnType<typeof import('@actql/node').connect>;
  publicSdk: typeof import('@actql/sdk');
  paths: ModulePaths;
  loadedInstallationExports: readonly string[];
}> & (Readonly<{builtin: 'notion'; connectorTable?: never}> |
  Readonly<{builtin?: never; connectorTable: ReturnType<typeof import('@actql/local-node').createInstalledConnectorTable>}>);

type CohortSelection = Readonly<{manifestPath: string; manifestSha256: string; sourceSha: string; sourceTree: string}>;

type BoundCohort = {
  manifest: BenchmarkPackageManifest & Pick<CohortSelection, 'sourceSha' | 'sourceTree'>;
  artifactManifestPath: string;
  originalBindings: readonly Readonly<{path: string; bytes: number; sha256: string}>[];
  offeredTarballs: readonly Readonly<{name: string; path: string; bytes: number; sha256: string; integrity: string}>[];
  hostPackageVersion: string;
};
type WithFiles = ArchiveOffer & {files?: Awaited<ReturnType<typeof inventory>>};
type CohortOffer = {
  kind?: string; packages?: WithFiles[]; sourceSha?: string; sourceTree?: string;
  source?: string; tree?: string; status?: string; producerReturnCode?: number; sourceClean?: boolean;
  manifest?: string; manifestSHA256?: string; manifestBytes?: number;
  tarballs?: {package: string; file: string; bytes: number; sha256: string; sha512: string}[];
};
type Producer = {revision: string; tarballs: Record<string, string>};

const inside = (root: string, path: string) => {
  const suffix = relative(root, path);
  return suffix !== '..' && !suffix.startsWith('..' + sep) && !isAbsolute(suffix);
};

const ordinaryRestPackages = Object.freeze([
  '@actql/client-wire', '@actql/local-node', '@actql/node', '@actql/run-host-core', '@actql/sdk',
]);
export const externalInstalledPackages = Object.freeze([
  '@actql/client-wire', '@actql/local-node', '@actql/sdk', '@fixture/external-effect', '@fixture/external-read',
]);

export async function verifyExternalRestTarballs(manifest: {packages: readonly ArchiveOffer[]}, manifestPath: string, packageNames: readonly string[] = ordinaryRestPackages) {
  assert(isAbsolute(manifestPath));
  assert.deepEqual(manifest.packages.map(pkg => pkg.name).sort(), packageNames);
  const observations = [];
  for (const pkg of manifest.packages) {
    assert.equal(pkg.file, pkg.file.split('/').at(-1));
    const path = join(dirname(manifestPath), pkg.file), bytes = await readFile(path);
    assert.equal(bytes.length, pkg.bytes);
    const sha256 = createHash('sha256').update(bytes).digest('hex');
    const integrity = 'sha512-' + createHash('sha512').update(bytes).digest('base64');
    assert.equal(sha256, pkg.sha256);
    assert.equal(integrity, pkg.integrity);
    observations.push({name: pkg.name, path, bytes: bytes.length, sha256, integrity});
  }
  return observations;
}

// Consume the supplier's original offer, never mint a replacement manifest.
// The returned inventory is checked DATA for the existing payload verifier.
export async function prepareExternalRestCohort({manifestPath, manifestSha256, sourceSha, sourceTree}: CohortSelection, {external = false} = {}): Promise<BoundCohort> {
  assert(isAbsolute(manifestPath));
  for (const value of [sourceSha, sourceTree]) assert.match(value, /^[a-f0-9]{40}$/u);
  assert.match(manifestSha256, /^[a-f0-9]{64}$/u);
  const hash = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
  const metadata = async <Value,>(path: string, expected: string) => {
    assert(isAbsolute(path));
    const info = await lstat(path);
    assert(info.isFile() && !info.isSymbolicLink() && info.size <= 8 * 1024 * 1024);
    const bytes = await readFile(path);assert.equal(hash(bytes), expected);
    return {value: JSON.parse(bytes.toString('utf8')) as Value, binding: {path, bytes: bytes.length, sha256: expected}};
  };
  const selected = await metadata<CohortOffer>(manifestPath, manifestSha256);
  const offered = selected.value, originalBindings = [selected.binding];
  if (external) assert(offered.kind === 'actql-external-installed-cohort/0.1' && Array.isArray(offered.packages),
    'Select the original composed external installer cohort');
  let manifest: {sourceSha?: string; sourceTree?: string; packages: readonly WithFiles[]}, artifactManifestPath = manifestPath;
  if (Array.isArray(offered.packages)) {
    assert.equal(offered.sourceSha, sourceSha);assert.equal(offered.sourceTree, sourceTree);
    manifest = offered as typeof manifest;
  } else {
    assert.equal(offered.source, sourceSha);assert.equal(offered.tree, sourceTree);
    assert(offered.producerReturnCode === 0 || offered.status === 'passed');
    assert.equal(offered.sourceClean, true);
    assert.match(offered.manifestSHA256!, /^[a-f0-9]{64}$/u);
    const producer = await metadata<Producer>(offered.manifest!, offered.manifestSHA256!);
    assert.equal(producer.binding.bytes, offered.manifestBytes);
    assert.equal(producer.value.revision, sourceSha);
    assert.deepEqual(Object.keys(producer.value.tarballs).sort(), [...CLIENT_PACKAGES].sort());
    assert(Array.isArray(offered.tarballs));
    assert.deepEqual(offered.tarballs.map(row => row.package).sort(), [...CLIENT_PACKAGES].sort());
    const packages = offered.tarballs.map(row => {
      assert.equal(row.sha256, producer.value.tarballs[row.package]);
      assert.match(row.sha512, /^[a-f0-9]{128}$/u);
      return {name: '@actql/' + row.package, file: row.file, bytes: row.bytes,
        sha256: row.sha256, integrity: 'sha512-' + Buffer.from(row.sha512, 'hex').toString('base64')};
    });
    manifest = {sourceSha, sourceTree, packages};
    artifactManifestPath = offered.manifest!;originalBindings.push(producer.binding);
  }
  const packageNames = external ? externalInstalledPackages : ordinaryRestPackages;
  const offeredTarballs = await verifyExternalRestTarballs(manifest, artifactManifestPath, packageNames);
  const scratch = await mkdtemp(join(await realpath(tmpdir()), 'actql-rest-cohort-inventory-'));
  try {
    const packages = [];
    let hostPackageVersion!: string;
    for (const pkg of manifest.packages) {
      const directory = await unpack(join(dirname(artifactManifestPath), pkg.file), join(scratch, pkg.name));
      const metadata = JSON.parse(await readFile(join(directory, 'package.json'), 'utf8'));
      assert.equal(metadata.name, pkg.name);
      if (pkg.name === '@actql/local-node') hostPackageVersion = metadata.version;
      const files = await inventory(directory);
      const sorted = (rows: Awaited<ReturnType<typeof inventory>>) => rows.toSorted((a, b) => a.path.localeCompare(b.path));
      if (pkg.files !== undefined) assert.deepEqual(sorted(files), sorted(pkg.files));
      packages.push({...pkg, files: pkg.files ?? files});
    }
    // Recheck the same archives after inventory construction; no source file,
    // private installation, package lifecycle or product export was executed.
    await verifyExternalRestTarballs(manifest, artifactManifestPath, packageNames);
    return {manifest: {...manifest, packages} as BoundCohort['manifest'], artifactManifestPath, originalBindings, offeredTarballs, hostPackageVersion};
  } finally {
    await rm(scratch, {recursive: true, force: true});
  }
}

export async function resolveExternalRestModules({consumerRoot, connectorPackage, builtin}: ModuleSelection): Promise<ModulePaths> {
  assert(isAbsolute(consumerRoot), 'An actual installed consumer root is required');
  assert(builtin===undefined ? /^@actql-connectors\/[a-z][a-z0-9-]*$/u.test(connectorPackage)
    : builtin==='notion'&&connectorPackage===undefined, 'An explicit generated or selected built-in connector is required');
  const moduleRoot = join(consumerRoot, 'node_modules');
  const moduleStat = await lstat(moduleRoot);
  assert(moduleStat.isDirectory() && !moduleStat.isSymbolicLink(),
    'StandardRestWorkspaceAliasRefused:node_modules');
  const modules = await realpath(moduleRoot);
  assert.equal(modules, moduleRoot, 'StandardRestWorkspaceAliasRefused:node_modules');
  const consumer = createRequire(join(consumerRoot, 'package.json'));
  const resolveNormal = async (require: NodeJS.Require, name: string) => {
    const path = await realpath(require.resolve(name));
    assert(inside(modules, path), `StandardRestWorkspaceAliasRefused:${name}`);
    return path;
  };
  const node = await resolveNormal(consumer, '@actql/node');
  const host = await resolveNormal(consumer, '@actql/local-node');
  const connector = builtin===undefined ? await resolveNormal(consumer, connectorPackage) : undefined;
  const nodeRequire = createRequire(node), hostRequire = createRequire(host);
  const sdk = await resolveNormal(nodeRequire, '@actql/sdk');
  assert.equal(await resolveNormal(hostRequire, '@actql/sdk'), sdk, 'StandardRestSdkNamespaceMismatch');
  if(connector!==undefined)assert.equal(await resolveNormal(createRequire(connector), '@actql/local-node'), host,
    'StandardRestConnectorHostMismatch');
  return Object.freeze({node, host, sdk, connector});
}

export async function loadExternalRestModules(options: ModuleSelection): Promise<LoadedModules> {
  // The caller verifies its ordinary cohort once before selecting this helper.
  const paths = await resolveExternalRestModules(options);
  const node = await import(pathToFileURL(paths.node).href);
  const host = await import(pathToFileURL(paths.host).href);
  if(options.builtin==='notion'){
    assert.equal(typeof node.connect,'function');
    // No replacement table: connect selects the original normally packaged
    // built-in installation and its actual provider/Common namespace.
    return Object.freeze({connect:(options: Parameters<LoadedModules['connect']>[0])=>Reflect.apply(node.connect,node,[options]) as ReturnType<LoadedModules['connect']>,
      publicSdk:createRequire(paths.node)('@actql/sdk'),paths,
      loadedInstallationExports:Object.freeze([]),builtin:'notion'});
  }
  assert.equal(typeof node.connect, 'function');
  assert.equal(typeof host.createInstalledConnectorTable, 'function');
  const {entries, installationExports} = await inspectGeneratedRestInstallation(paths.connector!);
  const connectorTable = host.createInstalledConnectorTable(entries);
  // Same canonical Node require-context as the installed public caller. The
  // conformance helper captures its original getter once before start/await.
  const publicSdk = createRequire(paths.node)('@actql/sdk');
  return Object.freeze({connect: (options: Parameters<LoadedModules['connect']>[0]) => Reflect.apply(node.connect, node, [options]) as ReturnType<LoadedModules['connect']>,
    publicSdk, connectorTable, paths, loadedInstallationExports: installationExports});
}

export async function inspectGeneratedRestInstallation(path: string) {
  const connector = await import(pathToFileURL(path).href);
  assert(Array.isArray(connector.installedConnectors) && connector.installedConnectors.length === 1);
  assert.equal(connector.installedConnectors[0].providerBundle, undefined);
  assert.equal(connector.installedConnectors[0].effect, undefined);
  // The package root is deliberately lazy. Force the generated installation
  // itself to load before declaring its normal public entrance available.
  const source = connector.installedConnectors[0].source;
  assert.equal(typeof source?.load, 'function');
  const installation = await Reflect.apply(source.load, source, []) as Record<string, unknown> | undefined;
  const installationExports = ['check', 'identityParts', 'load', 'publish'];
  for (const name of installationExports) assert.equal(typeof installation?.[name], 'function');
  return {entries: connector.installedConnectors, installationExports: Object.freeze(installationExports)};
}

export async function loadComposedRestPublicHost(nodeEntry: string): Promise<typeof import('@actql/node')> {
  return import(pathToFileURL(nodeEntry).href);
}
