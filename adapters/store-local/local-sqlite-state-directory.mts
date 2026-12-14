import {closeRootFile, publishRootFile, writeRootFileBytes, type RootFileWriterRuntime} from '../connectors/local/site/root-filesystem-write.mjs';
import {localSqliteFormat, localSqlitePublicationFormat} from './local-sqlite-format.generated.mjs';
import {randomUUID} from 'node:crypto';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type DirectoryIdentity = Readonly<{device: bigint; inode: bigint}>;
type NativeMethod = (...args: unknown[]) => unknown;
type CloseOutcome = Readonly<{outcome?: unknown}> | undefined;
export const localSqliteStartupFileNames = Object.freeze(['account.json', 'initialization.json',
  'configuration-custody.json', 'journal-custody.json', 'journal-initializing.json'] as const);
type StartupFileName = typeof localSqliteStartupFileNames[number];
export const localSqliteProjectSourceFileNames = Object.freeze(['account.json', 'compute.json', 'environment.json', 'result-policy.json',
  'retention-policy.json', 'retention.json', 'run-policy-profile.json', 'sdk-read.json', 'store.json'] as const);
type SourceFileName = typeof localSqliteProjectSourceFileNames[number];
const metadataFields = ['dev', 'ino', 'size', 'links', 'modifiedSeconds', 'modifiedNanos',
  'changedSeconds', 'changedNanos'] as const;
type Metadata = Readonly<Record<typeof metadataFields[number], bigint>>;
type StartupFile = Readonly<{body: Buffer; identity: DirectoryIdentity & {size: bigint}}>;
export type LocalSqliteStartupFiles = Readonly<{
  parentIdentity(): DirectoryIdentity;
  read(name: StartupFileName, maxBytes: number): StartupFile;
  create(name: StartupFileName, body: Uint8Array): StartupFile;
}>;
export type LocalSqliteProjectSourceFiles = Readonly<{
  identity(): DirectoryIdentity;
  resultsIdentity(): DirectoryIdentity;
  read(name: SourceFileName, maxBytes: number, reserve?: (bytes: number) => void): StartupFile;
}>;
type LocalSqliteProjectSourceBootstrap = LocalSqliteProjectSourceFiles & Readonly<{
  create(name: SourceFileName, body: Uint8Array): StartupFile;
  createCurrentAccount(body: Uint8Array): StartupFile;
}>;

function fail(code: string): never {
  throw Object.assign(new Error(code), {code});
}

export function openLocalSqliteStateDirectory(moon: RootFileWriterRuntime, native: unknown, installationRoot: string,
  original: DirectoryIdentity) {
  if (native === null || typeof native !== 'object') fail('LocalSqliteStateDirectoryUnavailable');
  const names = ['openFileRoot', 'openLockedFileDirectory', 'fileRootCurrent', 'fileRootClose', 'withFileRootCleanup'] as const;
  const methods = Object.fromEntries(names.map(name => [name,
    Object.getOwnPropertyDescriptor(native, name)?.value])) as Record<typeof names[number], unknown>;
  if (names.some(name => typeof methods[name] !== 'function')) fail('LocalSqliteStateDirectoryUnavailable');
  const call = (name: typeof names[number], ...args: unknown[]) =>
    Reflect.apply(methods[name] as NativeMethod, native, args);
  const identity = Object.freeze({device: original.device, inode: original.inode});
  let root: unknown, state: unknown, source: unknown, closing = false, closeFailed = false;
  let file: unknown, results: unknown, account: unknown, lending = false;
  let closeFailure: unknown, closeOutcome: CloseOutcome;

  const closeOne = (handle: unknown) => {
    // Once a physical close was attempted, an unknown acknowledgement stays
    // with this handle. A later close observes that same failure.
    try {
      closeOutcome = closeRootFile(moon,
        cleanup => call('withFileRootCleanup', handle, cleanup),
        () => call('fileRootClose', handle)) as CloseOutcome;
      if (closeOutcome?.outcome !== 'closed') fail('LocalSqliteStateDirectoryCloseUnknown');
    } catch (cause) {
      closeFailed = true;
      closeFailure = cause;
      throw cause;
    }
  };
  const close = (): true => {
    if (lending) fail('LocalSqliteStateDirectoryScopeActive');
    closing = true;
    if (closeFailed) throw closeFailure;
    if (file !== undefined || source !== undefined || results !== undefined || account !== undefined) fail('LocalSqliteStateDirectoryCloseUnknown');
    if (state !== undefined) {closeOne(state); state = undefined;}
    if (root !== undefined) {closeOne(root); root = undefined;}
    return true;
  };
  const assertCurrent = (): void => {
    if (closing || state === undefined || call('fileRootCurrent', state) !== undefined)
      fail('LocalFileOriginalChanged');
  };
  function withFileScope<Data extends SynchronousRuntimeData>(
    selected: {kind: 'state'; fresh: boolean; use(files: LocalSqliteStartupFiles): Data} |
      {kind: 'project-source'; use(files: LocalSqliteProjectSourceFiles): Data} |
      {kind: 'first-project-source'; use(files: LocalSqliteProjectSourceBootstrap): Data},
  ): Data {
    assertCurrent();
    if (lending || file !== undefined || source !== undefined || results !== undefined || account !== undefined || closeFailed) fail('LocalSqliteStateDirectoryScopeActive');
    const operations = ['openFileDirectory', 'openRootFile', 'fileRootStat', 'fileRootRead',
      'openRootFileWriter', 'openStateSourceFileWriter', 'withFileRootWriter', 'withFileRootPublication',
      'createPayloadArea', 'syncPayloadArea'] as const;
    const originals = Object.fromEntries(operations.map(name =>
      [name, Object.getOwnPropertyDescriptor(native, name)?.value])) as Record<typeof operations[number], unknown>;
    const perform = (name: typeof operations[number], ...args: unknown[]) => {
      const method = originals[name];
      if (typeof method !== 'function') fail('LocalSqliteStateFileUnavailable');
      return Reflect.apply(method, native, args);
    };
    let active = true;
    const current = () => {
      if (!active || closeFailed) fail('LocalSqliteStateDirectoryScopeUnavailable');
      assertCurrent();
      if ((source !== undefined && call('fileRootCurrent', source) !== undefined) ||
          (results !== undefined && call('fileRootCurrent', results) !== undefined) ||
          (account !== undefined && call('fileRootCurrent', account) !== undefined)) {
        fail('LocalFileOriginalChanged');
      }
    };
    const metadata = (original: unknown): Metadata => {
      const value = perform('fileRootStat', original) as Metadata | null;
      if (value === null || typeof value !== 'object' ||
          metadataFields.some(name => typeof value[name] !== 'bigint') || value.size < 0n) {
        return fail('LocalSqliteStateFileUnavailable');
      }
      return value;
    };
    function withFile<Output>(open: () => unknown, useFile: () => Output): Output {
      current();
      if (file !== undefined) fail('LocalSqliteStateFileUnavailable');
      try {
        file = open();
        if (call('fileRootCurrent', file) !== undefined) fail('LocalSqliteStateFileUnavailable');
        const result = useFile();
        current();
        closeOne(file);
        file = undefined;
        return result;
      } catch (cause) {
        if (file !== undefined && !closeFailed) {
          try {closeOne(file); file = undefined;} catch { /* Preserve the first failure and the same child. */ }
        }
        throw cause;
      }
    }
    function readOpenedFile(maxBytes: number, reserve?: (bytes: number) => void): StartupFile {
      const before = metadata(file);
      if (before.links !== 1n || before.size === 0n || before.size > BigInt(maxBytes)) fail('LocalSqliteStateFileUnavailable');
      const size = Number(before.size);
      reserve?.(size);
      const body = Buffer.allocUnsafe(size);
      for (let offset = 0; offset < body.length;) {
        current();
        const requested = Math.min(65536, body.length - offset);
        const chunk = perform('fileRootRead', file, offset, requested);
        if (!Buffer.isBuffer(chunk) || chunk.length === 0 || chunk.length > requested) fail('LocalSqliteStateFileChanged');
        chunk.copy(body, offset);
        offset += chunk.length;
      }
      const after = metadata(file);
      if (metadataFields.some(field => before[field] !== after[field])) fail('LocalSqliteStateFileChanged');
      return Object.freeze({body, identity: Object.freeze({device: before.dev, inode: before.ino, size: before.size})});
    }
    function directoryIdentity(handle: unknown): DirectoryIdentity {
      current();
      const {dev, ino} = metadata(handle);
      current();
      return Object.freeze({device: dev, inode: ino});
    }
    function read(directory: unknown, name: string, maxBytes: number, reserve?: (bytes: number) => void): StartupFile {
      if (!Number.isSafeInteger(maxBytes) || maxBytes < 1 || maxBytes > 2147483647)
        return fail('LocalSqliteStateFileUnavailable');
      return withFile(() => perform('openRootFile', directory, name), () => readOpenedFile(maxBytes, reserve));
    }
    function create(openWriter: (maximum: number) => unknown, body: Uint8Array): StartupFile {
      current();
      if (!(body instanceof Uint8Array) || body.byteLength < 1 || body.byteLength > 2147483647) {
        return fail('LocalSqliteStateFileUnavailable');
      }
      const bytes = Buffer.from(body);
      return withFile(() => openWriter(bytes.byteLength), () => {
        writeRootFileBytes(moon, bytes, 65536, current, (chunk, write) =>
          perform('withFileRootWriter', file, chunk, write));
        current();
        publishRootFile(moon, false, publish => perform('withFileRootPublication', file, publish));
        const saved = readOpenedFile(bytes.byteLength);
        if (!saved.body.equals(bytes)) return fail('LocalSqliteStateFileChanged');
        return saved;
      });
    }
    const files: LocalSqliteStartupFiles = Object.freeze({
      parentIdentity() {return directoryIdentity(root);},
      read(name, maxBytes) {
        if (!localSqliteStartupFileNames.includes(name)) return fail('LocalSqliteStateFileUnavailable');
        return read(state, name, maxBytes);
      },
      create(name, body) {
        if (selected.kind !== 'state' || !selected.fresh || !localSqliteStartupFileNames.includes(name)) {
          return fail('LocalSqliteStateFileUnavailable');
        }
        return create(maximum => perform('openRootFileWriter', state, '.journal-' + randomUUID(), name,
          maximum), body);
      },
    });
    function useOriginal(): Data {
      if (selected.kind === 'state') return selected.use(files);
      const resultsName = localSqlitePublicationFormat.storeLocation.resultsDirectory;
      if (selected.kind === 'first-project-source') {
        source = perform('createPayloadArea', root, 'source');
        if (source === undefined || perform('syncPayloadArea', source) !== undefined)
          return fail('LocalSqliteStateFileUnavailable');
        results = perform('createPayloadArea', root, resultsName);
        if (results === undefined || perform('syncPayloadArea', results) !== undefined)
          return fail('LocalSqliteStateFileUnavailable');
      } else {
        source = perform('openFileDirectory', root, 'source', localSqliteProjectSourceFileNames.length);
        results = perform('openFileDirectory', root, resultsName, 1);
      }
      if (source === undefined || results === undefined) return fail('LocalSqliteStateFileUnavailable');
      current();
      const original: LocalSqliteProjectSourceFiles = Object.freeze({
        identity() {return directoryIdentity(source);},
        resultsIdentity() {return directoryIdentity(results);},
        read(name: SourceFileName, maxBytes: number, reserve?: (bytes: number) => void) {
          if (!localSqliteProjectSourceFileNames.includes(name)) return fail('LocalSqliteStateFileUnavailable');
          return read(source, name, maxBytes, reserve);
        },
      });
      if (selected.kind === 'project-source') return selected.use(original);
      return selected.use(Object.freeze({...original,
        createCurrentAccount(body: Uint8Array) {
          current();
          if (account !== undefined) return fail('LocalSqliteStateFileUnavailable');
          account = perform('createPayloadArea', root, 'account');
          if (account === undefined || perform('syncPayloadArea', account) !== undefined)
            return fail('LocalSqliteStateFileUnavailable');
          return create(maximum => perform('openStateSourceFileWriter', account, '.account-' + randomUUID(),
            'account.json', maximum, state), body);
        },
        create(name: SourceFileName, body: Uint8Array) {
          if (!localSqliteProjectSourceFileNames.includes(name)) return fail('LocalSqliteStateFileUnavailable');
          return create(maximum => perform('openStateSourceFileWriter', source, '.source-' + randomUUID(), name,
            maximum, state), body);
        },
      }));
    }
    function closeChildren() {
      if (account !== undefined) {closeOne(account); account = undefined;}
      if (results !== undefined) {closeOne(results); results = undefined;}
      if (source !== undefined) {closeOne(source); source = undefined;}
    }
    lending = true;
    try {
      const result = useOriginal();
      if (result !== null && (typeof result === 'object' || typeof result === 'function') &&
          Reflect.has(result, 'then')) fail('LocalSqliteStateDirectoryScopeMustBeSynchronous');
      current();
      closeChildren();
      return result;
    } catch (primary) {
      if (!closeFailed && file === undefined) {
        try {closeChildren();} catch { /* The first failure and its child stay owned. */ }
      }
      throw primary;
    } finally {
      active = false;
      lending = false;
    }
  }
  function withStartupFiles<Data extends SynchronousRuntimeData>(
    fresh: boolean, use: (files: LocalSqliteStartupFiles) => Data,
  ): Data {
    return withFileScope({kind: 'state', fresh, use});
  }
  function withProjectSourceFiles<Data extends SynchronousRuntimeData>(
    use: (files: LocalSqliteProjectSourceFiles) => Data,
  ): Data {
    return withFileScope({kind: 'project-source', use});
  }
  function withProjectSourceBootstrap<Data extends SynchronousRuntimeData>(
    use: (files: LocalSqliteProjectSourceBootstrap) => Data,
  ): Data {
    return withFileScope({kind: 'first-project-source', use});
  }
  try {
    root = call('openFileRoot', installationRoot);
    if (root === undefined || call('fileRootCurrent', root) !== undefined) fail('LocalFileOriginalChanged');
    state = call('openLockedFileDirectory', root, localSqliteFormat.storeLocation.stateDirectory,
      identity.device, identity.inode);
    assertCurrent();
    return Object.freeze({identity, assertCurrent, withStartupFiles, withProjectSourceFiles, withProjectSourceBootstrap, close});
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
