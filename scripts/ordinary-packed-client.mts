import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {lstat, mkdir, readFile, readdir, realpath} from 'node:fs/promises';
import {join} from 'node:path';
import {CLIENT_PACKAGES} from './packed-client-packages.mjs';
import {inventory, unpack} from './package-release.mjs';

type PackageInput = Readonly<{packages: string; sourceSha: string; output: string}>;
type PackageEvidence = Readonly<{name: string; file: string; bytes: number;
  sha256: string; integrity: string; files: Awaited<ReturnType<typeof inventory>>}>;
type DependencyMap = Readonly<Record<string, string>>;
type ArchivedMetadata = Readonly<{name: string; version: string;
  dependencies?: DependencyMap; optionalDependencies?: DependencyMap; peerDependencies?: DependencyMap;
  peerDependenciesMeta?: Readonly<Record<string, Readonly<{optional?: boolean}>>>;
}>;
type DevelopmentManifest = Readonly<{revision: unknown; tarballs: Record<string, unknown>}>;

// Read the original normal development archive in a fresh verification
// workspace. The derived inventory never becomes an npm release manifest.
export async function verifyPackedOrdinaryNodePackages({packages, sourceSha, output}: PackageInput,
  {createOutput = false}: {createOutput?: boolean} = {}) {
  assert.match(sourceSha, /^[a-f0-9]{40}$/u);
  const manifestWire = await readFile(join(packages, 'packed-client-packages.json'), 'utf8');
  const original = JSON.parse(manifestWire) as DevelopmentManifest;
  assert.deepEqual(Object.keys(original).sort(), ['revision', 'tarballs']);
  assert.equal(original.revision, sourceSha, 'Existing tarballs are from another source');
  assert.deepEqual(Object.keys(original.tarballs).sort(), [...CLIENT_PACKAGES].sort());
  if (createOutput) await mkdir(output, {mode: 0o700});
  const manifest: {sourceSha: string; packages: PackageEvidence[]} = {sourceSha, packages: []};
  const tarballs: string[] = [];
  const archived = new Map<string, ArchivedMetadata>();
  for (const name of CLIENT_PACKAGES) {
    const file = `actql-${name}-0.0.0-development.tgz`;
    const path = join(packages, file);
    const bytes = await readFile(path);
    const sha256 = createHash('sha256').update(bytes).digest('hex');
    assert.equal(sha256, original.tarballs[name], `Changed original ${name} tarball`);
    const directory = await unpack(path, join(output, `original-${name}`));
    const metadata = JSON.parse(await readFile(join(directory, 'package.json'), 'utf8')) as ArchivedMetadata;
    assert.equal(metadata.name, `@actql/${name}`);
    assert.equal(metadata.version, '0.0.0-development');
    manifest.packages.push({name: metadata.name, file, bytes: bytes.length, sha256,
      integrity: 'sha512-' + createHash('sha512').update(bytes).digest('base64'),
      files: await inventory(directory)});
    archived.set(metadata.name, metadata);
    tarballs.push(path);
  }
  return {manifest, tarballs, archived};
}

type InstalledPackage = Readonly<{
  version?: string;
  integrity?: string;
  resolved?: string;
  link?: boolean;
  dependencies?: DependencyMap;
  optionalDependencies?: DependencyMap;
  peerDependencies?: DependencyMap;
  peerDependenciesMeta?: ArchivedMetadata['peerDependenciesMeta'];
}>;
type InstalledClosure = Pick<Awaited<ReturnType<typeof verifyPackedOrdinaryNodePackages>>, 'manifest' | 'archived'>;

// A normal archive can carry packages outside the standalone Node entry.
// The installer can also hold a separately verified Native launcher and image.
export async function verifyInstalledOrdinaryNodeClosure(
  {manifest, archived}: InstalledClosure,
  root: string, registryUrl: string, coinstalled: readonly string[] = [],
) {
  const {lockfileVersion, packages} = JSON.parse(await readFile(join(root, 'package-lock.json'), 'utf8')) as {
    lockfileVersion: number; packages: Readonly<Record<string, InstalledPackage | undefined>>;
  };
  assert.equal(lockfileVersion, 3);
  assert(packages[''], 'Missing original npm lock root');
  const admitted = new Map(manifest.packages.map(pkg => [pkg.name, pkg]));
  assert.equal(admitted.size, manifest.packages.length, 'Duplicate original Node archives');
  const selected = new Map<string, PackageEvidence>();
  const installKey = (name: string) => `node_modules/${name}`;

  function visit(name: string, pin?: string) {
    const original = admitted.get(name);
    const metadata = archived.get(name);
    const key = installKey(name);
    const entry = packages[key];
    assert(original && metadata && entry, `Missing original Node dependency ${name}`);
    assert.equal(metadata.name, name, `Changed archived Node identity ${name}`);
    assert(pin === undefined || pin === metadata.version, `Changed Node dependency pin ${name}`);
    if (selected.has(key)) return;
    assert.equal(entry.link, undefined, `Installed Node dependency is a link: ${name}`);
    assert.equal(entry.version, metadata.version, `Changed installed Node version ${name}`);
    assert.equal(entry.integrity, original.integrity, `Changed installed Node archive ${name}`);
    assert.equal(entry.resolved, new URL(`archives/${original.file}`, registryUrl).href,
      `Changed installed Node archive origin ${name}`);
    for (const field of ['dependencies', 'optionalDependencies', 'peerDependencies', 'peerDependenciesMeta'] as const)
      assert.deepEqual(entry[field] ?? {}, metadata[field] ?? {}, `Changed installed Node ${field} for ${name}`);
    selected.set(key, original);
    for (const [dependency, version] of Object.entries(metadata.dependencies ?? {})) {
      if (!Object.hasOwn(metadata.optionalDependencies ?? {}, dependency)) visit(dependency, version);
    }
    for (const [dependency, version] of Object.entries(metadata.peerDependencies ?? {})) {
      if (metadata.peerDependenciesMeta?.[dependency]?.optional !== true || packages[installKey(dependency)])
        visit(dependency, version);
    }
    for (const [dependency, version] of Object.entries(metadata.optionalDependencies ?? {})) {
      if (packages[installKey(dependency)]) visit(dependency, version);
    }
  }

  visit('@actql/node');
  const expected = ['', ...selected.keys(), ...coinstalled];
  assert.equal(new Set(expected).size, expected.length, 'Overlapping installation package paths');
  assert.deepEqual(Object.keys(packages).sort(), [...expected].sort(), 'Unexplained package paths in installed npm lock');
  const originalRoot = await realpath(root);
  const modules = join(originalRoot, 'node_modules');
  assert((await lstat(modules)).isDirectory(), 'Expected an ordinary node_modules directory');
  const physicalRoots: string[] = [];
  for (const name of await readdir(modules)) {
    if (name === '.bin' || name === '.package-lock.json') continue;
    if (name.startsWith('@')) {
      const scope = join(modules, name);
      assert((await lstat(scope)).isDirectory(), 'Expected an ordinary npm scope directory');
      for (const child of await readdir(scope)) physicalRoots.push(installKey(`${name}/${child}`));
    } else physicalRoots.push(installKey(name));
  }
  const expectedRoots = new Set(expected.slice(1).map(key => key.split('/node_modules/', 1)[0]));
  assert.deepEqual(physicalRoots.sort(), [...expectedRoots].sort(), 'Unexplained physical npm package directories');
  for (const [key, pkg] of selected) {
    const directory = join(originalRoot, key);
    assert((await lstat(directory)).isDirectory() && await realpath(directory) === directory,
      `Installed Node package is outside its original directory: ${pkg.name}`);
    assert.deepEqual(await inventory(directory), pkg.files, `Installed Node payload changed: ${pkg.name}`);
  }
  return [...selected.values()];
}
