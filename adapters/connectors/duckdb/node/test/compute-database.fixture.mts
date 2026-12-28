// Test and benchmark owners share the installed transport and cancellation boundary.
import {isAbsolute} from 'node:path';
import type {DuckDBInstance} from '@duckdb/node-api';
import {DuckDBTransportError, validateLimits} from '../configuration.mjs';
import {createInstance} from '../physical-instance.mjs';
import {cancellationBoundary, usingSession, type Accounting, type CleanupFailure,
  type CleanupHandle, type Limits, type SessionBody, type Settlement} from '../session.mjs';

// Trusted resource-provider operation, not candidate enumeration. The caller
// must reserve the DB capacity before calling. Each task has its own connection,
// transaction, cancellation scope, transfer budget and scratch accounting.
// No source grant or arbitrary existing instance can be attached here.
export async function provisionComputeDatabase(suppliedLimits: Limits, accounting: Settlement & {started(): void}) {
  const limits = validateLimits(suppliedLimits);
  accounting.started();
  let instance: DuckDBInstance | undefined;
  try {
    instance = await createInstance(':memory:', false, limits);
  } catch (error) {
    accounting.settled(true);
    throw error;
  }
  let closing = false;
  let busy = false;
  let pendingCleanup: CleanupHandle | undefined;
  const status = () => Object.freeze({
    live: instance !== undefined && !closing,
    pending: instance !== undefined,
    busy,
  });
  const close = async () => {
    closing = true;
    if (busy) {
      accounting.settled(false);
      throw new DuckDBTransportError('CleanupInProgress');
    }
    try {
      if (pendingCleanup) {
        const state = await pendingCleanup.retry();
        if (state.pending) {
          accounting.settled(false);
          return status();
        }
        pendingCleanup = undefined;
      }
      instance?.closeSync();
      instance = undefined;
      accounting.settled(true);
      return status();
    } catch (error) {
      accounting.settled(false);
      throw error;
    }
  };
  return Object.freeze({
    status,
    close,
    memoryBytes: limits.memoryBytes,
    threads: limits.threads,
    async run<Value>(taskLimits: Limits, body: SessionBody<Value>, signal?: AbortSignal, taskAccounting?: Accounting) {
      taskLimits = validateLimits(taskLimits);
      if (!instance || closing || pendingCleanup) throw new DuckDBTransportError('SessionClosed');
      if (busy) throw new DuckDBTransportError('ConcurrentCommand');
      if (taskLimits.memoryBytes !== limits.memoryBytes || taskLimits.threads !== limits.threads) {
        throw new DuckDBTransportError('EnvironmentMismatch');
      }
      const held = instance;
      busy = true;
      // busy tracks actual native settlement, not the cancellation deadline.
      return cancellationBoundary(async fixedLimits => {
        try {
          return await usingSession(':memory:', false, fixedLimits, body, signal,
            taskAccounting, {instance: held});
        } catch (error) {
          if ((error as CleanupFailure | null | undefined)?.cleanupPending) {
            pendingCleanup = (error as CleanupFailure).cleanupHandle;
            closing = true;
          }
          throw error;
        } finally {
          busy = false;
        }
      }, taskLimits, signal, taskAccounting);
    },
  });
}

export async function withComputeDatabase<Value>(limits: Limits, body: SessionBody<Value>, signal?: AbortSignal,
  accounting?: Accounting, suppliedFiles: readonly string[] = []) {
  // Trusted transport wiring, never a Program path. Freeze before any await;
  // admit exact files only, not directories, globs, URLs or external access.
  if (!Array.isArray(suppliedFiles) || suppliedFiles.length > 2 || suppliedFiles.some(path =>
    typeof path !== 'string' || !isAbsolute(path) || /[\u0000*?\[\]]/.test(path) ||
    Buffer.byteLength(path, 'utf8') > limits.maxSqlBytes!)) throw new DuckDBTransportError('InvalidInputFileGrant');
  const inputFiles = Object.freeze([...new Set(suppliedFiles)]);
  return cancellationBoundary(fixedLimits => usingSession(':memory:', false, fixedLimits, body, signal, accounting,
    undefined, inputFiles), limits, signal, accounting);
}
