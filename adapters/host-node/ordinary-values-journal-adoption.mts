import {randomBytes} from 'node:crypto';
import {lstatSync, mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {prepareLocalPayloadArea} from '../connectors/local/site/root-payload-area.mjs';
import {prepareLocalPayloadReader} from '../connectors/local/site/root-payload-reader.mjs';
import {localSqliteFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {LocalSqliteFileIdentity} from '../store-local/local-sqlite-store.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership, observeOriginalLocalPublisherDatabase}
  from '../store-local/publication-store.mjs';
import {prepareNodeValuesPublicationDatabase} from './client-values-publication-bootstrap.mjs';
import {installNodeJournalAdoption, type NodeValuesInstalledPolicy, type SelectedNodeJournalAdoption}
  from './client-values-journal-adoption.mjs';
import {openLocalSqliteStateDirectory} from '../store-local/local-sqlite-state-directory.mjs';
import {prepareOrdinaryValuesProjectSource, readOrdinaryValuesProjectSource, selectOrdinaryValuesStoreAuthority}
  from './ordinary-values-project-source.mjs';
import {openNodeValuesJournal, type NodeValuesJournal, type NodeValuesJournalStartupScope, type NodeValuesStateLoan}
  from './client-values-journal-bootstrap.mjs';
import {observeOrdinaryJournalAccount, observeOrdinaryJournalStartup,
  type InstalledAccountOriginals, type prepareOrdinaryLocalAccount, type prepareCanonicalStandardAccount}
  from './ordinary-local-account.mjs';

const accountFile = 'account.json';
const initializationFile = 'initialization.json';
const custodyBytes = 8192;
type ProjectSource = ReturnType<typeof readOrdinaryValuesProjectSource>;
type RetainedAdoption = ReturnType<typeof selectOrdinaryValuesJournalAdoption<'retained'>>;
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

type AccountPreparation = NonNullable<Awaited<ReturnType<typeof prepareOrdinaryLocalAccount>>>;
type Publisher = Parameters<AccountPreparation['journalInstallationOriginals']>[0];
type JournalRecipe = Parameters<typeof openNodeValuesJournal>[1];
type RequireInstalledPolicy = (policy: NodeValuesInstalledPolicy) => undefined;

export function openOrdinaryValuesState(root: string, native: unknown,
  publicationOwner: object, account?: AccountPreparation) {
  const kind = account === undefined ? 'retained' : observeOrdinaryJournalStartup(account, publicationOwner);
  return openSelectedOrdinaryValuesState(root, native, publicationOwner, kind, account);
}

export function openFreshOrdinaryValuesState(root: string, native: unknown, publicationOwner: object) {
  return openSelectedOrdinaryValuesState(root, native, publicationOwner, 'fresh');
}

function openSelectedOrdinaryValuesState(root: string, native: unknown, publicationOwner: object,
  kind: 'fresh' | 'retained', account?: AccountPreparation) {
  assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
  const directory = join(root, localSqliteFormat.storeLocation.stateDirectory);
  if (kind === 'fresh') mkdirSync(directory, {mode: 0o700});
  const state = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
  if (state?.isDirectory() !== true) return fail();
  const lease = openLocalSqliteStateDirectory(native, root, {device: state.dev, inode: state.ino});
  const fields = {kind, root, identity: lease.identity, assertCurrent: lease.assertCurrent};
  let project: ProjectSource | undefined;
  let selectedAccount: JournalAccount | undefined;
  let retainedAdoption: RetainedAdoption | undefined;
  const readInstallationRoot = () => lease.withStartupFiles(false, files => files.parentIdentity());
  const publication = prepareNodeValuesPublicationDatabase(root, kind, readInstallationRoot, () => {
    assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
    lease.assertCurrent();
  }, () => project?.results.identity ?? fail());
  let publicationDatabase: ReturnType<typeof publication.open> | undefined;
  function selectProject(moon: unknown, original: JournalAccount, source: ProjectSource) {
    source.assertStoreCurrent();
    if (kind === 'retained') {
      const file = lstatSync(join(directory, localSqliteFormat.storeLocation.journalDatabaseFile),
        {bigint: true, throwIfNoEntry: false});
      if (file?.isFile() !== true) return fail();
      retainedAdoption = lease.withStartupFiles(false, files =>
        selectOrdinaryValuesJournalAdoption(moon, original, 'retained', {device: file.dev, inode: file.ino},
          {stateIdentity: lease.identity, databaseSize: file.size, files}, source));
    }
    project = source;
    selectedAccount = original;
  }
  // The Publisher gets the same lease and one separately owned physical
  // database. The Journal's private startup-files loan stays separate.
  const publisher = Object.freeze({...fields,
    prepareProjectSource(moon: unknown, original: InstalledAccountOriginals, principal: string,
        connection: string, observedAt: string) {
      if (this !== publisher || account === undefined || original.journalStartupKind !== kind ||
          publicationDatabase !== undefined || project !== undefined) return fail();
      assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
      const accountBody = Buffer.from(original.accountOriginal, 'utf8');
      let source: ProjectSource;
      if (kind === 'fresh') {
        const staged = prepareOrdinaryValuesProjectSource(moon, root, observedAt, original.account,
          accountBody, principal, connection);
        source = lease.withProjectSourceBootstrap(staged.write);
      } else {
        source = lease.withProjectSourceFiles(files =>
          readOrdinaryValuesProjectSource(moon, root, files, principal, true, connection, accountBody));
      }
      selectProject(moon, original, source);
    },
    prepareFreshProjectSource(moon: unknown, original: ReturnType<typeof prepareCanonicalStandardAccount>,
        principal: string, connection: string, observedAt: string) {
      if (this !== publisher || account !== undefined || kind !== 'fresh' ||
          publicationDatabase !== undefined || project !== undefined) return fail();
      assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
      const accountBody = Buffer.from(original.accountOriginal, 'utf8');
      const staged = prepareOrdinaryValuesProjectSource(moon, root, observedAt, original.account,
        accountBody, principal, connection);
      const source = lease.withProjectSourceBootstrap(files => {
        const selected = staged.write(files);
        const currentAccount = files.createCurrentAccount(accountBody);
        if (!currentAccount.body.equals(selected.account.body) ||
            (currentAccount.identity.device === selected.account.identity.device &&
             currentAccount.identity.inode === selected.account.identity.inode)) return fail();
        return selected;
      });
      selectProject(moon, {account: original.account, journalStartupKind: 'fresh'}, source);
    },
    readRetainedProjectSource(moon: Readonly<{executionAuthorizationAdmit(text: string): JournalAccount['account']}>,
        observedPrincipal: string) {
      if (this !== publisher || account !== undefined || kind !== 'retained' ||
          publicationDatabase !== undefined || project !== undefined) return fail();
      assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
      const source = lease.withProjectSourceFiles(files =>
        readOrdinaryValuesProjectSource(moon, root, files, observedPrincipal, true));
      const accountText = new TextDecoder('utf-8', {fatal: true}).decode(source.account.body);
      const original = Object.freeze({account: moon.executionAuthorizationAdmit(accountText),
        journalStartupKind: 'retained' as const});
      selectProject(moon, original, source);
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
    openDatabase(support: Parameters<typeof publication.open>[0]) {
      if (this !== publisher) return fail();
      const opened = publication.open(support);
      publicationDatabase = opened;
      return opened;
    },
    preparePayloadArea(name: string, managed: LocalSqliteFileIdentity, assertCurrent: () => undefined) {
      if (this !== publisher || publicationDatabase === undefined) return fail();
      return prepareLocalPayloadArea(native, join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory),
        managed, name, assertCurrent);
    },
    preparePayloadReader(assertCurrent: () => undefined, transaction?: true) {
      if (this !== publisher || publicationDatabase === undefined) return fail();
      const database = publicationDatabase;
      const observe = transaction === true ? database.observeTransactionPhysical : database.observePhysical;
      const physical = observe();
      // Streaming keeps the original payload descriptor. Its egress checks
      // the SQLite original in a fresh scope before offering bytes.
      return prepareLocalPayloadReader(native, join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory),
        physical.managedRoot, transaction === true ? () => {
          if (assertCurrent() !== undefined || observe() !== physical) return fail();
          return undefined;
        } : assertCurrent);
    },
  });
  const journal: NodeValuesStateLoan = Object.freeze({...fields, withStartupFiles: lease.withStartupFiles});
  return Object.freeze({account, kind, publisher, journal,
    projectSource: () => project,
    selectedAccount: () => selectedAccount,
    retainedAdoption(): SelectedNodeJournalAdoption<'retained'> | undefined {return retainedAdoption;},
    close() {
      if (publicationDatabase === undefined) publication.resumeFailedClose();
      if (publication.pending()) return false;
      return lease.close();
    },
  });
}

export function openAdoptedOrdinaryValuesJournal(
  moon: unknown, root: string, state: ReturnType<typeof openOrdinaryValuesState>,
  publisher: Publisher, publicationOwner: object, account: AccountPreparation, recipe: JournalRecipe,
): NodeValuesJournal {
  const original = observeAdoptedOrdinaryValuesAccount(state, publisher, publicationOwner, account);
  return openOrdinaryValuesJournal(moon, root, state, publicationOwner, original, recipe);
}

export function observeAdoptedOrdinaryValuesAccount(
  state: ReturnType<typeof openOrdinaryValuesState>,
  publisher: Publisher, publicationOwner: object, account: AccountPreparation,
) {
  observeOriginalLocalPublisherDatabase(publisher, publicationOwner);
  if (state.account !== account) return fail();
  const original = observeOrdinaryJournalAccount(account, publisher);
  if (state.selectedAccount() !== original) return fail();
  return original;
}

export function openFreshOrdinaryValuesJournal(
  moon: unknown, root: string, state: ReturnType<typeof openFreshOrdinaryValuesState>,
  publisher: Publisher, publicationOwner: object, recipe: JournalRecipe,
): NodeValuesJournal {
  observeOriginalLocalPublisherDatabase(publisher, publicationOwner);
  const original = state.selectedAccount();
  if (state.account !== undefined || state.kind !== 'fresh' || original?.journalStartupKind !== 'fresh') return fail();
  return openOrdinaryValuesJournal(moon, root, state, publicationOwner, original, recipe);
}

export function openRetainedOrdinaryValuesJournal(
  moon: unknown, root: string, state: ReturnType<typeof openOrdinaryValuesState>,
  publicationOwner: object, recipe: JournalRecipe, requireInstalledPolicy?: RequireInstalledPolicy,
): NodeValuesJournal {
  const original = state.selectedAccount();
  if (state.kind !== 'retained' || original?.journalStartupKind !== 'retained') return fail();
  return openOrdinaryValuesJournal(moon, root, state, publicationOwner, original, recipe, requireInstalledPolicy);
}

function openOrdinaryValuesJournal(
  moon: unknown, root: string, state: ReturnType<typeof openOrdinaryValuesState>,
  publicationOwner: object, original: JournalAccount, recipe: JournalRecipe,
  requireInstalledPolicy?: RequireInstalledPolicy,
): NodeValuesJournal {
  assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
  // Actual Account adoption includes a pending intent left by pre-publication.
  const kind = original.journalStartupKind;
  if (state.kind !== kind || state.publisher.root !== root) return fail();
  state.journal.assertCurrent();
  const location = localSqliteFormat.storeLocation;
  const directory = join(root, location.stateDirectory);
  const project = state.projectSource();
  if (project === undefined) return fail();
  const {installationRows, policyFiles} = project;
  if (kind === 'fresh') {
    return openNodeValuesJournal({kind, root, state: state.journal, installationRows, policyFiles,
      selectAdoption: (file, scope) => selectOrdinaryValuesJournalAdoption(moon, original, kind, file, scope, project)},
    recipe, publicationOwner, moon);
  }
  const retained = lstatSync(join(directory, location.journalDatabaseFile), {bigint: true, throwIfNoEntry: false});
  if (retained?.isFile() !== true || state.retainedAdoption() === undefined) return fail();
  return openNodeValuesJournal({
    kind, root, state: state.journal, installationRows, policyFiles,
    file: {device: retained.dev, inode: retained.ino},
    selectAdoption: (file, scope) => selectOrdinaryValuesJournalAdoption(moon, original, kind, file, scope, project),
    requireInstalledPolicy,
  },
    recipe, publicationOwner, moon);
}
