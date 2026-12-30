import { DuckDBTransportError, validateLimits } from './configuration.mjs';
import {duckdbOperationTransportWindow} from './operation-runtime.mjs';

type LimitInput = Parameters<typeof validateLimits>[0];

// Reuse the selected receiver's real per-frame window in BOTH the quote and
// Session. Cumulative rows/cells/bytes and tighter explicit batches stay intact.
export function sourceTransportLimits(limits: LimitInput, maxChunkRows: number, maxChunkBytes: number) {
  limits = validateLimits(limits);
  const physical = (n: number) => Number.isSafeInteger(n) ? n : 0;
  let result = limits;
  if (!duckdbOperationTransportWindow(limits.maxRows!, limits.maxTransportBytes!,
    limits.maxChunkRows ?? -1, limits.maxChunkBytes ?? -1, limits.maxSingleRowBytes ?? -1,
    physical(maxChunkRows), physical(maxChunkBytes), (rows, bytes, single) => {
      result = Object.freeze({...limits, maxChunkRows: rows, maxChunkBytes: bytes,
        ...(single < 0 ? {} : {maxSingleRowBytes: single})});
    })) throw new DuckDBTransportError('InvalidLimits');
  return result;
}
