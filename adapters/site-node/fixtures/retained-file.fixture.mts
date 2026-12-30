import {mkdtemp, rmdir} from 'node:fs/promises';
import {join} from 'node:path';
import {runtimeField, runtimeIsError, runtimeIsOk} from '../../host-common/compiler-binding.generated.mjs';

type Options = {
  parentDirectory: string; capacityBytes: number; maxFrameBytes: number;
  maxEntries: number; maxReadersPerBody?: number;
};

type Physical = {
  coordinatorRetainedFixtureOpen(path: string, capacity: bigint, buffers: bigint): unknown;
  coordinatorRetainedFixtureReserve(root: unknown, maximum: bigint): unknown;
  coordinatorRetainedFixtureReserved(root: unknown): bigint;
  coordinatorRetainedFixtureReadReserved(root: unknown): bigint;
  coordinatorRetainedFixtureReturn(reservation: unknown): unknown;
  coordinatorRetainedFixtureStart(reservation: unknown, occurrence: string): unknown;
  coordinatorRetainedFixtureReturnOpening(failure: unknown): unknown;
  coordinatorRetainedFixtureAppend(file: unknown, bytes: Uint8Array): unknown;
  coordinatorRetainedFixtureSeal(file: unknown, bytes: number, claimedCid: string): unknown;
  coordinatorRetainedFixtureStop(file: unknown): void;
  coordinatorRetainedFixtureRelease(file: unknown): unknown;
  coordinatorRetainedFixtureOpenReader(file: unknown, maximum: bigint): unknown;
  coordinatorRetainedFixtureNext(reader: unknown, maximum: number): unknown;
  coordinatorRetainedFixtureFinishReader(reader: unknown): unknown;
  coordinatorRetainedFixtureReturnReader(reader: unknown): unknown;
  coordinatorRetainedFixtureClose(root: unknown): unknown;
};

const moduleUrl = new URL(
  '../../../_build/js/release/build/remote_coordinator_abi/remote_coordinator_abi.js',
  import.meta.url,
);
const fail = (code: string): never => { throw Object.assign(new Error(code), {code}); };
function requireResult<T = unknown>(result: unknown): T {
  if (runtimeIsOk(result)) return runtimeField(result, 0) as T;
  const issue = runtimeIsError(result) ? runtimeField(result, 0) : undefined;
  return fail(typeof issue === 'string' ? issue : 'InvalidRetainedFixtureResult');
}

type FileOpen = {file?: unknown; failure?: unknown};
type FileChunk = {bytes: Uint8Array; eof: boolean};
type Custody = {stop(): void; pending(): boolean; retry(): boolean; activeReaders(): number; held(): boolean};

// A test peer and benchmark share the real physical reader, writer and booked
// capacity. The fixture only attaches Node callbacks and tracks unsettled calls.
export async function openRetainedFileFixture({
  parentDirectory, capacityBytes, maxFrameBytes, maxEntries, maxReadersPerBody = 1,
}: Options) {
  const physical: Physical = await import(moduleUrl.href);
  const directory = await mkdtemp(join(parentDirectory, 'actql-retained-'));
  const root = requireResult(physical.coordinatorRetainedFixtureOpen(
    directory, BigInt(capacityBytes), BigInt(maxFrameBytes) * BigInt(maxEntries),
  ));
  const entries = new Set<Custody>();
  let closed = false;
  let rootReturned = false;
  let removed = false;
  let nextFile = 0;
  let admittedWriteBytes = 0;
  let cleaning: Promise<boolean> | undefined;

  const reserve = (maximum: number) => {
    if (closed) fail('StoreClosed');
    if (entries.size >= maxEntries) fail('StoreEntryLimit');
    const reservation = requireResult(physical.coordinatorRetainedFixtureReserve(root, BigInt(maximum)));
    const occurrence = String(nextFile++);
    let file: unknown;
    let opening: unknown;
    let bytes = 0;
    let cid: string | undefined;
    let stopped = false;
    let activeReaders = 0;
    const pendingReaders = new Set<unknown>();

    const stop = () => {
      stopped = true;
      if (file !== undefined) physical.coordinatorRetainedFixtureStop(file);
    };
    const retry = () => {
      if (!entries.has(custody)) return true;
      if (!stopped || activeReaders !== 0) return false;
      for (const outstanding of pendingReaders) {
        requireResult(physical.coordinatorRetainedFixtureReturnReader(outstanding));
        pendingReaders.delete(outstanding);
      }
      if (opening !== undefined) {
        requireResult(physical.coordinatorRetainedFixtureReturnOpening(opening));
        opening = undefined;
      }
      if (file !== undefined) {
        requireResult(physical.coordinatorRetainedFixtureRelease(file));
        file = undefined;
      }
      requireResult(physical.coordinatorRetainedFixtureReturn(reservation));
      entries.delete(custody);
      return true;
    };
    const custody: Custody = {
      stop, retry, pending: () => stopped && entries.has(custody),
      activeReaders: () => activeReaders, held: () => cid !== undefined && !stopped,
    };
    entries.add(custody);
    const cleanupHandle = {
      status: () => ({pending: custody.pending()}),
      retry,
    };
    const admitAppend = (length: number) => {
      if (stopped || file === undefined || cid !== undefined) fail('InvalidStoreWriteState');
      if (length > maxFrameBytes || length > maximum - bytes) fail('StoreCapacity');
    };
    const write = (part: Uint8Array) => {
      admittedWriteBytes += part.byteLength;
      try { requireResult(physical.coordinatorRetainedFixtureAppend(file, part)); }
      catch (issue) {
        stop();
        throw issue;
      }
      bytes += part.byteLength;
    };
    const seal = async (expected?: {cid: string | undefined; bytes: number}) => {
      if (stopped || file === undefined || cid !== undefined) fail('InvalidStoreSealState');
      try {
        if (expected !== undefined && (bytes !== expected.bytes || expected.cid === undefined)) {
          fail('StoreIdentityMismatch');
        }
        cid = requireResult<string>(physical.coordinatorRetainedFixtureSeal(file, bytes, expected?.cid ?? ''));
      } catch (issue) {
        stop();
        throw issue;
      }
      return {
        bytes, cid, close: stop, cleanupHandle, available: custody.held,
        async consume(accept: (part: Buffer) => unknown, signal?: AbortSignal) {
          signal?.throwIfAborted();
          if (!custody.held() || file === undefined) fail('RetainedUnavailable');
          if (pendingReaders.size >= maxReadersPerBody) fail('StoreReaderBusy');
          const frame = Math.min(maxFrameBytes, Math.max(bytes, 1));
          const reader = requireResult(physical.coordinatorRetainedFixtureOpenReader(file, BigInt(frame)));
          activeReaders++;
          pendingReaders.add(reader);
          try {
            for (;;) {
              signal?.throwIfAborted();
              const chunk = requireResult<FileChunk>(physical.coordinatorRetainedFixtureNext(reader, frame));
              if (chunk.bytes.byteLength !== 0) {
                const bytes = chunk.bytes;
                await accept(Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength));
              }
              if (chunk.eof) break;
            }
            signal?.throwIfAborted();
            requireResult(physical.coordinatorRetainedFixtureFinishReader(reader));
            pendingReaders.delete(reader);
            return {bytes, cid};
          } finally {
            activeReaders--;
            if (pendingReaders.has(reader)) {
              requireResult(physical.coordinatorRetainedFixtureReturnReader(reader));
              pendingReaders.delete(reader);
            }
          }
        },
      };
    };
    return {
      async start() {
        if (stopped || file !== undefined || opening !== undefined) fail('StoreAlreadyStarted');
        const started = requireResult<FileOpen>(physical.coordinatorRetainedFixtureStart(reservation, occurrence));
        file = started.file;
        opening = started.failure;
        if (file === undefined) {
          stop();
          fail('FixtureWriterUnavailable');
        }
      },
      async append(part: string) {
        admitAppend(Buffer.byteLength(part));
        write(Buffer.from(part));
      },
      appendBytes(part: Uint8Array) {
        admitAppend(part.byteLength);
        write(part);
      },
      seal, sealPhysical: () => seal(), cancel: stop, cleanupHandle,
    };
  };

  const status = () => ({
    capacityBytes, admittedWriteBytes, reservedBytes: Number(physical.coordinatorRetainedFixtureReserved(root)),
    activeReaders: Array.from(entries).reduce((count, item) => count + item.activeReaders(), 0),
    reservedReadBufferBytes: Number(physical.coordinatorRetainedFixtureReadReserved(root)),
    holdings: Array.from(entries).filter(item => item.held()).length,
    cleanupPending: Array.from(entries).some(item => item.pending()) || (closed && !removed),
  });
  return {
    reserve, status,
    close() {
      closed = true;
      for (const entry of entries) entry.stop();
    },
    cleanup() {
      cleaning ??= (async () => {
        const failures: unknown[] = [];
        for (const entry of entries) {
          try { entry.retry(); } catch (issue) { failures.push(issue); }
        }
        if (failures.length > 0) throw new AggregateError(failures, 'Retained fixture cleanup failed');
        if (!removed && closed && entries.size === 0) {
          if (!rootReturned) {
            requireResult(physical.coordinatorRetainedFixtureClose(root));
            rootReturned = true;
          }
          await rmdir(directory);
          removed = true;
        }
        return !status().cleanupPending;
      })().finally(() => { cleaning = undefined; });
      return cleaning;
    },
  };
}

export type RetainedFileFixture = Awaited<ReturnType<typeof openRetainedFileFixture>>;
