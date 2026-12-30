// Public installation data, not an execution, credential or read authority.
// The Native adoption/Account/Policy owners still admit the selected originals.
import assert from 'node:assert/strict';
import {createHash, randomBytes} from 'node:crypto';
import {constants, closeSync, fstatSync, lstatSync, openSync, readSync} from 'node:fs';
import {join} from 'node:path';
import {instantiate} from './startup-platform.generated.mjs';

import type {BinaryLike} from 'node:crypto';

// The generated startup policy is pure. Node supplies the same physical hash
// seed used by the bounded object-key admission in the shared manifest codec.
const {firstUnsupportedNativeLibraryAbi, nativeLibraryAbiKey, nativeLocalRuntimeManifestRefusal,
  nativeRuntimeHttpLibraryName, nativeRuntimeSystemDependency, nativeExecutableAbiAvailable,
  nativeLauncherPlatform, nativeProjectInitNamedTemplate, nativeProjectInitSupportWire,
  nativeSelectProjectInitTemplate} = instantiate({hashSeed: randomBytes(4).readInt32LE(0)});
export {nativeExecutableAbiAvailable, nativeLauncherPlatform, nativeProjectInitNamedTemplate,
  nativeProjectInitSupportWire, nativeSelectProjectInitTemplate};

type Member = {path: string; bytes: number; sha256: string};
// Unchecked installation DATA; the closed checks below remain authoritative.
type LocalManifest = {sourceSha: string; platform: string;
  libraries: (Member & {role: string; license: string; dependencies: string[]; abi: Record<string, string>})[];
  assets: (Member & {role: string})[]; licenses: Member[]};
type Expected = {sourceSha: string; platform: string};
type InstalledOptions = {root: string; expected: Expected & {localRuntimeSha256: string}; metadata: Member};
type PlatformFacts = {macOS?: unknown; glibc?: unknown};

export const LOCAL_RUNTIME_MAX_BYTES = 64 * 1024 * 1024;
const MANIFEST_MAX_BYTES = 65536;
const DATA_MAX_BYTES = 65536;
const LICENSE_MAX_BYTES = 1024 * 1024;
export function nativeRemoteHttpLibraryName(platform: string) {
  const name = nativeRuntimeHttpLibraryName(platform, false);
  assert(name);
  return name;
}

export function nativeRemoteHttpSystemDependency(platform: string, name: string) {
  return nativeRuntimeSystemDependency(platform, name, true);
}

export function nativeModelHttpLibraryName(platform: string) {
  const name = nativeRuntimeHttpLibraryName(platform, true);
  assert(name);
  return name;
}

export const localRuntimeHash = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
const exact = (value: unknown, keys: readonly string[]) => {
  assert(value && typeof value === 'object' && !Array.isArray(value));
  assert.deepEqual(Object.keys(value).sort(), [...keys].sort());
};
const digest = (value: unknown) => assert.equal(typeof value === 'string' && /^[a-f0-9]{64}$/u.test(value), true);
const filename = (value: unknown) => typeof value === 'string' && /^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$/u.test(value);
const boundedRead = (descriptor: number, size: number) => {
  const bytes = Buffer.alloc(size + 1);
  let position = 0;
  while (position < bytes.length) {
    const count = readSync(descriptor, bytes, position, bytes.length - position, null);
    if (count === 0) break;
    position += count;
  }
  assert.equal(position, size);
  return bytes.subarray(0, size);
};

export function admitLocalLibraryBytes(bytes: Buffer, platform: string) {
  assert(bytes.length >= 32);
  if (platform === 'darwin-arm64') {
    assert.equal(bytes.readUInt32LE(0), 0xfeedfacf);
    assert.equal(bytes.readUInt32LE(4), 0x0100000c);
    assert.equal(bytes.readUInt32LE(12), 6);
  } else {
    assert.equal(platform, 'linux-x64-gnu');
    assert.equal(bytes.subarray(0, 4).toString('hex'), '7f454c46');
    assert.equal(bytes[4], 2); assert.equal(bytes[5], 1);
    assert.equal(bytes.readUInt16LE(18), 62);
    assert.equal(bytes.readUInt16LE(16), 3);
  }
  // A matching header is necessary, not ABI or execution acceptance.
}

// Build-time callers supply plain manifest data. Observe own data descriptors
// without invoking getters or a toJSON override. Installed files use raw text.
function boundedManifestWire(value: LocalManifest) {
  let remainingNodes = 8192, remainingText = MANIFEST_MAX_BYTES;
  const text = (item: string) => {
    remainingText -= item.length;
    assert(remainingText >= 0);
    return item;
  };
  function property(owner: object, key: string, depth: number): unknown {
    const descriptor = Object.getOwnPropertyDescriptor(owner, key);
    assert(descriptor && Object.hasOwn(descriptor, 'value'));
    return read(descriptor.value, depth + 1);
  }
  function read(item: unknown, depth: number): unknown {
    assert(--remainingNodes >= 0 && depth <= 64);
    if (typeof item === 'string') return text(item);
    if (typeof item === 'number') { assert(Number.isSafeInteger(item)); return item; }
    if (item === null || typeof item === 'boolean') return item;
    assert(item && typeof item === 'object');
    if (Array.isArray(item)) {
      assert(item.length <= remainingNodes && Object.keys(item).length === item.length);
      return Array.from({length: item.length}, (_, index) => property(item, String(index), depth));
    }
    const keys = Object.keys(item);
    assert(keys.length <= remainingNodes);
    return Object.fromEntries(keys.map(key => [text(key), property(item, key, depth)]));
  }
  return JSON.stringify(read(value, 0));
}

export function validateLocalRuntimeManifest(value: LocalManifest, {sourceSha, platform}: Expected) {
  const issue = nativeLocalRuntimeManifestRefusal(boundedManifestWire(value), sourceSha, platform);
  assert(issue === undefined,
    issue === 'RuntimeHttpMemberRole' ? 'HTTP member requires its original role' : 'Invalid Local runtime manifest');
  return value;
}

export function readLocalRuntimeMember(root: string, item: Member, maxBytes: number) {
  // Each manifest path has one fixed directory and one closed file name.
  // Reject directory/file symlinks rather than following a dependency elsewhere.
  const [directory, name] = item.path.split('/');
  assert(filename(name) && ['lib', 'data', 'licenses'].includes(directory));
  assert.equal(item.path, `${directory}/${name}`);
  assert(Number.isSafeInteger(item.bytes) && item.bytes > 0 && item.bytes <= maxBytes);
  const parent = lstatSync(join(root, directory));
  assert(parent.isDirectory() && !parent.isSymbolicLink());
  const path = join(root, item.path);
  const before = lstatSync(path);
  assert(before.isFile() && !before.isSymbolicLink() && before.size === item.bytes);
  const descriptor = openSync(path, constants.O_RDONLY | constants.O_NOFOLLOW);
  try {
    const opened = fstatSync(descriptor);
    assert(opened.isFile() && opened.dev === before.dev && opened.ino === before.ino && opened.size === item.bytes);
    const bytes = boundedRead(descriptor, item.bytes);
    const after = fstatSync(descriptor), named = lstatSync(path);
    assert(after.dev === opened.dev && after.ino === opened.ino && after.size === opened.size &&
      after.mtimeMs === opened.mtimeMs && after.ctimeMs === opened.ctimeMs);
    assert(named.isFile() && !named.isSymbolicLink() && named.dev === opened.dev && named.ino === opened.ino);
    assert.equal(bytes.length, item.bytes); assert.equal(localRuntimeHash(bytes), item.sha256);
    return bytes;
  } finally { closeSync(descriptor); }
}

export function admitLocalRuntimePlatform(manifest: LocalManifest, {macOS, glibc}: PlatformFacts) {
  const key = nativeLibraryAbiKey(manifest.platform);
  const actual = key === 'minimumMacOS' ? macOS : glibc;
  const index = firstUnsupportedNativeLibraryAbi(actual, manifest.libraries.length,
    item => manifest.libraries[item].abi[key]);
  if (index >= 0) {
    const library = manifest.libraries[index];
    throw Object.assign(
      Error(`Unsupported Local runtime platform; bundled ${library.role} requires ${key} ${library.abi[key]}.`), {exitCode: 64});
  }
}

function readInstalledLocalRuntimeManifest({root, expected, metadata}: InstalledOptions) {
  try {
    const directory = lstatSync(root);
    assert(directory.isDirectory() && !directory.isSymbolicLink());
    exact(metadata, ['path', 'bytes', 'sha256']);
    assert.equal(metadata.path, 'local-runtime.json'); digest(metadata.sha256);
    assert.equal(metadata.sha256, expected.localRuntimeSha256);
    assert(Number.isSafeInteger(metadata.bytes) && metadata.bytes > 0 && metadata.bytes <= MANIFEST_MAX_BYTES);
    const path = join(root, metadata.path), stat = lstatSync(path);
    assert(stat.isFile() && !stat.isSymbolicLink() && stat.size === metadata.bytes);
    const descriptor = openSync(path, constants.O_RDONLY | constants.O_NOFOLLOW);
    let bytes;
    try {
      const opened = fstatSync(descriptor);
      assert(opened.isFile() && opened.dev === stat.dev && opened.ino === stat.ino && opened.size === metadata.bytes);
      bytes = boundedRead(descriptor, metadata.bytes);
      const after = fstatSync(descriptor), named = lstatSync(path);
      assert(after.size === opened.size && after.mtimeMs === opened.mtimeMs && after.ctimeMs === opened.ctimeMs);
      assert(named.isFile() && !named.isSymbolicLink() && named.dev === opened.dev && named.ino === opened.ino);
    } finally { closeSync(descriptor); }
    assert.equal(bytes.length, metadata.bytes); assert.equal(localRuntimeHash(bytes), metadata.sha256);
    const wire = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(bytes);
    assert(nativeLocalRuntimeManifestRefusal(wire, expected.sourceSha, expected.platform) === undefined);
    return JSON.parse(wire) as LocalManifest;
  } catch {
    throw Object.assign(Error('Native Local runtime identity or dependency mismatch; reinstall the fixed package cohort.'), {exitCode: 65});
  }
}

export function admitInstalledLocalRuntime({root, expected, metadata}: InstalledOptions) {
  try {
    const manifest = readInstalledLocalRuntimeManifest({root, expected, metadata});
    for (const item of manifest.libraries) {
      admitLocalLibraryBytes(readLocalRuntimeMember(root, item, LOCAL_RUNTIME_MAX_BYTES), expected.platform);
    }
    for (const item of manifest.assets) readLocalRuntimeMember(root, item, DATA_MAX_BYTES);
    for (const item of manifest.licenses) {
      const text = readLocalRuntimeMember(root, item, LICENSE_MAX_BYTES).toString('utf8');
      assert(text.trim().length > 0);
    }
    return manifest;
  } catch {
    throw Object.assign(Error('Native Local runtime identity or dependency mismatch; reinstall the fixed package cohort.'), {exitCode: 65});
  }
}

// The launcher selects bounded installation metadata and the required OS ABI.
// Native verifies each physical member before loading it and retains its actual
// file lifetime. Selection is neither physical admission nor permission.
export function installedLocalRuntimeEnvironment({root, expected, metadata, platformFacts, environment}: InstalledOptions & {platformFacts: PlatformFacts; environment: NodeJS.ProcessEnv}) {
  const manifest = readInstalledLocalRuntimeManifest({root, expected, metadata});
  admitLocalRuntimePlatform(manifest, platformFacts);
  const result = {...environment};
  result.ACTQL_NATIVE_LOCAL_RUNTIME = JSON.stringify({
    root, sourceSha: manifest.sourceSha, platform: manifest.platform,
    manifestSha256: metadata.sha256,
  });
  return result;
}
