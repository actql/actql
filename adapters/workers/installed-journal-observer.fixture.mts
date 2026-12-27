import {instantiate as instantiateOriginal} from '../../_build/workers/modules/bridge.mjs';
import type {Execution} from '@actql/sdk';

type Result<T> = {$tag: 0} | {$tag: 1; _0: T};
type JournalConnection = {
  close(): Result<void>;
  transaction_active(): Result<boolean>;
  transaction_step(step: 0 | 3): {result: Result<unknown>};
  read_exact_body(...parameters: unknown[]): Result<{body: Uint8Array}>;
  mutate_record(mutation: unknown, key: unknown, body: Uint8Array, ...rest: unknown[]): Result<unknown>;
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
const indices = new Map<string, PublicIndex>();
const manifests = new Map<string, Manifest>();
let pauseFinish = false;
type HeldJournalClose = {connection?: JournalConnection; attempts: number; returns: number};
let closePause: HeldJournalClose | undefined;

export function pauseNextDeliveryFinish() {
  pauseFinish = true;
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

function remember(body: Uint8Array) {
  if (body[0] !== 123) return;
  let record: PublicIndex | Manifest | null;
  try {record = JSON.parse(decoder.decode(body));}
  catch {return;}
  if (record?.version === 'actql-public-index-entry/0.1') {
    indices.set(recordKey(record.namespace_id, record.authority_scope_cid, record.run_definition_cid), record);
  } else if (record?.version === 'actql-result-manifest/0.1') {
    manifests.set(record.result_manifest_cid, record);
  }
}

export function observedPublication(ref: Execution['ref'], name = 'answer') {
  const index = indices.get(recordKey(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid));
  if (!index) return undefined;
  return {index, artifact: manifests.get(index.result_manifest_cid)?.results[name]};
}

// The installed Workerd bridge supplies the actual Journal and owns every
// operation. Observe successful reads and writes of the original wire only.
export function instantiate(
  options: Parameters<typeof instantiateOriginal>[0],
): ReturnType<typeof instantiateOriginal> {
  const original = instantiateOriginal(options);
  return {
    ...original,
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
      journal.connect = function (...parameters) {
        const opened = connect.apply(this, parameters);
        if (opened.$tag === 0) return opened;
        const connection = opened._0._0;
        const {close, read_exact_body, mutate_record} = connection;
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
        connection.read_exact_body = function (...parameters) {
          const reply = read_exact_body.apply(this, parameters);
          if (reply.$tag === 1) remember(reply._0.body);
          return reply;
        };
        connection.mutate_record = function (mutation, key, body, ...rest) {
          const reply = mutate_record.call(this, mutation, key, body, ...rest);
          if (reply.$tag === 1) remember(body);
          return reply;
        };
        return opened;
      };
      return journal;
    },
  };
}
