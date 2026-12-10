import { DuckDBTransportError, validateLimits } from './configuration.mjs';
import {boundedTransport, maxNativeVectorRows} from './transport-bounds.mjs';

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
  return Object.freeze({...limits,
    maxChunkRows: Math.min(limits.maxChunkRows ?? maxChunkRows, maxChunkRows, limits.maxRows!),
    maxChunkBytes: Math.min(limits.maxChunkBytes ?? maxChunkBytes, maxChunkBytes, limits.maxTransportBytes!),
    ...(limits.maxSingleRowBytes === undefined ? {} : {
      maxSingleRowBytes: Math.min(limits.maxSingleRowBytes, maxChunkBytes),
    })});
}

// Count one pinned Neo vector and one delivered frame at the same time.
function containerBytes(cells: bigint, columns: bigint, parameters: bigint) {
  return (cells + columns + parameters) * 256n;
}

function boundedCells(limits: LimitInput & {maxChunkRows: number}, columns: bigint) {
  const cumulative = BigInt(limits.maxCells!);
  const frame = BigInt(limits.maxChunkRows) * columns;
  return (cumulative < frame ? cumulative : frame) + BigInt(maxNativeVectorRows) * columns;
}

export function checkContainerCapacity(limits: LimitInput, columns: number, parameters: number,
  retainedVectorRows = 0, frameRows = 0) {
  if (limits.maxContainerBytes === undefined) return;
  const cells = (BigInt(retainedVectorRows) + BigInt(frameRows)) * BigInt(columns);
  if (containerBytes(cells, BigInt(columns), BigInt(parameters)) > BigInt(limits.maxContainerBytes)) {
    throw new DuckDBTransportError('ContainerCapacity');
  }
}

// Host capacity policy for the bounded parameter/chunk representation. These
// allowances are not measured V8 heap bytes or an OS memory-limit guarantee.
// Transfer limits count serialized UTF-8 framing; allow simultaneous UTF-16 and
// serialization representations, plus bounded cell/column container capacity.
// Bounded mode also requires pre-decode variable-width checks in session.mjs.
export function computePhysicalCapacity(limits: LimitInput) {
  limits = validateLimits(limits);
  let framing = BigInt(limits.maxTransportBytes!) * 8n;
  let cells = BigInt(limits.maxCells!);
  if (boundedTransport(limits)) {
    // Encoded/decoded/escaped current frames, including one provisional cell.
    // UTF-8 string lengths are checked before SDK decoding; parameter and
    // metadata frames are bounded before native binding/result consumption.
    framing = BigInt(limits.maxChunkBytes) * 32n;
    // Only a fresh frame may escape the batch window. A singleton uses the
    // existing transport-byte representation allowance and never coexists
    // with a delivered batch or an escaped string created to count bytes.
    const singleRow = BigInt(limits.maxSingleRowBytes ?? 0) * 8n;
    if (singleRow > framing) framing = singleRow;
    if (limits.maxContainerBytes === undefined) {
      cells = boundedCells(limits, BigInt(limits.maxColumns!));
    }
  }
  const containers = limits.maxContainerBytes === undefined
    ? containerBytes(cells, BigInt(limits.maxColumns!), BigInt(limits.maxParameters!))
    : BigInt(limits.maxContainerBytes);
  const sql = BigInt(limits.maxSqlBytes!) * 4n;
  const scratchBytes = framing + containers + sql;
  const executionBytes = BigInt(limits.memoryBytes!) + scratchBytes;
  if (executionBytes > 9223372036854775807n) throw new DuckDBTransportError('InvalidLimits');
  return Object.freeze({
    databaseBytes: BigInt(limits.memoryBytes!), scratchBytes, executionBytes,
    transferBytes: BigInt(limits.maxTransportBytes!),
  });
}
