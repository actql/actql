import {join} from 'node:path';
import {runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {checkNodePublicationCapacity} from '../host-common/runtime-result-delivery-control.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {bindCombinedKeyedRawPublication} from '../store-local/combined-keyed-raw-publication.mjs';
import {retainOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import {originalPublicationCapacity, validateConfiguration} from '../store-local/publication-store-inputs.mjs';
import {fail} from '../store-local/publication-store-io.mjs';
import {beginPreparedStoreAdoption, releasePreparedOwnership, retainPreparedStoreAdoptionFailure}
  from '../store-local/prepared-publication-store-ownership.mjs';
import {localSqliteFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {bindNodeValuesPayloadStorage} from './client-values-payload-storage.mjs';
import type {openOrdinaryValuesState} from './ordinary-values-journal-adoption.mjs';
import type {ScopedFacts} from './client-values-journal-bootstrap.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type NodeRemainingPublicationCapacity = () => Readonly<{bytes: bigint; objects: bigint}>;
type EvidenceStorage = Readonly<{
  key: Uint8Array;
  files: object;
  max_record_bytes: number;
  remaining_capacity: NodeRemainingPublicationCapacity;
  fund(bytes: bigint): boolean;
}>;

type NodeModelEvidenceLoan = <Value extends SynchronousRuntimeData>(
  use: (evidence: Omit<EvidenceStorage, 'fund'>) => Value,
) => Promise<Value>;
type NodeModelResourceCutEvidenceLoan = <Value extends SynchronousRuntimeData>(
  bounds: Readonly<{maxWireBytes: number; maxDirectoryEntries: number}>, current: () => void,
  use: (input: Omit<EvidenceStorage, 'fund'>, settlement: Omit<EvidenceStorage, 'fund'>,
    originalStateFiles: object) => Value,
) => Promise<Value>;

type State = ReturnType<typeof openOrdinaryValuesState>['publisher'];
type Physical = ReturnType<State['borrowDatabase']>;
type ContentRuntime = Readonly<{
  clientNodeModelEvidenceWireLimit(maximum: number): number;
  clientNodeAdmitsPhysicalHoldingNamespace(namespace: string): boolean;
  clientBindNodeModelEvidenceFiles(journal: ScopedFacts, root: string,
    capacity: ReturnType<NodeRemainingPublicationCapacity>): unknown;
  clientPrepareNodeOriginalModelRecoveryFiles(journal: ScopedFacts, checkpoints: string): object;
  clientCheckNodeOriginalModelRecoveryDirectory(files: object): unknown;
  clientCloseNodeOriginalModelRecoveryDirectory(files: object): boolean;
  clientBindNodeOriginalModelStateFiles(files: object, maxWireBytes: bigint, maxEntries: bigint): unknown;
  clientBorrowNodeOriginalModelRetirementFiles(files: object,
    fund: (bytes: bigint) => boolean, current: () => undefined, existing: object | undefined,
    retain: (files: object) => void): unknown;
  clientCheckNodeOriginalModelRetirementFiles(files: object): unknown;
  clientRetireNodeOriginalModelStatePage(files: object, saved: object, observedAt: string,
    after: string | undefined, fund: (bytes: bigint) => boolean, current: () => undefined): unknown;
  clientRecoverNodeGeneratedContent(journal: ScopedFacts, root: string): unknown;
  clientRecoverNodeResultStaging(journal: ScopedFacts, authority: string, device: bigint, inode: bigint,
    withFiles: ReturnType<State['preparePayloadReader']>['withReclamation'], current: () => void): unknown;
  clientBindNodeGeneratedContentStore(journal: ScopedFacts, root: string, authority: string,
    remainingCapacity: NodeRemainingPublicationCapacity, maxReservations: bigint, current: () => undefined): object;
}>;

export async function openOrdinaryValuesPublisher(
  state: State, owner: object, supplied: unknown, authorityCid: string,
  assertHostCurrent: () => undefined, moon: unknown, journal: ScopedFacts, skipGeneratedContentRecovery: boolean,
) {
  const configuration = validateConfiguration(supplied);
  const directory = join(state.root, 'publication');
  if (configuration.directory !== directory || configuration.storeAuthorityCid !== authorityCid ||
      configuration.privateEvidenceKey !== undefined) fail('InvalidPublicationStoreConfiguration');
  const prepared = beginPreparedStoreAdoption(owner)!;
  const current = () => {
    assertHostCurrent();
    state.assertOriginalStore();
    if (prepared.root !== directory || prepared.phase !== 'adopting' || prepared.closing ||
        prepared.ownership === undefined) fail('PublicationStoreOwnershipLost');
  };
  let physical: Physical | undefined;
  try {
    current();
    await prepared.ownership!.assertCurrent();
    current();
    const original = state.borrowDatabase();
    const results = join(state.root, localSqlitePublicationFormat.storeLocation.resultsDirectory);
    const runtime = moon as ContentRuntime;
    physical = original;
    prepared.ownership!.assertCurrent();
    current();
    if (state.kind === 'retained' && !skipGeneratedContentRecovery) {
      const database = original.observePhysical();
      const requireRecoveryCurrent = (): undefined => {
        current();
        if (original.observePhysical() !== database) fail('PublicationStoreOwnershipLost');
        return undefined;
      };
      const recovery = state.preparePayloadReader(requireRecoveryCurrent);
      let failure: Readonly<{cause: unknown}> | undefined;
      try {
        checked(runtime.clientRecoverNodeResultStaging(journal, authorityCid,
          database.database.device, database.database.inode, recovery.withReclamation, requireRecoveryCurrent));
      } catch (cause) {
        failure = {cause};
      }
      try {
        if ((await recovery.close()).pending) fail('PublicationStoreCleanupPending');
      } catch (cleanupError) {
        throw Object.assign(new Error('PublicationStoreCleanupPending', {cause: failure?.cause}), {
          code: 'PublicationStoreCleanupPending', cleanupError, cleanupPending: true,
          cleanupHandle: Object.freeze({status: recovery.status, retry: recovery.close}),
        });
      }
      if (failure !== undefined) throw failure.cause;
      checked(runtime.clientRecoverNodeGeneratedContent(journal, results));
    }
    let closing = false, closed = false, closingFlight: Promise<true> | undefined;
    const payloadChildren = new Set<() => Promise<boolean>>();
    const rawObjects = original.store.bindPhysicalObjects!(configuration.maxObjects, configuration.maxObjectBytes);
    let privateEvidence: ReturnType<typeof bindCombinedKeyedRawPublication> | undefined;
    function openPrivateEvidence(key: Uint8Array | undefined) {
      const selected = validateConfiguration({...supplied as object, storeAuthorityCid: authorityCid, privateEvidenceKey: key});
      const {maxObjects, maxObjectBytes} = selected;
      const child = bindCombinedKeyedRawPublication({directory, storeAuthorityCid: authorityCid,
        privateEvidenceKey: selected.privateEvidenceKey, maxObjects, maxObjectBytes, capacityBytes: selected.capacityBytes},
      rawObjects, assertOwnerCurrent, runtime.clientNodeAdmitsPhysicalHoldingNamespace, undefined,
      () => original.store.read(rows => rows.namespaceUsage('publication_payload') ?? {bytes: 0n, objects: 0n}));
      payloadChildren.add(child.close);
      return child;
    }
    function rawUsage() {
      if (rawObjects.recoveryRequired) fail('PublicationStoreCleanupPending');
      if (privateEvidence !== undefined) return privateEvidence.usage();
      const stored = rawObjects.inspect();
      return {bytes: BigInt(stored.bytes), objects: BigInt(stored.objects)};
    }
    let returning: Promise<void> | undefined;
    function returnDatabase(): Promise<void> {
      if (physical === undefined) return Promise.resolve();
      closing = true;
      return returning ??= Promise.resolve().then(async () => {
        for (const close of payloadChildren) {
          if (await close() !== true) fail('PublicationStoreCleanupPending');
          payloadChildren.delete(close);
        }
        physical = undefined;
      }).finally(() => {returning = undefined;});
    }
    const view = Object.freeze({
      storeAuthorityCid: authorityCid,
      privateEvidenceWireLimit() {
        assertOwnerCurrent();
        return runtime.clientNodeModelEvidenceWireLimit(Math.min(0x7fff_ffff, configuration.maxObjectBytes));
      },
      publicationCapacitySupports(requirement: unknown) {
        assertOwnerCurrent();
        const requested = originalPublicationCapacity(requirement);
        return original.store.read(rows => {
          const retained = rows.namespaceUsage('publication_payload');
          return checkNodePublicationCapacity(moon, retained ?? {bytes: 0n, objects: 0n},
            rawUsage(), requested, {bytes: BigInt(configuration.capacityBytes),
              objects: BigInt(configuration.maxObjects), maxObjectBytes: configuration.maxObjectBytes});
        });
      },
      status: () => Object.freeze({closed, pending: !closed}),
      close(): Promise<true> {
        if (closed) return Promise.resolve(true);
        if (closingFlight !== undefined) return closingFlight;
        closing = true;
        closingFlight = Promise.resolve().then(async () => {
          await returnDatabase();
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
      state.assertOriginalStore();
      return undefined;
    }
    retainOriginalLocalPublisherDatabase(view, prepared, authorityCid, assertOwnerCurrent,
      () => original.observePhysical().database);
    const capacity = Object.freeze({maxBytes: BigInt(configuration.capacityBytes),
      maxObjects: BigInt(configuration.maxObjects), maxReservations: BigInt(localSqliteFormat.ordinaryReservationLimit)});
    const remainingCapacity: NodeRemainingPublicationCapacity = () => {
      const raw = rawUsage();
      const bytes = capacity.maxBytes - raw.bytes, objects = capacity.maxObjects - raw.objects;
      return {bytes: bytes > 0n ? bytes : 0n, objects: objects > 0n ? objects : 0n};
    };
    const generatedContentStorage = runtime.clientBindNodeGeneratedContentStore(journal, results, authorityCid,
      remainingCapacity, capacity.maxReservations, assertOwnerCurrent);
    const files = checked(runtime.clientBindNodeModelEvidenceFiles(journal, results,
      {bytes: capacity.maxBytes, objects: capacity.maxObjects})) as object;
    const evidenceOriginal = {files, max_record_bytes: Math.min(0x7fff_ffff, configuration.maxObjectBytes),
      remaining_capacity: remainingCapacity};
    const selectCheckpointEvidenceKey = () => state.prepareContentEvidenceKey(moon, authorityCid, 'retained');
    function evidenceLoan(select: () => Uint8Array | Promise<Uint8Array>): NodeModelEvidenceLoan {
      return async use => {
        assertOwnerCurrent();
        const key = await select();
        try {
          assertOwnerCurrent();
          return use({...evidenceOriginal, key});
        } finally {
          key.fill(0);
        }
      };
    }
    const withCheckpointEvidenceKey = evidenceLoan(selectCheckpointEvidenceKey);
    const sourceCaptureStorage = state.sourceCaptureDirectory === undefined ? undefined :
      Object.freeze({directory: state.sourceCaptureDirectory, withKey: withCheckpointEvidenceKey,
        assertCurrent: assertOwnerCurrent});
    const checkpoints = join(state.root, 'checkpoints');
    const modelRecoveryFiles = runtime.clientPrepareNodeOriginalModelRecoveryFiles(journal, checkpoints);
    payloadChildren.add(async () => runtime.clientCloseNodeOriginalModelRecoveryDirectory(modelRecoveryFiles));
    let originalStateFiles: object | undefined;
    let retirementFiles: object | undefined;
    function bindModelResourceCutEvidenceKey(modelKey: Uint8Array | undefined): NodeModelResourceCutEvidenceLoan {
      return async (bounds, current, use) => {
        assertOwnerCurrent();
        current();
        checked(runtime.clientCheckNodeOriginalModelRecoveryDirectory(modelRecoveryFiles));
        const inputKey = await selectCheckpointEvidenceKey();
        let settlementKey: Uint8Array | undefined;
        try {
          assertOwnerCurrent();
          current();
          if (retirementFiles !== undefined) checked(runtime.clientCheckNodeOriginalModelRetirementFiles(retirementFiles));
          settlementKey = modelKey === undefined ? undefined : Uint8Array.from(modelKey);
          originalStateFiles ??= checked(runtime.clientBindNodeOriginalModelStateFiles(
            modelRecoveryFiles, BigInt(bounds.maxWireBytes), BigInt(bounds.maxDirectoryEntries))) as object;
          return use({...evidenceOriginal, key: inputKey},
            {...evidenceOriginal, key: settlementKey ?? inputKey}, originalStateFiles);
        } finally {
          settlementKey?.fill(0);
          inputKey.fill(0);
        }
      };
    }
    function preparePayloadReader(requireCurrent: () => undefined, transaction?: true) {
      assertOwnerCurrent();
      const child = state.preparePayloadReader(() => {
        requireCurrent();
        assertOwnerCurrent();
        return undefined;
      }, transaction);
      let closed = false;
      let closingReader: Promise<boolean> | undefined;
      const close = () => {
        if (closed) return Promise.resolve(true);
        return closingReader ??= child.close().then(observed => {
          if (observed.pending) return false;
          closed = true;
          payloadChildren.delete(close);
          return true;
        }).finally(() => { closingReader = undefined; });
      };
      payloadChildren.add(close);
      return Object.freeze({start: child.start, observeGeneration: child.observeGeneration,
        withReclamation: child.withReclamation, close, status: () => Object.freeze({pending: !closed})});
    }
    prepared.phase = 'adopted';
    prepared.recoveryReady = true;
    return Object.freeze({view, database: original, owner, returnDatabase, generatedContentStorage, withCheckpointEvidenceKey,
      sourceCaptureStorage,
      bindModelResourceCutEvidenceKey,
      prepareOriginalModelRetirement(fund: (bytes: bigint) => boolean) {
        return checked(runtime.clientBorrowNodeOriginalModelRetirementFiles(
          modelRecoveryFiles, fund, assertOwnerCurrent, originalStateFiles ?? retirementFiles,
          files => {retirementFiles = files;})) as object;
      },
      retireOriginalModelStatePage(saved: object, observedAt: string, after: string | undefined,
        fund: (bytes: bigint) => boolean) {
        assertOwnerCurrent();
        const files = originalStateFiles ?? retirementFiles;
        if (files === undefined) return fail('ModelEvidenceFileUnavailable');
        return runtimeUnboxedReferenceOption(checked(runtime.clientRetireNodeOriginalModelStatePage(
          files, saved, observedAt, after, fund, assertOwnerCurrent))) as string | undefined;
      },
      bindModelEvidenceKey(key: Uint8Array | undefined) {
        return key === undefined ? withCheckpointEvidenceKey : evidenceLoan(() => Uint8Array.from(key));
      },
      privateEvidenceRecoveryRequired: () => rawObjects.recoveryRequired,
      bindPrivateEvidence(key: Uint8Array | undefined) {
        assertOwnerCurrent();
        if (privateEvidence !== undefined) fail('PublicationStoreOwnershipLost');
        return privateEvidence = openPrivateEvidence(key);
      },
      authorityInScope() {
        assertOwnerCurrent();
        return authorityCid;
      },
      preparePayloadReader,
      bindPayloadStorage(moon: unknown, requireCurrent: () => undefined, fundBody: (bytes: bigint) => boolean) {
        assertOwnerCurrent();
        const publisherCurrent = (): undefined => {
          requireCurrent();
          assertOwnerCurrent();
          return undefined;
        };
        return bindNodeValuesPayloadStorage(moon, original, journal, capacity, publisherCurrent, assertOwnerCurrent,
          fundBody, rawUsage, name => {
            publisherCurrent();
            const physical = original.observePhysical();
            const child = state.preparePayloadArea(name, physical.managedRoot, () => {
              publisherCurrent();
              if (original.observePhysical() !== physical) fail('PublicationStoreOwnershipLost');
              return undefined;
            });
            payloadChildren.add(child.close);
            return child;
          }, preparePayloadReader);
      },
    });
  } catch (primary) {
    physical = undefined;
    retainPreparedStoreAdoptionFailure(prepared, primary);
    throw primary;
  }
}
