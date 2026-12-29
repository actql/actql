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
