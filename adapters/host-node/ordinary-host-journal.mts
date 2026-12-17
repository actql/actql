import {join, resolve} from 'node:path';
import {homedir, tmpdir} from 'node:os';
import {lstatSync, opendirSync} from 'node:fs';
import {prepareCanonicalLocalPublicationOwnership,
  closePreparedLocalPublicationStoreOwnership, assertOriginalPreparedLocalPublicationStoreOwnership}
  from '../store-local/prepared-publication-store-ownership.mjs';
import {rejectLegacyHostControlRoot} from './host-root-format.mjs';
import {openFreshOrdinaryValuesState, openOrdinaryValuesState} from './ordinary-values-journal-adoption.mjs';
import {prepareCanonicalStandardAccount} from './ordinary-local-account.mjs';
import {openOrdinaryValuesPublisher} from './ordinary-values-publication-owner.mjs';
import {localProjectFilesystem} from './local-files-native.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import recipeModule from './host-journal-service-recipe.cjs';
import {observeInstalledAccountBinding} from './local-account-config.mjs';
import {admitFreshCanonicalHostRoot, inspectFreshCanonicalHostRoot, loadCanonicalRootAdmission, noAccountOriginal,
  type CanonicalRootRoster} from './canonical-host-root.mjs';
import {selectNodeRetainedHttpsCheckpointSubject, selectNodeValuesAccountSubject,
  type NodeValuesInstalledPolicy} from './client-values-journal-adoption.mjs';

import {nodeStartupStateRoot} from '../../packages/client-wire/index.mjs';
import {originalInitialControlClose, retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';

export const installedHostRuntimeUrl = new URL('../../_build/js/release/build/' +
  'connectors_builtin_node/connectors_builtin_node.js', import.meta.url);

export function loadInstalledHostRuntime() {
  return import(installedHostRuntimeUrl.href);
}

export function localStateRoot() {
  const supplied = process.env.ACTQL_LOCAL_STATE_DIR;
  const root = nodeStartupStateRoot(supplied !== undefined, supplied ?? '',
    path => resolve(path), relative => resolve(join(homedir(), relative)));
  if (root === null) throw new TypeError('InvalidLocalStateDirectory');
  return root;
}

// Connector publication prepares the canonical root. Host startup adopts the
// Account and private evidence key when it opens the Run Journal.
export async function prepareConnectorPublicationRoot(root: string, profilePath: unknown) {
  const host = {};
  const journal = prepareOrdinaryHostJournal({host, installation: {root}, generation: host});
  const closeJournal = originalInitialControlClose(journal);
  try {
    const files = typeof profilePath === 'string' ? [profilePath] : [];
    if (await journal.prepareCanonicalRoot({kind: 'configured', files}) !== 'fresh') {
      throw Object.assign(new Error('UnknownHostRootFormat'), {code: 'UnknownHostRootFormat'});
    }
    journal.assertInitializationCurrent();
    await closeJournal();
    return await loadInstalledHostRuntime();
  } catch (cause) {
    throw await retainInstalledHostInitializationFailure(cause, {journal, closeJournal});
  }
}

export type HostJournalOriginals = Readonly<{
  host: object;
  installation: object & Readonly<{root?: unknown}>;
  generation: unknown;
}>;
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
export type ValuesEpochOptions = Readonly<{submissionEpochNow?: () => number; submissionEpochTtlMs?: number}>;
type CanonicalRootAdmission = 'fresh' | 'retained';
type CloseState = Readonly<{
  pending: boolean; journalPending: boolean; ownershipPending: boolean;
}>;
type PendingObservation = Readonly<{pending?: unknown}> | null | undefined;
type OpenFailure = Readonly<{
  cleanupHandle?: Readonly<{status?: unknown; retry?: unknown}>;
  cleanupPending?: unknown;
  primaryFailure?: unknown;
  cleanupErrors?: unknown[];
}>;
const canonicalJournalOpenFailures = new WeakSet<object>();

export function isCanonicalJournalOpenFailure(cause: unknown): boolean {
  return cause !== null && typeof cause === 'object' && canonicalJournalOpenFailures.has(cause);
}

type OrdinaryJournalView = Readonly<{
  assertCurrent(): undefined;
  close(): Promise<CloseState>;
  prepareCanonicalRoot(roster?: CanonicalRootRoster): Promise<CanonicalRootAdmission>;
  openRetainedPublicationJournal(moon: Parameters<ValuesState['publisher']['readRetainedProjectSource']>[0],
    principal: string): Promise<void>;
  openCanonicalValuesInstallation(options: unknown, source: ValuesSource,
    epochOptions?: ValuesEpochOptions,
    accountConstruction?: Parameters<typeof prepareCanonicalStandardAccount>[3]): Promise<ValuesInstallation>;
  closeValuesJournal(): Promise<Readonly<{pending: boolean}>>;
  publicationOwnership(): object;
  assertInitializationCurrent(): undefined;
  privateEvidenceInitializationOwnership(): object;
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
  let closing = false, closed = false, openAttempted = false, ownership: object | undefined;
  let openingFailure: unknown,
    openingCleanup: OpenFailure['cleanupHandle'], openingStatus: unknown, openingRetry: unknown;
  let valuesJournal: ValuesJournal | undefined,
    valuesClose: ValuesJournal['close'] | undefined,
    valuesClosed = false;
  let ownershipForwarded = false, flight: Promise<CloseState> | undefined,
    openingFlight: Promise<ValuesJournal> | undefined, ownershipFlight: Promise<void> | undefined;
  let physicalCloseFlight: Promise<Readonly<{pending: boolean}>> | undefined;
  let valuesState: ValuesState | undefined, valuesStateAttempted = false, valuesStateUnknown = false;
  let valuesPublisherFlight: Promise<ValuesPublication> | undefined, valuesPublisher: ValuesPublication | undefined;
  let canonicalRootFlight: Promise<CanonicalRootAdmission> | undefined;
  let emptyState: Parameters<typeof openFreshOrdinaryValuesState>[4];
  let valuesInstallationFlight: Promise<ValuesInstallation> | undefined;
  const current = (): undefined => {
    if (closing || closed || originals.installation !== installation || installation.root !== root) {
      throw Object.assign(new Error('HostJournalPreparationUnavailable'), {code: 'HostJournalPreparationUnavailable'});
    }
    assertStartupCurrent?.();
  };
  function nativePending() {
    if (valuesJournal !== undefined) return !valuesClosed;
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
  const dependency = Object.freeze({status() {
    if (nativePending() || valuesStateUnknown) return Object.freeze({pending: true});
    // The live Publisher calls release only after closing its physical DB.
    // Parent release does so before adoption, or after the same failed
    // Publisher's cleanup has returned. The Journal is already closed above.
    if (valuesState !== undefined) {
      if (valuesState.close() !== true) return Object.freeze({pending: true});
      valuesState = undefined;
    }
    return Object.freeze({pending: false});
  }});
  function retainOwnership() {
    if (ownershipFlight !== undefined) return ownershipFlight;
    ownershipFlight = Promise.resolve().then(async () => {
      try {
        ownership = await prepareCanonicalLocalPublicationOwnership(join(root, 'publication'),
          recipe.ownershipBounds, dependency);
        current();
      } catch (cause) {openingFailure = cause; throw cause;}
    });
    return ownershipFlight;
  }
  const status = () => Object.freeze({pending: !closed, journalPending: nativePending(),
    ownershipPending: ownership !== undefined});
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
      if ((openingFlight !== undefined || openingCleanup !== undefined) && nativePending()) {
        if (valuesJournal !== undefined) {
          if (valuesPublisherFlight !== undefined) {try {await valuesPublisherFlight;} catch {}}
          await valuesPublisher?.returnDatabase();
          closeInstalledValuesJournal();
        }
        else if (openingCleanup !== undefined && typeof openingRetry === 'function') {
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
      openingFailure = openingCleanup = openingStatus = openingRetry = undefined;
      valuesJournal = valuesClose = undefined;
      openAttempted = false; closed = true;
      if (installations.get(originals.host)?.view === view) installations.delete(originals.host);
      return status();
    });
    flight = pending;
    try {return await pending;} finally {if (flight === pending) flight = undefined;}
  }
  function openSelectedValuesJournal(acquire: () => ValuesJournal): Promise<ValuesJournal> {
    current();
    if (openingFlight !== undefined) return Promise.reject(new TypeError('ForeignInstalledHostJournal'));
    const work = Promise.resolve().then(async () => {
      let acquiring = false;
      try {
        // Hold the same exclusion through physical acquisition and cleanup.
        await retainOwnership();
        current(); openAttempted = true;
        acquiring = true;
        valuesJournal = acquire();
        valuesClose = valuesJournal.close;
        if (typeof valuesClose !== 'function') throw new TypeError('InstalledHostJournalCleanupPending');
        const opened = Object.freeze({...valuesJournal, close: closeInstalledValuesJournal});
        acquiring = false;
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
        if (acquiring) canonicalJournalOpenFailures.add(error);
        // The already-open Publisher still depends on this child. Its
        // original exclusion is released by the outer Host after Store close.
        error.cleanupHandle = Object.freeze({status: physicalStatus, retry: closePhysicalJournal});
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
  const openValuesState = (fresh: boolean, moon: unknown) => {
    current();
    if (ownership === undefined || ownershipForwarded ||
        openingFlight !== undefined || valuesStateAttempted) throw new TypeError('ForeignInstalledHostJournal');
    valuesStateAttempted = true;
    try {
      const native = localProjectFilesystem();
      const filesystem = moon as Parameters<typeof openOrdinaryValuesState>[3];
      valuesState = fresh ? openFreshOrdinaryValuesState(root, native, ownership, filesystem, emptyState)
        : openOrdinaryValuesState(root, native, ownership, filesystem);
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
    if (openingFlight !== undefined) {
      return Promise.reject(new TypeError('ForeignInstalledHostJournal'));
    }
    canonicalRootFlight = Promise.resolve().then(async () => {
      const {stateDirectory} = localSqliteFormat.storeLocation;
      const directory = join(root, stateDirectory);
      await rejectLegacyHostControlRoot(root);
      const admission = await loadCanonicalRootAdmission();
      current();
      const before = lstatSync(directory, {throwIfNoEntry: false});
      if (before === undefined || !before.isDirectory() || emptyDirectory(directory)) {
        inspectFreshCanonicalHostRoot(root, stateDirectory, before !== undefined, roster, admission);
      }
      await retainOwnership();
      current();
      await rejectLegacyHostControlRoot(root);
      current();
      const selected = lstatSync(directory, {bigint: true, throwIfNoEntry: false});
      if (selected !== undefined && !selected.isDirectory()) noAccountOriginal();
      if (selected === undefined || emptyDirectory(directory)) {
        admitFreshCanonicalHostRoot(root, stateDirectory, selected !== undefined,
          roster, ownership!, admission, current);
        current();
        if (selected !== undefined) emptyState = {device: selected.dev, inode: selected.ino};
        return 'fresh';
      }
      return 'retained';
    });
    return canonicalRootFlight;
  }
  function openCanonicalInstallation(options: unknown, source: ValuesSource,
      epochOptions: ValuesEpochOptions | undefined,
      construction: Parameters<typeof prepareCanonicalStandardAccount>[3]): Promise<ValuesInstallation> {
    current();
    if (openingFlight !== undefined || valuesInstallationFlight !== undefined) {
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
      current();
      const state = openValuesState(admission === 'fresh', moon);
      const prepared = view.publicationOwnership();
      let retainedStandardSourceAdopted = false;
      function selectProjectSource(frame?: ReturnType<NonNullable<typeof construction>['begin']>) {
        if (state.kind === 'fresh') {
          const subjects = source.profile === 'standard' ? source.subjects : undefined;
          const account = observed === undefined
            ? prepareCanonicalStandardAccount(moon, observedPrincipal, subjects!, construction)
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
      await state.publisher.finishContentEvidenceStartup(moon, selectedAuthority);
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
      const state = openValuesState(false, moon);
      state.publisher.readRetainedProjectSource(moon, selectNodeValuesAccountSubject(moon, principal));
      const authority = state.publisher.selectStoreAuthority(moon, principal);
      await openSelectedValuesJournal(() => state.openRetainedPublicationJournal(moon, journalRecipe()));
      (await state.publisher.prepareContentEvidenceKey(moon, authority)).fill(0);
      current();
    },
    openCanonicalValuesInstallation(options: unknown, source: ValuesSource,
        epochOptions?: ValuesEpochOptions, construction?: Parameters<typeof prepareCanonicalStandardAccount>[3]) {
      return openCanonicalInstallation(options, source, epochOptions, construction);
    },
    closeValuesJournal() {
      return valuesInstallationFlight !== undefined || openingFlight !== undefined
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
    privateEvidenceInitializationOwnership() {
      current();
      assertOriginalPreparedLocalPublicationStoreOwnership(ownership, join(root, 'publication'));
      return ownership!;
    },
  });
  installations.set(originals.host, {originals, view});
  return view;
}
