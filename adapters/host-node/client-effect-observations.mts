import type {OwnerObservationSource} from './client-owner-observations.mjs';

type SavedStream = Readonly<{scopeCid: string; streamCid: string}>;
type ReadPage = Extract<OwnerObservationSource, {history: 'formal'}>['readPage'];
type SavedRuntime = Readonly<{
  clientNodeSavedEffectInventory(saved: object, maxWireBytes: number):
    Readonly<{streams: readonly SavedStream[]; limited: boolean}>;
  clientNodeSavedEffectSnapshot(stream: SavedStream): Readonly<{revision: number; state: string}>;
  clientNodeSavedEffectHistory(stream: SavedStream, after: NonNullable<Parameters<ReadPage>[0]['after']> | undefined,
    maxEntries: number, maxWireBytes: number): Awaited<ReturnType<ReadPage>>;
}>;

export function bindSavedEffectObservations(moon: unknown) {
  const runtime = moon as SavedRuntime;
  return (saved: object, maxWireBytes: number,
    authorize: OwnerObservationSource['authorize'], signed: boolean): OwnerObservationSource[] => {
    const inventory = runtime.clientNodeSavedEffectInventory(saved, maxWireBytes);
    const sources = inventory.streams.map((stream): OwnerObservationSource => {
      const source = {
        owner: {kind: 'effect' as const, scopeCid: stream.scopeCid, streamCid: stream.streamCid},
        authorize,
        readSnapshot() {
          const {revision, state} = runtime.clientNodeSavedEffectSnapshot(stream);
          return {revision, value: {state}};
        },
      };
      return signed ? {...source, history: 'formal', readPage: ({after, maxEntries, maxWireBytes}) =>
        runtime.clientNodeSavedEffectHistory(stream, after ?? undefined, maxEntries, maxWireBytes)}
        : {...source, history: 'not_provided'};
    });
    if (inventory.limited) sources.push({kind: 'problem', ownerKind: 'effect', problem: 'limit_exceeded', authorize});
    return sources;
  };
}
