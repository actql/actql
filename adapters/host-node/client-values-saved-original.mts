import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead} from '../host-common/runtime-result-delivery-control.mjs';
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
}>;
type Runtime = Readonly<{
  clientReadNodeValuesSavedOriginal(namespace: string, scope: string, definition: string, policy: object,
    read: (namespace: string, key: string, low: number, high: number,
      found: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
      missing: SynchronousRuntimeData) => SynchronousRuntimeData,
    fundSubmission: FundDecode, fundRun: FundDecode, current: () => boolean): unknown;
}>;

export function bindNodeValuesSavedRead(moon: unknown) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientReadNodeValuesSavedOriginal !== 'function') {
    throw new TypeError('ClientNodeValuesSavedOriginalUnavailable');
  }
  return (ref: Reference, rows: ReadRows, current: () => boolean, fund: Funding,
    installedPolicy: NodeValuesInstalledPolicy) => {
    if (current() !== true) throw new Error('ClientNodeValuesCurrentRefused');
    const read = bindDeliveryStorageRead(rows, fund.body);
    const result = checked(runtime.clientReadNodeValuesSavedOriginal(
      ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid, installedPolicy.original,
      (namespace, key, low, high, found, missing) => {
        const value = read(namespace, key, [low, high]);
        return value === undefined ? missing : found(value.key, ...value.revision, value.body);
      }, fund.submission, fund.run, () => {
        rows.matchExact([]);
        return current() === true;
      }));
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
