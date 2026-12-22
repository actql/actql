import {prepareLocalRunObserver} from '../host-common/diagnostic-observer.mjs';
import {installHostObservation, observationTraceParent, snapshotObservationContext, type ObservationStorage} from '../host-common/observation.mjs';
import type {HostObservationConnection} from '../../packages/local-node/observation.js';

export type InstalledOperationObservation = <Result>(operation: 'submit' | 'read',
  headers: Readonly<{traceparent?: unknown}> | undefined, work: () => Promise<Result>) => Promise<Result>;

type InstalledObservedRunFact =
  | Readonly<{event: 'task_started'; task: number}>
  | Readonly<{event: 'task_completed'; task: number; durationMs: number}>
  | Readonly<{event: 'result_committed'}>
  | Readonly<{event: 'owner_observed'; outcome: string; revision: bigint; physicalStop: boolean;
      ownerFactKey: string; returnedRows: number | undefined}>;

export function prepareInstalledHostObserver(observe: unknown, connection: HostObservationConnection | undefined) {
  const diagnostics = prepareLocalRunObserver(observe);
  if (connection === undefined) return diagnostics;
  let projection: ReturnType<typeof installHostObservation>;
  const reference = (namespaceId: string, authorityScopeCid: string, runDefinitionCid: string) =>
    ({namespaceId, authorityScopeCid, runDefinitionCid});
  return Object.freeze({
    openObservation(
      initialize: (namespace: string, scopeCid: string, definition: string, request: string, scope: string,
        revision: string, context: string | undefined, maxRuns: number) => boolean,
      consume: (namespace: string, scopeCid: string, definition: string, scope: string, revision: string,
        bytes: bigint, maxRecords: bigint, maxBytes: bigint, ownerFact: string | undefined) =>
          Readonly<{_0: number; _1: string | undefined}> | undefined,
      runId: (namespace: string, scopeCid: string, definition: string) => string | undefined,
    ) {
      const storage: ObservationStorage = {
        initialize({ref, requestId, scope, revision, context, maxRuns = 1024}) {
          const trace = snapshotObservationContext(context);
          if (!initialize(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid,
            requestId, scope, revision, trace === undefined ? undefined : JSON.stringify(trace), maxRuns)) {
            throw new Error('ObservationBudgetUnavailable');
          }
        },
        consume({ref, scope, revision, bytes, maxRecords, maxBytes, ownerFactKey}) {
          const result = consume(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid,
            scope, revision, BigInt(bytes), BigInt(maxRecords), BigInt(maxBytes), ownerFactKey);
          if (result === undefined) return undefined;
          const {_0: status, _1: trace} = result;
          if (status === 0) return {accepted: false};
          if (status === 2) return {accepted: false, repeated: true};
          if (status !== 1) return undefined;
          const context = trace === undefined ? undefined : snapshotObservationContext(JSON.parse(trace));
          return context === undefined ? {accepted: true} : {accepted: true, context};
        },
      };
      try {
        projection = installHostObservation(connection, {
          journal: {observationStorage: () => storage},
          runId: ref => runId(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid),
        });
        return true;
      } catch { return false; }
    },
    async observeOperation<Result>(operation: 'submit' | 'read', headers: Readonly<{traceparent?: unknown}> | undefined,
      work: () => Promise<Result>): Promise<Result> {
      if (projection === undefined || (operation === 'read' && !projection.canMeasureRows())) return work();
      // Preserve the admitted caller for these original facts. Check and the
      // physical task already own their spans.
      const trace = headers === undefined ? undefined : observationTraceParent(headers) ?? null;
      return await projection.run(operation, trace, work, {segments: false});
    },
    bindObservation(emit: () => void) { return projection?.bindCurrentObservation(emit) ?? emit; },
    emitRunFact(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string, fact: InstalledObservedRunFact) {
      if (projection === undefined) return;
      const ref = reference(namespaceId, authorityScopeCid, runDefinitionCid);
      switch (fact.event) {
        case 'task_started':
          projection.emit('compute', fact.event, {ref, task: fact.task});
          break;
        case 'task_completed':
          projection.emit('compute', fact.event, {ref, task: fact.task, outcome: 'succeeded'},
            {durationMs: projection.canMeasure('compute') ? fact.durationMs : undefined});
          break;
        case 'result_committed':
          projection.emit('publication', fact.event, {ref, outcome: 'succeeded'});
          break;
        case 'owner_observed': {
          const emitted = projection.emit('run', fact.event, {ref, outcome: fact.outcome,
            revision: Number(fact.revision), physicalStop: fact.physicalStop ? 'confirmed' : undefined},
            {ownerFactKey: fact.ownerFactKey});
          if (emitted && fact.returnedRows !== undefined) {
            projection.diagnostic('selected_rows_observed', {ref, selection: 'run-definition',
              rowKind: 'run', returnedRows: fact.returnedRows, coverage: 'selected-returned'});
          }
          break;
        }
      }
    },
    resourceObserver() {
      const original = projection;
      if (!original?.canMeasureResources()) return undefined;
      return (namespaceId: string, authorityScopeCid: string, runDefinitionCid: string, values: readonly bigint[]) =>
        original.captureManagedRun(reference(namespaceId, authorityScopeCid, runDefinitionCid), () => values)?.();
    },
    accepted(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string, requestId: string) {
      const ref = reference(namespaceId, authorityScopeCid, runDefinitionCid);
      projection?.accepted({ref, inserted: true}, requestId);
      projection?.diagnostic('definition_admitted', {ref});
    },
    start(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string) {
      diagnostics?.start(namespaceId, authorityScopeCid, runDefinitionCid);
    },
    cleanup(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string, counts: readonly bigint[]) {
      diagnostics?.cleanup(namespaceId, authorityScopeCid, runDefinitionCid, counts);
    },
    valuesFailure: diagnostics?.valuesFailure,
    observeStart(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string) {
      projection?.diagnostic('physical_start_reserved', {ref: reference(namespaceId, authorityScopeCid, runDefinitionCid)});
    },
    observeCleanup(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string) {
      projection?.diagnostic('dispatch_cleanup_completed', {ref: reference(namespaceId, authorityScopeCid, runDefinitionCid)});
    },
    observeCheck(verdict: string, outcome: string, durationMs: number, traceparent: string | undefined) {
      try {
        // HTTPS without a valid header has no parent. Local can use the
        // application context supplied by its observation connection.
        projection?.checkCompleted(verdict, outcome, durationMs,
          traceparent === undefined ? undefined : observationTraceParent({traceparent}) ?? null);
      } catch { /* Observation cannot replace the checked reply. */ }
    },
    noteObservationLoss() { projection?.noteLoss(); },
    async drainObservation() {
      try {
        await projection?.close();
        return (projection?.status().active ?? 0) === 0;
      } catch { return false; }
    },
    close() { diagnostics?.close(); },
  });
}
