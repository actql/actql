import {writeRootFileBytes, stageRootPayloadFile, stopRootPayloadFile, sealRootPayloadFile, type RootPayloadWriterRuntime} from './root-filesystem-write.mjs';
import {openLocalFileRoot, physicalReadChild, type RootFileReaderRuntime} from './root-filesystem.mjs';

type Identity = Readonly<{device: bigint; inode: bigint}>;
type Native = Readonly<{
  openFileRoot(path: string): unknown;
  fileRootStat(original: unknown): unknown;
  createPayloadArea(root: unknown, name: string): unknown;
  syncPayloadArea(area: unknown): unknown;
  openPayloadAreaFile(area: unknown, name: string, maxBytes: number): unknown;
  syncPayloadAreaFile(file: unknown): unknown;
  withFileRootWriter(file: unknown, chunk: Buffer, write: (loan: unknown) => void): unknown;
  withPrivatePayloadFileWriter(file: unknown, chunk: Buffer, write: (loan: unknown) => void): unknown;
  withPayloadFileStaging(file: unknown, root: unknown, name: string, use: (loan: unknown) => string): unknown;
  withCompletedPayloadFileStaging(file: unknown, root: unknown, name: string, use: (loan: unknown) => string): unknown;
  withPayloadFileStop(file: unknown, use: (loan: unknown) => string): unknown;
  withPayloadFilePublication(file: unknown, root: unknown, name: string, use: (loan: unknown) => string): unknown;
  fileRootClose(original: unknown): unknown;
}>;
type Slot = {original: unknown; state: 'open' | 'closed' | 'unknown'};

function fail(code = 'LocalPublicationPayloadAreaChanged'): never {
  throw Object.assign(new Error(code), {code});
}

// Physical only. The caller supplies the Common-selected name and retains
// this owner from before acquisition through close.
export function prepareLocalPayloadArea(moon: RootPayloadWriterRuntime & RootFileReaderRuntime, native: unknown, path: string, managed: Identity, name: string,
  assertCurrent: () => undefined) {
  const keys = ['openFileRoot', 'fileRootStat', 'createPayloadArea', 'syncPayloadArea', 'fileRootClose',
    'openPayloadAreaFile', 'syncPayloadAreaFile', 'withFileRootWriter', 'withPayloadFileStaging',
    'withPayloadFileStop', 'withPayloadFilePublication'] as const;
  const operations = Object.freeze(Object.fromEntries(keys.map(key => {
    const value = Object.getOwnPropertyDescriptor(native ?? {}, key)?.value;
    if (typeof value !== 'function') return fail();
    return [key, value];
  }))) as Pick<Native, (typeof keys)[number]>;
  const call = <Name extends keyof typeof operations>(method: Name, ...args: Parameters<Native[Name]>) =>
    Reflect.apply(operations[method] as (...data: Parameters<Native[Name]>) => unknown, native, args);
  function privateOperation<Name extends 'withPrivatePayloadFileWriter' | 'withCompletedPayloadFileStaging'>(name: Name) {
    const operation = Object.getOwnPropertyDescriptor(native ?? {}, name)?.value as Native[Name] | undefined;
    if (typeof operation !== 'function') return fail();
    return (...args: Parameters<Native[Name]>) => Reflect.apply(operation, native, args);
  }
  const held: Slot[] = [];
  let root: Slot | undefined, area: Slot | undefined, attempted = false, stopping = false, synced = false;
  let selected: Identity | undefined, selectedFile: Identity | undefined;
  let triedFile = false;
  let finalReader: ReturnType<typeof physicalReadChild> | undefined;
  const closed = (value: unknown) => (value as {pending?: unknown} | null)?.pending === false;
  function current(): undefined {
    if (stopping || assertCurrent() !== undefined || stopping) return fail();
    return undefined;
  }
  function stat(slot: Slot): Identity & Readonly<{size: bigint}> {
    if (slot.state !== 'open') return fail();
    const raw = call('fileRootStat', slot.original) as {dev?: unknown; ino?: unknown; size?: unknown} | null | undefined;
    if (typeof raw?.dev !== 'bigint' || raw.dev < 0n ||
        typeof raw.ino !== 'bigint' || raw.ino < 0n ||
        typeof raw.size !== 'bigint' || raw.size < 0n) return fail();
    return Object.freeze({device: raw.dev, inode: raw.ino, size: raw.size});
  }
  function retain(original: unknown) {
    const slot = {original, state: 'open' as const};
    held.push(slot);
    return slot;
  }
  function observe() {
    current();
    if (area === undefined || selected === undefined) return fail();
    const latest = stat(area);
    if (latest.device !== selected.device || latest.inode !== selected.inode) return fail();
    return selected;
  }
  function closeSlot(slot: Slot): boolean {
    if (slot.state === 'closed') return true;
    if (slot.state === 'unknown') return false;
    const result = call('fileRootClose', slot.original) as {outcome?: unknown} | null | undefined;
    if (result?.outcome === 'unknown') slot.state = 'unknown';
    if (result?.outcome !== 'closed') return false;
    slot.state = 'closed';
    slot.original = undefined;
    return true;
  }
  return Object.freeze({
    acquiredIdentities() {return {directory: selected, file: selectedFile};},
    start() {
      if (attempted) return fail();
      current();
      attempted = true;
      root = retain(call('openFileRoot', path));
      const physical = stat(root);
      if (physical.device !== managed.device || physical.inode !== managed.inode) return fail();
      current();
      area = retain(call('createPayloadArea', root.original, name));
      const observed = stat(area);
      selected = Object.freeze({device: observed.device, inode: observed.inode});
      return selected;
    },
    sync() {
      observe();
      if (call('syncPayloadArea', area!.original) !== undefined) return fail();
      const confirmed = observe();
      synced = true;
      return confirmed;
    },
    confirmed() {
      if (!synced) return fail();
      return observe();
    },
    openFile(fileName: string, maxBytes: number, location: 'staged' | 'private' = 'staged') {
      if (!synced || triedFile || area === undefined || root === undefined) return fail();
      const writeInPrivateArea = location === 'private';
      const writeFile = writeInPrivateArea ? privateOperation('withPrivatePayloadFileWriter')
        : (file: unknown, chunk: Buffer, write: (loan: unknown) => void) =>
          call('withFileRootWriter', file, chunk, write);
      const stageFile = writeInPrivateArea ? privateOperation('withCompletedPayloadFileStaging')
        : (file: unknown, root: unknown, name: string, use: (loan: unknown) => string) =>
          call('withPayloadFileStaging', file, root, name, use);
      const resultRoot = root;
      observe();
      triedFile = true;
      const file = retain(call('openPayloadAreaFile', area.original, fileName, maxBytes));
      const original = file.original;
      const initial = stat(file);
      selectedFile = {device: initial.device, inode: initial.inode};
      if (initial.size !== 0n) return fail();
      function fileCurrent() {
        current();
        const live = stat(file);
        if (live.device !== initial.device || live.inode !== initial.inode) return fail();
        return live;
      }
      function sync() {
        fileCurrent();
        if (call('syncPayloadAreaFile', file.original) !== undefined) return fail();
        return fileCurrent();
      }
      if (sync().size !== 0n) return fail();
      let staged = false, stoppingFile = false;
      return Object.freeze({
        current: fileCurrent,
        sync,
        stage(name: string) {
          if (staged || stoppingFile) return fail();
          fileCurrent();
          stageRootPayloadFile(moon, use => stageFile(original, resultRoot.original, name, use));
          const live = fileCurrent();
          staged = true;
          return live;
        },
        async finalize(name: string, digest: string, signal?: AbortSignal, bytes = maxBytes) {
          signal?.throwIfAborted();
          if (!staged || stoppingFile) return fail();
          const complete = fileCurrent();
          if (!Number.isSafeInteger(bytes) || bytes <= 0 || bytes > maxBytes ||
              (!writeInPrivateArea && bytes !== maxBytes) || complete.size !== BigInt(bytes)) return fail();
          stoppingFile = true;
          stopRootPayloadFile(moon, use => call('withPayloadFileStop', original, use));
          if (!closeSlot(file)) return fail();
          current();
          sealRootPayloadFile(moon, use => call('withPayloadFilePublication', original, resultRoot.original, name, use));
          current();
          let verifiedRoot: ReturnType<typeof openLocalFileRoot> | undefined;
          finalReader = physicalReadChild({moon, namespace: native, path, assertCurrent: current},
            fail, closed, options => {
              verifiedRoot = openLocalFileRoot(options);
              return verifiedRoot;
            });
          const reader = finalReader.start({assertCurrent: current, signal, limits: {
            maxEntries: 1, maxDepth: 1, maxPathBytes: 256, maxFiles: 1,
            maxFileBytes: bytes, maxReadBytes: bytes,
          }});
          if (verifiedRoot?.metadata.dev !== managed.device || verifiedRoot.metadata.ino !== managed.inode)
            return fail();
          const proof = await reader.observeContent(name, {...complete, digest});
          current();
          return proof;
        },
        write(value: string | Uint8Array) {
          if (staged === writeInPrivateArea || stoppingFile) return fail();
          const raw = typeof value === 'string' ? Buffer.from(value, 'utf8')
            : Buffer.from(value.buffer, value.byteOffset, value.byteLength);
          writeRootFileBytes(moon, raw, 65536, current, (chunk, write) =>
            writeFile(file.original, chunk, write));
        },
      });
    },
    async close() {
      stopping = true;
      if (finalReader !== undefined) {
        if (!closed(await finalReader.close())) return false;
        finalReader = undefined;
      }
      for (let index = held.length - 1; index >= 0; index--) {
        if (!closeSlot(held[index])) return false;
      }
      return true;
    },
  });
}
