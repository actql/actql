import {DuckDBVarCharVector} from '@duckdb/node-api';
import sdk from '@duckdb/node-api/package.json' with {type: 'json'};
import {DuckDBTransportError} from './configuration.mjs';
import {boundedVectorVersion} from './transport-bounds.mjs';
import type {DuckDBVector} from '@duckdb/node-api';
import type {PhysicalType} from './physical-values.mjs';

type PinnedVarCharLayout = Readonly<{
  dataView?: unknown;
  validity?: {itemValid(row: number): boolean};
}>;

export function assertBoundedVectorRuntime() {
  if (sdk.version !== boundedVectorVersion) throw new DuckDBTransportError('UnsupportedBoundedVectorRuntime');
}

// Neo's public getItem() decodes VARCHAR before callers can inspect its size.
// This narrowly pinned adaptation reads only the length/validity metadata used
// by that same SDK decoder. No pointer is dereferenced here, and no ActQL value
// law is implemented. The 16-byte string descriptor and little-endian length
// must be re-audited together with the SDK pin; unknown layouts fail closed.
export function boundedVectorItem(vector: DuckDBVector, row: number, type: PhysicalType, maxBytes: number) {
  if (!boundedVectorItemFits(vector, row, type, maxBytes)) throw new DuckDBTransportError('ChunkBytes');
  return vector.getItem(row);
}

export function boundedVectorItemFits(vector: DuckDBVector, row: number, type: PhysicalType, maxBytes: number) {
  if (type.id === 'VARCHAR') {
    const {dataView, validity} = vector as PinnedVarCharLayout;
    if (!(vector instanceof DuckDBVarCharVector) || !(dataView instanceof DataView) ||
        typeof validity?.itemValid !== 'function' || !Number.isSafeInteger(row) || row < 0 ||
        row >= vector.itemCount || dataView.byteLength !== vector.itemCount * 16) {
      throw new DuckDBTransportError('UnsupportedBoundedVectorRuntime');
    }
    return !validity.itemValid(row) || dataView.getUint32(row * 16, true) <= maxBytes;
  }
  return true;
}
