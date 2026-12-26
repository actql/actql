import {execFileSync} from 'node:child_process';
import {readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

type CatalogEntry = {
  readonly kind: 'table' | 'index' | 'trigger';
  readonly name: string;
  readonly table: string;
  readonly ddl: string;
};

type RecordRole<Store extends 'journal' | 'publication'> = {
  readonly store: Store;
  readonly namespace: string;
};

type LocalFormat = {
  readonly applicationId: number;
  readonly maximumRevision: string;
  readonly ordinaryReservationLimit: number;
  readonly storeLocation: Readonly<{stateDirectory: string; journalDatabaseFile: string}>;
  readonly combinedStore: Readonly<{
    applicationId: number;
    resultRecordNamespace: string;
    effectRunExplanationRetirement: CatalogEntry;
    pendingContentIndex: CatalogEntry;
    pendingEffectHoldingIndex: CatalogEntry;
    relationSampleAdoptionOrdinalIndex: CatalogEntry;
    observation: Readonly<{version: string; catalog: readonly CatalogEntry[]}>;
    physicalObjectRecovery: Readonly<{pragma: 'user_version'; sealed: 0; unsealed: 1;
      owner: 'node-keyed-raw'; nativeOpen: 'preserve'}>;
    physicalObjectTables: Readonly<Record<'physical_objects' | 'physical_object_preparations' | 'physical_object_usage', string>>;
  }>;
  readonly privateEffectResultRecoveryIndex: CatalogEntry;
  readonly publicationStore: Readonly<{
    applicationId: number;
    resultsDirectory: string;
    databaseFile: string;
    catalogTables: readonly string[];
    readEvidenceScope: Readonly<{expression: string; index: CatalogEntry}>;
  }>;
  readonly connectionProfile: Readonly<{journalMode: 'wal'; lockingMode: 'normal'; synchronous: 2}>;
  readonly stateOwnership: Readonly<{
    platform: 'native';
    directory: 'stateDirectory';
    acquire: 'flock-exclusive-nonblocking-before-either-sqlite-open';
    release: 'after-all-opened-sqlite-connections-close';
  }>;
  readonly records: Readonly<{
    effectRunExplanation: RecordRole<'journal'>;
    capturedContent: RecordRole<'journal'>;
    modelResourceCut: RecordRole<'journal'> & {readonly maxWireBytes: number};
    sourceCaptureReservations: RecordRole<'journal'> & {readonly keyBytes: 36; readonly bodyBytes: 41};
    adoption: RecordRole<'journal'> & {readonly key: string; readonly bodyVersion: string};
    contentEvidenceStartup: RecordRole<'journal'> & {readonly key: string; readonly bodyBytes: 32};
    settings: RecordRole<'journal'> & {
      readonly manifestKey: string;
      readonly manifestBodyVersion: string;
      readonly fileKeyPrefix: string;
      readonly initialRevision: 0;
    };
    runIdLocator: RecordRole<'journal'> & {readonly ambiguous: string};
    runReferenceLocator: RecordRole<'journal'> & {readonly ambiguous: string};
    publicationIndex: RecordRole<'publication'> & {
      readonly keyVersion: string;
      readonly pointerBytes: number;
      readonly pointedContractVersion: string;
    };
    publicationContract: RecordRole<'publication'>;
  }>;
  readonly keyColumns: Record<string, readonly string[]>;
  readonly selector: {
    readonly runDefinition: {readonly namespace: string; readonly expression: string};
    readonly readEvidenceRequest: {readonly namespace: string; readonly expression: string};
    readonly retainedNames: {readonly namespace: string; readonly recordKey: string};
    readonly submittedNames: {readonly namespace: string; readonly sqlMaximum: number};
  };
  readonly catalog: readonly CatalogEntry[];
};

const mode = process.argv[2];
if (process.argv.length !== 3 || (mode !== '--write' && mode !== '--check')) {
  throw new Error('Usage: generate-local-sqlite-format.mjs --write|--check');
}
const root = new URL('../', import.meta.url);
function generated(path: string, output: string) {
  const target = new URL(path, root);
  let actual: string | undefined;
  try { actual = readFileSync(target, 'utf8'); }
  catch (error) { if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error; }
  if (actual === output) return;
  if (mode === '--check') throw new Error('Local SQLite format drift: ' + path);
  writeFileSync(target, output);
}
const moon = process.env.ACTQL_MOON ?? (process.env.MOON_HOME ? join(process.env.MOON_HOME, 'bin/moon') : 'moon');
const roster: {
  readonly namespaces: readonly {readonly name: string; readonly formatBinding?: string}[];
  readonly nativeBootstrap: readonly string[];
  readonly reservation: Readonly<Record<'readReservation' | 'readCapacityUsage' | 'readStoreUsage' | 'insertStoreUsage' | 'insertReservation' | 'replaceReservation' | 'deleteReservation' | 'insertCapacityUsage' | 'replaceCapacityUsage' | 'deleteCapacityUsage' | 'replaceStoreUsage', string>>;
  readonly checkpointLinkedPage: Readonly<{extent: string; bodies: string}>;
  readonly recordPoint: Readonly<Record<'observeRecord' | 'observeSingletonRecord' |
    'copyExactRecord' | 'copyExactSingletonRecord' | 'observeNextRecord' | 'copyExactNextRecord' | 'matchExactRecord', string>>;
} = JSON.parse(execFileSync(moon, ['run', '--target', 'js', '--frozen', 'src/cmd/local_sqlite_format'], {
  cwd: fileURLToPath(root), encoding: 'utf8',
}));
const formatNamespaces = new Map<string, string>();
for (const {name, formatBinding} of roster.namespaces) {
  if (formatBinding === undefined) continue;
  if (formatNamespaces.has(formatBinding)) throw new Error('Duplicate SQLite namespace binding ' + formatBinding);
  formatNamespaces.set(formatBinding, name);
}
function formatNamespace(binding: string) {
  const name = formatNamespaces.get(binding);
  if (name === undefined) throw new Error('Unknown SQLite namespace binding ' + binding);
  return name;
}
const source = new URL('scripts/local-sqlite-format.json', root);
const format: LocalFormat = JSON.parse(readFileSync(source, 'utf8'));
const withNamespace = <T extends {readonly namespace: string}>(record: T, binding: string): T =>
  ({...record, namespace: formatNamespace(binding)});
const definition: LocalFormat = {
  ...format,
  combinedStore: {...format.combinedStore, resultRecordNamespace: formatNamespace('CommittedResult')},
  records: {
    ...format.records,
    effectRunExplanation: withNamespace(format.records.effectRunExplanation, 'EffectRunExplanation'),
    capturedContent: withNamespace(format.records.capturedContent, 'CapturedContent'),
    modelResourceCut: withNamespace(format.records.modelResourceCut, 'ModelResourceCut'),
    sourceCaptureReservations: withNamespace(format.records.sourceCaptureReservations, 'SourceCaptureReservations'),
    adoption: withNamespace(format.records.adoption, 'LocalAdoption'),
    contentEvidenceStartup: withNamespace(format.records.contentEvidenceStartup, 'ContentEvidenceStartup'),
    settings: withNamespace(format.records.settings, 'LocalSettings'),
    runIdLocator: withNamespace(format.records.runIdLocator, 'RunIdIndex'),
    runReferenceLocator: withNamespace(format.records.runReferenceLocator, 'RunReferenceIndex'),
    publicationIndex: withNamespace(format.records.publicationIndex, 'PublicationIndex'),
    publicationContract: withNamespace(format.records.publicationContract, 'PublicationContract'),
  },
  selector: {
    ...format.selector,
    runDefinition: withNamespace(format.selector.runDefinition, 'Runs'),
    readEvidenceRequest: withNamespace(format.selector.readEvidenceRequest, 'LocalReadEvidence'),
    retainedNames: withNamespace(format.selector.retainedNames, 'SubmissionNameCustody'),
    submittedNames: withNamespace(format.selector.submittedNames, 'SubmissionNames'),
  },
};
const replacements = new Map<string, string>([['maximumRevision', definition.maximumRevision]]);
for (const [name, selector] of Object.entries(definition.selector)) {
  for (const [field, value] of Object.entries(selector)) {
    replacements.set(name + '.' + field, String(value));
  }
}

function expandFormatReferences(sql: string) {
  return sql.replace(/\{\{([a-zA-Z.]+)\}\}/gu, (_, reference: string) => {
    const value = replacements.get(reference);
    if (value === undefined) throw new Error('Unknown Local format reference ' + reference);
    return value;
  });
}
const {readEvidenceScope} = definition.publicationStore;
const publicationEvidenceScope = expandFormatReferences(readEvidenceScope.expression);
replacements.set('readEvidenceScope.expression', publicationEvidenceScope);
const catalog = definition.catalog.map(entry => ({...entry, ddl: expandFormatReferences(entry.ddl)}));
const catalogNames = new Set(catalog.map(entry => entry.name));
if (catalogNames.size !== catalog.length || catalog.some(entry => !catalogNames.has(entry.table))) {
  throw new Error('Invalid Local SQLite catalog membership');
}
function readCatalog(entries: readonly CatalogEntry[]) {
  const width = Math.max(...entries.flatMap(({name, table, ddl}) =>
    [Buffer.byteLength(name), Buffer.byteLength(table), Buffer.byteLength(ddl)]));
  const boundedText = (column: string) => `CASE WHEN length(CAST(${column} AS BLOB)) <= ${width} THEN ${column} END`;
  return `SELECT type, ${boundedText('name')}, ${boundedText('tbl_name')}, ${boundedText('sql')} ` +
    `FROM main.sqlite_schema WHERE name NOT GLOB 'sqlite_*' ORDER BY name COLLATE BINARY LIMIT ${entries.length + 1}`;
}
const keyPredicate = (columns: readonly string[]) =>
  columns.map((column, index) => `${column} = ?${index + 1}`).join(' AND ');
const recordKey = keyPredicate(definition.keyColumns.records);
const sameRecord = recordKey + ' AND revision = ?3 AND length(body) = length(?4) AND body = ?4';
const replaceExactRecord = 'UPDATE main.actql_records SET revision = ?5, body = ?6 WHERE ' +
  sameRecord + ' AND revision < ?5';
const claimKey = keyPredicate(definition.keyColumns.claims);
const insertRecord = 'INSERT INTO main.actql_records(namespace, record_key, revision, body) VALUES (?1, ?2, 0, ?3)';
const {runDefinition, readEvidenceRequest} = definition.selector;
const storage = {
  applicationId: definition.applicationId,
  ordinaryReservationLimit: definition.ordinaryReservationLimit,
  storeLocation: definition.storeLocation,
  connectionProfile: definition.connectionProfile,
  keyColumns: definition.keyColumns,
  catalog,
  readCatalog: readCatalog(catalog),
  readHeader: 'SELECT revision, length(body) FROM main.actql_records WHERE ' + recordKey,
  readBoundedBody: 'SELECT revision, length(body), CASE WHEN length(body) <= ?3 THEN body END ' +
    'FROM main.actql_records WHERE ' + recordKey,
  observeRecord: roster.recordPoint.observeRecord,
  observeSingletonRecord: roster.recordPoint.observeSingletonRecord,
  observeNextRecord: roster.recordPoint.observeNextRecord,
  copyExactRecord: roster.recordPoint.copyExactRecord,
  copyExactSingletonRecord: roster.recordPoint.copyExactSingletonRecord,
  copyExactNextRecord: roster.recordPoint.copyExactNextRecord,
  matchExactRecord: roster.recordPoint.matchExactRecord,
  removeExactRecord: 'DELETE FROM main.actql_records WHERE ' + sameRecord,
  insertRecord,
  insertRecordIfAbsent: insertRecord + ` ON CONFLICT(${definition.keyColumns.records.join(', ')}) DO NOTHING`,
  replaceRecord: 'UPDATE main.actql_records SET revision = revision + 1, body = ?4 WHERE ' + recordKey +
    ' AND revision = ?3 AND revision < ' + definition.maximumRevision,
  readRunDefinitionOwner: 'SELECT record_key, revision, length(body) FROM main.actql_records ' +
    'INDEXED BY actql_client_run_definition_unique WHERE ' +
    `namespace = '${runDefinition.namespace}' AND ${runDefinition.expression} = ?1`,
  readEvidenceForRequest: 'SELECT length(body) FROM main.actql_records ' +
    'INDEXED BY actql_client_read_evidence_request WHERE ' +
    `namespace = '${readEvidenceRequest.namespace}' AND (${readEvidenceRequest.expression}) = ?1 COLLATE BINARY LIMIT ?2`,
  readReservation: roster.reservation.readReservation,
  readCapacityUsage: roster.reservation.readCapacityUsage,
  readStoreUsage: roster.reservation.readStoreUsage,
  insertStoreUsage: roster.reservation.insertStoreUsage,
  insertReservation: roster.reservation.insertReservation,
  replaceReservation: roster.reservation.replaceReservation,
  deleteReservation: roster.reservation.deleteReservation,
  insertCapacityUsage: roster.reservation.insertCapacityUsage,
  replaceCapacityUsage: roster.reservation.replaceCapacityUsage,
  deleteCapacityUsage: roster.reservation.deleteCapacityUsage,
  replaceStoreUsage: roster.reservation.replaceStoreUsage,
  readClaim: 'SELECT ordinal FROM main.actql_claims WHERE ' + claimKey,
  readLastClaim: 'SELECT ordinal FROM main.actql_claims WHERE namespace = ?1 ORDER BY ordinal DESC LIMIT 1',
  insertClaim: 'INSERT INTO main.actql_claims(namespace, claim_key, ordinal) VALUES (?1, ?2, ?3)',
};

const {
  applicationId, ordinaryReservationLimit, storeLocation, connectionProfile,
  keyColumns, catalog: entries, ...statements
} = storage;
const {stateDirectory, journalDatabaseFile} = storeLocation;
const {applicationId: combinedId, resultRecordNamespace} = definition.combinedStore;
const {applicationId: publicationId, resultsDirectory, databaseFile: publicationDatabaseFile, catalogTables} =
  definition.publicationStore;
const safeBasename = /^(?:[a-zA-Z0-9]|\.[a-zA-Z0-9])[a-zA-Z0-9._-]*$/u;
if ([stateDirectory, journalDatabaseFile, resultsDirectory, publicationDatabaseFile]
    .some(value => typeof value !== 'string' || !safeBasename.test(value)) ||
    stateDirectory === resultsDirectory) {
  throw new Error('Invalid Local SQLite store location');
}
const validApplicationId = (value: number) => Number.isInteger(value) && value > 0 && value <= 0x7fff_ffff;
const applicationIds = [applicationId, publicationId, combinedId];
if (!applicationIds.every(validApplicationId) || new Set(applicationIds).size !== applicationIds.length) {
  throw new Error('Local SQLite stores require distinct application IDs');
}
if (!Array.isArray(catalogTables) || !catalogTables.length || new Set(catalogTables).size !== catalogTables.length) {
  throw new Error('Invalid Publication SQLite catalog membership');
}
const publicationEntries = catalogTables.map(table => {
  const entry = entries.find(candidate => candidate.kind === 'table' && candidate.name === table);
  if (!entry) throw new Error('Unknown Publication SQLite table: ' + table);
  return entry;
});
const scopeIndex = readEvidenceScope.index;
if (scopeIndex.kind !== 'index' || catalogNames.has(scopeIndex.name) ||
    !catalogTables.includes(scopeIndex.table)) {
  throw new Error('Invalid Publication SQLite evidence scope index');
}
const publicationScopeIndex = {...scopeIndex, ddl: expandFormatReferences(scopeIndex.ddl)};
const privateEffectResultNamespace = 'effect_result_payload_owner';
const privateEffectResultPredicate = `namespace = '${privateEffectResultNamespace}' AND NOT (revision = 1 AND body = X'72657469726564')`;
const privateEffectResultIndexOriginal = definition.privateEffectResultRecoveryIndex;
replacements.set('privateEffectResultRecovery.name', privateEffectResultIndexOriginal.name);
replacements.set('privateEffectResultRecovery.table', privateEffectResultIndexOriginal.table);
replacements.set('privateEffectResultRecovery.predicate', privateEffectResultPredicate);
const privateEffectResultRecoveryIndex = {...privateEffectResultIndexOriginal,
  ddl: expandFormatReferences(privateEffectResultIndexOriginal.ddl)};
const ensurePrivateEffectResultRecoveryIndex =
  privateEffectResultRecoveryIndex.ddl.replace(/^CREATE INDEX /u, 'CREATE INDEX IF NOT EXISTS ');
publicationEntries.push(publicationScopeIndex, privateEffectResultRecoveryIndex);
const privateEffectResultRecoverySelection = `FROM main.${privateEffectResultRecoveryIndex.table} INDEXED BY ${privateEffectResultRecoveryIndex.name} ` +
  `WHERE ${privateEffectResultPredicate} AND namespace = ?1 AND record_key > ?2 ` +
  'ORDER BY record_key LIMIT 1';
const readPrivateEffectResultRecovery = 'SELECT record_key, revision, body, typeof(body) = \'blob\' ' +
  privateEffectResultRecoverySelection;
const publication = {
  applicationId: publicationId,
  storeLocation: {resultsDirectory, publicationDatabaseFile},
  connectionProfile,
  catalog: publicationEntries,
  readCatalog: readCatalog(publicationEntries),
  readEvidenceForScope: `SELECT length(body) FROM main.${scopeIndex.table} INDEXED BY ${scopeIndex.name} WHERE ` +
    `namespace = '${readEvidenceRequest.namespace}' AND (${publicationEvidenceScope}) = ?1 COLLATE BINARY LIMIT ?2`,
};
const {capturedContent} = definition.records;
const pendingIndexOriginal = definition.combinedStore.pendingContentIndex;
const pendingContent = `namespace = '${capturedContent.namespace}' AND revision = 0`;
replacements.set('pendingContent.name', pendingIndexOriginal.name);
replacements.set('pendingContent.table', pendingIndexOriginal.table);
replacements.set('pendingContent.predicate', pendingContent);
const pendingContentIndex = {...pendingIndexOriginal, ddl: expandFormatReferences(pendingIndexOriginal.ddl)};
const pendingEffectHoldingOriginal = definition.combinedStore.pendingEffectHoldingIndex;
// A holding key is one SHA-256 CID. Shared-material links have a suffix.
const pendingEffectHolding = `namespace = '${formatNamespace('EffectSourceCustody')}' AND revision = 0 AND length(CAST(record_key AS BLOB)) = 71`;
replacements.set('pendingEffectHolding.name', pendingEffectHoldingOriginal.name);
replacements.set('pendingEffectHolding.table', pendingEffectHoldingOriginal.table);
replacements.set('pendingEffectHolding.predicate', pendingEffectHolding);
const pendingEffectHoldingIndex = {...pendingEffectHoldingOriginal, ddl: expandFormatReferences(pendingEffectHoldingOriginal.ddl)};
const sampleOrdinalsOriginal = definition.combinedStore.relationSampleAdoptionOrdinalIndex;
const sampleJournalOrdinal = 'substr(body, 364, 8)';
const sampleAdoption = "namespace = 'client_relation_sample_adoptions'";
replacements.set('relationSampleAdoption.ordinal', sampleJournalOrdinal);
replacements.set('relationSampleAdoption.predicate', sampleAdoption);
const sampleOrdinalsIndex = {...sampleOrdinalsOriginal, ddl: expandFormatReferences(sampleOrdinalsOriginal.ddl)};
const combinedIndexes = [publicationScopeIndex, pendingContentIndex, pendingEffectHoldingIndex,
  sampleOrdinalsIndex, privateEffectResultRecoveryIndex];
const sampleAdoptions = 'main.' + sampleOrdinalsIndex.table;
const readRelationSampleOrdinals = 'SELECT ' +
  `COALESCE((SELECT ${sampleJournalOrdinal} FROM ${sampleAdoptions} INDEXED BY ${sampleOrdinalsIndex.name} ` +
  `WHERE ${sampleAdoption} ORDER BY ${sampleJournalOrdinal} DESC LIMIT 1), zeroblob(8)) AS journal, ` +
  `COALESCE((SELECT MAX(substr(body, 372, 8)) FROM ${sampleAdoptions} ` +
  `WHERE ${sampleAdoption} AND record_key > ?1 AND record_key < ?2), zeroblob(8)) AS run`;
const sampleRange = `FROM ${sampleAdoptions} WHERE ${sampleAdoption} AND record_key > ?1 AND record_key < ?2`;
const readRelationSampleGeneration = `SELECT 1 ${sampleRange} AND substr(body, 143, 71) = CAST(?3 AS BLOB) LIMIT 1`;
const readRelationSamplePort = "SELECT CASE WHEN length(CAST(record_key AS BLOB)) = 143 THEN record_key ELSE '' END AS record_key " +
  `${sampleRange} AND substr(body, 408, 71) = CAST(?3 AS BLOB) ORDER BY record_key LIMIT 2`;
const physicalObjectCatalog = Object.fromEntries(
  Object.entries(definition.combinedStore.physicalObjectTables).map(([name, ddl]) => [name, {
    kind: 'table' as const, name, table: name, ddl,
  }]),
);
const observation = definition.combinedStore.observation;
const observationSeed = `INSERT INTO client_observation_format VALUES (1, '${observation.version}')`;
const {effectRunExplanation} = definition.records;
replacements.set('effectRunExplanation.namespace', effectRunExplanation.namespace);
const originalExplanationRetirement = definition.combinedStore.effectRunExplanationRetirement;
const explanationRetirement = {...originalExplanationRetirement, ddl: expandFormatReferences(originalExplanationRetirement.ddl)};
const combinedAdditions = [...combinedIndexes, ...Object.values(physicalObjectCatalog), ...observation.catalog];
const observationRun = `FROM main.actql_records INDEXED BY actql_client_run_definition_unique ` +
  `WHERE namespace = '${runDefinition.namespace}' AND ${runDefinition.expression} = ?1 ` +
  `AND json_extract(json_extract(CAST(body AS TEXT),'$.run_definition'),'$.scope_id') = ?2`;
const observationRunRequest = `SELECT CASE WHEN length(CAST(json_extract(CAST(body AS TEXT),'$.request') AS BLOB)) <= 4096 ` +
  `THEN json_extract(CAST(body AS TEXT),'$.request') END AS request ${observationRun}`;
const observationRunDefinition = `SELECT CASE WHEN length(CAST(json_extract(CAST(body AS TEXT),'$.run_definition') AS BLOB)) <= 65536 ` +
  `THEN json_extract(CAST(body AS TEXT),'$.run_definition') END AS definition ${observationRun}`;
const combinedCatalog = [...entries, ...combinedAdditions, explanationRetirement];
const combinedReadCatalog = readCatalog(combinedCatalog);
const seedCombined = 'INSERT INTO physical_object_usage VALUES(1,1,0,0,1);' + observationSeed;
const {pragma: recoveryPragma, sealed, unsealed, owner, nativeOpen} = definition.combinedStore.physicalObjectRecovery;
const physicalObjectRecovery = {
  read: `PRAGMA ${recoveryPragma}`, sealed, unsealed, owner, nativeOpen,
  seal: `PRAGMA ${recoveryPragma}=${sealed}`, begin: `PRAGMA ${recoveryPragma}=${unsealed}`,
};
const readPendingContent = `SELECT record_key, CASE WHEN length(body) <= ? THEN body END AS body FROM main.${pendingContentIndex.table} ` +
  `INDEXED BY ${pendingContentIndex.name} WHERE ${pendingContent} AND record_key >= ? ORDER BY record_key LIMIT 1`;
const readPendingEffectHoldings = `SELECT record_key FROM main.${pendingEffectHoldingIndex.table} INDEXED BY ${pendingEffectHoldingIndex.name} ` +
  `WHERE ${pendingEffectHolding} AND record_key > ? ORDER BY record_key LIMIT ?`;
const {extent: pendingCheckpointExtent, bodies: pendingCheckpointBodies} = roster.checkpointLinkedPage;
const {journalMode, lockingMode, synchronous} = connectionProfile;
if (journalMode !== 'wal' || lockingMode !== 'normal' || synchronous !== 2) {
  throw new Error('Invalid Local SQLite connection profile');
}
const {records, stateOwnership} = definition;
const {adoption, settings, runIdLocator, runReferenceLocator, publicationIndex, publicationContract,
  modelResourceCut, sourceCaptureReservations, contentEvidenceStartup} = records;
if (stateOwnership.platform !== 'native' || stateOwnership.directory !== 'stateDirectory' ||
    stateOwnership.acquire !== 'flock-exclusive-nonblocking-before-either-sqlite-open' ||
    stateOwnership.release !== 'after-all-opened-sqlite-connections-close' ||
    adoption.store !== 'journal' || settings.store !== 'journal' || runIdLocator.store !== 'journal' ||
    runReferenceLocator.store !== 'journal' ||
    capturedContent.store !== 'journal' || modelResourceCut.store !== 'journal' ||
    sourceCaptureReservations.store !== 'journal' || contentEvidenceStartup.store !== 'journal' ||
    publicationIndex.store !== 'publication' || publicationContract.store !== 'publication') {
  throw new Error('Invalid Local SQLite record or state directory ownership');
}
const names = [adoption.namespace, settings.namespace, runIdLocator.namespace,
  runReferenceLocator.namespace, publicationIndex.namespace, publicationContract.namespace,
  resultRecordNamespace, capturedContent.namespace, modelResourceCut.namespace, sourceCaptureReservations.namespace,
  contentEvidenceStartup.namespace];
if (names.some(name => !/^[a-z][a-z0-9_]*$/u.test(name)) ||
    new Set(names).size !== names.length || !/^[a-z][a-z0-9_]*$/u.test(settings.manifestKey) ||
    !/^actql-[a-z0-9-]+\/[0-9]+\.[0-9]+$/u.test(settings.manifestBodyVersion) ||
    !/^[a-z][a-z0-9_]*:$/u.test(settings.fileKeyPrefix) || settings.initialRevision !== 0 ||
    !/^[a-z]+$/u.test(runIdLocator.ambiguous) || !/^[a-z]+$/u.test(runReferenceLocator.ambiguous) ||
    !Number.isSafeInteger(publicationIndex.pointerBytes) || publicationIndex.pointerBytes < 1 ||
    !Number.isSafeInteger(modelResourceCut.maxWireBytes) || modelResourceCut.maxWireBytes < 1 ||
    sourceCaptureReservations.keyBytes !== 36 || sourceCaptureReservations.bodyBytes !== 41 ||
    contentEvidenceStartup.key !== 'pending' || contentEvidenceStartup.bodyBytes !== 32) {
  throw new Error('Invalid Local SQLite record role');
}
const quoted = JSON.stringify;
const moonConstant = (name: string, type: 'String' | 'Int32', value: string | number,
  visibility: '' | 'pub ' = '') => `///|\n${visibility}const ${name} : ${type} = ${quoted(value)}\n\n`;
generated('scripts/local-sqlite-format.json', JSON.stringify(definition, null, 2) + '\n');
generated('scripts/local-sqlite-namespaces.generated.json',
  '[\n' + roster.namespaces.map(row => '  ' + JSON.stringify(row)).join(',\n') + '\n]\n');
const bootstrapMoon = '// Generated from src/storage_namespace/roster.mbt.\n\n' +
  '///|\nfn native_bootstrap_namespace_names() -> Array[String] {\n  [\n' +
  roster.nativeBootstrap.map(name => '    ' + quoted(name) + ',\n').join('') +
  '  ]\n}\n';
const moonfmt = process.env.MOON_HOME ? join(process.env.MOON_HOME, 'bin/moonfmt') : 'moonfmt';
generated('src/platform_native/client_host/storage_namespace_bootstrap_generated.mbt',
  execFileSync(moonfmt, ['-'], {input: bootstrapMoon, encoding: 'utf8'}));
generated('src/sqlite_journal_batch/connection_profile_generated.mbt',
  ('// Generated by scripts/generate-local-sqlite-format.mts.\n\n' +
    moonConstant('LOCAL_SQLITE_JOURNAL_MODE', 'String', journalMode) +
    moonConstant('LOCAL_SQLITE_LOCKING_MODE', 'String', lockingMode) +
    moonConstant('LOCAL_SQLITE_SYNCHRONOUS', 'Int32', synchronous)).trimEnd() + '\n');
generated('src/sqlite_journal_batch/journal_metadata_sql_generated.mbt',
  ('// Generated by scripts/generate-local-sqlite-format.mts.\n\n' +
    moonConstant('LOCAL_SQLITE_ORDINARY_RESERVATION_LIMIT', 'Int32', ordinaryReservationLimit, 'pub ') +
    moonConstant('READ_RELATION_SAMPLE_ORDINALS', 'String', readRelationSampleOrdinals, 'pub ') +
    moonConstant('READ_RELATION_SAMPLE_GENERATION', 'String', readRelationSampleGeneration, 'pub ') +
    moonConstant('READ_RELATION_SAMPLE_PORT', 'String', readRelationSamplePort, 'pub ') +
    moonConstant('READ_RUN_DEFINITION_OWNER', 'String', storage.readRunDefinitionOwner, 'pub ') +
    moonConstant('READ_JOURNAL_EVIDENCE_FOR_REQUEST', 'String', storage.readEvidenceForRequest, 'pub ') +
    moonConstant('READ_JOURNAL_EVIDENCE_FOR_SCOPE', 'String', publication.readEvidenceForScope, 'pub ') +
    moonConstant('READ_OBSERVATION_RUN_REQUEST', 'String', observationRunRequest, 'pub ') +
    moonConstant('READ_OBSERVATION_RUN_DEFINITION', 'String', observationRunDefinition, 'pub ')).trimEnd() + '\n');
const moonCatalog = (name: string, id: number, query: string, definitions: readonly CatalogEntry[], seed = '') => {
  const readOrder = definitions.map((_, index) => index).sort((left, right) =>
    Buffer.compare(Buffer.from(definitions[left].name), Buffer.from(definitions[right].name)));
  return '///|\n' + `fn ${name}_sqlite_catalog() -> SqliteCatalog {\n` +
    `  { application_id: ${id}, query: ${quoted(query)}, seed: ${quoted(seed)}, read_order: [${readOrder.join(', ')}], definitions: [\n` +
    definitions.map(({kind, name, table, ddl}) =>
      `    {kind: ${quoted(kind)}, name: ${quoted(name)}, table: ${quoted(table)}, ddl: ${quoted(ddl)}},\n`).join('') +
    '  ], }\n}\n';
};
generated('src/sqlite_journal_batch/catalog_generated.mbt', execFileSync(moonfmt, ['-'], {
  input: '// Generated by scripts/generate-local-sqlite-format.mts.\n\n' +
    moonCatalog('ordinary', applicationId, storage.readCatalog, entries) + '\n' +
    moonCatalog('combined', combinedId, combinedReadCatalog, combinedCatalog, seedCombined) + '\n' +
    moonCatalog('publication', publicationId, publication.readCatalog, publicationEntries),
  encoding: 'utf8',
}));
generated('src/platform_node/sqlite_scope/content_recovery_sql_generated.mbt',
  ('// Generated by scripts/generate-local-sqlite-format.mts.\n\n' +
    moonConstant('READ_PENDING_CONTENT', 'String', readPendingContent) +
    moonConstant('READ_PENDING_EFFECT_HOLDINGS', 'String', readPendingEffectHoldings) +
    moonConstant('READ_PENDING_CHECKPOINT_EXTENT', 'String', pendingCheckpointExtent) +
    moonConstant('READ_PENDING_CHECKPOINT_BODIES', 'String', pendingCheckpointBodies) +
    moonConstant('REPLACE_EXACT_RECORD', 'String', replaceExactRecord)).trimEnd() + '\n');
generated('src/platform_node/sqlite_scope/store_record_sql_generated.mbt',
  ('// Generated by scripts/generate-local-sqlite-format.mts.\n\n' +
    moonConstant('INSERT_STORE_RECORD', 'String', storage.insertRecord) +
    moonConstant('REPLACE_STORE_RECORD', 'String', storage.replaceRecord) +
    moonConstant('INSERT_STORE_RECORD_IF_ABSENT', 'String', storage.insertRecordIfAbsent) +
    moonConstant('REMOVE_EXACT_STORE_RECORD', 'String', storage.removeExactRecord) +
    moonConstant('READ_STORE_CLAIM', 'String', storage.readClaim) +
    moonConstant('READ_LAST_STORE_CLAIM', 'String', storage.readLastClaim) +
    moonConstant('INSERT_STORE_CLAIM', 'String', storage.insertClaim) +
    moonConstant('READ_PUBLICATION_EVIDENCE_SCOPE', 'String', publication.readEvidenceForScope) +
    moonConstant('READ_PHYSICAL_OBJECT_RECOVERY', 'String', physicalObjectRecovery.read) +
    moonConstant('SEALED_PHYSICAL_OBJECT_RECOVERY', 'Int32', physicalObjectRecovery.sealed) +
    moonConstant('UNSEALED_PHYSICAL_OBJECT_RECOVERY', 'Int32', physicalObjectRecovery.unsealed)).trimEnd() + '\n');
generated('src/platform_node/sqlite_scope/relation_sample_sql_generated.mbt',
  '// Generated by scripts/generate-local-sqlite-format.mts.\n\n' +
  moonConstant('READ_RELATION_SAMPLE_ORDINALS', 'String', readRelationSampleOrdinals).trimEnd() + '\n');
generated('adapters/store-local/local-sqlite-format.generated.mts',
  '// Generated from scripts/local-sqlite-format.json.\nexport const localSqliteFormat = ' +
  JSON.stringify({...storage, replaceExactRecord}, null, 2) + ' as const;\n\nexport const localSqlitePublicationFormat = ' +
  JSON.stringify(publication, null, 2) + ' as const;\n\n' +
  'export const localSqliteContentEvidenceStartup = ' + JSON.stringify(contentEvidenceStartup, null, 2) + ' as const;\n\n' +
  'export const localSqlitePhysicalObjectCatalog = ' + JSON.stringify(physicalObjectCatalog, null, 2) + ' as const;\n\n' +
  'export const localSqliteObservationFormat = ' +
  JSON.stringify({...observation, seed: observationSeed, readRunRequest: observationRunRequest, readRunDefinition: observationRunDefinition}, null, 2) + ' as const;\n\n' +
  'export const localSqliteCombinedFormat = {\n' +
  '  ...localSqliteFormat,\n' +
  `  applicationId: ${combinedId},\n` +
  '  catalog: [...localSqliteFormat.catalog, ' + combinedIndexes.map(entry => quoted(entry)).join(', ') +
  ', ...Object.values(localSqlitePhysicalObjectCatalog), ...localSqliteObservationFormat.catalog, ' +
  quoted(explanationRetirement) + '],\n' +
  `  readCatalog: ${quoted(combinedReadCatalog)},\n` +
  `  seed: ${quoted(seedCombined)},\n` +
  `  readPrivateEffectResultRecovery: ${quoted(readPrivateEffectResultRecovery)},\n` +
  `  physicalObjectRecovery: ${JSON.stringify(physicalObjectRecovery)},\n` +
  `  readPendingContent: ${quoted(readPendingContent)},\n` +
  `  readPendingEffectHoldings: ${quoted(readPendingEffectHoldings)},\n` +
  `  readRelationSampleOrdinals: ${quoted(readRelationSampleOrdinals)},\n` +
  `  readPendingCheckpointExtent: ${quoted(pendingCheckpointExtent)},\n` +
  `  readPendingCheckpointBodies: ${quoted(pendingCheckpointBodies)},\n` +
  '  readEvidenceForScope: localSqlitePublicationFormat.readEvidenceForScope,\n' +
  '} as const;\n');
const submissionNameTriggers = new Map(['insert', 'delete'].map(operation => {
  const name = 'actql_submission_names_' + operation;
  const entry = entries.find(candidate => candidate.name === name);
  if (!entry || entry.kind !== 'trigger' || entry.table !== 'actql_records') {
    throw new Error('Missing Local SQLite submission name trigger: ' + name);
  }
  const macro = 'ACTQL_LOCAL_SQLITE_SUBMISSION_NAME_' + operation.toUpperCase() + '_TRIGGER';
  return [name, {entry, macro}] as const;
}));
const cRows = (rows: readonly CatalogEntry[]) => rows.map(({kind, name, table, ddl}) => {
  const trigger = submissionNameTriggers.get(name);
  return `  {${quoted(kind)}, ${trigger ? trigger.macro + '_NAME' : quoted(name)}, ` +
    `${quoted(table)}, ${trigger ? trigger.macro + '_DDL' : quoted(ddl)}},`;
}).join('\n');
const cNamespaces = {
  RUNS: runDefinition.namespace,
  LOCAL_READ_EVIDENCE: readEvidenceRequest.namespace,
  SUBMISSION_NAMES: definition.selector.submittedNames.namespace,
  SUBMISSION_NAME_CUSTODY: definition.selector.retainedNames.namespace,
  PUBLICATION_INDEX: publicationIndex.namespace,
};
generated('src/sqlite_journal_batch/scan_recovery_sql_generated.mbt',
  '// Generated by scripts/generate-local-sqlite-format.mts.\n\n' +
  `///|\nconst PRIVATE_EFFECT_RESULT_NAMESPACE : String = ${quoted(privateEffectResultNamespace)}\n\n` +
  `///|\nconst READ_PRIVATE_EFFECT_RESULT_RECOVERY : String = ${quoted(readPrivateEffectResultRecovery)}\n\n` +
  `///|\nconst PRIVATE_EFFECT_RESULT_RECOVERY_SELECTION : String = ${quoted(privateEffectResultRecoverySelection)}\n\n` +
  `///|\npub const SUBMISSION_NAMES_NAMESPACE : String = ${quoted(definition.selector.submittedNames.namespace)}\n` + '\n' +
  `///|\npub const PUBLICATION_INDEX_NAMESPACE : String = ${quoted(publicationIndex.namespace)}\n`);
generated('src/platform_native/sqlite/local_sqlite_format_generated.h',
  '/* Generated from scripts/local-sqlite-format.json. */\n' +
  '#ifndef ACTQL_LOCAL_SQLITE_FORMAT_GENERATED_H\n#define ACTQL_LOCAL_SQLITE_FORMAT_GENERATED_H\n' +
  Object.entries(cNamespaces).map(([name, value]) =>
    `#define ACTQL_LOCAL_SQLITE_NAMESPACE_${name} ${quoted(value)}\n`).join('') +
  `#define ACTQL_LOCAL_SQLITE_APPLICATION_ID ${applicationId}\n` +
  `#define ACTQL_LOCAL_SQLITE_ORDINARY_RESERVATION_LIMIT ${ordinaryReservationLimit}\n` +
  `#define ACTQL_LOCAL_SQLITE_STATE_DIRECTORY ${quoted(stateDirectory)}\n` +
  `#define ACTQL_LOCAL_SQLITE_JOURNAL_DATABASE_FILE ${quoted(journalDatabaseFile)}\n` +
  `#define ACTQL_LOCAL_SQLITE_JOURNAL_MODE ${quoted(journalMode)}\n` +
  `#define ACTQL_LOCAL_SQLITE_LOCKING_MODE ${quoted(lockingMode)}\n` +
  `#define ACTQL_LOCAL_SQLITE_SYNCHRONOUS ${synchronous}\n` +
  `#define ACTQL_LOCAL_SQLITE_CATALOG_COUNT ${entries.length}\n` +
  'typedef struct { const char *kind, *name, *table, *ddl; } actql_local_sqlite_catalog_entry;\n' +
  [...submissionNameTriggers.values()].map(({entry, macro}) =>
    `#define ${macro}_NAME ${quoted(entry.name)}\n` +
    `#define ${macro}_DDL ${quoted(entry.ddl)}\n`).join('') +
  '#define ACTQL_LOCAL_SQLITE_JOURNAL_CATALOG_ENTRIES \\\n' +
  cRows(entries).replaceAll('\n', ' \\\n') + '\n' +
  'static const actql_local_sqlite_catalog_entry actql_local_sqlite_catalog[] = {\n' +
  '  ACTQL_LOCAL_SQLITE_JOURNAL_CATALOG_ENTRIES\n};\n' +
  Object.entries(statements).map(([name, sql]) =>
    `#define ACTQL_LOCAL_SQLITE_${name.replace(/[A-Z]/gu, letter => '_' + letter).toUpperCase()} ${quoted(sql)}\n`).join('') +
  `#define ACTQL_LOCAL_SQLITE_ENSURE_PRIVATE_EFFECT_RESULT_RECOVERY_INDEX ${quoted(ensurePrivateEffectResultRecoveryIndex)}\n` +
  `#define ACTQL_LOCAL_SQLITE_PUBLICATION_APPLICATION_ID ${publicationId}\n` +
  `#define ACTQL_LOCAL_SQLITE_PUBLICATION_RESULTS_DIRECTORY ${quoted(resultsDirectory)}\n` +
  `#define ACTQL_LOCAL_SQLITE_PUBLICATION_DATABASE_FILE ${quoted(publicationDatabaseFile)}\n` +
  `#define ACTQL_LOCAL_SQLITE_PUBLICATION_CATALOG_COUNT ${publicationEntries.length}\n` +
  `#define ACTQL_LOCAL_SQLITE_PUBLICATION_READ_CATALOG ${quoted(publication.readCatalog)}\n` +
  `#define ACTQL_LOCAL_SQLITE_PUBLICATION_READ_EVIDENCE_FOR_SCOPE ${quoted(publication.readEvidenceForScope)}\n` +
  'static const actql_local_sqlite_catalog_entry actql_local_sqlite_publication_catalog[] = {\n' +
  cRows(publicationEntries) + '\n};\n' +
  `#define ACTQL_LOCAL_SQLITE_COMBINED_APPLICATION_ID ${combinedId}\n` +
  `#define ACTQL_LOCAL_SQLITE_COMBINED_CATALOG_COUNT ${combinedCatalog.length}\n` +
  `#define ACTQL_LOCAL_SQLITE_COMBINED_READ_CATALOG ${quoted(combinedReadCatalog)}\n` +
  `#define ACTQL_LOCAL_SQLITE_SEED_COMBINED ${quoted(seedCombined)}\n` +
  `#define ACTQL_LOCAL_SQLITE_EFFECT_EXPLANATION_TRIGGER_NAME ${quoted(explanationRetirement.name)}\n` +
  `#define ACTQL_LOCAL_SQLITE_EFFECT_EXPLANATION_TRIGGER_DDL ${quoted(explanationRetirement.ddl)}\n` +
  `/* ${recoveryPragma} ${sealed}/${unsealed} records ${owner} quota custody. Native open must ${nativeOpen} it. */\n` +
  '#define ACTQL_LOCAL_SQLITE_COMBINED_CATALOG_ENTRIES \\\n' +
  '  ACTQL_LOCAL_SQLITE_JOURNAL_CATALOG_ENTRIES \\\n' +
  cRows(combinedAdditions).replaceAll('\n', ' \\\n') + ' \\\n' +
  `  {${quoted(explanationRetirement.kind)}, ACTQL_LOCAL_SQLITE_EFFECT_EXPLANATION_TRIGGER_NAME, ` +
  `${quoted(explanationRetirement.table)}, ACTQL_LOCAL_SQLITE_EFFECT_EXPLANATION_TRIGGER_DDL},\n` +
  '#endif\n');
generated('src/run_publication_host/client_local_journal_location_generated.mbt',
  '// Generated from scripts/local-sqlite-format.json.\n\n' +
  '///|\npub fn client_local_journal_state_directory() -> String {\n' +
  `  ${quoted(stateDirectory)}\n}\n\n` +
  '///|\npub fn client_local_journal_database_filename() -> String {\n' +
  `  ${quoted(journalDatabaseFile)}\n}\n\n` +
  '///|\npub fn client_local_publication_results_directory() -> String {\n' +
  `  ${quoted(resultsDirectory)}\n}\n\n` +
  '///|\npub fn client_local_publication_database_filename() -> String {\n' +
  `  ${quoted(publicationDatabaseFile)}\n}\n\n` +
  moonConstant('CLIENT_LOCAL_JOURNAL_ADOPTION_NAMESPACE', 'String', adoption.namespace) +
  moonConstant('CLIENT_LOCAL_JOURNAL_ADOPTION_KEY', 'String', adoption.key) +
  moonConstant('CLIENT_LOCAL_JOURNAL_CUSTODY_VERSION', 'String', adoption.bodyVersion) +
  moonConstant('CLIENT_CONTENT_EVIDENCE_STARTUP_NAMESPACE', 'String', contentEvidenceStartup.namespace, 'pub ') +
  moonConstant('CLIENT_CONTENT_EVIDENCE_STARTUP_KEY', 'String', contentEvidenceStartup.key, 'pub ') +
  moonConstant('CLIENT_CONTENT_EVIDENCE_STARTUP_BYTES', 'Int32', contentEvidenceStartup.bodyBytes, 'pub ') +
  moonConstant('CLIENT_CAPTURED_CONTENT_NAMESPACE', 'String', capturedContent.namespace, 'pub ') +
  moonConstant('CLIENT_MODEL_RESOURCE_CUT_NAMESPACE', 'String', modelResourceCut.namespace, 'pub ') +
  moonConstant('CLIENT_MODEL_RESOURCE_CUT_MAX_WIRE_BYTES', 'Int32', modelResourceCut.maxWireBytes, 'pub ') +
  moonConstant('CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE', 'String', sourceCaptureReservations.namespace, 'pub ') +
  moonConstant('CLIENT_SOURCE_CAPTURE_RESERVATION_KEY_BYTES', 'Int32', sourceCaptureReservations.keyBytes, 'pub ') +
  moonConstant('CLIENT_SOURCE_CAPTURE_RESERVATION_BODY_BYTES', 'Int32', sourceCaptureReservations.bodyBytes, 'pub ') +
  moonConstant('CLIENT_EFFECT_RUN_EXPLANATION_NAMESPACE', 'String', effectRunExplanation.namespace) +
  moonConstant('CLIENT_LOCAL_SETTINGS_NAMESPACE', 'String', settings.namespace) +
  moonConstant('CLIENT_LOCAL_SETTINGS_MANIFEST_KEY', 'String', settings.manifestKey) +
  moonConstant('CLIENT_LOCAL_SETTINGS_MANIFEST_VERSION', 'String', settings.manifestBodyVersion) +
  moonConstant('CLIENT_LOCAL_SETTINGS_FILE_KEY_PREFIX', 'String', settings.fileKeyPrefix) +
  moonConstant('CLIENT_LOCAL_RUN_ID_INDEX_NAMESPACE', 'String', runIdLocator.namespace) +
  '///|\nfn client_local_run_id_index_ambiguous_body() -> Bytes {\n' +
  `  b${quoted(runIdLocator.ambiguous)}\n}\n\n` +
  moonConstant('CLIENT_LOCAL_RUN_REFERENCE_INDEX_NAMESPACE', 'String', runReferenceLocator.namespace) +
  '///|\nfn client_local_run_reference_index_ambiguous_body() -> Bytes {\n' +
  `  b${quoted(runReferenceLocator.ambiguous)}\n}\n`);
generated('src/run_publication/publication_storage_format_generated.mbt',
  ('// Generated from scripts/local-sqlite-format.json.\n\n' +
    moonConstant('PUBLICATION_STORE_INDEX_NAMESPACE', 'String', publicationIndex.namespace, 'pub ') +
    moonConstant('PUBLICATION_STORE_CONTRACT_NAMESPACE', 'String', publicationContract.namespace, 'pub ') +
    moonConstant('COMMITTED_RESULT_RECORD_NAMESPACE', 'String', resultRecordNamespace, 'pub ') +
    moonConstant('PUBLICATION_STORE_CONTRACT_POINTER_BYTES', 'Int32', publicationIndex.pointerBytes, 'pub ') +
    moonConstant('PUBLICATION_STORE_INDEX_KEY_VERSION', 'String', publicationIndex.keyVersion) +
    moonConstant('PUBLICATION_STORE_INDEX_CONTRACT_VERSION', 'String', publicationIndex.pointedContractVersion)).trimEnd() + '\n');
