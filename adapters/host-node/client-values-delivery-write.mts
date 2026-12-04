import {runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import type {NodeSqliteRecordWriteLoan, NodeSqliteWriteOutcome} from '../host-common/sqlite-transaction.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {PublicationRead} from './client-saved-run-original.mjs';
import type {bindLocalSqliteRecordRows} from '../store-local/local-sqlite-record-rows.mjs';

type Rows = ReturnType<typeof bindLocalSqliteRecordRows>;
type WriteRows = Pick<Rows, 'readPublicationEvidenceUsage' |
  'reservation' | 'namespaceUsage' | 'storeUsage' | 'insertReservation' | 'insertNamespaceUsage' |
  'replaceNamespaceUsage' | 'replaceStoreUsage' | 'recordWriteLoan'>;

function fail(): never {
  throw Object.assign(new Error('ClientNodeDeliveryStorageOriginalChanged'), {code: 'ClientNodeDeliveryStorageOriginalChanged'});
}

type NodeDeliveryOperation = Readonly<{
  clock: object; requestedAt: string; resultName: string; format: string; principal: string; purpose: string;
  attemptId: string; maxBytes: number; maxResults: number;
}>;
type OriginalDeliveryPreparation = object & Readonly<{then?: never}>;
type Runtime = Readonly<{
  clientStageNodeValuesSdkFirstDelivery(saved: object, account: unknown, owner: object, view: object,
    clock: object, requestedAt: string, resultName: string, format: string, principal: string,
    purpose: string, attemptId: string, maxBytes: number, maxResults: number, maxReservations: number,
    read: PublicationRead, rows: WriteRows, write: NodeSqliteRecordWriteLoan,
    current: () => boolean): unknown;
  clientRequireNodeValuesSdkFirstWrite(outcome: NodeSqliteWriteOutcome): void;
  clientAcknowledgeNodeValuesSdkFirstDelivery(original: OriginalDeliveryPreparation,
    outcome: NodeSqliteWriteOutcome, returned: boolean): boolean;
}>;

export function bindNodeValuesDeliveryRuntime(moon: unknown) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientStageNodeValuesSdkFirstDelivery !== 'function' ||
      typeof runtime.clientAcknowledgeNodeValuesSdkFirstDelivery !== 'function' ||
      typeof runtime.clientRequireNodeValuesSdkFirstWrite !== 'function') fail();
  return Object.freeze({
    stage(logical: Readonly<{saved: object; account: unknown; owner: object; view: object}>,
      operation: NodeDeliveryOperation, rows: WriteRows, read: PublicationRead,
      current: () => boolean): OriginalDeliveryPreparation {
      const {saved, account, owner, view} = logical;
      const {clock, requestedAt, resultName, format, principal, purpose, attemptId, maxBytes, maxResults} = operation;
      const staged = checked(runtime.clientStageNodeValuesSdkFirstDelivery(saved, account, owner, view,
        clock, requestedAt, resultName, format, principal, purpose, attemptId, maxBytes, maxResults,
        localSqliteFormat.ordinaryReservationLimit, read, rows, rows.recordWriteLoan(), current));
      const result = runtimeUnboxedReferenceOption(staged);
      if (result === undefined) {
        throw Object.assign(new Error('ResultUnavailable'), {code: 'ResultUnavailable'});
      }
      if (typeof result !== 'object' || result === null || Reflect.has(result, 'then')) return fail();
      return result as OriginalDeliveryPreparation;
    },
    requireWrite(outcome: NodeSqliteWriteOutcome): void {
      runtime.clientRequireNodeValuesSdkFirstWrite(outcome);
    },
    acknowledge(original: OriginalDeliveryPreparation, outcome: NodeSqliteWriteOutcome, returned: boolean): undefined {
      if (runtime.clientAcknowledgeNodeValuesSdkFirstDelivery(original, outcome, returned) !== true) return fail();
      return undefined;
    },
  });
}
