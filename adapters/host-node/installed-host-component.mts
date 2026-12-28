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
  projectFileStoreTiming?: (point: string, edge: string) => void;
}): unknown}>;
let installedHostModule: ReturnType<typeof loadInstalledHostComponent<InstantiableHost>> | undefined;

function projectFileStoreTimingRecorder() {
  const startedAt = performance.now();
  let lastReport = startedAt;
  const points = new Map<string, {
    starts: number; returns: number; totalMs: number; open: number[];
  }>();
  return (point: string, edge: string) => {
    const now = performance.now();
    if (edge !== 'mark') {
      let stats = points.get(point);
      if (!stats) {
        stats = {starts: 0, returns: 0, totalMs: 0, open: []};
        points.set(point, stats);
      }
      if (edge === 'begin') {
        stats.starts++;
        stats.open.push(now);
      } else {
        const start = stats.open.pop();
        if (start !== undefined) {
          stats.returns++;
          stats.totalMs += now - start;
        }
      }
    }
    if (edge !== 'mark' && now - lastReport < 1000) return;
    lastReport = now;
    const counts = Object.fromEntries(Array.from(points, ([name, stats]) => [name, {
      starts: stats.starts,
      returns: stats.returns,
      totalMs: Math.round(stats.totalMs),
      oldestOpenMs: stats.open.length ? Math.round(now - stats.open[0]) : 0,
    }]));
    const record = {diagnostic: 'project_file_store_timing', point, edge,
      elapsedMs: Math.round(now - startedAt), counts};
    try { writeSync(2, JSON.stringify(record) + '\n'); } catch { /* Test diagnostic only. */ }
  };
}

// Every original gets the same staged component and its own physical seed.
export async function instantiateInstalledNodeHost<Host>() {
  const {module, componentCid, assertCurrent, saveCache} = await (installedHostModule ??= loadInstalledHostComponent<InstantiableHost>());
  assertCurrent?.();
  const projectFileSourceFailure = process.env.ACTQL_TEST_PROJECT_FILE_SOURCE_FAILURE === '1'
    ? (wire: string) => { try { writeSync(2, wire + '\n'); } catch { /* Test diagnostic only. */ } }
    : undefined;
  const projectFileStoreTiming = process.env.ACTQL_TEST_PROJECT_FILE_STORE_TIMING === '1'
    ? projectFileStoreTimingRecorder() : undefined;
  return {host: module.instantiate({
    hashSeed: randomBytes(4).readInt32LE(), projectFileSourceFailure, projectFileStoreTiming,
  }) as Host, componentCid, saveCache};
}
