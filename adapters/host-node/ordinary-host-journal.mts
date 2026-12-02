import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {openClientRequestJournal, observeOriginalClientRequestJournalCustody} from './client-request-journal.mjs';
import {prepareLocalPublicationStoreOwnership, closePreparedLocalPublicationStoreOwnership, assertOriginalPreparedLocalPublicationStoreOwnership} from '../store-local/prepared-publication-store-ownership.mjs';
import {admitHostRootFormat} from './host-root-format.mjs';
import {openAdoptedOrdinaryValuesJournal, openOrdinaryValuesState} from './ordinary-values-journal-adoption.mjs';
import {openOrdinaryValuesPublisher} from './ordinary-values-publication-owner.mjs';
import {localProjectFilesystem} from './local-files-native.mjs';
import recipeModule from './host-journal-service-recipe.cjs';

export type HostJournalOriginals = Readonly<{
  host: object;
  installation: object & Readonly<{root?: unknown}>;
  generation: unknown;
}>;
type Journal = ReturnType<typeof openClientRequestJournal>;
type ValuesJournal = ReturnType<typeof openAdoptedOrdinaryValuesJournal>;
type ValuesPublisher = Parameters<typeof openAdoptedOrdinaryValuesJournal>[3];
type ValuesAccount = Parameters<typeof openAdoptedOrdinaryValuesJournal>[5];
type ValuesSource = Readonly<{
  moon: Parameters<ValuesAccount['installationOriginals']>[0];
  subjects: Parameters<ValuesAccount['installationOriginals']>[1];
  principal: string;
  observedAt: string;
}>;
type ValuesState = ReturnType<typeof openOrdinaryValuesState>;
type ValuesPublication = Awaited<ReturnType<typeof openOrdinaryValuesPublisher>>;
type ValuesEpochOptions = Pick<NonNullable<Parameters<typeof openClientRequestJournal>[1]>,
  'submissionEpochNow' | 'submissionEpochTtlMs'>;
type RootAdmission = Awaited<ReturnType<typeof admitHostRootFormat>>;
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
  openRequestJournal(directory: string, options: object): Promise<Journal>;
  openValuesState(account: ValuesAccount): ValuesState['publisher'];
  openValuesPublisher(account: ValuesAccount, options: unknown, authorityCid: string,
    source?: ValuesSource): Promise<ValuesPublication>;
  openValuesJournal(moon: unknown, publisher: ValuesPublisher, account: ValuesAccount,
    epochOptions?: ValuesEpochOptions): Promise<ValuesJournal>;
  closeValuesJournal(): Promise<Readonly<{pending: boolean}>>;
  publicationOwnership(): object;
  assertInitializationCurrent(): undefined;
  privateEvidenceInitializationOwnership(): object;
  assertPrivateEvidenceFirstInitialization(): undefined;
  retainPrivateEvidenceInitialization(duty: object): undefined;
}>;
const installations = new WeakMap<object, Readonly<{
  originals: HostJournalOriginals; view: OrdinaryJournalView;
}>>();

export function ordinaryHostJournalInstallation(originals: HostJournalOriginals): OrdinaryJournalView {
  const held = installations.get(originals.host);
  if (held === undefined || held.originals.installation !== originals.installation ||
      held.originals.generation !== originals.generation) throw new TypeError('ForeignInstalledHostJournal');
  held.view.assertCurrent(); return held.view;
}

// The existing Host/Journal owner acquires ordinary platform resources here.
// No preload, process-once slot or closure/allocator ancestry is required.
// Limits restrict controlled SQL, records and work; they are not an RSS lease.
export function prepareOrdinaryHostJournal(originals: HostJournalOriginals): OrdinaryJournalView {
  if (installations.has(originals.host)) throw new TypeError('InstalledHostJournalAlreadyPrepared');
  const installation = originals.installation, root = installation.root;
  if (typeof root !== 'string' || root.length === 0) throw new TypeError('InvalidInstalledHostRoot');
  const recipe = recipeModule.declareHostJournalServiceRecipe({ordinary: true});
  let closing = false, closed = false, openAttempted = false,
    ownership: object | undefined, journal: Journal | undefined;
  let selectedJournal: 'request' | 'values' | undefined;
  let journalClose: Journal['close'] | undefined, openingFailure: unknown,
    openingCleanup: OpenFailure['cleanupHandle'], openingStatus: unknown, openingRetry: unknown;
  let valuesJournal: ValuesJournal | undefined, valuesClose: ValuesJournal['close'] | undefined,
    valuesClosed = false;
  let ownershipForwarded = false, flight: Promise<CloseState> | undefined,
    openingFlight: Promise<Journal | ValuesJournal> | undefined, ownershipFlight: Promise<void> | undefined;
  let physicalCloseFlight: Promise<Readonly<{pending: boolean}>> | undefined;
  let valuesState: ValuesState | undefined, valuesStateAttempted = false, valuesStateUnknown = false;
  let valuesPublisherFlight: Promise<ValuesPublication> | undefined, valuesPublisher: ValuesPublication | undefined;
  let privateEvidenceInitialization: object | undefined, privateEvidenceStatus: (() => unknown) | undefined;
  let rootFormatAdmission: RootAdmission | undefined;
  const current = (): undefined => {
    if (closing || closed || originals.installation !== installation || installation.root !== root) {
      throw Object.assign(new Error('HostJournalPreparationUnavailable'), {code: 'HostJournalPreparationUnavailable'});
    }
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
  function retainOwnership() {
    if (ownershipFlight !== undefined) return ownershipFlight;
    ownershipFlight = Promise.resolve().then(async () => {
      try {
        ownership = await prepareLocalPublicationStoreOwnership(join(root as string, 'publication'),
          recipe.ownershipBounds, dependency);
        current();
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
      if (openingFlight !== undefined) {try {await openingFlight;} catch {}}
      if (ownershipFlight !== undefined) {try {await ownershipFlight;} catch {}}
      // A legacy owner first captures an unobserved failed-open handle.
      // The Values cleanup handle itself is already the scoped retry.
      if ((selectedJournal === 'values' || journal !== undefined || openingCleanup !== undefined) && nativePending()) {
        if (valuesJournal !== undefined) closeInstalledValuesJournal();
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
        await retainOwnership();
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
  const view: OrdinaryJournalView = Object.freeze({assertCurrent: current, close,
    async admitRootFormat(directory: string) {
      current(); if (directory !== root) throw new TypeError('ForeignInstalledHostRoot');
      const admission: RootAdmission = await admitHostRootFormat(root);
      rootFormatAdmission ??= admission;
      current();
      // The same exclusion also serializes explicitly authorized first
      // setup, before its external configuration/key files are created.
      await retainOwnership(); current();
      return rootFormatAdmission;
    },
    openRequestJournal(directory: string, options: object) {
      current();
      if (valuesStateAttempted || directory !== join(root, 'requests')) {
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
    openValuesState(account: ValuesAccount) {
      current();
      if (rootFormatAdmission === undefined || ownership === undefined || ownershipForwarded ||
          selectedJournal !== undefined || valuesStateAttempted) throw new TypeError('ForeignInstalledHostJournal');
      valuesStateAttempted = true;
      try {
        valuesState = openOrdinaryValuesState(root, localProjectFilesystem(), ownership, account);
        return valuesState.publisher;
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
    },
    openValuesPublisher(account: ValuesAccount, options: unknown, authorityCid: string, source?: ValuesSource) {
      current();
      const state = view.openValuesState(account);
      const prepared = view.publicationOwnership();
      const physical = recipe.journal;
      valuesPublisherFlight = Promise.resolve().then(async () => {
        let selectedOptions = options, selectedAuthority = authorityCid;
        if (source !== undefined) {
          const original = await account.installationOriginals(source.moon, source.subjects);
          current();
          selectedAuthority = state.prepareProjectSource(source.moon, original, source.principal,
            source.subjects.controlConnection, source.observedAt);
          selectedOptions = Object.freeze({...options as object, storeAuthorityCid: selectedAuthority});
        }
        const publisher = await openOrdinaryValuesPublisher(state, prepared, selectedOptions, selectedAuthority, {
          limits: physical.primarySqlLimits, executionLimits: physical.primaryExecutionLimits,
          maxDatabaseBytes: physical.maxDatabaseBytes, maxSourceBytes: physical.maxInspectionBytes,
          schemaReadLimits: physical.primarySchemaLimits, maxWalFrames: physical.maxWalFrames,
          temporaryDirectory: tmpdir(),
        }, current);
        valuesPublisher = publisher;
        return publisher;
      });
      return valuesPublisherFlight;
    },
    openValuesJournal(moon: unknown, publisher: ValuesPublisher, account: ValuesAccount,
        {submissionEpochNow, submissionEpochTtlMs}: ValuesEpochOptions = {}) {
      current();
      const originalOwnership = ownership;
      const state = valuesState;
      if (rootFormatAdmission === undefined || !ownershipForwarded || originalOwnership === undefined ||
          state === undefined || state.account !== account) {
        return Promise.reject(new TypeError('ForeignInstalledHostJournal'));
      }
      return openOne('values', () => {
        valuesJournal = openAdoptedOrdinaryValuesJournal(moon, root, state, publisher,
          originalOwnership, account, {...recipe.journal, submissionEpochNow, submissionEpochTtlMs,
            inspectionTemporaryDirectory: tmpdir(), primaryCurrent: current});
        valuesClose = valuesJournal.close;
        if (typeof valuesClose !== 'function') throw new TypeError('InstalledHostJournalCleanupPending');
        return Object.freeze({...valuesJournal, close: closeInstalledValuesJournal});
      });
    },
    closeValuesJournal() {
      return selectedJournal === 'values' ? closePhysicalJournal() : Promise.resolve(Object.freeze({pending: false}));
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
    assertPrivateEvidenceFirstInitialization(): undefined {
      current();
      assertOriginalPreparedLocalPublicationStoreOwnership(ownership, join(root, 'publication'));
      // This initializer's actual marker creation, not absent key/Store
      // directories, establishes the first setup. A saved intent separately
      // resumes its original generation on later installations.
      if (rootFormatAdmission !== 'new') {
        throw Object.assign(new Error('PrivateEvidenceFirstInitializationUnavailable'),
          {code: 'PrivateEvidenceFirstInitializationUnavailable'});
      }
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
