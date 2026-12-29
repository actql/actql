import {runtimePair, runtimeTupleFromFields} from './compiler-binding.generated.mjs';
import {pollSdkPreparation, sdkPreparedRequest, prepareSdkTransport,
  startSdkTransport, pollSdkTransport, sdkTransportRawObservation,
  cancelSdkPreparation, cleanupSdkPreparation, progressSdkOriginalIoCleanup,
  retireSdkDecodedResult, sdkOriginalIoObservationAvailable,
  confirmSavedSdkTransportResponse, pollSdkDecode, readSavedSdkReportedResponse,
  type ReportedUsage, type ReportedResponse} from './intercepted-request.mjs';

type TransportOptions = Parameters<typeof prepareSdkTransport>[1];
type RawObservation = NonNullable<ReturnType<typeof sdkTransportRawObservation>>;
type CheckedOriginal = (value: unknown) => unknown;
type StartOriginal = (entry: unknown) => unknown;
type ReadDecoded = (original: unknown, receipt: unknown, bytes: Uint8Array) => unknown;
type StructuredRuntime = ModelRuntime & Readonly<{
  clientProgramModelStructuredRequestPlan(admission: unknown, request: unknown, bytes: bigint,
    tokens: bigint, costUnits: bigint, durationMs: bigint, profile: unknown, installation: unknown,
    start: StartOriginal, readDecoded: ReadDecoded | undefined): unknown;
  clientProgramModelPhysicalSavedStructured(call: unknown, receipt: unknown, bytes: unknown): unknown;
}>;
type StructuredInput = Omit<PhysicalOptions, 'moon'> & {moon: StructuredRuntime};
type RawOwner = Readonly<{
  bindCall(call: unknown): void;
  save(available: boolean, persist: () => ReturnType<PersistRaw>, confirm?: (saved: SavedRaw) => void): void;
  response(): unknown;
  failed(): boolean;
  failure(): unknown;
  fail(cause: unknown, preserve: boolean): void;
  saveStarted(): boolean;
  busy(): boolean;
  reconcile(original: unknown, raw: () => RawObservation | undefined,
    persist: (raw: RawObservation) => ReturnType<PersistRaw>): Promise<SavedRaw>;
  readReconciledUsage(original: unknown, quantum: number, read: (value: unknown) => unknown): unknown;
  retire(): void;
}>;
// Unchecked views of the existing consumed Common calls. These signatures do
// not admit an original, validate a result, or replace any runtime guard.
interface ModelRuntime {
  clientProgramOwnNodeModelRawResponse(sdk: boolean, structured: boolean, wake: () => void): RawOwner;
  clientProgramModelPhysicalUnknown(): unknown;
  clientProgramModelPhysicalPending(): unknown;
  clientProgramModelPhysicalIoObservation?(call: unknown, retired: boolean, observed: unknown): unknown;
  clientProgramModelPhysicalCallForRequest(entry: unknown, request: unknown,
    poll: () => unknown, cancel: () => void, cleanup: () => boolean): unknown;
  clientProgramModelRequestPreflight(advance: () => {_0: boolean; _1: unknown},
    cleanup: () => boolean): unknown;
  clientProgramReadReconciledInferRawUsage(original: unknown, response: unknown, quantum: number): unknown;
}
interface SavedRaw {response?: unknown; receipt?: unknown; bytes?: Uint8Array}
type PersistRaw = (call: unknown, raw: RawObservation, structured?: true) => SavedRaw | PromiseLike<SavedRaw>;
interface PreparationProgress {
  advance(): {kind: string; preparation?: unknown};
  cleanup(): unknown;
}
interface PhysicalOptions {
  moon: ModelRuntime; request: unknown; preparation?: unknown;
  profile: unknown; installation: unknown;
  quantities: {tokens: bigint; costUnits: bigint; durationMs: bigint} | undefined;
  fetch: TransportOptions['fetch'] | undefined;
  responseLimits: TransportOptions['responseLimits'] | undefined;
  persistRaw?: PersistRaw; notify: (() => unknown) | undefined;
  checked: CheckedOriginal | undefined; observeAt: (() => unknown) | undefined;
  cleanupRaw?: (call: unknown) => unknown; preparationProgress?: PreparationProgress;
}
type PreparePlan = (moon: StructuredRuntime, request: unknown, bytes: bigint,
  quantities: NonNullable<PhysicalOptions['quantities']>, profile: unknown,
  installation: unknown, start: StartOriginal, readDecoded?: ReadDecoded) => unknown;

// The admitted selection belongs to the existing installed Provider. The
// runtime still binds this exact Request, Profile, Call, Store and one send.
export function createSdkStructuredModelPreflight(options: StructuredInput, admission: unknown, readReportedUsage?: ReportedUsage,
  readReportedResponse?: ReportedResponse) {
  const moon = options?.moon;
  if (admission === undefined ||
      (readReportedUsage !== undefined && typeof readReportedUsage !== 'function') ||
      (readReportedResponse !== undefined && typeof readReportedResponse !== 'function') ||
      typeof moon?.clientProgramModelStructuredRequestPlan !== 'function' ||
      typeof moon?.clientProgramModelPhysicalSavedStructured !== 'function') {
    throw new TypeError('StructuredSdkPhysicalRuntimeUnavailable');
  }
  return createSdkPhysicalPreflight(options, (runtime, request, bytes, amounts,
    profile, installation, start, readDecoded) =>
    runtime.clientProgramModelStructuredRequestPlan(admission, request, bytes,
      amounts.tokens, amounts.costUnits, amounts.durationMs,
      profile, installation, start, readDecoded), readReportedUsage, readReportedResponse);
}

function createSdkPhysicalPreflight({moon, request, preparation, profile,
  installation, quantities, fetch, responseLimits, persistRaw, notify, checked,
  observeAt, cleanupRaw, preparationProgress}: StructuredInput,
  preparePlan: PreparePlan | undefined, readReportedUsage?: ReportedUsage,
  readReportedResponse?: ReportedResponse) {
  if (typeof moon?.clientProgramOwnNodeModelRawResponse !== 'function' ||
      typeof fetch !== 'function' || typeof persistRaw !== 'function' || typeof cleanupRaw !== 'function' ||
      typeof notify !== 'function' || typeof checked !== 'function' ||
      typeof observeAt !== 'function' ||
      preparationProgress !== undefined && (preparation !== undefined ||
        typeof preparationProgress?.advance !== 'function' ||
        typeof preparationProgress?.cleanup !== 'function')) {
    throw new TypeError('InvalidSdkModelPort');
  }
  let plan: unknown;
  let call: unknown;
  let selectedResponse: unknown;
  let startUnknown = false;
  let preparationTerminal = false;
  let retired = false;
  const wake = () => {
    try { notify!(); } catch { /* Wake is not execution or persistence evidence. */ }
  };
  const rawOwner = moon.clientProgramOwnNodeModelRawResponse(true, true, wake);
  const persist = (raw: RawObservation) => persistRaw!(call, raw, true);
  const readDecoded: ReadDecoded = (original, receipt, bytes) => {
    if (retired || original !== call || pollSdkDecode(preparation).kind !== 'ready') {
      return undefined;
    }
    const report = readSavedSdkReportedResponse(preparation, receipt, bytes,
      readReportedUsage, readReportedResponse);
    return runtimeTupleFromFields({
      0: report.text, 1: report.finish, 2: report.inputTokens, 3: report.outputTokens,
      4: report.model, 5: report.requestId, 6: report.finishReason, 7: report.complete,
      8: report.metadataName, 9: report.metadataValue,
    });
  };
  const pollResponse = () => {
    const response = rawOwner.response();
    if (response !== undefined && !rawOwner.failed() && !startUnknown) {
      try {
        if (selectedResponse !== undefined) return selectedResponse;
        const decoded = pollSdkDecode(preparation);
        if (decoded.kind === 'pending') return moon.clientProgramModelPhysicalPending();
        selectedResponse = checked!(moon.clientProgramModelPhysicalSavedStructured(
          call, (response as SavedRaw).receipt, (response as SavedRaw).bytes));
        return selectedResponse;
      }
      catch (error) {
        // Late binding loss does not erase saved raw custody or recreate Entry.
        // Retain the primary failure and let the original Model hold Unknown.
        rawOwner.fail(error, false);
      }
    }
    if (rawOwner.failed() || startUnknown) return moon.clientProgramModelPhysicalUnknown();
    if (retired) {
      throw Object.assign(new TypeError('ForeignSdkPreparation'), {code: 'ForeignSdkPreparation'});
    }
    const observed = pollSdkTransport(preparation);
    const raw = sdkTransportRawObservation(preparation);
    rawOwner.save(raw !== undefined, () => persist(raw!), saved =>
      confirmSavedSdkTransportResponse(preparation, raw!, saved));
    if (rawOwner.saveStarted()) return moon.clientProgramModelPhysicalPending();
    return observed.kind === 'unknown'
      ? moon.clientProgramModelPhysicalUnknown()
      : moon.clientProgramModelPhysicalPending();
  };
  const poll = () => {
    let io;
    if (!retired && preparation !== undefined) {
      try { io = progressSdkOriginalIoCleanup(preparation); }
      catch { /* Neither failure nor cancellation is a quiescence ACK. */ }
    }
    const observed = pollResponse();
    // The selected Saved SDK transport reports actual physical cleanup separately.
    // SDK true is DATA: the same Common callback still checks Call/Entry/Plan/
    // attempt/reservation before admitting its own internal nominal observation.
    if (io !== undefined &&
        typeof moon.clientProgramModelPhysicalIoObservation === 'function') {
      return moon.clientProgramModelPhysicalIoObservation(call, io === true, observed);
    }
    return observed;
  };
  const cancel = () => {
    if (retired) {
      throw Object.assign(new TypeError('ForeignSdkPreparation'), {code: 'ForeignSdkPreparation'});
    }
    if (preparation !== undefined) cancelSdkPreparation(preparation);
  };
  const cleanup = () => {
    if (retired) return true;
    if (preparation !== undefined) retireSdkDecodedResult(preparation);
    if (preparation !== undefined) {
      try { progressSdkOriginalIoCleanup(preparation); }
      catch { /* Full original cleanup must still settle this duty. */ }
    }
    if (rawOwner.busy()) return false;
    // Every attempted raw save retains its original port until cleanup,
    // including a successful save's local aliases. This does not erase the
    // parent's durable receipt/custody. Failed commit/cleanup stays pending.
    if (rawOwner.saveStarted() || rawOwner.failure() !== undefined) {
      try {
        if (cleanupRaw!(call) !== true) return false;
      } catch { return false; }
    }
    if (preparation !== undefined && !cleanupSdkPreparation(preparation)) return false;
    if (preparationProgress !== undefined) {
      try { if (preparationProgress.cleanup() !== true) return false; }
      catch { return false; }
    }
    rawOwner.retire();
    selectedResponse = undefined;
    call = undefined;
    plan = undefined;
    // Escaped preflight/call closures must not keep the factory's original
    // input or installed callbacks after both original owners acknowledge
    // cleanup. Pending/failed cleanup retains them unchanged for retry.
    // Escaped immutable views and the primary failure retain their own
    // responsibility; clearing these aliases does not mutate those originals.
    request = undefined;
    preparation = undefined;
    preparationProgress = undefined;
    profile = undefined;
    installation = undefined;
    quantities = undefined;
    fetch = undefined;
    responseLimits = undefined;
    persistRaw = undefined;
    notify = undefined;
    checked = undefined;
    observeAt = undefined;
    cleanupRaw = undefined;
    preparePlan = undefined;
    readReportedUsage = undefined;
    readReportedResponse = undefined;
    retired = true;
    return true;
  };
  const start = (entry: unknown) => {
    // Core keeps an entered attempt's original responsibility if it cannot start.
    if (retired || call !== undefined || startUnknown) return undefined;
    call = moon.clientProgramModelPhysicalCallForRequest(entry, request, poll, cancel, cleanup);
    if (call === undefined) { startUnknown = true; return undefined; }
    rawOwner.bindCall(call);
    // Exact fixed transport only, immediately after Common's final gate. No
    // await, notification, user callback or request rebuilding occurs here.
    try { startSdkTransport(preparation); }
    catch { startUnknown = true; }
    return call;
  };
  const advance = (): [boolean, unknown] => {
    if (retired) return [true, undefined];
    if (plan !== undefined) return [true, plan];
    if (preparationTerminal) return [true, undefined];
    if (preparation===undefined && preparationProgress!==undefined) {
      try {
        const projected=preparationProgress.advance();
        if (projected.kind==='pending') return [false,undefined];
        if (projected.kind!=='ready' || projected.preparation===undefined) {
          preparationTerminal=true;
          return [true,undefined];
        }
        preparation=projected.preparation;
      } catch {
        preparationTerminal=true;
        return [true,undefined];
      }
      // SDK async readiness is a later advance, never another Common poll in
      // this same bounded physical-preflight transition.
      return [false,undefined];
    }
    const preparationState = pollSdkPreparation(preparation);
    if (preparationState.kind === 'pending') return [false, undefined];
    if (preparationState.kind !== 'ready') return [true, undefined];
    const original = sdkPreparedRequest(preparation);
    // Freeze fetch/init/bounds before Common consumes its one-shot Entry.
    preparationTerminal = true;
    try {
      prepareSdkTransport(preparation, {fetch, responseLimits, observeAt} as TransportOptions);
      if (sdkOriginalIoObservationAvailable(preparation) &&
          typeof moon.clientProgramModelPhysicalIoObservation !== 'function') {
        throw new TypeError('OriginalSdkPhysicalIoObservationUnavailable');
      }
      plan = checked!(preparePlan!(moon, request, BigInt(original!.requestBytes),
        quantities!, profile, installation, start, readDecoded));
    } catch { return [true, undefined]; }
    return [true, plan];
  };
  // The pinned MoonBit JS tuple ABI is a field record, not a JS Array.
  const preflight = moon.clientProgramModelRequestPreflight(() => {
    const [terminal, physicalPlan] = advance();
    return runtimePair(terminal, physicalPlan);
  }, cleanup);
  return Object.freeze({preflight,
    reconcileRaw(original: unknown) {
      return rawOwner.reconcile(original, () => sdkTransportRawObservation(preparation), persist);
    },
    readReconciledUsage(original: unknown, quantum: number) {
      return rawOwner.readReconciledUsage(original, quantum, value =>
        checked!(moon.clientProgramReadReconciledInferRawUsage(original, value, quantum)));
    },
    rawFailure: rawOwner.failure,
  });
}
