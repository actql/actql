import {localSqliteNativeArguments, prepareLocalSqliteStoreUsage,
  type LocalSqliteConnection, type LocalSqlitePointConnection} from './local-sqlite-record-rows.mjs';
import {inspectSqliteSnapshot} from '../host-common/sqlite-format-inspection.mjs';
import {createSqliteTransaction} from '../host-common/sqlite-transaction.mjs';
import {localSqliteCombinedFormat, localSqliteFormat as format,
  localSqlitePublicationFormat} from './local-sqlite-format.generated.mjs';

type EpochAuthorityAdmission = Readonly<{
  maxBodyBytes: bigint;
  admit(body: Uint8Array): boolean;
}>;

type JournalAdoptionOriginal = Readonly<{
  namespace: string;
  key: string;
  maxBodyBytes: bigint;
  body: Uint8Array;
}>;

export type LocalSqliteInstallationRow = Readonly<{namespace: string; key: string; body: Uint8Array}>;

export type LocalSqliteStoreProfile = Readonly<{
  maxReservations: bigint;
  retained?: Readonly<{maxRecords: bigint; maxPayloadBytes: bigint}>;
  epochAuthority?: EpochAuthorityAdmission;
  journalAdoption?: JournalAdoptionOriginal;
  installationRows?: readonly LocalSqliteInstallationRow[];
}>;
export type LocalSqliteStoreRole = 'journal' | 'publication' | 'combined';

export type LocalSqliteStoreFormatSelection =
  | Readonly<{role?: 'journal' | 'combined'; profile: LocalSqliteStoreProfile}>
  | Readonly<{role: 'publication'; profile: Readonly<{maxReservations: bigint;
      retained?: never; epochAuthority?: never; journalAdoption?: never; installationRows?: never}>}>;

type InspectionOptions = NonNullable<Parameters<typeof inspectSqliteSnapshot>[2]> &
  LocalSqliteStoreFormatSelection & Readonly<{maxSourceBytes: number; validateSource(): boolean}>;

type DeclaredCatalog = Readonly<{
  applicationId: number;
  readCatalog: string;
  catalog: readonly Readonly<{name: string; kind: string; table: string; ddl: string}>[];
}>;

function prepareCatalog({applicationId, readCatalog, catalog}: DeclaredCatalog) {
  const entries = Object.freeze(catalog.map(entry => Object.freeze({...entry})));
  const ordered = Object.freeze([...entries].sort((left, right) =>
    left.name < right.name ? -1 : left.name === right.name ? 0 : 1));
  return Object.freeze({applicationId, readCatalog, catalog: entries, ordered});
}

const journalCatalog = prepareCatalog(format);
const publicationCatalog = prepareCatalog(localSqlitePublicationFormat);
const combinedCatalog = prepareCatalog(localSqliteCombinedFormat);
const catalogs = {journal: journalCatalog, publication: publicationCatalog, combined: combinedCatalog};

export function localSqliteFormatErrorCode(role: LocalSqliteStoreRole | undefined) {
  return role === 'publication' ? 'UnknownPublicationStoreFormat' : 'UnknownSqliteJournalFormat';
}

export function captureLocalSqliteStoreFormat(
  requestedRole: LocalSqliteStoreRole | undefined, profile: LocalSqliteStoreProfile, fail: () => never,
) {
  const role = requestedRole === undefined ? 'journal' : requestedRole;
  if (role !== 'journal' && role !== 'publication' && role !== 'combined') return fail();
  const original = captureLocalSqliteStoreProfile(profile, fail);
  if (role === 'publication' && (original.retained !== undefined ||
      original.epochAuthority !== undefined || original.journalAdoption !== undefined ||
      original.installationRows !== undefined)) return fail();
  return {catalog: catalogs[role], profile: original};
}

export function assertLocalSqliteCatalog(
  database: LocalSqliteConnection, fail: () => never, selected = journalCatalog,
): void {
  if (selected !== journalCatalog && selected !== publicationCatalog && selected !== combinedCatalog) return fail();
  if (database.prepare('PRAGMA main.application_id').get()?.application_id !== selected.applicationId) fail();
  const catalog = database.prepare(selected.readCatalog);
  catalog.setReturnArrays(true);
  let expectedIndex = 0;
  for (const row of catalog.all()) {
    const expected = selected.ordered[expectedIndex++];
    if (expected === undefined || !Array.isArray(row) || row.length !== 4 || row[0] !== expected.kind ||
        row[1] !== expected.name || row[2] !== expected.table || row[3] !== expected.ddl) fail();
  }
  if (expectedIndex !== selected.ordered.length) fail();
}

function isLimit(value: unknown): value is bigint {
  return typeof value === 'bigint' && value >= 0n && BigInt.asIntN(64, value) === value;
}

export function captureLocalSqliteStoreProfile(
  profile: LocalSqliteStoreProfile, fail: () => never,
): LocalSqliteStoreProfile {
  if (typeof profile !== 'object' || profile === null) return fail();
  const {maxReservations, retained, epochAuthority, journalAdoption, installationRows} = profile;
  if (!isLimit(maxReservations)) return fail();
  let selectedRetained;
  if (retained !== undefined) {
    if (typeof retained !== 'object' || retained === null) return fail();
    const {maxRecords, maxPayloadBytes} = retained;
    if (!isLimit(maxRecords) || !isLimit(maxPayloadBytes)) return fail();
    selectedRetained = Object.freeze({maxRecords, maxPayloadBytes});
  }
  let selectedEpoch;
  if (epochAuthority !== undefined) {
    if (typeof epochAuthority !== 'object' || epochAuthority === null) return fail();
    const {maxBodyBytes, admit} = epochAuthority;
    if (!isLimit(maxBodyBytes) || maxBodyBytes === 0n || typeof admit !== 'function') return fail();
    selectedEpoch = Object.freeze({maxBodyBytes, admit});
  }
  let selectedAdoption;
  if (journalAdoption !== undefined) {
    if (typeof journalAdoption !== 'object' || journalAdoption === null) return fail();
    const {namespace, key, maxBodyBytes, body} = journalAdoption;
    if (typeof namespace !== 'string' || namespace.length === 0 || typeof key !== 'string' || key.length === 0 ||
        !isLimit(maxBodyBytes) || !(body instanceof Uint8Array) || body.byteLength === 0 ||
        BigInt(body.byteLength) > maxBodyBytes) return fail();
    selectedAdoption = Object.freeze({namespace, key, maxBodyBytes, body: Buffer.from(body)});
  }
  let selectedRows;
  if (installationRows !== undefined) {
    if (!Array.isArray(installationRows) || installationRows.length === 0 || selectedAdoption === undefined)
      return fail();
    selectedRows = Object.freeze(installationRows.map(row => {
      const {namespace, key, body} = row;
      if (typeof namespace !== 'string' || namespace.length === 0 || typeof key !== 'string' ||
          key.length === 0 || !(body instanceof Uint8Array) || body.byteLength === 0) return fail();
      return Object.freeze({namespace, key, body: Buffer.from(body)});
    }));
  }
  return Object.freeze({maxReservations, retained: selectedRetained, epochAuthority: selectedEpoch,
    journalAdoption: selectedAdoption, installationRows: selectedRows});
}

function readExactSingleton(
  database: LocalSqlitePointConnection, namespace: string, key: string, maxBodyBytes: bigint,
  admitHeader: (revision: bigint, bytes: bigint) => boolean, fail: () => never,
): Uint8Array {
  const header = database.prepare(format.observeSingletonRecord);
  header.setReadBigInts(true);
  const row = header.get(namespace, key);
  if (row === undefined || !isLimit(row.revision) || !isLimit(row.body_bytes) ||
      row.body_bytes === 0n || row.body_bytes > maxBodyBytes ||
      !admitHeader(row.revision, row.body_bytes)) return fail();
  const body = database.prepare(format.copyExactSingletonRecord)
    .get(namespace, key, row.revision, row.body_bytes)?.body;
  if (!(body instanceof Uint8Array) || BigInt(body.byteLength) !== row.body_bytes) return fail();
  return body;
}

export function assertLocalSqliteStoreProfile(
  database: LocalSqlitePointConnection, profile: LocalSqliteStoreProfile, fail: () => never,
): void {
  const usage = prepareLocalSqliteStoreUsage(database)(1n, fail);
  if (usage === undefined || usage.reservations > profile.maxReservations) return fail();
  const retained = profile.retained;
  if (retained === undefined) {
    if (usage.records !== null) fail();
  } else if (usage.records === null || usage.records > retained.maxRecords ||
      usage.payloadBytes > retained.maxPayloadBytes) {
    fail();
  }
  if (profile.epochAuthority !== undefined) {
    const {maxBodyBytes, admit} = profile.epochAuthority;
    const body = readExactSingleton(database, 'client_submission_epoch', 'authority', maxBodyBytes,
      () => true, fail);
    if (admit(body) !== true) fail();
  }
  if (profile.journalAdoption !== undefined) {
    const {namespace, key, maxBodyBytes, body: expected} = profile.journalAdoption;
    const body = readExactSingleton(database, namespace, key, maxBodyBytes,
      (revision, bytes) => revision === 0n && bytes === BigInt(expected.byteLength), fail);
    if (Buffer.compare(body, expected) !== 0) fail();
  }
  if (profile.installationRows !== undefined) {
    const match = database.prepare(format.matchExactRecord);
    for (const {namespace, key, body} of profile.installationRows) {
      if (match.get(namespace, key, 0n, body) === undefined) fail();
    }
  }
}

// The outer owner supplies the original path, source validation, installed
// profile and copy budget. No original row is written during inspection.
export function assertExistingLocalSqliteFormat(path: string, {profile, role, ...options}: InspectionOptions): void {
  const code = options.code ?? localSqliteFormatErrorCode(role);
  const fail = () => {throw Object.assign(new Error(code), {code, path});};
  const original = captureLocalSqliteStoreFormat(role, profile, fail);
  inspectSqliteSnapshot(path, database => {
    const transaction = createSqliteTransaction(database, 'LocalSqliteFormatInspection');
    transaction.read(() => {
      assertLocalSqliteCatalog(database, fail, original.catalog);
      const points: LocalSqlitePointConnection = {
        prepare(sql) {
          const statement = database.prepare(sql);
          const {get, setReadBigInts} = statement;
          return {
            get(...values) {
              return Reflect.apply(get, statement, localSqliteNativeArguments(sql, values));
            },
            setReadBigInts(enabled) {
              Reflect.apply(setReadBigInts, statement, [enabled]);
            },
          };
        },
      };
      assertLocalSqliteStoreProfile(points, original.profile, fail);
    });
  }, {...options, code, requireWalHeader: true});
}
