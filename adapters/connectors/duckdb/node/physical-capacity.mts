import { DuckDBTransportError, validateLimits } from './configuration.mjs';
import {duckdbOperationFrameRows} from './operation-runtime.mjs';

type LimitInput = Parameters<typeof validateLimits>[0];

// Reuse the selected receiver's real per-frame window in BOTH the quote and
// Session. Cumulative rows/cells/bytes and tighter explicit batches stay intact.
export function sourceTransportLimits(limits: LimitInput, maxChunkRows: number, maxChunkBytes: number) {
  limits = validateLimits(limits);
  // A zero cumulative budget keeps its existing refusal/empty-input path;
  // there is no positive batch window to invent or reserve for it.
  if (limits.maxRows === 0 || limits.maxTransportBytes === 0) return limits;
  if (![maxChunkRows, maxChunkBytes].every(value => Number.isSafeInteger(value) && value > 0)) {
    throw new DuckDBTransportError('InvalidLimits');
  }
  const selectedRows = Math.min(limits.maxChunkRows ?? maxChunkRows, maxChunkRows);
  return Object.freeze({...limits,
    maxChunkRows: duckdbOperationFrameRows(limits.maxRows!, selectedRows),
    maxChunkBytes: Math.min(limits.maxChunkBytes ?? maxChunkBytes, maxChunkBytes, limits.maxTransportBytes!),
    ...(limits.maxSingleRowBytes === undefined ? {} : {
      maxSingleRowBytes: Math.min(limits.maxSingleRowBytes, maxChunkBytes),
    })});
}

export type DuckDBCapacityRuntime = Readonly<{
  duckdbNodeCapacityQuote(memory: bigint, transfer: bigint, cells: bigint, columns: bigint,
    parameters: bigint, sql: bigint, chunkRows: bigint, chunkBytes: bigint,
    singleton: bigint, containers: bigint): readonly [bigint, bigint] | readonly [];
}>;

export function computePhysicalCapacity(limits: LimitInput, moon: DuckDBCapacityRuntime) {
  limits = validateLimits(limits);
  const databaseBytes = BigInt(limits.memoryBytes!);
  const transferBytes = BigInt(limits.maxTransportBytes!);
  const [scratchBytes, executionBytes] = moon.duckdbNodeCapacityQuote(databaseBytes, transferBytes,
    BigInt(limits.maxCells!), BigInt(limits.maxColumns!), BigInt(limits.maxParameters!),
    BigInt(limits.maxSqlBytes!), BigInt(limits.maxChunkRows ?? 0), BigInt(limits.maxChunkBytes ?? 0),
    BigInt(limits.maxSingleRowBytes ?? 0), BigInt(limits.maxContainerBytes ?? 0));
  if (scratchBytes === undefined || executionBytes === undefined) throw new DuckDBTransportError('InvalidLimits');
  return Object.freeze({databaseBytes, scratchBytes, executionBytes, transferBytes});
}
