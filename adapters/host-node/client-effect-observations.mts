import type {OwnerObservationSource} from './client-owner-observations.mjs';

type SavedEffectObservationSources = (saved: object, maxWireBytes: number,
  authorize: OwnerObservationSource['authorize'], signed: boolean) => OwnerObservationSource[];

export function bindSavedEffectObservations(moon: unknown): SavedEffectObservationSources {
  return (moon as Readonly<{clientNodeSavedEffectObservationSources: SavedEffectObservationSources}>)
    .clientNodeSavedEffectObservationSources;
}
