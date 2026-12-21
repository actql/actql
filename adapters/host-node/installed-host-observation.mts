import {pathToFileURL} from 'node:url';
import {prepareLocalRunObserver} from '../host-common/diagnostic-observer.mjs';
import {installHostObservation} from '../host-common/observation.mjs';
import {localSqliteObservationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {createJournalObservationConnection} from './client-request-journal-sql.mjs';
import type {HostObservationConnection} from '../../packages/local-node/observation.js';

type ObservationRuntime = Readonly<{
  clientNodeObservationRequestId(wire: string, authorityScopeCid: string): string | undefined;
  clientNodeObservationRunId(wire: string, definitionCid: string, namespaceId: string): string | undefined;
}>;

function hasObservationOriginals(runtime: object): runtime is ObservationRuntime {
  return 'clientNodeObservationRequestId' in runtime && typeof runtime.clientNodeObservationRequestId === 'function' &&
    'clientNodeObservationRunId' in runtime && typeof runtime.clientNodeObservationRunId === 'function';
}

export function prepareInstalledHostObserver(observe: unknown, connection: HostObservationConnection | undefined,
  originals: object | undefined) {
  const diagnostics = prepareLocalRunObserver(observe);
  if (connection === undefined) return diagnostics;
  let journal: ReturnType<typeof createJournalObservationConnection> | undefined;
  let projection: ReturnType<typeof installHostObservation>;
  const reference = (namespaceId: string, authorityScopeCid: string, runDefinitionCid: string) =>
    ({namespaceId, authorityScopeCid, runDefinitionCid});
  return Object.freeze({
    openObservation(path: string, maxDatabaseBytes: bigint | undefined, current: () => boolean) {
      if (journal !== undefined || originals === undefined || !hasObservationOriginals(originals) || !current()) return false;
      const file = pathToFileURL(path);
      file.searchParams.set('mode', 'rw');
      const assertCurrent = () => {
        if (!current()) throw new Error('ObservationBudgetUnavailable');
        return undefined;
      };
      // This lender can only issue the fixed observation/identity statements.
      // The native Pager still uses the selected Host's own database ceiling.
      const selected = createJournalObservationConnection(file.href, assertCurrent, assertCurrent,
        {maxPreparedStatements: 16, maxSqlBytes: 4096, maxTotalSqlBytes: 32768},
        {maxParameters: 8, maxParameterBytes: 4096, maxResultRows: 10}, undefined,
        maxDatabaseBytes === undefined ? undefined : Number(maxDatabaseBytes), database => {
          const request = database.prepare(localSqliteObservationFormat.readRunRequest);
          const definition = database.prepare(localSqliteObservationFormat.readRunDefinition);
          return {
            prepareRequest: () => ref => {
              const wire = request.get(ref.runDefinitionCid, ref.namespaceId)?.request;
              return typeof wire === 'string' ? originals.clientNodeObservationRequestId(wire, ref.authorityScopeCid) : undefined;
            },
            runId(ref) {
              const wire = definition.get(ref.runDefinitionCid, ref.namespaceId)?.definition;
              return typeof wire === 'string' ? originals.clientNodeObservationRunId(wire, ref.runDefinitionCid, ref.namespaceId) : undefined;
            },
          };
        });
      journal = selected;
      try {
        projection = installHostObservation(connection, {
          journal: {
            observationStorage() {
              const {initialize, consume} = selected.observationStorage();
              return {initialize, consume};
            },
            observationCleanupPending: () => !selected.observationDatabaseClosed,
          },
          runId: ref => selected.observationStorage().runId?.(ref),
        });
        return true;
      } catch { return false; }
    },
    accepted(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string, requestId: string) {
      const ref = reference(namespaceId, authorityScopeCid, runDefinitionCid);
      projection?.accepted({ref, inserted: true}, requestId);
      projection?.diagnostic('definition_admitted', {ref});
    },
    start(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string) {
      diagnostics?.start(namespaceId, authorityScopeCid, runDefinitionCid);
      projection?.diagnostic('physical_start_reserved', {ref: reference(namespaceId, authorityScopeCid, runDefinitionCid)});
    },
    cleanup(namespaceId: string, authorityScopeCid: string, runDefinitionCid: string, counts: readonly bigint[]) {
      diagnostics?.cleanup(namespaceId, authorityScopeCid, runDefinitionCid, counts);
      projection?.diagnostic('dispatch_cleanup_completed', {ref: reference(namespaceId, authorityScopeCid, runDefinitionCid)});
    },
    async drainObservation() {
      try {
        await projection?.close();
        return (projection?.status().active ?? 0) === 0;
      } catch { return false; }
    },
    closeObservationStorage() {
      try { journal?.closeObservationStorage(); return true; }
      catch { return false; }
    },
    close() { diagnostics?.close(); },
  });
}
