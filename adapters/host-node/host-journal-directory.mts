// Selected directory consumption only. The actual Host must capture/adopt the
// native module and its complete lifetime before creating this private view.
// Neither an operation table nor these support bounds issues resource credit.
import {Buffer} from 'node:buffer';
import {closeSync, fsyncSync, openSync} from 'node:fs';
import {inspectJournalDirectory} from '../host-common/sqlite-format-inspection.mjs';
import {TextDecoder, types} from 'node:util';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type Method = (...args: unknown[]) => unknown;
// Currentness finishes synchronously and may return the original Host entry.
type Current = () => void | Extract<SynchronousRuntimeData, object>;
type Inspector = (directory: string) => readonly string[];
type InspectorRecord = Readonly<{maxEntries: number; first: (directory: string) => Buffer | null}>;

const apply = Reflect.apply, descriptor = Object.getOwnPropertyDescriptor;
const hasOwn = Object.hasOwn, freeze = Object.freeze, integer = Number.isSafeInteger;
const isProxy = types.isProxy, isBuffer = Buffer.isBuffer;
const decode = TextDecoder.prototype.decode;
const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
const sort = Array.prototype.sort, push = Array.prototype.push;
const NativeSet = Set, setHas = Set.prototype.has, setAdd = Set.prototype.add;
const inspectors = new WeakMap<Inspector, InspectorRecord>(), weakGet = WeakMap.prototype.get, weakSet = WeakMap.prototype.set;
const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
const own = (value: unknown, key: PropertyKey): unknown => {
  if (value === null || typeof value !== 'object' || isProxy(value)) {
    fail('HostJournalDirectoryUnavailable');
  }
  const field = descriptor(value, key);
  if (field === undefined || !hasOwn(field, 'value')) fail('HostJournalDirectoryUnavailable');
  return field.value;
};

export function createHostJournalDirectoryInspector(native: unknown, limits: unknown, assertCurrent: Current) {
  const open = own(native, 'open'), next = own(native, 'next');
  const current = own(native, 'current'), close = own(native, 'close');
  const maxEntries = own(limits, 'maxEntries') as number, maxNameBytes = own(limits, 'maxNameBytes') as number;
  const maxWork = own(limits, 'maxWork') as number, maxInspections = own(limits, 'maxInspections') as number;
  if ([open, next, current, close, assertCurrent].some(value => typeof value !== 'function') ||
      !integer(maxEntries) || maxEntries < 1 || !integer(maxNameBytes) || maxNameBytes < 1 ||
      !integer(maxWork) || maxWork < maxEntries ||
      !integer(maxInspections) || maxInspections < 1) fail('HostJournalDirectoryUnavailable');
  let active = false, pendingDuty: Error | undefined, inspections = 0;
  const run = function inspect(directory: string, firstOnly: boolean): (Buffer | string)[] {
    if (active || pendingDuty !== undefined || typeof directory !== 'string' || directory.length === 0 ||
        directory.length > 4096 ||
        directory.includes('\0') || inspections === maxInspections) fail('HostJournalDirectoryUnavailable');
    // Charge before the first fallible current/open callback. A known refusal,
    // closed FD or collected wrapper does not replenish this original view's
    // finite native-wrapper/name-buffer construction history.
    inspections++;
    active = true;
    let original: unknown, closeAttempted = false, closeOutcome: unknown, closeFailure: unknown;
    let primary: unknown, failed = false, entries: (Buffer | string)[] | undefined;
    const closeOriginal = () => {
      if (original === undefined || closeAttempted) return;
      // Latch BEFORE entering the same native original. A consumed descriptor
      // is never retried, including when the callback throws or reenters.
      closeAttempted = true;
      try {
        const observed = apply(close as Method, native, [original]);
        const outcome = own(observed, 'outcome');
        if (outcome !== 'closed' && outcome !== 'unknown') {
          fail('HostJournalDirectoryCloseUnknown');
        }
        closeOutcome = observed;
        if (outcome === 'closed') original = undefined;
      } catch (cause) { closeFailure = cause; }
    };
    try {
      assertCurrent();
      original = apply(open as Method, native, [directory, maxEntries, maxNameBytes, maxWork]);
      if (original === null || typeof original !== 'object') fail('HostJournalDirectoryUnavailable');
      // Retain the acquired original before any post-acquisition fence.
      assertCurrent();
      if (apply(current as Method, native, [original]) !== undefined) fail('HostJournalDirectoryUnavailable');
      entries = [];
      const seen = new NativeSet<string>();
      let work = 0;
      for (;;) {
        assertCurrent();
        const bytes = apply(next as Method, native, [original]);
        if (bytes === null) break;
        if (!isBuffer(bytes) || bytes.length === 0 || bytes.length > maxNameBytes ||
            entries.length === maxEntries || bytes.length >= maxWork - work) {
          fail('HostJournalDirectoryUnavailable');
        }
        work += bytes.length + 1;
        // Emptiness does not require decoding or normalizing an unrelated
        // name. Keep the bounded original bytes so a marker's precedence is
        // not narrowed by a UTF8 condition belonging to the full-name scan.
        if (firstOnly) { apply(push, entries, [bytes]); break; }
        const name: string = apply(decode, decoder, [bytes]);
        if (name === '.' || name === '..' || name.includes('/') || name.includes('\0') ||
            apply(setHas, seen, [name])) fail('HostJournalDirectoryUnavailable');
        apply(setAdd, seen, [name]);
        apply(push, entries, [name]);
      }
      if (apply(current as Method, native, [original]) !== undefined) fail('HostJournalDirectoryUnavailable');
      assertCurrent();
      if (!firstOnly) apply(sort, entries, []);
    } catch (cause) { failed = true; primary = cause; }
    finally { closeOriginal(); active = false; }
    if (original !== undefined) {
      const status = () => {
        void original; void native;
        return freeze({pending: true, outcome: closeOutcome,
          errors: freeze(closeFailure === undefined ? [] : [closeFailure])});
      };
      const carrier = Object.assign(new Error('HostJournalDirectoryCleanupPending', {
        cause: failed ? primary : closeFailure,
      }), {code: 'HostJournalDirectoryCleanupPending', primaryFailure: failed ? primary : closeFailure,
        cleanupPending: true, cleanupHandle: freeze({status, retry: status})});
      // Keep the actual consumed original and captured operations under this
      // unresolved duty. retry is observation only, never another close.
      pendingDuty = carrier;
      throw carrier;
    }
    if (failed) throw primary;
    return entries!;
  };
  const inspect: Inspector = directory => run(directory, false) as readonly string[];
  const first = (directory: string) => {
    const entries = run(directory, true) as readonly Buffer[];
    return entries.length === 0 ? null : entries[0];
  };
  apply(weakSet, inspectors, [inspect, freeze({maxEntries, first})]);
  return inspect;
}

// Membership is only this private view's provenance, not an operational
// admission. The actual Root must still supply the original native module,
// same installation/currentness and complete co-phase backing before use.
export function assertHostJournalDirectoryInspector(inspector: unknown, maxEntries: unknown): asserts inspector is Inspector {
  if (typeof inspector !== 'function' || !integer(maxEntries) || (maxEntries as number) < 1 ||
      (apply(weakGet, inspectors, [inspector]) as InspectorRecord | undefined)?.maxEntries !== maxEntries) fail('HostJournalDirectoryUnavailable');
}

export function inspectHostJournalDirectory(inspector: unknown, directory: string, maxEntries: number): readonly string[] {
  assertHostJournalDirectoryInspector(inspector, maxEntries);
  return apply(inspector, undefined, [directory]);
}

// Same native instance, captured operations, cumulative history and consumed
// close duty as the full scan. A callable/receiver copy cannot select it.
// Only a one-entry view is accepted; this operation issues no new allowance.
// Nonempty returns the original bounded byte Buffer, not a decoded name.
export function inspectHostJournalDirectoryFirstEntry(inspector: unknown, directory: string): Buffer | null {
  assertHostJournalDirectoryInspector(inspector, 1);
  const original: InspectorRecord | undefined = apply(weakGet, inspectors, [inspector]);
  return apply(original!.first, undefined, [directory]);
}

// This is an inspection-work ceiling, not a stored-request limit, format
// rule, physical capacity supplier or permission. Never materialize a complete
// unbounded listing before checking it. Preserve the exact full-name snapshot
// (including unrelated retained entries) for the existing currentness check.
export function journalDirectoryEntries(directory: string, maxInspectionEntries: number, primaryDirectoryInspection: unknown) {
  if (primaryDirectoryInspection !== undefined) {
    return inspectHostJournalDirectory(primaryDirectoryInspection, directory, maxInspectionEntries);
  }
  return inspectJournalDirectory(directory, {maxEntries: maxInspectionEntries,
    unavailableCode: 'ClientRequestJournalInspectionUnavailable',
    cleanupCode: 'ClientRequestJournalInspectionCleanupPending'});
}

export function syncDirectory(path: string) {
  const descriptor = openSync(path, 'r');
  try { fsyncSync(descriptor); }
  finally { closeSync(descriptor); }
}
