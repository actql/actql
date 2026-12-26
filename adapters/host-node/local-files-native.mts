// Normal shared native image selection for Files custody.
import {createRequire} from 'node:module';
import {existsSync} from 'node:fs';
import {readFile, readdir} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {nodeStartupFilePlatform} from '../../packages/client-wire/index.mjs';
import packageCustody from './initial-control-package-custody.cjs';
const require = createRequire(import.meta.url);

function unavailable(): never {
  throw Object.assign(new Error('LocalFilesNativeUnavailable'), {code: 'LocalFilesNativeUnavailable'});
}

// An ordinary single-platform build has one direct original. A joint release
// keeps each platform's complete closure under its own directory.
export async function readNodeLocalRuntime(packageDirectory = fileURLToPath(new URL('../../', import.meta.url))) {
  const root = join(packageDirectory, '_build/local-runtime');
  const platform = nodeStartupFilePlatform(process.platform, process.arch);
  if (!platform) unavailable();
  const entries = await readdir(root, {withFileTypes: true});
  const direct = entries.find(entry => entry.name === 'artifact.json');
  if (direct) {
    if (!direct.isFile() || entries.some(entry => entry.name === 'darwin-arm64' || entry.name === 'linux-x64-gnu')) {
      unavailable();
    }
  } else if (!entries.some(entry => entry.name === platform && entry.isDirectory())) unavailable();
  const runtime = direct ? root : join(root, platform);
  const artifact = await readFile(join(runtime, 'artifact.json'), 'utf8');
  if (JSON.parse(artifact)?.platform !== platform) unavailable();
  return {runtime, artifact};
}

export function localProjectFilesystem(): unknown {
  const verified = packageCustody.ordinaryLocalFilesNative();
  if (verified !== undefined) return verified;
  // Native delivery checks the installed addon against Node's ABI.
  const platform = nodeStartupFilePlatform(process.platform, process.arch);
  if (platform === 'darwin-arm64') {
    if (existsSync(new URL('../../_build/native/directory-darwin-arm64.node', import.meta.url))) {
      return require('../../_build/native/directory-darwin-arm64.node');
    }
    if (existsSync(new URL('../../packages/local-node/_build/native/directory-darwin-arm64.node', import.meta.url))) {
      return require('../../packages/local-node/_build/native/directory-darwin-arm64.node');
    }
  } else if (platform === 'darwin-x64') {
    if (existsSync(new URL('../../_build/native/directory-darwin-x64.node', import.meta.url))) {
      return require('../../_build/native/directory-darwin-x64.node');
    }
    if (existsSync(new URL('../../packages/local-node/_build/native/directory-darwin-x64.node', import.meta.url))) {
      return require('../../packages/local-node/_build/native/directory-darwin-x64.node');
    }
  }
  if (platform === 'linux-x64-gnu') {
    if (existsSync(new URL('../../_build/native/local-files-linux-x64.node', import.meta.url))) {
      return require('../../_build/native/local-files-linux-x64.node');
    }
    if (existsSync(new URL('../../packages/local-node/_build/native/local-files-linux-x64.node', import.meta.url))) {
      return require('../../packages/local-node/_build/native/local-files-linux-x64.node');
    }
  }
  unavailable();
}

export function openLocalAdvisoryLock(path: string, directory: boolean, shared: boolean): number {
  const native = localProjectFilesystem() as Readonly<{
    openAdvisoryLock(path: string, directory: boolean, shared: boolean): number;
  }>;
  return native.openAdvisoryLock(path, directory, shared);
}

type PublicationDirectories = Readonly<{
  openLockedFileRoot(root: string): object;
  fileRootCurrent(handle: object): void;
  fileRootClose(handle: object): {outcome: string};
}>;

function publicationDirectoryFailure(code: string, cause?: unknown) {
  return Object.assign(new Error(code, {cause}), {code});
}

export function lockPublicationStoreDirectory(root: string) {
  let native: PublicationDirectories;
  let directory: object;
  try {
    native = localProjectFilesystem() as PublicationDirectories;
    directory = native.openLockedFileRoot(root);
  } catch (cause) {
    throw publicationDirectoryFailure('PublicationStoreLeaseUnavailable', cause);
  }
  let closed = false;
  const close = () => {
    if (!closed) {
      const outcome = native.fileRootClose(directory);
      if (outcome.outcome !== 'closed') {
        throw publicationDirectoryFailure('PublicationStoreLeaseCleanupPending', outcome);
      }
      closed = true;
    }
    return true;
  };
  try {
    native.fileRootCurrent(directory);
  } catch (cause) {
    const code = (cause as {code?: unknown} | null)?.code;
    const primary = publicationDirectoryFailure(code === 'LocalSqliteStateDirectoryBusy'
      ? 'PublicationStoreBusy' : 'PublicationStoreLeaseUnavailable', cause);
    try {close();}
    catch (cleanupError) {
      const status = () => Object.freeze({pending: !closed});
      throw Object.assign(publicationDirectoryFailure('PublicationStoreLeaseCleanupPending', primary), {
        cleanupPending: true, primaryFailure: primary, cleanupError,
        cleanupHandle: Object.freeze({status, retry() {close(); return status();}}),
      });
    }
    throw primary;
  }
  return close;
}
