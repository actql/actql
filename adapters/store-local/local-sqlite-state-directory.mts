import {localSqliteFormat} from './local-sqlite-format.generated.mjs';

type DirectoryIdentity = Readonly<{device: bigint; inode: bigint}>;
type NativeMethod = (...args: unknown[]) => unknown;
type CloseOutcome = Readonly<{outcome?: unknown}> | undefined;

function fail(code: string): never {
  throw Object.assign(new Error(code), {code});
}

export function openLocalSqliteStateDirectory(native: unknown, installationRoot: string,
  original: DirectoryIdentity) {
  if (native === null || typeof native !== 'object') fail('LocalSqliteStateDirectoryUnavailable');
  const names = ['openFileRoot', 'openLockedFileDirectory', 'fileRootCurrent', 'fileRootClose'] as const;
  const methods = Object.fromEntries(names.map(name => [name,
    Object.getOwnPropertyDescriptor(native, name)?.value])) as Record<typeof names[number], unknown>;
  if (names.some(name => typeof methods[name] !== 'function')) fail('LocalSqliteStateDirectoryUnavailable');
  const call = (name: typeof names[number], ...args: unknown[]) =>
    Reflect.apply(methods[name] as NativeMethod, native, args);
  const identity = Object.freeze({device: original.device, inode: original.inode});
  let root: unknown, state: unknown, closing = false, closeFailed = false;
  let closeFailure: unknown, closeOutcome: CloseOutcome;

  const closeOne = (handle: unknown) => {
    // Once a physical close was attempted, an unknown acknowledgement stays
    // with this handle. A later close observes that same failure.
    try {
      closeOutcome = call('fileRootClose', handle) as CloseOutcome;
      if (closeOutcome?.outcome !== 'closed') fail('LocalSqliteStateDirectoryCloseUnknown');
    } catch (cause) {
      closeFailed = true;
      closeFailure = cause;
      throw cause;
    }
  };
  const close = (): true => {
    closing = true;
    if (closeFailed) throw closeFailure;
    if (state !== undefined) {closeOne(state); state = undefined;}
    if (root !== undefined) {closeOne(root); root = undefined;}
    return true;
  };
  const assertCurrent = (): void => {
    if (closing || state === undefined || call('fileRootCurrent', state) !== undefined)
      fail('LocalFileOriginalChanged');
  };
  try {
    root = call('openFileRoot', installationRoot);
    if (root === undefined || call('fileRootCurrent', root) !== undefined) fail('LocalFileOriginalChanged');
    state = call('openLockedFileDirectory', root, localSqliteFormat.storeLocation.stateDirectory,
      identity.device, identity.inode);
    assertCurrent();
    return Object.freeze({identity, assertCurrent, close});
  } catch (cause) {
    try {close();} catch (cleanupError) {
      const status = () => {
        void state; void root;
        return Object.freeze({pending: true, outcome: closeOutcome, cleanupError});
      };
      throw Object.assign(new Error('LocalSqliteStateDirectoryCleanupPending', {cause}), {
        code: 'LocalSqliteStateDirectoryCleanupPending', primaryFailure: cause, cleanupPending: true,
        cleanupHandle: Object.freeze({status, retry: status}),
      });
    }
    throw cause;
  }
}
