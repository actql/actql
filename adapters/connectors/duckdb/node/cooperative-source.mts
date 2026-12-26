import {sourceTransportLimits} from './physical-capacity.mjs';
import {observePhysicalCleanup, resolveLocalSourceFile, withAdmittedSourceDatabase} from './session.mjs';
import {sourceFieldsFrame, type SourceAccounting, type SourceChunk, type SourceFields, type SourceLimits,
  type SourceSession} from './source-acquisition.mjs';
import {DuckDBTransportError} from './configuration.mjs';
import {failureMember} from './failure-envelope.mjs';

type SourceSettlement = Readonly<({outcome: 'completed' | 'declined'} |
  {outcome: 'failed'; code: string | undefined}) & {closed(): boolean}>;

type PhysicalStatement = Readonly<{sql: string; parameters: readonly string[]}>;
type PhysicalCommand = (statement: PhysicalStatement, fields: (wire: string) => boolean,
  chunk: (rows: number, wire: string) => boolean) => Promise<boolean>;

function readCooperativeSourceCommand(session: SourceSession, statement: PhysicalStatement,
  fields: (fields: SourceFields) => unknown, chunk: (frame: SourceChunk) => unknown) {
  return session.command(statement.sql, statement.parameters.map(parameter => JSON.parse(parameter)),
    chunk, false, 'ordinary', fields);
}

export function bindCooperativeDuckDBRead(limits: SourceLimits, signal?: AbortSignal) {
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
      const target = await resolveLocalSourceFile(path);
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
      await withAdmittedSourceDatabase(target, bounded, receive, signal, accounting);
      return {outcome: 'completed', closed};
    } catch (cause) {
      const handle = failureMember(cause, 'cleanupHandle') as Parameters<typeof observePhysicalCleanup>[0];
      const confirmClosed = observePhysicalCleanup(handle, closed);
      const code = failureMember(cause, 'code');
      if (receiverRefused && code === 'ReceiptRefused' && failureMember(cause, 'cleanupErrors') === undefined) {
        return {outcome: 'declined', closed: confirmClosed};
      }
      return {outcome: 'failed', code: typeof code === 'string' ? code : undefined, closed: confirmClosed};
    }
  };
}
