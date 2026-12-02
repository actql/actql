import {runtimeField, runtimeIsError} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, stageSdkDeliveryStoragePlan} from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';

type Facts = NodeValuesJournal['facts'];
type Rows = Parameters<Parameters<Facts['read']>[0]>[0];
type ReadBody = (namespace: string, key: string, low: number, high: number,
  present: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
  absent: SynchronousRuntimeData) => SynchronousRuntimeData;
type Visit = Parameters<typeof stageSdkDeliveryStoragePlan>[1];
type Observe = (read: ReadBody, current: Run['current']) => unknown;
type FundWire = (bytes: number, nodes: number, depth: number) => boolean;
type Run = Readonly<{
  compiled: object; request: object; definition: object;
  current(): boolean;
  fundBody: Parameters<typeof bindDeliveryStorageRead>[1];
  fundRun(stage: string, bytes: number, retainedLow: number, retainedHigh: number, nodes: number, depth: number): boolean;
  fundArtifact: FundWire;
  fundCheckpoint(): boolean;
  fundEncode: FundWire;
}>;
type GateBody = Readonly<{
  scope: object; review: object; bodyWire: string; at: string;
  binding: Readonly<{authorizationContextCid: string; environmentBindingCid: string}>;
}>;
type Waiting = Readonly<{checkpointCid: string; checkpointId: string; runId: string; runState: string}>;
type Checkpoint = Pick<Waiting, 'checkpointCid'>;
type Expected = Pick<Run, 'request' | 'definition'> & {facts: Facts};
type ObserveCommitted = (checkpointCid: string, expected: Expected) => Waiting | undefined;
const observers = new WeakMap<object, {facts: Facts; observe: ObserveCommitted; scope?: object}>();
const waitingDecisions = new WeakMap<Checkpoint, (expected: Expected) => Waiting | undefined>();

export function isBoundNodeModelWaitingCheckpoint(
  port: unknown, facts?: Facts,
): port is ReturnType<typeof bindNodeModelWaitingCheckpoint> {
  const original = typeof port === 'function' ? observers.get(port) : undefined;
  return original !== undefined && (facts === undefined || facts === original.facts);
}

export function bindNodeModelWaitingCheckpointScope(port: object, scope: object): boolean {
  const original = observers.get(port);
  if (original === undefined || (original.scope !== undefined && original.scope !== scope)) return false;
  original.scope = scope;
  return true;
}

export function bindNodeModelWaitingDecision(
  checkpoint: Checkpoint, port: ReturnType<typeof bindNodeModelWaitingCheckpoint>,
): void {
  const original = observers.get(port);
  if (original === undefined || waitingDecisions.has(checkpoint)) {
    throw new Error('ModelWaitingCheckpointOriginalUnavailable');
  }
  const checkpointCid = checkpoint.checkpointCid;
  waitingDecisions.set(checkpoint, expected => original.observe(checkpointCid, expected));
}

export function observeNodeModelWaitingDecision(checkpoint: Checkpoint, expected: Expected): Waiting | undefined {
  return waitingDecisions.get(checkpoint)?.(expected);
}

type Runtime = Readonly<{
  clientPrepareNodeModelWaitingCheckpoint(compiled: object, request: object, definition: object,
    scope: object, review: object, bodyWire: string, authorizationContextCid: string,
    environmentBindingCid: string, at: string, read: ReadBody, current: Run['current'],
    fundArtifact: FundWire, fundRun: Run['fundRun'], fundCheckpoint: Run['fundCheckpoint'], fundEncode: FundWire): unknown;
}>;

function waitingOriginal(raw: unknown): Waiting {
  const checkpointCid = runtimeField(raw, 0);
  const checkpointId = runtimeField(raw, 1);
  const runId = runtimeField(raw, 2);
  const runState = runtimeField(raw, 3);
  if (typeof checkpointCid !== 'string' || typeof checkpointId !== 'string' ||
      typeof runId !== 'string' || typeof runState !== 'string') {
    throw new TypeError('InvalidModelWaitingCheckpointOriginal');
  }
  return Object.freeze({checkpointCid, checkpointId, runId, runState});
}

// The existing authorization gate supplies an already chosen Model body and
// owns admission. This transport takes the original Store loan and releases
// the waiting projection only after the exact successors are read back.
export function bindNodeModelWaitingCheckpoint(moon: unknown, {facts}: Pick<NodeValuesJournal, 'facts'>, run: Run) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientPrepareNodeModelWaitingCheckpoint !== 'function') {
    throw new TypeError('ModelWaitingCheckpointJournalUnavailable');
  }
  function readBody(rows: Rows): ReadBody {
    const read = bindDeliveryStorageRead(rows, run.fundBody);
    return (namespace, key, low, high, present, absent) => {
      const row = read(namespace, key, [low, high]);
      return row === undefined ? absent : present(row.key, ...row.revision, row.body);
    };
  }
  function current(rows: Rows): boolean {
    return rows.matchExact([]) && run.current() === true;
  }
  function requireCurrent(rows: Rows): void {
    if (!current(rows)) throw new Error('ModelWaitingCheckpointRunChanged');
  }

  let confirmed: Readonly<{checkpoint: Waiting; read: Observe}> | undefined;
  const persist = (gate: GateBody): Waiting => {
    const scope = observers.get(port)?.scope;
    if (scope !== undefined && gate.scope !== scope) {
      throw new Error('ModelWaitingCheckpointOriginalUnavailable');
    }
    let staged: Observe | undefined;
    let rolledBack = false;
    const observe = (rows: Rows, original: Observe) => {
      requireCurrent(rows);
      const result = waitingOriginal(checked(original(readBody(rows), () => current(rows))));
      requireCurrent(rows);
      return result;
    };
    let original: Observe;
    try {
      const acknowledged = facts.write(rows => {
        requireCurrent(rows);
        const selected = checked(runtime.clientPrepareNodeModelWaitingCheckpoint(run.compiled, run.request,
          run.definition, gate.scope, gate.review, gate.bodyWire, gate.binding.authorizationContextCid,
          gate.binding.environmentBindingCid, gate.at, readBody(rows), () => current(rows),
          run.fundArtifact, run.fundRun, run.fundCheckpoint, run.fundEncode));
        const visit = runtimeField(selected, 0);
        const readBack = runtimeField(selected, 1);
        if (typeof visit !== 'function' || typeof readBack !== 'function') {
          throw new TypeError('InvalidModelWaitingCheckpointPlan');
        }
        stageSdkDeliveryStoragePlan(rows, visit as Visit);
        requireCurrent(rows);
        staged = readBack as Observe;
        return Object.freeze({read: staged});
      }, () => {
        rolledBack = true;
        return undefined;
      });
      original = acknowledged.result.read;
    } catch (primary) {
      const exact = staged;
      if (exact === undefined || rolledBack) throw primary;
      let recovered: Waiting | undefined;
      try {
        const confirmed = facts.recoverConfirmedWrite(primary, rows => {
          recovered = observe(rows, exact);
          return true;
        });
        if (confirmed && recovered !== undefined) {
          return retain(recovered, exact);
        }
      } catch {
        // Preserve the original uncertainty if the exact Read is refused.
      }
      throw primary;
    }
    return retain(facts.read(rows => observe(rows, original)), original);
  };

  function retain(checkpoint: Waiting, read: Observe): Waiting {
    confirmed = {checkpoint, read};
    return checkpoint;
  }

  // The gate projects its result into a new object after an await. A CID can
  // select only this Run's already confirmed write in this bound Journal.
  const observeCommitted: ObserveCommitted = (checkpointCid, expected) => {
    const saved = confirmed;
    if (saved === undefined || saved.checkpoint.checkpointCid !== checkpointCid ||
        expected.facts !== facts || expected.request !== run.request || expected.definition !== run.definition) {
      return undefined;
    }
    return facts.read(rows => {
      if (!current(rows)) return undefined;
      const result = saved.read(readBody(rows), () => current(rows));
      if (runtimeIsError(result) || !current(rows)) return undefined;
      const observed = waitingOriginal(checked(result));
      return observed.checkpointCid === checkpointCid ? observed : undefined;
    });
  };
  const port = Object.freeze(Object.assign(persist, {observeCommitted}));
  observers.set(port, {facts, observe: observeCommitted});
  return port;
}
