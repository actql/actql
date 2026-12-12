import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {lstatSync, opendirSync} from 'node:fs';
import {openClientRequestJournal, observeOriginalClientRequestJournalCustody} from './client-request-journal.mjs';
import {prepareCanonicalLocalPublicationOwnership, prepareLocalPublicationStoreOwnership,
  closePreparedLocalPublicationStoreOwnership, assertOriginalPreparedLocalPublicationStoreOwnership}
  from '../store-local/prepared-publication-store-ownership.mjs';
import {admitHostRootFormat, readHostRootAccountAdoption, rejectLegacyHostControlRoot} from './host-root-format.mjs';
import {preparePrivateEvidenceKeyInstallation} from './local-continuation-evidence.mjs';
import {openFreshOrdinaryValuesState, openOrdinaryValuesState} from './ordinary-values-journal-adoption.mjs';
import {prepareCanonicalStandardAccount, readUnadoptedStandardAccountId} from './ordinary-local-account.mjs';
import {openOrdinaryValuesPublisher} from './ordinary-values-publication-owner.mjs';
import {localProjectFilesystem} from './local-files-native.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import recipeModule from './host-journal-service-recipe.cjs';
import {observeInstalledAccountBinding} from './local-account-config.mjs';
import {admitFreshCanonicalHostRoot, canonicalHostEvidenceDirectory, noAccountOriginal,
  rejectCanonicalHostState, type CanonicalRootRoster} from './canonical-host-root.mjs';
import {selectNodeRetainedHttpsCheckpointSubject, selectNodeValuesAccountSubject,
  type NodeValuesInstalledPolicy} from './client-values-journal-adoption.mjs';

export type HostJournalOriginals = Readonly<{
  host: object;
  installation: object & Readonly<{root?: unknown}>;
  generation: unknown;
}>;
type Journal = ReturnType<typeof openClientRequestJournal>;
type ValuesJournal = ReturnType<ReturnType<typeof openOrdinaryValuesState>['openJournal']>;
type ValuesAuthorization = Readonly<{
  accountConfig?: string | null;
  accountConfiguration?: string | null;
  siteKey: string;
}>;
type ValuesSource = Readonly<{
  moon: Parameters<typeof prepareCanonicalStandardAccount>[0];
  principal: string;
  observedAt: string;
  rootRoster?: CanonicalRootRoster;
  localSource?: Readonly<{scope: string; sourceSubmission: boolean}>;
}> & (
  | Readonly<{profile: 'standard'; subjects: Parameters<typeof prepareCanonicalStandardAccount>[2]}>
  | Readonly<{profile: 'configured'; currentAuthorization: ValuesAuthorization; httpsScope?: string | undefined;
      retainedOtherTransportScope?: string;
      retainedSourceAdoption?: Readonly<{authorityScopeCid: string}>}>
  | Readonly<{profile: 'retained-checkpoints'; connection: string; httpsScope: string}>
);
type ValuesState = ReturnType<typeof openOrdinaryValuesState>;
type ValuesPublication = Awaited<ReturnType<typeof openOrdinaryValuesPublisher>>;
type ValuesInstallation = Readonly<{
  openPublisher(): Promise<ValuesPublication>;
  journal: ValuesJournal;
  policy: NodeValuesInstalledPolicy;
  authorityScopeCid: string;
  principal: string;
  connection: string;
  currentAuthorization: ValuesAuthorization;
  adoptedAuthorization: ValuesAuthorization;
  retainedStandardSourceAdopted: boolean;
}>;
type ValuesEpochOptions = Pick<NonNullable<Parameters<typeof openClientRequestJournal>[1]>,
  'submissionEpochNow' | 'submissionEpochTtlMs'>;
type RootAdmission = Awaited<ReturnType<typeof admitHostRootFormat>>;
type CanonicalRootAdmission = 'fresh' | 'retained';
type PublicationEvidence = NonNullable<Awaited<ReturnType<typeof preparePrivateEvidenceKeyInstallation>>>;
type CloseState = Readonly<{
  pending: boolean; journalPending: boolean; privateEvidencePending: boolean; ownershipPending: boolean;
}>;
type PendingObservation = Readonly<{pending?: unknown}> | null | undefined;
type OpenFailure = Readonly<{
  cleanupHandle?: Readonly<{status?: unknown; retry?: unknown}>;
  cleanupPending?: unknown;
  primaryFailure?: unknown;
  cleanupErrors?: unknown[];
}>;
type OrdinaryJournalView = Readonly<{
  assertCurrent(): undefined;
  close(): Promise<CloseState>;
  admitRootFormat(directory: string): Promise<RootAdmission>;
  prepareCanonicalRoot(roster?: CanonicalRootRoster): Promise<CanonicalRootAdmission>;
  openRetainedPublicationJournal(moon: Parameters<ValuesState['publisher']['readRetainedProjectSource']>[0],
    principal: string): Promise<void>;
  openRequestJournal(directory: string, options: object): Promise<Journal>;
  openCanonicalValuesInstallation(options: unknown, source: ValuesSource,
    epochOptions?: ValuesEpochOptions,
    accountConstruction?: Parameters<typeof prepareCanonicalStandardAccount>[3]): Promise<ValuesInstallation>;
  closeValuesJournal(): Promise<Readonly<{pending: boolean}>>;
  publicationOwnership(): object;
  assertInitializationCurrent(): undefined;
  preparePublicationEvidence(runtime: unknown, storeAuthorityCid: string): Promise<void>;
  takePublicationEvidence(storeAuthorityCid: string): PublicationEvidence | undefined;
  privateEvidenceInitializationOwnership(): object;
  privateEvidenceRootAdmission(): RootAdmission | undefined;
  retainPrivateEvidenceInitialization(duty: object): undefined;
}>;
const installations = new WeakMap<object, Readonly<{
  originals: HostJournalOriginals; view: OrdinaryJournalView;
}>>();

function emptyDirectory(path: string) {
  const entries = opendirSync(path, {bufferSize: 1});
  try {return entries.readSync() === null;}
  finally {entries.closeSync();}
}

function valuesPolicy(journal: ValuesJournal, moon: unknown) {
  return journal.withPublisherInstallation(moon, (_, policy) => {
    return policy ?? noAccountOriginal();
  });
}

export function ordinaryHostJournalInstallation(originals: HostJournalOriginals): OrdinaryJournalView {
  const held = installations.get(originals.host);
  if (held === undefined || held.originals.installation !== originals.installation ||
      held.originals.generation !== originals.generation) throw new TypeError('ForeignInstalledHostJournal');
  held.view.assertCurrent(); return held.view;
}

// The existing Host/Journal owner acquires ordinary platform resources here.
// No preload, process-once slot or closure/allocator ancestry is required.
// Limits restrict controlled SQL, records and work; they are not an RSS lease.
export function prepareOrdinaryHostJournal(originals: HostJournalOriginals, assertStartupCurrent?: () => void): OrdinaryJournalView {
  if (installations.has(originals.host)) throw new TypeError('InstalledHostJournalAlreadyPrepared');
  const installation = originals.installation;
  const suppliedRoot = installation.root;
  if (typeof suppliedRoot !== 'string' || suppliedRoot.length === 0) throw new TypeError('InvalidInstalledHostRoot');
  const root = suppliedRoot;
  const recipe = recipeModule.declareHostJournalServiceRecipe({ordinary: true});
  let closing = false, closed = false, openAttempted = false,
    ownership: object | undefined, journal: Journal | undefined;
  let selectedJournal: 'request' | 'values' | undefined;
  let journalClose: Journal['close'] | undefined, openingFailure: unknown,
    openingCleanup: OpenFailure['cleanupHandle'], openingStatus: unknown, openingRetry: unknown;
  let valuesJournal: ValuesJournal | undefined,
    valuesClose: ValuesJournal['close'] | undefined,
    valuesClosed = false;
  let ownershipForwarded = false, flight: Promise<CloseState> | undefined,
    openingFlight: Promise<Journal | ValuesJournal> | undefined, ownershipFlight: Promise<void> | undefined;
  let physicalCloseFlight: Promise<Readonly<{pending: boolean}>> | undefined;
  let valuesState: ValuesState | undefined, valuesStateAttempted = false, valuesStateUnknown = false;
  let valuesPublisherFlight: Promise<ValuesPublication> | undefined, valuesPublisher: ValuesPublication | undefined;
  let canonicalRootFlight: Promise<CanonicalRootAdmission> | undefined;
  let prepublishedRoot = false;
  let emptyState: Parameters<typeof openFreshOrdinaryValuesState>[3];
  let valuesInstallationFlight: Promise<ValuesInstallation> | undefined;
  let privateEvidenceInitialization: object | undefined, privateEvidenceStatus: (() => unknown) | undefined;
  let publicationEvidence: PublicationEvidence | undefined;
  let publicationEvidenceAuthority: string | undefined;
  let publicationEvidenceFlight: Promise<void> | undefined;
  let rootFormatAdmission: RootAdmission | undefined;
  let rootFormatAttempted = false;
  const current = (): undefined => {
    if (closing || closed || originals.installation !== installation || installation.root !== root) {
      throw Object.assign(new Error('HostJournalPreparationUnavailable'), {code: 'HostJournalPreparationUnavailable'});
    }
    assertStartupCurrent?.();
  };
  function nativePending() {
    if (valuesJournal !== undefined) return !valuesClosed;
    if (journal !== undefined) {
      const value = observeOriginalClientRequestJournalCustody(journal);
      return value.databaseClosed !== true || value.observationDatabaseClosed !== true;
    }
    if (!openAttempted && openingFailure === undefined) return false;
    if (openingFailure === undefined) return true;
    if (openingCleanup === undefined) {
      openingCleanup = (openingFailure as OpenFailure).cleanupHandle;
      if (openingCleanup === undefined) return (openingFailure as OpenFailure).cleanupPending === true;
      openingStatus = openingCleanup.status; openingRetry = openingCleanup.retry;
    }
    if (typeof openingStatus !== 'function') return true;
    const result: PendingObservation = Reflect.apply(openingStatus, openingCleanup, []);
    return result?.pending !== false;
  }
  function privateEvidencePending() {
    if (privateEvidenceInitialization === undefined) return false;
    try {
      const value = Reflect.apply(privateEvidenceStatus!, privateEvidenceInitialization, []);
      const field = value !== null && typeof value === 'object'
        ? Object.getOwnPropertyDescriptor(value, 'pending') : undefined;
      return field === undefined || !Object.hasOwn(field, 'value') || field.value !== false;
    } catch {return true;}
  }
  const dependency = Object.freeze({status() {
    if (nativePending() || privateEvidencePending() || valuesStateUnknown) return Object.freeze({pending: true});
    // The live Publisher calls release only after closing its physical DB.
    // Parent release does so before adoption, or after the same failed
    // Publisher's cleanup has returned. The Journal is already closed above.
    if (valuesState !== undefined) {
      if (valuesState.close() !== true) return Object.freeze({pending: true});
      valuesState = undefined;
    }
    return Object.freeze({pending: false});
  }});
  function retainOwnership(selection: 'legacy-format' | 'canonical') {
    if (ownershipFlight !== undefined) return ownershipFlight;
    ownershipFlight = Promise.resolve().then(async () => {
      try {
        const prepare = selection === 'canonical'
          ? prepareCanonicalLocalPublicationOwnership : prepareLocalPublicationStoreOwnership;
        ownership = await prepare(join(root, 'publication'), recipe.ownershipBounds, dependency);
        current();
        if (selection === 'legacy-format') rejectCanonicalHostState(root);
      } catch (cause) {openingFailure = cause; throw cause;}
    });
    return ownershipFlight;
  }
  const status = () => Object.freeze({pending: !closed, journalPending: nativePending(),
    privateEvidencePending: privateEvidencePending(), ownershipPending: ownership !== undefined});
  function closeInstalledValuesJournal(): undefined {
    if (valuesClosed) return undefined;
    if (valuesJournal === undefined || typeof valuesClose !== 'function') {
      throw new TypeError('InstalledHostJournalCleanupPending');
    }
    const observation = Reflect.apply(valuesClose, valuesJournal, []);
    if (observation !== undefined) throw new TypeError('InstalledHostJournalCleanupPending');
    valuesClosed = true;
    return undefined;
  }
  const physicalStatus = () => Object.freeze({pending: nativePending()});
  async function closePhysicalJournal() {
    if (physicalCloseFlight !== undefined) return physicalCloseFlight;
    const pending = Promise.resolve().then(async () => {
      const installation = valuesInstallationFlight ?? canonicalRootFlight;
      if (installation !== undefined) {try {await installation;} catch {}}
      if (openingFlight !== undefined) {try {await openingFlight;} catch {}}
      if (ownershipFlight !== undefined) {try {await ownershipFlight;} catch {}}
      // A legacy owner first captures an unobserved failed-open handle.
      // The Values cleanup handle itself is already the scoped retry.
      if ((selectedJournal === 'values' || journal !== undefined || openingCleanup !== undefined) && nativePending()) {
        if (valuesJournal !== undefined) {
          if (valuesPublisherFlight !== undefined) {try {await valuesPublisherFlight;} catch {}}
          await valuesPublisher?.returnDatabase();
          closeInstalledValuesJournal();
        }
        else if (journal !== undefined) {
          journalClose ??= journal.close;
          if (typeof journalClose !== 'function') return physicalStatus();
          Reflect.apply(journalClose, journal, []);
        } else if (openingCleanup !== undefined && typeof openingRetry === 'function') {
          await Reflect.apply(openingRetry, openingCleanup, []);
        }
      }
      return physicalStatus();
    });
    physicalCloseFlight = pending;
    try {return await pending;} finally {if (physicalCloseFlight === pending) physicalCloseFlight = undefined;}
  }
  async function close() {
    if (closed) return status();
    if (flight !== undefined) return flight;
    closing = true;
    const pending = Promise.resolve().then(async () => {
      // Close any acquired Journal child before releasing shared ownership.
      if ((await closePhysicalJournal()).pending) return status();
      if (publicationEvidenceFlight !== undefined) {try {await publicationEvidenceFlight;} catch {}}
      publicationEvidence?.key.fill(0);
      publicationEvidence = undefined;
      // Key initialization retains its own failed FD/cleanup. The Journal
      // may close independently, but the same shared exclusion cannot retire
      // before that original child acknowledges close.
      if (privateEvidencePending()) return status();
      if (valuesPublisherFlight !== undefined) {try {await valuesPublisherFlight;} catch {}}
      if (valuesPublisher !== undefined) {
        await valuesPublisher.view.close();
        valuesPublisher = undefined;
      }
      if (ownership !== undefined) {
        const result: PendingObservation = await closePreparedLocalPublicationStoreOwnership(ownership);
        if (result?.pending !== false) return status();
        ownership = undefined;
      }
      journal = journalClose = openingFailure = openingCleanup = openingStatus = openingRetry = undefined;
      valuesJournal = valuesClose = undefined;
      privateEvidenceInitialization = privateEvidenceStatus = undefined;
      openAttempted = false; closed = true;
      if (installations.get(originals.host)?.view === view) installations.delete(originals.host);
      return status();
    });
    flight = pending;
    try {return await pending;} finally {if (flight === pending) flight = undefined;}
  }
  function openOne<Child extends Journal | ValuesJournal>(kind: NonNullable<typeof selectedJournal>,
      acquire: () => Child): Promise<Child> {
    current();
    if (selectedJournal !== undefined) return Promise.reject(new TypeError('ForeignInstalledHostJournal'));
    selectedJournal = kind;
    const work = Promise.resolve().then(async () => {
      try {
        // Hold the same exclusion through physical acquisition and cleanup.
        await retainOwnership(kind === 'values' ? 'canonical' : 'legacy-format');
        current(); openAttempted = true;
        const opened = acquire();
        current();
        return opened;
      } catch (cause) {
        openingFailure = cause;
        // The same child remains reachable before any later current check;
        // failed acquisition never creates a replacement Journal or lock.
        const error: Error & {
          code: string; cleanupPending: boolean; cleanupHandle?: Readonly<{
            status: () => Readonly<{pending: boolean}>; retry: () => Promise<Readonly<{pending: boolean}>>;
          }>;
          primaryFailure?: unknown; cleanupErrors?: unknown[];
        } = Object.assign(new Error('InstalledHostJournalCleanupPending', {cause}),
          {code: 'InstalledHostJournalCleanupPending', cleanupPending: true});
        // The already-open Publisher still depends on this child. Its
        // original exclusion is released by the outer Host after Store close.
        error.cleanupHandle = kind === 'values'
          ? Object.freeze({status: physicalStatus, retry: closePhysicalJournal})
          : Object.freeze({status, retry: close});
        // Preserve the original acquisition failure across this additional
        // custody carrier. Diagnostic observation cannot discard its cleanup.
        error.primaryFailure = cause;
        try {
          if (cause !== null && (typeof cause === 'object' || typeof cause === 'function') &&
              Object.hasOwn(cause, 'primaryFailure')) error.primaryFailure = (cause as OpenFailure).primaryFailure;
          if (Array.isArray((cause as OpenFailure | null | undefined)?.cleanupErrors))
            error.cleanupErrors = (cause as OpenFailure).cleanupErrors;
        } catch { /* Keep the original cause and same cleanup owner. */ }
        throw error;
      }
    });
    openingFlight = work;
    return work;
  }
  const openValuesState = (fresh: boolean) => {
    current();
    if (ownership === undefined || ownershipForwarded ||
        selectedJournal !== undefined || valuesStateAttempted) throw new TypeError('ForeignInstalledHostJournal');
    valuesStateAttempted = true;
    try {
      const native = localProjectFilesystem();
      const evidenceDirectory = canonicalHostEvidenceDirectory(root, prepublishedRoot);
      valuesState = fresh ? openFreshOrdinaryValuesState(root, native, ownership, emptyState, evidenceDirectory)
        : openOrdinaryValuesState(root, native, ownership, evidenceDirectory);
      return valuesState;
    } catch (cause) {
      // A failed native close may be the only remaining holder. Keep it
      // with the same original failure; a parent release cannot reuse it.
      const original = cause as OpenFailure | undefined;
      if (original?.cleanupPending === true) {
        valuesStateUnknown = true;
        openingFailure = cause;
      }
      throw cause;
    }
  };
  const journalRecipe = ({submissionEpochNow, submissionEpochTtlMs}: ValuesEpochOptions = {}) =>
    ({...recipe.journal, submissionEpochNow, submissionEpochTtlMs,
      inspectionTemporaryDirectory: tmpdir(), primaryCurrent: current});
  function openSelectedValuesJournal(acquire: () => ValuesJournal) {
    return openOne('values', () => {
      valuesJournal = acquire();
      valuesClose = valuesJournal.close;
      if (typeof valuesClose !== 'function') throw new TypeError('InstalledHostJournalCleanupPending');
      return Object.freeze({...valuesJournal, close: closeInstalledValuesJournal});
    });
  }
  async function openValuesPublisherDatabase(state: ValuesState, prepared: object, options: unknown, moon: unknown,
      selectedAuthority: string, journal: ValuesJournal, skipGeneratedContentRecovery: boolean) {
    const selectedOptions = Object.freeze({...options as object, storeAuthorityCid: selectedAuthority});
    const publisher = await openOrdinaryValuesPublisher(state.publisher, prepared, selectedOptions,
      selectedAuthority, current, moon, journal.scopedFacts, skipGeneratedContentRecovery);
    valuesPublisher = publisher;
    return publisher;
  }
  function prepareCanonicalRoot(roster?: CanonicalRootRoster): Promise<CanonicalRootAdmission> {
    current();
    if (canonicalRootFlight !== undefined) return canonicalRootFlight;
    if (rootFormatAttempted || selectedJournal !== undefined) {
      return Promise.reject(new TypeError('ForeignInstalledHostJournal'));
    }
    canonicalRootFlight = Promise.resolve().then(async () => {
      const {stateDirectory} = localSqliteFormat.storeLocation;
      const directory = join(root, stateDirectory);
      const beforeOwnership = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
      if (beforeOwnership === undefined) {
        await rejectLegacyHostControlRoot(root);
        current();
      }
      await retainOwnership('canonical');
      current();
      const selected = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
      if (selected !== undefined && !selected.isDirectory()) noAccountOriginal();
      if (selected === undefined || emptyDirectory(directory)) {
        try {
          prepublishedRoot = await admitFreshCanonicalHostRoot(root, selected === undefined ? undefined : stateDirectory,
            roster, ownership!, current);
        } catch (cause) {
          const failure = cause as OpenFailure | undefined;
          if (failure?.cleanupPending === true) {
            openingFailure = cause;
            openingCleanup = failure.cleanupHandle;
            openingStatus = openingCleanup?.status;
            openingRetry = openingCleanup?.retry;
          }
          throw cause;
        }
        current();
        if (selected !== undefined) emptyState = {device: selected.dev, inode: selected.ino};
        return 'fresh';
      }
      if (lstatSync(join(root, 'host-format.json'), {throwIfNoEntry: false}) !== undefined) {
        if (await readHostRootAccountAdoption(root, ownership) !== undefined) noAccountOriginal();
        prepublishedRoot = true;
        current();
      }
      return 'retained';
    });
    return canonicalRootFlight;
  }
  function openCanonicalInstallation(options: unknown, source: ValuesSource,
      epochOptions: ValuesEpochOptions | undefined,
      construction: Parameters<typeof prepareCanonicalStandardAccount>[3]): Promise<ValuesInstallation> {
    current();
    if (rootFormatAttempted || selectedJournal !== undefined || valuesInstallationFlight !== undefined) {
      return Promise.reject(new TypeError('ForeignInstalledHostJournal'));
    }
    const {moon, principal: observedPrincipal, observedAt} = source;
    const selectedOptions = journalRecipe(epochOptions);
    const flight = prepareCanonicalRoot(source.rootRoster).then(async admission => {
      if (source.profile === 'retained-checkpoints' && admission !== 'retained') noAccountOriginal();
      const configured = source.profile === 'configured' ? source.currentAuthorization : undefined;
      const observed = configured === undefined ? undefined :
        observeInstalledAccountBinding(moon, configured, construction) ?? noAccountOriginal();
      const subject = source.profile === 'retained-checkpoints'
        ? selectNodeRetainedHttpsCheckpointSubject(moon, observedPrincipal, source.connection, source.httpsScope)
        : selectNodeValuesAccountSubject(moon, observedPrincipal, configured === undefined ? undefined :
        {connection: configured.siteKey, account: observed!.account,
          httpsScope: source.profile === 'configured' ? source.httpsScope : undefined}, source.localSource,
        admission === 'retained' && source.profile === 'configured' ? source.retainedOtherTransportScope : undefined);
      const previousAccount = admission === 'fresh' && prepublishedRoot && configured === undefined
        ? await readUnadoptedStandardAccountId(root, observedPrincipal) : undefined;
      current();
      const state = openValuesState(admission === 'fresh');
      const prepared = view.publicationOwnership();
      let retainedStandardSourceAdopted = false;
      function selectProjectSource(frame?: ReturnType<NonNullable<typeof construction>['begin']>) {
        if (state.kind === 'fresh') {
          const subjects = source.profile === 'standard' ? source.subjects : undefined;
          const account = observed === undefined
            ? prepareCanonicalStandardAccount(moon, observedPrincipal, subjects!, construction, previousAccount)
            : {account: observed.account, accountOriginal: observed.wire};
          state.publisher.prepareFreshProjectSource(moon, account, subject, observedAt, subjects?.controlConnection, frame);
        } else {
          const original = source.profile === 'configured' ? source.retainedSourceAdoption : undefined;
          retainedStandardSourceAdopted = state.publisher.readRetainedProjectSource(moon, subject, frame,
            original === undefined ? undefined : {...original, principal: observedPrincipal});
        }
      }
      if ((configured !== undefined || source.profile === 'retained-checkpoints') && construction !== undefined) {
        construction.observe(frame => {
          selectProjectSource(frame);
          frame.hold();
          return undefined;
        });
      } else selectProjectSource();
      let adoptedAuthorization = source.profile === 'retained-checkpoints'
        ? Object.freeze({siteKey: source.connection}) : configured;
      function selectStandardAuthorization(policy: NodeValuesInstalledPolicy): undefined {
        const accountConfig = join(root, policy.accountFile ?? noAccountOriginal());
        if (state.kind === 'retained' && lstatSync(accountConfig, {bigint: true, throwIfNoEntry: false})?.isFile() !== true) {
          noAccountOriginal();
        }
        adoptedAuthorization = Object.freeze({accountConfig, siteKey: policy.connection});
        return undefined;
      }
      const requireInstalledPolicy = source.profile === 'standard' ? selectStandardAuthorization :
        retainedStandardSourceAdopted ? (policy: NodeValuesInstalledPolicy) => {
          if (!policy.namedResultAuthority) noAccountOriginal();
          return selectStandardAuthorization(policy);
        } : undefined;
      const journal = await openSelectedValuesJournal(() =>
        state.openJournal(moon, selectedOptions, requireInstalledPolicy));
      current();
      const policy = valuesPolicy(journal, moon);
      if (configured === undefined && state.kind === 'fresh') selectStandardAuthorization(policy);
      const {authorityScopeCid, principal, connection} = policy;
      // The durable key belongs to installation, even if the caller closes
      // before its first publication operation.
      const selectedAuthority = state.publisher.selectStoreAuthority(moon, principal);
      (await state.publisher.prepareContentEvidenceKey(moon, selectedAuthority)).fill(0);
      current();
      function openPublisher() {
        current();
        return valuesPublisherFlight ??= openValuesPublisherDatabase(
          state, prepared, options, moon, selectedAuthority, journal,
          policy.retainedHttpsReadOnly || source.profile === 'retained-checkpoints');
      }
      return Object.freeze({openPublisher, journal, policy, authorityScopeCid, principal, connection,
        currentAuthorization: configured ?? adoptedAuthorization ?? noAccountOriginal(),
        adoptedAuthorization: adoptedAuthorization ?? noAccountOriginal(), retainedStandardSourceAdopted});
    });
    valuesInstallationFlight = flight;
    return flight;
  }

  const view: OrdinaryJournalView = Object.freeze({assertCurrent: current, close, prepareCanonicalRoot,
    async openRetainedPublicationJournal(moon, principal) {
      if (await prepareCanonicalRoot() !== 'retained') noAccountOriginal();
      const state = openValuesState(false);
      state.publisher.readRetainedProjectSource(moon, selectNodeValuesAccountSubject(moon, principal));
      const authority = state.publisher.selectStoreAuthority(moon, principal);
      await openSelectedValuesJournal(() => state.openRetainedPublicationJournal(moon, journalRecipe()));
      (await state.publisher.prepareContentEvidenceKey(moon, authority)).fill(0);
      current();
    },
    async admitRootFormat(directory: string) {
      current(); if (directory !== root) throw new TypeError('ForeignInstalledHostRoot');
      if (!rootFormatAttempted && canonicalRootFlight !== undefined) {
        throw new TypeError('ForeignInstalledHostJournal');
      }
      rootFormatAttempted = true;
      const admission: RootAdmission = await admitHostRootFormat(root);
      rootFormatAdmission ??= admission;
      current();
      // The same exclusion also serializes explicitly authorized first
      // setup, before its external configuration/key files are created.
      await retainOwnership('legacy-format'); current();
      return rootFormatAdmission;
    },
    openRequestJournal(directory: string, options: object) {
      current();
      if (canonicalRootFlight !== undefined || directory !== join(root, 'requests')) {
        return Promise.reject(new TypeError('ForeignInstalledHostJournal'));
      }
      return openOne('request', () => {
        journal = openClientRequestJournal(directory, {...recipe.journal, ...options,
          inspectionTemporaryDirectory: tmpdir(), primaryCurrent: current}, ownership);
        journalClose = journal.close;
        if (typeof journalClose !== 'function') throw new TypeError('InstalledHostJournalCleanupPending');
        observeOriginalClientRequestJournalCustody(journal);
        return journal;
      });
    },
    openCanonicalValuesInstallation(options: unknown, source: ValuesSource,
        epochOptions?: ValuesEpochOptions, construction?: Parameters<typeof prepareCanonicalStandardAccount>[3]) {
      return openCanonicalInstallation(options, source, epochOptions, construction);
    },
    closeValuesJournal() {
      return valuesInstallationFlight !== undefined || selectedJournal === 'values'
        ? closePhysicalJournal() : Promise.resolve(Object.freeze({pending: false}));
    },
    publicationOwnership() {
      current();
      // Explicit pre-start publication adopts the Store without opening SQLite.
      // The same acquired exclusion and its native/key dependencies still own
      // the one transfer; an absent Journal supplies no additional authority.
      if (ownership === undefined || ownershipForwarded) {
        throw new TypeError('ForeignInstalledHostPublicationOwnership');
      }
      ownershipForwarded = true; return ownership;
    },
    assertInitializationCurrent(): undefined {
      current();
      assertOriginalPreparedLocalPublicationStoreOwnership(ownership, join(root, 'publication'));
    },
    preparePublicationEvidence(runtime: unknown, storeAuthorityCid: string) {
      current();
      if (publicationEvidenceAuthority !== undefined && publicationEvidenceAuthority !== storeAuthorityCid) {
        throw new TypeError('InvalidPrivateEvidenceInstallation');
      }
      publicationEvidenceAuthority = storeAuthorityCid;
      publicationEvidenceFlight ??= Promise.resolve().then(async () => {
        publicationEvidence = await preparePrivateEvidenceKeyInstallation(join(root, 'checkpoints'), {
          storeDirectory: join(root, 'publication'), storeAuthorityCid, runtime,
          preparedOwnership: view.privateEvidenceInitializationOwnership(),
          assertCurrent: () => view.assertInitializationCurrent(),
          rootAdmission: view.privateEvidenceRootAdmission(),
        });
        if (publicationEvidence === undefined) {
          throw Object.assign(new Error('PrivateEvidenceKeyUnavailable'), {code: 'PrivateEvidenceKeyUnavailable'});
        }
      });
      return publicationEvidenceFlight;
    },
    takePublicationEvidence(storeAuthorityCid: string) {
      current();
      if (publicationEvidenceAuthority === undefined) return undefined;
      if (publicationEvidenceAuthority !== storeAuthorityCid || publicationEvidence === undefined) {
        throw new TypeError('InvalidPrivateEvidenceInstallation');
      }
      const original = publicationEvidence;
      publicationEvidence = undefined;
      return original;
    },
    privateEvidenceInitializationOwnership() {
      current();
      assertOriginalPreparedLocalPublicationStoreOwnership(ownership, join(root, 'publication'));
      return ownership!;
    },
    privateEvidenceRootAdmission() {
      current();
      assertOriginalPreparedLocalPublicationStoreOwnership(ownership, join(root, 'publication'));
      return rootFormatAdmission;
    },
    retainPrivateEvidenceInitialization(duty: object): undefined {
      current();
      if (privateEvidenceInitialization === duty) return;
      const field = duty !== null && typeof duty === 'object'
        ? Object.getOwnPropertyDescriptor(duty, 'status') : undefined;
      if (privateEvidenceInitialization !== undefined || field === undefined ||
          !Object.hasOwn(field, 'value') || typeof field.value !== 'function') {
        throw new TypeError('ForeignPrivateEvidenceInitialization');
      }
      privateEvidenceInitialization = duty; privateEvidenceStatus = field.value;
    },
  });
  installations.set(originals.host, {originals, view});
  return view;
}
