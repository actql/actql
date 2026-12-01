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
import {installNodeJournalAdoption, type SelectedNodeJournalAdoption} from './client-values-journal-adoption.mjs';
import {openLocalSqliteStateDirectory} from '../store-local/local-sqlite-state-directory.mjs';
import {prepareOrdinaryValuesProjectSource, readOrdinaryValuesProjectSource} from './ordinary-values-project-source.mjs';
import {openNodeValuesJournal, type NodeValuesJournal, type NodeValuesJournalStartupScope, type NodeValuesStateLoan}
  from './client-values-journal-bootstrap.mjs';
import {observeOrdinaryJournalAccount, observeOrdinaryJournalStartup,
  type InstalledAccountOriginals, type prepareOrdinaryLocalAccount}
  from './ordinary-local-account.mjs';

const accountFile = 'account.json';
const initializationFile = 'initialization.json';
const custodyBytes = 8192;
const accountBytes = 1048576;
type ProjectSource = ReturnType<typeof readOrdinaryValuesProjectSource>;
type RetainedAdoption = ReturnType<typeof selectOrdinaryValuesJournalAdoption<'retained'>>;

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
  moon: unknown, original: InstalledAccountOriginals, kind: Kind,
  file: LocalSqliteFileIdentity, scope: NodeValuesJournalStartupScope, project?: ProjectSource,
): SelectedNodeJournalAdoption<Kind> {
  const {stateIdentity, statePath, databaseSize, files} = scope;
  const fresh = kind === 'fresh';
  const size = Buffer.byteLength(original.accountOriginal, 'utf8');
  if (size === 0 || size > accountBytes) return fail();
  const accountBody = Buffer.from(original.accountOriginal, 'utf8');
  const account = fresh ? files.create(accountFile, accountBody) : files.read(accountFile, size);
  if (!account.body.equals(accountBody) || (project !== undefined && !project.account.body.equals(account.body))) return fail();
  const retained = fresh ? undefined : files.read(initializationFile, custodyBytes).body;
  const nonce = retained === undefined ? randomBytes(32).toString('hex') : readInitializationNonce(retained);

  const adopted = installNodeJournalAdoption(moon);
  const installation = adopted.installation({
    account: original.account, accountOriginal: account.body,
    settingsOriginal: project?.manifest ?? Buffer.from(original.settingsOriginal, 'utf8'), nonce,
    stateName: localSqliteFormat.storeLocation.stateDirectory,
    parent: files.parentIdentity(), state: stateIdentity,
    sourceRoot: project?.source.identity ?? stateIdentity, sourcePath: project?.source.path ?? statePath,
    sourceFile: accountFile, source: project?.account.identity ?? account.identity,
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

export function openOrdinaryValuesState(root: string, native: unknown,
  publicationOwner: object, account: AccountPreparation) {
  const kind = observeOrdinaryJournalStartup(account, publicationOwner);
  const directory = join(root, localSqliteFormat.storeLocation.stateDirectory);
  if (kind === 'fresh') mkdirSync(directory, {mode: 0o700});
  const state = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
  if (state?.isDirectory() !== true) return fail();
  const lease = openLocalSqliteStateDirectory(native, root, {device: state.dev, inode: state.ino});
  const fields = {kind, root, identity: lease.identity, assertCurrent: lease.assertCurrent};
  let project: ProjectSource | undefined;
  let retainedAdoption: RetainedAdoption | undefined;
  const readInstallationRoot = () => lease.withStartupFiles(false, files => files.parentIdentity());
  const publication = prepareNodeValuesPublicationDatabase(root, kind, readInstallationRoot, () => {
    assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
    lease.assertCurrent();
  }, () => project?.results.identity);
  let publicationDatabase: ReturnType<typeof publication.open> | undefined;
  // The Publisher gets the same lease and one separately owned physical
  // database. The Journal's private startup-files loan stays separate.
  const publisher = Object.freeze({...fields,
    prepareProjectSource(moon: unknown, original: InstalledAccountOriginals, principal: string,
        connection: string, observedAt: string) {
      if (this !== publisher || original.journalStartupKind !== kind ||
          publicationDatabase !== undefined || project !== undefined) return fail();
      assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
      const account = Buffer.from(original.accountOriginal, 'utf8');
      if (kind === 'fresh') {
        const staged = prepareOrdinaryValuesProjectSource(moon, root, observedAt, original.account,
          account, principal, connection);
        project = lease.withProjectSourceBootstrap(staged.write);
      } else {
        project = lease.withProjectSourceFiles(files =>
          readOrdinaryValuesProjectSource(moon, root, files, account, principal, connection));
        // Existing adopted source and state originals must match before either
        // canonical SQLite handle acquires write access.
        const location = localSqliteFormat.storeLocation;
        const file = lstatSync(join(directory, location.journalDatabaseFile), {bigint: true, throwIfNoEntry: false});
        if (file?.isFile() !== true) return fail();
        retainedAdoption = lease.withStartupFiles(false, files =>
          selectOrdinaryValuesJournalAdoption(moon, original, 'retained', {device: file.dev, inode: file.ino},
            {statePath: directory, stateIdentity: lease.identity, databaseSize: file.size, files}, project));
      }
      return project.authorityCid;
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
    preparePayloadReader(assertCurrent: () => undefined) {
      if (this !== publisher || publicationDatabase === undefined) return fail();
      const database = publicationDatabase;
      const physical = database.observePhysical();
      return prepareLocalPayloadReader(native, join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory),
        physical.managedRoot, () => {
          if (assertCurrent() !== undefined || database.observePhysical() !== physical) return fail();
          return undefined;
        });
    },
  });
  const journal: NodeValuesStateLoan = Object.freeze({...fields, withStartupFiles: lease.withStartupFiles});
  return Object.freeze({account, kind, publisher, journal,
    projectSource: () => project,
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
  assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
  observeOriginalLocalPublisherDatabase(publisher, publicationOwner);
  const original = observeOrdinaryJournalAccount(account, publisher);
  // Actual Account adoption includes a pending intent left by pre-publication.
  const kind = original.journalStartupKind;
  if (state.account !== account || state.kind !== kind || state.publisher.root !== root) return fail();
  state.journal.assertCurrent();
  const location = localSqliteFormat.storeLocation;
  const directory = join(root, location.stateDirectory);
  const project = state.projectSource();
  const installationRows = project?.installationRows;
  const policyFiles = project?.policyFiles;
  if (kind === 'fresh') {
    return openNodeValuesJournal({kind, root, state: state.journal, installationRows, policyFiles,
      selectAdoption: (file, scope) => selectOrdinaryValuesJournalAdoption(moon, original, kind, file, scope, project)},
    recipe, publicationOwner, moon);
  }
  const retained = lstatSync(join(directory, location.journalDatabaseFile), {bigint: true, throwIfNoEntry: false});
  if (retained?.isFile() !== true) return fail();
  if (project !== undefined && state.retainedAdoption() === undefined) return fail();
  return openNodeValuesJournal({kind, root, state: state.journal, installationRows, policyFiles, file: {device: retained.dev, inode: retained.ino},
    selectAdoption: (file, scope) => selectOrdinaryValuesJournalAdoption(moon, original, kind, file, scope, project)},
    recipe, publicationOwner, moon);
}
