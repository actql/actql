import {randomBytes} from 'node:crypto';
import {lstatSync, mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {checked} from '../host-common/runtime-result.mjs';
import {openNodeEvidenceKey} from './local-continuation-evidence.mjs';
import {prepareLocalPayloadArea} from '../connectors/local/site/root-payload-area.mjs';
import type {RootPayloadWriterRuntime} from '../connectors/local/site/root-filesystem-write.mjs';
import type {RootFileReaderRuntime} from '../connectors/local/site/root-filesystem.mjs';
import {prepareLocalPayloadReader} from '../connectors/local/site/root-payload-reader.mjs';
import {localSqliteFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {LocalSqliteFileIdentity} from '../store-local/local-sqlite-store.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership} from '../store-local/prepared-publication-store-ownership.mjs';
import {installNodeJournalAdoption, selectNodeRetainedStandardSourceSubject, type NodeValuesInstalledPolicy, type SelectedNodeJournalAdoption}
  from './client-values-journal-adoption.mjs';
import {openLocalSqliteStateDirectory} from '../store-local/local-sqlite-state-directory.mjs';
import {prepareOrdinaryValuesProjectSource, readOrdinaryValuesProjectSource, selectOrdinaryValuesStoreAuthority}
  from './ordinary-values-project-source.mjs';
import type {NodeValuesAccountSubject} from './client-values-journal-adoption.mjs';
import {openNodeValuesJournal, type NodeValuesJournal, type NodeValuesJournalStartupScope, type NodeValuesStateLoan}
  from './client-values-journal-bootstrap.mjs';
import type {prepareCanonicalStandardAccount}
  from './ordinary-local-account.mjs';

type AccountFrame = ReturnType<NonNullable<Parameters<typeof prepareCanonicalStandardAccount>[3]>['begin']>;
const accountFile = 'account.json';
const initializationFile = 'initialization.json';
const custodyBytes = 8192;
type ProjectSource = ReturnType<typeof readOrdinaryValuesProjectSource>;
type JournalAccount = Readonly<{account: ReturnType<typeof prepareCanonicalStandardAccount>['account'];
  journalStartupKind: 'fresh' | 'retained'}>;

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

export function openOrdinaryValuesState(root: string, native: unknown, publicationOwner: object,
    moon: RootPayloadWriterRuntime & RootFileReaderRuntime) {
  return openSelectedOrdinaryValuesState(root, native, publicationOwner, moon, 'retained');
}

export function openFreshOrdinaryValuesState(root: string, native: unknown, publicationOwner: object,
    moon: RootPayloadWriterRuntime & RootFileReaderRuntime, emptyState?: LocalSqliteFileIdentity) {
  return openSelectedOrdinaryValuesState(root, native, publicationOwner, moon, 'fresh', emptyState);
}

function openSelectedOrdinaryValuesState(root: string, native: unknown, publicationOwner: object,
  moon: RootPayloadWriterRuntime & RootFileReaderRuntime, kind: 'fresh' | 'retained', emptyState?: LocalSqliteFileIdentity) {
  assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
  const directory = join(root, localSqliteFormat.storeLocation.stateDirectory);
  let identity = emptyState;
  if (identity === undefined) {
    if (kind === 'fresh') mkdirSync(directory, {mode: 0o700});
    const directoryStat = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
    if (directoryStat?.isDirectory() !== true) return fail();
    identity = {device: directoryStat.dev, inode: directoryStat.ino};
  }
  const lease = openLocalSqliteStateDirectory(moon, native, root, identity);
  const fields = {kind, root, identity: lease.identity, assertCurrent: lease.assertCurrent};
  const checkpointDirectory = join(root, 'checkpoints');
  let project: ProjectSource | undefined;
  let selectedAccount: JournalAccount | undefined;
  let journal: NodeValuesJournal | undefined;
  let publicationDatabase: NodeValuesPublicationDatabase | undefined;
  function selectProject(original: JournalAccount, source: ProjectSource) {
    source.assertStoreCurrent();
    project = source;
    selectedAccount = original;
  }
  function openEvidenceKey(runtime: unknown, authorityCid: string, mode: 'fresh' | 'retained' | 'recovering') {
    if (journal === undefined) return fail();
    const {installation} = journal.publisherInstallation(runtime);
    return openNodeEvidenceKey(checkpointDirectory, authorityCid, {mode}, () => {
      publisher.assertOriginalStore();
    }, runtime, installation);
  }
  const publisher = Object.freeze({...fields,
    sourceCaptureDirectory: checkpointDirectory,
    prepareContentEvidenceKey(runtime: unknown, authorityCid: string, mode = kind): Promise<Uint8Array> {
      return openEvidenceKey(runtime, authorityCid, mode);
    },
    async finishContentEvidenceStartup(runtime: unknown, authorityCid: string): Promise<void> {
      if (journal === undefined) return fail();
      const plan = journal.planContentEvidenceStartup(true);
      (await openEvidenceKey(runtime, authorityCid, plan.mode)).fill(0);
      if (plan.complete) journal.completeContentEvidenceStartup();
    },
    prepareFreshProjectSource(moon: unknown, original: ReturnType<typeof prepareCanonicalStandardAccount>,
        subject: NodeValuesAccountSubject, observedAt: string, standardConnection?: string, frame?: AccountFrame) {
      if (this !== publisher || kind !== 'fresh' ||
          publicationDatabase !== undefined || project !== undefined) return fail();
      assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
      frame?.inputBytes(Buffer.byteLength(original.accountOriginal));
      const accountBody = Buffer.from(original.accountOriginal, 'utf8');
      const staged = prepareOrdinaryValuesProjectSource(moon, root, observedAt, original.account,
        accountBody, subject, standardConnection);
      const source = lease.withProjectSourceBootstrap(staged.write);
      selectProject({account: original.account, journalStartupKind: 'fresh'}, source);
    },
    readRetainedProjectSource(moon: Readonly<{executionAuthorizationAdmit(text: string): JournalAccount['account']}>,
        subject: NodeValuesAccountSubject, frame?: AccountFrame,
        retainedSourceAdoption?: Parameters<typeof selectNodeRetainedStandardSourceSubject>[2]) {
      if (this !== publisher || kind !== 'retained' ||
          publicationDatabase !== undefined || project !== undefined) return fail();
      assertOriginalPreparedLocalPublicationStoreOwnership(publicationOwner, join(root, 'publication'));
      const source = lease.withProjectSourceFiles(files =>
        readOrdinaryValuesProjectSource(moon, root, files, subject, true, undefined, frame?.inputBytes));
      frame?.decodedBytes(source.account.body.length);
      const accountText = new TextDecoder('utf-8', {fatal: true}).decode(source.account.body);
      const account = frame === undefined ? moon.executionAuthorizationAdmit(accountText) : frame.admit(moon, accountText);
      const original = Object.freeze({account, journalStartupKind: 'retained' as const});
      const standard = retainedSourceAdoption === undefined ? undefined :
        selectNodeRetainedStandardSourceSubject(moon, original.account, retainedSourceAdoption);
      if (standard === undefined) {
        selectProject(original, source);
        return false;
      }
      if (source.account.body.byteLength > standard.fileByteLimit(accountFile)) return fail();
      selectProject(original, Object.freeze({...source,
        policyFiles: Object.freeze({...source.policyFiles, subject: standard})}));
      return true;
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
      return prepareLocalPayloadArea(moon, native, join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory),
        managed, name, assertCurrent);
    },
    preparePayloadReader(assertCurrent: () => undefined, transaction?: true) {
      if (this !== publisher || project === undefined || publicationDatabase === undefined) return fail();
      const store = publicationDatabase.store;
      if (transaction === true) store.assertTransactionCurrent();
      return prepareLocalPayloadReader(moon, native, join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory),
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
        project.policyFiles,
        requireInstalledPolicy);
      return journal;
    },
    openRetainedPublicationJournal(moon: unknown, recipe: JournalRecipe): NodeValuesJournal {
      if (kind !== 'retained' || journal !== undefined || project === undefined ||
          selectedAccount?.journalStartupKind !== 'retained') return fail();
      // Connector publication verifies the physical installation and its
      // retained Account and settings. Run policy is selected by Host startup.
      journal = openOrdinaryValuesJournal(moon, root, publicationOwner, state, project, selectedAccount, recipe);
      journal.planContentEvidenceStartup(false);
      return journal;
    },
    close: lease.close,
  });
}

function openOrdinaryValuesJournal(
  moon: unknown, root: string, publicationOwner: object, state: NodeValuesStateLoan, project: ProjectSource,
  original: JournalAccount, recipe: JournalRecipe, policyFiles?: ProjectSource['policyFiles'],
  requireInstalledPolicy?: RequireInstalledPolicy,
): NodeValuesJournal {
  const kind = original.journalStartupKind;
  const {installationRows} = project;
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
