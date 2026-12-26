// Pure, lightweight Connector configuration. Importing this module never loads
// the SDK, reads a database, or grants access to a source or runtime verifier.
import {boundedTransport} from './transport-bounds.mjs';

type LimitInput = Readonly<Record<string, number | undefined>>;
export class DuckDBTransportError extends Error {
  declare code: string;
  constructor(code: string, options?: ErrorOptions) { super(code, options); this.name = 'DuckDBTransportError'; this.code = code; }
}

export function validateLimits(limits: LimitInput) {
  limits = { ...limits };
  if (limits.cancelWaitMs !== undefined &&
      (!Number.isSafeInteger(limits.cancelWaitMs) || limits.cancelWaitMs < 0 || limits.cancelWaitMs > 2147483647)) {
    throw new DuckDBTransportError('InvalidLimits');
  }
  for (const name of ['maxRows', 'maxCells', 'maxTransportBytes', 'maxSqlBytes', 'maxParameters', 'maxColumns', 'memoryBytes', 'threads']) {
    if (!Number.isSafeInteger(limits[name]) || limits[name]! < (['memoryBytes', 'threads'].includes(name) ? 1 : 0)) {
      throw new DuckDBTransportError('InvalidLimits');
    }
  }
  for (const name of ['maxChunkRows', 'maxChunkBytes']) {
    if (limits[name] !== undefined && (!Number.isSafeInteger(limits[name]) || limits[name]! < 1)) {
      throw new DuckDBTransportError('InvalidLimits');
    }
  }
  if (limits.maxContainerBytes !== undefined &&
      (!Number.isSafeInteger(limits.maxContainerBytes) || limits.maxContainerBytes < 1 ||
        !boundedTransport(limits))) {
    throw new DuckDBTransportError('InvalidLimits');
  }
  const {maxSingleRowBytes} = limits;
  if (maxSingleRowBytes !== undefined &&
      (!Number.isSafeInteger(maxSingleRowBytes) || limits.maxContainerBytes === undefined ||
        !boundedTransport(limits) || maxSingleRowBytes < limits.maxChunkBytes ||
        maxSingleRowBytes > limits.maxTransportBytes!)) {
    throw new DuckDBTransportError('InvalidLimits');
  }
  if (limits.maxSourceRows !== undefined &&
      (!Number.isSafeInteger(limits.maxSourceRows) || limits.maxSourceRows < 0)) {
    throw new DuckDBTransportError('InvalidLimits');
  }
  return Object.freeze(limits);
}
