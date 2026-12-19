import {sourceTransportLimits} from './physical-capacity.mjs';
import {observePhysicalCleanup, resolveLocalSourceFile, withAdmittedSourceDatabase} from './session.mjs';
import {sourceFieldsFrame, type SourceLimits} from './source-acquisition.mjs';
import {DuckDBTransportError} from './configuration.mjs';

type PhysicalStatement = Readonly<{sql: string; parameters: readonly string[]}>;
type PhysicalCommand = (statement: PhysicalStatement, fields: (wire: string) => boolean,
  chunk: (rows: number, wire: string) => boolean) => Promise<boolean>;

export function bindCooperativeDuckDBRead(limits: SourceLimits, signal?: AbortSignal) {
  return async (path: string, memoryBytes: bigint, maxChunkRows: number, maxChunkBytes: number,
    read: (command: PhysicalCommand) => Promise<boolean>, requireCurrent: () => boolean,
    start?: () => boolean, charge?: (bytes: bigint) => boolean) => {
    let started = false;
    let stopped = false;
    const closed = () => !started || stopped;
    const accounting = {
      started() {
        if (!requireCurrent() || start?.() === false) throw new DuckDBTransportError('UnauthorizedSource');
        started = true;
      },
      chargeTransfer(bytes: number) {
        if (charge?.(BigInt(bytes)) === false) throw new DuckDBTransportError('ReceiptRefused');
      },
      settled(confirmed: boolean) { stopped = confirmed; },
    };
    try {
      const pathOnDisk = await resolveLocalSourceFile(path);
      const bounded = sourceTransportLimits({...limits, memoryBytes: Number(memoryBytes)}, maxChunkRows, maxChunkBytes);
      await withAdmittedSourceDatabase(pathOnDisk, bounded, async session => {
        const accepted = await read(async (statement, fields, chunk) => {
          await session.command(statement.sql, statement.parameters.map(parameter => JSON.parse(parameter)), frame => {
            if (!chunk(frame.rowCount, JSON.stringify(frame.columns))) throw new DuckDBTransportError('ReceiptRefused');
          }, false, 'ordinary', received => {
            if (!fields(sourceFieldsFrame(received))) throw new DuckDBTransportError('ReceiptRefused');
          });
          return true;
        });
        if (!accepted) throw new DuckDBTransportError('ReceiptRefused');
      }, signal, accounting);
      return {completed: true, closed};
    } catch (cause) {
      const handle = (cause as {cleanupHandle?: Parameters<typeof observePhysicalCleanup>[0]} | null)?.cleanupHandle;
      return {completed: false, closed: observePhysicalCleanup(handle, closed)};
    }
  };
}
