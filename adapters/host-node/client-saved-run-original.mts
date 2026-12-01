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
  nested(bytes: number, nodes: number, depth: number): boolean;
}>;
export type SavedReadPoint = Readonly<{key: Readonly<{namespace: string; key: string}>}> &
  (Readonly<{kind: 'absent'}> | Readonly<{kind: 'present'; revision: bigint; body: Uint8Array}>);
type RetainPoint = (point: SavedReadPoint) => void;
type ReadOriginal = (namespace: string, scope: string, definition: string, policy: object,
    read: (namespace: string, key: string, low: number, high: number,
      found: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
      missing: SynchronousRuntimeData) => SynchronousRuntimeData,
    fundSubmission: FundDecode, fundRun: FundDecode,
    fundTaskMaterials: (low: number, high: number) => boolean,
    fundNested: Funding['nested'], current: () => boolean) => unknown;
type Runtime = Readonly<{
  clientReadJournalSavedRunOriginal: ReadOriginal;
  clientJournalSavedRunSupported(saved: object): boolean;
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
    }, fund.nested, () => {
      rows.matchExact([]);
      return current() === true;
    });
}

function journalRuntime(moon: unknown) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientReadJournalSavedRunOriginal !== 'function' ||
      typeof runtime.clientJournalSavedRunSupported !== 'function') {
    throw new TypeError('ClientJournalSavedOriginalUnavailable');
  }
  return runtime;
}

export function bindJournalSavedRunRead(moon: unknown) {
  const runtime = journalRuntime(moon);
  return (ref: Reference, rows: ReadRows, current: () => boolean, fund: Funding,
    installedPolicy: NodeValuesInstalledPolicy, retainPoint?: RetainPoint) => {
    const answer = checked(readOriginal(runtime.clientReadJournalSavedRunOriginal, ref, rows, current, fund,
      installedPolicy, retainPoint));
    const original = runtimeField(answer, 0) as object;
    return Object.freeze({original, snapshot: runtimeField(answer, 1) as object,
      supported: runtime.clientJournalSavedRunSupported(original)});
  };
}

const attachLookupFailure = (code: string, cause?: unknown) => Object.assign(
  new Error(code, {cause}), {code});

export function installJournalSavedRunAttach(moon: unknown,
  journal: Pick<NodeValuesJournal, 'store' | 'withPublisherInstallation'>) {
  const runtime = journalRuntime(moon);
  return (ref: Reference, current: () => boolean, fund: Funding) => {
    try {
      return journal.withPublisherInstallation(moon, (_, policy) => {
        if (policy === undefined) throw new TypeError('ClientJournalSavedOriginalUnavailable');
        return journal.store.readStamped(rows => {
          const raw = readOriginal(runtime.clientReadJournalSavedRunOriginal, ref, rows, current, fund, policy);
          if (runtimeIsError(raw)) {
            const reason = runtimeField(raw, 0);
            if (reason === 1 || reason === 3) return undefined;
            if (reason === 2) throw attachLookupFailure('ClientRequestJournalCorrupt');
          }
          const answer = checked(raw);
          const runDefinition = runtimeField(answer, 2) as object;
          const revision = Number(journalNonnegativeI64([runtimeField(answer, 3) as number, runtimeField(answer, 4) as number]));
          if (!Number.isSafeInteger(revision)) throw attachLookupFailure('ClientRequestJournalCorrupt');
          const supported = runtime.clientJournalSavedRunSupported(runtimeField(answer, 0) as object);
          return Object.freeze({ref, durability: 'durable' as const, revision, runDefinition,
            ...(supported ? {} : {operationUnavailable: true as const})});
        });
      });
    } catch (error) {
      const code = (error as {code?: unknown} | undefined)?.code;
      if (code === 'ClientRequestJournalCorrupt') throw error;
      throw attachLookupFailure('ClientRequestLookupUnknown', error);
    }
  };
}
