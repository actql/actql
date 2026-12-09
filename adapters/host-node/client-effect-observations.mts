// Reads only the existing admitted Ledger. No provider, apply, recovery or
// publication hook is supplied; failed physical closes keep their exact owner.
import {existsSync} from 'node:fs';
import {join} from 'node:path';
import {openEffectLedger} from './effect-ledger.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import type {effectApplicationControl} from '../host-common/effect-application-control.mjs';
import type {WireOwnerRef} from '@actql/client-wire';
import type {OwnerObservationControl, OwnerObservationRequest, OwnerObservationSource} from './client-owner-observations.mjs';

type Ledger = ReturnType<typeof openEffectLedger>;
type Control = ReturnType<typeof effectApplicationControl>;
type Moon = Parameters<typeof openEffectLedger>[0]['moon'] & Readonly<{
  clientRequestAuthorityScopeCid(identity: unknown): string;
  clientRequestCallerId(identity: unknown): string;
}>;
type SourceProblem = Extract<OwnerObservationSource, {kind:'problem'}>['problem'];
type Options = Readonly<{moon: Moon; root: string;
  projection: Pick<OwnerObservationControl, 'effectSources' | 'effectState'>;
  authorize(request: OwnerObservationRequest): unknown; maxPending?: number}>;
type CloseOwner = Pick<Ledger, 'close'> | Readonly<{close(): Promise<void>}>;
type OpenFailure = Readonly<{cleanupPending?: boolean; cleanupHandle?: Readonly<{
  retry(): unknown; status(): {pending?: boolean};
}>}>;

type SavedStream = Readonly<{scopeCid: string; streamCid: string}>;
type ReadPage = Extract<OwnerObservationSource, {history: 'formal'}>['readPage'];
type SavedRuntime = Readonly<{
  clientNodeSavedEffectInventory(saved: object, maxWireBytes: number):
    Readonly<{streams: readonly SavedStream[]; limited: boolean}>;
  clientNodeSavedEffectSnapshot(stream: SavedStream): Readonly<{revision: number; state: string}>;
  clientNodeSavedEffectHistory(stream: SavedStream, after: NonNullable<Parameters<ReadPage>[0]['after']> | undefined,
    maxEntries: number, maxWireBytes: number): Awaited<ReturnType<ReadPage>>;
}>;

export function bindSavedEffectObservations(moon: unknown) {
  const runtime = moon as SavedRuntime;
  return (saved: object, maxWireBytes: number,
    authorize: OwnerObservationSource['authorize'], signed: boolean): OwnerObservationSource[] => {
    const inventory = runtime.clientNodeSavedEffectInventory(saved, maxWireBytes);
    const sources = inventory.streams.map((stream): OwnerObservationSource => {
      const source = {
        owner: {kind: 'effect' as const, scopeCid: stream.scopeCid, streamCid: stream.streamCid},
        authorize,
        readSnapshot() {
          const {revision, state} = runtime.clientNodeSavedEffectSnapshot(stream);
          return {revision, value: {state}};
        },
      };
      return signed ? {...source, history: 'formal', readPage: ({after, maxEntries, maxWireBytes}) =>
        runtime.clientNodeSavedEffectHistory(stream, after ?? undefined, maxEntries, maxWireBytes)}
        : {...source, history: 'not_provided'};
    });
    if (inventory.limited) sources.push({kind: 'problem', ownerKind: 'effect', problem: 'limit_exceeded', authorize});
    return sources;
  };
}

export function installClientEffectObservations({moon,root,projection,authorize,maxPending=4}: Options) {
  if (typeof authorize !== 'function' || !Number.isSafeInteger(maxPending) || maxPending < 1 || maxPending > 4) {
    throw new TypeError('InvalidClientEffectObservations');
  }
  const pending=new Set<CloseOwner>(),control: Control=runtimeCore(moon).effectApplicationControl;
  const withLedger=<Value,>(identity: unknown, read: (ledger: Ledger) => Value): Value=>{
    if (pending.size >= maxPending) throw new Error('EffectObservationCleanupPending');
    let ledger: Ledger | undefined;
    try {
      ledger=openEffectLedger({moon,root,authorityScopeCid:moon.clientRequestAuthorityScopeCid(identity),
        callerRequestId:moon.clientRequestCallerId(identity)});
      return read(ledger);
    } catch (failure) {
      if (ledger === undefined && (failure as OpenFailure).cleanupPending === true &&
          typeof (failure as OpenFailure).cleanupHandle?.retry === 'function' && typeof (failure as OpenFailure).cleanupHandle?.status === 'function') {
        pending.add({close:async()=>{await (failure as OpenFailure).cleanupHandle!.retry();
          if((failure as OpenFailure).cleanupHandle!.status().pending !== false)throw failure;}});
      }
      throw failure;
    } finally {
      if (ledger !== undefined) {
        try {ledger.close();}
        catch (failure) {pending.add(ledger);throw failure;}
      }
    }
  };
  return Object.freeze({
    sources(original: Readonly<{requestIdentity:unknown}> | undefined,
      request: OwnerObservationRequest & {maxWireBytes: number}): OwnerObservationSource[] {
      const identity = original?.requestIdentity;
      const hasStore = original !== undefined && existsSync(join(root,'effect-ledger.sqlite3'));
      const scopeCid = hasStore ? control.logicalRequestScopeCid(control.logicalRequestScope(
        moon.clientRequestAuthorityScopeCid(identity), moon.clientRequestCallerId(identity), 256)) : '';
      let page;
      try {if (hasStore) page = withLedger(identity, ledger => ledger.currentScopePage({maxItems:3,maxWireBytes:request.maxWireBytes}));}
      catch { /* The shared projection classifies a failed inventory read. */ }
      const outcome = page?.kind ?? (original === undefined ? 'original_missing' : hasStore ? 'read_failed' : 'store_missing');
      const {owners, problem}: {owners: WireOwnerRef[]; problem: SourceProblem | null} = JSON.parse(
        projection.effectSources(scopeCid, outcome, page?.kind === 'page'
          ? page.entries.map(row => row.logicalItemLocatorCid) : [], page?.kind === 'page' && page.hasMore));
      return owners.map((owner): OwnerObservationSource => ({owner, history:'formal', authorize,
        readSnapshot:()=>withLedger(identity,ledger=>{
          const current=ledger.current(owner.streamCid);
          if (current === undefined)throw new Error('EffectObservationHistoryUnrecoverable');
          const wire = checked(projection.effectState(current.entryJson)) as string;
          return {revision:current.revision,value:JSON.parse(wire)};
        }),
        readPage:options=>withLedger(identity,ledger=>ledger.historyPage(owner.streamCid,options))}))
        .concat(problem === null ? [] : [{kind:'problem',ownerKind:'effect',problem,authorize}]);
    },
    async close() {
      let failure;
      for (const owner of pending) {
        try {await owner.close();pending.delete(owner);}
        catch (error) {failure ??= error;}
      }
      if (failure !== undefined)throw failure;
    },
  });
}
