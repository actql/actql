import {instantiate as instantiateOriginal} from '../../_build/workers/modules/bridge.mjs';
import type {Execution} from '@actql/sdk';

type Result<T> = {$tag: 0} | {$tag: 1; _0: T};
type JournalRow = {body: Uint8Array};
type JournalKey = {namespace_name: string; key: string};
type JournalBodyBatch = {$tag: 0; _0: readonly Result<JournalRow | undefined>[]} | {$tag: 1 | 2 | 3};
type JournalConnection = {
  close(): Result<void>;
  transaction_active(): Result<boolean>;
  transaction_step(step: 0 | 3): {result: Result<unknown>};
  read_row(...parameters: unknown[]): Result<JournalRow | undefined>;
  read_exact_body(...parameters: unknown[]): Result<JournalRow>;
  read_body_batch(...parameters: unknown[]): Result<JournalBodyBatch>;
  mutate_record(mutation: unknown, key: JournalKey, body: Uint8Array, ...rest: unknown[]): Result<unknown>;
};
type Journal = {connect(...parameters: unknown[]): Result<{_0: JournalConnection}>};

type PublicIndex = {
  version: 'actql-public-index-entry/0.1';
  namespace_id: string;
  authority_scope_cid: string;
  run_definition_cid: string;
  result_manifest_cid: string;
};
type Artifact = {logical_result_cid: string; result_artifact_cid: string; actual_row_count: number};
type Manifest = {
  version: 'actql-result-manifest/0.1';
  result_manifest_cid: string;
  results: Record<string, Artifact>;
};

const decoder = new TextDecoder('utf-8', {fatal: true});
type Observation<T> = {record: T; fromRead: boolean};
const indices = new Map<string, Observation<PublicIndex>>();
const manifests = new Map<string, Observation<Manifest>>();
let pauseFinish = false;
let nextStaticPlan: (() => void) | undefined;
type ObserveJournalWrite = (namespace: string, original: {
  key: string; body: Uint8Array; read: () => Uint8Array | undefined;
}) => void;
let observeWrite: ObserveJournalWrite | undefined;
let observeConnection: ((event: 'opened' | 'closed') => void) | undefined;
type HeldJournalClose = {connection?: JournalConnection; attempts: number; returns: number};
let closePause: HeldJournalClose | undefined;

export function pauseNextDeliveryFinish() {
  pauseFinish = true;
}

export function observeJournalWrites(observe: ObserveJournalWrite) {
  observeWrite = observe;
  return () => {observeWrite = undefined;};
}

export function observeJournalConnections(observe: NonNullable<typeof observeConnection>) {
  observeConnection = observe;
  return () => {observeConnection = undefined;};
}

export function observeNextStaticPlan(observe: () => void) {
  nextStaticPlan = observe;
}

// The shared physical transaction enum represents BeginDeferred and Rollback
// as 0 and 3 in the MoonBit JS ABI.
export function holdNextJournalClose() {
  if (closePause) throw new Error('Journal close already held');
  const state: HeldJournalClose = {attempts: 0, returns: 0};
  closePause = state;
  return {
    release() {
      if (!state.connection || state.connection.transaction_step(3).result.$tag !== 1) {
        throw new Error('Read transaction did not return');
      }
    },
    observed: () => ({attempts: state.attempts, returns: state.returns}),
  };
}

function recordKey(namespace: string, scope: string, definition: string) {
  return JSON.stringify([namespace, scope, definition]);
}

function remember(body: Uint8Array, fromRead: boolean) {
  if (body[0] !== 123) return;
  let record: PublicIndex | Manifest | null;
  try {record = JSON.parse(decoder.decode(body));}
  catch {return;}
  if (record?.version === 'actql-public-index-entry/0.1') {
    indices.set(recordKey(record.namespace_id, record.authority_scope_cid, record.run_definition_cid), {record, fromRead});
  } else if (record?.version === 'actql-result-manifest/0.1') {
    manifests.set(record.result_manifest_cid, {record, fromRead});
  }
}

export function observedPublication(ref: Execution['ref'], name = 'answer', requireRead = false) {
  const index = indices.get(recordKey(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid));
  if (!index) return undefined;
  const manifest = manifests.get(index.record.result_manifest_cid);
  if (requireRead && (!index.fromRead || !manifest?.fromRead)) return undefined;
  return {index: index.record, artifact: manifest?.record.results[name]};
}

export function forgetObservedPublication(ref: Execution['ref']) {
  const key = recordKey(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid);
  const index = indices.get(key);
  if (!index) return false;
  indices.delete(key);
  return manifests.delete(index.record.result_manifest_cid);
}

// The installed Workerd bridge supplies the actual Journal and owns every
// operation. Observe the original reads, writes and connection returns.
export function instantiate(
  options: Parameters<typeof instantiateOriginal>[0],
): ReturnType<typeof instantiateOriginal> {
  const original = instantiateOriginal(options);
  return {
    ...original,
    clientInstalledLocalStaticPlan(...parameters) {
      const observe = nextStaticPlan;
      nextStaticPlan = undefined;
      observe?.();
      return original.clientInstalledLocalStaticPlan(...parameters);
    },
    clientInstalledLocalRead(...parameters) {
      if (pauseFinish) {
        pauseFinish = false;
        const finish = parameters[3];
        const signal = parameters[5];
        parameters[3] = async () => {
          if (!signal.aborted) {
            await new Promise<void>(resolve => signal.addEventListener('abort', () => resolve(), {once: true}));
          }
          return finish();
        };
      }
      return original.clientInstalledLocalRead(...parameters);
    },
    clientWorkerdJournal() {
      const journal = original.clientWorkerdJournal() as Journal | undefined;
      if (!journal) return journal;
      const connect = journal.connect;
      let latestOpen: unknown[] | undefined;
      function readStored(key: JournalKey, size: bigint) {
        if (!latestOpen) throw new Error('No read opening of this Journal was observed');
        const reopened = connect.apply(journal, latestOpen);
        if (reopened.$tag !== 1) throw new Error('Could not reopen the observed Journal');
        const connection = reopened._0._0;
        if (connection.transaction_step(0).result.$tag !== 1) throw new Error('Could not open Journal Read');
        try {
          // ReadKey is tag 0 in the shared physical Journal ABI.
          const reply = connection.read_row({$tag: 0, _0: key}, size, false);
          if (reply.$tag !== 1) throw new Error('Could not read the saved original');
          return reply._0?.body;
        } finally {
          const returned = connection.transaction_step(3).result.$tag === 1;
          if (connection.close().$tag !== 1 || !returned) throw new Error('Journal Read did not return');
        }
      }
      journal.connect = function (...parameters) {
        const opened = connect.apply(this, parameters);
        if (opened.$tag === 0) return opened;
        // The latest successful product opening addresses this same memory store.
        latestOpen = parameters;
        const connection = opened._0._0;
        const {close, read_row, read_exact_body, read_body_batch, mutate_record} = connection;
        let heldClose: HeldJournalClose | undefined;
        connection.close = function () {
          const state = heldClose ?? closePause;
          if (!state) return close.call(this);
          if (!state.connection) {
            const active = connection.transaction_active();
            if (active.$tag !== 1 || active._0 || connection.transaction_step(0).result.$tag !== 1) {
              throw new Error('Could not hold an otherwise idle Journal connection');
            }
            state.connection = connection;
          }
          if (state.connection !== connection) return close.call(this);
          heldClose = state;
          state.attempts++;
          const reply = close.call(this);
          if (reply.$tag === 1) {
            state.returns++;
            if (closePause === state) closePause = undefined;
          }
          return reply;
        };
        const observe = observeConnection;
        if (observe) {
          observe('opened');
          const returnConnection = connection.close;
          let acknowledged = false;
          connection.close = function () {
            const reply = returnConnection.call(this);
            if (reply.$tag === 1 && !acknowledged) {
              acknowledged = true;
              observe('closed');
            }
            return reply;
          };
        }
        connection.read_row = function (...parameters) {
          const reply = read_row.apply(this, parameters);
          if (reply.$tag === 1 && reply._0) remember(reply._0.body, true);
          return reply;
        };
        connection.read_exact_body = function (...parameters) {
          const reply = read_exact_body.apply(this, parameters);
          if (reply.$tag === 1) remember(reply._0.body, true);
          return reply;
        };
        connection.read_body_batch = function (...parameters) {
          const reply = read_body_batch.apply(this, parameters);
          if (reply.$tag === 1 && reply._0.$tag === 0) {
            for (const row of reply._0._0) {
              if (row.$tag === 1 && row._0) remember(row._0.body, true);
            }
          }
          return reply;
        };
        connection.mutate_record = function (mutation, key, body, ...rest) {
          const reply = mutate_record.call(this, mutation, key, body, ...rest);
          if (reply.$tag === 1) {
            observeWrite?.(key.namespace_name, {key: key.key, body, read: () => readStored(key, BigInt(body.length))});
            remember(body, false);
          }
          return reply;
        };
        return opened;
      };
      return journal;
    },
  };
}
