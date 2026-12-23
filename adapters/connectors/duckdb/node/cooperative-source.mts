import {sourceTransportLimits} from './physical-capacity.mjs';
import {observePhysicalCleanup, resolveLocalSourceFile, withAdmittedSourceDatabase, withSourceDatabase} from './session.mjs';
import {sourceFieldsFrame, type SourceAccounting, type SourceChunk, type SourceFields, type SourceLimits,
  type SourceSession} from './source-acquisition.mjs';
import {DuckDBTransportError} from './configuration.mjs';
import {failureMember} from './failure-envelope.mjs';

type SourceSettlement = Readonly<({outcome: 'completed' | 'declined'} |
  {outcome: 'failed'; code: string | undefined}) & {closed(): boolean}>;

type PhysicalStatement = Readonly<{sql: string; parameters: readonly string[]}>;
type PhysicalCommand = (statement: PhysicalStatement, fields: (wire: string) => boolean,
  chunk: (rows: number, wire: string) => boolean) => Promise<boolean>;

type CapturedRead = Readonly<{
  path: string;
  grant: object;
  started(): void;
  failed(cause: unknown, receiverRefused: boolean): void;
}>;

function readCooperativeSourceCommand(session: SourceSession, statement: PhysicalStatement,
  fields: (fields: SourceFields) => unknown, chunk: (frame: SourceChunk) => unknown) {
  return session.command(statement.sql, statement.parameters.map(parameter => JSON.parse(parameter)),
    chunk, false, 'ordinary', fields);
}

export function bindCooperativeDuckDBRead(limits: SourceLimits, signal?: AbortSignal, captured?: CapturedRead) {
  return async (path: string, memoryBytes: bigint, maxChunkRows: number, maxChunkBytes: number,
    read: (command: PhysicalCommand) => Promise<boolean>, requireCurrent: () => boolean,
    start?: () => boolean, charge?: (bytes: bigint) => boolean): Promise<SourceSettlement> => {
    let started = false;
    let stopped = false;
    let receiverRefused = false;
    const closed = () => !started || stopped;
    const accounting: SourceAccounting = {
      started() {
        if (!requireCurrent() || start?.() === false) throw new DuckDBTransportError('UnauthorizedSource');
        started = true;
        captured?.started();
      },
      chargeTransfer(bytes: number) {
        if (charge?.(BigInt(bytes)) === false) throw new DuckDBTransportError('ReceiptRefused');
      },
      settled(confirmed: boolean) { stopped = confirmed; },
    };
    const receiveFrame = (accepted: boolean) => {
      if (!accepted) {
        receiverRefused = true;
        throw new DuckDBTransportError('ReceiptRefused');
      }
    };
    try {
      if (captured !== undefined && captured.path !== path) throw new DuckDBTransportError('UnauthorizedSource');
      const target = captured === undefined ? await resolveLocalSourceFile(path) : captured.grant;
      const bounded = sourceTransportLimits({...limits, memoryBytes: Number(memoryBytes)}, maxChunkRows, maxChunkBytes);
      const receive = async (session: SourceSession) => {
        let commandFailure: {cause: unknown} | undefined;
        const accepted = await read(async (statement, fields, chunk) => {
          try {
            await readCooperativeSourceCommand(session, statement, received => {
              receiveFrame(fields(sourceFieldsFrame(received)));
            }, frame => {
              receiveFrame(chunk(frame.rowCount, JSON.stringify(frame.columns)));
            });
            return true;
          } catch (cause) {
            // The cooperative command reports false across the MoonBit ABI.
            // Keep the same physical failure for the surrounding session.
            commandFailure = {cause};
            throw cause;
          }
        });
        if (commandFailure !== undefined) throw commandFailure.cause;
        receiveFrame(accepted);
      };
      if (typeof target === 'string') await withAdmittedSourceDatabase(target, bounded, receive, signal, accounting);
      else await withSourceDatabase(target, bounded, receive, signal, accounting);
      return {outcome: 'completed', closed};
    } catch (cause) {
      captured?.failed(cause, receiverRefused);
      const handle = failureMember(cause, 'cleanupHandle') as Parameters<typeof observePhysicalCleanup>[0];
      // The captured caller retains the original cleanup handle and retries it.
      // Its closed probe must not start a second retry.
      const confirmClosed = captured === undefined ? observePhysicalCleanup(handle, closed)
        : () => handle === undefined ? closed() : !handle.status().pending;
      const code = failureMember(cause, 'code');
      if (receiverRefused && code === 'ReceiptRefused' && failureMember(cause, 'cleanupErrors') === undefined) {
        return {outcome: 'declined', closed: confirmClosed};
      }
      return {outcome: 'failed', code: typeof code === 'string' ? code : undefined, closed: confirmClosed};
    }
  };
}
