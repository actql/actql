import {createHash, randomBytes} from 'node:crypto';
import {closeSync, constants, fstatSync, lstatSync, openSync, readFileSync, renameSync, unlinkSync, writeFileSync, writeSync}
  from 'node:fs';
import {getCompileCacheDir} from 'node:module';
import {dirname, join} from 'node:path';
import {Script} from 'node:vm';
import {nodeCompileCacheAllowed} from './compile-cache.mjs';
import packageCustody from './initial-control-package-custody.cjs';

const digest = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
// Use the same local-user trust boundary as Node's compile cache. The two
// hashes detect accidental corruption and mix-ups, not a hostile owner.
function ownCacheDirectory(path: string) {
  const info = lstatSync(path);
  return info.isDirectory() && info.uid === process.getuid?.() && (info.mode & 0o022) === 0;
}

function readCachedData(path: string, componentCid: string) {
  const fd = openSync(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
  try {
    const info = fstatSync(fd);
    if (!info.isFile() || info.uid !== process.getuid?.() || (info.mode & 0o077) !== 0 || info.nlink !== 1) {
      return;
    }
    const file = readFileSync(fd);
    const size = componentCid.length + 64;
    const body = file.subarray(size);
    if (body.length && file.toString('latin1', 0, size) === componentCid + digest(body)) return body;
  } finally {
    closeSync(fd);
  }
}

export async function loadInstalledHostComponent<Runtime>() {
  const original = packageCustody.ordinaryInstalledHostComponent();
  if (original !== undefined) {
    return {module: original.module as Runtime, componentCid: original.componentCid, assertCurrent: original.assertCurrent};
  }
  const entry = new URL('../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
    import.meta.url);
  const bytes = readFileSync(entry);
  const id = digest(bytes), componentCid = 'sha256:' + id;
  const source = bytes.toString('utf8');
  // The generated export has a short local name. Reject an unexpected trailer.
  const tail = source.slice(-256);
  const end = /;export\{([\w$]+) as instantiate\};\s*$/.exec(tail);
  if (!end) throw new Error('UnexpectedSharedHostExport');
  const code = '"use strict";(()=>{' + source.slice(0, source.length - tail.length + end.index) +
    ';return ' + end[1] + ';})()';
  let path: string | undefined, cachedData: Buffer | undefined;
  try {
    const dir = nodeCompileCacheAllowed() ? getCompileCacheDir() : undefined;
    if (dir && ownCacheDirectory(dir)) {
      path = join(dir, `actql-1-${process.version}-${process.arch}-${id}`);
      cachedData = readCachedData(path, componentCid);
    }
  } catch { /* Optional cache miss. */ }
  const script = new Script(code, {filename: entry.href, cachedData});
  const instantiate = script.runInThisContext();
  let pending = path && (!cachedData || script.cachedDataRejected) ? script : undefined;
  function saveCache() {
    if (!pending || !path) return;
    const compiled = pending;
    pending = undefined;
    let temporary: string | undefined;
    try {
      if (!ownCacheDirectory(dirname(path))) return;
      const data = compiled.createCachedData();
      const tmp = path + '.' + randomBytes(12).toString('hex');
      const fd = openSync(tmp, 'wx', 0o600);
      temporary = tmp;
      try {
        writeFileSync(fd, Buffer.concat([Buffer.from(componentCid + digest(data)), data]));
      } finally {
        closeSync(fd);
      }
      renameSync(tmp, path);
    } catch {
      if (temporary) try { unlinkSync(temporary); } catch { /* Best effort. */ }
    }
  }
  return {module: {instantiate} as Runtime, componentCid, saveCache};
}

type InstantiableHost = Readonly<{instantiate(inputs: {
  hashSeed: number;
  projectFileSourceFailure?: (wire: string) => void;
}): unknown}>;
let installedHostModule: ReturnType<typeof loadInstalledHostComponent<InstantiableHost>> | undefined;

// Every original gets the same staged component and its own physical seed.
export async function instantiateInstalledNodeHost<Host>() {
  const {module, componentCid, assertCurrent, saveCache} = await (installedHostModule ??= loadInstalledHostComponent<InstantiableHost>());
  assertCurrent?.();
  const projectFileSourceFailure = process.env.ACTQL_TEST_PROJECT_FILE_SOURCE_FAILURE === '1'
    ? (wire: string) => { try { writeSync(2, wire + '\n'); } catch { /* Test diagnostic only. */ } }
    : undefined;
  return {host: module.instantiate({
    hashSeed: randomBytes(4).readInt32LE(), projectFileSourceFailure,
  }) as Host, componentCid, saveCache};
}
