// The existing Host Run owns admission and retirement. This view associates
// each real Source preparation with that same parent; it owns no Ledger,
// physical reader, retry engine or replacement cleanup acknowledgement.
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {capturedDuckDBConfiguration} from './captured-duckdb-source.mjs';
import type {installNodeClientDispatchOwner} from './client-dispatch-owner.mjs';

type Dispatch = Parameters<ReturnType<typeof installNodeClientDispatchOwner>['start']>[3];
type PreparedSourceInputs = Pick<Dispatch, 'preparedSource' | 'preparedSourceAccess' | 'preparedSources'>;
type PreparedMember = NonNullable<Dispatch['preparedSources']>[number];
type SelectedMember = PreparedMember & Readonly<{prepared: Readonly<{selection?: unknown}>}>;

// The Host supplies its checked occurrence and authorized preparation for each member.
export async function prepareConfiguredSourceInputs(count: 0 | 1 | 2,
    prepare: (index: 0 | 1) => Promise<SelectedMember>): Promise<PreparedSourceInputs> {
  if (count === 0) return {};
  const first = await prepare(0);
  if (count === 1) {
    return {preparedSource: first.prepared, preparedSourceAccess: first.sourceAccess};
  }
  const second = await prepare(1);
  for (const member of [first, second]) {
    if (member.prepared.selection !== undefined) capturedDuckDBConfiguration(member.prepared);
  }
  return {preparedSources: Object.freeze([first, second])};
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
        const forwardedFacts = Object.freeze({...facts, managedRun: parent});
        const prepared = await Reflect.apply(prepare!, source, [forwardedFacts]);
        // A cancellation or retirement during preparation cannot publish a
        // new association or upgrade an equal-shaped Source preparation.
        const after = Object.getOwnPropertyDescriptor(facts, name);
        if (after === undefined || !Object.hasOwn(after, 'value') ||
            after.value !== checkedPrepared || runFor(checkedPrepared) !== parent) {
          throw new TypeError('ForeignInstalledManagedSource');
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
