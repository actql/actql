import {sourceTransportLimits} from './physical-capacity.mjs';
import {observePhysicalCleanup, resolveLocalSourceFile, withAdmittedSourceDatabase, withSourceDatabase} from './session.mjs';
import {sourceFieldsFrame, type SourceAccounting, type SourceChunk, type SourceFields, type SourceLimits,
  type SourceSession} from './source-acquisition.mjs';
import {DuckDBTransportError} from './configuration.mjs';

export {authorizeLocalDatabase} from './session.mjs';

type PhysicalStatement = Readonly<{sql: string; parameters: readonly string[]}>;
type PhysicalCommand = (statement: PhysicalStatement, fields: (wire: string) => boolean,
  chunk: (rows: number, wire: string) => boolean) => Promise<boolean>;

type GrantedRead = Readonly<{
  path: string;
  grant: object;
  started(): void;
  failed(cause: unknown, receiverRefused: boolean): void;
}>;

function withCooperativeSourceSession<Value>(target: string | object, limits: SourceLimits,
  read: (session: SourceSession) => Promise<Value>, signal: AbortSignal | undefined, accounting: SourceAccounting) {
  return typeof target === 'string' ? withAdmittedSourceDatabase(target, limits, read, signal, accounting)
    : withSourceDatabase(target, limits, read, signal, accounting);
}

function readCooperativeSourceCommand(session: SourceSession, statement: PhysicalStatement,
  fields: (fields: SourceFields) => unknown, chunk: (frame: SourceChunk) => unknown) {
  return session.command(statement.sql, statement.parameters.map(parameter => JSON.parse(parameter)),
    chunk, false, 'ordinary', fields);
}

export type WholeSourcePhysicalCommand = (sql: string,
  page: (fields: string, columns: string, rows: number) => Promise<unknown>) => Promise<Readonly<{
    rows: number; cells: bigint; bytes: bigint; headerBytes: bigint; widestRowBytes: bigint;
  }>>;

// The installed Whole reader can consume both commands from the same granted
// transaction. MoonBit decides which commands and pages the RowRun can admit.
export function readCooperativeDuckDBWholeSource<Value>(grant: object, limits: SourceLimits,
  read: (command: WholeSourcePhysicalCommand) => Promise<Value>, signal: AbortSignal | undefined,
  accounting: SourceAccounting) {
  return withCooperativeSourceSession(grant, limits, session => read(async (sql, page) => {
    let fieldsWire: string;
    await readCooperativeSourceCommand(session, {sql, parameters: []}, fields => {
      fieldsWire = sourceFieldsFrame(fields);
      return page(fieldsWire, JSON.stringify(fields.map(() => [])), 0);
    }, frame => page(fieldsWire, JSON.stringify(frame.columns), frame.rowCount));
    const {rows, cells, transportBytes} = session.usage();
    const {headerBytes, widestRowBytes} = session.lastReadFraming();
    return {rows, cells: BigInt(cells), bytes: BigInt(transportBytes),
      headerBytes: BigInt(headerBytes), widestRowBytes: BigInt(widestRowBytes)};
  }), signal, accounting);
}

export function bindCooperativeDuckDBRead(limits: SourceLimits, signal?: AbortSignal, owned?: GrantedRead) {
  return async (path: string, memoryBytes: bigint, maxChunkRows: number, maxChunkBytes: number,
    read: (command: PhysicalCommand) => Promise<boolean>, requireCurrent: () => boolean,
    start?: () => boolean, charge?: (bytes: bigint) => boolean) => {
    let started = false;
    let stopped = false;
    let receiverRefused = false;
    const closed = () => !started || stopped;
    const accounting = {
      started() {
        if (!requireCurrent() || start?.() === false) throw new DuckDBTransportError('UnauthorizedSource');
        started = true;
        owned?.started();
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
      if (owned !== undefined && owned.path !== path) throw new DuckDBTransportError('UnauthorizedSource');
      const target = owned === undefined ? await resolveLocalSourceFile(path) : owned.grant;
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
      await withCooperativeSourceSession(target, bounded, receive, signal, accounting);
      return {completed: true, closed};
    } catch (cause) {
      owned?.failed(cause, receiverRefused);
      const handle = (cause as {cleanupHandle?: Parameters<typeof observePhysicalCleanup>[0]} | null)?.cleanupHandle;
      const confirmClosed = owned === undefined ? observePhysicalCleanup(handle, closed)
        : () => handle === undefined ? closed() : !handle.status().pending;
      return {completed: false, closed: confirmClosed};
    }
  };
}
