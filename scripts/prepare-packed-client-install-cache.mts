import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {basename, isAbsolute, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const registry = 'https://registry.npmjs.org/';
const repository = fileURLToPath(new URL('../', import.meta.url));

export function lockedClientTransport(manifest: {
  dependencies?: {undici?: unknown};
}, lock: {
  packages?: {'node_modules/undici'?: {version?: unknown; resolved?: unknown; integrity?: unknown}};
}) {
  const version = manifest.dependencies?.undici;
  const selected = lock.packages?.['node_modules/undici'];
  assert(typeof version === 'string' && /^\d+\.\d+\.\d+$/u.test(version) &&
    selected?.version === version, 'Expected the exact Local transport version in the root npm lock');
  const file = `undici-${version}.tgz`;
  assert.equal(selected.resolved, new URL(`undici/-/${file}`, registry).href,
    'Expected the canonical locked Undici tar URL');
  assert(typeof selected.integrity === 'string' && /^sha512-[A-Za-z0-9+/]{86}==$/u.test(selected.integrity),
    'Expected SHA-512 integrity for the locked Local transport');
  return {specifier: `undici@${version}`, file, integrity: selected.integrity};
}

async function readLockedClientTransport(sourceRepository = repository) {
  const [manifest, lock] = await Promise.all([
    readFile(join(sourceRepository, 'packages/local-node/package.json'), 'utf8'),
    readFile(join(sourceRepository, 'package-lock.json'), 'utf8'),
  ]);
  return lockedClientTransport(JSON.parse(manifest), JSON.parse(lock));
}

type LockedPackage = {
  version?: string; resolved?: string; integrity?: string;
  dependencies?: Record<string, string>; optionalDependencies?: Record<string, string>;
  os?: string[]; cpu?: string[];
};

export function lockedClientDuckDB(manifest: {dependencies?: Record<string, string>},
    lock: {packages?: Record<string, LockedPackage>}, platform = process.platform, arch = process.arch) {
  const entry = '@duckdb/node-api';
  const version = manifest.dependencies?.[entry];
  assert(version && lock.packages?.[`node_modules/${entry}`]?.version === version,
    'Expected the exact Local DuckDB dependency in the root npm lock');
  const selected = new Map<string, {name: string; version: string; file: string; integrity: string}>();
  function add(name: string) {
    if (selected.has(name)) return;
    assert(/^(@[a-z0-9-]+\/)?[a-z0-9-]+$/u.test(name), 'Invalid DuckDB dependency name');
    const original = lock.packages?.[`node_modules/${name}`];
    assert(original?.version && /^\d+\.\d+\.\d+(?:-[a-z0-9.]+)?$/u.test(original.version),
      `Missing locked DuckDB dependency: ${name}`);
    const archiveName = `${basename(name)}-${original.version}.tgz`;
    assert.equal(original.resolved, new URL(`${name}/-/${archiveName}`, registry).href,
      `Expected the canonical locked DuckDB archive: ${name}`);
    assert(original.integrity && /^sha512-[A-Za-z0-9+/]{86}==$/u.test(original.integrity),
      `Missing DuckDB archive integrity: ${name}`);
    const file = `${name.replace(/^@/u, '').replace('/', '-')}-${original.version}.tgz`;
    selected.set(name, {name, version: original.version, file, integrity: original.integrity});
    for (const dependency of Object.keys(original.dependencies ?? {})) add(dependency);
    for (const dependency of Object.keys(original.optionalDependencies ?? {})) {
      const optional = lock.packages?.[`node_modules/${dependency}`];
      assert(optional, `Missing optional DuckDB platform archive in the lock: ${dependency}`);
      if ((optional.os === undefined || optional.os.includes(platform)) &&
          (optional.cpu === undefined || optional.cpu.includes(arch))) add(dependency);
    }
  }
  add(entry);
  return [...selected.values()];
}

async function readLockedClientDuckDB(sourceRepository = repository) {
  const [manifest, lock, adapter] = await Promise.all([
    readFile(join(sourceRepository, 'packages/local-node/package.json'), 'utf8'),
    readFile(join(sourceRepository, 'package-lock.json'), 'utf8'),
    readFile(join(sourceRepository, 'adapters/connectors/duckdb/node/package.json'), 'utf8'),
  ]);
  const packaged = JSON.parse(manifest);
  assert.equal(packaged.dependencies?.['@duckdb/node-api'], JSON.parse(adapter).dependencies?.['@duckdb/node-api'],
    'The standard package and DuckDB adapter must use the same driver pin');
  return lockedClientDuckDB(packaged, JSON.parse(lock));
}

type ClientDuckDBArchive = Awaited<ReturnType<typeof readLockedClientDuckDB>>[number];

async function verifyDuckDBArchive(path: string, selected: ClientDuckDBArchive) {
  assert(isAbsolute(path) && basename(path) === selected.file, 'Expected the locked DuckDB archive path');
  const bytes = await readFile(path);
  assert.equal('sha512-' + createHash('sha512').update(bytes).digest('base64'), selected.integrity,
    `Cached DuckDB dependency does not match the root npm lock: ${selected.name}`);
  return selected;
}

export async function verifyLockedClientDuckDBArchives(archives: readonly string[]) {
  const expected = await readLockedClientDuckDB();
  assert.equal(archives.length, expected.length, 'Missing or surplus locked DuckDB archives');
  return Promise.all(expected.map(async selected => {
    const path = archives.find(archive => basename(archive) === selected.file);
    assert(path, `Missing locked DuckDB archive: ${selected.name}`);
    return {...await verifyDuckDBArchive(path, selected), path};
  }));
}

export async function stageLockedClientDuckDB(cache: string, destination: string, sourceRepository = repository) {
  assert(isAbsolute(cache) && isAbsolute(destination), 'Expected private absolute DuckDB staging paths');
  const selected = await readLockedClientDuckDB(sourceRepository);
  for (const dependency of selected) {
    const specifier = `${dependency.name}@${dependency.version}`;
    runCacheNpm(cache, destination, ['pack', specifier, '--offline', '--pack-destination', destination]);
    await verifyDuckDBArchive(join(destination, dependency.file), dependency);
  }
  return selected;
}

function runCacheNpm(cache: string, cwd: string, args: string[]) {
  execFileSync('npm', [...args, '--cache', cache, '--registry', registry, '--ignore-scripts',
    '--no-audit', '--no-fund', '--loglevel=error'], {
    cwd, timeout: 60_000, stdio: ['ignore', 'ignore', 'inherit'],
  });
}

async function stageCachedTransport(cache: string, destination: string,
  transport: ReturnType<typeof lockedClientTransport>) {
  runCacheNpm(cache, destination, ['pack', transport.specifier, '--offline', '--pack-destination', destination]);
  return verifyTransportArchive(join(destination, transport.file), transport);
}

async function verifyTransportArchive(path: string, transport: ReturnType<typeof lockedClientTransport>) {
  assert(isAbsolute(path) && basename(path) === transport.file, 'Expected the locked Local transport archive path');
  const bytes = await readFile(path);
  assert.equal('sha512-' + createHash('sha512').update(bytes).digest('base64'), transport.integrity,
    'Cached Undici does not match the root npm lock');
  return {name: 'undici', version: transport.specifier.slice('undici@'.length),
    file: transport.file, integrity: transport.integrity};
}

export async function verifyLockedClientTransportArchive(path: string) {
  return verifyTransportArchive(path, await readLockedClientTransport());
}

export async function stageLockedClientTransport(cache: string, destination: string,
  {packedVersion, sourceRepository = repository}: {packedVersion?: string; sourceRepository?: string} = {}) {
  assert(isAbsolute(cache), 'Expected an absolute runner-private npm cache directory');
  assert(isAbsolute(destination), 'Expected an absolute transport staging directory');
  const transport = await readLockedClientTransport(sourceRepository);
  if (packedVersion !== undefined) {
    assert.equal(`undici@${packedVersion}`, transport.specifier,
      'Packed Local transport differs from selected source lock');
  }
  return stageCachedTransport(cache, destination, transport);
}

export async function preparePackedClientInstallCache(cache: string) {
  assert(isAbsolute(cache), 'Expected an absolute runner-private npm cache directory');
  const transport = await readLockedClientTransport();
  const verification = await mkdtemp(join(tmpdir(), 'actql-client-transport-'));
  try {
    // A file-based install needs the registry package metadata as well as the tar bytes.
    runCacheNpm(cache, verification, ['cache', 'add', transport.specifier, '--prefer-online', '--fetch-retries=1']);
    await stageCachedTransport(cache, verification, transport);
    for (const dependency of await readLockedClientDuckDB()) {
      runCacheNpm(cache, verification, ['cache', 'add', `${dependency.name}@${dependency.version}`,
        '--prefer-online', '--fetch-retries=1']);
    }
    await stageLockedClientDuckDB(cache, verification);
  } finally {
    await rm(verification, {recursive: true, force: true});
  }
}

if (process.argv[1] !== undefined && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const cache = process.argv[2];
  assert(process.argv.length === 3 && cache !== undefined,
    'usage: prepare-packed-client-install-cache.mjs ABSOLUTE_NPM_CACHE');
  await preparePackedClientInstallCache(cache);
}
