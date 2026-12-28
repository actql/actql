import {sourceTransportLimits} from './physical-capacity.mjs';
import {cancellationBoundary, observePhysicalCleanup, usingSession, type Accounting, type CooperativeSessionBody} from './session.mjs';
import {sourceFieldsFrame, type SourceLimits} from './source-acquisition.mjs';
import {DuckDBTransportError} from './configuration.mjs';

type PhysicalStatement = Readonly<{sql: string; parameters: readonly string[]}>;
type PhysicalCommand = (statement: PhysicalStatement, insert: boolean, fields: (wire: string) => boolean,
  chunk: (rows: number, wire: string) => boolean) => Promise<boolean>;
type PhysicalBoundary = () => Promise<boolean>;

function withCooperativeComputeDatabase(limits: SourceLimits, body: CooperativeSessionBody, signal: AbortSignal | undefined,
  accounting: Accounting) {
  return cancellationBoundary(fixedLimits => usingSession<void>(':memory:', false, fixedLimits, {run: body},
    signal, accounting), limits, signal, accounting);
}

function diagnostic(cause: unknown): string | undefined {
  if (cause instanceof Error) return cause.message;
  return typeof cause === 'string' ? cause : undefined;
}

export function bindCooperativeDuckDBCompute(limits: SourceLimits, signal?: AbortSignal) {
  return async (memoryBytes: bigint, maxChunkRows: number, maxChunkBytes: number, charge: (bytes: bigint) => boolean,
    execute: (begin: PhysicalBoundary, command: PhysicalCommand, commit: PhysicalBoundary) => Promise<boolean>,
    requireCurrent: () => boolean, start: () => boolean) => {
    let started = false;
    let stopped = false;
    const closed = () => !started || stopped;
    const accounting = {
      started() {
        if (signal?.aborted || !requireCurrent()) throw new DuckDBTransportError('Cancelled');
        if (!start()) throw new DuckDBTransportError('ReceiptRefused');
        started = true;
      },
      chargeTransfer(bytes: number) {
        if (!charge(BigInt(bytes))) throw new DuckDBTransportError('TransportBytes');
      },
      settled(confirmed: boolean) { stopped = confirmed; },
    };
    try {
      const bounded = sourceTransportLimits({...limits, memoryBytes: Number(memoryBytes)}, maxChunkRows, maxChunkBytes);
      if (!requireCurrent()) return {completed: false, stopped: true, release: closed};
      await withCooperativeComputeDatabase(bounded, (begin, session, commit) => execute(begin,
        async (statement, insert, fields, chunk) => {
          await session.command(statement.sql, statement.parameters.map(parameter => JSON.parse(parameter)), frame => {
            if (!chunk(frame.rowCount, JSON.stringify(frame.columns))) throw new DuckDBTransportError('ReceiptRefused');
          }, insert, 'ordinary', received => {
            if (!fields(sourceFieldsFrame(received))) throw new DuckDBTransportError('ReceiptRefused');
          });
          return true;
        }, commit), signal, accounting);
      return {completed: true, stopped: closed(), release: closed};
    } catch (cause) {
      const failure = cause as Readonly<{
        primaryFailure?: unknown;
        rollbackFailure?: unknown;
        cleanupErrors?: readonly unknown[];
        cleanupHandle?: Parameters<typeof observePhysicalCleanup>[0];
      }> | null;
      return {completed: false, stopped: closed(), release: observePhysicalCleanup(failure?.cleanupHandle, closed),
        primary: diagnostic(failure?.primaryFailure ?? cause),
        rollback: diagnostic(failure?.rollbackFailure),
        cleanup: failure?.cleanupErrors?.map(diagnostic).filter(Boolean).join('; ')};
    }
  };
}
