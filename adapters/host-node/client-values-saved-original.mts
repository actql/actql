import {runtimeField, runtimeIsError} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, journalNonnegativeI64} from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {bindLocalSqliteStore} from '../store-local/local-sqlite-store.mjs';
import type {NodeValuesInstalledPolicy} from './client-values-journal-adoption.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';

type Store = Pick<ReturnType<typeof bindLocalSqliteStore>, 'readStamped'>;
type ReadRows = Parameters<Parameters<Store['readStamped']>[0]>[0];
type Reference = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;
type FundDecode = (stage: string, sourceBytes: number, retainedLow: number, retainedHigh: number,
  nodes: number, depth: number) => boolean;
type Funding = Readonly<{
  body: Parameters<typeof bindDeliveryStorageRead>[1];
  submission: FundDecode;
  run: FundDecode;
  taskMaterials(growth: bigint): boolean;
}>;
export type SavedReadPoint = Readonly<{key: Readonly<{namespace: string; key: string}>}> &
  (Readonly<{kind: 'absent'}> | Readonly<{kind: 'present'; revision: bigint; body: Uint8Array}>);
type RetainPoint = (point: SavedReadPoint) => void;
type ReadOriginal = (namespace: string, scope: string, definition: string, policy: object,
    read: (namespace: string, key: string, low: number, high: number,
      found: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
      missing: SynchronousRuntimeData) => SynchronousRuntimeData,
    fundSubmission: FundDecode, fundRun: FundDecode,
    fundTaskMaterials: (low: number, high: number) => boolean, current: () => boolean) => unknown;
type Runtime = Readonly<{
  clientReadNodeValuesSavedOriginal: ReadOriginal;
  clientReadNodeValuesAttachOriginal: ReadOriginal;
}>;

function readOriginal(select: ReadOriginal, ref: Reference, rows: ReadRows,
  current: () => boolean, fund: Funding, installedPolicy: NodeValuesInstalledPolicy, retainPoint?: RetainPoint) {
  const read = bindDeliveryStorageRead(rows, fund.body);
  let taskMaterialsPeak = 0n;
  return select(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, installedPolicy.original,
    (namespace, key, low, high, found, missing) => {
      const value = read(namespace, key, [low, high]);
      if (retainPoint !== undefined) {
        retainPoint(value === undefined ? {kind: 'absent', key: {namespace, key}} : {
          kind: 'present', key: {namespace, key}, revision: journalNonnegativeI64(value.revision), body: value.body,
        });
      }
      return value === undefined ? missing : found(value.key, ...value.revision, value.body);
    }, fund.submission, fund.run, (low, high) => {
      // Common's quotes include the work and material already live in this
      // read. The existing workspace adds each charge, so reserve its growth.
      const peak = journalNonnegativeI64([low, high]);
      if (peak <= taskMaterialsPeak) return true;
      if (!fund.taskMaterials(peak - taskMaterialsPeak)) return false;
      taskMaterialsPeak = peak;
      return true;
    }, () => {
      rows.matchExact([]);
      return current() === true;
    });
}

export function bindNodeValuesSavedRead(moon: unknown) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientReadNodeValuesSavedOriginal !== 'function') {
    throw new TypeError('ClientNodeValuesSavedOriginalUnavailable');
  }
  return (ref: Reference, rows: ReadRows, current: () => boolean, fund: Funding,
    installedPolicy: NodeValuesInstalledPolicy, retainPoint?: RetainPoint) => {
    if (current() !== true) throw new Error('ClientNodeValuesCurrentRefused');
    const result = checked(readOriginal(runtime.clientReadNodeValuesSavedOriginal, ref, rows, current, fund,
      installedPolicy, retainPoint));
    const snapshot = runtimeField(result, 0);
    const policy = runtimeField(result, 1);
    const observation = runtimeField(result, 2);
    if (snapshot === null || typeof snapshot !== 'object' || policy === null || typeof policy !== 'object' ||
        observation === null || typeof observation !== 'object') {
      throw new TypeError('InvalidClientNodeValuesSavedOriginal');
    }
    const original = runtimeField(result, 3);
    if (original === null || typeof original !== 'object' || Reflect.has(original, 'then')) {
      throw new TypeError('InvalidClientNodeValuesSavedOriginal');
    }
    return Object.freeze({snapshot, policy, observation, original});
  };
}

const attachLookupFailure = (code: string, cause?: unknown) => Object.assign(
  new Error(code, {cause}), {code});

export function installNodeValuesAttachOriginal(moon: unknown,
  journal: Pick<NodeValuesJournal, 'store' | 'withPublisherInstallation'>) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientReadNodeValuesAttachOriginal !== 'function') {
    throw new TypeError('ClientNodeValuesAttachOriginalUnavailable');
  }
  return (ref: Reference, current: () => boolean, fund: Funding) => {
    try {
      return journal.withPublisherInstallation(moon, (_, policy) => {
        if (policy === undefined) throw new TypeError('ClientNodeValuesAttachOriginalUnavailable');
        return journal.store.readStamped(rows => {
          const raw = readOriginal(runtime.clientReadNodeValuesAttachOriginal, ref, rows, current, fund, policy);
          if (runtimeIsError(raw)) {
            const reason = runtimeField(raw, 0);
            if (reason === 1 || reason === 3) return undefined;
            if (reason === 2) throw attachLookupFailure('ClientRequestJournalCorrupt');
          }
          const result = checked(raw);
          const runDefinition = runtimeField(result, 0);
          const low = runtimeField(result, 1), high = runtimeField(result, 2);
          if (runDefinition === null || typeof runDefinition !== 'object' ||
              typeof low !== 'number' || typeof high !== 'number') {
            throw attachLookupFailure('ClientRequestJournalCorrupt');
          }
          const revision = Number(journalNonnegativeI64([low, high]));
          if (!Number.isSafeInteger(revision)) throw attachLookupFailure('ClientRequestJournalCorrupt');
          return Object.freeze({ref, durability: 'durable' as const, revision, runDefinition});
        });
      });
    } catch (error) {
      const code = (error as {code?: unknown} | undefined)?.code;
      if (code === 'ClientRequestJournalCorrupt') throw error;
      throw attachLookupFailure('ClientRequestLookupUnknown', error);
    }
  };
}

export function installNodeValuesSavedOriginal(moon: unknown,
  journal: Pick<NodeValuesJournal, 'store' | 'withPublisherInstallation'>) {
  const read = bindNodeValuesSavedRead(moon);
  return (ref: Reference, current: () => boolean, fund: Funding) => {
    if (current() !== true) throw new Error('ClientNodeValuesCurrentRefused');
    return journal.withPublisherInstallation(moon, (_, policy) => {
      if (policy === undefined) throw new TypeError('ClientNodeValuesSavedOriginalUnavailable');
      return journal.store.readStamped((rows, stamp) => Object.freeze({...read(ref, rows, current, fund, policy), stamp}));
    });
  };
}
