import {randomBytes} from 'node:crypto';
import {lstatSync, mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {checked} from '../host-common/runtime-result.mjs';
import {prepareLocalPayloadArea} from '../connectors/local/site/root-payload-area.mjs';
import {prepareLocalPayloadReader} from '../connectors/local/site/root-payload-reader.mjs';
import {localSqliteFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {LocalSqliteFileIdentity} from '../store-local/local-sqlite-store.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership} from '../store-local/publication-store.mjs';
import {installNodeJournalAdoption, type NodeValuesInstalledPolicy, type SelectedNodeJournalAdoption}
  from './client-values-journal-adoption.mjs';
import {openLocalSqliteStateDirectory} from '../store-local/local-sqlite-state-directory.mjs';
import {prepareOrdinaryValuesProjectSource, readOrdinaryValuesProjectSource, selectOrdinaryValuesStoreAuthority}
  from './ordinary-values-project-source.mjs';
import type {NodeValuesBootstrapSubject} from './ordinary-values-project-source.mjs';
import type {NodeValuesAccountSubject} from './client-values-journal-adoption.mjs';
import {openNodeValuesJournal, type NodeValuesJournal, type NodeValuesJournalStartupScope, type NodeValuesStateLoan}
  from './client-values-journal-bootstrap.mjs';
import type {InstalledAccountOriginals, prepareCanonicalStandardAccount}
  from './ordinary-local-account.mjs';

const accountFile = 'account.json';
const initializationFile = 'initialization.json';
const custodyBytes = 8192;
type ProjectSource = ReturnType<typeof readOrdinaryValuesProjectSource>;
type JournalAccount = Pick<InstalledAccountOriginals, 'account' | 'journalStartupKind'>;

function fail(): never {
  throw Object.assign(new Error('LocalAccountJournalOriginalChanged'), {code: 'LocalAccountJournalOriginalChanged'});
}

function readInitializationNonce(initialization: Buffer): string {
  let record: unknown;
  try {record = JSON.parse(initialization.toString('utf8')) as unknown;}
  catch {return fail();}
  const nonce = Object.getOwnPropertyDescriptor(record ?? {}, 'nonce')?.value;
  if (typeof nonce !== 'string') return fail();
  return nonce;
}

export function selectOrdinaryValuesJournalAdoption<Kind extends 'fresh' | 'retained'>(
  moon: unknown, original: JournalAccount, kind: Kind,
  file: LocalSqliteFileIdentity, scope: NodeValuesJournalStartupScope, project: ProjectSource,
): SelectedNodeJournalAdoption<Kind> {
  const {stateIdentity, databaseSize, files} = scope;
  const fresh = kind === 'fresh';
  const accountBody = project.account.body;
  const size = accountBody.byteLength;
  const account = fresh ? files.create(accountFile, accountBody) : files.read(accountFile, size);
  if (!account.body.equals(accountBody)) return fail();
  const retained = fresh ? undefined : files.read(initializationFile, custodyBytes).body;
  const nonce = retained === undefined ? randomBytes(32).toString('hex') : readInitializationNonce(retained);

  const adopted = installNodeJournalAdoption(moon);
  const installation = adopted.installation({
    account: original.account, accountOriginal: account.body,
    settings: project.settings, nonce,
    stateName: localSqliteFormat.storeLocation.stateDirectory,
    parent: files.parentIdentity(), state: stateIdentity,
    sourceRoot: project.source.identity, sourcePath: project.source.path,
    sourceFile: accountFile, source: project.account.identity,
  }, expected => retained ?? files.create(initializationFile, expected).body);

  return adopted.adoption(installation, kind, stateIdentity, account.identity, {...file, size: databaseSize},
    (expectedConfiguration, expectedJournal) => {
      if (fresh) {
        const configuration = files.create('configuration-custody.json', expectedConfiguration).body;
        const journal = files.create('journal-custody.json', expectedJournal).body;
        files.create('journal-initializing.json', journal);
        return {kind: 'fresh', configuration, journal};
      }
      return {kind: 'retained',
        configuration: files.read('configuration-custody.json', custodyBytes).body,
        journal: files.read('journal-custody.json', custodyBytes).body,
        marker: files.read('journal-initializing.json', custodyBytes).body,
      };
    });
}

type JournalRecipe = Parameters<typeof openNodeValuesJournal>[1];
type RequireInstalledPolicy = (policy: NodeValuesInstalledPolicy) => undefined;
type PhysicalObservation = Readonly<{
  installationRoot: LocalSqliteFileIdentity;
  managedRoot: LocalSqliteFileIdentity;
  database: LocalSqliteFileIdentity;
}>;
export type NodeValuesPublicationDatabase = Readonly<{
  store: NodeValuesJournal['store'];
  observePhysical(): PhysicalObservation;
  observeTransactionPhysical(): PhysicalObservation;
}>;

export function openOrdinaryValuesState(root: string, native: unknown, publicationOwner: object) {
  return openSelectedOrdinaryValuesState(root, native, publicationOwner, 'retained');
}

export function openFreshOrdinaryValuesState(root: string, native: unknown, publicationOwner: object) {
  return openSelectedOrdinaryValuesState(root, native, publicationOwner, 'fresh');
}

function openSelectedOrdinaryValuesState(root: string, native: unknown, publicationOwner: object,
  kind: 'fresh' | 'retained') {
  assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
  const directory = join(root, localSqliteFormat.storeLocation.stateDirectory);
  if (kind === 'fresh') mkdirSync(directory, {mode: 0o700});
  const directoryStat = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
  if (directoryStat?.isDirectory() !== true) return fail();
  const lease = openLocalSqliteStateDirectory(native, root, {device: directoryStat.dev, inode: directoryStat.ino});
  const fields = {kind, root, identity: lease.identity, assertCurrent: lease.assertCurrent};
  let project: ProjectSource | undefined;
  let selectedAccount: JournalAccount | undefined;
  let journal: NodeValuesJournal | undefined;
  let publicationDatabase: NodeValuesPublicationDatabase | undefined;
  function selectProject(original: JournalAccount, source: ProjectSource) {
    source.assertStoreCurrent();
    project = source;
    selectedAccount = original;
  }
  const publisher = Object.freeze({...fields,
    prepareContentEvidenceKey(runtime: unknown, authorityCid: string): Uint8Array {
      if (journal === undefined) return fail();
      const moon = runtime as Readonly<{clientInstallNodeContentEvidenceKey(
        installation: object, root: string, authorityCid: string, startup: 'fresh' | 'retained'): unknown}>;
      const {installation} = journal.publisherInstallation(runtime);
      return checked(moon.clientInstallNodeContentEvidenceKey(installation, root, authorityCid, kind)) as Uint8Array;
    },
    prepareFreshProjectSource(moon: unknown, original: ReturnType<typeof prepareCanonicalStandardAccount>,
        subject: NodeValuesBootstrapSubject, observedAt: string) {
      if (this !== publisher || kind !== 'fresh' ||
          publicationDatabase !== undefined || project !== undefined) return fail();
      assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
      const accountBody = Buffer.from(original.accountOriginal, 'utf8');
      const staged = prepareOrdinaryValuesProjectSource(moon, root, observedAt, original.account,
        accountBody, subject);
      const source = lease.withProjectSourceBootstrap(files => {
        const selected = staged.write(files);
        if (subject.profile === 'standard') {
          const currentAccount = files.createCurrentAccount(accountBody);
          if (!currentAccount.body.equals(selected.account.body) ||
              (currentAccount.identity.device === selected.account.identity.device &&
               currentAccount.identity.inode === selected.account.identity.inode)) return fail();
        }
        return selected;
      });
      selectProject({account: original.account, journalStartupKind: 'fresh'}, source);
    },
    readRetainedProjectSource(moon: Readonly<{executionAuthorizationAdmit(text: string): JournalAccount['account']}>,
        subject: NodeValuesAccountSubject) {
      if (this !== publisher || kind !== 'retained' ||
          publicationDatabase !== undefined || project !== undefined) return fail();
      assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
      const source = lease.withProjectSourceFiles(files =>
        readOrdinaryValuesProjectSource(moon, root, files, subject, true));
      const accountText = new TextDecoder('utf-8', {fatal: true}).decode(source.account.body);
      const original = Object.freeze({account: moon.executionAuthorizationAdmit(accountText),
        journalStartupKind: 'retained' as const});
      selectProject(original, source);
    },
    assertOriginalStore() {
      if (this !== publisher || project === undefined) return fail();
      lease.assertCurrent();
      project.assertStoreCurrent();
    },
    selectStoreAuthority(moon: unknown, principal: string) {
      if (this !== publisher || project === undefined || publicationDatabase !== undefined) return fail();
      publisher.assertOriginalStore();
      return selectOrdinaryValuesStoreAuthority(moon, project, principal);
    },
    borrowDatabase(): NodeValuesPublicationDatabase {
      if (this !== publisher || journal === undefined || project === undefined || publicationDatabase !== undefined) return fail();
      publisher.assertOriginalStore();
      const store = journal.store;
      const observation = Object.freeze({
        installationRoot: lease.withStartupFiles(false, files => files.parentIdentity()),
        managedRoot: project.results.identity,
        database: journal.observePhysical(),
      });
      const observePhysical = journal.observePhysical;
      publicationDatabase = Object.freeze({store, observePhysical() {
        observePhysical();
        return observation;
      }, observeTransactionPhysical() {
        store.assertTransactionCurrent();
        return observation;
      }});
      return publicationDatabase;
    },
    preparePayloadArea(name: string, managed: LocalSqliteFileIdentity, assertCurrent: () => undefined) {
      if (this !== publisher || publicationDatabase === undefined) return fail();
      return prepareLocalPayloadArea(native, join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory),
        managed, name, assertCurrent);
    },
    preparePayloadReader(assertCurrent: () => undefined, transaction?: true) {
      if (this !== publisher || project === undefined || publicationDatabase === undefined) return fail();
      const store = publicationDatabase.store;
      if (transaction === true) store.assertTransactionCurrent();
      return prepareLocalPayloadReader(native, join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory),
        project.results.identity, transaction === true ? () => {
          assertCurrent();
          return store.assertTransactionCurrent();
        } : assertCurrent);
    },
  });
  const state: NodeValuesStateLoan = Object.freeze({...fields, withStartupFiles: lease.withStartupFiles});
  return Object.freeze({kind, publisher,
    openJournal(moon: unknown, recipe: JournalRecipe, requireInstalledPolicy?: RequireInstalledPolicy): NodeValuesJournal {
      if (journal !== undefined || project === undefined || selectedAccount?.journalStartupKind !== kind) return fail();
      journal = openOrdinaryValuesJournal(moon, root, publicationOwner, state, project, selectedAccount, recipe,
        requireInstalledPolicy);
      return journal;
    },
    close: lease.close,
  });
}

function openOrdinaryValuesJournal(
  moon: unknown, root: string, publicationOwner: object, state: NodeValuesStateLoan, project: ProjectSource,
  original: JournalAccount, recipe: JournalRecipe, requireInstalledPolicy?: RequireInstalledPolicy,
): NodeValuesJournal {
  const kind = original.journalStartupKind;
  const {installationRows, policyFiles} = project;
  if (kind === 'fresh') {
    return openNodeValuesJournal({kind, root, state, installationRows, policyFiles,
      selectAdoption: (file, scope) => selectOrdinaryValuesJournalAdoption(moon, original, kind, file, scope, project)},
    recipe, publicationOwner, moon);
  }
  const location = localSqliteFormat.storeLocation;
  const retained = lstatSync(join(root, location.stateDirectory, location.journalDatabaseFile),
    {bigint: true, throwIfNoEntry: false});
  if (retained?.isFile() !== true) return fail();
  return openNodeValuesJournal({
    kind, root, state, installationRows, policyFiles,
    file: {device: retained.dev, inode: retained.ino},
    selectAdoption: (file, scope) => selectOrdinaryValuesJournalAdoption(moon, original, kind, file, scope, project),
    requireInstalledPolicy,
  }, recipe, publicationOwner, moon);
}
