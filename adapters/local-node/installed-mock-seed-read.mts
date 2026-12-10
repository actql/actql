import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {bindCombinedMockSeedStore} from '../host-node/combined-mock-seed-store.mjs';

type SeedStore = ReturnType<typeof bindCombinedMockSeedStore>;
type Limits = Readonly<{maxBytes: number; maxNodes: number; maxDepth: number; maxRows: number}>;
type Runtime = Readonly<{
  clientProgramMockSeedRevisionForSnapshot(snapshot: Uint8Array, previous: Uint8Array | undefined, maxBytes: number): unknown;
  clientProgramProjectMockSeedRows(snapshot: Uint8Array, connection: string, resource: string,
    maxBytes: number, maxNodes: number, maxDepth: number, maxRows: number): unknown;
}>;
type SeedRead = Readonly<{runtime: Runtime; store: SeedStore; snapshot: Uint8Array; limits: Limits}>;

export function installedMockSeedStatus(store: SeedStore,
    runtime: Readonly<{clientProgramMockSeedRevisionStatus(body: Uint8Array): unknown}>) {
  const {body} = store.observe();
  if (body === null) return null;
  const status = checked(runtime.clientProgramMockSeedRevisionStatus(body));
  if (typeof status !== 'string') throw new TypeError('InvalidMockSeedRevision');
  return status;
}

// Run inside the selected managed Read, after admitting the original file and
// funding the bounded snapshot and page. The caller owns the RowRun admission.
export function acquireInstalledMockSeed<Result extends SynchronousRuntimeData>(
    {runtime, store, snapshot, limits}: SeedRead, admitRows: (page: unknown) => Result) {
  const observed = store.observe();
  let revision: unknown;
  try {
    revision = checked(runtime.clientProgramMockSeedRevisionForSnapshot(snapshot, observed.body ?? undefined, limits.maxBytes));
  } catch (error) {
    if (error instanceof Error && error.cause === 'MockSeedResetRequired') {
      throw Object.assign(new Error('The seed changed after writes. Reset the Mock installation before reading it.',
        {cause: error}), {code: 'MockSeedResetRequired'});
    }
    throw error;
  }
  if (revision !== undefined && !(revision instanceof Uint8Array)) {
    throw new TypeError('InvalidMockSeedRevision');
  }
  const page = checked(runtime.clientProgramProjectMockSeedRows(snapshot, store.connection, store.resource,
    limits.maxBytes, limits.maxNodes, limits.maxDepth, limits.maxRows));
  const result = admitRows(page);
  if (result !== null && (typeof result === 'object' || typeof result === 'function') && Reflect.has(result, 'then')) {
    throw new TypeError('MockSeedAdmissionMustBeSynchronous');
  }
  const current = revision === undefined ? observed.current() : observed.replace(revision);
  if (!current) throw Object.assign(new Error('MockSeedRevisionChanged'), {code: 'MockSeedRevisionChanged'});
  return result;
}
