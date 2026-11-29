import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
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
type InstalledLock = Readonly<{lockfileVersion: number; packages: Readonly<Record<string, Readonly<{
  version?: string; integrity?: string; dependencies?: DependencyMap; optionalDependencies?: DependencyMap;
  peerDependencies?: DependencyMap; peerDependenciesMeta?: ArchivedMetadata['peerDependenciesMeta'];
}>>>}>;
type DevelopmentManifest = Readonly<{revision: unknown; tarballs: Record<string, unknown>}>;

// Read the original normal development archive in a fresh verification
// workspace. The derived inventory never becomes an npm release manifest.
export async function verifyPackedOrdinaryNodePackages({packages, sourceSha, output}: PackageInput) {
  assert.match(sourceSha, /^[a-f0-9]{40}$/u);
  const manifestWire = await readFile(join(packages, 'packed-client-packages.json'), 'utf8');
  const original = JSON.parse(manifestWire) as DevelopmentManifest;
  assert.deepEqual(Object.keys(original).sort(), ['revision', 'tarballs']);
  assert.equal(original.revision, sourceSha, 'Existing tarballs are from another source');
  assert.deepEqual(Object.keys(original.tarballs).sort(), [...CLIENT_PACKAGES].sort());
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


// Development packs may include standalone packages outside @actql/node's
// ordinary installation. Verify every archive at input, then check only the
// exact closure required or selected by npm for the standalone Node consumer.
export async function admitInstalledDevelopmentClosure(
  {manifest, archived}: Awaited<ReturnType<typeof verifyPackedOrdinaryNodePackages>>, root: string) {
  const lock = JSON.parse(await readFile(join(root, 'package-lock.json'), 'utf8')) as InstalledLock;
  assert.equal(lock.lockfileVersion, 3);
  const admitted = new Map(manifest.packages.map(pkg => [pkg.name, pkg]));
  const installed = new Map<string, PackageEvidence>();
  function visit(name: string, version?: string) {
    const pkg = admitted.get(name);
    const meta = archived.get(name);
    const entry = lock.packages[`node_modules/${name}`];
    assert(pkg && meta && entry, `Missing original Node dependency ${name}`);
    assert(version === undefined || version === meta.version, `Changed Node dependency pin ${name}`);
    if (installed.has(name)) return;
    assert.equal(entry.version, meta.version, `Changed installed Node version ${name}`);
    assert.equal(entry.integrity, pkg.integrity, `Changed installed Node archive ${name}`);
    for (const field of ['dependencies', 'optionalDependencies', 'peerDependencies', 'peerDependenciesMeta'] as const) {
      assert.deepEqual(entry[field] ?? {}, meta[field] ?? {}, `Changed installed Node ${field} for ${name}`);
    }
    installed.set(name, pkg);
    for (const [dependency, pin] of Object.entries(meta.dependencies ?? {})) {
      if (!Object.hasOwn(meta.optionalDependencies ?? {}, dependency)) visit(dependency, pin);
    }
    for (const [dependency, pin] of Object.entries(meta.peerDependencies ?? {})) {
      if (meta.peerDependenciesMeta?.[dependency]?.optional !== true ||
          lock.packages[`node_modules/${dependency}`] !== undefined) visit(dependency, pin);
    }
    for (const [dependency, pin] of Object.entries(meta.optionalDependencies ?? {})) {
      if (lock.packages[`node_modules/${dependency}`] !== undefined) visit(dependency, pin);
    }
  }
  visit('@actql/node');
  for (const name of admitted.keys()) {
    assert.equal(lock.packages[`node_modules/${name}`] !== undefined, installed.has(name),
      `Unexplained Node development package ${name}`);
  }
  return [...installed.values()];
}
