// The existing Host Run owns admission and retirement. This view associates
// each real Source preparation with that same parent; it owns no Ledger,
// physical reader, retry engine or replacement cleanup acknowledgement.
import {mkdir} from 'node:fs/promises';
import {join} from 'node:path';
import {installLocalRetainedStore, installLocalSnapshotStore, type LocalStoreLeaseFactory}
  from '../local-node/retained-store.mjs';
import {createLocalRetainedStore} from '../store-local/files.mjs';
import {ExecutionAuthorizationError} from '../host-common/authorization-gate.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {capturedDuckDBConfiguration} from './captured-duckdb-source.mjs';
import type {installNodeClientDispatchOwner} from './client-dispatch-owner.mjs';

type Dispatch = Parameters<ReturnType<typeof installNodeClientDispatchOwner>['start']>[3];
type PreparedSourceInputs = Pick<Dispatch, 'preparedSource' | 'preparedSourceAccess' | 'preparedSources'>;
type PreparedMember = NonNullable<Dispatch['preparedSources']>[number];
type SelectedMember = PreparedMember & Readonly<{prepared: Readonly<{selection?: unknown}>}>;

type SourceAccess = PreparedMember['sourceAccess'];
type SourceOccurrence = PreparedMember['occurrence'];
type SourcePreparation = SelectedMember['prepared'];
type PreparationPort<Prepared> = Readonly<{
  sourceAccess?: SourceAccess;
  prepare(input: object): Prepared | PromiseLike<Prepared>;
}>;

// Selection remains with the checked occurrence. This call uses that adapter
// and the original read scope, and projects the same outward refusal.
export async function prepareConfiguredSourceMember<Prepared extends SourcePreparation, Adapter,
    Input extends Readonly<{occurrence: SourceOccurrence; sourceAccess?: SourceAccess}>>(
    adapter: Adapter & PreparationPort<Prepared>, input: Input,
    diagnostic: (name: 'acquisition_selection', facts: {task: number; selection: unknown}) => void,
    operationError: (code: string, cause?: unknown) => Error) {
  const {occurrence} = input;
  const sourceAccess = input.sourceAccess ?? adapter.sourceAccess;
  try {
    const prepared = await adapter.prepare({...input, sourceAccess});
    if (prepared.selection !== undefined) diagnostic('acquisition_selection',
      {task: occurrence.task, selection: prepared.selection});
    return Object.freeze({occurrence, prepared, adapter, sourceAccess});
  } catch (cause) {
    if (cause instanceof ExecutionAuthorizationError) {
      throw operationError(cause.runtimeCode ?? 'ACTQL_E_DELEGATION_UNAVAILABLE', cause);
    }
    const selection = (cause as {selection?: {status?: string}} | undefined)?.selection;
    if (selection !== undefined) {
      diagnostic('acquisition_selection', {task: occurrence.task, selection});
      throw operationError(selection.status === 'deferred' ? 'ClientProgramRejected' : 'ClientProgramUnsupported', cause);
    }
    throw cause;
  }
}

// The Host supplies its checked occurrence and authorized preparation for each member.
export async function prepareConfiguredSourceInputs(count: 0 | 1 | 2,
    prepare: (index: 0 | 1) => Promise<SelectedMember>): Promise<PreparedSourceInputs> {
  if (count === 0) return {};
  const first = await prepare(0);
  if (count === 1) {
    return {preparedSource: first.prepared, preparedSourceAccess: first.sourceAccess};
  }
  let second: SelectedMember | undefined;
  try {
    second = await prepare(1);
    for (const member of [first, second]) {
      if (member.prepared.selection !== undefined) capturedDuckDBConfiguration(member.prepared);
    }
    return {preparedSources: Object.freeze([first, second])};
  } catch (cause) {
    // First write has not admitted a Run, so dispatch cannot retire these reads.
    for (const original of [second, first]) {
      try { original?.adapter.retirePreparedSource?.(original.prepared); }
      catch { /* The adapter retains its original for installation close. */ }
    }
    throw cause;
  }
}

type RunParent = Extract<SynchronousRuntimeData, object>;
type Method = (...args: never[]) => unknown;
type ManagedSource = Readonly<{
  [name: string]: unknown;
  prepare?(facts: object): object | Promise<object>;
  ledgerCapacity?(prepared: object): Readonly<Record<string, unknown>>;
  managedCaptureCapacity?: Method;
  managedWholeSourceCapacity?: Method;
}>;
type ManagedProfile = ManagedSource & Readonly<{sources?: readonly ManagedSource[]}>;
type PreparationOwner = Readonly<{prepared: unknown; parent: RunParent}>;

export function bindInstalledManagedSources(profile: ManagedProfile | undefined, runFor: (prepared: unknown) => RunParent) {
  if (profile === undefined || typeof profile.prepareManagedRun === 'function') return profile;
  const originals = profile.sources ?? [profile];
  if (!originals.every(source => typeof source.managedCaptureCapacity === 'function')) return profile;
  const sources = originals.map(source => {
    const prepare = source.prepare, capacity = source.ledgerCapacity;
    const captureCapacity = source.managedCaptureCapacity;
    const wholeCapacity = source.managedWholeSourceCapacity;
    if (![prepare, capacity, captureCapacity].every(value => typeof value === 'function')) {
      throw new TypeError('InstalledManagedSourceUnavailable');
    }
    const forwarded: Record<string, Method> = {};
    for (const name of ['open', 'openCapture', 'close', 'admitsSource', 'retainedCapture', 'managedEffectPlanSelection',
      'retirePreparedSource', 'prepareRetained', 'prepareRetainedCapture']) {
      const method = source[name];
      if (method !== undefined) {
        if (typeof method !== 'function') throw new TypeError('InstalledManagedSourceUnavailable');
        forwarded[name] = (...args: unknown[]) => Reflect.apply(method, source, args);
      }
    }
    const preparations = new WeakMap<object, PreparationOwner>();
    return Object.freeze({...source, ...forwarded,
      ...(wholeCapacity === undefined ? {} : {
        managedWholeSourceCapacity(facts: unknown) {
          if (typeof wholeCapacity !== 'function') throw new TypeError('InstalledManagedSourceUnavailable');
          return Reflect.apply(wholeCapacity, source, [facts]);
        },
      }),
      managedCaptureCapacity(requirement: unknown) {
        return Reflect.apply(captureCapacity!, source, [requirement]);
      },
      async prepare(facts: object) {
        const pure = Object.getOwnPropertyDescriptor(facts, 'preparedProgram');
        const effect = Object.getOwnPropertyDescriptor(facts, 'preparedEffect');
        if (pure !== undefined && effect !== undefined) throw new TypeError('ForeignInstalledManagedSource');
        const field = effect ?? pure;
        const name = effect === undefined ? 'preparedProgram' : 'preparedEffect';
        if (field === undefined || !Object.hasOwn(field, 'value') || field.value === undefined) {
          throw new TypeError('ForeignInstalledManagedSource');
        }
        const checkedPrepared = field.value, parent = runFor(checkedPrepared);
        const forwardedFacts: Readonly<{managedRun: RunParent; preparedSource?: unknown}> =
          Object.freeze({...facts, managedRun: parent});
        const prepared = await Reflect.apply(prepare!, source, [forwardedFacts]);
        // A cancellation or retirement during preparation cannot publish a
        // new association or upgrade an equal-shaped Source preparation.
        try {
          const after = Object.getOwnPropertyDescriptor(facts, name);
          if (after === undefined || !Object.hasOwn(after, 'value') ||
              after.value !== checkedPrepared || runFor(checkedPrepared) !== parent) {
            throw new TypeError('ForeignInstalledManagedSource');
          }
        } catch (cause) {
          // The dispatch owner has not received this new preparation. An
          // existing loan still belongs to its original owner.
          const retire = forwarded.retirePreparedSource;
          if (retire !== undefined && forwardedFacts.preparedSource !== prepared &&
              !preparations.has(prepared)) {
            try { Reflect.apply(retire, source, [prepared]); }
            catch { /* The original adapter retains it for installation close. */ }
          }
          throw cause;
        }
        preparations.set(prepared, Object.freeze({prepared: checkedPrepared, parent}));
        return prepared;
      },
      ledgerCapacity(prepared: object) {
        const original = preparations.get(prepared);
        if (original === undefined || runFor(original.prepared) !== original.parent) {
          throw new TypeError('ForeignInstalledManagedSource');
        }
        const selected = Reflect.apply(capacity!, source, [prepared]);
        return Object.freeze({...selected, managedRun: original.parent});
      },
    });
  });
  if (profile.sources === undefined) return sources[0];
  const forwarded: Record<string, Method> = {};
  for (const name of ['close', 'admitsSource']) {
    const method = profile[name];
    if (method !== undefined) {
      if (typeof method !== 'function') throw new TypeError('InstalledManagedSourceUnavailable');
      forwarded[name] = (...args: unknown[]) => Reflect.apply(method, profile, args);
    }
  }
  return Object.freeze({...profile, ...forwarded, sources: Object.freeze(sources)});
}

// Both Host routes use this lease factory after their Compute owner reserves
// the original output or snapshot capacity. Installing it performs no I/O.
type InstalledStoreFault = NonNullable<Parameters<typeof installLocalSnapshotStore>[1]> & Readonly<{
  localSnapshotStoreFactory?(input: Readonly<{key: string; bytes: number; frame: number;
    parentDirectory: string; signal?: AbortSignal}>): ReturnType<LocalStoreLeaseFactory>;
}>;
export function installLocalHostStore(root: string, retainedRelationOutput: boolean, faultInjection?: InstalledStoreFault) {
  const snapshotFactory = faultInjection?.localSnapshotStoreFactory;
  if (snapshotFactory !== undefined && (typeof faultInjection !== 'function' || typeof snapshotFactory !== 'function')) {
    throw new TypeError('InvalidLocalSnapshotStoreFactory');
  }
  const directory = join(root, 'carrier-snapshots');
  const install = retainedRelationOutput ? installLocalRetainedStore : installLocalSnapshotStore;
  return install(async (key, bytes, frame, signal) => {
    signal?.throwIfAborted();
    await mkdir(directory, {recursive: true, mode: 0o700});
    signal?.throwIfAborted();
    return snapshotFactory === undefined
      ? createLocalRetainedStore({parentDirectory: directory, capacityBytes: bytes, maxFrameBytes: frame, maxEntries: 1})
      : snapshotFactory(Object.freeze({key, bytes, frame, parentDirectory: directory, signal}));
  }, faultInjection);
}
