import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, readFile} from 'node:fs/promises';
import {isAbsolute, join} from 'node:path';
import {inventory, unpack} from './package-release.mjs';
import {stageLockedClientDuckDB, stageLockedClientTransport} from './prepare-packed-client-install-cache.mjs';
import type {openReleaseTestRegistry} from './release-test-registry.mjs';

export async function stageOrdinaryParityTransport(root: string, version: unknown, cache: string | undefined, sourceRepository: string) {
  assert(typeof version === 'string', 'Missing packed Local transport version');
  assert(cache && isAbsolute(cache), 'Use the verified Local transport cache for ordinary parity');
  const directory = join(root, 'registry-transport');
  await mkdir(directory, {mode: 0o700});
  const transport = await stageLockedClientTransport(cache, directory, {packedVersion: version, sourceRepository});
  const duckdb = await stageLockedClientDuckDB(cache, directory, sourceRepository);
  const archive = join(directory, transport.file);
  const body = await readFile(archive);
  assert.equal('sha512-' + createHash('sha512').update(body).digest('base64'), transport.integrity,
    'Staged Local transport differs from the verified cache archive');
  const payload = await unpack(archive, join(root, 'original-transport'));
  const metadata: {name: string; version: string; dependencies?: Record<string, string>;
    optionalDependencies?: Record<string, string>; peerDependencies?: Record<string, string>} =
    JSON.parse(await readFile(join(payload, 'package.json'), 'utf8'));
  assert.equal(metadata.name, transport.name);
  assert.equal(metadata.version, transport.version);
  for (const edges of [metadata.dependencies, metadata.optionalDependencies, metadata.peerDependencies]) {
    assert.deepEqual(edges ?? {}, {}, 'Ordinary Local transport requires an additional unadmitted dependency');
  }
  const files = await inventory(payload);
  const evidence = {...transport, bytes: body.length, sha256: createHash('sha256').update(body).digest('hex'), files};
  return {directory, transport, duckdb, metadata, evidence};
}

function ordinaryLinuxLibc() {
  if (process.platform !== 'linux') return undefined;
  const report = process.report.getReport() as {header: {glibcVersionRuntime?: string}; sharedObjects: readonly string[]};
  if (report.header.glibcVersionRuntime) return 'glibc';
  if (report.sharedObjects.some(path => /(?:^|\/)(?:ld-musl-|libc\.musl-)/u.test(path))) return 'musl';
  return undefined;
}

type ParityRegistry = Pick<Awaited<ReturnType<typeof openReleaseTestRegistry>>, 'url' | 'requested' | 'packageLibc'>;

export async function verifyInstalledOrdinaryParityTransport(root: string, registry: ParityRegistry,
    selected: Awaited<ReturnType<typeof stageOrdinaryParityTransport>>, linuxLibc = ordinaryLinuxLibc()) {
  const {transport, evidence} = selected;
  const {lockfileVersion, packages}: {lockfileVersion: unknown; packages: Record<string, {
    version?: unknown; integrity?: unknown; resolved?: unknown; optional?: unknown}>} =
    JSON.parse(await readFile(join(root, 'package-lock.json'), 'utf8'));
  assert.equal(lockfileVersion, 3);
  for (const dependency of [transport, ...selected.duckdb]) {
    const key = `node_modules/${dependency.name}`;
    assert.deepEqual(Object.keys(packages).filter(path => path === key || path.endsWith('/' + key)), [key],
      `Expected one original ordinary parity dependency: ${dependency.name}`);
    const installed = packages[key];
    assert(installed);
    assert.deepEqual([installed.version, installed.integrity, installed.resolved],
      [dependency.version, dependency.integrity, new URL(`archives/${dependency.file}`, registry.url).href],
      `Installed ordinary parity dependency differs from the original registry archive: ${dependency.name}`);
    // npm retains both locked Linux platform options but fetches the archive for its libc.
    const libc = registry.packageLibc(dependency.name);
    if (libc !== undefined && linuxLibc !== undefined && !libc.includes(linuxLibc)) {
      assert.equal(installed.optional, true, `An incompatible archive must be optional: ${dependency.name}`);
      continue;
    }
    assert(registry.requested.includes(`archives/${dependency.file}`),
      `Missing original ordinary parity dependency request: ${dependency.name}`);
  }
  assert.deepEqual(await inventory(join(root, 'node_modules', transport.name)), evidence.files,
    'Installed ordinary parity transport payload changed');
  return transport;
}
