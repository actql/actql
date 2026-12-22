import {retainFirstAndLatestCleanupError} from './managed-failure.mjs';
import type {preparePrivatePublicationHolding} from './private-publication-holding.mjs';
import type {publicationAction} from './publication-action.mjs';

type Awaitable<Value> = Value | PromiseLike<Value>;
type PrivateHolding = ReturnType<typeof preparePrivatePublicationHolding>;
export type CleanupState = Readonly<{pending: boolean; outcome?: string; errors?: readonly unknown[]}>;
export type Cleanup = Readonly<{status(): CleanupState; retry?(): Awaitable<unknown>}>;
export type Prepared = Cleanup & Readonly<{release(): Awaitable<unknown>}>;
export type PreparedEntry = Readonly<{prepared?: Prepared}>;

export type ReleaseControl = Readonly<{
  publicationPreparedReleaseAction(current: number, total: number,
    checked: boolean, pending: boolean, attempted: boolean): ReturnType<typeof publicationAction<'preparedRelease'>>;
  publicationCleanupOwnerAction(current: number, total: number, checked: boolean,
    pending: boolean, retryAvailable: boolean, attempted: boolean): ReturnType<typeof publicationAction<'cleanupOwner'>>;
}>;

export class CompletedRunPublicationError extends Error {
  declare code: string;
  declare primaryFailure: unknown;
  declare cleanupPending?: boolean;
  declare cleanupErrors?: readonly unknown[];
  declare cleanupError?: unknown;
  declare cleanupHandle?: Cleanup | PrivateHolding;

  constructor(code: string, cause?: unknown) {
    super(code, cause === undefined ? undefined : {cause});
    this.code = code;
  }
}

export const publicationCleanupProperty = (value: unknown, name: string): unknown => {
  try {
    return value !== null &&
      (typeof value === 'object' || typeof value === 'function')
      ? (value as Record<string, unknown>)[name] : undefined;
  } catch { return undefined; }
};

// Shared failure cleanup for prepared public Results and private Effect
// inputs. Always rethrow the primary failure, retaining retryable custody.
export async function releasePreparedResults(exported: readonly PreparedEntry[], primary: unknown,
  control: ReleaseControl): Promise<never> {
  const prepared = [...new Set(exported
    .map(value => value?.prepared)
    .filter(value => value !== undefined))];
  const errors: unknown[] = [];
  let currentPrepared = prepared.length - 1;
  let preparedStatusChecked = false;
  let preparedPending = false;
  let preparedReleaseAttempted = false;
  while (true) {
    const action = control.publicationPreparedReleaseAction(
      currentPrepared,
      prepared.length,
      preparedStatusChecked,
      preparedPending,
      preparedReleaseAttempted,
    );
    if (action === 'inspect') {
      try {
        preparedPending = prepared[currentPrepared].status()?.pending !== false;
      } catch (error) {
        errors.push(error);
        preparedPending = true;
      }
      preparedStatusChecked = true;
      continue;
    }
    if (action === 'release') {
      preparedReleaseAttempted = true;
      try { await prepared[currentPrepared].release(); }
      catch (error) { errors.push(error); }
      continue;
    }
    if (action === 'advance') {
      currentPrepared--;
      preparedStatusChecked = false;
      preparedPending = false;
      preparedReleaseAttempted = false;
      continue;
    }
    if (action === 'finished') break;
    throw new CompletedRunPublicationError('InvalidCompletedRunPublicationReleaseProgress');
  }
  const owners: Readonly<{handle: unknown; required: boolean}>[] = [];
  const ownerHandles = new Set<unknown>();
  const addOwner = (handle: unknown, required: boolean) => {
    if (handle !== undefined && ownerHandles.has(handle)) return;
    if (handle !== undefined) ownerHandles.add(handle);
    owners.push(Object.freeze({handle, required}));
  };
  if (publicationCleanupProperty(primary, 'cleanupPending') === true) {
    addOwner(publicationCleanupProperty(primary, 'cleanupHandle'), true);
  }
  for (const handle of prepared) addOwner(handle, true);
  const ownerState = (owner: (typeof owners)[number]) => {
    if (!owner.handle || typeof publicationCleanupProperty(owner.handle, 'status') !== 'function') {
      return {pending: owner.required, errors: []};
    }
    try {
      const value = (owner.handle as Cleanup).status();
      return value && typeof value.pending === 'boolean'
        ? {pending: value.pending,
          outcome: typeof value.outcome === 'string'
            ? value.outcome : undefined,
          errors: Array.isArray(value.errors) ? [...value.errors] : []}
        : {pending: true, errors: []};
    } catch (error) { return {pending: true, errors: [error]}; }
  };
  if (!owners.some(owner => ownerState(owner).pending)) throw primary;
  const initialErrorCount = errors.length;
  const failure = new CompletedRunPublicationError(
    typeof publicationCleanupProperty(primary, 'code') === 'string'
      ? publicationCleanupProperty(primary, 'code') as string : 'CompletedRunPublicationFailed',
    primary,
  );
  const status = () => {
    // One observation per original owner at this synchronous boundary. Do not
    // call its potentially callbackful status again for each projected field.
    const observed = owners.map(ownerState);
    return Object.freeze({
      pending: observed.some(value => value.pending),
      outcome: observed.find(value => value.outcome !== undefined)?.outcome,
      errors: Object.freeze([...observed.flatMap(value => value.errors), ...errors]),
    });
  };
  failure.primaryFailure = primary;
  failure.cleanupPending = true;
  failure.cleanupErrors = status().errors;
  failure.cleanupHandle = Object.freeze({
    status,
    async retry() {
      let currentOwner = 0;
      let ownerStatusChecked = false;
      let ownerPending = false;
      let retryAvailable = false;
      let retryAttempted = false;
      while (true) {
        const action = control.publicationCleanupOwnerAction(
          currentOwner,
          owners.length,
          ownerStatusChecked,
          ownerPending,
          retryAvailable,
          retryAttempted,
        );
        if (action === 'inspect') {
          ownerPending = ownerState(owners[currentOwner]).pending;
          retryAvailable = typeof publicationCleanupProperty(
            owners[currentOwner].handle, 'retry',
          ) === 'function';
          ownerStatusChecked = true;
          continue;
        }
        if (action === 'retry') {
          retryAttempted = true;
          try { await (owners[currentOwner].handle as Cleanup).retry!(); }
          catch (error) { retainFirstAndLatestCleanupError(errors, error, initialErrorCount); }
          continue;
        }
        if (action === 'advance') {
          currentOwner++;
          ownerStatusChecked = false;
          ownerPending = false;
          retryAvailable = false;
          retryAttempted = false;
          continue;
        }
        if (action === 'finished') break;
        throw new CompletedRunPublicationError('InvalidCompletedRunPublicationCleanupProgress');
      }
      const observed = status();
      failure.cleanupPending = observed.pending;
      failure.cleanupErrors = observed.errors;
      return observed;
    },
  });
  throw failure;
}
