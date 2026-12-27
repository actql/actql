import {ledgerUsageDiagnostic} from './ledger-usage.mjs';

// Best-effort diagnostics have no authority over execution. One bounded queue
// owns callback delivery; a hung observer occupies its slot until it settles.
// Saturation drops new diagnostics, never starts another unbounded Promise.
type DiagnosticCallback = (name: unknown, detail: unknown, options: {signal: AbortSignal}) => unknown;
type DiagnosticSink = ReturnType<typeof createDiagnosticObserver>;
const sinks = new WeakSet<Function>();
export function createDiagnosticObserver(observe?: unknown, {maxQueued = 32} = {}) {
  if (observe !== undefined && typeof observe !== 'function' ||
      !Number.isSafeInteger(maxQueued) || maxQueued < 0) {
    throw new TypeError('InvalidDiagnosticObserver');
  }
  const queue: {name: unknown; detail: unknown}[] = [];
  let active: AbortController | undefined;
  let closed = false;
  let dropped = 0;
  let failures = 0;
  const pump = () => {
    if (closed || active !== undefined || queue.length === 0) return;
    const item = queue.shift();
    const controller = new AbortController();
    active = controller;
    // The callback is outside the caller's awaited operation. Rejections
    // are consumed, and the physical delivery slot is not released early.
    Promise.resolve().then(() => {
      if (!controller.signal.aborted) {
        return (observe as DiagnosticCallback)(item!.name, item!.detail,
          {signal: controller.signal});
      }
    }).catch(() => { failures++; }).finally(() => {
      active = undefined;
      pump();
    });
  };
  const emit = (name: unknown, detail: unknown) => {
    if (observe === undefined) return;
    if (closed || active !== undefined && queue.length >= maxQueued) {
      dropped++;
      return;
    }
    queue.push({name, detail});
    pump();
  };
  const sink = Object.freeze(Object.assign(emit, {
    status: () => Object.freeze({queued: queue.length,
      active: active === undefined ? 0 : 1, dropped, failures, closed}),
    close() {
      closed = true;
      dropped += queue.length;
      queue.length = 0;
      active?.abort();
    },
  }));
  sinks.add(sink);
  return sink;
}

// Ingress can share a configured callback without building one queue per
// request. Weak ownership does not keep discarded Host installations alive.
const installed = new WeakMap<Function, DiagnosticSink>();
export function diagnosticObserver(observe?: unknown) {
  if (observe === undefined) return createDiagnosticObserver();
  if (typeof observe !== 'function') throw new TypeError('InvalidDiagnosticObserver');
  if (sinks.has(observe)) return observe as DiagnosticSink;
  let sink = installed.get(observe);
  if (sink === undefined || sink.status().closed) {
    sink = createDiagnosticObserver(observe);
    installed.set(observe, sink);
  }
  return sink;
}

type RunStartObserver = (namespaceId: string, authorityScopeCid: string, runDefinitionCid: string) => void;
type RunCleanupObserver = (namespaceId: string, authorityScopeCid: string, runDefinitionCid: string,
  counts: readonly bigint[]) => void;
export function prepareLocalRunObserver(observe: unknown): Readonly<{
  start: RunStartObserver; cleanup: RunCleanupObserver; valuesFailure(detail: string): void;
  preparationCapacityRefused(detail: string): void;
  waitUnavailable(stage: string, reason: string): void; close(): void;
}> | undefined {
  if (observe === undefined) return undefined;
  const sink = createDiagnosticObserver(observe);
  return Object.freeze({
    start(namespaceId, authorityScopeCid, runDefinitionCid) {
      sink('physical_start_reserved', {ref: {namespaceId, authorityScopeCid, runDefinitionCid}});
    },
    cleanup(namespaceId, authorityScopeCid, runDefinitionCid, counts) {
      sink('dispatch_cleanup_completed', {ref: {namespaceId, authorityScopeCid, runDefinitionCid},
        resourceUsage: ledgerUsageDiagnostic(counts)});
    },
    valuesFailure(detail) {
      sink('dispatch_failed', JSON.parse(detail));
    },
    preparationCapacityRefused(detail) {
      sink('preparation_capacity_refused', Object.freeze(JSON.parse(detail)));
    },
    waitUnavailable(stage, reason) {
      sink('run_wait_unavailable', {stage, reason});
    },
    close: sink.close,
  });
}
