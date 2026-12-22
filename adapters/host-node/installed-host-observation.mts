import {prepareLocalRunObserver} from '../host-common/diagnostic-observer.mjs';
import {installHostObservation, observationTraceParent, snapshotObservationContext, type ObservationStorage} from '../host-common/observation.mjs';
import type {HostObservationConnection} from '../../packages/local-node/observation.js';

export type InstalledSubmissionObservation = <Result>(
  headers: Readonly<{traceparent?: unknown}> | undefined, work: () => Promise<Result>) => Promise<Result>;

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
    async observeSubmission<Result>(headers: Readonly<{traceparent?: unknown}> | undefined,
      work: () => Promise<Result>): Promise<Result> {
      if (projection === undefined) return work();
      // Preserve the admitted caller for these original facts. Check and the
      // physical task already own their spans.
      const trace = headers === undefined ? undefined : observationTraceParent(headers) ?? null;
      return await projection.run('submit-intent', trace, work, {segments: false});
    },
    bindObservation(emit: () => void) { return projection?.bindCurrentObservation(emit) ?? emit; },
    observeRunFact(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string,
      event: 'task_started' | 'task_completed' | 'result_committed' | 'owner_observed',
      task: number | undefined, durationMs: number | undefined, outcome: string | undefined,
      revision: bigint | undefined, physicalStop: boolean | undefined, ownerFactKey: string | undefined) {
      const ref = reference(namespaceId, authorityScopeCid, runDefinitionCid);
      if (event === 'owner_observed') {
        projection?.emit('run', event, {ref, outcome, revision: revision === undefined ? undefined : Number(revision),
          physicalStop: physicalStop === true ? 'confirmed' : undefined}, {ownerFactKey});
      } else if (event === 'result_committed') {
        projection?.emit('publication', event, {ref, outcome: 'succeeded'});
      } else {
        projection?.emit('compute', event, {ref, task, outcome: event === 'task_completed' ? 'succeeded' : undefined},
          {durationMs: projection.canMeasure('compute') ? durationMs : undefined});
      }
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
