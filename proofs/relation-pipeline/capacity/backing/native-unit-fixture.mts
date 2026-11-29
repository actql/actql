import type {ArrayName, ArrayObservation} from './native-array.mjs';
import { mapRequestedExtent } from './native-extent.mjs';
type MapBounds = {capacity: Record<string, number>; entries: Record<string, number>};
type MapObservation = {owner: string; table: string; slots: number; entries: number; requestedBytes: string};

// Synthetic admission-test data, never implementation correspondence evidence.
export function nativeUnitFixture(bounds: MapBounds): Record<string, MapObservation> {
  return Object.fromEntries(Object.keys(bounds.capacity).map((name, i) => [name, {
    owner: String(1 + 2 * i), table: String(2 + 2 * i),
    slots: bounds.capacity[name], entries: bounds.entries[name],
    requestedBytes: mapRequestedExtent(bounds.capacity[name], bounds.entries[name]).toString(),
  }]));
}

// Synthetic one-point Array descriptors for validator negatives, not FFI evidence.
export function nativeArrayUnitFixture(bounds: Record<ArrayName, number | bigint>): Record<string, ArrayObservation> {
  const names: ArrayName[] = ['inputNames', 'outputNames', 'rowSources', 'snapshot', 'sortedIndices'];
  return Object.fromEntries(names.map((name, i) => {
    const slots = Number(bounds[name]), bytes = name === 'sortedIndices' ? 4 : 8;
    return [name, { owner: String(100 + 2 * i), backing: slots === 0 && bytes === 8 ? '999' : String(101 + 2 * i), slots,
      length: slots, elementBytes: bytes, ownerBytes: '24', backingBytes: String(8 + slots * bytes),
      ownerStatic: false, backingStatic: slots === 0 }];
  }));
}
