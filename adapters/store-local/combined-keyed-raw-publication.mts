import {mkdir, readdir} from 'node:fs/promises';
import {join} from 'node:path';
import {createPreparedCustodyQueue} from './prepared-custody-queue.mjs';
import {createPreparedHolderRegistry} from './prepared-holder-owner.mjs';
import {createPreparedObjectOwnership} from './prepared-object-ownership.mjs';
import {createPhysicalHoldingObjectVerifier, createPhysicalHoldingReaders, createPhysicalHoldingRecordReader,
  physicalHoldingReferencesMaterial, type SelectedPhysicalHoldingRecord} from './physical-holding-record-reader.mjs';
import {createPhysicalHoldingLifecycle, createPhysicalHoldingRecordWriter,
  type ActivePhysicalRecordWriter} from './physical-holding-record-writer.mjs';
import {createPublicationCustodyRecords} from './publication-custody-records.mjs';
import {recoverPublicationPhysicalUsage} from './publication-index-startup.mjs';
import {createPublicationObjectConsumer} from './publication-object-consumer.mjs';
import {createPublicationObjectVerifier, type SemanticReader} from './publication-object-verifier.mjs';
import {createPublicationObjectWrites} from './publication-object-writes.mjs';
import {createPublicationPhysicalAccounting} from './publication-physical-accounting.mjs';
import type {bindPublicationPhysicalObjects} from './publication-physical-objects.mjs';
import {createPhysicalPublicationSemanticReader} from './publication-semantic-reader.mjs';
import {createPublicationSemanticWrites} from './publication-semantic-writes.mjs';
import {recoverPublicationObjectStaging} from './publication-store-bootstrap.mjs';
import {cidHex, exactUtf8WireMatches, fail, syncDirectoryPath} from './publication-store-io.mjs';
import {createPrivatePublicationEvidence, type ReadModelRawResponseDescriptor} from './publication-store-private-evidence.mjs';
import {physicalContentReadWindowBytes} from './publication-store.mjs';

type PhysicalObjects = ReturnType<typeof bindPublicationPhysicalObjects>;
type Removal = NonNullable<Awaited<ReturnType<ReturnType<typeof createPublicationPhysicalAccounting>['rememberPhysicalRemoval']>>>;
type PreparedOriginal = Parameters<Parameters<typeof createPreparedObjectOwnership<Removal>>[1]['register']>[1];
type Configuration = Readonly<{directory: string; storeAuthorityCid: string; privateEvidenceKey?: Uint8Array;
  capacityBytes: number; maxObjects: number; maxObjectBytes: number}>;

// This child borrows the Publisher's original SQLite transaction owner. Its
// filesystem writer and encryption use the existing private holding format.
export function bindCombinedKeyedRawPublication(
  configuration: Configuration, physical: PhysicalObjects, assertCurrent: () => undefined,
  readOpeningDirectory: (path: string) => Promise<readonly string[]> = readdir,
  otherUsage?: () => Readonly<{bytes: bigint; objects: bigint}>,
) {
  const root = configuration.directory;
  const objects = join(root, 'objects'), staging = join(root, 'staging');
  const custodies = join(root, 'prepared-custody'), contracts = join(root, 'contracts');
  const holdings = join(root, 'physical-holdings'), deletions = join(root, 'physical-holding-deletions');
  const objectPath = (cid: unknown) => join(objects, cidHex(cid));
  const contractPath = (cid: unknown) => join(contracts, `${cidHex(cid)}.json`);
  const physicalHoldingPath = (cid: unknown) => join(holdings, `${cidHex(cid)}.json`);
  const physicalHoldingDeletionPath = (cid: unknown) => join(deletions, `${cidHex(cid)}.json`);
  const syncDirectory = syncDirectoryPath;
  const currentDeliveryIndex = () => physical.rows;
  const preparedObjects: Parameters<typeof createPreparedObjectOwnership<Removal>>[0] = new Map();
  const preparedObjectOwners = createPreparedHolderRegistry<PreparedOriginal>(() => fail('InvalidPublicationPreparedOwner'));
  const reclaimableCustodies: Parameters<typeof createPublicationCustodyRecords>[5] = new Map();
  const pendingPhysicalHoldingDeletions: Parameters<typeof createPhysicalHoldingLifecycle<PreparedOriginal, Removal>>[3]['pendingPhysicalHoldingDeletions'] = new Map();
  const activePhysicalHoldingReaders = new Map<string, number>();
  const activePhysicalRecordWriters = new Set<ActivePhysicalRecordWriter>();
  const activeSemanticReaders = new Set<SemanticReader>();
  const reclaimingMaterialCids = new Set<unknown>();
  let closed = false, capacityReady = false, closeFlight: Promise<true> | undefined, opening: Promise<void> | undefined;
  const active = () => {
    assertCurrent();
    if (closed || closeFlight !== undefined) fail('PublicationStoreClosed');
  };
  let retention: Promise<unknown> = Promise.resolve();
  const materialRetentionCurrent = () => retention;
  const retainMaterialOperation = (operation: Promise<unknown>) => { retention = operation; };
  const accounting = createPublicationPhysicalAccounting(objects, syncDirectory, currentDeliveryIndex, (cid, original) => {
    const group = preparedObjects.get(cid);
    if (writeState.reservedObjects !== 0 || activePhysicalRecordWriters.size !== 0 ||
        activePhysicalHoldingReaders.size !== 0 || activeSemanticReaders.size !== 0 ||
        accounting.unconfirmedPhysicalInstalls.has(cid) ||
        (group !== undefined && (group.holders.size !== 0 || group.commitOwners.size !== 0))) {
      fail('PublicationStoreCleanupPending');
    }
    const prior = physical.rows.physicalObject(cid, {priorLifetime: true});
    if (prior?.byte_count !== original.byte_count || prior?.device !== original.device || prior?.inode !== original.inode) {
      fail('PublicationObjectAccountingMismatch');
    }
  });
  const writeState = {
    get objectCount() { return accounting.capacityUsage.objectCount; },
    get storedBytes() { return accounting.capacityUsage.storedBytes; },
    otherUsage, reservedBytes: 0, reservedObjects: 0,
    get materialRetentionBusy() { return retention; },
    set materialRetentionBusy(operation: Promise<unknown>) { retention = operation; },
  };
  const writePhysicalHoldingRecord = createPhysicalHoldingRecordWriter(staging, syncDirectory, activePhysicalRecordWriters);
  const verifyObject = createPublicationObjectVerifier(configuration, objectPath, cidHex, active,
    activeSemanticReaders, physicalContentReadWindowBytes);
  const reader = createPhysicalHoldingRecordReader(configuration, ['publication-private', 'content']);
  const readPhysicalHolding = (cid: string) => reader.readPhysicalHoldingAt(physicalHoldingPath(cid), cid);
  const readPhysicalHoldingDeletion = (cid: string) => reader.readPhysicalHoldingAt(physicalHoldingDeletionPath(cid), cid);
  const materialHasLiveReference = (cid: unknown) => physicalHoldingReferencesMaterial(holdings, cid, reader.readPhysicalHoldingAt);
  const custody = createPublicationCustodyRecords(configuration, custodies, objects, contracts,
    /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.json$/u, reclaimableCustodies, {
      objectPath, currentDeliveryIndex, materialRetentionCurrent, retainMaterialOperation,
      custodyPath: token => join(custodies, `${token}.json`), contractPath,
      syncDirectory, writePhysicalHoldingRecord, ...accounting, materialHasLiveReference, verifyObject,
    });
  const {createObjectWriter, reserveObjectCapacity} = createPublicationObjectWrites(configuration, staging, objects, writeState,
    reclaimingMaterialCids, accounting.physicalRetirementFences, {
      active, syncDirectory, objectPath, currentDeliveryIndex, ...accounting, verifyObject, ...custody,
    });
  const prepared = createPreparedObjectOwnership<Removal>(preparedObjects, preparedObjectOwners,
    createPreparedCustodyQueue(), writeState, {
      createObjectWriter, objectPath, ...accounting, verifyObject, ...custody, materialHasLiveReference,
    });
  const verifyPhysicalHoldingObjects = createPhysicalHoldingObjectVerifier(verifyObject);
  const consumeObject = createPublicationObjectConsumer(configuration, objectPath, cidHex, active,
    physicalContentReadWindowBytes);
  const holdingReaders = createPhysicalHoldingReaders(active, cidHex, readPhysicalHolding, readPhysicalHoldingDeletion,
    verifyPhysicalHoldingObjects, activePhysicalHoldingReaders, consumeObject);
  const holding = createPhysicalHoldingLifecycle<PreparedOriginal, Removal>(configuration, holdings, deletions, {
    active, cidHex, ...reader, readPhysicalHolding, readPhysicalHoldingDeletion, verifyPhysicalHoldingObjects,
    preparedObjectOwners, preparedObjects, ...prepared, writePhysicalHoldingRecord,
    physicalHoldingPath, physicalHoldingDeletionPath, objectPath, syncDirectory,
    activePhysicalRecordWriters, activePhysicalHoldingReaders, ...holdingReaders, pendingPhysicalHoldingDeletions,
    materialRetentionCurrent, retainMaterialOperation, materialHasLiveReference, ...accounting,
  });
  const {putSemantic} = createPublicationSemanticWrites(configuration,
    {stagingDirectory: staging, objectsDirectory: objects, contractsDirectory: contracts}, activePhysicalRecordWriters,
    reclaimingMaterialCids, accounting.physicalRetirementFences, {
      active, cidHex, currentDeliveryIndex, objectPath, contractPath, ...accounting, syncDirectory,
      reserveObjectCapacity, verifyObject, exactUtf8WireMatches, reclaimNativePreparation: custody.reclaimNativePreparation,
    });
  const readPhysicalSemantic = createPhysicalPublicationSemanticReader(configuration, activeSemanticReaders,
    physicalContentReadWindowBytes, {contractPath, objectPath});
  const evidencePorts = {
    active, cidHex, readPhysicalHolding, readPhysicalHoldingDeletion, ...holdingReaders, ...holding,
    materialRetentionCurrent, retainMaterialOperation, ...prepared, exactUtf8WireMatches,
  };
  const {preparePrivateEvidence, confirmPrivateEvidence, readPrivateEvidence,
    prepareLookupRawEvidence, confirmLookupRawEvidence, prepareModelRawEvidence,
    confirmModelRawEvidence, confirmModelRawCaptureOriginals, readModelRawResponseDescriptor} =
    createPrivatePublicationEvidence(configuration, [], evidencePorts);
  function tableEffectEvidence(key: Uint8Array) {
    const {preparePrivateEvidence, confirmPrivateEvidence, readPrivateEvidence} =
      createPrivatePublicationEvidence({...configuration, privateEvidenceKey: key}, [], evidencePorts);
    type ReadPorts = Parameters<typeof readPrivateEvidence>;
    const readTableEffectEvidence = <Value,>(name: 'effect_capture', semanticCid: string, holdingCid: string,
        consume?: (plaintext: Buffer, read: Parameters<ReadPorts[3]>[1]) => Value, beforeRead?: ReadPorts[4]) => {
      if (name !== 'effect_capture') return fail('InvalidPublicationPrivateEvidence');
      if (consume === undefined) return readPrivateEvidence(name, semanticCid, holdingCid);
      return readPrivateEvidence(name, semanticCid, holdingCid, consume, beforeRead);
    };
    return Object.freeze({
      preparePrivateEvidence(name: 'effect_capture', wire: string, semanticCid: string) {
        if (name !== 'effect_capture') return fail('InvalidPublicationPrivateEvidence');
        return preparePrivateEvidence(name, wire, semanticCid);
      },
      confirmPrivateEvidence(binding: Parameters<typeof confirmPrivateEvidence>[0]) {
        if ((binding as Readonly<{name?: unknown}> | null)?.name !== 'effect_capture') {
          return fail('InvalidPublicationPrivateEvidence');
        }
        return confirmPrivateEvidence(binding);
      },
      readPrivateEvidence: readTableEffectEvidence as typeof readPrivateEvidence,
      inspectPhysicalHolding: holdingReaders.inspectPhysicalHolding,
      commitPhysicalHolding: holding.commitPhysicalHolding,
    });
  }
  function initialize() {
    active();
    return opening ??= (async () => {
      for (const directory of [objects, staging, custodies, contracts, holdings, deletions]) {
        await mkdir(directory, {recursive: true, mode: 0o700});
      }
      await recoverPublicationObjectStaging(staging, readOpeningDirectory, syncDirectory);
      accounting.accountPhysicalUsage(await recoverPublicationPhysicalUsage(physical.rows,
        configuration, objects, readOpeningDirectory, syncDirectory, accounting.physicalOriginal));
      capacityReady = true;
      for (const original of physical.rows.pendingPhysicalObjects()) await custody.reclaimNativePreparation(original);
      await custody.recoverPreparedCustodies();
      await holding.recoverPhysicalHoldingDeletions();
      if (writeState.storedBytes > configuration.capacityBytes || writeState.objectCount > configuration.maxObjects) {
        fail('PublicationStoreCapacity');
      }
    })();
  }
  const readModelRawDescriptor: ReadModelRawResponseDescriptor = async (semanticCid, holdingCid, consume, beforeRead) => {
    await initialize();
    return readModelRawResponseDescriptor(semanticCid, holdingCid, consume, beforeRead);
  };
  return Object.freeze({
    storeAuthorityCid: configuration.storeAuthorityCid,
    initialize,
    usage() {
      if (!capacityReady) {
        const stored = physical.inspect();
        return {bytes: BigInt(stored.bytes), objects: BigInt(stored.objects)};
      }
      return {bytes: BigInt(writeState.storedBytes) + BigInt(writeState.reservedBytes),
        objects: BigInt(writeState.objectCount) + BigInt(writeState.reservedObjects)};
    },
    async capturedContent() {
      await initialize();
      return {createPreparedObjectWriter: prepared.createPreparedObjectWriter,
        inspectPhysicalHolding: holdingReaders.inspectPhysicalHolding, consumePhysicalHolding: holdingReaders.consumePhysicalHolding,
        commitPhysicalHolding: holding.commitPhysicalHolding, retirePhysicalHolding: holding.retirePhysicalHolding,
        preparePrivateEvidence, confirmPrivateEvidence, readPrivateEvidence};
    },
    async withTableEffectEvidence<Value>(key: Uint8Array,
        use: (evidence: ReturnType<typeof tableEffectEvidence>) => Value): Promise<Awaited<Value>> {
      await initialize();
      return await use(tableEffectEvidence(key));
    },
    async retireTableEffectCapture(capture: SelectedPhysicalHoldingRecord) {
      await initialize();
      const cid = capture.holding_cid;
      const current = await readPhysicalHolding(cid) ?? await readPhysicalHoldingDeletion(cid);
      if (current === undefined) return;
      if (capture.namespace !== 'publication-private' || capture.objects.length !== 1 ||
          JSON.stringify(current) !== JSON.stringify(capture)) return fail('EffectCaptureCleanupPending');
      const retired = await holding.retirePhysicalHolding(cid);
      if (!retired.deleted) return fail('EffectCaptureCleanupPending');
    },
    async retryTableCaptureRetirements() {
      active();
      for (const cleanup of pendingPhysicalHoldingDeletions.values()) await cleanup.retry();
    },
    async putSemantic(...args: Parameters<typeof putSemantic>) {
      await initialize();
      return putSemantic(...args);
    },
    async prepareModelRawEvidence(...args: Parameters<typeof prepareModelRawEvidence>) {
      await initialize();
      return prepareModelRawEvidence(...args);
    },
    async confirmModelRawEvidence(...args: Parameters<typeof confirmModelRawEvidence>) {
      await initialize();
      return confirmModelRawEvidence(...args);
    },
    readModelRawResponseDescriptor: readModelRawDescriptor,
    async confirmModelRawCaptureOriginals(originals: unknown, authority: string | undefined) {
      await initialize();
      return confirmModelRawCaptureOriginals(async cid => {
        active();
        return (await readPhysicalSemantic(cid)).bytes;
      }, originals, authority);
    },
    async prepareLookupRawEvidence(...args: Parameters<typeof prepareLookupRawEvidence>) {
      await initialize();
      return prepareLookupRawEvidence(...args);
    },
    async confirmLookupRawEvidence(...args: Parameters<typeof confirmLookupRawEvidence>) {
      await initialize();
      return confirmLookupRawEvidence(...args);
    },
    async commitPhysicalHolding(...args: Parameters<typeof holding.commitPhysicalHolding>) {
      await initialize();
      return holding.commitPhysicalHolding(...args);
    },
    close() {
      if (closed) return Promise.resolve(true as const);
      return closeFlight ??= Promise.resolve().then(async () => {
        // The operation retains its opening error. Close still drains its actual owners.
        if (opening !== undefined) await Promise.allSettled([opening]);
        for (const writer of activePhysicalRecordWriters) {
          if (writer.failed) await writer.cleanup?.retry();
        }
        if (writeState.reservedObjects !== 0 || preparedObjects.size !== 0 || reclaimableCustodies.size !== 0 ||
            pendingPhysicalHoldingDeletions.size !== 0 || activePhysicalHoldingReaders.size !== 0 ||
            accounting.physicalRemovalOriginals.size !== 0 || accounting.physicalRemovalAcquisitions.size !== 0) {
          fail('PublicationStoreCleanupPending');
        }
        for (const reader of activeSemanticReaders) await reader.cleanup?.retry();
        if (activeSemanticReaders.size !== 0 || activePhysicalRecordWriters.size !== 0) fail('PublicationStoreCleanupPending');
        physical.seal();
        configuration.privateEvidenceKey?.fill(0);
        closed = true;
        return true as const;
      }).finally(() => { closeFlight = undefined; });
    },
  });
}
