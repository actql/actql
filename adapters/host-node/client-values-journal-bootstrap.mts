import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {randomBytes} from 'node:crypto';
import {closeSync, constants, fstatSync, lstatSync, openSync} from 'node:fs';
import {DatabaseSync, type DatabaseSyncOptions} from 'node:sqlite';
import {join} from 'node:path';
import {throwSqliteInitializationFailure} from '../host-common/sqlite-transaction.mjs';
import {encodeJournalWord64, journalNonnegativeI64, prepareNodeJournalFactStore, stageSdkDeliveryStoragePlan, type NodeJournalFactStore}
  from '../host-common/runtime-result-delivery-control.mjs';
import {localSqliteCombinedFormat, localSqliteFormat, localSqliteObservationFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {assertExistingLocalSqliteFormat, captureLocalSqliteStoreFormat, localSqliteFormatErrorCode,
  type LocalSqliteInstallationRow, type LocalSqliteStoreProfile, type LocalSqliteStoreFormatSelection}
  from '../store-local/local-sqlite-format-inspection.mjs';
import {localSqliteStartupFileNames, type openLocalSqliteStateDirectory, type LocalSqliteStartupFiles}
  from '../store-local/local-sqlite-state-directory.mjs';
import {bindLocalSqliteStore, type LocalSqliteFileIdentity, type LocalSqlitePhysicalOriginal}
  from '../store-local/local-sqlite-store.mjs';
import type {LocalSqliteConnection} from '../store-local/local-sqlite-record-rows.mjs';
import {closeOriginalSqliteFile, type SqliteFileOriginal} from '../host-common/sqlite-format-inspection.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership} from
  '../store-local/prepared-publication-store-ownership.mjs';
import {journalDirectoryEntries, syncDirectory} from './host-journal-directory.mjs';
import {originalClientRequestJournalFacility} from './client-request-journal-facility.mjs';
import {applyOriginal, boundJournalDatabaseExtent, boundedPrimarySql, fail, journalDatabaseGeometry,
  selectJournalTemporaryStorage, type JournalSqlConnection} from './client-request-journal-sql.mjs';
import {createJournalObservationConnection} from './client-observation-journal.mjs';
import {bindNodeSubmissionEpochCustody, installNodeSubmissionEpochIssuer} from './client-submission-epoch-store.mjs';
import {bindCombinedKeyedSourceJournal} from './combined-keyed-source-journal.mjs';
import {bindCombinedMockSeedStore} from './combined-mock-seed-store.mjs';
import {originalNodeJournalAdoption, selectNodeValuesInstalledPolicy, snapshotJournalConfiguration,
  type NodeValuesInstalledPolicy, type NodeValuesPolicyFiles, type SelectedNodeJournalAdoption,
  type SelectedNodeJournalInstallation} from './client-values-journal-adoption.mjs';

const canonicalSchema = Object.freeze(localSqliteCombinedFormat.catalog.map(entry => entry.ddl));
const {facilityNativeRealpath, facilityRealpath, nativePathOptions} = originalClientRequestJournalFacility;
const {stateDirectory, journalDatabaseFile: databaseName} = localSqliteFormat.storeLocation;

type OpenStore = ReturnType<typeof createJournalPrimaryConnection>['openStore'];
type Selection = Parameters<OpenStore>[0]['selection'];
type Rows = Parameters<Parameters<ReturnType<OpenStore>['write']>[0]>[0];
type ReadRows = Parameters<Parameters<ReturnType<OpenStore>['read']>[0]>[0];
type ObservationConnection = ReturnType<typeof createJournalObservationConnection>;
type PublisherInstallation = Readonly<{
  installation: SelectedNodeJournalInstallation;
  policy: NodeValuesInstalledPolicy | undefined;
}>;
export type ScopedFacts = Pick<NodeJournalFactStore<ReadRows, Rows>, 'read' | 'write' | 'recoverConfirmedWrite'> &
  Readonly<{readSnapshot: ReturnType<OpenStore>['read']}>;
export type NodeValuesJournal = Readonly<{
  store: ReturnType<OpenStore>;
  facts: NodeJournalFactStore<ReadRows, Rows>;
  scopedFacts: ScopedFacts;
  bindKeyedSourceJournal(maxBytes: bigint): ReturnType<typeof bindCombinedKeyedSourceJournal>;
  bindMockSeedStore(scope: Parameters<typeof bindCombinedMockSeedStore>[1], bodyBytes: number):
    ReturnType<typeof bindCombinedMockSeedStore>;
  epoch: ReturnType<typeof bindNodeSubmissionEpochCustody>;
  submissionLimits: Readonly<{maxRecords: number; maxRetainedIntentBytes: bigint}>;
  sampleWireBytes: number;
  observeSubmissionEpoch(): bigint;
  close(): undefined;
  databaseClosed(): boolean;
  observePhysical(): LocalSqliteFileIdentity;
  observationStorage: ObservationConnection['observationStorage'];
  closeObservationStorage: ObservationConnection['closeObservationStorage'];
  publisherInstallation(runtime: unknown): PublisherInstallation;
  withPublisherInstallation<Data extends SynchronousRuntimeData>(
    runtime: unknown, use: (installation: SelectedNodeJournalInstallation, policy: NodeValuesInstalledPolicy | undefined) => Data,
  ): Data;
  issueSubmissionEpoch(scope: Parameters<ReturnType<typeof installNodeSubmissionEpochIssuer>['issueSubmissionEpoch']>[0],
    runtime: unknown): ReturnType<ReturnType<typeof installNodeSubmissionEpochIssuer>['issueSubmissionEpoch']>;
}>;

type VisitStorage = Parameters<typeof stageSdkDeliveryStoragePlan>[1];
type JournalAdoption = ReturnType<typeof originalNodeJournalAdoption>;
export type NodeValuesJournalStartupScope = Readonly<{
  stateIdentity: LocalSqliteFileIdentity;
  databaseSize: bigint;
  files: LocalSqliteStartupFiles;
}>;
type SelectAdoption<Kind extends 'fresh' | 'retained'> = (
  file: LocalSqliteFileIdentity, scope: NodeValuesJournalStartupScope,
) => SelectedNodeJournalAdoption<Kind>;
export type NodeValuesStateLoan = Pick<ReturnType<typeof openLocalSqliteStateDirectory>,
  'identity' | 'assertCurrent' | 'withStartupFiles'>;
type OriginalState = Readonly<{
  root: string; state: NodeValuesStateLoan; installationRows?: readonly LocalSqliteInstallationRow[];
  policyFiles?: NodeValuesPolicyFiles;
}> & (
  | Readonly<{kind: 'fresh'; selectAdoption: SelectAdoption<'fresh'>}>
  | Readonly<{kind: 'retained'; file: LocalSqliteFileIdentity; selectAdoption: SelectAdoption<'retained'>;
      requireInstalledPolicy?(policy: NodeValuesInstalledPolicy): undefined}>
);
type Runtime = Readonly<{
  clientVisitNodeLocalJournalFirstWrite(first: Extract<JournalAdoption, {kind: 'fresh'}>['first'],
    authenticationKey: Uint8Array,
    write: Parameters<VisitStorage>[1]): boolean;
  clientCheckNodeModelResourceCutsBeforeCommit(rows: ReadRows, maxRecords: number): undefined;
  clientCheckNodeSubmittedRestartCensus(rows: ReadRows, maxRecords: number, low: number, high: number): boolean;
}>;

// The existing owner selects one admitted fresh file or the retained file
// before opening this Store. Both paths use the same physical profile.
export function bindNodeValuesJournalBootstrap(moon: unknown, maxRecords: number, adoption: JournalAdoption,
    installationRows?: readonly LocalSqliteInstallationRow[]) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientVisitNodeLocalJournalFirstWrite !== 'function' ||
      !Number.isInteger(maxRecords) || maxRecords < 1 || maxRecords > 2147483647) {
    throw new TypeError('ClientNodeValuesGenesisUnavailable');
  }
  const epoch = bindNodeSubmissionEpochCustody(moon);
  const profile: LocalSqliteStoreProfile = Object.freeze({maxReservations: BigInt(localSqliteFormat.ordinaryReservationLimit),
    epochAuthority: epoch.profile, journalAdoption: adoption.profile, installationRows});
  if (adoption.kind === 'retained') {
    const selection: Extract<Selection, {kind: 'existing'}> = Object.freeze({role: 'combined', kind: 'existing', profile});
    return Object.freeze({epoch, selection});
  }
  const seed = (rows: Rows): undefined => {
    rows.insertStoreUsage(1n, {reservations: 0n, records: null, payloadBytes: null});
    const authenticationKey = randomBytes(32);
    try {
      return stageSdkDeliveryStoragePlan(rows, (_guard, mutation) =>
        runtime.clientVisitNodeLocalJournalFirstWrite(adoption.first, authenticationKey, mutation));
    } finally {
      authenticationKey.fill(0);
    }
  };
  const selection: Extract<Selection, {kind: 'fresh'}> = Object.freeze({role: 'combined', kind: 'fresh', profile, seed});
  return Object.freeze({epoch, selection});
}

// The installation owner has already selected fresh or retained custody.
// The paired SQLite owner holds the state lease. Closing this original
// Journal does not release the lease shared with the Publisher.
export function openNodeValuesJournal(original: OriginalState,
  recipe: NonNullable<Parameters<typeof snapshotJournalConfiguration>[1]>, publicationOwner: object,
  moon: unknown): NodeValuesJournal {
  const {root: installationRoot, state} = original;
  const directory = join(installationRoot, stateDirectory);
  const publicationDirectory = join(installationRoot, 'publication');
  assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, publicationDirectory);
  const config = snapshotJournalConfiguration(directory, {...recipe, primarySchemaSqlSupport: canonicalSchema});
  const {maxRecords, maxDatabaseBytes, primarySqlLimits, primaryExecutionLimits, primarySchemaLimits,
    maxInspectionEntries, primaryDirectoryInspection, inspectionTemporaryDirectory, inspectionBytes,
    walFrames, primaryCurrent, submissionEpochNow, submissionEpochTtlMs} = config;
  if (maxDatabaseBytes === undefined || primarySqlLimits === undefined || primaryExecutionLimits === undefined ||
      primarySchemaLimits === undefined || walFrames === undefined || primaryCurrent === undefined ||
      typeof facilityNativeRealpath !== 'function') {
    fail('ClientRequestJournalFacilityUnavailable');
  }

  let primary: ReturnType<typeof createJournalPrimaryConnection> | undefined;
  let observation: ObservationConnection | undefined;
  const exclusive = () => {
    assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, publicationDirectory);
    state.assertCurrent();
  };
  const current = () => {
    primaryCurrent();
    exclusive();
    return undefined;
  };
  function close(): undefined {
    observation?.closeObservationStorage();
    if (primary !== undefined) {
      primary.close();
      primary = undefined;
    }
    return undefined;
  }
  try {
    current();
    const adoptedDirectory = state.identity;
    current();
    const root = Reflect.apply(facilityNativeRealpath, facilityRealpath, [directory, nativePathOptions]) as string;
    const entries = journalDirectoryEntries(directory, maxInspectionEntries, primaryDirectoryInspection);
    const present = entries.includes(databaseName);
    const fresh = original.kind === 'fresh';
    if (present === fresh || entries.includes(databaseName + '-journal') ||
        (fresh && (entries.includes(databaseName + '-wal') || entries.includes(databaseName + '-shm') ||
          localSqliteStartupFileNames.some(name => entries.includes(name))))) {
      fail('UnknownClientRequestJournalFormat');
    }
    const path = join(root, databaseName);
    current();
    const bindFacts = prepareNodeJournalFactStore(moon);
    primary = createJournalPrimaryConnection(path, current);
    const limits = {maxDatabaseBytes, limits: primarySqlLimits, executionLimits: primaryExecutionLimits, walFrames};
    const file = original.kind === 'fresh' ? primary.selectFreshFile() : original.file;
    const selectedFile = lstatSync(path, {bigint: true, throwIfNoEntry: false});
    if (selectedFile?.isFile() !== true || selectedFile.dev !== file.device || selectedFile.ino !== file.inode) {
      fail('LocalSqliteOriginalFileChanged');
    }
    const adoption = state.withStartupFiles(fresh, files => {
      const scope = Object.freeze({stateIdentity: adoptedDirectory,
        databaseSize: selectedFile.size, files});
      return original.kind === 'fresh'
        ? originalNodeJournalAdoption(original.selectAdoption(file, scope), 'fresh', adoptedDirectory, file, moon)
        : originalNodeJournalAdoption(original.selectAdoption(file, scope), 'retained', adoptedDirectory, file, moon);
    });
    const selected = bindNodeValuesJournalBootstrap(moon, maxRecords, adoption, original.installationRows);
    const policy = original.policyFiles === undefined ? undefined :
      selectNodeValuesInstalledPolicy(moon, adoption.installation, original.policyFiles, adoption.custody);
    if (original.kind === 'retained' && original.requireInstalledPolicy !== undefined) {
      if (policy === undefined || original.requireInstalledPolicy(policy) !== undefined) {
        fail('LocalAccountJournalOriginalUnavailable');
      }
    }
    current();
    const store = selected.selection.kind === 'fresh'
      ? primary.openStore({...limits, file, selection: selected.selection})
      : primary.openStore({...limits, file, selection: selected.selection,
          inspection: {
            maxSourceBytes: inspectionBytes, schemaReadLimits: primarySchemaLimits, schemaSqlSupport: canonicalSchema,
            temporaryDirectory: inspectionTemporaryDirectory, assertExclusiveSource: exclusive,
            unavailableCode: 'ClientRequestJournalInspectionUnavailable',
            validateSource() {
              const observed = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
              if (observed?.isDirectory() !== true || observed.dev !== adoptedDirectory.device ||
                  observed.ino !== adoptedDirectory.inode) return false;
              const currentEntries = journalDirectoryEntries(directory, maxInspectionEntries, primaryDirectoryInspection);
              return currentEntries.length === entries.length &&
                currentEntries.every((name, index) => name === entries[index]);
            },
          }});
    const {clientCheckNodeModelResourceCutsBeforeCommit} = moon as Runtime;
    if (store.bindModelResourceCutCheck === undefined ||
        typeof clientCheckNodeModelResourceCutsBeforeCommit !== 'function') {
      fail('ClientNodeModelResourceCutCheckUnavailable');
    }
    store.bindModelResourceCutCheck(rows => clientCheckNodeModelResourceCutsBeforeCommit(rows, maxRecords));
    const facts = bindFacts(store);
    const {clientCheckNodeSubmittedRestartCensus} = moon as Runtime;
    store.read(rows => {
      if (clientCheckNodeSubmittedRestartCensus(rows, maxRecords, ...encodeJournalWord64(BigInt(maxDatabaseBytes), 'i64')) !== true) {
        fail('ClientSubmittedIntentCustodyLost');
      }
      return undefined;
    });
    // Each synchronous loan uses the operation's already admitted grant.
    const scopedFacts: ScopedFacts = Object.freeze({
      read: (body, commitLost) => store.withTransactionCurrent(() => facts.read(body, commitLost)),
      readSnapshot: (body, commitLost) => store.withTransactionCurrent(() => store.read(body, commitLost)),
      write: (body, rollback) => store.withTransactionCurrent(() => facts.write(body, rollback)),
      recoverConfirmedWrite: (primary, body) =>
        store.withTransactionCurrent(() => facts.recoverConfirmedWrite(primary, body)),
    });
    const epoch = selected.epoch;
    const {maxBodyBytes} = epoch.profile;
    // This operation borrows exactly one bounded authority record from the
    // same Journal Write. Its bound comes from the Common authority codec.
    const epochIssuer = installNodeSubmissionEpochIssuer(moon, {store, epoch}, {
      fundBody: extent => journalNonnegativeI64(extent) <= maxBodyBytes,
      submissionEpochNow, submissionEpochTtlMs,
    });
    if (fresh) syncDirectory(root);
    const physical = primary.physicalOriginal;
    if (physical === undefined || physical.identity !== store.physicalIdentity) {
      return fail('LocalSqlitePhysicalConnectionUnavailable');
    }
    physical.assertCurrent();
    const runtime = moon as Readonly<{
      clientNodeObservationRequestId(wire: string, authorityScopeCid: string): string | undefined;
      clientNodeObservationRunId(wire: string, definitionCid: string, namespaceId: string): string | undefined;
    }>;
    observation = createJournalObservationConnection(path, physical.assertCurrent, physical.assertCurrent,
      primarySqlLimits, primaryExecutionLimits, walFrames, maxDatabaseBytes, database => {
        const request = database.prepare(localSqliteObservationFormat.readRunRequest);
        const definition = database.prepare(localSqliteObservationFormat.readRunDefinition);
        return {
          requestId(ref) {
            const wire = request.get(ref.runDefinitionCid, ref.namespaceId)?.request;
            return typeof wire === 'string' ? runtime.clientNodeObservationRequestId(wire, ref.authorityScopeCid) : undefined;
          },
          runId(ref) {
            const wire = definition.get(ref.runDefinitionCid, ref.namespaceId)?.definition;
            return typeof wire === 'string' ? runtime.clientNodeObservationRunId(wire, ref.runDefinitionCid, ref.namespaceId) : undefined;
          },
        };
      });
    const publisher = Object.freeze({installation: adoption.installation, policy});
    return Object.freeze({store, facts, scopedFacts, epoch, close,
      observationStorage: observation.observationStorage, closeObservationStorage: observation.closeObservationStorage,
      bindKeyedSourceJournal: (maxBytes: bigint) => bindCombinedKeyedSourceJournal(scopedFacts, moon, maxBytes),
      bindMockSeedStore: (scope: Parameters<typeof bindCombinedMockSeedStore>[1], bodyBytes: number) =>
        bindCombinedMockSeedStore(scopedFacts, scope, bodyBytes),
      databaseClosed: () => primary === undefined,
      observePhysical() {
        physical.assertCurrent();
        return physical.identity;
      },
      publisherInstallation(runtime: unknown) {
        if (runtime !== moon) return fail('ForeignClientNodeValuesJournalRuntime');
        return publisher;
      },
      submissionLimits: Object.freeze({maxRecords, maxRetainedIntentBytes: BigInt(maxDatabaseBytes)}),
      sampleWireBytes: inspectionBytes,
      observeSubmissionEpoch: epochIssuer.observeClock,
      withPublisherInstallation<Data extends SynchronousRuntimeData>(
        runtime: unknown, use: (installation: SelectedNodeJournalInstallation, policy: NodeValuesInstalledPolicy | undefined) => Data,
      ): Data {
        if (runtime !== moon) return fail('ForeignClientNodeValuesJournalRuntime');
        physical.assertCurrent();
        const value = use(adoption.installation, policy);
        if (value !== null && (typeof value === 'object' || typeof value === 'function') &&
            Reflect.has(value, 'then')) return fail('ClientNodeValuesJournalInstallationScopeMustBeSynchronous');
        physical.assertCurrent();
        return value;
      },
      issueSubmissionEpoch(scope: Parameters<typeof epochIssuer.issueSubmissionEpoch>[0], runtime: unknown) {
        if (runtime !== moon) fail('ForeignClientSubmissionEpochRuntime');
        return epochIssuer.issueSubmissionEpoch(scope);
      },
    });
  } catch (failure) {
    throwSqliteInitializationFailure({close}, failure, 'client-request-journal');
  }
}

type Current = NonNullable<Parameters<typeof boundedPrimarySql>[3]>;
type SqlLimits = Parameters<typeof boundedPrimarySql>[1];
type ExecutionLimits = NonNullable<Parameters<typeof boundedPrimarySql>[2]>;
type WalFrames = NonNullable<Parameters<typeof boundedPrimarySql>[4]>;

type WithoutPhysicalOriginal<Selection> = Selection extends unknown ? Omit<Selection, 'physicalOriginal'> : never;
type CanonicalStoreSelection = WithoutPhysicalOriginal<Parameters<typeof bindLocalSqliteStore>[2]>;
type CanonicalInspection = Omit<Parameters<typeof assertExistingLocalSqliteFormat>[1], 'profile' | 'role'>;
type CanonicalStoreOpen = Readonly<{
  file: LocalSqliteFileIdentity;
  limits: SqlLimits;
  executionLimits: ExecutionLimits;
  walFrames: WalFrames;
  maxDatabaseBytes: number;
}> & (
  | Readonly<{selection: Extract<CanonicalStoreSelection, {kind: 'fresh'}>; inspection?: undefined}>
  | Readonly<{selection: Extract<CanonicalStoreSelection, {kind: 'existing'}>; inspection: CanonicalInspection}>
);

// One physical primary connection. The Journal installs cleanup before the
// fallible native open. The selected Store creates its transaction owner.
export function createJournalPrimaryConnection(path: string, primaryCurrent?: Current) {
  // Native option lookup includes inherited properties. The selected facility
  // must not acquire arbitrary callbacks or configurations from that prototype.
  // This closed internal packet is not an operational admission.
  const connection = new DatabaseSync(path, primaryCurrent === undefined ? {
    // Retain the actual wrapper before native open can acquire a connection
    // and then fail. Cleanup must not depend on an unreachable constructor
    // result or on eventual garbage collection of that native connection.
    open: false,
    readOnly: false,
    enableForeignKeyConstraints: true,
  } : {__proto__: null, open: false, readOnly: false, enableForeignKeyConstraints: true} as DatabaseSyncOptions);
  let database: JournalSqlConnection & LocalSqliteConnection = connection;
  let selectedSql: ReturnType<typeof boundedPrimarySql> | undefined;
  let physicalOriginal: LocalSqlitePhysicalOriginal | undefined;
  let freshFile: SqliteFileOriginal | undefined;
  let closing = false;
  const assertOriginalFile = (identity: LocalSqliteFileIdentity) => {
    let state;
    try { state = lstatSync(path, {bigint: true}); }
    catch (cause) { return fail('LocalSqliteOriginalFileChanged', cause); }
    if (!state.isFile() || state.isSymbolicLink() || state.dev !== identity.device || state.ino !== identity.inode) {
      return fail('LocalSqliteOriginalFileChanged');
    }
    return state;
  };
  let originalDatabaseClose: DatabaseSync['close'] | undefined;
  let originalDatabaseIsOpen: (() => unknown) | undefined;
  const captureDatabaseCleanup = () => {
    originalDatabaseClose ??= connection.close;
    originalDatabaseIsOpen ??= Object.getOwnPropertyDescriptor(
      connection, 'isOpen')?.get;
    if (typeof originalDatabaseClose !== 'function' ||
        typeof originalDatabaseIsOpen !== 'function') {
      throw new TypeError('ClientRequestJournalConnectionCleanupUnavailable');
    }
  };
  const closeFreshFile = (): undefined => {
    if (freshFile !== undefined) {
      closeOriginalSqliteFile(freshFile);
      freshFile = undefined;
    }
    return undefined;
  };
  function open(primarySqlLimits: SqlLimits | undefined, primaryExecutionLimits: ExecutionLimits | undefined,
    walFrames: WalFrames | undefined, selectedFile?: LocalSqliteFileIdentity, publication = false) {
    if (freshFile !== undefined) fail('ClientRequestJournalFreshFileCleanupPending');
    captureDatabaseCleanup();
    if (primarySqlLimits !== undefined) {
      selectedSql = boundedPrimarySql(connection, primarySqlLimits, primaryExecutionLimits, primaryCurrent, walFrames, publication);
      database = selectedSql.database;
    }
    const file = selectedFile === undefined ? undefined :
      Object.freeze({device: selectedFile.device, inode: selectedFile.inode});
    primaryCurrent?.();
    if (file !== undefined) {
      const unsigned = (value: bigint) => typeof value === 'bigint' && BigInt.asUintN(64, value) === value;
      if (!unsigned(file.device) || !unsigned(file.inode)) fail('LocalSqliteOriginalFileUnavailable');
      assertOriginalFile(file);
    }
    const originalOpen = connection.open;
    if (typeof originalOpen !== 'function' ||
        applyOriginal(originalOpen, connection, []) !== undefined ||
        applyOriginal(originalDatabaseIsOpen!, connection, []) !== true) {
      throw new TypeError('ClientRequestJournalConnectionOpenUnavailable');
    }
    closing = false;
    if (file !== undefined) {
      assertOriginalFile(file);
      const original = Object.freeze({database, identity: Object.freeze({...file, connection: Object.freeze({})}),
        assertCurrent(): undefined {
          if (closing || physicalOriginal !== original ||
              applyOriginal(originalDatabaseIsOpen!, connection, []) !== true) {
            fail('LocalSqlitePhysicalConnectionUnavailable');
          }
          primaryCurrent?.();
          assertOriginalFile(file);
          return undefined;
        },
      });
      physicalOriginal = original;
    }
    return database;
  }
  return {
    close() {
      closing = true;
      closeFreshFile();
      captureDatabaseCleanup();
      const opened = applyOriginal(originalDatabaseIsOpen!, connection, []);
      if (typeof opened !== 'boolean') {
        throw new TypeError('ClientRequestJournalConnectionCleanupPending');
      }
      if (opened && (applyOriginal(originalDatabaseClose!, connection, []) !== undefined ||
          applyOriginal(originalDatabaseIsOpen!, connection, []) !== false)) {
        throw new TypeError('ClientRequestJournalConnectionCleanupPending');
      }
      physicalOriginal = undefined;
      selectedSql?.retireClosedNativeAliases();
    },
    open(primarySqlLimits: SqlLimits | undefined, primaryExecutionLimits: ExecutionLimits | undefined,
      walFrames: WalFrames | undefined, selectedFile?: LocalSqliteFileIdentity) {
      return open(primarySqlLimits, primaryExecutionLimits, walFrames, selectedFile);
    },
    selectFreshFile(): LocalSqliteFileIdentity {
      captureDatabaseCleanup();
      if (freshFile !== undefined || closing || applyOriginal(originalDatabaseIsOpen!, connection, []) !== false) {
        fail('ClientRequestJournalFreshFileUnavailable');
      }
      primaryCurrent?.();
      const fd = openSync(path, constants.O_CREAT | constants.O_EXCL | constants.O_NOFOLLOW | constants.O_WRONLY, 0o600);
      freshFile = {fd, close: closeSync};
      try {
        const state = fstatSync(fd, {bigint: true});
        if (!state.isFile() || state.size !== 0n) fail('UnknownSqliteJournalFormat');
        const file = Object.freeze({device: state.dev, inode: state.ino});
        closeFreshFile();
        primaryCurrent?.();
        assertOriginalFile(file);
        return file;
      } catch (primary) {
        return throwSqliteInitializationFailure({close: closeFreshFile}, primary, 'ClientRequestJournalFreshFile');
      }
    },
    openStore(options: CanonicalStoreOpen) {
      if (freshFile !== undefined) fail('ClientRequestJournalFreshFileCleanupPending');
      const {file, limits, executionLimits, walFrames, maxDatabaseBytes, selection, inspection} = options;
      const originalFile = Object.freeze({device: file.device, inode: file.inode});
      const role = selection.role;
      const formatError = localSqliteFormatErrorCode(role);
      const {profile} = captureLocalSqliteStoreFormat(role, selection.profile, () => fail(formatError));
      const format: LocalSqliteStoreFormatSelection = role === 'publication'
        ? {role, profile: Object.freeze({maxReservations: profile.maxReservations})}
        : {role, profile};
      primaryCurrent?.();
      const before = assertOriginalFile(originalFile);
      if (selection.kind === 'existing') {
        if (inspection === undefined) return fail(formatError);
        assertExistingLocalSqliteFormat(path, {...inspection, ...format,
          assertCurrent() {
            primaryCurrent?.();
            return inspection.assertCurrent?.();
          },
          validateSource() {
            assertOriginalFile(originalFile);
            return inspection.validateSource();
          }});
      } else if (inspection !== undefined || before.size !== 0n) {
        fail(formatError);
      }
      const selected = open(limits, executionLimits, walFrames, originalFile,
        role === 'publication' || role === 'combined');
      const original = physicalOriginal!;
      const retainedGeometry = journalDatabaseGeometry(selected, maxDatabaseBytes, walFrames);
      selectJournalTemporaryStorage(selected, executionLimits);
      selectedSql!.prepareWalCheckpoint();
      const bind = () => bindLocalSqliteStore(selected, () => undefined, selection.kind === 'fresh'
        ? {...format, kind: 'fresh', seed: selection.seed, physicalOriginal: original}
        : {...format, kind: 'existing', physicalOriginal: original});
      boundJournalDatabaseExtent(selected, maxDatabaseBytes, executionLimits, walFrames, true, retainedGeometry);
      const {journalMode, lockingMode, synchronous} =
        (role === 'publication' ? localSqlitePublicationFormat : localSqliteFormat).connectionProfile;
      if (selected.prepare(`PRAGMA main.locking_mode = ${lockingMode}`).get()?.locking_mode !== lockingMode) {
        fail(formatError);
      }
      selected.exec(`PRAGMA main.synchronous = ${synchronous}`);
      if (selected.prepare('PRAGMA main.synchronous').get()?.synchronous !== synchronous) {
        fail(formatError);
      }
      // The admitted retained file already has a WAL header. Reading its
      // live mode preserves the selected original and cannot convert it.
      const journal = selection.kind === 'fresh' ? `PRAGMA main.journal_mode = ${journalMode}` : 'PRAGMA main.journal_mode';
      if (selected.prepare(journal).get()?.journal_mode !== journalMode) fail(formatError);
      return Object.freeze({...bind(), isRunDefinitionConflict: selectedSql!.isRunDefinitionConflict,
        withTransactionCurrent: selectedSql!.withTransactionCurrent,
        assertTransactionCurrent: selectedSql!.assertTransactionCurrent});
    },
    get physicalOriginal() { return physicalOriginal; },
    get selectedSql() { return selectedSql; },
  };
}
