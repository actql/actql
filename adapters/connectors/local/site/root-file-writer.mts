// Descriptor custody for one already authorized Local file write. The caller
// retains the original Effect claim, Content read/availability and resource
// child; this module creates none of those capabilities or a success receipt.
import {closeRootFile, publishRootFile, writeRootFileBytes, type RootFileWriterRuntime} from './root-filesystem-write.mjs';
import {isAbsolute} from 'node:path';
import {isNodeStoreOwnerArtifact} from '../../../host-common/sqlite-transaction.mjs';

type NativeMethods = Readonly<{
  openFileRoot(path: string): unknown;
  openFileDirectory(root: unknown, name: string, maxEntries: number): unknown;
  openRootFileWriter(root: unknown, temporary: string, name: string, maxBytes: number): unknown;
  fileRootCurrent(original: unknown): unknown;
  fileRootStat(original: unknown): Readonly<{dev: bigint; ino: bigint; size: bigint; links: bigint;
    modifiedSeconds: bigint; modifiedNanos: bigint; changedSeconds: bigint; changedNanos: bigint}>;
  fileRootRead(original: unknown, offset: number, bytes: number): Buffer;
  withFileRootWriter(writer: unknown, bytes: Buffer, write: (loan: unknown) => void): unknown;
  withFileRootPublication(writer: unknown, publish: (loan: unknown) => void): unknown;
  fileRootClose(original: unknown): unknown;
  withFileRootCleanup(original: unknown, cleanup: (loan: unknown) => number): unknown;
}>;
type WriterInput = Readonly<{
  moon: RootFileWriterRuntime;
  native: unknown;
  rootPath: string;
  path: string;
  temporaryName: string;
  maxBytes: number;
  overwrite?: boolean;
  assertCurrent(): undefined;
  rootMatches?(device: bigint, inode: bigint): boolean;
  signal?: AbortSignal;
  writeQuantumBytes?: number;
  observeWriteBytes?(bytes: bigint): undefined;
}>;
type OpenOperation = Extract<keyof NativeMethods, 'openFileRoot' | 'openFileDirectory' | 'openRootFileWriter'>;
type Slot = {original: unknown; outcome: 'closed' | 'pending' | 'unknown' | undefined};
const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
const text = (value: unknown, max: number): value is string => typeof value === 'string' && value.length > 0 &&
  value.isWellFormed() && !value.includes('\0') && Buffer.byteLength(value) <= max;
const bufferBacking = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(Uint8Array.prototype), 'buffer')!.get!;
const ordinaryBacking = Object.getOwnPropertyDescriptor(ArrayBuffer.prototype, 'byteLength')!.get!;
export const localFileWriteMaxComponents = 128;
const operations = ['openFileRoot','openFileDirectory','openRootFileWriter',
  'fileRootCurrent','fileRootStat','withFileRootWriter','withFileRootPublication','fileRootClose','withFileRootCleanup'] as const;

export function prepareLocalFileWrite({moon, native, rootPath, path, temporaryName,
  maxBytes, overwrite = false, assertCurrent, rootMatches, signal, writeQuantumBytes = 65536, observeWriteBytes}: WriterInput) {
  if (!text(rootPath,4096) || !isAbsolute(rootPath) || !text(path,4096) || isAbsolute(path) ||
      !text(temporaryName,1024) || temporaryName.includes('/') ||
      ['.','..'].includes(temporaryName) || isNodeStoreOwnerArtifact(temporaryName) || typeof overwrite !== 'boolean' ||
      !Number.isSafeInteger(maxBytes) || maxBytes < 0 || maxBytes > 2147483647 ||
      typeof assertCurrent !== 'function' || rootMatches !== undefined && typeof rootMatches !== 'function' ||
      !Number.isSafeInteger(writeQuantumBytes) ||
      writeQuantumBytes < 1 || writeQuantumBytes > 65536 ||
      observeWriteBytes !== undefined && typeof observeWriteBytes !== 'function') fail('InvalidLocalFileWrite');
  const components = path.split('/');
  if (components.length > localFileWriteMaxComponents || components.some(name =>
    !text(name,1024) || name === '.' || name === '..' || isNodeStoreOwnerArtifact(name)) ||
    moon.clientIsProjectFileStoreStagingPath(path) || components.at(-1) === temporaryName) fail('InvalidLocalFileWrite');
  const methods = Object.freeze({
    ...Object.fromEntries(operations.map(name => {
      const original = Object.getOwnPropertyDescriptor(native ?? {},name)?.value;
      if (typeof original !== 'function') fail('LocalFileWriterUnavailable');
      return [name,original];
    })),
    fileRootRead: Object.getOwnPropertyDescriptor(native ?? {},'fileRootRead')?.value,
  } as NativeMethods);
  const call = <Name extends keyof NativeMethods>(
    name: Name, ...args: Parameters<NativeMethods[Name]>
  ): ReturnType<NativeMethods[Name]> =>
    Reflect.apply(methods[name] as (...args: Parameters<NativeMethods[Name]>) =>
      ReturnType<NativeMethods[Name]>, native, args);
  const slots: Slot[] = [];
  let attempted = false, stopping = false, released = false, failure: unknown;
  let writer: unknown, written = 0, publishAttempted = false;
  let observedStaging: ReturnType<NativeMethods['fileRootStat']> | undefined;
  const sameStaging = (candidate: ReturnType<NativeMethods['fileRootStat']>) => {
    const original = observedStaging;
    return original === undefined || candidate.dev === original.dev &&
      candidate.ino === original.ino && candidate.size === original.size &&
      candidate.links === original.links &&
      candidate.modifiedSeconds === original.modifiedSeconds &&
      candidate.modifiedNanos === original.modifiedNanos &&
      candidate.changedSeconds === original.changedSeconds &&
      candidate.changedNanos === original.changedNanos;
  };
  const current = () => {
    if (stopping || released) fail('LocalFileWriteClosing');
    if (failure !== undefined) throw failure;
    signal?.throwIfAborted();
    const result: unknown = assertCurrent();
    if (result !== undefined) {
      if (result instanceof Promise) void result.catch(()=>{});
      fail('InvalidLocalFileCurrentFence');
    }
    // An original authority callback can start teardown synchronously.
    if (stopping || released) fail('LocalFileWriteClosing');
    signal?.throwIfAborted();
  };
  const perform = <T,>(operation: () => T): T => {
    try {current();return operation();}
    catch (cause) {failure ??= cause;throw cause;}
  };
  const acquire = <Name extends OpenOperation>(name: Name,...args: Parameters<NativeMethods[Name]>) => {
    current();
    const original = call(name,...args);
    const slot = {original,outcome:undefined};
    slots.push(slot); // Same cleanup owner before post-factory current/stat.
    current();call('fileRootCurrent',original);
    return original;
  };
  const close = () => {
    stopping = true;
    const errors: unknown[] = [];
    for (const slot of slots.slice().reverse()) {
      if (slot.outcome === 'closed' || slot.outcome === 'unknown') continue;
      try {
        const observation = closeRootFile(moon,
          cleanup => call('withFileRootCleanup', slot.original, cleanup),
          () => call('fileRootClose', slot.original));
        const outcome = Object.getOwnPropertyDescriptor(observation ?? {},'outcome')?.value;
        if (!['closed','pending','unknown'].includes(outcome)) fail('LocalFileCloseUnconfirmed');
        slot.outcome = outcome;
        if (outcome === 'closed') slot.original = undefined;
      } catch (cause) {errors.push(cause);}
    }
    if (slots.every(slot=>slot.outcome==='closed')) {
      released = true;writer = undefined;slots.length = 0;
    }
    return Object.freeze({pending:!released,errors:Object.freeze(errors)});
  };
  return Object.freeze({
    start() {
      if (attempted) fail('LocalFileWriteAlreadyAttempted');
      attempted = true;
      return perform(()=>{
        let parent = acquire('openFileRoot',rootPath);
        if (rootMatches !== undefined) {
          const {dev, ino} = call('fileRootStat', parent);
          if (rootMatches(BigInt.asUintN(64, dev), BigInt.asUintN(64, ino)) !== true)
            fail('LocalFileOriginalChanged');
          current();
        }
        for (const component of components.slice(0,-1))
          parent = acquire('openFileDirectory',parent,component,1);
        writer = acquire('openRootFileWriter',parent,temporaryName,components.at(-1)!,Math.max(1,maxBytes));
      });
    },
    write(bytes: unknown) {
      return perform(()=>{
        if (writer === undefined || publishAttempted || observedStaging !== undefined || !Buffer.isBuffer(bytes))
          fail('LocalFileWriteUnavailable');
        // No concurrent SharedArrayBuffer writer may mutate bytes during the
        // same original Store callback. No conversion or lossy text path.
        try {ordinaryBacking.call(bufferBacking.call(bytes));}
        catch {fail('InvalidLocalFileWriteBytes');}
        if (bytes.length > maxBytes-written) fail('LocalFileBytesLimit');
        writeRootFileBytes(moon, bytes, writeQuantumBytes, length => {
          current();
          const observed = observeWriteBytes?.(BigInt(length));
          if (observed !== undefined) fail('InvalidLocalFileWriteObservation');
          current();
        }, (chunk, write) => call('withFileRootWriter', writer, chunk, write));
        written += bytes.length;
      });
    },
    readStaging(offset: number, length: number) {
      return perform(() => {
        if (writer === undefined || publishAttempted || !Number.isSafeInteger(offset) ||
            !Number.isSafeInteger(length) || offset < 0 || length < 0 ||
            (length === 0 && (written !== 0 || offset !== 0)) ||
            offset + length > written) fail('LocalFileWriteUnavailable');
        if (typeof methods.fileRootRead !== 'function') fail('LocalFileWriterUnavailable');
        const staging = call('fileRootStat', writer);
        if (staging.size !== BigInt(written) || staging.links !== 1n || !sameStaging(staging))
          fail('LocalFileOriginalChanged');
        observedStaging ??= staging;
        const bytes = length === 0 ? Buffer.alloc(0) : call('fileRootRead', writer, offset, length);
        if (bytes.length !== length || !sameStaging(call('fileRootStat', writer)))
          fail('LocalFileOriginalChanged');
        return bytes;
      });
    },
    publish(beforeRename: () => boolean = () => true) {
      return perform(()=>{
        if (writer === undefined || publishAttempted) fail('LocalFileWriteUnavailable');
        publishAttempted = true; // A thrown post-rename durability is Unknown, not resend.
        const staged = call('fileRootStat', writer);
        if (staged.size !== BigInt(written) || staged.links !== 1n || !sameStaging(staged))
          fail('LocalFileOriginalChanged');
        publishRootFile(moon, overwrite, publish => call('withFileRootPublication', writer, publish), () => {
          if (beforeRename() !== true) return false;
          current();
          return sameStaging(call('fileRootStat', writer));
        });
        current();
        const published = call('fileRootStat', writer);
        if (published.dev !== staged.dev || published.ino !== staged.ino ||
            published.size !== staged.size || published.links !== 1n) fail('LocalFileOriginalChanged');
        return Object.freeze({path, bytes: written, generation: Object.freeze({
          device: BigInt.asUintN(64, published.dev), inode: BigInt.asUintN(64, published.ino),
          size: published.size,
        })});
      });
    },
    close, release:close, retry:close,
    status:()=>Object.freeze({pending:!released}),
  });
}
