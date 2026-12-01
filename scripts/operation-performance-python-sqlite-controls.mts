import {createHash} from 'node:crypto';
import {isDeepStrictEqual} from 'node:util';
import {inflateRawSync} from 'node:zlib';
import pythonCases from './fixtures/python-ordinary-operation-cases.json' with {type: 'json'};
import sqliteFormat from './local-sqlite-format.json' with {type: 'json'};
import {pythonRunReference} from './operation-performance-python-boundaries.mjs';
import {verifyPythonResultPolicy, verifyPythonStatusPolicy} from './operation-performance-python-result-policy.mjs';
import {freshSqliteControlVersion, pythonOperationCase, pythonQueryCase, retainedPythonSqliteReceipts}
  from './operation-performance-python-input.mjs';
import type {readPythonSqliteControls} from './operation-performance-python-input.mjs';
import {bindPythonSqliteEnvironment} from './operation-performance-python-sqlite-profile.mjs';
import type {PythonSqliteComparison} from './operation-performance-python-sqlite-profile.mjs';
import {assessPythonRetainedDelivery} from './operation-performance-python-population.mjs';
import {assessPythonFreshDurableWork, assessPythonFreshOwnerPosition, deliveryPopulation, pythonSqliteDeliveryWriteCounts}
  from './operation-performance-python-sqlite-work.mjs';
import {digest, evidenceHash, integer, latencySummary, nonempty, requireValue, sqliteComparisonPolicy}
  from './operation-performance-sample-summary.mjs';

type FieldMap<Key extends string> = Partial<Record<Key, unknown>>;
type Hashes = FieldMap<'sourceSha' | 'platform' | 'cohortSha256' | 'observationSha256' | 'interpreterSha256'>;
type Binding = FieldMap<'sqliteBinding' | 'sqliteVersion' | 'environment' | 'connectionConditions'> & {
  settings?: {journal_mode?: unknown; locking_mode?: unknown; synchronous?: unknown};
};
type Original = FieldMap<'originalDatabaseSha256' | 'originalPayloadSha256' | 'originalReferenceSha256' |
  'originalSha256' | 'initialDatabaseSha256' | 'deliveredDatabaseSha256' | 'replaySha256'>;
type Lookup = {observedLookups?: number; snapshotLookups?: number; bodyLimit?: number};
type Member = {length: number; sha256: string};
type FileGroup = {observations?: number; members?: Record<string, Member>};
type CurrentFiles = {groups?: {source?: FileGroup; state?: FileGroup}; bodyReadCalls?: unknown; bodyReadBytes?: unknown};
type ResultFileBoundary = FieldMap<'boundary' | 'transactionScope' | 'source' | 'state'>;
type Current = {
  fences: Record<string, Member & {generation: string}>;
  lookups: Record<string, Lookup>;
  files?: CurrentFiles;
  phaseFenceReads?: number[];
};
type TransactionState = FieldMap<'databaseSha256' | 'inTransaction'> &
  Record<'totalChanges' | 'transactionEpoch' | 'outerTransactionEpoch', number>;
const sqliteTraceClocks = ['totalChanges', 'transactionEpoch', 'outerTransactionEpoch', 'statementEpoch'] as const;
type SqliteTraceState = Record<typeof sqliteTraceClocks[number], number>;
type SqliteTrace = {mode?: unknown; before: SqliteTraceState; after: SqliteTraceState; statements?: unknown};
type OrdinaryStatus = FieldMap<'status' | 'statusRevision' | 'referenceSha256' | 'startedNs' | 'endedNs'> & {
  before: TransactionState; after: TransactionState;
};
type Status = FieldMap<'status' | 'statusRevision' | 'durableWrites'> & {
  freshSnapshots: number; current: Current; ordinaryStatus?: OrdinaryStatus;
  sqliteTrace?: SqliteTrace;
  targetReads?: Record<string, Lookup>; taskReads?: Record<string, Lookup>; cancellationReads?: Record<string, Lookup>;
};
type Delivery = FieldMap<'resultName' | 'commitWriteGroups' | 'durableWrites' | 'lookupKey' | 'clockKey' |
  'deliveredBytes' | 'deliveredSha256' | 'sink' | 'payloadOperations' | 'initialDatabaseSha256' | 'deliveryAttemptCid'> & {
  current: Current;
  population: {before: unknown; after: unknown};
  sqliteTrace?: SqliteTrace;
};
type Fresh = Parameters<typeof assessPythonFreshDurableWork>[0] &
  FieldMap<'status' | 'initialDatabaseSha256' | 'deliveredDatabaseSha256' | 'replaySha256' | 'deliveredSha256' | 'payloadOperations'> & {
  ownerWriteGroups?: unknown;
  warmStart?: {seedRun?: unknown; newRun?: unknown};
  sqliteTrace?: SqliteTrace;
};
type Observation = Binding & FieldMap<'kind' | 'sourceSha' | 'platform' | 'cohortSha256' | 'firstClose' |
  'referenceSha256' | 'databaseSha256' | 'payloadSha256' | 'freshOperation' | 'retainedOperation'> & {
  environment?: {pythonExecutableSha256?: unknown}; fixtureBindings: Record<string, string>;
  freshRun?: Fresh; status?: Status; result?: Delivery;
};
type Sample = FieldMap<'materializedSha256' | 'reopenedSha256' | 'retainedSeedSha256' | 'deliveredSha256' | 'statusRevision'> & {
  iteration: number; wallNs: number; cpuUserUs: number; cpuSystemUs: number;
};
type DurableDelivery = NonNullable<Parameters<typeof assessPythonRetainedDelivery>[0]>;
type Receipt = Binding & Hashes & Original & FieldMap<'preparation' | 'closed' | 'profiled' | 'kind' |
  'operation' | 'queryControl' | 'operations' | 'durableWritesByGroup' | 'counts' | 'acceptanceEligible' |
  'observedDelivery' | 'replayedPayloadOperations' | 'replayedTransactionBoundaries' | 'deliveredBytes' | 'deliveredSha256' | 'targetReads' |
  'taskReads' | 'cancellationReads' | 'current' | 'statusRevision'> & {
  replayPopulation?: {before?: unknown; after?: unknown};
  originalDurablePopulation?: {before?: DurableDelivery; after?: DurableDelivery; completedAttemptCid?: unknown};
  samples: Sample[]; roles?: Record<string, unknown>; warmStart?: {retainedSeedSha256?: unknown; originalRunsBefore?: unknown};
};
type Controls = Partial<Awaited<ReturnType<typeof readPythonSqliteControls>>> & {observationText?: string};
type Stage = {sourceSha?: unknown; python: {manifestSha256?: unknown; interpreterIdentity?: unknown; interpreter?: unknown;
  runtime?: {moduleSha256?: unknown; imageSha256?: unknown}}};
type Comparator = PythonSqliteComparison & Record<string, unknown> & {
  statusRevision?: unknown; replayPopulation?: Receipt['replayPopulation']; warmStart?: Receipt['warmStart'];
};
type FreshObservation = {observationSha256: string; phases: ReturnType<typeof assessPythonFreshDurableWork>['phases'];
  warmStart: Fresh['warmStart']; acceptanceEligible: false};
type OwnedStatusSnapshot = {
  databaseSha256?: unknown; inTransaction?: unknown; totalChanges?: unknown; transactionControlEpoch?: unknown;
};
type OwnedStatus = {
  ref?: unknown; status?: unknown; statusRevision?: unknown; transactionControlAttempts?: unknown;
  firstClose?: unknown; sqliteVersion?: unknown; before?: OwnedStatusSnapshot; after?: OwnedStatusSnapshot;
  settings?: Binding['settings'];
};
type OwnedStatusObservation = Observation & {
  interpreter?: unknown; seedFixtureSha256?: unknown; original?: OwnedStatus; acceptanceEligible?: unknown; missing?: unknown;
};
type OwnedStatusComparison = {
  observationSha256: string; environmentSha256: string; acceptanceEligible: false;
  statusRevision: number; transactionControlAttempts: number; missing: string[];
};
type OwnedFreshReplay = ReturnType<typeof assessOwnedFreshReplay>;
type OwnedStatusReplay = ReturnType<typeof assessOwnedStatusReplay>;
type OwnedResultReplay = ReturnType<typeof assessOwnedResultReplay>;
type Comparisons = Record<string, Comparator | FreshObservation | OwnedStatusComparison | OwnedFreshReplay |
  OwnedStatusReplay | OwnedResultReplay | undefined> &
  Partial<Record<`${string}PhysicalReplay`, OwnedFreshReplay | OwnedStatusReplay | OwnedResultReplay>> &
  {'warm-statusObservation'?: OwnedStatusComparison; 'warm-statusPhysicalReplay'?: OwnedStatusReplay;
    'warm-resultPhysicalReplay'?: OwnedResultReplay};

type Scope = 'outside' | 'read' | 'write';
type StatementCensus = {count?: unknown; sequenceSha256?: unknown; countsByTemplateSha256?: Record<string, unknown>};
type OwnedReplaySource = {
  iteration?: unknown; run?: unknown; submissionSha256?: unknown; submissionRowSha256?: unknown; rowsSha256?: unknown;
  writeGroups?: unknown; originalOwnerReadGroups?: {
    transactionScope?: Scope; calls?: unknown; kind?: unknown; afterCommits?: unknown; requestedRoles?: unknown;
  }[];
  originalReadStatementCensus?: StatementCensus;
  packedOriginalOwnerReadGroups?: FieldMap<'encoding' | 'bytes' | 'sha256' | 'body'>;
  replayTapeSha256?: unknown; terminalAck?: {attemptCid?: unknown; receiptCid?: unknown; custodySha256?: unknown;
    attemptIdSha256?: unknown; authority?: TerminalAuthority};
  sealedPayloadSha256?: unknown;
  currentFiles?: CurrentFiles; currentFileChecks?: FreshFileCheck[];
  resultAuthority?: ResultAuthority; storedPublication?: SavedResultPublication;
  epochTransition?: {before?: unknown; after?: unknown};
  requestConstruction?: unknown;
  issuanceAuthority?: unknown; runStartAuthority?: unknown; payloadAuthority?: unknown; deliveryAuthority?: unknown;
  deliveryRowsSha256?: unknown; postDelivery?: unknown;
  publisherCommit?: unknown; publicationAuthority?: unknown; publisherRowsSha256?: unknown; postPublisher?: unknown;
  stableWriteReads?: unknown;
  stableReadSnapshots?: unknown;
  sealedReopenRead?: unknown; currentReadBatches?: unknown;
  publicSink?: ObservedResultSink; productPrecommit?: unknown;
  fileEvents?: FieldMap<'owner' | 'action' | 'site' | 'afterCommits' | 'offset' | 'readBytes'>[];
  reducedReplay?: ReducedReadReplay & Pick<OwnedReplayPosition, 'iteration' | 'ownedReadTransactions' |
    'durableWritesByGroup' | 'reopenedSha256'>;
};
type FreshFileCheck = FieldMap<'afterCommits' | 'transactionScope' | 'source' | 'state'>;
type OwnedReplayPosition = {
  iteration?: unknown; beforeSha256?: unknown; afterSha256?: unknown; durableWritesByGroup?: unknown;
  ownedReadCallsByScope?: Partial<Record<Scope, unknown>>; ownedReadTransactions?: unknown;
  readStatementCensus?: StatementCensus; reopenedSha256?: unknown; deliveredSha256?: unknown;
};
type OwnedFreshReplayInput = {
  kind?: unknown; source?: unknown; cohortSha256?: unknown; platform?: unknown; interpreter?: unknown;
  operation?: unknown; fixtureSha256?: unknown; moduleSha256?: unknown; imageSha256?: unknown; stageSha256?: unknown;
  mode?: unknown; acceptanceEligible?: unknown; firstClose?: unknown; replayFirstClose?: unknown;
  purpose?: unknown;
  terminalAcknowledgements?: unknown; positionCount?: unknown; closedDatabaseSha256?: unknown;
  sqliteQuerySha256?: unknown; currentFences?: Current['fences']; currentFileOwnersSha256?: unknown;
  sqliteVersion?: unknown; packageVersion?: unknown;
  connectionConditions?: {settings?: Binding['settings']; connectionConditions?: {statementCacheEntries?: unknown}};
  account?: unknown; currentAuthority?: ResultAuthority; reducedReplayFirstClose?: unknown;
  matchedFreshControl?: {kind?: unknown; wait?: StatusControlWait; receiptText?: unknown;
    collectorPid?: unknown; restoredDatabaseSha256?: unknown};
  seed?: Pick<OwnedReplaySource, 'run' | 'submissionSha256' | 'submissionRowSha256' | 'rowsSha256'>;
  observations?: OwnedReplaySource[]; replayedPositions?: OwnedReplayPosition[];
};
type OwnedStatusReplayInput = Pick<OwnedFreshReplayInput, 'kind' | 'source' | 'cohortSha256' | 'platform' | 'interpreter' |
  'operation' | 'fixtureSha256' | 'moduleSha256' | 'imageSha256' | 'stageSha256' | 'mode' | 'acceptanceEligible' |
  'firstClose' | 'replayFirstClose' | 'terminalAcknowledgements' | 'closedDatabaseSha256'> & {
  durableStateSha256?: unknown; durableWrites?: unknown; originalRun?: unknown; status?: unknown; statusRevision?: unknown;
  seedAcknowledgementSha256?: unknown; sqliteVersion?: unknown;
  connectionConditions?: {settings?: Binding['settings']; connectionConditions?: {statementCacheEntries?: unknown}};
  currentFences?: Current['fences']; currentFileOwnersSha256?: unknown; currentScope?: unknown;
  matchedStatusControl?: MeasuredStatusControl & {wait?: StatusControlWait; receiptText?: unknown};
  positions?: (OwnedReplayPosition & Pick<OwnedReplaySource, 'originalOwnerReadGroups'> & {
    fileReadCalls?: unknown; currentFiles?: CurrentFiles; neededSQLite?: NeededStatusReads;
  })[];
};
type NeededStatusReads = {durableWrites?: unknown; ownedReadTransactions?: unknown; materializedSha256?: unknown;
  revision?: unknown; roleCounts?: Record<string, unknown>; readStatementCensus?: StatementCensus};
type MeasuredStatusControl = Binding & Pick<OwnedFreshReplayInput, 'kind' | 'source' | 'cohortSha256' | 'platform' |
  'moduleSha256' | 'imageSha256' | 'fixtureSha256' | 'acceptanceEligible'> & {
  purpose?: unknown; specificationSha256?: unknown; originalStateSha256?: unknown; snapshotSha256?: unknown;
  pid?: unknown; clock?: unknown; stageSha256?: unknown; originalRun?: unknown;
  packageVersion?: unknown; currentScope?: unknown;
  profiled?: unknown; closed?: unknown; durableWrites?: unknown; readTransactionsPerPosition?: unknown;
  roleCounts?: unknown; samples?: (Sample & {revision?: unknown; startedNs?: unknown; endedNs?: unknown; runRead?: unknown})[];
  hostCurrent?: {files?: {memberSha256?: unknown; ownerSha256?: unknown}; sourceChecksPerPosition?: unknown;
    stateChecksPerPosition?: unknown; firstClose?: unknown; closedDatabaseSha256?: unknown; runRead?: unknown};
};
type StatusControlWait = {pid?: unknown; code?: unknown; clock?: unknown; executable?: unknown;
  startedNs?: unknown; endedNs?: unknown; receiptSha256?: unknown};
type OriginalDelivery = Pick<OwnedReplaySource, 'terminalAck'>['terminalAck'] & {
  manifestCid?: unknown; artifactCid?: unknown; recordCid?: unknown; grantCid?: unknown; egressAdmissionCid?: unknown;
  authority?: TerminalAuthority;
  attemptIdSha256?: unknown;
};
type TerminalAuthority = FieldMap<'authorizationContextCid' | 'dataCeilingCid' | 'publicIndexEntryCid'>;
type SinkBoundary = FieldMap<'kind' | 'afterCommits' | 'afterCarrierClose' | 'sha256' | 'bytes' |
  'attemptIdSha256' | 'rows' | 'rowsSha256' | 'retainedBytes'>;
type ObservedResultSink = {data?: SinkBoundary[]; terminal?: SinkBoundary; confirmed?: SinkBoundary; returned?: SinkBoundary};
type ResultAuthority = FieldMap<'authorityScopeCid' | 'accountConfigurationCid' | 'adoptionCid' | 'readOriginalCid' |
  'policyCid' | 'format' | 'sink' | 'principalId' | 'connection' | 'purpose' | 'maxBytes' | 'maxUses' |
  'requestScopeCid' | 'requestSha256' | 'expiresAt'>;
type ReducedReadReplay = Pick<OwnedReplayPosition, 'beforeSha256' | 'afterSha256' | 'deliveredSha256' |
  'ownedReadCallsByScope' | 'readStatementCensus'> & {
  programSha256?: unknown; removedReadCallsByScope?: Partial<Record<Scope, unknown>>;
};
type ResultWriteFenceCheck = FieldMap<'checks' | 'afterWrites'>;
type ResultWriteReadback = FieldMap<'rows' | 'sharesTerminalRecordWithHead' | 'evidenceSha256'>;
type ResultAuthorityRow = FieldMap<'key' | 'generation' | 'bytes' | 'bodySha256' | 'exactReadSha256' | 'pointReadSha256'>;
type SavedResultPublication = FieldMap<'publicationRequestCid' | 'publicationAttemptCid' | 'publicationPolicyCid' |
  'publicationTargetCid' | 'publicIndexEntryCid' | 'storeIdentity'>;
type ResultStoreIdentity = FieldMap<'device' | 'inode'>;
type SameResultStoreRestore = FieldMap<'snapshotSha256' | 'closedReplayDatabaseSha256' | 'restoredDatabaseSha256'> & {
  storeIdentity?: ResultStoreIdentity;
};
type MeasuredResultControl = Binding & FieldMap<'kind' | 'purpose' | 'profiled' | 'firstClose' | 'acceptanceEligible' |
  'pid' | 'clock' | 'packageVersion' | 'originalRun' | 'source' | 'platform' | 'cohortSha256' | 'stageSha256' |
  'moduleSha256' | 'imageSha256' | 'fixtureSha256' | 'sqliteVersion' | 'specificationSha256' | 'snapshotSha256'> & {
  samples?: (Sample & FieldMap<'startedNs' | 'endedNs' | 'programSha256' | 'beforeSha256' | 'afterSha256' |
    'deliveredSha256' | 'custodySha256' | 'durableWritesByGroup' | 'hostFileChecks' | 'terminalAuthority' | 'publicSink'> & {
      writeFenceChecks?: ResultWriteFenceCheck[]; writeReadback?: ResultWriteReadback[];
      writeAuthorityChecks?: unknown; accountChecks?: unknown})[];
  resultAuthority?: ResultAuthority;
  currentAuthorityRowsSha256?: unknown;
  accountSha256?: unknown; storedPublication?: SavedResultPublication;
  hostCurrent?: {files?: {memberSha256?: unknown; ownerSha256?: unknown};
    firstClose?: unknown; durableWrites?: unknown; closedDatabaseSha256?: unknown; sameConnection?: unknown;
    storeIdentity?: ResultStoreIdentity; initialDatabaseSha256?: unknown; closedReplayDatabaseSha256?: unknown};
};
type OwnedResultReplayInput = Pick<OwnedStatusReplayInput, 'originalRun' | 'sqliteVersion' | 'connectionConditions' |
  'kind' | 'source' | 'cohortSha256' | 'platform' | 'interpreter' | 'operation' | 'fixtureSha256' | 'moduleSha256' |
  'imageSha256' | 'stageSha256' | 'mode' | 'acceptanceEligible' | 'firstClose' | 'replayFirstClose' |
  'terminalAcknowledgements' | 'closedDatabaseSha256' | 'currentFences'> & {
  carrier?: {physicalBytes?: unknown; physicalSha256?: unknown; sealedRecordSha256?: unknown;
    manifestCid?: unknown; artifactCid?: unknown; indexCid?: unknown; runReceiptCid?: unknown; bindingCid?: unknown;
    materialCid?: unknown};
  packageVersion?: unknown;
  currentAuthorityRows?: Record<string, ResultAuthorityRow>;
  account?: unknown; storedPublication?: SavedResultPublication;
  resultAuthority?: ResultAuthority; purpose?: unknown; initialStateSha256?: unknown; finalStateSha256?: unknown;
  sameStoreRestore?: SameResultStoreRestore;
  reducedReplayFirstClose?: unknown; currentFileOwnersSha256?: unknown;
  matchedResultControl?: {kind?: unknown; receiptText?: unknown; wait?: StatusControlWait};
  seedAcknowledgement?: OriginalDelivery;
  positions?: (OwnedReplayPosition & {
    currentFiles?: CurrentFiles;
    currentFileBoundaries?: ResultFileBoundary[];
    publicSink?: ObservedResultSink;
    productPrecommit?: unknown;
    writeFenceChecks?: ResultWriteFenceCheck[];
    writeReadback?: ResultWriteReadback[];
    writeAuthorityChecks?: unknown;
    deliveriesBefore?: unknown; deliveriesAfter?: unknown; replayTapeSha256?: unknown;
    originalReadStatementCensus?: StatementCensus;
    originalOwnerReadGroups?: OwnedReplaySource['originalOwnerReadGroups'];
    reducedReadReplay?: ReducedReadReplay;
    terminalReadback?: {acknowledgement?: OriginalDelivery; readStatementCensus?: StatementCensus};
    writeRoles?: unknown; terminalAck?: OriginalDelivery; fileReads?: {stream?: unknown; site?: unknown; action?: unknown;
      afterCommits?: unknown; readBytes?: unknown; requestedBytes?: unknown; offset?: unknown}[];
  })[];
};

type BoundedLookup = Lookup & {observedLookups: number; bodyLimit: number};

function boundedPythonLookup(read: Lookup | undefined): read is BoundedLookup {
  return !!read && integer(read.observedLookups) && read.observedLookups > 0 && integer(read.bodyLimit) && read.bodyLimit > 0;
}

const namespace = (name: string) => `namespace:${name.length}:${name}:`;
const adoption = namespace('client_local_adoption'), settings = namespace('client_local_settings');
const epoch = 'submission-epoch-authority';
const settingsFile = settings + 'file:';

function currentFenceMembers(fences: Current['fences']) {
  const keys = Object.keys(fences);
  const configKeys = keys.filter(key => key === settings + 'manifest' ||
    key.startsWith(settingsFile) && key.length > settingsFile.length);
  requireValue(keys.length === configKeys.length + 2 && configKeys.length <= 9 &&
    configKeys.includes(settings + 'manifest') && keys.includes(adoption + 'adoption') && keys.includes(epoch) &&
    keys.every(key => {
      const fence = fences[key];
      return fence && digest(fence.sha256) && integer(fence.length) && fence.length > 0 &&
        (key === epoch ? /^(?:0|[1-9][0-9]{0,18})$/u.test(fence.generation) && typeof fence.generation === 'string'
          : fence.generation === '0');
    }), 'Invalid observed physical Host fence membership');
  return {keys, names: configKeys.filter(key => key.startsWith(settingsFile)).map(key => key.slice(settingsFile.length))};
}

function verifyCurrentHostFiles(fences: Current['fences'], names: readonly string[], files: CurrentFiles | undefined) {
  const checkFileGroup = (group: FileGroup | undefined, expected: readonly string[]):
    group is FileGroup & {observations: number; members: Record<string, Member>} => {
    const members = group?.members;
    return !!members && integer(group.observations) && group.observations > 0 &&
      Object.keys(members).length === expected.length && expected.every(name => {
        const member = members[name];
        return member && integer(member.length) && member.length > 0 && digest(member.sha256);
      });
  };
  const sourceFiles = files?.groups?.source, stateFiles = files?.groups?.state;
  const matchedBytes = (left: Member | undefined, right: Member | undefined) =>
    left !== undefined && right !== undefined && left.length === right.length && left.sha256 === right.sha256;
  requireValue(checkFileGroup(sourceFiles, ['account.json', ...names]) &&
    checkFileGroup(stateFiles, ['account.json', 'configuration-custody.json', 'initialization.json', 'journal-custody.json']) &&
    matchedBytes(sourceFiles.members['account.json'], stateFiles.members['account.json']) &&
    matchedBytes(stateFiles.members['journal-custody.json'], fences[adoption + 'adoption']) &&
    names.every(name => matchedBytes(sourceFiles.members[name], fences[settingsFile + name])) &&
    files && integer(files.bodyReadCalls) && integer(files.bodyReadBytes) && (files.bodyReadCalls > 0 || files.bodyReadBytes === 0),
  'Unmatched original physical Host file observation');
  return {members: {source: sourceFiles.members, state: stateFiles.members},
    observations: {source: sourceFiles.observations, state: stateFiles.observations},
    bodyReadCalls: files.bodyReadCalls, bodyReadBytes: files.bodyReadBytes};
}

function validatePythonCurrentFences(current: Current | undefined):
  asserts current is Current & {lookups: Record<string, BoundedLookup & {snapshotLookups: number}>} {
  requireValue(current?.fences, 'Invalid observed physical Host fence membership');
  const {keys, names} = currentFenceMembers(current.fences);
  const currentKeys = [...keys.map(key => 'point:' + key), 'start:' + adoption, 'start:' + settings,
    ...keys.filter(key => key !== epoch).map(key => 'next:' + key)];
  requireValue(Object.keys(current.lookups ?? {}).length === currentKeys.length && currentKeys.every(key => {
    const read = current.lookups[key];
    return boundedPythonLookup(read) && integer(read.snapshotLookups) && read.snapshotLookups > 0 &&
      read.snapshotLookups <= read.observedLookups;
  }), 'SQLite control differs from the observed physical Host lookups');
  verifyCurrentHostFiles(current.fences, names, current.files);
}

function bindOwnedCurrentHostFiles(fences: Current['fences'] | undefined, required: boolean) {
  requireValue(required ? fences && typeof fences === 'object' && !Array.isArray(fences) : fences === undefined,
    'Expected current Host fences for the selected SQLite evidence');
  const current = fences === undefined ? undefined : currentFenceMembers(fences);
  let memberSha256: string | undefined;
  return (files: CurrentFiles | undefined, fileReadCalls: number) => {
    requireValue(required === (files !== undefined), 'Missing physical Host files in SQLite position');
    if (current === undefined || fences === undefined) return undefined;
    const selected = verifyCurrentHostFiles(fences, current.names, files);
    requireValue(selected.bodyReadCalls <= fileReadCalls, 'Unmatched physical Host file body read population');
    const digest = evidenceHash(selected.members);
    memberSha256 ??= digest;
    requireValue(memberSha256 === digest, 'Original physical Host file membership or bytes changed');
    return {memberSha256, observations: selected.observations, bodyReadCalls: selected.bodyReadCalls,
      bodyReadBytes: selected.bodyReadBytes};
  };
}

function originalPythonStatusObservation(observation: Observation, status: Status) {
  const original = status.ordinaryStatus;
  if (original === undefined) return undefined;
  requireValue(original && typeof original === 'object' && !Array.isArray(original),
    'Invalid unprofiled original public status observation');
  const {before, after, startedNs, endedNs} = original;
  requireValue(original.status === 'succeeded' && original.statusRevision === status.statusRevision &&
    original.referenceSha256 === observation.referenceSha256 &&
    integer(startedNs) && startedNs > 0 && integer(endedNs) && endedNs >= startedNs &&
    [before, after].every(state => state && state.inTransaction === false && digest(state.databaseSha256) &&
      (['totalChanges', 'transactionEpoch', 'outerTransactionEpoch'] as const).every(key => integer(state[key])) &&
      state.outerTransactionEpoch <= state.transactionEpoch) &&
    before.totalChanges === after.totalChanges && before.databaseSha256 === after.databaseSha256 &&
    after.transactionEpoch >= before.transactionEpoch && after.outerTransactionEpoch >= before.outerTransactionEpoch,
  'Invalid unprofiled original public status observation');
  const transactionBoundaries = after.transactionEpoch - before.transactionEpoch;
  const outerTransactionBoundaries = after.outerTransactionEpoch - before.outerTransactionEpoch;
  requireValue(outerTransactionBoundaries <= transactionBoundaries, 'Invalid unprofiled original public status observation');
  return {...original, transactionBoundaries, outerTransactionBoundaries};
}

function originalSqliteTrace(trace: SqliteTrace | undefined, writes: number, writeCommits: number) {
  if (trace === undefined) return undefined;
  requireValue(trace?.mode === 'installed-sqlite-owner-return' && integer(trace.statements) &&
    trace.statements > 0 && trace.statements <= 200000 && [trace.before, trace.after].every(clock =>
      clock && sqliteTraceClocks.every(key => integer(clock[key])) && clock.outerTransactionEpoch <= clock.transactionEpoch),
  'Invalid installed SQLite owner trace evidence');
  const {before, after, statements} = trace;
  const transactionBoundaries = after.transactionEpoch - before.transactionEpoch;
  const outerTransactionBoundaries = after.outerTransactionEpoch - before.outerTransactionEpoch;
  const ownedStatements = after.statementEpoch - before.statementEpoch;
  requireValue(after.totalChanges - before.totalChanges === writes && outerTransactionBoundaries >= writeCommits * 2 &&
    outerTransactionBoundaries <= transactionBoundaries && ownedStatements >= writes + transactionBoundaries &&
    ownedStatements <= statements, 'Installed SQLite owner trace clocks differ from the observed work');
  return {...trace, transactionBoundaries, outerTransactionBoundaries, ownedStatements};
}

export function assessPythonSqliteControls(stage: Stage, platform: string, controls: Controls) {
  requireValue(controls.observationText === undefined, 'Use separate original retained Python SQLite observations');
  const comparisons: Comparisons = {};
  const addFreshReplay = (operation: string, text: string) => {
    const original = assessOwnedFreshReplay(stage, platform, operation, text);
    comparisons[operation + 'PhysicalReplay'] = original;
    const measured = original.matchedFreshControl;
    if (measured?.purpose === 'release-control') {
      requireValue(controls.freshRuns?.[operation] === undefined, 'Ambiguous original SQLite fresh release controls');
      comparisons[operation] = {
        summary: measured.summary, observationSha256: original.observationSha256, receiptSha256: measured.childWait.receiptSha256,
        fixtureSha256: evidenceHash(pythonOperationCase(operation)), environmentSha256: measured.environmentSha256,
        connectionConditions: original.releaseConnectionConditions, acceptanceEligible: false,
        missing: [measured.publicationAuthorityVerified === true
          ? 'independently required reads and transaction boundaries for the fresh Run'
          : measured.deliveryAuthorityVerified === true
            ? 'same-transaction indispensable publication authority correspondence for the fresh Run'
            : 'same-transaction indispensable publication and delivery authority correspondence for the fresh Run'],
      };
    }
  };
  if (controls.ownedFreshReplayText !== undefined) {
    addFreshReplay('warm-select', controls.ownedFreshReplayText);
  }
  for (const [operation, original] of Object.entries(controls.ownedFreshReplayByOperation ?? {})) {
    requireValue(Object.hasOwn(pythonCases.queries, operation), 'Unregistered physical SQLite fresh control operation');
    addFreshReplay(operation, original);
  }
  const ownedResult = controls.ownedResultReplayText === undefined ? undefined :
    assessOwnedResultReplay(stage, platform, controls.ownedResultReplayText);
  if (ownedResult) comparisons['warm-resultPhysicalReplay'] = ownedResult;
  const resultPolicy = controls.ownedResultPolicyText === undefined ? undefined :
    verifyPythonResultPolicy(controls.ownedResultPolicyText, stage.sourceSha, platform,
      stage.python.manifestSha256, stage.python.interpreter, true);
  for (const [operation, selected] of Object.entries(controls.retained ?? {})) {
    requireValue(Object.hasOwn(retainedPythonSqliteReceipts, operation), 'Unregistered retained Python SQLite control operation');
    Object.assign(comparisons, assessPythonSqliteControl(stage, platform, selected, operation, false));
  }
  for (const [operation, selected] of Object.entries(controls.freshRuns ?? {})) {
    requireValue(operation === 'warm-select' || Object.hasOwn(pythonCases.queries, operation),
      'Unregistered fresh Run SQLite control operation');
    Object.assign(comparisons, assessPythonSqliteControl(stage, platform, selected, operation, true));
  }
  if (ownedResult?.releasePopulation && ownedResult.matchedResultControl?.productPrecommitReplayed === false) {
    requireValue(!comparisons['warm-result'], 'Ambiguous original SQLite Result release controls');
    const measured = ownedResult.matchedResultControl;
    const acceptanceEligible = measured.savedAccountVerified === true && resultPolicy !== undefined;
    comparisons['warm-result'] = {
      summary: measured.summary, observationSha256: ownedResult.observationSha256, receiptSha256: measured.childWait.receiptSha256,
      fixtureSha256: evidenceHash(pythonOperationCase('warm-result')), environmentSha256: measured.environmentSha256,
      connectionConditions: ownedResult.releaseConnectionConditions, acceptanceEligible,
      missing: measured.writeFencesVerified === true ? [
        ...(resultPolicy === undefined ? ['same-candidate named Result policy correspondence'] : []),
        ...(measured.savedAccountVerified === true ? [] : [measured.currentAuthorityVerified === true
          ? 'same-transaction independent effective Account and original committed publication correspondence'
          : measured.writeReadbackVerified === true
            ? 'same-transaction effective Account and publication authority correspondence'
            : 'same-transaction delivery authorization and confirmation correspondence beyond the physical write fences']),
      ] : ['same-transaction original Account, policy and delivery validation in the measured Result control'],
      ...(resultPolicy === undefined ? {} : {policy: resultPolicy}),
      replayPopulation: {before: deliveryPopulation(1), after: deliveryPopulation(ownedResult.positionFacts.length + 1)},
    };
  }
  const statusPolicy = controls.ownedStatusPolicyText === undefined ? undefined :
    verifyPythonStatusPolicy(controls.ownedStatusPolicyText, stage.sourceSha, platform,
      stage.python.manifestSha256, stage.python.interpreter, true);
  if (controls.ownedStatusReplayText !== undefined) {
    const original = assessOwnedStatusReplay(stage, platform, controls.ownedStatusReplayText);
    comparisons['warm-statusPhysicalReplay'] = original;
    const measured = original.matchedStatusControl;
    if (measured?.releasePopulation) {
      requireValue(!comparisons['warm-status'], 'Ambiguous original SQLite status release controls');
      requireValue(measured.childWait, 'Missing original release SQLite status child wait');
      const cancellation = controls.ownedStatusCancellation;
      requireValue(cancellation === undefined || cancellation.sourceSha === stage.sourceSha &&
        cancellation.platform === platform && cancellation.cohortSha256 === stage.python.manifestSha256 &&
        cancellation.version === '0.0.3', 'Foreign ordinary Python cancellation control for retained status');
      const missing = [
        ...(statusPolicy === undefined ? ['same-candidate explicit policy refusal correspondence'] : []),
        ...(measured.runReadVerified ? [] : ['effective Run read Account decision in the measured status control']),
        ...(cancellation === undefined ? ['same-candidate original cancellation correspondence'] : []),
      ];
      comparisons['warm-status'] = {
        summary: measured.summary, observationSha256: original.observationSha256, receiptSha256: measured.childWait.receiptSha256,
        fixtureSha256: evidenceHash(pythonOperationCase('warm-status')), environmentSha256: measured.environmentSha256,
        connectionConditions: original.releaseConnectionConditions, acceptanceEligible: missing.length === 0, missing,
        ...(cancellation === undefined ? {} : {cancellation}),
        ...(statusPolicy === undefined ? {} : {policy: statusPolicy}),
        statusRevision: original.statusRevision,
      };
    }
  }
  return comparisons;
}

function requireOwnedReplayIdentity(stage: Stage, platform: string, value: OwnedFreshReplayInput, kind: string, operation: string) {
  requireValue(value?.kind === kind &&
    typeof value.source === 'string' && value.source === stage.sourceSha && /^[a-f0-9]{40}$/u.test(value.source) &&
    value.cohortSha256 === stage.python.manifestSha256 && digest(value.cohortSha256) &&
    value.platform === platform && typeof value.interpreter === 'string' && value.interpreter === stage.python.interpreter &&
    digest(value.moduleSha256) && value.moduleSha256 === stage.python.runtime?.moduleSha256 &&
    digest(value.imageSha256) && value.imageSha256 === stage.python.runtime?.imageSha256 && digest(value.stageSha256),
  'Foreign physical SQLite replay source, interpreter or runtime');
  requireValue(value.operation === operation && value.fixtureSha256 === evidenceHash(pythonOperationCase(operation)),
    'Foreign physical SQLite replay workload fixture');
}

function validStatementCensus(census: StatementCensus | undefined): census is StatementCensus & {count: number} {
  const counts = Object.entries(census?.countsByTemplateSha256 ?? {});
  return integer(census?.count) && census.count > 0 && digest(census.sequenceSha256) &&
    counts.length > 0 && counts.every(([template, count]) => digest(template) && integer(count) && count > 0) &&
    counts.reduce((total, [, count]) => total + (count as number), 0) === census.count;
}

function assessOwnedReadPositions(census: StatementCensus | undefined, replay: OwnedReplayPosition,
    originalGroups: OwnedReplaySource['originalOwnerReadGroups'], readOnly: boolean) {
  requireValue(validStatementCensus(census) &&
    isDeepStrictEqual(census, replay.readStatementCensus) && integer(replay.ownedReadTransactions) &&
    replay.ownedReadTransactions > 0 && Array.isArray(originalGroups),
  'SQLite result-bearing statement sequence differs from the original position');
  const scopes = new Map<Scope, number>();
  for (const group of originalGroups) {
    const scope = group?.transactionScope;
    requireValue((scope === 'outside' || scope === 'read' || (scope === 'write' && !readOnly)) &&
      integer(group.calls) && group.calls > 0, 'Invalid original SQLite read transaction evidence');
    scopes.set(scope, (scopes.get(scope) ?? 0) + group.calls);
  }
  requireValue(scopes.size > 0 && (!readOnly || scopes.has('read')) &&
    [...scopes.values()].reduce((total, count) => total + count, 0) <= census.count &&
    isDeepStrictEqual(Object.fromEntries(scopes), replay.ownedReadCallsByScope),
  'Replayed SQLite read transaction evidence differs from the original position');
  return {readTransactions: replay.ownedReadTransactions, resultBearingStatements: census.count};
}

function unpackFreshReadGroups(proof: OwnedReplaySource['packedOriginalOwnerReadGroups']) {
  requireValue(proof?.encoding === 'deflate-raw/base64url' && Object.keys(proof).length === 4 &&
    integer(proof.bytes) && proof.bytes > 0 && proof.bytes <= 512 * 1024 && digest(proof.sha256) &&
    typeof proof.body === 'string' && proof.body.length <= Math.ceil(32 * 1024 * 4 / 3) && /^[\w-]+$/u.test(proof.body),
  'Invalid packed release SQLite fresh read census');
  const compressed = Buffer.from(proof.body, 'base64url');
  requireValue(compressed.length <= 32 * 1024 && compressed.toString('base64url') === proof.body,
    'Invalid packed release SQLite fresh read encoding');
  const expanded = inflateRawSync(compressed, {maxOutputLength: proof.bytes});
  requireValue(expanded.length === proof.bytes && createHash('sha256').update(expanded).digest('hex') === proof.sha256,
    'Packed release SQLite fresh read census changed its expanded bytes');
  return JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(expanded)) as OwnedReplaySource['originalOwnerReadGroups'];
}

function assessNeededStatusReads(needed: NeededStatusReads, observed: number, revision: number,
    fences: Current['fences'] | undefined, groups: OwnedReplaySource['originalOwnerReadGroups']) {
  const roles = needed?.roleCounts;
  const inventory = roles?.inventory;
  const batched = roles?.['metadata-batch'] === 1;
  const ownedComparison = (kind: string, namespaces: readonly string[]) => groups?.some(group => group.kind === kind &&
    group.transactionScope === 'read' && group.afterCommits === 0 &&
    isDeepStrictEqual(group.requestedRoles, namespaces));
  const adoptionRole = 'client_local_adoption', settingsRole = 'client_local_settings';
  const installationFences = roles?.['installation-fences'];
  const installationInventory = roles?.['installation-inventory'];
  const adoptionInventory = roles?.['adoption-inventory'];
  const settingsInventory = roles?.['settings-inventory'];
  let expectedStatements: number;
  if (installationFences !== undefined) {
    requireValue(roles && roles.target === 7 && Object.keys(roles).length === 2 && installationFences === 1 &&
      fences !== undefined && ownedComparison('installation-fence-comparison', [adoptionRole, settingsRole, 'unclassified']),
    'Missing bounded metadata and complete Host inventory in SQLite status control');
    expectedStatements = 8;
  } else if (installationInventory !== undefined || adoptionInventory !== undefined || settingsInventory !== undefined) {
    requireValue(roles && roles.target === 7 && fences !== undefined,
      'Missing exact targets or original Host fences in bounded SQLite status control');
    const fenceCount = Object.keys(fences).length;
    const expectedRoles: Record<string, number> = {target: 7,
      ...(batched ? {'metadata-batch': 1} : {'metadata-point': fenceCount})};
    if (installationInventory !== undefined) {
      requireValue(installationInventory === 1 && ownedComparison('installation-inventory-comparison', [adoptionRole, settingsRole]),
        'Missing combined Host inventory comparison in SQLite status control');
      expectedRoles['installation-inventory'] = 1;
    } else {
      let scans = 0;
      for (const [role, evidence, count, namespaceRole] of [
        ['adoption-inventory', adoptionInventory, 2, adoptionRole],
        ['settings-inventory', settingsInventory, fenceCount - 1, settingsRole],
      ] as const) {
        if (evidence === undefined) {
          scans += count;
        } else {
          requireValue(evidence === 1 && ownedComparison('ordered-inventory-comparison', [namespaceRole]),
            'Missing ordered Host namespace comparison in SQLite status control');
          expectedRoles[role] = 1;
        }
      }
      if (scans > 0) expectedRoles.inventory = scans;
    }
    requireValue(isDeepStrictEqual(roles, expectedRoles),
      'Missing exact metadata or inventory work in bounded SQLite status control');
    expectedStatements = Object.values(expectedRoles).reduce((total, count) => total + count, 0);
  } else {
    requireValue(roles && Object.keys(roles).length === 3 && roles.target === 7 &&
      integer(inventory) && inventory >= 4 && inventory <= 12 &&
      (batched || roles['metadata-point'] === inventory - 1),
    'Missing exact target, task, metadata fence or inventory work in SQLite status control');
    expectedStatements = 7 + inventory + (batched ? 1 : inventory - 1);
  }
  const census = needed.readStatementCensus;
  requireValue(needed.durableWrites === 0 && needed.ownedReadTransactions === 1 && needed.revision === revision &&
    needed.materializedSha256 === evidenceHash(pythonOperationCase('warm-status').expected) &&
    validStatementCensus(census) && census.count === expectedStatements && census.count <= observed,
  'Needed SQLite status work differs from the materialized original');
  return {resultBearingStatements: census.count, roleCounts: roles, durableWrites: 0, readTransactions: 1};
}

function canonicalSqliteSettings(settings: Binding['settings']) {
  const {journalMode,lockingMode,synchronous} = sqliteFormat.connectionProfile;
  return settings?.journal_mode === journalMode && settings.locking_mode === lockingMode && settings.synchronous === synchronous;
}

function requireOwnedConnection(value: Pick<OwnedStatusReplayInput, 'connectionConditions' | 'sqliteVersion'>, operation: string) {
  const {settings, connectionConditions} = value.connectionConditions ?? {};
  const statementCacheEntries = connectionConditions?.statementCacheEntries;
  requireValue(nonempty(value.sqliteVersion) && canonicalSqliteSettings(settings) &&
    integer(statementCacheEntries) && statementCacheEntries <= 0x7fff_ffff &&
    isDeepStrictEqual(connectionConditions, {transactionControl: 'explicit-sql', isolationLevel: null,
      statementCacheEntries, checkSameThread: false, timeoutSeconds: 1}),
  `Unmatched SQLite ${operation} replay connection conditions`);
}

function statusClockNs(value: unknown, operation = 'status') {
  requireValue(typeof value === 'string' && /^(?:0|[1-9]\d{0,19})$/u.test(value),
    `Invalid SQLite ${operation} control monotonic timestamp`);
  return BigInt(value);
}

function assessMeasuredStatusControl(stage: Stage, platform: string, original: OwnedStatusReplayInput,
    positions: readonly {neededSQLite?: ReturnType<typeof assessNeededStatusReads>;
      currentHostFiles?: ReturnType<ReturnType<typeof bindOwnedCurrentHostFiles>>}[]) {
  const retained = original.matchedStatusControl;
  if (retained === undefined) return undefined;
  let measured: MeasuredStatusControl = retained;
  let process;
  if (retained?.kind === 'ordinary-python-needed-sqlite-status-control/2') {
    const {wait, receiptText} = retained;
    requireValue(wait && wait.code === 0 && integer(wait.pid) && wait.pid > 0 &&
      wait.clock === 'python.perf_counter_ns' && wait.executable === original.interpreter &&
      typeof receiptText === 'string' && Buffer.byteLength(receiptText, 'utf8') <= 64 * 1024 &&
      wait.receiptSha256 === createHash('sha256').update(receiptText, 'utf8').digest('hex'),
    'Unmatched original SQLite status child wait or receipt bytes');
    const started = statusClockNs(wait.startedNs), ended = statusClockNs(wait.endedNs);
    measured = JSON.parse(receiptText) as MeasuredStatusControl;
    requireValue(ended > started && (measured?.kind === 'ordinary-python-needed-sqlite-status-child/1' ||
      measured?.kind === 'ordinary-python-needed-sqlite-status-child/2') &&
      measured.pid === wait.pid && measured.clock === wait.clock &&
      measured.stageSha256 === original.stageSha256 && isDeepStrictEqual(measured.originalRun, original.originalRun),
    'Unmatched original SQLite status child identity or wait interval');
    process = {pid: wait.pid, clock: wait.clock, started, ended, receiptSha256: wait.receiptSha256};
  } else {
    requireValue(measured?.kind === 'ordinary-python-needed-sqlite-status-control/1',
      'Unknown SQLite status diagnostic receipt');
  }
  const releasePopulation = measured.purpose === 'release-control';
  requireValue(
    (releasePopulation || measured.purpose === 'diagnostic') &&
    measured.acceptanceEligible === false && measured.profiled === false &&
    measured.closed === true && measured.durableWrites === 0 && measured.readTransactionsPerPosition === 1 &&
    (['source', 'cohortSha256', 'platform', 'moduleSha256', 'imageSha256', 'fixtureSha256', 'sqliteVersion'] as const)
      .every(field => measured[field] === original[field]) &&
    isDeepStrictEqual(measured.settings, original.connectionConditions?.settings) &&
    isDeepStrictEqual(measured.connectionConditions, original.connectionConditions?.connectionConditions) &&
    digest(measured.specificationSha256) && digest(measured.snapshotSha256) &&
    measured.originalStateSha256 === original.durableStateSha256 &&
    positions.every(position => position.neededSQLite !== undefined &&
      isDeepStrictEqual(position.neededSQLite.roleCounts, measured.roleCounts)),
  'Measured SQLite status control differs from its frozen original conditions or durable work');
  const environmentSha256 = bindPythonSqliteEnvironment(stage, platform, measured.environment);
  const expected = evidenceHash(pythonOperationCase('warm-status').expected);
  const samples = measured.samples;
  const population = releasePopulation ? sqliteComparisonPolicy.minimumSamples : 3;
  requireValue(Array.isArray(samples) && samples.length === population && samples.every((sample, iteration) =>
    sample?.iteration === iteration && integer(sample.wallNs) && sample.wallNs > 0 &&
    integer(sample.cpuUserUs) && integer(sample.cpuSystemUs) && sample.revision === original.statusRevision &&
    sample.materializedSha256 === expected), 'Incomplete original SQLite status control samples');
  const host = measured.hostCurrent;
  if (measured.kind === 'ordinary-python-needed-sqlite-status-child/2') {
    requireValue(host?.files && digest(host.files.memberSha256) && digest(host.files.ownerSha256) &&
      host.files.ownerSha256 === original.currentFileOwnersSha256 &&
      host.closedDatabaseSha256 === original.closedDatabaseSha256 && host.firstClose === true &&
      host.sourceChecksPerPosition === 1 && host.stateChecksPerPosition === 1 &&
      positions.every(({currentHostFiles}) => currentHostFiles && currentHostFiles.bodyReadCalls === 0 &&
        currentHostFiles.bodyReadBytes === 0 && currentHostFiles.memberSha256 === host.files?.memberSha256),
    'Unmatched original SQLite status physical Host file work or close');
  } else {
    requireValue(host === undefined && original.currentFileOwnersSha256 === undefined,
      'SQLite status Host file work requires the matching child receipt');
  }
  const scope = measured.currentScope as {authorityScopeCid?: unknown; accountConfigurationCid?: unknown} | undefined;
  if (scope !== undefined || original.currentScope !== undefined || releasePopulation) {
    requireValue(scope && pythonRunReference(original.originalRun) &&
      scope.authorityScopeCid === original.originalRun.authorityScopeCid &&
      typeof scope.accountConfigurationCid === 'string' && /^sha256:[0-9a-f]{64}$/u.test(scope.accountConfigurationCid) &&
      Object.keys(scope).length === 2 && isDeepStrictEqual(scope, original.currentScope),
    'Unmatched original SQLite status protection scope');
  }
  const runReadObserved = host?.runRead !== undefined || samples.some(sample => Object.hasOwn(sample, 'runRead'));
  if (runReadObserved) {
    const account = JSON.stringify(standardSourceFreeAccount());
    const accountSha256 = shaUtf8(account);
    const entryId = 'local-run-control';
    const member = {sha256: accountSha256, length: Buffer.byteLength(account)};
    requireValue(scope?.accountConfigurationCid === 'sha256:' + accountSha256 &&
      isDeepStrictEqual(host?.runRead, {principalId: 'local-cli', connection: 'local', resource: 'run',
        operation: 'read', transactionScope: 'read', entryId}) && samples.every(sample => sample.runRead === entryId) &&
      original.positions?.every(({currentFiles}) =>
        isDeepStrictEqual(currentFiles?.groups?.source?.members?.['account.json'], member) &&
        isDeepStrictEqual(currentFiles?.groups?.state?.members?.['account.json'], member)),
    'Unmatched measured SQLite status run/read Account or transaction');
  }
  if (releasePopulation) {
    requireValue(process !== undefined && measured.kind === 'ordinary-python-needed-sqlite-status-child/2' &&
      measured.packageVersion === '0.0.3' && stage.python.interpreterIdentity !== undefined,
    'Release SQLite status control requires the staged v0.0.3 wheel, exact child and interpreter identity');
  }
  if (process !== undefined) {
    let previous = process.started;
    for (const sample of samples) {
      const started = statusClockNs(sample.startedNs), ended = statusClockNs(sample.endedNs);
      requireValue(started >= previous && ended <= process.ended && ended - started === BigInt(sample.wallNs),
        'SQLite status sample interval escapes the original child wait or overlaps another sample');
      previous = ended;
    }
  }
  return {summary: latencySummary(samples, population), specificationSha256: measured.specificationSha256, environmentSha256,
    ...(releasePopulation ? {releasePopulation: true as const} : {}),
    ...(runReadObserved ? {runReadVerified: true as const} : {}),
    ...(host === undefined ? {} : {hostCurrent: host}),
    ...(process === undefined ? {} : {childWait: {pid: process.pid, clock: process.clock,
      startedNs: String(process.started), endedNs: String(process.ended), receiptSha256: process.receiptSha256}}),
    closed: true, acceptanceEligible: false as const};
}

function assessOwnedStatusReplay(stage: Stage, platform: string, text: string) {
  const value = JSON.parse(text) as OwnedStatusReplayInput;
  const exactCurrent = value?.kind === 'ordinary-python-owned-status-replay/2';
  requireOwnedReplayIdentity(stage, platform, value,
    exactCurrent ? 'ordinary-python-owned-status-replay/2' : 'ordinary-python-owned-status-replay/1', 'warm-status');
  const {statusRevision} = value;
  requireValue(value.mode === 'untimed owner observation' && value.acceptanceEligible === false &&
    value.firstClose === true && value.replayFirstClose === true && !Object.hasOwn(value, 'failure') &&
    digest(value.closedDatabaseSha256) && digest(value.durableStateSha256) && value.durableWrites === 0 &&
    value.terminalAcknowledgements === 1 && digest(value.seedAcknowledgementSha256) && pythonRunReference(value.originalRun) &&
    value.status === pythonCases.statusExpected.status && integer(statusRevision) &&
    Array.isArray(value.positions) && value.positions.length === 2,
  'Incomplete read-only physical SQLite status replay');
  requireOwnedConnection(value, 'status');
  const neededPositions = value.positions.filter(position => position?.neededSQLite !== undefined).length;
  requireValue(neededPositions === value.positions.length || (!exactCurrent && neededPositions === 0),
    'Needed SQLite status work must bind every observed position');
  const bindCurrent = bindOwnedCurrentHostFiles(value.currentFences, exactCurrent);
  const positionFacts = value.positions.map((position, iteration) => {
    requireValue(position?.iteration === iteration && integer(position.fileReadCalls),
      'Foreign or out-of-order read-only SQLite status position');
    const original = assessOwnedReadPositions(position.readStatementCensus, position, position.originalOwnerReadGroups, true);
    const needed = position.neededSQLite === undefined ? undefined :
      assessNeededStatusReads(position.neededSQLite, original.resultBearingStatements, statusRevision,
        value.currentFences, position.originalOwnerReadGroups);
    const currentHostFiles = bindCurrent(position.currentFiles, position.fileReadCalls);
    return {iteration, ...original, observedFileReads: position.fileReadCalls,
      ...(currentHostFiles === undefined ? {} : {currentHostFiles}),
      ...(needed === undefined ? {} : {neededSQLite: needed})};
  });
  const control = assessMeasuredStatusControl(stage, platform, value, positionFacts);
  return {observationSha256: createHash('sha256').update(text).digest('hex'), positionFacts,
    ...(control === undefined ? {} : {matchedStatusControl: control}),
    ...(control?.releasePopulation ? {releaseConnectionConditions: value.connectionConditions} : {}),
    statusRevision, durableWrites: value.durableWrites, acceptanceEligible: false as const};
}

function assessReducedReadReplay(reduced: ReducedReadReplay | undefined, position: OwnedReplayPosition,
    originalCensus: StatementCensus & {count: number}, originalProgram: string, label = 'Result', coalescedStatements = 0) {
  const statementCensus = reduced?.readStatementCensus;
  requireValue(reduced && reduced.beforeSha256 === position.beforeSha256 && reduced.afterSha256 === position.afterSha256 &&
    reduced.deliveredSha256 === position.deliveredSha256 &&
    typeof reduced.programSha256 === 'string' && digest(reduced.programSha256) &&
    validStatementCensus(statementCensus) && statementCensus.count <= originalCensus.count,
  `SQLite ${label} replay without repeated reads differs from the original transition`);
  const original = position.ownedReadCallsByScope ?? {};
  const remaining = reduced.ownedReadCallsByScope;
  const removed = reduced.removedReadCallsByScope;
  requireValue(remaining && removed && !Object.hasOwn(removed, 'outside') &&
    [...Object.keys(remaining), ...Object.keys(removed)].every(scope => Object.hasOwn(original, scope)),
  `Foreign read scope in SQLite ${label} replay without repeated reads`);
  let removedCalls = 0, remainingCalls = 0;
  for (const [scope, before] of Object.entries(original) as [Scope, unknown][]) {
    const retained = remaining[scope] ?? 0;
    const dropped = removed[scope] ?? 0;
    requireValue(integer(retained) && integer(dropped) && before === retained + dropped,
      `SQLite ${label} repeated reads do not account for every original read`);
    removedCalls += dropped;
    remainingCalls += retained;
  }
  requireValue(remainingCalls > 0 && remainingCalls <= statementCensus.count + coalescedStatements &&
    (removedCalls === 0 ? reduced.programSha256 === originalProgram &&
      (coalescedStatements > 0 || isDeepStrictEqual(statementCensus, originalCensus))
      : reduced.programSha256 !== originalProgram),
  `SQLite ${label} repeated read selection differs from the independently replayed statements`);
  return {programSha256: reduced.programSha256, removedCalls, resultBearingStatements: statementCensus.count};
}

const timedResultFileChecks = ['before-carrier', 'before-first-commit', 'before-terminal-commit', 'after-carrier-close'];
const scopedResultCid = (value: unknown): value is string => typeof value === 'string' && /^sha256:[a-f0-9]{64}$/u.test(value);
const originalRetentionTime = (value: unknown): value is string =>
  typeof value === 'string' && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/u.test(value);
const resultFileIdentityPart = (part: unknown): part is string =>
  typeof part === 'string' && /^(?:0|[1-9][0-9]{0,19})$/u.test(part) && BigInt(part) < 2n ** 64n;

function expectedResultCeiling(original: OwnedResultReplayInput) {
  const authority = original.resultAuthority;
  const available = original.currentFences, source = original.positions?.[0]?.currentFiles?.groups?.source?.members;
  requireValue(authority && available && source && pythonRunReference(original.originalRun) &&
    authority.authorityScopeCid === original.originalRun.authorityScopeCid &&
    authority.accountConfigurationCid === 'sha256:' + source['account.json']?.sha256 &&
    authority.adoptionCid === 'sha256:' + available[adoption + 'adoption']?.sha256 &&
    authority.readOriginalCid === 'sha256:' + available[settingsFile + 'sdk-read.json']?.sha256 &&
    authority.policyCid === 'sha256:' + available[settingsFile + 'result-policy.json']?.sha256 &&
    scopedResultCid(authority.requestScopeCid) && digest(authority.requestSha256) &&
    authority.format === 'jsonl' && authority.sink === 'sdk-rows' && authority.purpose === 'python-local-read' &&
    nonempty(authority.principalId) && nonempty(authority.connection) &&
    integer(authority.maxBytes) && authority.maxBytes > 0 && authority.maxUses === 1 &&
    originalRetentionTime(authority.expiresAt) &&
    scopedResultCid(original.carrier?.indexCid), 'Original Result Account or policy authority does not match its retained files and Run');
  return originalResultCeilingCid(authority);
}

function originalResultCeilingCid(authority: ResultAuthority) {
  // In the original preimage the keys are in canonical lexicographic order.
  return 'sha256:' + evidenceHash({data_policy_cids: [authority.policyCid], domain: 'python_local_read.data_ceiling',
    expires_at: authority.expiresAt, max_bytes: authority.maxBytes, max_uses: authority.maxUses,
    read_original_cid: authority.readOriginalCid});
}

function assessObservedResultSink(sink: ObservedResultSink | undefined, ack: OriginalDelivery | undefined,
    rows: readonly unknown[], wireBytes: number, wireSha256: string, priorCommits = 0) {
  const data = sink?.data, terminal = sink?.terminal, confirmed = sink?.confirmed, returned = sink?.returned;
  const marker = createHash('sha256').update(Buffer.from([0x1e])).digest('hex');
  requireValue(Array.isArray(data) && data.length > 0 && data.length <= 61 &&
    data.every(frame => frame?.kind === 'data' && frame.afterCommits === priorCommits + 1 && frame.afterCarrierClose === false &&
      integer(frame.bytes) && frame.bytes > 0 && digest(frame.sha256)) &&
    data.reduce((total, frame) => total + (frame.bytes as number), 0) === wireBytes && data.at(-1)?.sha256 === wireSha256 &&
    isDeepStrictEqual(terminal, {kind: 'marker', afterCommits: priorCommits + 2, afterCarrierClose: false, sha256: marker, bytes: 1}),
  'Original Result public sink did not receive its data and marker after the required commits');
  const finalCheck = {kind: 'current-confirmed', afterCommits: priorCommits + 2, afterCarrierClose: true,
    attemptIdSha256: ack?.attemptIdSha256, rows: rows.length};
  const rowsSha256 = evidenceHash(rows), retainedBytes = returned?.retainedBytes;
  requireValue(digest(ack?.attemptIdSha256) && isDeepStrictEqual(confirmed, finalCheck) &&
    integer(retainedBytes) && retainedBytes > 0 &&
    isDeepStrictEqual(returned, {...finalCheck, kind: 'aggregate-return', rowsSha256, retainedBytes}),
  'Original Result public sink did not confirm its own current reader before returning typed rows');
  return {wireBytes, wireSha256, rows: rows.length, rowsSha256, retainedBytes};
}

function assessMeasuredResultControl(stage: Stage, platform: string, original: OwnedResultReplayInput,
    positions: NonNullable<OwnedResultReplayInput['positions']>, releasePopulation: boolean,
    hostFiles?: readonly (ReturnType<ReturnType<typeof bindOwnedCurrentHostFiles>>)[], resultAuthority = false,
    publicSink?: readonly (ReturnType<typeof assessObservedResultSink> | undefined)[]) {
  const envelope = original.matchedResultControl;
  const wait = envelope?.wait, text = envelope?.receiptText;
  requireValue(envelope?.kind === 'ordinary-python-sqlite-result-control/1' && wait?.code === 0 &&
    integer(wait.pid) && wait.pid > 0 && wait.clock === 'python.perf_counter_ns' && wait.executable === original.interpreter &&
    typeof text === 'string' && Buffer.byteLength(text) <= 256 * 1024 &&
    wait.receiptSha256 === createHash('sha256').update(text).digest('hex'),
  'Unmatched original SQLite Result child wait or receipt bytes');
  const started = statusClockNs(wait.startedNs, 'Result'), ended = statusClockNs(wait.endedNs, 'Result');
  const measured = JSON.parse(text) as MeasuredResultControl;
  const savedAccountObserved = original.kind === 'ordinary-python-owned-result-replay/16';
  const writeAuthorityObserved = savedAccountObserved || original.kind === 'ordinary-python-owned-result-replay/15';
  const writeReadbackObserved = writeAuthorityObserved || original.kind === 'ordinary-python-owned-result-replay/14';
  const writeFencesObserved = writeReadbackObserved || original.kind === 'ordinary-python-owned-result-replay/13';
  const productPrecommitObserved = writeFencesObserved || original.kind === 'ordinary-python-owned-result-replay/12';
  const sameStore = productPrecommitObserved || original.kind === 'ordinary-python-owned-result-replay/11';
  const expectedChild = savedAccountObserved ? 'ordinary-python-sqlite-result-child/9' :
    writeAuthorityObserved ? 'ordinary-python-sqlite-result-child/8' :
    writeReadbackObserved ? 'ordinary-python-sqlite-result-child/7' :
    writeFencesObserved ? 'ordinary-python-sqlite-result-child/6' :
    sameStore ? 'ordinary-python-sqlite-result-child/5' :
    publicSink !== undefined ? 'ordinary-python-sqlite-result-child/4' :
    resultAuthority ? 'ordinary-python-sqlite-result-child/3' : hostFiles === undefined
    ? 'ordinary-python-sqlite-result-child/1' : 'ordinary-python-sqlite-result-child/2';
  requireValue(measured?.kind === expectedChild &&
    measured.purpose === (releasePopulation ? 'release-control' : 'diagnostic') &&
    measured.profiled === false && measured.acceptanceEligible === false && measured.firstClose === true &&
    measured.pid === wait.pid && measured.clock === wait.clock && ended > started &&
    (['source', 'platform', 'cohortSha256', 'stageSha256', 'moduleSha256', 'imageSha256',
      'fixtureSha256', 'packageVersion', 'sqliteVersion'] as const).every(key => measured[key] === original[key]) &&
    isDeepStrictEqual(measured.originalRun, original.originalRun) && digest(measured.snapshotSha256) &&
    digest(measured.specificationSha256) && isDeepStrictEqual(measured.settings, original.connectionConditions?.settings) &&
    isDeepStrictEqual(measured.connectionConditions, original.connectionConditions?.connectionConditions) &&
    (!releasePopulation || stage.python.interpreterIdentity !== undefined),
  'Measured SQLite Result control differs from the original Run, runtime, conditions or close');
  const environmentSha256 = bindPythonSqliteEnvironment(stage, platform, measured.environment);
  const samples = measured.samples;
  requireValue(Array.isArray(samples) && samples.length === positions.length, 'Incomplete original SQLite Result samples');
  const host = measured.hostCurrent;
  if (hostFiles !== undefined) {
    requireValue(host?.files && digest(host.files.memberSha256) && digest(host.files.ownerSha256) &&
      host.files.ownerSha256 === original.currentFileOwnersSha256 && host.firstClose === true &&
      hostFiles.every(files => files && files.memberSha256 === host.files?.memberSha256 &&
        files.bodyReadCalls === 0 && files.bodyReadBytes === 0),
    'Measured SQLite Result Host files differ from original physical owners or close');
    if (sameStore) {
      const restored = original.sameStoreRestore, identity = restored?.storeIdentity;
      const expectedWrites = positions.length * pythonSqliteDeliveryWriteCounts.reduce((sum, count) => sum + count, 0);
      requireValue(restored && identity && Object.keys(identity).length === 2 && resultFileIdentityPart(identity.device) &&
        resultFileIdentityPart(identity.inode) && isDeepStrictEqual(identity, host.storeIdentity) && host.sameConnection === true &&
        host.durableWrites === expectedWrites && host.closedDatabaseSha256 === undefined &&
        restored.snapshotSha256 === measured.snapshotSha256 && host.initialDatabaseSha256 === measured.snapshotSha256 &&
        digest(restored.closedReplayDatabaseSha256) && host.closedReplayDatabaseSha256 === restored.closedReplayDatabaseSha256 &&
        restored.restoredDatabaseSha256 === original.closedDatabaseSha256,
      'Measured SQLite Result did not retain the same Store, exact writes and restored original bytes');
    } else {
      requireValue(original.sameStoreRestore === undefined && host.closedDatabaseSha256 === original.closedDatabaseSha256 &&
        host.durableWrites === 0 && host.sameConnection === undefined,
      'Measured SQLite Result Host files differ from original physical owners or close');
    }
  } else {
    requireValue(host === undefined && original.currentFileOwnersSha256 === undefined,
      'SQLite Result Host file work requires the matching child receipt');
  }
  requireValue(resultAuthority ? isDeepStrictEqual(measured.resultAuthority, original.resultAuthority)
    : measured.resultAuthority === undefined, 'Measured SQLite Result changed the original Account or policy');
  requireValue(measured.currentAuthorityRowsSha256 === (writeAuthorityObserved ? evidenceHash(original.currentAuthorityRows) : undefined),
    'Measured SQLite Result changed the original current publication authority rows');
  const accountChecks = savedAccountObserved ? standardSavedAccountChecks() : undefined;
  requireValue(measured.accountSha256 === (savedAccountObserved ? shaUtf8(String(original.account)) : undefined) &&
    isDeepStrictEqual(measured.storedPublication, savedAccountObserved ? original.storedPublication : undefined),
  'Measured SQLite Result changed the current Account or original committed publication');
  let previous = started;
  for (const [index, sample] of samples.entries()) {
    const position = positions[index]!;
    const first = statusClockNs(sample?.startedNs, 'Result'), last = statusClockNs(sample?.endedNs, 'Result');
    requireValue(sample.iteration === index && first >= previous && last <= ended && last > first &&
      integer(sample.wallNs) && last-first === BigInt(sample.wallNs) && integer(sample.cpuUserUs) && integer(sample.cpuSystemUs) &&
      sample.programSha256 === position.reducedReadReplay?.programSha256 &&
      sample.beforeSha256 === position.beforeSha256 && sample.afterSha256 === position.afterSha256 &&
      sample.deliveredSha256 === position.deliveredSha256 && sample.custodySha256 === position.terminalAck?.custodySha256 &&
      isDeepStrictEqual(sample.durableWritesByGroup, position.durableWritesByGroup),
    'SQLite Result sample differs from its original waited position or acknowledgement');
    requireValue(isDeepStrictEqual(sample.writeFenceChecks, writeFencesObserved ? position.writeFenceChecks : undefined),
      'Measured SQLite Result write fences differ from the original write groups');
    requireValue(isDeepStrictEqual(sample.writeReadback, writeReadbackObserved ? position.writeReadback : undefined),
      'Measured SQLite Result staged rows differ from the original write groups');
    requireValue(isDeepStrictEqual(sample.writeAuthorityChecks, writeAuthorityObserved ? position.writeAuthorityChecks : undefined),
      'Measured SQLite Result current authority row checks differ from the original write transactions');
    requireValue(isDeepStrictEqual(sample.accountChecks, accountChecks),
      'Measured SQLite Result Account did not authorize its original byte, COMMIT and close boundaries');
    requireValue(resultAuthority ? isDeepStrictEqual(sample.terminalAuthority, position.terminalAck?.authority)
      : sample.terminalAuthority === undefined, 'Measured SQLite Result changed its original terminal authority');
    requireValue(publicSink === undefined ? sample.publicSink === undefined
      : publicSink[index] !== undefined && isDeepStrictEqual(sample.publicSink, publicSink[index]),
    'Measured SQLite Result sink differs from the original decoded public rows');
    if (hostFiles !== undefined) {
      requireValue(isDeepStrictEqual(sample.hostFileChecks, timedResultFileChecks) && timedResultFileChecks.every(boundary =>
        position.currentFileBoundaries?.some(entry => entry.boundary === boundary && integer(entry.source) &&
          integer(entry.state) && entry.source > 0 && entry.state > 0 &&
          (boundary === 'before-first-commit' || boundary === 'before-terminal-commit'
            ? entry.transactionScope === 'write' : true))),
      'Measured SQLite Result Host file checks differ from the original read, commits or close');
    }
    previous = last;
  }
  return {summary: latencySummary(samples, positions.length), environmentSha256, closed: true,
    childWait: {pid: wait.pid, startedNs: String(started), endedNs: String(ended), receiptSha256: wait.receiptSha256},
    ...(resultAuthority ? {resultAuthority: measured.resultAuthority} : {}),
    ...(host === undefined ? {} : {hostCurrent: {files: host.files, firstClose: true,
      durableWrites: host.durableWrites, checkpoints: timedResultFileChecks,
      ...(sameStore ? {sameConnection: true, store: original.sameStoreRestore} : {closedDatabaseSha256: host.closedDatabaseSha256})}}),
    ...(productPrecommitObserved ? {productPrecommitReplayed: false as const} : {}),
    ...(writeFencesObserved ? {writeFencesVerified: true as const} : {}),
    ...(writeReadbackObserved ? {writeReadbackVerified: true as const} : {}),
    ...(writeAuthorityObserved ? {currentAuthorityVerified: true as const} : {}),
    ...(savedAccountObserved ? {savedAccountVerified: true as const} : {}),
    acceptanceEligible: false as const};
}

function assessResultFileBoundaries(entries: ResultFileBoundary[] | undefined,
    observations: {source: number; state: number} | undefined) {
  const stages = ['before-carrier', 'before-first-commit', 'before-terminal-commit', 'before-carrier-close',
    'after-carrier-close'];
  const scopes = new Set(['outside', 'read', 'write']);
  const original = new Set<string>();
  let previous = -1, sourceTotal = 0, stateTotal = 0, initialSource = false, initialState = false;
  requireValue(Array.isArray(entries) && entries.length <= stages.length * scopes.size && observations,
    'Missing original Result Host file boundaries');
  for (const entry of entries) {
    const {boundary, transactionScope, source, state} = entry ?? {};
    const stage = typeof boundary === 'string' ? stages.indexOf(boundary) : -1;
    const key = String(boundary) + ':' + String(transactionScope);
    requireValue(stage >= 0 && stage >= previous && typeof transactionScope === 'string' && scopes.has(transactionScope) &&
      integer(source) && integer(state) && source + state > 0 && !original.has(key),
    'Foreign, repeated or out-of-order Result Host file boundary');
    previous = stage;
    original.add(key);
    sourceTotal += source;
    stateTotal += state;
    if (boundary === 'before-carrier') {
      initialSource ||= source > 0;
      initialState ||= state > 0;
    }
  }
  requireValue(sourceTotal === observations.source && stateTotal === observations.state && initialSource && initialState,
  'Result Host file boundaries do not cover the original receivers and initial carrier check');
  return entries;
}

const shaUtf8 = (value: string) => createHash('sha256').update(value).digest('hex');

function standardSavedAccountChecks() {
  return timedResultFileChecks.map(boundary => ({boundary,
    decisions: {runRead: 'local-run-control', namedResult: 'no_match', originalResultRead: 'local-result-original-read'}}));
}

function standardSourceFreeAccount() {
  const entry = (entry_id: string, resource: string, operations: string[]) => ({
    connection: {any_of: ['local']}, entry_id, exclusions: [], operation: {any_of: operations},
    outcome: 'allow', principal: {any_of: ['local-cli']}, resource: {any_of: [resource]},
  });
  return {account_id: 'local-cli',
    entries: [entry('local-result-original-read', 'result', ['read']),
      entry('local-run-control', 'run', ['cancel', 'publish', 'read', 'submit'])],
    version: 'actql-execution-account-config/0.1'};
}

function standardSourceFreeAccountMatches(account: unknown, authority: ResultAuthority | undefined) {
  const original = standardSourceFreeAccount();
  return typeof account === 'string' && account === JSON.stringify(original) &&
    authority?.principalId === original.account_id && authority.connection === 'local' &&
    authority.accountConfigurationCid === 'sha256:' + shaUtf8(account);
}

function verifyStandardSavedResultAccount(value: OwnedResultReplayInput) {
  const {account, resultAuthority: authority, storedPublication: publication, carrier} = value;
  requireValue(standardSourceFreeAccountMatches(account, authority),
    'Original saved SQL Result Account does not authorize the fixed read');
  requireValue(publication && Object.keys(publication).length === 6 &&
    [publication.publicationRequestCid, publication.publicationAttemptCid, publication.publicationPolicyCid,
      publication.publicationTargetCid, publication.publicIndexEntryCid].every(scopedResultCid) &&
    publication.publicationPolicyCid === authority?.accountConfigurationCid &&
    publication.publicIndexEntryCid === carrier?.indexCid && !!value.sameStoreRestore?.storeIdentity &&
    isDeepStrictEqual(publication.storeIdentity, value.sameStoreRestore.storeIdentity),
  'Foreign original saved Result publication request, attempt or index');
}

function verifyResultCurrentAuthorityRows(value: OwnedResultReplayInput, savedAccount: boolean): number {
  const rows = value.currentAuthorityRows;
  const {originalRun, carrier, resultAuthority: authority} = value;
  requireValue(rows && typeof rows === 'object' && pythonRunReference(originalRun) && carrier && authority &&
    [authority.requestScopeCid, carrier.indexCid, carrier.runReceiptCid, carrier.bindingCid, carrier.manifestCid,
      carrier.artifactCid, carrier.materialCid].every(scopedResultCid), 'Missing original Result current authority row set');
  const indexKey = evidenceHash({authority_scope_cid: originalRun.authorityScopeCid,
    namespace_id: originalRun.namespaceId, run_definition_cid: originalRun.runDefinitionCid,
    version: 'actql-public-index-key/0.1'});
  const contract = 'namespace:20:publication_contract:';
  const keys: Record<string, string> = {
    run: 'namespace:11:client_runs:' + String(authority.requestScopeCid),
    submission: String(rows.submission?.key),
    indexPointer: 'namespace:12:public_index:' + indexKey,
    index: contract + String(carrier.indexCid),
    runReceipt: contract + String(carrier.runReceiptCid),
    binding: contract + String(carrier.bindingCid),
    manifest: contract + String(carrier.manifestCid),
    artifact: contract + String(carrier.artifactCid),
    ...(savedAccount ? {publicationRequest: contract + String(value.storedPublication?.publicationRequestCid),
      publicationAttempt: contract + String(value.storedPublication?.publicationAttemptCid)} : {}),
    payload: 'namespace:14:payload_record:' + String(carrier.materialCid),
  };
  requireValue(/^namespace:24:client_submitted_intents:[!-~]{1,128}$/u.test(keys.submission!) &&
    Object.keys(rows).length === Object.keys(keys).length && new Set(Object.values(keys)).size === Object.keys(keys).length,
  'Foreign original Result current authority row set');
  for (const [role, key] of Object.entries(keys)) {
    const row = rows[role];
    requireValue(row?.key === key && typeof row.generation === 'string' && /^(0|[1-9][0-9]*)$/u.test(row.generation) &&
      integer(Number(row.generation)) && integer(row.bytes) && row.bytes > 0 && row.bytes <= 1048576 && digest(row.bodySha256),
    'Invalid original Result current authority row');
    const physical = [Number(row.generation), ['blob', row.bytes, row.bodySha256], 'blob', row.bytes];
    requireValue(row.pointReadSha256 === evidenceHash(['tuple', physical]) &&
      row.exactReadSha256 === evidenceHash(['tuple', [key, ...physical]]),
    'Original Result current authority row digest differs from its key, generation or bytes');
  }
  requireValue(rows.indexPointer?.bodySha256 === createHash('sha256').update(String(carrier.indexCid), 'ascii').digest('hex') &&
    rows.payload?.bodySha256 === carrier.sealedRecordSha256, 'Original Result authority changed its public index or sealed payload');
  return Object.keys(keys).length;
}

function assessOwnedResultReplay(stage: Stage, platform: string, text: string) {
  const value = JSON.parse(text) as OwnedResultReplayInput;
  const kind = value?.kind;
  const savedAccountObserved = kind === 'ordinary-python-owned-result-replay/16';
  const writeAuthorityObserved = savedAccountObserved || kind === 'ordinary-python-owned-result-replay/15';
  const writeReadbackObserved = writeAuthorityObserved || kind === 'ordinary-python-owned-result-replay/14';
  const writeFencesObserved = writeReadbackObserved || kind === 'ordinary-python-owned-result-replay/13';
  const productPrecommitObserved = writeFencesObserved || kind === 'ordinary-python-owned-result-replay/12';
  const measuredPublicSink = productPrecommitObserved || kind === 'ordinary-python-owned-result-replay/11' ||
    kind === 'ordinary-python-owned-result-replay/10';
  const measuredAuthority = measuredPublicSink || kind === 'ordinary-python-owned-result-replay/9';
  const measuredHostFiles = measuredAuthority || kind === 'ordinary-python-owned-result-replay/8';
  const observedFileBoundaries = measuredHostFiles || kind === 'ordinary-python-owned-result-replay/7';
  const measuredResult = observedFileBoundaries || kind === 'ordinary-python-owned-result-replay/6';
  const indexedTerminal = measuredResult || kind === 'ordinary-python-owned-result-replay/5';
  const reducedReads = indexedTerminal || kind === 'ordinary-python-owned-result-replay/4';
  const growing = reducedReads || kind === 'ordinary-python-owned-result-replay/3';
  const exactCurrent = growing || kind === 'ordinary-python-owned-result-replay/2';
  requireValue(typeof kind === 'string' && (exactCurrent || kind === 'ordinary-python-owned-result-replay/1'),
    'Unknown SQLite Result replay form');
  requireOwnedReplayIdentity(stage, platform, value, kind, 'warm-result');
  requireOwnedConnection(value, 'Result');
  const {carrier, positions} = value;
  const releasePopulation = growing && value.purpose === 'release-population';
  const population = releasePopulation ? sqliteComparisonPolicy.minimumSamples : growing ? 3 : 2;
  const rows = pythonQueryCase('warm-select').expected;
  const deliveries = rows.map(row => JSON.stringify(row) + '\n').join('');
  const deliveredSha256 = createHash('sha256').update(deliveries).digest('hex');
  requireValue(value.mode === 'untimed owner observation' && value.acceptanceEligible === false &&
    value.firstClose === true && value.replayFirstClose === true && !Object.hasOwn(value, 'failure') &&
    digest(value.closedDatabaseSha256) && pythonRunReference(value.originalRun) &&
    carrier?.physicalSha256 === evidenceHash(rows) && carrier.physicalBytes === Buffer.byteLength(JSON.stringify(rows)) &&
    digest(carrier.sealedRecordSha256) && value.terminalAcknowledgements === population + 1 &&
    Array.isArray(positions) && positions.length === population, 'Incomplete original same-Run SQLite Result replay');
  if (growing) {
    requireValue((releasePopulation ? value.packageVersion === '0.0.3' : value.purpose === 'diagnostic' &&
      typeof value.packageVersion === 'string' && /^\d+\.\d+\.\d+$/u.test(value.packageVersion)) &&
      digest(value.initialStateSha256) && value.initialStateSha256 === positions[0]?.beforeSha256 &&
      digest(value.finalStateSha256) && value.finalStateSha256 === positions.at(-1)?.afterSha256,
    'Foreign SQLite Result population version or closed endpoints');
  }
  requireValue(!reducedReads || value.reducedReplayFirstClose === true,
    'Missing first close for SQLite Result replay without repeated reads');
  const cids = (item: unknown): item is string => typeof item === 'string' && /^sha256:[a-f0-9]{64}$/u.test(item);
  const attempts = new Set<string>(), receipts = new Set<string>(), authorizationContexts = new Set<string>();
  const publicReaders = new Set<string>();
  const expectedCeiling = measuredAuthority ? expectedResultCeiling(value) : undefined;
  const checkAck = (ack: OriginalDelivery | undefined) => {
    requireValue(cids(ack?.attemptCid) && cids(ack.receiptCid) && digest(ack.custodySha256) &&
      cids(ack.manifestCid) && ack.manifestCid === carrier.manifestCid &&
      cids(ack.artifactCid) && ack.artifactCid === carrier.artifactCid &&
      (!indexedTerminal || cids(ack.recordCid) && cids(ack.grantCid) && cids(ack.egressAdmissionCid)) &&
      !attempts.has(ack.attemptCid) && !receipts.has(ack.receiptCid),
    'Foreign or repeated original Result terminal acknowledgement');
    if (expectedCeiling !== undefined) {
      const authority = ack.authority;
      requireValue(authority && scopedResultCid(authority.authorizationContextCid) &&
        !authorizationContexts.has(authority.authorizationContextCid) && authority.dataCeilingCid === expectedCeiling &&
        authority.publicIndexEntryCid === carrier.indexCid, 'Foreign or repeated original Result terminal authority');
      authorizationContexts.add(authority.authorizationContextCid);
    }
    if (measuredPublicSink) {
      requireValue(typeof ack.attemptIdSha256 === 'string' && digest(ack.attemptIdSha256) &&
        !publicReaders.has(ack.attemptIdSha256),
        'Missing or repeated original Result public reader');
      publicReaders.add(ack.attemptIdSha256);
    }
    attempts.add(ack.attemptCid);
    receipts.add(ack.receiptCid);
  };
  checkAck(value.seedAcknowledgement);
  const delivery = pythonCases.sqliteDurableWork.delivery;
  const writeRoles = [{...delivery[0], ...delivery[1]}, delivery[2]];
  const writes = writeRoles.map(group => Object.values(group).reduce((sum, count) => sum + count, 0));
  if (savedAccountObserved) verifyStandardSavedResultAccount(value);
  else requireValue(value.account === undefined && value.storedPublication === undefined,
    'Original saved Result Account requires matching receipts');
  const authorityRows = writeAuthorityObserved ? verifyResultCurrentAuthorityRows(value, savedAccountObserved) : 0;
  requireValue(writeAuthorityObserved || value.currentAuthorityRows === undefined, 'Original Result current authority requires matching receipts');
  const bindCurrent = bindOwnedCurrentHostFiles(value.currentFences, exactCurrent);
  const tapes = new Set<string>();
  const reducedTapes = new Set<string>();
  const writeReadbackReceipts = new Set<unknown>();
  let previous: string | undefined;
  const positionFacts = positions.map((position, iteration) => {
    const census = position?.readStatementCensus;
    const scopes = Object.entries(position?.ownedReadCallsByScope ?? {});
    requireValue(position?.iteration === iteration && digest(position.beforeSha256) &&
      typeof position.afterSha256 === 'string' && digest(position.afterSha256) &&
      position.afterSha256 !== position.beforeSha256 &&
      (previous === undefined || position.beforeSha256 === previous) &&
      isDeepStrictEqual(position.writeRoles, writeRoles) && isDeepStrictEqual(position.durableWritesByGroup, writes) &&
      position.deliveredSha256 === deliveredSha256 && validStatementCensus(census) &&
      integer(position.ownedReadTransactions) && position.ownedReadTransactions > 0 && scopes.some(([scope]) => scope === 'read') &&
      scopes.every(([scope, calls]) => ['outside', 'read', 'write'].includes(scope) && integer(calls) && calls > 0) &&
      scopes.reduce((sum, [, calls]) => sum + (calls as number), 0) <= census.count,
    'SQLite Result replay differs from its original durable operation order or read census');
    const replayTapeSha256 = position.replayTapeSha256;
    let reducedReadReplay;
    if (growing) {
      requireValue(position.deliveriesBefore === iteration + 1 && position.deliveriesAfter === iteration + 2 &&
        typeof replayTapeSha256 === 'string' && digest(replayTapeSha256) && !tapes.has(replayTapeSha256),
      'Original SQLite Result population repeated a tape or changed delivery history');
      tapes.add(replayTapeSha256);
      assessOwnedReadPositions(position.originalReadStatementCensus, position, position.originalOwnerReadGroups, false);
      if (reducedReads) {
        reducedReadReplay = assessReducedReadReplay(position.reducedReadReplay, position, census, replayTapeSha256);
        requireValue(!reducedTapes.has(reducedReadReplay.programSha256), 'Repeated SQLite Result reduced replay tape');
        reducedTapes.add(reducedReadReplay.programSha256);
      }
    }
    checkAck(position.terminalAck);
    const terminal = position.terminalReadback;
    if (indexedTerminal) {
      requireValue(terminal && isDeepStrictEqual(terminal.acknowledgement, position.terminalAck) &&
        validStatementCensus(terminal.readStatementCensus) && terminal.readStatementCensus.count === 8,
      'Indexed SQLite Result terminal readback differs from the original acknowledgement');
    }
    const files = position.fileReads;
    const allocation = files?.at(-1);
    requireValue(Array.isArray(files) && files[0]?.action === 'pread' && files[0].afterCommits === 0 &&
      allocation?.stream === 'allocation' && allocation.action === 'close' && allocation.site === 'close' &&
      allocation.afterCommits === writes.length, 'Incomplete original Result carrier or allocation retirement');
    const readers = new Set<string>(), opened = new Set<string>();
    let lastCommit = 0;
    for (const file of files.slice(0, -1)) {
      const {stream, action, afterCommits} = file;
      requireValue(typeof stream === 'string' && /^retained-\d+$/u.test(stream) &&
        integer(afterCommits) && afterCommits >= lastCommit && afterCommits <= writes.length,
      'Foreign or out-of-order original SQLite Result file event');
      lastCommit = afterCommits;
      if (action === 'pread') {
        requireValue(!opened.has(stream) && integer(file.readBytes) && file.readBytes === carrier.physicalBytes && file.offset === 0 &&
          integer(file.requestedBytes) && file.requestedBytes >= file.readBytes && afterCommits < writes.length,
        'SQLite Result replay did not read its original sealed bytes');
        opened.add(stream);
        readers.add(stream);
      } else {
        requireValue(action === 'close' && readers.delete(stream), 'SQLite Result replay retired a foreign reader');
      }
    }
    requireValue(readers.size === 0, 'SQLite Result replay did not close its original readers');
    // Every recorded pread already belongs to the selected sealed Result carrier.
    const currentHostFiles = bindCurrent(position.currentFiles, 0);
    const currentFileBoundaries = observedFileBoundaries
      ? assessResultFileBoundaries(position.currentFileBoundaries, currentHostFiles?.observations) : undefined;
    const publicSink = measuredPublicSink
      ? assessObservedResultSink(position.publicSink, position.terminalAck, rows, Buffer.byteLength(deliveries), deliveredSha256)
      : undefined;
    const productPrecommit = productPrecommitObserved ? [
      {phase: 'first', priorCommits: 0, preparedWrites: writes[0], ...(savedAccountObserved ? {origin: 'saved'} : {})},
      {phase: 'terminal', priorCommits: 1, preparedWrites: writes[1], ...(savedAccountObserved ? {origin: 'saved'} : {})},
    ] : undefined;
    requireValue(isDeepStrictEqual(position.productPrecommit, productPrecommit),
      'Original Result precommit validations differ from the actual write groups');
    const writeFenceChecks = position.writeFenceChecks;
    if (writeFencesObserved) {
      const batches = position.originalOwnerReadGroups?.filter(group =>
        group.kind === 'metadata-fence-comparison' && group.transactionScope === 'write');
      const selectedWriteReads = position.reducedReadReplay?.ownedReadCallsByScope?.write;
      requireValue(Array.isArray(writeFenceChecks) && writeFenceChecks.length === writes.length &&
        batches?.length === writes.length && integer(selectedWriteReads) &&
        writeFenceChecks.every((entry, index) => {
          const {checks, afterWrites} = entry ?? {};
          const original = batches.find(row => row.afterCommits === index);
          return isDeepStrictEqual(entry, {checks, afterWrites}) && integer(checks) &&
            integer(afterWrites) && afterWrites > 0 && afterWrites <= checks &&
            integer(original?.calls) && checks <= original.calls;
        }) && writeFenceChecks.reduce((count, item) => count + Number(item.checks), 0) <= selectedWriteReads,
      'Original Result write fences differ from the observed write transactions');
    } else requireValue(writeFenceChecks === undefined, 'Original Result write fences require matching receipts');
    const writeReadback = position.writeReadback;
    if (writeReadbackObserved) {
      const selectedWriteReads = position.reducedReadReplay?.ownedReadCallsByScope?.write;
      const rowsRead = writes.map((count, index) => count - Number(index === 1));
      requireValue(Array.isArray(writeReadback) && writeReadback.length === writes.length &&
        integer(selectedWriteReads) && writeFenceChecks &&
        writeReadback.every((entry, index) => {
          const {rows, sharesTerminalRecordWithHead, evidenceSha256} = entry ?? {};
          return isDeepStrictEqual(entry, {rows, sharesTerminalRecordWithHead, evidenceSha256}) &&
            rows === rowsRead[index] && sharesTerminalRecordWithHead === (index === 1) && digest(evidenceSha256);
        }) && new Set(writeReadback.map(entry => entry.evidenceSha256)).size === writes.length &&
        rowsRead.reduce((total, count) => total + count, 0) + authorityRows * writes.length +
          writeFenceChecks.reduce((total, entry) => total + Number(entry.checks), 0) <= selectedWriteReads,
      'Original Result staged rows differ from the observed write transactions');
      for (const entry of writeReadback) {
        requireValue(!writeReadbackReceipts.has(entry.evidenceSha256), 'Repeated original Result staged row evidence');
        writeReadbackReceipts.add(entry.evidenceSha256);
      }
    } else requireValue(writeReadback === undefined, 'Original Result staged rows require matching receipts');
    const writeAuthorityChecks = writeAuthorityObserved ? writes.map(() => authorityRows) : undefined;
    requireValue(isDeepStrictEqual(position.writeAuthorityChecks, writeAuthorityChecks),
      'Missing original Result current authority row checks in write order');
    previous = position.afterSha256;
    return {iteration, resultBearingStatements: census.count, readTransactions: position.ownedReadTransactions,
      durableWritesByGroup: writes, fileReads: opened.size, ...(currentHostFiles === undefined ? {} : {currentHostFiles}),
      ...(reducedReadReplay === undefined ? {} : {reducedReadReplay}),
      ...(currentFileBoundaries === undefined ? {} : {currentFileBoundaries}),
      ...(publicSink === undefined ? {} : {publicSink}),
      ...(productPrecommit === undefined ? {} : {productPrecommit}),
      ...(writeFenceChecks === undefined ? {} : {writeFenceChecks}),
      ...(writeReadback === undefined ? {} : {writeReadback}),
      ...(writeAuthorityChecks === undefined ? {} : {writeAuthorityChecks}),
      ...(indexedTerminal ? {terminalReadStatements: terminal?.readStatementCensus?.count} : {}),
      ...(growing ? {deliveriesBefore: iteration + 1, deliveriesAfter: iteration + 2, replayTapeSha256} : {})};
  });
  const measurement = measuredResult ? assessMeasuredResultControl(stage, platform, value, positions, releasePopulation,
    measuredHostFiles ? positionFacts.map(position => position.currentHostFiles) : undefined, measuredAuthority,
    measuredPublicSink ? positionFacts.map(position => position.publicSink) : undefined) : undefined;
  return {observationSha256: createHash('sha256').update(text).digest('hex'), positionFacts,
    ...(measurement === undefined ? {} : {matchedResultControl: measurement}),
    ...(releasePopulation ? {releasePopulation: true as const, releaseConnectionConditions: value.connectionConditions} : {}),
    acceptanceEligible: false as const};
}

function freshCurrentChecks(fences: Current['fences'], names: readonly string[], original: OwnedReplaySource,
    groups: readonly Record<string, number>[]) {
  const host = verifyCurrentHostFiles(fences, names, original.currentFiles);
  const checks = original.currentFileChecks;
  requireValue(Array.isArray(checks) && checks.length > 0, 'Missing fresh Run physical Host checks');
  const commits = groups.length;
  const boundaries = new Set<string>(), pairedWrites = new Set<number>();
  let previous = -1;
  let source = 0, state = 0;
  for (const check of checks) {
    requireValue(check && Object.keys(check).length === 4 && integer(check.afterCommits) && check.afterCommits <= commits &&
      check.afterCommits >= previous && ['outside', 'read', 'write'].some(scope => scope === check.transactionScope) &&
      (check.transactionScope !== 'write' || check.afterCommits < commits) &&
      integer(check.source) && integer(check.state) && check.source + check.state > 0,
    'Foreign or out-of-order fresh Run physical Host check');
    const boundary = `${check.afterCommits}:${String(check.transactionScope)}`;
    requireValue(!boundaries.has(boundary), 'Repeated fresh Run physical Host check group');
    boundaries.add(boundary);
    if (check.transactionScope === 'write' && check.source > 0 && check.state > 0) pairedWrites.add(check.afterCommits);
    previous = check.afterCommits;
    source += check.source;
    state += check.state;
  }
  const leading = checks[0]?.afterCommits;
  requireValue(integer(leading) && groups.slice(0, leading).every(group => Object.keys(group).length === 1 && group[epoch] === 1) &&
    pairedWrites.has(commits - 2) && pairedWrites.has(commits - 1) &&
    source === host.observations.source && state === host.observations.state,
  'Fresh Run physical Host checks do not cover their original receivers and delivery commits');
  return host;
}

type FreshOwnerSample = Sample & FieldMap<'startedNs' | 'endedNs' | 'programSha256' | 'beforeSha256' | 'afterSha256' |
  'durableWritesByGroup' | 'guardedCommits' | 'custodySha256' | 'publicSink' | 'accountDecisions' | 'requestConstruction' |
  'requestBeforeCommit' | 'deliveryAuthority' | 'publicationAuthority' | 'stableWriteReadsSha256' | 'stableReadSnapshotsSha256' |
  'retainedEpochReads' | 'boundedInventoryBatches' | 'boundedWriteInventoryBatches' | 'issuanceAuthoritySha256' |
  'runStartAuthoritySha256' | 'payloadAuthoritySha256' | 'retainedReadTransactionsSha256' | 'sealedReopenReadSha256' |
  'sealedReopenSnapshot' | 'terminalAckRead'>;
type FreshOwnerChild = FieldMap<'kind' | 'purpose' | 'acceptanceEligible' | 'profiled' | 'firstClose' | 'pid' | 'clock' |
  'packageVersion' | 'specificationSha256' | 'snapshotSha256' | 'closedReplayDatabaseSha256' | 'storeIdentity' | 'source' |
  'platform' | 'cohortSha256' | 'stageSha256' | 'operation' | 'moduleSha256' | 'imageSha256' | 'fixtureSha256' |
  'sqliteQuerySha256' | 'environment' | 'sqliteVersion' | 'settings' | 'connectionConditions' | 'seedRun'> &
  {samples?: FreshOwnerSample[]};

type FreshWriteFiles = {beforeFiles?: FieldMap<'source' | 'state'>; afterFiles?: FieldMap<'source' | 'state'>};

function freshWriteFiles(original: OwnedReplaySource | undefined, proof: FreshWriteFiles, priorCommits: number) {
  const file = original?.currentFileChecks?.find(check => check.transactionScope === 'write' && check.afterCommits === priorCommits);
  requireValue(file && proof.beforeFiles && Object.keys(proof.beforeFiles).length === 2 &&
    proof.afterFiles && Object.keys(proof.afterFiles).length === 2, 'Missing original SQLite write Host files');
  const observed = (receiver: 'source' | 'state') => {
    const earlier = proof.beforeFiles?.[receiver], later = proof.afterFiles?.[receiver];
    requireValue(integer(earlier) && earlier > 0 && integer(later) && earlier + later === file[receiver],
      'Original SQLite file checks differ across the write boundary');
    return Number(later > 0);
  };
  const source = observed('source'), state = observed('state');
  requireValue(source === state, 'Original SQLite post-write Host receivers differ');
  return {afterFiles: {source, state}, beforeFiles: {source: 1, state: 1}};
}

function assessFreshIssuanceAuthority(original: OwnedReplaySource | undefined, measured: unknown,
    groups: readonly Record<string, number>[]) {
  type Epoch = Member & {generation: string};
  type Proof = FieldMap<'fenceSha256' | 'phase' | 'priorCommits'> & FreshWriteFiles & {epoch?: Epoch};
  const proofs = original?.issuanceAuthority as Proof[] | undefined;
  const before = original?.epochTransition?.before as Epoch | undefined;
  const after = original?.epochTransition?.after as Epoch | undefined;
  requireValue(Array.isArray(proofs) && proofs.length === 2 && before && after,
    'Missing original SQLite pre-write issuance authority');
  const stages = [['submission', 'client_submitted_intent_custody'], ['run', 'client_run_reference_index']] as const;
  let lastClock = before;
  const checked = stages.map(([phase, role], index) => {
    const priorCommits = groups.findIndex(group => Object.hasOwn(group, role));
    const proof = proofs[index], clock = proof?.epoch;
    const priorWrites = groups.slice(0, priorCommits).reduce((total, group) => total + (group[epoch] ?? 0), 0);
    requireValue(priorCommits >= 0 && proof && Object.keys(proof).length === 6 && proof.phase === phase &&
      proof.priorCommits === priorCommits && digest(proof.fenceSha256) && clock && Object.keys(clock).length === 3 &&
      integer(clock.length) && clock.length > 0 && digest(clock.sha256) &&
      clock.generation === String(BigInt(before.generation) + BigInt(priorWrites)) &&
      (clock.generation === lastClock.generation ? isDeepStrictEqual(clock, lastClock) : clock.sha256 !== lastClock.sha256) &&
      (clock.generation !== after.generation || isDeepStrictEqual(clock, after)),
    'Original SQLite issuance epoch, transaction or Host checks differ');
    lastClock = clock;
    return {...freshWriteFiles(original, proof, priorCommits),
      epoch: {generation: clock.generation, length: clock.length, sha256: clock.sha256},
      fenceSha256: proof.fenceSha256, phase, priorCommits};
  });
  requireValue(measured === evidenceHash(checked), 'Measured SQLite did not verify original issuance before the writes');
}

function assessFreshRunStartAuthority(original: OwnedReplaySource | undefined, measured: unknown,
    groups: readonly Record<string, number>[]) {
  type Proof = FreshWriteFiles & FieldMap<'afterRunSha256' | 'beforeRunSha256' | 'fenceSha256' | 'generation' | 'phase' |
    'priorCommits' | 'readsSha256'>;
  const proofs = original?.runStartAuthority as Proof[] | undefined;
  const issued = groups.findIndex(group => Object.hasOwn(group, 'client_run_reference_index'));
  const commits = groups.flatMap((group, commit) => commit > issued && isDeepStrictEqual(group, {client_runs: 1}) ? [commit] : []);
  requireValue(issued >= 0 && Array.isArray(proofs) && proofs.length === 3 && commits.length === 3,
    'Missing original SQLite Run start authority');
  let prior: string | undefined;
  const checked = ['bind', 'reserve', 'claim'].map((phase, index) => {
    const proof = proofs[index], priorCommits = commits[index], generation = index + 1;
    requireValue(proof && Object.keys(proof).length === 9 && integer(priorCommits) &&
      proof.phase === phase && proof.priorCommits === priorCommits && proof.generation === generation &&
      digest(proof.beforeRunSha256) && typeof proof.afterRunSha256 === 'string' && digest(proof.afterRunSha256) &&
      proof.beforeRunSha256 !== proof.afterRunSha256 &&
      (prior === undefined || proof.beforeRunSha256 === prior) && digest(proof.fenceSha256) && digest(proof.readsSha256),
    'Original SQLite Run start lost its ordered CAS or current rows');
    prior = proof.afterRunSha256;
    const {afterFiles, beforeFiles} = freshWriteFiles(original, proof, priorCommits);
    return {afterFiles, afterRunSha256: proof.afterRunSha256, beforeFiles, beforeRunSha256: proof.beforeRunSha256,
      fenceSha256: proof.fenceSha256, generation, phase, priorCommits, readsSha256: proof.readsSha256};
  });
  requireValue(measured === evidenceHash(checked), 'Measured SQLite did not verify the original Run start authority');
}

function assessFreshPayloadAuthority(original: OwnedReplaySource | undefined, measured: unknown,
    groups: readonly Record<string, number>[], start: number, publication: number) {
  type Proof = FreshWriteFiles & FieldMap<'phase' | 'priorCommits' | 'fenceSha256' | 'readsSha256' | 'writesSha256'>;
  const proofs = original?.payloadAuthority as Proof[] | undefined;
  const payload = {payload_record: 1}, allocation = {publication_payload_allocation: 1};
  const capacity = {physical_capacity_reservation: 1, physical_capacity_namespace_usage: 1, physical_capacity_store_usage: 1};
  const phases = [['intent', payload, true], ['capacity', capacity, false], ['reserved', payload, false],
    ['writing', payload, false], ['allocation-intent', allocation, true], ['allocation-owned', allocation, true],
    ['writer-owned', payload, false], ['sealed', payload, false]] as const;
  requireValue(Array.isArray(proofs) && proofs.length === phases.length && publication === start + phases.length,
    'Missing original SQLite payload authority before publication');
  const checked = phases.map(([phase, group, fence], index) => {
    const priorCommits = start + index, proof = proofs[index];
    requireValue(proof && Object.keys(proof).length === 7 && proof.phase === phase && proof.priorCommits === priorCommits &&
      isDeepStrictEqual(groups[priorCommits], group) && (fence ? digest(proof.fenceSha256) : proof.fenceSha256 === null) &&
      digest(proof.readsSha256) && digest(proof.writesSha256),
    'Original SQLite payload lost its ordered write, readback or current fence');
    const {afterFiles, beforeFiles} = freshWriteFiles(original, proof, priorCommits);
    return {afterFiles, beforeFiles, fenceSha256: proof.fenceSha256, phase, priorCommits,
      readsSha256: proof.readsSha256, writesSha256: proof.writesSha256};
  });
  const carrier = original?.fileEvents;
  const steps = [['sync_area_creation', 'fsync', publication - 3], ['sync_creation', 'fsync', publication - 2],
    ['advance_snapshot', 'pread', publication - 1], ['read_reader', 'pread', publication]] as const;
  let previous = -1;
  for (const [site, action, afterCommits] of steps) {
    const matches = carrier?.flatMap((event, index) => event.site === site && event.action === action ? [index] : []) ?? [];
    const index = matches[0];
    requireValue(matches.length === 1 && integer(index) && index > previous && carrier?.[index]?.afterCommits === afterCommits,
      'Original SQLite payload carrier crossed its allocation, seal or publication commit');
    previous = index;
  }
  requireValue(measured === evidenceHash(checked), 'Measured SQLite did not verify original payload authority');
}

function assessFreshDeliveryAuthority(observed: OwnedReplaySource | undefined, measured: unknown, start: number,
    writes: readonly number[], ordered: boolean) {
  const original = observed?.deliveryAuthority;
  const post = observed?.postDelivery, rowDigests = observed?.deliveryRowsSha256;
  if (ordered) {
    requireValue(Array.isArray(post) && post.length === 2 && Array.isArray(rowDigests) && rowDigests.length === 2,
      'Fresh SQLite delivery lacks its original physical checks after validation');
  } else {
    requireValue(post === undefined && rowDigests === undefined, 'Undeclared fresh SQLite post-delivery checks');
  }
  requireValue(Array.isArray(original) && Array.isArray(measured) && original.length === 2 && measured.length === 2,
    'Missing original fresh SQLite delivery authority in both writes');
  const permission = {runRead: 'local-run-control', namedResult: 'no_match', originalResultRead: 'local-result-original-read'};
  let previousEnd = -1;
  for (const [index, phase] of ['first', 'terminal'].entries()) {
    const item = original[index] as (FieldMap<'priorCommits' | 'phase' | 'currentRows' | 'currentRowsSha256'> &
      {fences?: ResultWriteFenceCheck; writeReadback?: ResultWriteReadback}) | undefined;
    requireValue(item && Object.keys(item).length === 6 && item.phase === phase && item.priorCommits === start + index &&
      item.currentRows === 11 && digest(item.currentRowsSha256) &&
      item.fences && Object.keys(item.fences).length === 2 && integer(item.fences.checks) &&
      integer(item.fences.afterWrites) && item.fences.afterWrites > 0 && item.fences.afterWrites <= item.fences.checks &&
      item.writeReadback && Object.keys(item.writeReadback).length === 3 && digest(item.writeReadback.evidenceSha256) &&
      item.writeReadback.rows === writes[index] - index && item.writeReadback.sharesTerminalRecordWithHead === (index === 1) &&
      isDeepStrictEqual(measured[index], {...item, accountDecisions: permission}),
    'Fresh SQLite delivery authority differs from its original staged rows, fences or permission');
    if (ordered) {
      const boundary = assessFreshPostCommitChecks((post as unknown[])[index], (rowDigests as unknown[])[index],
        item.currentRowsSha256, 'postDelivery', 'Fresh SQLite delivery lacks its original physical checks after validation');
      requireValue(boundary.start > previousEnd, 'Fresh SQLite changed the order of its delivery validations');
      previousEnd = boundary.end;
    }
  }
}

function assessFreshPostCommitChecks(value: unknown, originalRowsSha256: unknown, bound: unknown,
    field: 'postPublisher' | 'postDelivery', message: string) {
  const post = value as FieldMap<'authorize' | 'reservation' | 'row'> & {
    afterFiles?: FieldMap<'source' | 'state'>; metadata?: unknown[];
  } | undefined;
  const files = post?.afterFiles;
  const metadata = post?.metadata;
  requireValue(post && Object.keys(post).length === 5 && files && Object.keys(files).length === 2 &&
    integer(files.source) && files.source > 0 && integer(files.state) && files.state > 0 &&
    integer(post.authorize) && post.authorize > 0 && integer(post.reservation) && post.reservation > post.authorize &&
    integer(post.row) && post.row > post.authorize && post.row !== post.reservation &&
    Array.isArray(metadata) && metadata.length > 0 && metadata.every((point, index) =>
      integer(point) && point > Number(index === 0 ? post.authorize : metadata[index - 1]) &&
      point !== post.row && point !== post.reservation) &&
    digest(originalRowsSha256) &&
    bound === evidenceHash({originalRowsSha256, [field]: {
      afterFiles: {source: files.source, state: files.state}, authorize: post.authorize, metadata,
      reservation: post.reservation, row: post.row,
    }}), message);
  return {start: post.authorize, end: Math.max(post.reservation, post.row, Number(metadata.at(-1)))};
}

function assessFreshPublicationAuthority(original: OwnedReplaySource | undefined, measured: unknown, commit: number,
    writes: number, ordered: boolean) {
  const ref = original?.run, publication = original?.storedPublication;
  requireValue(pythonRunReference(ref) && ref.namespaceId === 'local' && publication,
    'Missing original fresh SQLite publisher scope');
  const fact = {allowed: true, authorityScopeCid: ref.authorityScopeCid, indexCid: publication.publicIndexEntryCid,
    namespaceId: ref.namespaceId, requestCid: publication.publicationRequestCid, runDefinitionCid: ref.runDefinitionCid,
    stage: 'commit'};
  const proof = original?.publicationAuthority as (FieldMap<'priorCommits' | 'currentRows' | 'taskChunks' |
    'authorityRowsSha256' | 'factSha256'> & {fences?: ResultWriteFenceCheck}) | undefined;
  requireValue(isDeepStrictEqual(original?.publisherCommit, [{priorCommits: commit, preparedWrites: writes, fact}]) &&
    proof && Object.keys(proof).length === 6 && proof.priorCommits === commit && proof.currentRows === 7 &&
    integer(proof.taskChunks) && proof.taskChunks >= 1 && proof.taskChunks <= 3 && digest(proof.authorityRowsSha256) &&
    proof.factSha256 === evidenceHash(fact) && proof.fences && Object.keys(proof.fences).length === 2 &&
    integer(proof.fences.checks) && integer(proof.fences.afterWrites) && proof.fences.afterWrites > 0 &&
    proof.fences.afterWrites <= proof.fences.checks && isDeepStrictEqual(measured, proof),
  'Fresh SQLite publication authority differs from its original staged publisher or current rows');
  if (ordered) {
    assessFreshPostCommitChecks(original?.postPublisher, original?.publisherRowsSha256, proof.authorityRowsSha256,
      'postPublisher', 'Fresh SQLite publication lacks its original physical checks after authorization');
  } else {
    requireValue(original?.postPublisher === undefined && original?.publisherRowsSha256 === undefined,
      'Undeclared fresh SQLite post-publisher checks');
  }
}

// The exact SQL template in benchmark-python-sqlite-fresh-run.py. Its
// independent statement observation must count one statement per batch.
const freshInventoryStatement = '34a22e2a1f74852b92ced2e74ae1b05bbab4c54ef40afbc98896b2caf6275e8f';

function assessFreshInventory(value: unknown, reduced: OwnedReplaySource['reducedReplay'], scoped: boolean) {
  type Groups = Record<string, FieldMap<'batches' | 'reads'>>;
  const proof = value as (FieldMap<'boundariesSha256' | 'planSha256'> & {
    groups?: Groups; groupsByScope?: Record<string, Groups>;
  }) | undefined;
  const declared = scoped ? proof?.groupsByScope : {read: proof?.groups};
  requireValue(proof && Object.keys(proof).length === 3 && digest(proof.boundariesSha256) && digest(proof.planSha256) &&
    declared && typeof declared === 'object' && !Array.isArray(declared), 'Invalid original SQLite inventory batch evidence');
  let batches = 0, reads = 0, writeBatches = 0;
  const groupsByScope = Object.fromEntries(Object.entries(declared).sort().map(([scope, groups]) => {
    requireValue((scope === 'read' || (scoped && scope === 'write')) && groups && typeof groups === 'object' &&
      !Array.isArray(groups), 'Invalid original SQLite inventory transaction scope');
    let scopeReads = 0;
    const normalized = Object.fromEntries(Object.entries(groups).sort().map(([role, group]) => {
      requireValue(group && Object.keys(group).length === 2 && integer(group.batches) && group.batches > 0 &&
        integer(group.reads) && group.reads >= 2 * group.batches &&
        ((role === 'client_local_adoption' && group.reads === 2 * group.batches) ||
         (role === 'client_local_settings' && group.reads <= 10 * group.batches)),
      'Invalid original SQLite inventory cursor count');
      batches += group.batches;
      if (scope === 'write') writeBatches += group.batches;
      scopeReads += group.reads;
      return [role, {batches: group.batches, reads: group.reads}];
    }));
    const retained = reduced?.ownedReadCallsByScope?.[scope] ?? 0;
    requireValue(integer(retained) && scopeReads <= retained, 'Original SQLite inventory exceeds its transaction scope');
    reads += scopeReads;
    return [scope, normalized];
  }));
  requireValue(
    (reduced?.readStatementCensus?.countsByTemplateSha256?.[freshInventoryStatement] ?? 0) === batches,
  'Original SQLite inventory batches differ from the executed statement census');
  return {batches, coalescedStatements: reads - batches, ...(scoped ? {writeBatches} : {}),
    proof: {boundariesSha256: proof.boundariesSha256,
      ...(scoped ? {groupsByScope} : {groups: groupsByScope.read}), planSha256: proof.planSha256}};
}

function assessFreshStableReadSnapshots(original: OwnedReplaySource, writes: readonly number[], controlVersion: number) {
  const boundedInventory = controlVersion >= 9;
  const preserveSnapshots = controlVersion >= 14;
  const selection = original.stableReadSnapshots as (FieldMap<'writeSelectedProgramSha256' | 'retainedEpochReads' | 'inventory'> & {
    readMethods?: Record<string, unknown>; removedTransactions?: FieldMap<'count' | 'priorCommits'>[];
    retainedTransactions?: FieldMap<'count' | 'priorCommits'>[];
  }) | undefined;
  const methods = selection?.readMethods;
  const supported = ['read_row', 'read_header', 'scan_range', 'scan_name_key', 'read_target_headers',
    'task_material_count_matches', 'first_metadata_fence_difference'];
  const outside = original.reducedReplay?.ownedReadCallsByScope?.outside ?? 0;
  requireValue(selection && Object.keys(selection).length === (preserveSnapshots ? 6 : boundedInventory ? 5 : 4) &&
    typeof selection.writeSelectedProgramSha256 === 'string' &&
    digest(selection.writeSelectedProgramSha256) && methods && typeof methods === 'object' && !Array.isArray(methods) &&
    Object.entries(methods).every(([method, count]) => supported.includes(method) && integer(count) && count > 0) &&
    Array.isArray(selection.removedTransactions) && integer(selection.retainedEpochReads) && integer(outside) &&
    selection.retainedEpochReads <= outside, 'Invalid fresh SQLite stable read snapshot selection');
  const removedCalls = Object.values(methods).reduce<number>((total, count) => total + (count as number), 0);
  const originalGroups = (values: FieldMap<'count' | 'priorCommits'>[]) => {
    let previous = -1, total = 0;
    const groups = values.map(group => {
      const {count, priorCommits} = group ?? {};
      requireValue(group && Object.keys(group).length === 2 && integer(priorCommits) && priorCommits <= writes.length &&
        priorCommits > previous && integer(count) && count > 0, 'Foreign fresh SQLite read transaction group');
      previous = priorCommits;
      total += count;
      return {count, priorCommits};
    });
    return {groups, total};
  };
  const {groups, total: removedTransactions} = originalGroups(selection.removedTransactions);
  requireValue(removedTransactions <= removedCalls &&
    ((removedCalls === 0) === (selection.writeSelectedProgramSha256 === original.reducedReplay?.programSha256)),
  'Fresh SQLite stable read snapshot selection changed its physical tape');
  let retainedTransactions: ReturnType<typeof originalGroups> | undefined;
  if (preserveSnapshots) {
    requireValue(removedCalls === 0 && Array.isArray(selection.retainedTransactions),
      'Fresh SQLite comparison cannot remove separate original read transactions');
    retainedTransactions = originalGroups(selection.retainedTransactions);
    requireValue(retainedTransactions.total > 0 && retainedTransactions.total === original.reducedReplay?.ownedReadTransactions,
      'Fresh SQLite comparison lost its original read transaction population');
  }
  const inventory = boundedInventory ? assessFreshInventory(selection.inventory, original.reducedReplay, controlVersion >= 10) : undefined;
  return {removedCalls, removedTransactions, retainedEpochReads: selection.retainedEpochReads, inventory,
    ...(retainedTransactions && {retainedTransactionsSha256: evidenceHash(retainedTransactions.groups),
      retainedTransactions: retainedTransactions.groups}),
    writeSelectedProgramSha256: selection.writeSelectedProgramSha256,
    sha256: evidenceHash({...(inventory === undefined ? {} : {inventory: inventory.proof}),
      readMethods: Object.fromEntries(Object.entries(methods).sort()), removedTransactions: groups,
      retainedEpochReads: selection.retainedEpochReads,
      ...(retainedTransactions && {retainedTransactions: retainedTransactions.groups}),
      writeSelectedProgramSha256: selection.writeSelectedProgramSha256})};
}

function assessFreshStableWriteReads(original: OwnedReplaySource | undefined, measured: unknown, writes: readonly number[],
    snapshots: ReturnType<typeof assessFreshStableReadSnapshots> | undefined) {
  const selected = original?.stableWriteReads as (FieldMap<'adjacentProgramSha256'> & {
    adjacentRemovedByScope?: FieldMap<'read' | 'write'>;
    writeGroups?: FieldMap<'priorCommits' | 'phase' | 'method' | 'count'>[];
  }) | undefined;
  const adjacent = selected?.adjacentRemovedByScope;
  const removed = original?.reducedReplay?.removedReadCallsByScope;
  requireValue(selected && Object.keys(selected).length === 3 && digest(selected.adjacentProgramSha256) && adjacent &&
    typeof adjacent === 'object' && !Array.isArray(adjacent) &&
    Object.entries(adjacent).every(([scope, count]) => (scope === 'read' || scope === 'write') && integer(count) && count > 0) &&
    Array.isArray(selected.writeGroups) && removed,
  'Invalid fresh SQLite exact-key read selection');
  let previousCommit = -1, previousMethod = '';
  let extra = 0;
  const writeGroups = selected.writeGroups.map(group => {
    const {priorCommits, phase, method, count} = group ?? {};
    requireValue(group && Object.keys(group).length === 4 && integer(priorCommits) && priorCommits < writes.length &&
      writes[priorCommits] >= 3 && phase === 'during' && typeof method === 'string' &&
      ['first_metadata_fence_difference', 'read_header', 'read_row', 'read_target_headers', 'scan_range'].includes(method) &&
      (priorCommits > previousCommit || (priorCommits === previousCommit && method > previousMethod)) && integer(count) && count > 0,
    'Foreign fresh SQLite exact-key read crossed an original write phase');
    previousCommit = priorCommits;
    previousMethod = method;
    extra += count;
    return {count, method, phase, priorCommits};
  });
  const adjacentRead = adjacent.read as number | undefined;
  const adjacentWrite = adjacent.write as number | undefined;
  requireValue((adjacentRead ?? 0) + (snapshots?.removedCalls ?? 0) === (removed.read ?? 0) &&
    (adjacentWrite ?? 0) + extra === (removed.write ?? 0) &&
    ((adjacentRead ?? 0) + (adjacentWrite ?? 0) === 0) === (selected.adjacentProgramSha256 === original?.replayTapeSha256) &&
    (extra === 0) === (selected.adjacentProgramSha256 === (snapshots?.writeSelectedProgramSha256 ?? original?.reducedReplay?.programSha256)) &&
    measured === evidenceHash({adjacentProgramSha256: selected.adjacentProgramSha256,
      adjacentRemovedByScope: Object.fromEntries(Object.entries(adjacent).sort()), writeGroups}),
  'Fresh SQLite exact-key selection does not account for all removed reads');
}

function assessMeasuredFreshOwnerReplay(stage: Stage, platform: string, original: OwnedFreshReplayInput,
  positions: readonly {publicSink?: ReturnType<typeof assessObservedResultSink>;
    reducedReplay?: ReturnType<typeof assessReducedReadReplay>;
    stableReadSnapshots?: ReturnType<typeof assessFreshStableReadSnapshots>}[]) {
  const envelope = original.matchedFreshControl;
  if (envelope === undefined) return undefined;
  const {wait, receiptText: text} = envelope;
  const releasePopulation = original.purpose === 'release-population';
  const population = releasePopulation ? sqliteComparisonPolicy.minimumSamples : 2;
  const version = freshSqliteControlVersion(envelope.kind);
  const sealedReopenRead = version >= 15;
  const terminalAckReadback = version >= 16;
  const sealedReopenSnapshot = version >= 17;
  const sealedReopenCapacity = version >= 18;
  const sealedReopenFileCurrent = version >= 19;
  const currentReadBatches = version >= 20;
  const orderedPublication = version >= 21;
  const orderedDelivery = version >= 22;
  const issuanceAuthority = version >= 11;
  const runStartAuthority = version >= 12;
  const payloadAuthority = version >= 13;
  const preserveSnapshots = version >= 14;
  const stableReadSnapshots = version >= 8;
  const stableWriteReads = version >= 7;
  const publicationAuthority = version >= 6;
  const deliveryAuthority = version >= 5;
  const requestConstruction = version >= 4;
  const accountDecisions = version >= 3;
  const reduced = version >= 2;
  requireValue(original.kind === 'ordinary-python-public-owner-structure/4' && positions.length === population &&
    (!releasePopulation || (requestConstruction && stage.python.interpreterIdentity !== undefined)) &&
    version >= 1 && wait?.code === 0 &&
    integer(wait.pid) && wait.pid > 0 && integer(envelope.collectorPid) && envelope.collectorPid > 0 &&
    wait.pid !== envelope.collectorPid && wait.clock === 'python.perf_counter_ns' && wait.executable === original.interpreter &&
    typeof text === 'string' && Buffer.byteLength(text) <= (releasePopulation ? (publicationAuthority ? 384 : 256) : 64) * 1024 &&
    wait.receiptSha256 === shaUtf8(text) &&
    envelope.restoredDatabaseSha256 === original.closedDatabaseSha256,
  'Unmatched growing SQLite child wait, receipt or restored Store');
  const started = statusClockNs(wait.startedNs, 'fresh Run'), ended = statusClockNs(wait.endedNs, 'fresh Run');
  const child = JSON.parse(text) as FreshOwnerChild;
  const identity = child?.storeIdentity;
  const childKind = `ordinary-python-sqlite-fresh-owner-child/${version}`;
  requireValue(started < ended && child?.kind === childKind && child.purpose === (releasePopulation ? 'release-control' : 'diagnostic') &&
    child.acceptanceEligible === false && child.profiled === false && child.firstClose === true && child.pid === wait.pid &&
    child.clock === wait.clock && typeof child.packageVersion === 'string' && /^\d+\.\d+\.\d+$/u.test(child.packageVersion) &&
    child.packageVersion === original.packageVersion && (!releasePopulation || child.packageVersion === '0.0.3') &&
    isDeepStrictEqual(child.seedRun, original.seed?.run) &&
    (['source', 'platform', 'cohortSha256', 'stageSha256', 'operation', 'moduleSha256', 'imageSha256', 'fixtureSha256',
      'sqliteQuerySha256', 'sqliteVersion'] as const).every(field => child[field] === original[field]) &&
    isDeepStrictEqual(child.settings, original.connectionConditions?.settings) &&
    isDeepStrictEqual(child.connectionConditions, original.connectionConditions?.connectionConditions) &&
    digest(child.specificationSha256) && digest(child.snapshotSha256) && digest(child.closedReplayDatabaseSha256) &&
    identity && original.observations?.every(position => isDeepStrictEqual(position.storedPublication?.storeIdentity, identity)) &&
    Array.isArray(child.samples) && child.samples.length === positions.length,
  'Measured fresh SQLite replay differs from the admitted original installation or physical Store');
  const environmentSha256 = bindPythonSqliteEnvironment(stage, platform, child.environment);
  const callers = new Set<string>();
  const tapes = new Set<string>();
  let previous = started;
  const terminalAckWallNs: number[] = [];
  for (const [index, sample] of child.samples.entries()) {
    const observed = original.observations?.[index], structural = original.replayedPositions?.[index];
    const expectedSink = positions[index]?.publicSink;
    const measuredProgram = reduced ? positions[index]?.reducedReplay?.programSha256 : observed?.replayTapeSha256;
    const work = assessPythonFreshOwnerPosition(observed?.writeGroups);
    const preDelivery = [...work.phases.issuance.groups, ...work.phases.publication.groups];
    const guarded = preDelivery.flatMap((group, i) =>
      ['client_submitted_intent_custody', 'client_run_reference_index', 'public_index'].some(role => Object.hasOwn(group, role)) ? [i] : []);
    guarded.push(preDelivery.length, preDelivery.length + 1);
    requireValue(sample?.iteration === index && integer(sample.wallNs) && sample.wallNs > 0 &&
      integer(sample.cpuUserUs) && integer(sample.cpuSystemUs) && digest(measuredProgram) && sample.programSha256 === measuredProgram &&
      sample.beforeSha256 === structural?.beforeSha256 && sample.afterSha256 === structural?.afterSha256 &&
      isDeepStrictEqual(sample.durableWritesByGroup, work.durableWritesByGroup) && isDeepStrictEqual(sample.guardedCommits, guarded) &&
      sample.custodySha256 === observed?.terminalAck?.custodySha256 && expectedSink && isDeepStrictEqual(sample.publicSink, expectedSink),
    'Measured fresh SQLite position differs from its growing original work or delivery');
    if (releasePopulation) {
      requireValue(typeof measuredProgram === 'string' && !tapes.has(measuredProgram), 'Repeated release SQLite fresh position tape');
      tapes.add(measuredProgram);
    }
    const publish = preDelivery.findIndex(group => Object.hasOwn(group, 'public_index'));
    requireValue(isDeepStrictEqual(sample.accountDecisions, accountDecisions ? [
      {priorCommits: 0, transactionScope: 'outside', runSubmit: 'local-run-control'},
      {priorCommits: publish, transactionScope: 'write', runPublish: 'local-run-control'},
      {priorCommits: preDelivery.length, transactionScope: 'write', runRead: 'local-run-control',
        namedResult: 'no_match', originalResultRead: 'local-result-original-read'},
    ] : undefined), 'Measured fresh SQLite Account decisions differ from their original permission and transaction');
    if (requestConstruction) {
      const request = sample.requestConstruction as FieldMap<'callerRequestId' | 'scopeCid' | 'checkedProgramDefinitionCid' |
        'requestSha256' | 'submissionIntentSha256'> | undefined;
      const ref = observed?.run;
      const issuance = work.phases.issuance.groups.findIndex(group => Object.hasOwn(group, 'client_run_reference_index'));
      const cid = (id: unknown): id is string => typeof id === 'string' && /^sha256:[0-9a-f]{64}$/u.test(id);
      requireValue(request && Object.keys(request).length === 5 && cid(request.callerRequestId) &&
        cid(request.checkedProgramDefinitionCid) && digest(request.requestSha256) && digest(request.submissionIntentSha256) &&
        pythonRunReference(ref) && request.scopeCid === 'sha256:' + evidenceHash({authority_scope_cid: ref.authorityScopeCid,
          caller_request_id: request.callerRequestId, version: 'actql-logical-request/0.1'}) &&
        !callers.has(request.callerRequestId) && isDeepStrictEqual(request, observed?.requestConstruction) &&
        issuance > 0 && sample.requestBeforeCommit === issuance,
      'Measured fresh SQLite Request differs from its original identity or Run issuance boundary');
      callers.add(request.callerRequestId);
    }
    if (deliveryAuthority) {
      assessFreshDeliveryAuthority(observed, sample.deliveryAuthority, preDelivery.length,
        work.durableWritesByGroup.slice(-2), orderedDelivery);
    }
    if (issuanceAuthority) {
      assessFreshIssuanceAuthority(observed, sample.issuanceAuthoritySha256, work.phases.issuance.groups);
    }
    if (runStartAuthority) {
      assessFreshRunStartAuthority(observed, sample.runStartAuthoritySha256, work.phases.issuance.groups);
    }
    if (payloadAuthority) {
      assessFreshPayloadAuthority(observed, sample.payloadAuthoritySha256, preDelivery, work.phases.issuance.commits, publish);
    }
    if (publicationAuthority) {
      assessFreshPublicationAuthority(observed, sample.publicationAuthority, publish, work.durableWritesByGroup[publish],
        orderedPublication);
    }
    if (stableWriteReads) {
      assessFreshStableWriteReads(observed, sample.stableWriteReadsSha256, work.durableWritesByGroup, positions[index]?.stableReadSnapshots);
    }
    if (stableReadSnapshots) {
      const snapshots = positions[index]?.stableReadSnapshots;
      requireValue(snapshots && snapshots.sha256 === sample.stableReadSnapshotsSha256,
        'Measured fresh SQLite read snapshot selection differs from the original');
      requireValue(sample.retainedEpochReads === snapshots.retainedEpochReads,
        'Measured fresh SQLite did not verify each retained outside epoch read');
      if (preserveSnapshots) {
        requireValue(digest(snapshots.retainedTransactionsSha256) &&
          (currentReadBatches || snapshots.retainedTransactionsSha256 === sample.retainedReadTransactionsSha256) &&
          structural?.ownedReadTransactions === observed?.reducedReplay?.ownedReadTransactions,
        'Measured fresh SQLite did not preserve the original read transaction boundaries');
      }
      if (currentReadBatches) {
        const proof = observed?.currentReadBatches as FieldMap<'priorCommits' | 'count' | 'planSha256'> | undefined;
        const priorCommits = work.phases.issuance.commits;
        const group = snapshots.retainedTransactions?.find(item => item.priorCommits === priorCommits);
        requireValue(proof && Object.keys(proof).length === 3 && proof.priorCommits === priorCommits &&
          integer(proof.count) && proof.count >= 0 && proof.count <= (group?.count ?? 0) &&
          digest(proof.planSha256) && digest(original.currentFileOwnersSha256) &&
          sample.retainedReadTransactionsSha256 === evidenceHash({
            currentReadBatches: {count: proof.count, planSha256: proof.planSha256, priorCommits},
            fileOwnersSha256: original.currentFileOwnersSha256, retainedTransactions: snapshots.retainedTransactions}),
        'Measured fresh SQLite did not verify Host inventories in their original read transactions');
      } else {
        requireValue(observed?.currentReadBatches === undefined,
          'Undeclared fresh SQLite Host read batches');
      }
      if (sealedReopenRead) {
        const read = observed?.sealedReopenRead as (FieldMap<'priorCommits' | 'readOrdinal' | 'method' |
          'readSha256' | 'sealedRecordSha256' | 'capacitySha256'>) | undefined;
        const priorCommits = preDelivery.length;
        const group = snapshots.retainedTransactions?.find(item => item.priorCommits === priorCommits);
        const originalRead = observed?.fileEvents?.find(event => event.action === 'pread' && event.site === 'read_original');
        if (sealedReopenCapacity) {
          requireValue(read && integer(originalRead?.readBytes) && originalRead.readBytes > 0 &&
            read.capacitySha256 === evidenceHash(['tuple', [originalRead.readBytes, 1]]),
          'Measured fresh SQLite did not verify the original sealed payload reservation');
        }
        requireValue(read && Object.keys(read).length === (sealedReopenCapacity ? 6 : 5) && read.priorCommits === priorCommits && group &&
          integer(read.readOrdinal) && read.readOrdinal > 0 && read.readOrdinal <= group.count &&
          ['read_row', 'scan_range', 'read_target_body_bundle', 'read_saved_target_body_bundle'].some(method => method === read.method) &&
          digest(read.readSha256) && digest(read.sealedRecordSha256) && originalRead?.afterCommits === priorCommits &&
          sample.sealedReopenReadSha256 === evidenceHash({
            ...(sealedReopenCapacity ? {capacitySha256: read.capacitySha256} : {}),
            method: read.method, priorCommits: read.priorCommits, readOrdinal: read.readOrdinal,
            readSha256: read.readSha256, sealedRecordSha256: read.sealedRecordSha256,
          }),
        'Measured fresh SQLite did not verify its exact sealed payload before reopening the original');
        if (sealedReopenSnapshot) {
          const snapshot = {priorCommits, readOrdinal: read.readOrdinal};
          if (sealedReopenFileCurrent) {
            requireValue(digest(original.currentFileOwnersSha256) &&
              isDeepStrictEqual(sample.sealedReopenSnapshot, {...snapshot, fileOwnersSha256: original.currentFileOwnersSha256}),
            'Measured fresh SQLite did not confirm the original Host files in the sealed reopen transaction');
          } else {
            requireValue(isDeepStrictEqual(sample.sealedReopenSnapshot, snapshot),
              'Measured fresh SQLite did not reopen its exact sealed payload in the original read transaction');
          }
        }
      }
      if (!sealedReopenSnapshot) {
        requireValue(sample.sealedReopenSnapshot === undefined, 'Undeclared fresh SQLite sealed reopen transaction');
      }
      if (snapshots.inventory !== undefined) {
        requireValue(sample.boundedInventoryBatches === snapshots.inventory.batches,
          'Measured fresh SQLite did not verify each selected inventory batch');
        if (snapshots.inventory.writeBatches !== undefined) {
          requireValue(sample.boundedWriteInventoryBatches === snapshots.inventory.writeBatches,
            'Measured fresh SQLite did not verify inventory in the original write scope');
        }
      }
    }
    const begin = statusClockNs(sample.startedNs, 'fresh Run'), finish = statusClockNs(sample.endedNs, 'fresh Run');
    requireValue(begin >= previous && finish <= ended && finish - begin === BigInt(sample.wallNs),
      'Measured fresh SQLite positions escape their original child wait or overlap');
    if (terminalAckReadback) {
      const read = sample.terminalAckRead as FieldMap<'priorCommits' | 'transactionBoundaries' | 'startedNs' | 'endedNs'> | undefined;
      requireValue(read && Object.keys(read).length === 4 && read.priorCommits === work.durableWritesByGroup.length &&
        read.transactionBoundaries === 2, 'Fresh SQLite terminal ACK requires its separate read-only transaction after delivery');
      const first = statusClockNs(read.startedNs, 'fresh terminal ACK');
      const last = statusClockNs(read.endedNs, 'fresh terminal ACK');
      requireValue(first >= begin && last > first && last <= finish,
        'Fresh SQLite terminal ACK read escapes its measured position');
      terminalAckWallNs.push(Number(last - first));
    } else {
      requireValue(sample.terminalAckRead === undefined, 'Undeclared fresh SQLite terminal ACK read witness');
    }
    previous = finish;
  }
  return {summary: latencySummary(child.samples, positions.length), environmentSha256, storeIdentity: identity,
    childWait: {pid: wait.pid, startedNs: String(started), endedNs: String(ended), receiptSha256: wait.receiptSha256},
    ...(releasePopulation ? {purpose: 'release-control' as const} : {}),
    ...(deliveryAuthority ? {deliveryAuthorityVerified: true as const} : {}),
    ...(orderedDelivery ? {deliveryAfterValidationVerified: true as const} : {}),
    ...(publicationAuthority ? {publicationAuthorityVerified: true as const} : {}),
    ...(orderedPublication ? {publisherAfterAuthorizationVerified: true as const} : {}),
    ...(issuanceAuthority ? {issuanceAuthorityVerified: true as const} : {}),
    ...(runStartAuthority ? {runStartAuthorityVerified: true as const} : {}),
    ...(payloadAuthority ? {payloadAuthorityVerified: true as const} : {}),
    ...(preserveSnapshots ? {separateReadTransactionsVerified: true as const} : {}),
    ...(sealedReopenRead ? {sealedReopenReadVerified: true as const} : {}),
    ...(sealedReopenSnapshot ? {sealedReopenSnapshotVerified: true as const} : {}),
    ...(sealedReopenCapacity ? {sealedReopenCapacityVerified: true as const} : {}),
    ...(sealedReopenFileCurrent ? {sealedReopenFileCurrentVerified: true as const} : {}),
    ...(currentReadBatches ? {currentReadBatchesVerified: true as const} : {}),
    ...(terminalAckReadback ? {terminalAckReadback: {includedInSample: true as const,
      additionalReadTransactionsPerPosition: 1, wallNs: terminalAckWallNs}} : {}),
    ...(stableWriteReads ? {stableWriteReadsVerified: true as const} : {}),
    ...(stableReadSnapshots ? {stableReadSnapshotsVerified: true as const} : {}),
    ...(requestConstruction ? {requestConstructionVerified: true as const} : {}),
    ...(accountDecisions ? {accountDecisionsVerified: true as const} : {}), acceptanceEligible: false as const};
}

function assessOwnedFreshReplay(stage: Stage, platform: string, operation: string, text: string) {
  const value = JSON.parse(text) as OwnedFreshReplayInput;
  const publicSinkObserved = value?.kind === 'ordinary-python-public-owner-structure/4';
  const current = publicSinkObserved || value?.kind === 'ordinary-python-public-owner-structure/3';
  const exactPublic = current || value?.kind === 'ordinary-python-public-owner-structure/2';
  requireValue(exactPublic || operation === 'warm-select', 'Historical SQLite control applies only to warm-select');
  const kind = exactPublic ? value.kind as string : 'ordinary-python-public-owner-structure/1';
  requireOwnedReplayIdentity(stage, platform, value, kind, operation);
  const {observations, replayedPositions, seed} = value;
  const releasePopulation = value.purpose === 'release-population';
  if (releasePopulation) requireOwnedConnection(value, operation);
  const queryCase = pythonQueryCase(operation);
  const rows = queryCase.expected;
  if (exactPublic) requireValue(value.sqliteQuerySha256 === evidenceHash(queryCase.sqlite),
    'Foreign bounded SQLite query or parameter binding');
  const storedSha256 = evidenceHash(rows);
  const delivered = rows.map(row => JSON.stringify(row) + '\n').join('');
  const deliverySha256 = shaUtf8(delivered);
  const seedSubmission = exactPublic ? seed?.submissionRowSha256 : seed?.submissionSha256;
  requireValue(value.mode === 'untimed owner observation' && value.acceptanceEligible === false &&
    value.firstClose === true && value.replayFirstClose === true && !Object.hasOwn(value, 'failure') &&
    digest(value.closedDatabaseSha256) && Array.isArray(observations) && observations.length > 0 &&
    observations.length === value.positionCount && Array.isArray(replayedPositions) &&
    replayedPositions.length === observations.length && value.terminalAcknowledgements === observations.length + 1 &&
    pythonRunReference(seed?.run) && typeof seedSubmission === 'string' && digest(seedSubmission) && digest(seed.rowsSha256) &&
    (!exactPublic || seed.rowsSha256 === evidenceHash(pythonQueryCase('warm-select').expected)),
  'Incomplete original physical SQLite replay and terminal population');
  requireValue(value.purpose === undefined || (releasePopulation && value.packageVersion === '0.0.3' &&
    observations.length === sqliteComparisonPolicy.minimumSamples && value.matchedFreshControl !== undefined),
  'Incomplete release SQLite fresh population or unmatched original installation');
  const controlVersion = freshSqliteControlVersion(value.matchedFreshControl?.kind);
  const reduced = controlVersion >= 2;
  requireValue(reduced ? value.reducedReplayFirstClose === true : value.reducedReplayFirstClose === undefined,
    'Fresh Run replay without repeated reads requires its original first close');
  const seedRun = seed.run;
  const currentAuthority = value.currentAuthority;
  const fences = value.currentFences;
  const currentNames = current && fences ? currentFenceMembers(fences).names : undefined;
  if (current) {
    requireValue(fences && currentAuthority && digest(value.currentFileOwnersSha256) &&
      standardSourceFreeAccountMatches(value.account, currentAuthority) &&
      currentAuthority.authorityScopeCid === seedRun.authorityScopeCid &&
      currentAuthority.adoptionCid === 'sha256:' + fences[adoption + 'adoption']?.sha256 &&
      currentAuthority.readOriginalCid === 'sha256:' + fences[settingsFile + 'sdk-read.json']?.sha256 &&
      currentAuthority.policyCid === 'sha256:' + fences[settingsFile + 'result-policy.json']?.sha256 &&
      currentAuthority.format === 'jsonl' && currentAuthority.sink === 'sdk-rows' &&
      currentAuthority.purpose === 'python-local-read' && currentAuthority.maxUses === 1 &&
      integer(currentAuthority.maxBytes) && currentAuthority.maxBytes > 0 && Object.keys(currentAuthority).length === 12,
    'Unmatched fresh Run Account, original read selection or Host policy');
  }
  let currentMembers: string | undefined;
  let priorEpoch = fences?.[epoch];
  let publicationStore: {identity: ResultStoreIdentity; target: string} | undefined;
  const publications = new Set<string>();
  const runs = new Set([seedRun.runDefinitionCid]);
  const submissions = new Set([seedSubmission]);
  const attempts = new Set<string>(), receipts = new Set<string>();
  let priorAfter: string | undefined;
  const positionFacts = observations.map((original, index) => {
    const replay = replayedPositions[index];
    const submission = exactPublic ? original?.submissionRowSha256 : original?.submissionSha256;
    requireValue(original?.iteration === index && replay?.iteration === index &&
      pythonRunReference(original.run) && original.run.namespaceId === seedRun.namespaceId &&
      original.run.authorityScopeCid === seedRun.authorityScopeCid && !runs.has(original.run.runDefinitionCid) &&
      typeof submission === 'string' && digest(submission) && !submissions.has(submission) &&
      original.rowsSha256 === (exactPublic ? storedSha256 : seed.rowsSha256) &&
      digest(replay.beforeSha256) && typeof replay.afterSha256 === 'string' && digest(replay.afterSha256) && replay.beforeSha256 !== replay.afterSha256 &&
      (priorAfter === undefined || priorAfter === replay.beforeSha256) && digest(original.replayTapeSha256),
    'Foreign or out-of-order growing physical SQLite replay position');
    const work = assessPythonFreshOwnerPosition(original.writeGroups);
    requireValue(isDeepStrictEqual(replay.durableWritesByGroup, work.durableWritesByGroup),
      'Replayed SQLite write groups differ from the original position');
    const ack = original.terminalAck;
    const cid = (field: unknown): field is string => typeof field === 'string' && /^sha256:[a-f0-9]{64}$/u.test(field);
    requireValue(original.sealedPayloadSha256 === storedSha256 && replay.reopenedSha256 === storedSha256 &&
      replay.deliveredSha256 === deliverySha256 && cid(ack?.attemptCid) && cid(ack.receiptCid) &&
      !attempts.has(ack.attemptCid) && !receipts.has(ack.receiptCid) && digest(ack.custodySha256),
    'Foreign physical SQLite replay Result or terminal acknowledgement');
    let currentFileMembersSha256: string | undefined;
    if (current) {
      requireValue(fences && currentNames && currentAuthority, 'Missing fresh Run current Host evidence');
      const groups = [...work.phases.issuance.groups, ...work.phases.publication.groups, ...work.phases.delivery.groups];
      const host = freshCurrentChecks(fences, currentNames, original, groups);
      const account = host.members.source['account.json'];
      requireValue(account && typeof value.account === 'string' && account.length === Buffer.byteLength(value.account) &&
        'sha256:' + account.sha256 === currentAuthority.accountConfigurationCid,
      'Fresh Run current Host file does not bind its original Account');
      currentFileMembersSha256 = evidenceHash(host.members);
      currentMembers ??= currentFileMembersSha256;
      requireValue(currentFileMembersSha256 === currentMembers, 'Fresh Run physical Host file membership changed');
      const epochAfter = original.epochTransition?.after as (Member & {generation?: unknown}) | undefined;
      const clockWrites = groups.reduce((total, group) => total + (group[epoch] ?? 0), 0);
      requireValue(priorEpoch && isDeepStrictEqual(original.epochTransition?.before, priorEpoch) &&
        epochAfter && Object.keys(epochAfter).length === 3 && integer(epochAfter.length) && epochAfter.length > 0 &&
        digest(epochAfter.sha256) && typeof epochAfter.generation === 'string' && /^(?:0|[1-9][0-9]{0,18})$/u.test(epochAfter.generation) &&
        integer(clockWrites) && BigInt(epochAfter.generation) - BigInt(priorEpoch.generation) === BigInt(clockWrites) &&
        (clockWrites === 0 ? isDeepStrictEqual(epochAfter, priorEpoch) : epochAfter.sha256 !== priorEpoch.sha256),
      'Fresh Run Submission clock does not match its original committed position');
      priorEpoch = {...epochAfter, generation: epochAfter.generation};
      const {resultAuthority, storedPublication: publication} = original;
      const {requestScopeCid, requestSha256, expiresAt, ...selection} = resultAuthority ?? {};
      const ackAuthority = ack.authority;
      const store = publication?.storeIdentity as ResultStoreIdentity | undefined;
      requireValue(resultAuthority && isDeepStrictEqual(selection, currentAuthority) && cid(requestScopeCid) &&
        digest(requestSha256) && originalRetentionTime(expiresAt) && digest(ack.attemptIdSha256) && ackAuthority &&
        cid(ackAuthority.authorizationContextCid) && ackAuthority.dataCeilingCid === originalResultCeilingCid(resultAuthority) &&
        publication && Object.keys(publication).length === 6 && cid(publication.publicationRequestCid) &&
        cid(publication.publicationAttemptCid) && cid(publication.publicIndexEntryCid) &&
        cid(publication.publicationTargetCid) && publication.publicationPolicyCid === currentAuthority.accountConfigurationCid &&
        publication.publicIndexEntryCid === ackAuthority.publicIndexEntryCid &&
        store && Object.keys(store).length === 2 && resultFileIdentityPart(store.device) && resultFileIdentityPart(store.inode),
      'Fresh Run committed publication or delivered Result authority differs');
      const ids = [requestScopeCid, publication.publicationRequestCid, publication.publicationAttemptCid, publication.publicIndexEntryCid];
      requireValue(new Set(ids).size === ids.length && ids.every(id => !publications.has(id)),
        'Fresh Run retained a repeated original request, publication or index');
      for (const id of ids) publications.add(id);
      const selectedStore = {identity: store, target: publication.publicationTargetCid};
      publicationStore ??= selectedStore;
      requireValue(isDeepStrictEqual(publicationStore, selectedStore), 'Fresh Run publication Store changed');
    }
    let publicSink;
    if (publicSinkObserved) {
      const deliveryStart = work.phases.issuance.commits + work.phases.publication.commits;
      const writes = work.durableWritesByGroup.slice(deliveryStart);
      requireValue(writes.length === 2 && isDeepStrictEqual(original.productPrecommit, [
        {phase: 'first', priorCommits: deliveryStart, preparedWrites: writes[0], origin: 'saved'},
        {phase: 'terminal', priorCommits: deliveryStart + 1, preparedWrites: writes[1], origin: 'saved'},
      ]), 'Fresh Run Result precommit does not match its original write groups');
      const deliveryFiles = original.fileEvents?.filter(event => event.site === 'read_original' || event.site === 'close_original');
      const [read, close] = deliveryFiles ?? [];
      requireValue(deliveryFiles?.length === 2 && read?.owner === 'payload' && read.site === 'read_original' &&
        read.action === 'pread' && read.afterCommits === deliveryStart && read.offset === 0 &&
        read.readBytes === Buffer.byteLength(JSON.stringify(rows)) && close?.owner === 'payload' &&
        close.site === 'close_original' && close.action === 'close' && close.afterCommits === deliveryStart + 2,
      'Fresh Run Result delivery did not read and close its original sealed carrier');
      publicSink = assessObservedResultSink(original.publicSink, ack, rows, Buffer.byteLength(delivered), deliverySha256,
        deliveryStart);
    }
    const census = original.originalReadStatementCensus;
    requireValue(!releasePopulation || original.originalOwnerReadGroups === undefined,
      'Ambiguous packed release SQLite fresh read census');
    const groups = releasePopulation ? unpackFreshReadGroups(original.packedOriginalOwnerReadGroups)
      : original.originalOwnerReadGroups;
    const read = assessOwnedReadPositions(census, replay, groups, false);
    const selected = original.reducedReplay;
    const stableReadSnapshots = controlVersion >= 8
      ? assessFreshStableReadSnapshots(original, work.durableWritesByGroup, controlVersion) : undefined;
    let reducedReplay;
    if (reduced) {
      requireValue(selected && selected.iteration === index && typeof original.replayTapeSha256 === 'string' &&
        integer(selected.ownedReadTransactions) && selected.ownedReadTransactions > 0 &&
        selected.ownedReadTransactions + (stableReadSnapshots?.removedTransactions ?? 0) === replay.ownedReadTransactions &&
        selected.reopenedSha256 === replay.reopenedSha256 &&
        isDeepStrictEqual(selected.durableWritesByGroup, replay.durableWritesByGroup) && validStatementCensus(census),
      'Fresh Run replay without repeated reads changed original writes, snapshot or transaction boundaries');
      reducedReplay = assessReducedReadReplay(selected, replay, census, original.replayTapeSha256, 'fresh Run',
        stableReadSnapshots?.inventory?.coalescedStatements);
    } else {
      requireValue(selected === undefined, 'Fresh Run reduced replay requires its matching timed child');
    }
    runs.add(original.run.runDefinitionCid);
    submissions.add(submission);
    attempts.add(ack.attemptCid);
    receipts.add(ack.receiptCid);
    priorAfter = replay.afterSha256;
    return {iteration: index, originalRunsBefore: index + 1, ...read, commits: work.durableWritesByGroup.length,
      ...(currentFileMembersSha256 === undefined ? {} : {currentFileMembersSha256}),
      ...(publicSink === undefined ? {} : {publicSink}),
      ...(reducedReplay === undefined ? {} : {reducedReplay}),
      ...(stableReadSnapshots === undefined ? {} : {stableReadSnapshots})};
  });
  const matchedFreshControl = assessMeasuredFreshOwnerReplay(stage, platform, value, positionFacts);
  return {observationSha256: createHash('sha256').update(text).digest('hex'), positionFacts,
    ...(releasePopulation ? {releaseConnectionConditions: value.connectionConditions} : {}),
    ...(matchedFreshControl === undefined ? {} : {matchedFreshControl}), acceptanceEligible: false as const};
}

function assessOwnedStatusEnvelope(stage: Stage, platform: string, observation: OwnedStatusObservation,
    observationSha256: string): OwnedStatusComparison {
  const {original, sourceSha, cohortSha256, interpreter, seedFixtureSha256, missing} = observation;
  requireValue(sourceSha === stage.sourceSha && observation.platform === platform &&
    cohortSha256 === stage.python.manifestSha256 && typeof interpreter === 'string' &&
    interpreter === stage.python.interpreter && seedFixtureSha256 === evidenceHash(pythonOperationCase('warm-select')),
  'Foreign owned SQLite status observation');
  const environmentSha256 = bindPythonSqliteEnvironment(stage, platform, observation.environment);
  requireValue(observation.acceptanceEligible === false && Array.isArray(missing) && missing.length === 3 &&
    missing.every(nonempty), 'Owned SQLite status must retain missing comparison work');
  requireValue(original?.firstClose === true && original.status === 'succeeded' && pythonRunReference(original.ref) &&
    integer(original.statusRevision) && integer(original.transactionControlAttempts) && nonempty(original.sqliteVersion) &&
    original.settings?.journal_mode === 'delete' && original.settings.synchronous === 3,
  'Incomplete owned SQLite status observation or original close');
  const {before, after, statusRevision, transactionControlAttempts} = original;
  requireValue(before?.inTransaction === false && after?.inTransaction === false &&
    integer(before.totalChanges) && before.totalChanges === after.totalChanges &&
    digest(before.databaseSha256) && before.databaseSha256 === after.databaseSha256 &&
    integer(before.transactionControlEpoch) && integer(after.transactionControlEpoch) &&
    after.transactionControlEpoch - before.transactionControlEpoch === transactionControlAttempts,
  'Owned status changed durable state or transaction-control evidence');
  return {observationSha256, environmentSha256, acceptanceEligible: false, statusRevision, transactionControlAttempts, missing};
}

function assessPythonSqliteControl(stage: Stage, platform: string, controls: NonNullable<Controls['retained']>[string],
  operation: string, isFreshRun: boolean) {
  const freshOperation = isFreshRun ? operation : undefined;
  const retainedOperation = isFreshRun ? undefined : operation;
  const observationText = controls.observationText;
  requireValue(typeof observationText === 'string', 'Expected original Python SQLite observation bytes');
  const observation = JSON.parse(observationText) as OwnedStatusObservation;
  const observedDigest = createHash('sha256').update(observationText).digest('hex');
  if (observation.kind === 'ordinary-python-sqlite-owned-status-envelope') {
    requireValue(operation === 'warm-status' && !isFreshRun && controls.status === undefined &&
      controls.result === undefined && controls.freshRun === undefined, 'Unmatched owned SQLite diagnostic operation');
    return {'warm-statusObservation': assessOwnedStatusEnvelope(stage, platform, observation, observedDigest)};
  }
  requireValue(observation.kind === 'ordinary-python-sqlite-observation' &&
    observation.sourceSha === stage.sourceSha && observation.platform === platform &&
    observation.cohortSha256 === stage.python.manifestSha256 && observation.firstClose === true &&
    digest(observation.referenceSha256) && digest(observation.databaseSha256) && digest(observation.payloadSha256),
  'Foreign public SQLite observation or missing original close');
  const {environment} = observation;
  requireValue(observation.sqliteBinding === 'sqlite3.Connection' && nonempty(observation.sqliteVersion) &&
    canonicalSqliteSettings(observation.settings) &&
    environment && digest(environment.pythonExecutableSha256), 'Unmatched actual Python SQLite binding');
  const fixtureSha256 = observation.fixtureBindings?.[operation];
  requireValue(observation.freshOperation === freshOperation && observation.retainedOperation === retainedOperation &&
    Object.keys(observation.fixtureBindings ?? {}).length === 1 &&
    fixtureSha256 === evidenceHash(pythonOperationCase(operation)),
  'Foreign Python SQLite workload identity');
  requireValue((isFreshRun || (observation.freshRun === undefined && controls.freshRun === undefined)) &&
    (operation === 'warm-status' || (observation.status === undefined && controls.status === undefined)) &&
    (operation === 'warm-result' || (observation.result === undefined && controls.result === undefined)),
  'Unexpected combined Python SQLite controls');
  const conditions = observation.connectionConditions as {statementCacheEntries?: unknown} | undefined;
  const cacheEntries = conditions?.statementCacheEntries;
  requireValue(integer(cacheEntries) && cacheEntries <= 0x7fff_ffff &&
    isDeepStrictEqual(conditions, {transactionControl: 'explicit-sql', isolationLevel: null,
      statementCacheEntries: cacheEntries, checkSameThread: false, timeoutSeconds: 1}),
  'Unmatched original Python SQLite connection conditions');
  const environmentSha256 = bindPythonSqliteEnvironment(stage, platform, observation.environment);
  const comparisons: Comparisons = {};
  const fresh = observation.freshRun;
  const freshWork = fresh === undefined ? undefined : fresh.ownerWriteGroups === undefined
    ? assessPythonFreshDurableWork(fresh) : assessPythonFreshOwnerPosition(fresh.ownerWriteGroups);
  if (fresh?.ownerWriteGroups !== undefined && freshWork !== undefined) {
    requireValue(controls.freshRun === undefined, 'Physical SQLite owner work requires matching position replay evidence');
    for (const phase of ['issuance', 'publication', 'delivery'] as const) {
      requireValue(isDeepStrictEqual(fresh[phase], freshWork.phases[phase].groups),
        'Declared SQLite phases differ from the original physical owner order');
    }
  }
  const trace = freshWork && originalSqliteTrace(fresh?.sqliteTrace,
    freshWork.durableWritesByGroup.reduce((total, count) => total + count, 0), freshWork.durableWritesByGroup.length);
  if (fresh !== undefined && freshWork !== undefined) {
    const {status, warmStart} = fresh;
    requireValue(status === 'succeeded', 'Fresh public Run did not publish and deliver');
    requireValue(pythonRunReference(warmStart?.seedRun) && pythonRunReference(warmStart?.newRun) &&
      warmStart.seedRun.namespaceId === warmStart.newRun.namespaceId &&
      warmStart.seedRun.authorityScopeCid === warmStart.newRun.authorityScopeCid &&
      warmStart.seedRun.runDefinitionCid !== warmStart.newRun.runDefinitionCid,
    'Fresh public Run requires a distinct completed seed in the same scope');
    const {phases} = freshWork;
    comparisons[operation + 'Observation'] = {observationSha256: observedDigest, phases, warmStart, acceptanceEligible: false};
  }
  const freshControl = controls.freshRun as Receipt | undefined;
  if (freshControl !== undefined) {
    requireValue(fresh && freshWork && freshControl.operation === freshOperation && freshControl.kind === 'ordinary-python-sqlite-fresh-run-control' &&
      freshControl.sourceSha === observation.sourceSha && freshControl.platform === observation.platform &&
      freshControl.cohortSha256 === observation.cohortSha256 && freshControl.observationSha256 === observedDigest &&
      evidenceHash(freshControl.environment) === evidenceHash(observation.environment) &&
      freshControl.originalDatabaseSha256 === observation.databaseSha256 &&
      freshControl.originalPayloadSha256 === observation.payloadSha256 &&
      freshControl.originalReferenceSha256 === observation.referenceSha256 &&
      (['initialDatabaseSha256', 'deliveredDatabaseSha256', 'replaySha256'] as const).every(field =>
        digest(fresh[field]) && freshControl[field] === fresh[field]),
    'Foreign fresh Run SQLite control');
    requireValue(freshControl.sqliteBinding === observation.sqliteBinding &&
      freshControl.sqliteVersion === observation.sqliteVersion &&
      isDeepStrictEqual(freshControl.connectionConditions, conditions) &&
      evidenceHash(freshControl.settings) === evidenceHash(observation.settings), 'Fresh Run SQLite conditions differ');
    const {durableWritesByGroup} = freshWork;
    const {expected: rows, sqlite: queryControl} = pythonQueryCase(operation);
    const deliveredSha256 = createHash('sha256').update(rows.map(row => JSON.stringify(row) + '\n').join('')).digest('hex');
    const seedDigest = freshControl.warmStart?.retainedSeedSha256;
    requireValue(digest(seedDigest) && isDeepStrictEqual(freshControl.warmStart, {
      ...fresh.warmStart, originalRunsBefore: 1, originalRunsAfter: 2, retainedSeedSha256: seedDigest,
    }), 'Fresh Run SQLite control did not retain the original completed seed');
    requireValue(fresh.deliveredSha256 === deliveredSha256 && observation.payloadSha256 === evidenceHash(rows) &&
      isDeepStrictEqual(freshControl.queryControl, queryControl) &&
      Array.isArray(fresh.payloadOperations) && fresh.payloadOperations.length > 0 &&
      evidenceHash(freshControl.operations) === evidenceHash(fresh.payloadOperations) &&
      evidenceHash(freshControl.durableWritesByGroup) === evidenceHash(durableWritesByGroup) &&
      freshControl.closed === true && freshControl.profiled === false && freshControl.acceptanceEligible === false &&
      Array.isArray(freshControl.samples) && freshControl.samples.length === 100 &&
      freshControl.samples.every((sample, index) => sample.iteration === index && integer(sample.wallNs) &&
        sample.wallNs > 0 && integer(sample.cpuUserUs) && integer(sample.cpuSystemUs) &&
        sample.materializedSha256 === observation.payloadSha256 &&
        sample.reopenedSha256 === observation.payloadSha256 &&
        sample.retainedSeedSha256 === seedDigest &&
        sample.deliveredSha256 === deliveredSha256), 'Incomplete fresh Run durable work, reopen or delivery');
    comparisons[operation] = {summary: latencySummary(freshControl.samples, 100), durableWritesByGroup, queryControl,
      warmStart: freshControl.warmStart,
      operations: freshControl.operations, observationSha256: observedDigest, connectionConditions: conditions,
      fixtureSha256, environmentSha256,
      ...(trace === undefined ? {} : {sqliteTrace: trace}),
      acceptanceEligible: false, missing: ['same-candidate public Account, policy and typed original construction work',
        'matched retained Host and later Run-history conditions',
        'same-candidate original Result read, public sink and acknowledgement correspondence',
        ...(trace === undefined ? ['original installed SQLite owner trace'] : [])]};
  }
  const retained = [['warm-status', controls.status], ['warm-result', controls.result]] as const;
  for (const [operation, value] of retained) {
    const receipt = value as Receipt | undefined;
    if (!receipt) continue;
    const result = operation === 'warm-result';
    const kind = result ? 'ordinary-python-sqlite-delivery-control' : 'ordinary-python-sqlite-status-control';
    requireValue(receipt.kind === kind && receipt.sourceSha === observation.sourceSha &&
      receipt.platform === observation.platform && receipt.cohortSha256 === observation.cohortSha256 &&
      receipt.observationSha256 === observedDigest && receipt.originalDatabaseSha256 === observation.databaseSha256 &&
      (result ? receipt.originalReferenceSha256 : receipt.originalSha256) === observation.referenceSha256 &&
      receipt.interpreterSha256 === environment.pythonExecutableSha256 &&
      evidenceHash(receipt.environment) === evidenceHash(observation.environment),
    'Foreign SQLite control source, interpreter or original');
    requireValue(receipt.sqliteBinding === observation.sqliteBinding &&
      receipt.sqliteVersion === observation.sqliteVersion &&
      isDeepStrictEqual(receipt.connectionConditions, conditions) &&
      evidenceHash(receipt.settings) === evidenceHash(observation.settings) &&
      receipt.preparation === 'one-shot' && receipt.closed === true && receipt.profiled === false,
    'SQLite control conditions differ from observed public settings');
    const status = observation.status;
    const current = result ? observation.result?.current : status?.current;
    validatePythonCurrentFences(current);
    const currentLookups = Object.keys(current.fences).length + 2;
    const expectedCounts = result ? {commits: pythonSqliteDeliveryWriteCounts.length, durableWritesByGroup: pythonSqliteDeliveryWriteCounts, currentLookups}
      : {freshSnapshots: 1, indexedReads: 3, taskLookups: 4, cancellationLookups: 4,
        currentLookups, durableWrites: 0};
    requireValue(evidenceHash(receipt.counts) === evidenceHash(expectedCounts), 'SQLite control durable work differs');
    if (result) {
      const delivery = observation.result;
      const rows = pythonQueryCase(operation).expected;
      const stored = JSON.stringify(rows);
      const bytes = Buffer.byteLength(stored);
      const wire = rows.map(row => JSON.stringify(row) + '\n').join('');
      const deliveredBytes = Buffer.byteLength(wire);
      const deliveredSha256 = createHash('sha256').update(wire).digest('hex');
      const sink = [{event: 'offer', afterCommits: 2, bytes: deliveredBytes, sha256: deliveredSha256},
        {event: 'accept', afterCommits: 2, bytes: deliveredBytes}, {event: 'terminal-readback', afterCommits: 3}];
      const read = {owner: 'payload', action: 'pread', readBytes: bytes, requestedBytes: bytes, offset: 0};
      const close = {owner: 'payload', action: 'close', afterCommits: 3};
      requireValue(delivery?.resultName === pythonCases.resultName &&
        isDeepStrictEqual(delivery.commitWriteGroups, pythonSqliteDeliveryWriteCounts) &&
        delivery.durableWrites === pythonSqliteDeliveryWriteCounts.reduce((sum, count) => sum + count, 0) &&
        typeof delivery.lookupKey === 'string' && /^namespace:16:delivery_attempt:[a-f0-9]{64}$/u.test(delivery.lookupKey) &&
        typeof delivery.clockKey === 'string' && /^namespace:26:client_local_read_evidence:sha256:[a-f0-9]{64}$/u.test(delivery.clockKey) &&
        delivery.deliveredBytes === deliveredBytes && delivery.deliveredSha256 === deliveredSha256 &&
        isDeepStrictEqual(delivery.sink, sink) &&
        isDeepStrictEqual(delivery.payloadOperations, [{...read, stream: 'reader-1', afterCommits: 0},
          {...read, stream: 'reader-2', afterCommits: 2},
          {...close, stream: 'reader-2'}, {...close, stream: 'reader-1'}]) &&
        isDeepStrictEqual(receipt.observedDelivery, delivery) &&
        isDeepStrictEqual(receipt.replayedPayloadOperations, delivery.payloadOperations),
      'SQLite control differs from the observed Saved delivery');
      const initialFenceReads = current.phaseFenceReads?.[0];
      requireValue(Array.isArray(current.phaseFenceReads) && current.phaseFenceReads.length === 4 &&
        integer(initialFenceReads) && current.phaseFenceReads.every(integer) && initialFenceReads >=
          Object.values(current.lookups).reduce((count, read) => count + read.observedLookups, 0) &&
        Object.values(current.lookups).every(read => read.snapshotLookups === read.observedLookups),
      'Missing original pre-delivery Host snapshot');
      requireValue(receipt.originalPayloadSha256 === observation.payloadSha256 &&
        observation.payloadSha256 === createHash('sha256').update(stored).digest('hex') &&
        receipt.deliveredBytes === delivery.deliveredBytes &&
        receipt.deliveredSha256 === delivery.deliveredSha256, 'SQLite control Result bytes differ');
    } else {
      const roles = ['target-locator', 'target-submission', 'target-original-run'];
      const taskSlots = ['task-0', 'task-1', 'task-2', 'task-3'];
      const cancellationRoles = ['issued-point', 'custody-first', 'custody-end', 'operations-empty', 'originals-empty'];
      requireValue(status?.status === 'succeeded' && status.durableWrites === 0 && status.freshSnapshots === 1 &&
        status.targetReads && Object.keys(status.targetReads).length === roles.length &&
        roles.every(role => {
          const read = status.targetReads?.[role];
          const bytes = receipt.roles?.[role];
          return boundedPythonLookup(read) && integer(bytes) && bytes > 0 && bytes <= read.bodyLimit;
        }) && isDeepStrictEqual(receipt.targetReads, status.targetReads), 'SQLite control differs from the observed status lookups');
      requireValue(status.taskReads && Object.keys(status.taskReads).length === taskSlots.length &&
        taskSlots.every(slot => boundedPythonLookup(status.taskReads?.[slot])) && isDeepStrictEqual(receipt.taskReads, status.taskReads),
      'SQLite control differs from the observed original task slot lookups');
      requireValue(status.cancellationReads && Object.keys(status.cancellationReads).length === cancellationRoles.length &&
        cancellationRoles.every(role => boundedPythonLookup(status.cancellationReads?.[role])) &&
        isDeepStrictEqual(receipt.cancellationReads, status.cancellationReads),
      'SQLite control differs from the observed empty cancellation lookups');
      requireValue(isDeepStrictEqual(receipt.current, current), 'SQLite control differs from the observed physical Host lookups');
    }
    const expectedStatusSha256 = result ? undefined : evidenceHash(pythonOperationCase(operation).expected);
    requireValue(Array.isArray(receipt.samples) && receipt.samples.length === 100 &&
      receipt.samples.every((sample, index) => sample.iteration === index && integer(sample.wallNs) &&
        sample.wallNs > 0 && integer(sample.cpuUserUs) && integer(sample.cpuSystemUs)), 'Incomplete SQLite control sample evidence');
    if (!result) {
      requireValue(receipt.samples.every(sample => sample.materializedSha256 === expectedStatusSha256),
        'SQLite status samples did not materialize the expected saved outcome');
      requireValue(integer(status?.statusRevision) && receipt.statusRevision === status.statusRevision &&
        receipt.samples.every(sample => sample.statusRevision === status.statusRevision),
      'SQLite status revision differs from the original public observation');
    }
    if (result) {
      const {initialDatabaseSha256, population} = observation.result!;
      requireValue(digest(initialDatabaseSha256) && initialDatabaseSha256 !== observation.databaseSha256 &&
        receipt.initialDatabaseSha256 === initialDatabaseSha256 &&
        isDeepStrictEqual(population, {before: deliveryPopulation(1), after: deliveryPopulation(2)}) &&
        isDeepStrictEqual(receipt.replayPopulation, {before: population.before, after: deliveryPopulation(receipt.samples.length + 1)}),
      'Warm Result SQLite control starts or ends with a different original delivery population');
      const verified = receipt.originalDurablePopulation;
      const before = verified?.before, after = verified?.after, seed = before?.attempts?.[0];
      const completed = verified?.completedAttemptCid;
      requireValue(assessPythonRetainedDelivery(before, 1).status === 'passed' &&
        assessPythonRetainedDelivery(after, 2).status === 'passed' && seed &&
        isDeepStrictEqual(before?.carrier, after?.carrier) &&
        after?.carrier?.physicalSha256 === receipt.originalPayloadSha256 &&
        typeof completed === 'string' && completed === observation.result?.deliveryAttemptCid &&
        completed !== seed.attemptCid && after?.attempts?.some(entry => entry.attemptCid === completed) &&
        after.attempts.some(entry => isDeepStrictEqual(entry, seed)),
      'SQLite control lacks the verified original seed, Saved attempt or sealed carrier');
      requireValue(receipt.samples.every(sample => sample.deliveredSha256 === observation.result?.deliveredSha256),
        'SQLite Result samples did not materialize and commit the expected original output');
    }
    const summary = latencySummary(receipt.samples, 100);
    // These groups cover the physical work in the control. Current Account,
    // policy and control verification are independently required work.
    const missing = [result ? 'same-candidate Account, policy, original proof and public sink correspondence'
      : 'same-candidate current Account, policy and control correspondence',
    'same-candidate physical current file checks outside SQLite'];
    const sqliteTrace = result ? originalSqliteTrace(observation.result?.sqliteTrace,
      pythonSqliteDeliveryWriteCounts.reduce((sum, count) => sum + count, 0), pythonSqliteDeliveryWriteCounts.length)
      : originalSqliteTrace(status?.sqliteTrace, 0, 0);
    if (sqliteTrace === undefined) missing.push('original installed SQLite owner trace');
    else if (!result) requireValue(sqliteTrace.transactionBoundaries === 2 * status!.freshSnapshots &&
      sqliteTrace.outerTransactionBoundaries === sqliteTrace.transactionBoundaries,
    'Installed SQLite owner trace differs from the public status snapshot');
    const replayedBoundaries = result ? receipt.replayedTransactionBoundaries : undefined;
    if (result) {
      if (replayedBoundaries === undefined) missing.push('original SQLite Saved replay transaction envelope');
      else {
        requireValue(Array.isArray(replayedBoundaries) && isDeepStrictEqual(replayedBoundaries, ['BEGIN', 'ROLLBACK',
          ...pythonSqliteDeliveryWriteCounts.flatMap(() => ['BEGIN IMMEDIATE', 'COMMIT'])]),
        'SQLite Saved replay transaction envelope differs from its observed read and writes');
        if (sqliteTrace && (sqliteTrace.transactionBoundaries !== replayedBoundaries.length ||
            sqliteTrace.outerTransactionBoundaries !== replayedBoundaries.length)) {
          missing.push('SQLite replay transaction envelope matching the original public Saved delivery');
        }
      }
    }
    const ordinaryStatus = result ? undefined : originalPythonStatusObservation(observation, status!);
    if (!result) {
      if (ordinaryStatus === undefined) missing.push('unprofiled original public status transaction evidence');
      else {
        const replayBoundaries = 2 * status!.freshSnapshots;
        if (ordinaryStatus.transactionBoundaries !== replayBoundaries ||
            ordinaryStatus.outerTransactionBoundaries !== replayBoundaries) {
          missing.push('SQLite replay snapshot envelope matching the unprofiled public status');
        }
        if (ordinaryStatus.after.databaseSha256 !== observation.databaseSha256) {
          missing.push('SQLite replay database bytes matching the unprofiled public status');
        }
      }
    }
    comparisons[operation] = {summary, measuredCounts: receipt.counts, connectionConditions: conditions,
      ...(result ? {observedDelivery: receipt.observedDelivery, replayedPayloadOperations: receipt.replayedPayloadOperations,
        replayPopulation: receipt.replayPopulation, originalDurablePopulation: receipt.originalDurablePopulation}
        : {statusRevision: receipt.statusRevision, observedTargetReads: receipt.targetReads, observedTaskReads: receipt.taskReads,
          observedCancellationReads: receipt.cancellationReads, observedCurrent: receipt.current}),
      observationSha256: observedDigest,
      ...(sqliteTrace === undefined ? {} : {sqliteTrace}),
      ...(replayedBoundaries === undefined ? {} : {replayedTransactionBoundaries: replayedBoundaries}),
      ...(ordinaryStatus === undefined ? {} : {ordinaryStatus}),
      fixtureSha256, environmentSha256, missing,
      acceptanceEligible: false};
  }
  return comparisons;
}

export {deliveryPopulation} from './operation-performance-python-sqlite-work.mjs';
