import type {openRetainedFileFixture, RetainedFileFixture} from '../../adapters/site-node/fixtures/retained-file.fixture.mjs';

type Writer = ReturnType<RetainedFileFixture['reserve']>;
type Sealed = Awaited<ReturnType<Writer['seal']>>;
type StoreOptions = Parameters<typeof openRetainedFileFixture>[0];
type FixtureOptions = {
  createStore: typeof openRetainedFileFixture; targetKey: string; failure: 'append' | 'seal';
};
type Lease = {key: string; physical: RetainedFileFixture; writers: Writer[]; sealed: Sealed[]};

// Controlled physical failures of an actual retained Store. No completion,
// publication, accounting, or Run evidence is manufactured by this fixture.
export function graphSnapshotFailureStore({createStore, targetKey, failure}: FixtureOptions) {
  if (typeof createStore !== 'function' || typeof targetKey !== 'string' ||
      !['append', 'seal'].includes(failure)) throw new TypeError('InvalidSnapshotFailureFixture');
  const leases: Lease[] = [];
  let allowCleanup = false;
  let failedAppends = 0, lostSeals = 0, refusedCleanups = 0;
  return Object.freeze({
    leases,
    counts: () => ({failedAppends, lostSeals, refusedCleanups}),
    permitCleanup: () => { allowCleanup = true; },
    async factory({key, bytes, frame, parentDirectory}: {
      key: string; bytes: StoreOptions['capacityBytes']; frame: StoreOptions['maxFrameBytes'];
      parentDirectory: StoreOptions['parentDirectory'];
    }) {
      const physical = await createStore({parentDirectory, capacityBytes: bytes,
        maxFrameBytes: frame, maxEntries: 1});
      const targeted = key === targetKey;
      const record: Lease = {key, physical, writers: [], sealed: []};
      leases.push(record);
      if (!targeted) return physical;
      return Object.freeze({
        status: () => physical.status(),
        reserve(maximum: Parameters<RetainedFileFixture['reserve']>[0]) {
          const writer = physical.reserve(maximum);
          record.writers.push(writer);
          if (!targeted) return writer;
          return Object.freeze({
            start: () => writer.start(),
            async append(part: Parameters<Writer['append']>[0]) {
              if (failure === 'append') {
                failedAppends++;
                throw new Error('InjectedGraphSnapshotAppendFailure');
              }
              return writer.append(part);
            },
            async seal(identity: Parameters<Writer['seal']>[0]) {
              // Lose the acknowledgement only after a real sealed body exists.
              const body = await writer.seal(identity);
              record.sealed.push(body);
              lostSeals++;
              throw new Error('InjectedGraphSnapshotSealAcknowledgementLost');
            },
          });
        },
        close: () => physical.close(),
        async cleanup() {
          if (targeted && !allowCleanup) {
            refusedCleanups++;
            throw new Error('InjectedGraphSnapshotCleanupPending');
          }
          return physical.cleanup();
        },
      });
    },
    async reclaim() {
      allowCleanup = true;
      for (const {physical} of leases) {
        physical.close();
        await physical.cleanup();
      }
    },
  });
}
