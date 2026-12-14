// Normal shared native image selection for Files custody.
import {createRequire} from 'node:module';
import {existsSync} from 'node:fs';
import {nodeStartupFilePlatform} from '../../packages/client-wire/index.mjs';
import packageCustody from './initial-control-package-custody.cjs';
const require = createRequire(import.meta.url);
const selectedStartup = process.execArgv.some(value => value === '@actql/node/selected-infer-startup' ||
  value === '@actql/local-node/selected-infer-startup');
const selectedFiles = selectedStartup ? Object.getOwnPropertyDescriptor(
  require('./infer-trusted-node-preload.cjs'), 'selectedLocalFilesNative')?.value as (() => object) | undefined : undefined;

export function localProjectFilesystem(): unknown {
  if (selectedStartup) {
    if (selectedFiles === undefined) {
      throw Object.assign(new Error('LocalFilesNativeUnavailable'), {code: 'LocalFilesNativeUnavailable'});
    }
    return selectedFiles();
  }
  const verified = packageCustody.ordinaryLocalFilesNative();
  if (verified !== undefined) return verified;
  // Normal native delivery and Node's ABI checks, not a selected-preload image
  // recipe. Load failure stays a supported-backend gap; it never selects a
  // weaker pathname reader or another installation's resource original.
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
  throw Object.assign(new Error('LocalFilesNativeUnavailable'), {code: 'LocalFilesNativeUnavailable'});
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
