import {lstatSync} from 'node:fs';
import {readdir} from 'node:fs/promises';
import {join} from 'node:path';
import {throwSqliteInitializationFailure} from '../host-common/sqlite-transaction.mjs';
import {retainOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import {admitExistingStoreFormat, createStoreContract, publicationStoreContract}
  from '../store-local/publication-store-format.mjs';
import {validateConfiguration} from '../store-local/publication-store-inputs.mjs';
import {fail, readBounded, syncDirectoryPath} from '../store-local/publication-store-io.mjs';
import {beginPreparedStoreAdoption, releasePreparedOwnership, retainPreparedStoreAdoptionFailure}
  from '../store-local/prepared-publication-store-ownership.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {bindNodeValuesPayloadStorage} from './client-values-payload-storage.mjs';
import type {openOrdinaryValuesState} from './ordinary-values-journal-adoption.mjs';

type State = ReturnType<typeof openOrdinaryValuesState>['publisher'];
type Physical = ReturnType<State['openDatabase']>;

export async function openOrdinaryValuesPublisher(
  state: State, owner: object, supplied: unknown, authorityCid: string,
  support: Parameters<State['openDatabase']>[0], assertHostCurrent: () => undefined,
) {
  const configuration = validateConfiguration(supplied);
  const directory = join(state.root, 'publication');
  if (configuration.directory !== directory || configuration.storeAuthorityCid !== authorityCid ||
      configuration.privateEvidenceKey !== undefined) fail('InvalidPublicationStoreConfiguration');
  const prepared = beginPreparedStoreAdoption(owner)!;
  const current = () => {
    assertHostCurrent();
    state.assertCurrent();
    if (prepared.root !== directory || prepared.phase !== 'adopting' || prepared.closing ||
        prepared.ownership === undefined) fail('PublicationStoreOwnershipLost');
  };
  let physical: Physical | undefined;
  function closeDatabase(): undefined {
    if (physical !== undefined) {
      physical.close();
      physical = undefined;
    }
    return undefined;
  }
  try {
    current();
    const contract = publicationStoreContract(authorityCid);
    const marker = join(directory, 'store.json');
    const bytes = Buffer.from(JSON.stringify(contract), 'utf8');
    const readDirectory = prepared.directoryBootstrap?.readDirectory ?? readdir;
    const readMarker = (path: string) => readBounded(path, bytes.byteLength);
    await prepared.ownership!.assertCurrent();
    await admitExistingStoreFormat(directory, marker, contract, bytes, prepared, readDirectory, readMarker);
    current();
    await createStoreContract(directory, marker, bytes, configuration, readMarker, syncDirectoryPath);
    current();
    const before = lstatSync(marker, {bigint: true, throwIfNoEntry: false});
    if (before?.isFile() !== true) return fail('PublicationStoreAuthorityMismatch');
    function assertMarkerCurrent() {
      const latest = lstatSync(marker, {bigint: true, throwIfNoEntry: false});
      if (latest?.isFile() !== true || latest.dev !== before!.dev || latest.ino !== before!.ino ||
          latest.size !== before!.size || latest.ctimeNs !== before!.ctimeNs || latest.mtimeNs !== before!.mtimeNs) {
        fail('PublicationStoreAuthorityMismatch');
      }
    }
    if (!(await readMarker(marker)).equals(bytes)) fail('PublicationStoreAuthorityMismatch');
    current();
    assertMarkerCurrent();
    const original = state.openDatabase(support);
    physical = original;
    await prepared.ownership!.qualifyExecutionOwner();
    current();
    assertMarkerCurrent();
    if (prepared.ownership!.executionReceipt() === undefined) fail('PublicationStoreOwnershipLost');
    let closing = false, closed = false, closingFlight: Promise<true> | undefined;
    const payloadChildren = new Set<() => Promise<boolean>>();
    const view = Object.freeze({
      storeAuthorityCid: authorityCid,
      status: () => Object.freeze({closed, pending: !closed}),
      close(): Promise<true> {
        if (closed) return Promise.resolve(true);
        if (closingFlight !== undefined) return closingFlight;
        closing = true;
        closingFlight = Promise.resolve().then(async () => {
          for (const close of payloadChildren) {
            if (await close() !== true) fail('PublicationStoreCleanupPending');
            payloadChildren.delete(close);
          }
          closeDatabase();
          if (await releasePreparedOwnership(prepared) !== true) fail('PublicationStoreCleanupPending');
          closed = true;
          return true as const;
        }).finally(() => {closingFlight = undefined;});
        return closingFlight;
      },
    });
    function assertOwnerCurrent(): undefined {
      assertHostCurrent();
      if (closing || physical !== original || prepared.phase !== 'adopted') fail('PublicationStoreOwnershipLost');
      return undefined;
    }
    retainOriginalLocalPublisherDatabase(view, prepared, authorityCid, assertOwnerCurrent, () => {
      assertMarkerCurrent();
      return original.observePhysical().database;
    });
    prepared.phase = 'adopted';
    const capacity = Object.freeze({maxBytes: BigInt(configuration.capacityBytes),
      maxObjects: BigInt(configuration.maxObjects), maxReservations: BigInt(localSqliteFormat.ordinaryReservationLimit)});
    return Object.freeze({view, database: original,
      preparePayloadReader(requireCurrent: () => undefined) {
        assertOwnerCurrent();
        const child = state.preparePayloadReader(() => {
          requireCurrent();
          assertOwnerCurrent();
          assertMarkerCurrent();
          return undefined;
        });
        const close = async () => {
          if ((await child.close()).pending !== false) return false;
          payloadChildren.delete(close);
          return true;
        };
        payloadChildren.add(close);
        return Object.freeze({start: child.start, close});
      },
      bindPayloadStorage(moon: unknown, requireCurrent: () => undefined, fundBody: (bytes: bigint) => boolean) {
        assertOwnerCurrent();
        const publisherCurrent = (): undefined => {
          requireCurrent();
          assertOwnerCurrent();
          assertMarkerCurrent();
          return undefined;
        };
        return bindNodeValuesPayloadStorage(moon, original, capacity, publisherCurrent, fundBody, name => {
          publisherCurrent();
          const physical = original.observePhysical();
          const child = state.preparePayloadArea(name, physical.managedRoot, () => {
            publisherCurrent();
            if (original.observePhysical() !== physical) fail('PublicationStoreOwnershipLost');
            return undefined;
          });
          payloadChildren.add(child.close);
          return child;
        });
      },
    });
  } catch (primary) {
    try {
      throwSqliteInitializationFailure({close: closeDatabase}, primary, 'publication-store');
    } catch (failure) {
      retainPreparedStoreAdoptionFailure(prepared, failure);
      throw failure;
    }
  }
}
