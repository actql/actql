// Read installed configuration as a bounded UTF-8 original.
import {open} from 'node:fs/promises';

type Method = (...args: unknown[]) => unknown;
interface ReadFileOriginal {
  read(buffer: Buffer, offset: number, length: number, position: number | null): Promise<{bytesRead: number}>;
  stat(): Promise<{size: number; mtimeMs?: number; ctimeMs?: number}>;
  close: Method;
}
type ReadFileSelection = Pick<ReadFileOriginal, 'read' | 'stat'>;
interface ReadOptions {
  maxBytes?: number; openFile?: unknown;
}
interface CleanupCarrier {message?: unknown; cleanupHandle?: unknown; cleanupPending?: unknown}

export const installedConfigurationByteLimit = 8 * 1024 * 1024;
const chunkBytes = 64 * 1024;
const applyOriginal = Reflect.apply;

// Project originals must not replace malformed bytes with U+FFFD before the
// Common reader sees them. Keep a genuine BOM as text as well: its admission
// belongs to that reader, not to an implicit TextDecoder normalization.
export async function readBoundedConfigurationUtf8(path: unknown, {maxBytes, openFile = open}: ReadOptions = {}) {
  if (!Number.isSafeInteger(maxBytes) || maxBytes! < 0) {
    throw new TypeError('InvalidInstalledSourceProfileByteLimit');
  }
  return withOriginalFile(path, openFile, original =>
    readConfigurationBody(original, maxBytes!));
}

async function readConfigurationBody(original: ReadFileSelection, maxBytes: number) {
  const chunks: Buffer[] = [];
  let bytes = 0;
  let used = 0;
  let buffer: Buffer | undefined = Buffer.allocUnsafe(Math.min(chunkBytes, maxBytes + 1));
  let joined: Buffer | undefined;
  try {
    for (;;) {
      // One lookahead byte distinguishes exact-limit EOF from an oversized
      // file, including one that grows after it is opened. Never readFile.
      const {bytesRead} = await original.read(buffer!, used,
        buffer!.length - used, null);
      if (bytesRead === 0) {
        chunks.push(buffer!.subarray(0, used));
        joined = Buffer.concat(chunks, bytes);
        return new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(joined);
      }
      bytes += bytesRead;
      used += bytesRead;
      if (bytes > maxBytes) {
        throw new TypeError('InvalidInstalledSourceProfile');
      }
      if (used === buffer!.length) {
        chunks.push(buffer!);
        buffer = Buffer.allocUnsafe(Math.min(chunkBytes, maxBytes - bytes + 1));
        used = 0;
      }
    }
  } finally {
    // Cut these logical transient aliases before original FD cleanup/current
    // callbacks. Only its actual close ACK permits the caller's E/R fold.
    joined = buffer = undefined;
    chunks.length = 0;
  }
}

// A failed close retains the originally opened handle for the caller's retry.
export function withOriginalFile<T, Original extends {close(): unknown}>(
  path: string, openFile: (path: string, flags: 'r') => Original | PromiseLike<Original>,
  consume: (selected: Original) => T | Promise<T>): Promise<Awaited<T>>;
export function withOriginalFile<T>(path: unknown, openFile: unknown,
  consume: (selected: ReadFileSelection) => T | Promise<T>): Promise<Awaited<T>>;
export async function withOriginalFile<T, Original extends object = ReadFileSelection>(
  path: unknown, openFile: unknown, consume: (selected: Original) => T | Promise<T>) {
  let original: ReadFileOriginal | undefined, originalClose: Method | undefined;
  const captureClose = () => {
    const observed = original!.close;
    if (typeof observed !== 'function') throw new TypeError('InstalledSourceProfileCloseUnavailable');
    originalClose = observed;
  };
  async function cleanup() {
    if (original === undefined) return;
    if (originalClose === undefined) captureClose();
    if (await applyOriginal(originalClose!, original, []) === false) {
      throw new TypeError('InstalledSourceProfileCleanupPending');
    }
    original = originalClose = undefined;
  }
  let failure: unknown, readFailed = false;
  try {
    original = await (openFile as (path: unknown, flags: string) => Promise<ReadFileOriginal>)(path, 'r');
    captureClose();
    return await consume(original as unknown as Original);
  } catch (cause) {
    readFailed = true;failure = cause;throw cause;
  } finally {
    try {
      // Return an open failure directly. A failed close getter is
      // observed again only when the caller explicitly retries.
      if (original !== undefined && originalClose === undefined) throw failure;
      await cleanup();
    } catch (cause) {
      const first = cause;
      let latest: unknown = cause, flight: Promise<Readonly<{pending: boolean; errors: readonly unknown[]}>> | undefined;
      const status = () => Object.freeze({pending: original !== undefined,
        errors: Object.freeze(first === latest ? [first] : [first, latest])});
      const retry = () => {
        if (flight !== undefined) return flight;
        flight = (async () => {
          try {
            await cleanup();
          } catch (error) {latest = error;throw error;}
          return status();
        })().finally(() => {flight = undefined;});
        return flight;
      };
      const cleanupHandle = Object.freeze({status, retry,
        primaryFailure: readFailed ? failure : cause});
      let primary = cause;
      if (readFailed) {
        // Diagnostic presentation must not hide the original FD. Thrown values
        // need not be Errors, and reading/coercing their message can itself fail.
        let message;
        try {
          const observed = (failure as CleanupCarrier | null | undefined)?.message;
          if (typeof observed === 'string') message = observed;
        } catch { /* Keep both original failures without a diagnostic message. */ }
        primary = new AggregateError([failure, cause], message, {cause: failure});
      }
      const descriptors = {
        cleanupHandle: {value: cleanupHandle, configurable: true},
        cleanupPending: {get: () => status().pending, configurable: true},
      };
      let exported = primary;
      try {
        // Never overwrite another resource's cleanup responsibility. Frozen or
        // readonly primaries stay intact beneath the same-handle carrier.
        if ((primary as CleanupCarrier).cleanupHandle !== undefined || (primary as CleanupCarrier).cleanupPending === true ||
            Object.getOwnPropertyDescriptor(primary as object, 'cleanupHandle') !== undefined) throw primary;
        if (Object.getOwnPropertyDescriptor(primary as object, 'cleanupPending')?.configurable === false) throw primary;
        Object.defineProperties(primary as object, descriptors);
      } catch {
        exported = new Error('InstalledSourceProfileCleanupPending', {cause: primary});
        Object.defineProperties(exported, descriptors);
      }
      throw exported;
    }
  }
}
