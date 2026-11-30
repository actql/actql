// Standard Local bootstrap in the existing Host/Account initialization owner.
// Common owns the complete policy; these writes record actual exclusive first
// adoption, not permits inferred from a missing file or a profile label.
import {lstat, mkdir, open} from 'node:fs/promises';
import {join} from 'node:path';
import {randomUUID} from 'node:crypto';
import {readBoundedConfigurationUtf8, withOriginalFile} from './source-profile-json.mjs';
import {readHostRootAccountAdoption, adoptHostRootAccount, type admitHostRootFormat} from './host-root-format.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership, observeOriginalLocalPublisherDatabase}
  from '../store-local/publication-store.mjs';
import {canonicalJson, contentCid, bytesCid} from './local-account-config.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {isAccountConstruction, readAccountOriginal} from './account-construction.mjs';
import {runtimeField, runtimeTupleFromFields} from '../host-common/compiler-binding.generated.mjs';

import type {createAccountConstruction} from './account-construction.mjs';
import type {loadExecutionAuthorizationRuntime} from './authorization.mjs';

type Construction = ReturnType<typeof createAccountConstruction>;
type Frame = ReturnType<Construction['begin']>;
type AuthorizationRuntime = Awaited<ReturnType<typeof loadExecutionAuthorizationRuntime>>;
type Runtime = Pick<AuthorizationRuntime, 'executionAuthorizationAdmit' | 'executionAuthorizationAccountJson'> &
  Readonly<{
    clientProgramLocalStandardAccountProfile(): unknown;
    clientProgramLocalStandardAccountConfiguration(...args: AccountArguments): unknown;
    clientProgramLocalStandardAccountConfigurationPrepared(...args: [...AccountArguments, Frame['core']]): unknown;
  }>;
type AccountArguments = [string, string, string, readonly string[], readonly Record<string, unknown>[],
  Record<string, unknown> | undefined, string | undefined];
type Selection = Readonly<{accountConfig?: string | null; accountConfiguration?: string | null}>;
type BootstrapInputs<Authorization> = Readonly<{
  root: string;
  principal: string;
  preparedOriginal: unknown;
  rootCreation: Awaited<ReturnType<typeof admitHostRootFormat>>;
  operatorAuthorization?: Authorization & Selection;
}>;
type SubjectPair = readonly [string, string];
type TupleFields = Pick<SubjectPair, 0 | 1>;
type Subjects = Readonly<{
  controlConnection: string;
  configuredConnections: readonly string[];
  modelTasks: readonly SubjectPair[];
  requestTarget?: SubjectPair;
  signingKeyResource?: string;
}>;
type Store = Readonly<{status(): Readonly<{closed: boolean}>}>;
export type InstalledAccountOriginals = Readonly<{
  journalStartupKind: 'fresh' | 'retained';
  account: ReturnType<Runtime['executionAuthorizationAdmit']>;
  accountOriginal: string;
  settingsOriginal: string;
}>;
type Adoption<Authorization> = Readonly<Omit<Authorization, 'accountConfig' | 'siteKey'> & {accountConfig: string; siteKey: string}>;
type InitializationIntent = Readonly<{version: string; record_id: string; account_id: string; principal: string}>;

const maximum = 1_000_000;
const fail: (code: string, cause?: unknown) => never = (code, cause) => { throw Object.assign(new Error(code, {cause}), {code}); };
const originalJournalAccounts = new WeakMap<object, Readonly<{
  startupKind(owner: object): InstalledAccountOriginals['journalStartupKind'];
  account(store: Store): InstalledAccountOriginals;
}>>();

export function observeOrdinaryJournalStartup(preparation: object, owner: object) {
  const original = originalJournalAccounts.get(preparation);
  if (original === undefined) fail('LocalAccountJournalOriginalUnavailable');
  return original.startupKind(owner);
}

export function observeOrdinaryJournalAccount(preparation: object, publisher: Store): InstalledAccountOriginals {
  const select = originalJournalAccounts.get(preparation);
  if (select === undefined) fail('LocalAccountJournalOriginalUnavailable');
  return select.account(publisher);
}

const exact = (value: unknown, fields: readonly string[]) => value !== null && typeof value === 'object' && !Array.isArray(value) &&
  Object.keys(value).sort().join('\0') === [...fields].sort().join('\0');

export async function prepareOrdinaryLocalAccount<Authorization extends object = Selection>(
  {accountConstruction, ...options}: BootstrapInputs<Authorization> & Readonly<{accountConstruction?: Construction}>) {
  if (accountConstruction === undefined) return prepareOrdinaryLocalAccountOriginal(options);
  if (!isAccountConstruction(accountConstruction)) fail('ForeignAccountConstruction');
  const frame = accountConstruction.begin();
  try {
    const result = await prepareOrdinaryLocalAccountOriginal(options, frame, accountConstruction);
    if (result !== undefined) frame.hold();
    frame.finish(result !== undefined);
    return result;
  } catch (cause) {frame.failure(cause); frame.finish(false); throw cause;}
}

function materializeStandardAccount(moon: Runtime, accountId: string, principal: string, subjects: Subjects,
  parse: (wire: string) => unknown, frame?: Frame) {
  frame?.record(1024n, 48n, 4n);
  const profile = moon.clientProgramLocalStandardAccountProfile();
  const identity = {profile_id: runtimeField(profile, 0), profile_version: runtimeField(profile, 1),
    profile_cid: runtimeField(profile, 2)};
  if (identity.profile_id !== 'actql-local-standard' || identity.profile_version !== '0.1' ||
      typeof runtimeField(profile, 3) !== 'string' ||
      contentCid(parse(runtimeField(profile, 3) as string)) !== identity.profile_cid) {
    fail('LocalAccountProfileUnavailable');
  }
  if (frame !== undefined) {
    let units = BigInt(accountId.length + principal.length + subjects.controlConnection.length);
    for (const connection of subjects.configuredConnections) units += BigInt(connection.length);
    for (const task of subjects.modelTasks) units += BigInt(task[0].length + task[1].length);
    if (subjects.requestTarget !== undefined) units += BigInt(subjects.requestTarget[0].length + subjects.requestTarget[1].length);
    if (subjects.signingKeyResource !== undefined) units += BigInt(subjects.signingKeyResource.length);
    frame.record(units + 512n, 48n + 8n * BigInt(subjects.configuredConnections.length + subjects.modelTasks.length), 6n);
  }
  const materialize = frame === undefined ? moon.clientProgramLocalStandardAccountConfiguration
    : moon.clientProgramLocalStandardAccountConfigurationPrepared;
  // Selection and the final reservation argument use the same frame test.
  const generated = Reflect.apply(materialize as (...args: [...AccountArguments, Frame['core']?]) => unknown, moon, [
    accountId, principal, subjects.controlConnection, subjects.configuredConnections,
    subjects.modelTasks.map(runtimeTupleFromFields as (fields: TupleFields) => Record<string, unknown>),
    subjects.requestTarget === undefined ? undefined : runtimeTupleFromFields(subjects.requestTarget as TupleFields),
    subjects.signingKeyResource, ...(frame === undefined ? [] : [frame.core])]);
  frame?.assert();
  if (generated === undefined) fail('LocalAccountConstructionUnavailable');
  const configuration = checked(generated);
  if (typeof configuration !== 'string') fail('InvalidHostRuntimeResult');
  return {identity, configuration};
}

export function prepareCanonicalStandardAccount(moon: Runtime, principal: string, subjects: Subjects,
  construction?: Construction) {
  if (construction !== undefined && !isAccountConstruction(construction)) fail('ForeignAccountConstruction');
  const frame = construction?.begin();
  const parse = (wire: string) => {
    frame?.nativeJson(wire);
    return JSON.parse(wire);
  };
  try {
    const accountId = 'local-' + randomUUID();
    const {configuration} = materializeStandardAccount(moon, accountId, principal, subjects, parse, frame);
    const account = frame === undefined ? moon.executionAuthorizationAdmit(configuration) : frame.admit(moon, configuration);
    const admitted = parse(moon.executionAuthorizationAccountJson(account));
    if (admitted.state !== 'admitted' || admitted.account_id !== accountId) fail('LocalAccountConfigurationRejected');
    frame?.hold();
    frame?.finish(true);
    return Object.freeze({account, accountOriginal: configuration});
  } catch (cause) {frame?.failure(cause); frame?.finish(false); throw cause;}
}

async function prepareOrdinaryLocalAccountOriginal<Authorization extends object>(
  {root, principal, preparedOriginal, rootCreation, operatorAuthorization}: BootstrapInputs<Authorization>,
  frame?: Frame, construction?: Construction) {
  if (operatorAuthorization !== undefined && (operatorAuthorization === null ||
      typeof operatorAuthorization !== 'object' || Array.isArray(operatorAuthorization))) {
    fail('InvalidLocalAccountAuthorization');
  }
  // An explicitly selected configuration replaces bootstrap routing. Never
  // merge, overwrite, or turn its null/invalid/unreadable value into absence.
  if (operatorAuthorization?.accountConfig !== undefined ||
      operatorAuthorization?.accountConfiguration !== undefined) return undefined;
  const current = () => assertOriginalPreparedLocalPublicationStoreOwnership(
    preparedOriginal, join(root, 'publication'));
  current();
  const intentPath = join(root, 'account-initialization.json');
  const directory = join(root, 'account');
  const materialPath = join(directory, 'bootstrap.json');
  const configPath = join(directory, 'account.json');
  async function readOptional(path: string) {
    current();
    let state;
    try { state = await lstat(path); }
    catch (cause) { if ((cause as NodeJS.ErrnoException | undefined)?.code === 'ENOENT') return undefined; throw cause; }
    if (!state.isFile() || state.isSymbolicLink() || (state.mode & 0o077) !== 0) {
      fail('LocalAccountInitializationExposed');
    }
    const wire = frame === undefined ? await readBoundedConfigurationUtf8(path, {maxBytes: maximum})
      : await readAccountOriginal(path, frame);
    current();
    return wire;
  }
  const syncDirectory = (path: string) => withOriginalFile(path,
    original => open(original, 'r'), original => original.sync());
  async function createOriginal(path: string, wire: string, parent: string) {
    current();
    if (frame === undefined && Buffer.byteLength(wire, 'utf8') > maximum) fail('LocalAccountInitializationLimit');
    if (frame !== undefined) {
      const bytes = BigInt(Buffer.byteLength(wire, 'utf8'));
      frame.prepare(0n, 128n + 3n * bytes);
    }
    try {
      await withOriginalFile(path, original => open(original, 'wx', 0o600), async handle => {
        current(); await handle.writeFile(wire, 'utf8'); await handle.sync(); current();
      });
    } catch (cause) {
      if ((cause as NodeJS.ErrnoException | undefined)?.code !== 'EEXIST') throw cause;
      if (await readOptional(path) !== wire) fail('LocalAccountInitializationConflict', cause);
    }
    await syncDirectory(parent); current();
  }
  const parse = (wire: string): unknown => {
    frame?.nativeJson(wire);
    try { return JSON.parse(wire); } catch (cause) { fail('LocalAccountInitializationInvalid', cause); }
  };
  const adopted = await readHostRootAccountAdoption(root, preparedOriginal);
  let intentWire = await readOptional(intentPath);
  if (intentWire === undefined) {
    if (adopted !== undefined) fail('LocalAccountAdoptedStateMissing');
    if (rootCreation !== 'new') fail('LocalAccountFirstInitializationUnavailable');
    // A pre-existing default-area file is not an authored selection or a
    // reason to overwrite operator material, even on this fresh Host root.
    try { await lstat(directory); fail('LocalAccountInitializationConflict'); }
    catch (cause) { if ((cause as NodeJS.ErrnoException | undefined)?.code !== 'ENOENT') throw cause; }
    frame?.record(BigInt(principal.length) + 256n, 16n, 3n);
    intentWire = canonicalJson({version: 'actql-local-account-initialization/0.1',
      record_id: randomUUID(), account_id: 'local-' + randomUUID(), principal});
    await createOriginal(intentPath, intentWire, root);
  }
  // The exact key and scalar checks below establish this persisted intent shape.
  const intent = parse(intentWire) as InitializationIntent;
  if (!exact(intent, ['version', 'record_id', 'account_id', 'principal']) ||
      intent.version !== 'actql-local-account-initialization/0.1' || intent.principal !== principal ||
      ![intent.record_id, intent.account_id].every(value => typeof value === 'string' &&
        value.length > 0 && value.length <= 128)) fail('LocalAccountInitializationInvalid');
  frame?.prepare(0n, 256n + 3n * BigInt(Buffer.byteLength(intentWire, 'utf8')));
  const initializationCid = bytesCid(Buffer.from(intentWire, 'utf8'));
  if (adopted !== undefined && (adopted.initialization_cid !== initializationCid ||
      adopted.account_id !== intent.account_id || adopted.record_id !== intent.record_id)) {
    fail('LocalAccountInitializationChanged');
  }
  if (adopted !== undefined && await readOptional(join(root, 'publication', 'store.json')) === undefined) {
    fail('LocalAccountAdoptedStateMissing');
  }
  let installation: Readonly<{moon: Runtime; subjects: Subjects; original: ReturnType<typeof prepareInstallation>}> | undefined;
  let adoption: Readonly<{store: Store; moon: Runtime; subjects: Subjects; result: Promise<Adoption<Authorization>>}> | undefined;
  let journalOriginals: Readonly<{store: Store; original: InstalledAccountOriginals}> | undefined;

  function prepareInstallation(moon: Runtime, subjects: Subjects) {
    return Promise.resolve().then(async () => {
      const initialFrame = frame;
      const materialFrame = construction?.begin();
      if (materialFrame !== undefined) frame = materialFrame;
      try {
      current();
      const {identity, configuration} = materializeStandardAccount(moon, intent.account_id, principal, subjects, parse, frame);
      const subjectCid = contentCid(subjects);
      frame?.record(BigInt(configuration.length) + 1024n, 48n, 6n);
      const configurationCid = contentCid(parse(configuration));
      const materialWire = canonicalJson({profile: identity, subjectCid, configuration,
        initializationCid, configurationCid});
      let material = await readOptional(materialPath);
      if (adopted === undefined) {
        if (material === undefined) {
          await mkdir(directory, {recursive: true, mode: 0o700}); current();
          await createOriginal(materialPath, materialWire, directory);
          material = materialWire;
          // This same first materialization may create its configuration.
          // A retained material record with a missing configuration does NOT
          // prove creation never happened, even before final adoption.
          if (await readOptional(configPath) === undefined) {
            await createOriginal(configPath, configuration, directory);
          }
        }
        await syncDirectory(root); current();
      }
      if (material === undefined) fail('LocalAccountAdoptedStateMissing');
      if (material !== materialWire) fail('LocalAccountInitializationChanged');
      const account = frame === undefined ? moon.executionAuthorizationAdmit(configuration) : frame.admit(moon, configuration);
      frame?.nativeJson(configuration);
      const original = JSON.parse(moon.executionAuthorizationAccountJson(account));
      if (original.state !== 'admitted' || original.account_id !== intent.account_id ||
          original.configuration_cid !== configurationCid) fail('LocalAccountInitializationChanged');
      const record = Object.freeze({record_id: intent.record_id, account_id: intent.account_id,
        configuration_cid: configurationCid, initialization_cid: initializationCid,
        subject_cid: subjectCid, profile: identity});
      const accountOriginals: InstalledAccountOriginals = Object.freeze({account,
        journalStartupKind: adopted === undefined ? 'fresh' : 'retained',
        accountOriginal: configuration, settingsOriginal: material});
      return Object.freeze({record, accountOriginals});
      } catch (cause) {materialFrame?.failure(cause); throw cause;}
      finally {
        materialFrame?.hold(); materialFrame?.finish(true);
        frame = initialFrame;
      }
    });
  }

  function installationFor(moon: Runtime, subjects: Subjects) {
    current();
    installation ??= Object.freeze({moon, subjects, original: prepareInstallation(moon, subjects)});
    if (installation.moon !== moon || installation.subjects !== subjects) {
      fail('LocalAccountInitializationChanged');
    }
    return installation.original;
  }

  const view = Object.freeze({
    async installationOriginals(moon: Runtime, subjects: Subjects): Promise<InstalledAccountOriginals> {
      const {accountOriginals} = await installationFor(moon, subjects);
      current();
      return accountOriginals;
    },
    journalInstallationOriginals(store: Store): InstalledAccountOriginals {
      current();
      if (journalOriginals?.store !== store) return fail('LocalAccountJournalOriginalUnavailable');
      observeOriginalLocalPublisherDatabase(store, preparedOriginal);
      return journalOriginals.original;
    },
    adopt(moon: Runtime, subjects: Subjects, store: Store) {
      if (adoption !== undefined) {
        if (adoption.store !== store || adoption.moon !== moon || adoption.subjects !== subjects) {
          fail('LocalAccountInitializationChanged');
        }
        return adoption.result;
      }
      const status = store.status;
      const assertStore = () => {
        current();
        if (typeof status !== 'function' || Reflect.apply(status, store, []).closed !== false) {
          fail('LocalAccountInitializationChanged');
        }
        observeOriginalLocalPublisherDatabase(store, preparedOriginal);
      };
      const result = Promise.resolve().then(async () => {
        assertStore();
        const {record, accountOriginals} = await installationFor(moon, subjects);
        assertStore();
        const initialFrame = frame;
        const adoptionFrame = construction?.begin();
        if (adoptionFrame !== undefined) frame = adoptionFrame;
        try {
          // Observe the live authorization file after preparing the immutable
          // installation. Its current permissions govern operation admission.
          const currentWire = await readOptional(configPath);
          if (currentWire === undefined) fail('LocalAccountAdoptedStateMissing');
          if (currentWire !== accountOriginals.accountOriginal) {
            const account = frame === undefined ? moon.executionAuthorizationAdmit(currentWire) : frame.admit(moon, currentWire);
            frame?.nativeJson(currentWire);
            const live = JSON.parse(moon.executionAuthorizationAccountJson(account));
            if (live.state !== 'admitted' || live.account_id !== intent.account_id) {
              fail('LocalAccountConfigurationRejected');
            }
          }
          assertStore();
          await adoptHostRootAccount(root, preparedOriginal, record);
          assertStore();
          journalOriginals = Object.freeze({store, original: accountOriginals});
          return Object.freeze({...operatorAuthorization, accountConfig: configPath,
            siteKey: subjects.controlConnection}) as Adoption<Authorization>;
        } catch (cause) {adoptionFrame?.failure(cause); throw cause;}
        finally {
          adoptionFrame?.hold(); adoptionFrame?.finish(true);
          frame = initialFrame;
        }
      });
      adoption = Object.freeze({store, moon, subjects, result});
      return result;
    },
  });
  originalJournalAccounts.set(view, Object.freeze({
    startupKind(owner: object): InstalledAccountOriginals['journalStartupKind'] {
      if (owner !== preparedOriginal) fail('LocalAccountJournalOriginalUnavailable');
      current();
      return adopted === undefined ? 'fresh' : 'retained';
    },
    account: view.journalInstallationOriginals,
  }));
  return view;
}
