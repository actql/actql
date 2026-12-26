import {runtimeField, runtimeTupleFromFields, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {decodeJournalWord64, encodeJournalWord64} from '../host-common/runtime-result-delivery-control.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import type {LocalSqliteInstallationRow, LocalSqliteStoreProfile} from '../store-local/local-sqlite-format-inspection.mjs';
import type {LocalSqliteFileIdentity} from '../store-local/local-sqlite-store.mjs';
import {createHash} from 'node:crypto';

type File = LocalSqliteFileIdentity & Readonly<{size: bigint}>;
type JournalAdoption = NonNullable<LocalSqliteStoreProfile['journalAdoption']>;
type Installation = Readonly<{
  account: object;
  accountOriginal: Uint8Array;
  settings: SelectedNodeJournalSettings;
  nonce: string;
  stateName: string;
  parent: LocalSqliteFileIdentity;
  state: LocalSqliteFileIdentity;
  sourceRoot: LocalSqliteFileIdentity;
  sourceFile: string;
  sourcePath: string;
  source: File;
}>;
type Observed = Readonly<{configuration: Uint8Array; journal: Uint8Array}> & (
  | Readonly<{kind: 'fresh' | 'unknown'}>
  | Readonly<{kind: 'retained'; marker: Uint8Array}>
);
type ActiveAdoption = 'fresh' | 'retained';
declare const installedOriginal: unique symbol, adoptedOriginal: unique symbol,
  settingsOriginal: unique symbol, firstAdoption: unique symbol, accountSubject: unique symbol;
export type SelectedNodeJournalInstallation = Readonly<{[installedOriginal]: true}>;
export type SelectedNodeJournalAdoption<Kind extends ActiveAdoption> = Readonly<{[adoptedOriginal]: Kind}>;
export type SelectedNodeJournalSettings = Readonly<{[settingsOriginal]: true}>;
type FirstNodeJournalAdoption = Readonly<{[firstAdoption]: true}>;
export type NodeValuesInstalledPolicy = Readonly<{
  original: object; dataPolicyCid: string; authorityScopeCid: string; principal: string; connection: string;
  namedResultAuthority: boolean; accountFile: string | undefined; then?: never;
  retainedHttpsReadOnly: boolean;
}>;
type AccountSubject = Readonly<{[accountSubject]: true}>;
export type NodeValuesAccountSubject = Readonly<{original: AccountSubject; fileByteLimit(name: string): number}>;
export type NodeValuesPolicyFiles = Readonly<{subject: NodeValuesAccountSubject; bytes: readonly Uint8Array[]}>;

type ProjectSettingsRuntime = Readonly<{
  clientProjectNodeLocalSettings(
    files: readonly Record<string, unknown>[], managedPath: string,
    managedIdentity: readonly number[], digest: (body: Uint8Array) => string,
    visit: ((namespace: string, key: string, body: Uint8Array) => boolean) | undefined,
  ): unknown;
}>;
type Runtime = Readonly<{
  clientSelectNodeLocalJournalInstallation(account: object, accountOriginal: Uint8Array,
    settings: SelectedNodeJournalSettings, nonce: string, sourceFile: string, sourcePath: string, stateName: string,
    words: readonly number[], select: (expectedInitialization: Uint8Array) => Uint8Array): unknown;
  clientSelectNodeLocalJournalAdoption(installation: SelectedNodeJournalInstallation, requested: ActiveAdoption, words: readonly number[],
    observe: (configuration: Uint8Array, journal: Uint8Array) => object,
    visit: (namespace: string, key: string, low: number, high: number, body: Uint8Array) => boolean): unknown;
}>;

type AdmittedJournalAdoption =
  | Readonly<{kind: 'fresh'; first: FirstNodeJournalAdoption}>
  | Readonly<{kind: 'retained'}>;
const originalAdoptions = new WeakMap<object, AdmittedJournalAdoption & Readonly<{
  state: LocalSqliteFileIdentity; database: LocalSqliteFileIdentity; profile: JournalAdoption; custody: Uint8Array;
  runtime: unknown; installation: SelectedNodeJournalInstallation;
}>>();
const sameIdentity = (a: LocalSqliteFileIdentity, b: LocalSqliteFileIdentity) =>
  a.device === b.device && a.inode === b.inode;
const identityWords = (value: LocalSqliteFileIdentity) =>
  [...encodeJournalWord64(value.device, 'u64'), ...encodeJournalWord64(value.inode, 'u64')];
const fileWords = (value: File) => [...identityWords(value), ...encodeJournalWord64(value.size, 'i64')];

function fail(): never {
  throw Object.assign(new Error('ClientNodeValuesJournalAdoptionUnavailable'),
    {code: 'ClientNodeValuesJournalAdoptionUnavailable'});
}

function ownedBytes(bytes: Uint8Array): Uint8Array {
  if (!(bytes instanceof Uint8Array)) return fail();
  return Uint8Array.from(bytes);
}

export function originalNodeJournalAdoption<Kind extends ActiveAdoption>(
  selected: SelectedNodeJournalAdoption<Kind>, kind: Kind,
  state: LocalSqliteFileIdentity, database: LocalSqliteFileIdentity, runtime: unknown,
) {
  const actual = originalAdoptions.get(selected);
  if (actual === undefined || actual.kind !== kind || actual.runtime !== runtime ||
      !sameIdentity(actual.state, state) || !sameIdentity(actual.database, database)) return fail();
  const held = {installation: actual.installation, custody: actual.custody,
    profile: {...actual.profile, body: ownedBytes(actual.profile.body)}};
  return actual.kind === 'fresh' ? Object.freeze({...held, kind: actual.kind, first: actual.first})
    : Object.freeze({...held, kind: actual.kind});
}

// These callbacks only borrow bounded Common bytes and return physically
// observed originals from the same installed Account and state directory.
export function installNodeJournalAdoption(moon: unknown) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientSelectNodeLocalJournalInstallation !== 'function' ||
      typeof runtime.clientSelectNodeLocalJournalAdoption !== 'function') return fail();
  const installations = new WeakSet<object>();
  return Object.freeze({
    installation(input: Installation, observe: (expected: Uint8Array) => Uint8Array): SelectedNodeJournalInstallation {
      const {account, accountOriginal, settings, nonce, sourceFile, sourcePath, stateName} = input;
      const words = [...identityWords(input.parent), ...identityWords(input.state), ...identityWords(input.sourceRoot),
        ...fileWords(input.source)];
      const selected = checked(runtime.clientSelectNodeLocalJournalInstallation(account, ownedBytes(accountOriginal),
        settings, nonce, sourceFile, sourcePath, stateName, words,
        expected => ownedBytes(observe(ownedBytes(expected)))));
      if (typeof selected !== 'object' || selected === null) return fail();
      installations.add(selected);
      return selected as SelectedNodeJournalInstallation;
    },
    adoption<Kind extends ActiveAdoption>(installation: SelectedNodeJournalInstallation, kind: Kind,
      state: LocalSqliteFileIdentity, configuration: File, database: File,
      observe: (expectedConfiguration: Uint8Array, expectedJournal: Uint8Array) => Observed,
    ): SelectedNodeJournalAdoption<Kind> {
      if (!installations.has(installation)) return fail();
      const originalState = Object.freeze({device: state.device, inode: state.inode});
      const originalDatabase = Object.freeze({device: database.device, inode: database.inode, size: database.size});
      let profile: JournalAdoption | undefined;
      let custody: Uint8Array | undefined;
      let kindMatches = false;
      const outcome = runtime.clientSelectNodeLocalJournalAdoption(installation, kind,
        [...identityWords(originalState), ...fileWords(configuration), ...fileWords(originalDatabase)],
        (config, journal) => {
          const original = observe(ownedBytes(config), ownedBytes(journal));
          kindMatches = original.kind === kind;
          if (original.kind !== 'unknown' && !kindMatches) return fail();
          const marker = original.kind === 'retained' ? ownedBytes(original.marker) : new Uint8Array(0);
          custody = ownedBytes(original.journal);
          return runtimeTupleFromFields({0: original.kind, 1: ownedBytes(original.configuration),
            2: custody, 3: marker});
        },
        (namespace, key, low, high, body) => {
          if (profile !== undefined || !kindMatches) return false;
          const maxBodyBytes = decodeJournalWord64(low, high, 'i64');
          if (maxBodyBytes < 1n || typeof namespace !== 'string' || typeof key !== 'string' ||
              !(body instanceof Uint8Array) || body.byteLength === 0 || BigInt(body.byteLength) > maxBodyBytes) return false;
          profile = Object.freeze({namespace, key, maxBodyBytes, body: ownedBytes(body)});
          return true;
        });
      const first = runtimeUnboxedReferenceOption(checked(outcome));
      if (profile === undefined || custody === undefined) return fail();
      let admitted: AdmittedJournalAdoption;
      if (kind === 'fresh') {
        if (typeof first !== 'object' || first === null) return fail();
        admitted = {kind, first: first as FirstNodeJournalAdoption};
      } else {
        if (first !== undefined) return fail();
        admitted = {kind};
      }
      const selected = Object.freeze(Object.create(null)) as SelectedNodeJournalAdoption<Kind>;
      originalAdoptions.set(selected, Object.freeze({...admitted, profile, custody, state: originalState, database: originalDatabase,
        runtime: moon, installation}));
      return selected;
    },
  });
}

export function projectNodeLocalSettings(moon: unknown,
  files: readonly Readonly<{name: string; body: Uint8Array; identity: File}>[],
  results: Readonly<{identity: LocalSqliteFileIdentity; path: string}>, retained: boolean,
) {
  const runtime = moon as ProjectSettingsRuntime;
  if (typeof runtime?.clientProjectNodeLocalSettings !== 'function') return fail();
  const selected = files.map(file =>
    runtimeTupleFromFields({0: file.name, 1: file.body, 2: fileWords(file.identity)}));
  const rows: LocalSqliteInstallationRow[] = [];
  const projected = checked(runtime.clientProjectNodeLocalSettings(selected, results.path, identityWords(results.identity),
    bytesCid: (bytes: Uint8Array) => `sha256:${createHash('sha256').update(bytes).digest('hex')}`,
    retained ? (namespace, key, body) => {
      if (typeof namespace !== 'string' || typeof key !== 'string' || !(body instanceof Uint8Array) ||
          rows.length === files.length + 1) return false;
      rows.push(Object.freeze({namespace, key, body: ownedBytes(body)}));
      return true;
    } : undefined));
  if (typeof projected !== 'object' || projected === null ||
      (retained && rows.length !== files.length + 1)) return fail();
  return Object.freeze({settings: projected as SelectedNodeJournalSettings,
    installationRows: retained ? Object.freeze(rows) : undefined});
}

export function selectNodeValuesAccountSubject(moon: unknown, principal: string,
  configured?: Readonly<{connection: string; account: object; httpsScope: string | undefined}>,
  localSource?: Readonly<{scope: string; sourceSubmission: boolean}>,
  retainedOtherTransportScope?: string): NodeValuesAccountSubject {
  const runtime = moon as Readonly<{
    clientSelectNodeLocalAccountSubject(principal: string, connection: string | undefined, account: object | undefined,
      httpsScope: string | undefined, localSourceScope: string | undefined, sourceSubmission: boolean,
      retainedOtherTransportScope: string | undefined): unknown;
  }>;
  const selected = checked(runtime.clientSelectNodeLocalAccountSubject(principal, configured?.connection,
    configured?.account, configured?.httpsScope, localSource?.scope, localSource?.sourceSubmission ?? false,
    retainedOtherTransportScope));
  return Object.freeze({original: runtimeField(selected, 0) as AccountSubject,
    fileByteLimit: runtimeField(selected, 1) as NodeValuesAccountSubject['fileByteLimit']});
}

export function selectNodeRetainedStandardSourceSubject(moon: unknown, account: object,
  original: Readonly<{principal: string; authorityScopeCid: string}>): NodeValuesAccountSubject | undefined {
  const runtime = moon as Readonly<{
    clientSelectNodeRetainedStandardSourceSubject(account: object, principal: string, scope: string): unknown;
  }>;
  const selected = runtimeUnboxedReferenceOption(runtime.clientSelectNodeRetainedStandardSourceSubject(
    account, original.principal, original.authorityScopeCid));
  return selected === undefined ? undefined : Object.freeze({
    original: runtimeField(selected, 0) as AccountSubject,
    fileByteLimit: runtimeField(selected, 1) as NodeValuesAccountSubject['fileByteLimit'],
  });
}

export function selectNodeRetainedHttpsCheckpointSubject(moon: unknown, principal: string, connection: string,
  authorityScopeCid: string): NodeValuesAccountSubject {
  const runtime = moon as Readonly<{
    clientSelectNodeRetainedHttpsCheckpointSubject(principal: string, connection: string, scope: string): unknown;
  }>;
  const selected = runtime.clientSelectNodeRetainedHttpsCheckpointSubject(principal, connection, authorityScopeCid);
  return Object.freeze({original: runtimeField(selected, 0) as AccountSubject,
    fileByteLimit: runtimeField(selected, 1) as NodeValuesAccountSubject['fileByteLimit']});
}

export function selectNodeValuesInstalledPolicy(moon: unknown, installation: SelectedNodeJournalInstallation,
  files: NodeValuesPolicyFiles, adoption: Uint8Array): NodeValuesInstalledPolicy {
  const runtime = moon as Readonly<{
    clientSelectNodeValuesInstalledPolicy(installation: SelectedNodeJournalInstallation,
      originals: readonly Uint8Array[], subject: AccountSubject, adoption: Uint8Array): unknown;
  }>;
  if (typeof runtime?.clientSelectNodeValuesInstalledPolicy !== 'function') return fail();
  const selected = checked(runtime.clientSelectNodeValuesInstalledPolicy(installation, files.bytes,
    files.subject.original, adoption));
  const original = runtimeField(selected, 0);
  const dataPolicyCid = runtimeField(selected, 1);
  const authorityScopeCid = runtimeField(selected, 2);
  const principal = runtimeField(selected, 3);
  const connection = runtimeField(selected, 4);
  const namedResultAuthority = runtimeField(selected, 5);
  const accountFile = runtimeUnboxedReferenceOption(runtimeField(selected, 6));
  const retainedHttpsReadOnly = runtimeField(selected, 7);
  if (original === null || typeof original !== 'object' || Reflect.has(original, 'then') ||
      typeof dataPolicyCid !== 'string' || typeof authorityScopeCid !== 'string' ||
      typeof principal !== 'string' || typeof connection !== 'string' || typeof namedResultAuthority !== 'boolean' ||
      (accountFile !== undefined && typeof accountFile !== 'string') || typeof retainedHttpsReadOnly !== 'boolean') return fail();
  return Object.freeze({original, dataPolicyCid, authorityScopeCid, principal, connection, namedResultAuthority,
    accountFile, retainedHttpsReadOnly});
}
