type Action<T = unknown> = () => T | PromiseLike<T>;
// These callbacks finish in their call. The synchronous result is discarded.
export type SynchronousAction = () => void | boolean | number;
type CloseOwner = {close: Action};
type CleanupIssue = Readonly<{owner: string; error: unknown}>;
type ObservedStatus = {pending?: unknown; errors?: readonly unknown[]};
type ObservedCleanup = {status?: () => ObservedStatus | null | undefined; retry?: Action};
type ObservedFailure = {
  code?: unknown;
  primaryFailure?: unknown;
  cleanupErrors?: readonly unknown[];
  cleanupPending?: unknown;
  cleanupHandle?: ObservedCleanup;
};
type PendingStatus = Readonly<{pending: boolean; errors: readonly unknown[]}>;
type HostCleanupStatus = PendingStatus & Readonly<{owners: readonly string[]}>;
type CleanupHandle<S, R = S> = Readonly<{status: () => S; retry: () => Promise<R>}>;
type CleanupFields<S, R = S> = {
  cleanupPending?: boolean;
  cleanupErrors?: readonly unknown[];
  cleanupError?: unknown;
  cleanupHandle?: CleanupHandle<S, R>;
};
type InitializationFailure = Error & {code: string; primaryFailure: unknown} &
  Required<Pick<CleanupFields<HostCleanupStatus>, 'cleanupPending' | 'cleanupErrors' | 'cleanupHandle'>>;
type InitialControl = {close?: unknown};
type InitializationHoldings = {
  journal?: CloseOwner; closeJournal?: Action; closeInitializationJournal?: Action;
  store?: CloseOwner; checkpoints?: CloseOwner & {stop: Action};
  dispatchOwner?: {drain: Action}; sourceReader?: object; sourceProfile?: CloseOwner;
  authorization?: object; secretMaterial?: CloseOwner; installedEffect?: CloseOwner;
  observation?: CloseOwner; ownerViews?: CloseOwner; initialControl?: InitialControl;
  publicationOwnership?: CloseOwner;
};
type RuntimeReply<T, Issue = unknown> = Readonly<{$tag: 1; _0: T}> |
  Readonly<{$tag: 0; _0: Issue}>;
type RuntimeOpenRefusal = Readonly<{code: string; cause: unknown}>;
type RuntimeOpenIssue<T> = Readonly<{$tag: 0; _0: RuntimeOpenRefusal}> |
  Readonly<{$tag: 1; _0: T; _1: RuntimeOpenRefusal; _2: unknown}>;
export type InstalledRuntimeOpening<T> = RuntimeReply<T, RuntimeOpenIssue<T>>;

export async function retainInstalledRuntimeOpening<T>(
  opened: InstalledRuntimeOpening<T>,
  returnRuntime: (original: T) => Promise<RuntimeReply<unknown>>,
  failure: (code: string, cause: unknown) => Error,
) {
  const close = (original: T) => async () => {
    const returned = await returnRuntime(original);
    if (returned.$tag === 0) throw failure('ClientCleanupPending', returned._0);
    return {pending: false as const};
  };
  if (opened.$tag === 1) return {original: opened._0, close: close(opened._0)};
  const issue = opened._0;
  const {code, cause} = issue.$tag === 0 ? issue._0 : issue._1;
  const primary = failure(code, cause);
  if (issue.$tag === 0) throw primary;
  throw await retainInstalledHostInitializationFailure(
    primary,
    {initialControl: {close: close(issue._0)}},
  );
}

// Failed initialization has no returned Host to own its resources. Keep the
// same retry/status protocol as publication cleanup, without restarting work.
export function originalInitialControlClose(original: InitialControl) {
  let close: unknown, captured = false;
  function captureOriginalClose() {
    if (!captured) {
      close = original.close;
      captured = true;
    }
  }
  // Retain a successfully observed callback before any child cleanup await.
  // Do not invoke it until those original children have completed.
  try {
    captureOriginalClose();
  } catch {
    // A failed getter has not supplied a callback. Keep the holding in its
    // cleanup Owner and retry only that still-unobserved getter there.
  }
  return async () => {
    captureOriginalClose();
    if (typeof close !== 'function') {
      throw new TypeError('InstalledHostInitialControlCleanupMissing');
    }
    const observed: ObservedStatus | null | undefined = await Reflect.apply(close, original, []);
    if (observed?.pending !== false) {
      throw new TypeError('InstalledHostInitialControlCleanupPending');
    }
    return observed;
  };
}

export async function retainInstalledHostInitializationFailure(cause: unknown,
  {journal, closeJournal, closeInitializationJournal, store, checkpoints, dispatchOwner, sourceReader, sourceProfile, authorization, secretMaterial,
    installedEffect, observation, ownerViews, initialControl, publicationOwnership}: InitializationHoldings) {
  const closeInitialControl = initialControl === undefined ? undefined :
    originalInitialControlClose(initialControl);
  // Retain the original receiver and methods before the first cleanup await.
  // A changed error property cannot acknowledge a different physical owner.
  let originalCleanup: ObservedCleanup | undefined, originalPending: boolean | undefined;
  let cleanupCaptured = false, pendingCaptured = false;
  let originalRetry: ObservedCleanup['retry'], originalStatus: ObservedCleanup['status'];
  let retryCaptured = false, statusCaptured = false;
  function captureOriginalCleanup() {
    if (!cleanupCaptured) {
      originalCleanup = (cause as ObservedFailure | null | undefined)?.cleanupHandle;
      cleanupCaptured = true;
    }
    if (originalCleanup === undefined && !pendingCaptured) {
      originalPending = (cause as ObservedFailure | null | undefined)?.cleanupPending === true;
      pendingCaptured = true;
    }
  }
  function captureOriginalStatus() {
    captureOriginalCleanup();
    if (!statusCaptured) {
      originalStatus = originalCleanup?.status;
      statusCaptured = true;
    }
  }
  // Establish custody before reading failure getters. A failed observation
  // cannot discard another already acquired holding during Owner setup.
  const pending = new Set(['initialization']);
  if (checkpoints !== undefined) pending.add('checkpoint-stop');
  if (dispatchOwner !== undefined) pending.add('dispatch');
  if (sourceReader !== undefined) pending.add('source-reader');
  if (sourceProfile !== undefined) pending.add('source-profile');
  if (authorization !== undefined) pending.add('authorization');
  if (secretMaterial !== undefined) pending.add('secret-material');
  if (installedEffect !== undefined) pending.add('effect-profile');
  if (checkpoints !== undefined) pending.add('checkpoints');
  if (journal !== undefined) pending.add('journal');
  if (store !== undefined) pending.add('store');
  if (observation !== undefined) pending.add('observation');
  if (ownerViews !== undefined) pending.add('owner-views');
  if (initialControl !== undefined) pending.add('initial-control');
  if (publicationOwnership !== undefined) pending.add('publication-ownership');
  let originalSourceReaderRetire: Action | undefined, sourceReaderRetireCaptured = false;
  function captureOriginalSourceReaderRetirement() {
    if (!sourceReaderRetireCaptured) {
      const field = Object.getOwnPropertyDescriptor(sourceReader!, 'retire');
      if (!field || !Object.hasOwn(field, 'value') || typeof field.value !== 'function') {
        throw new TypeError('InstalledSourceReaderRetirementMissing');
      }
      originalSourceReaderRetire = field.value;
      sourceReaderRetireCaptured = true;
    }
  }
  let originalAuthorizationClose: Action | undefined, authorizationCloseCaptured = false;
  function captureOriginalAuthorizationClose() {
    if (!authorizationCloseCaptured) {
      const field = Object.getOwnPropertyDescriptor(authorization!, 'close');
      if (!field || !Object.hasOwn(field, 'value') || typeof field.value !== 'function') {
        throw new TypeError('InstalledSourceAuthorizationCleanupMissing');
      }
      originalAuthorizationClose = field.value;
      authorizationCloseCaptured = true;
    }
  }
  // The same constructed factory/Account must survive the first cleanup
  // await. Only their own synchronous true acknowledges retirement.
  if (sourceReader !== undefined) {
    try { captureOriginalSourceReaderRetirement(); }
    catch { /* Retry only the still-unobserved original method. */ }
  }
  if (authorization !== undefined) {
    try { captureOriginalAuthorizationClose(); }
    catch { /* Retain the original Account when method capture fails. */ }
  }
  const errors: CleanupIssue[] = [];
  let primaryFailure = cause;
  try { primaryFailure = (cause as ObservedFailure | null | undefined)?.primaryFailure ?? cause; }
  catch { /* Diagnostic access never replaces the original thrown value. */ }
  const failure = Object.assign(new Error('InstalledHostInitializationFailed',
    {cause: primaryFailure}), {code: 'InstalledHostInitializationFailed',
    primaryFailure}) as InitializationFailure;
  let originalErrors: readonly unknown[] = [];
  let observationFailure: CleanupIssue | undefined;
  try {
    const observedErrors = (cause as ObservedFailure | null | undefined)?.cleanupErrors;
    if (Array.isArray(observedErrors)) originalErrors = observedErrors;
  } catch (error) {
    observationFailure = Object.freeze({owner: 'initialization', error});
  }
  function observeOriginalCleanup() {
    try {
      captureOriginalStatus();
      const observed = originalStatus?.call(originalCleanup);
      const observedPending = observed?.pending !== false;
      originalErrors = [...(observed?.errors ?? (cause as ObservedFailure | null | undefined)?.cleanupErrors ?? [])];
      return observedPending;
    } catch (error) {
      // Observation is not an ACK. Retain one diagnostic rather than growing
      // the error history on every status poll, and keep the original owner.
      observationFailure ??= Object.freeze({owner: 'initialization', error});
      return true;
    }
  }
  const status = () => {
    if (pending.has('initialization')) observeOriginalCleanup();
    return Object.freeze({pending: pending.size !== 0,
      owners: Object.freeze([...pending]), errors: Object.freeze([
        ...originalErrors, ...(observationFailure === undefined ? [] :
          [observationFailure]), ...errors])});
  };
  async function attempt(name: string, close: Action | undefined) {
    if (!pending.has(name)) return;
    try {
      await close!();
      pending.delete(name);
    } catch (error) {
      // A pending cleanup may be observed/retried for an unbounded duration.
      // Keep each original phase's first and latest failures, not an ever
      // growing retry history inside the same retained preparation holding.
      const record = Object.freeze({owner: name, error});
      const latest = errors.findLastIndex(item => item.owner === name);
      const first = errors.findIndex(item => item.owner === name);
      if (latest === first) errors.push(record);
      else errors[latest] = record;
    }
  }
  let flight: Promise<HostCleanupStatus> | undefined;
  async function drain() {
    // A failed actual Store opening can hold a physical cleanup child that
    // waits for this SAME Journal. Its Host caller retains this captured
    // original close only for that pre-service constructor failure. Do not
    // gate it behind the dependent child or change unrelated initializers.
    if (closeInitializationJournal !== undefined) {
      await attempt('journal', closeInitializationJournal);
    }
    await attempt('initialization', async () => {
      // Property access can itself fail. Keep it inside this original Owner's
      // attempt; only an unobserved method may be captured on a later retry.
      captureOriginalCleanup();
      if (originalCleanup === undefined && !originalPending) return;
      if (!retryCaptured) {
        originalRetry = originalCleanup?.retry;
        retryCaptured = true;
      }
      captureOriginalStatus();
      if (typeof originalRetry !== 'function' ||
          typeof originalStatus !== 'function') {
        throw new Error('InstalledHostInitializationCleanupOwnerMissing');
      }
      await originalRetry.call(originalCleanup);
      if (observeOriginalCleanup()) {
        throw new Error('InstalledHostInitializationCleanupPending');
      }
    });
    await attempt('checkpoint-stop', () => checkpoints!.stop());
    if (!pending.has('initialization') && !pending.has('checkpoint-stop')) {
      await attempt('dispatch', () => dispatchOwner!.drain());
      if (!pending.has('dispatch')) {
        await attempt('source-reader', async function retireSourceReader() {
          captureOriginalSourceReaderRetirement();
          const completed = Reflect.apply(originalSourceReaderRetire!, sourceReader, []);
          if (completed !== true) {
            if (typeof (completed as {then?: unknown} | null | undefined)?.then === 'function') await completed;
            throw new TypeError('InstalledSourceReaderRetirementPending');
          }
          sourceReader = originalSourceReaderRetire = undefined;
        });
        if (!pending.has('source-reader')) {
          await attempt('source-profile', () => sourceProfile!.close());
          if (!pending.has('source-profile')) {
            await attempt('authorization', async function closeAuthorization() {
              captureOriginalAuthorizationClose();
              const completed = Reflect.apply(originalAuthorizationClose!, authorization, []);
              if (completed !== true) {
                if (typeof (completed as {then?: unknown} | null | undefined)?.then === 'function') await completed;
                throw new TypeError('InstalledSourceAuthorizationCleanupPending');
              }
              authorization = originalAuthorizationClose = undefined;
            });
            if (!pending.has('authorization')) {
              await attempt('secret-material', () => secretMaterial!.close());
            }
          }
        }
        await attempt('effect-profile', () => installedEffect!.close());
        await attempt('checkpoints', () => checkpoints!.close());
        if (!pending.has('checkpoints')) {
          // Neither physical owner needs the other after dispatch has settled.
          // A journal close failure must not prevent the Store close attempt.
          await attempt('journal', closeJournal ?? (() => journal!.close()));
          await attempt('store', () => store!.close());
          await attempt('publication-ownership', () => publicationOwnership!.close());
          await attempt('observation', () => observation!.close());
          await attempt('owner-views', () => ownerViews!.close());
          // The initial control holding can contain every preparation/child
          // alias. Retain it until all original cleanup owners are confirmed;
          // a failed independent Store/journal close is not their retirement.
          if ([...pending].every(name => name === 'initial-control')) {
            await attempt('initial-control', closeInitialControl);
          }
        }
      }
    }
    failure.cleanupPending = status().pending;
    failure.cleanupErrors = status().errors;
    return status();
  }
  function retry() {
    if (flight !== undefined) return flight;
    flight = drain().finally(() => { flight = undefined; });
    return flight;
  }
  failure.cleanupHandle = Object.freeze({status, retry});
  await retry();
  return failure;
}
