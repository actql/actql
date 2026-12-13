import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {NodeModelEvidenceLoan} from './model-entry-journal.mjs';

type Journal = Pick<NodeValuesJournal, 'facts' | 'scopedFacts'>;
type Run = Readonly<{
  compiled: object; request: object; definition: object; waitingDefinition?: object; scope: object; review: object;
  current(): boolean;
  fundBody(bytes: bigint): boolean;
  fundRun(stage: string, bytes: number, retainedLow: number, retainedHigh: number, nodes: number, depth: number): boolean;
  fundNested(bytes: number, nodes: number, depth: number): boolean;
  fundEvidence(bytes: bigint): boolean;
}>;
type GateBody = Readonly<{
  bodyWire: string;
  continuation: string;
  at: string;
  binding: Readonly<{authorization_context_cid: string; environment_binding_cid: string}>;
  authorities: readonly Readonly<{key_id: string; reviewer_id: string}>[];
  decisionSubjectCid: string;
  configurationCid?: string;
}>;
type Waiting = Readonly<{checkpointCid: string; checkpointId: string; runId: string; runState: string}>;
type Checkpoint = Pick<Waiting, 'checkpointCid'>;
type Expected = Pick<Run, 'request' | 'definition'> & {facts: Journal['facts']};
type ObserveCommitted = (checkpointCid: string, expected: Expected) => Waiting | undefined;
type Authority = Pick<Run, 'current'> & Readonly<{
  fund_body: Run['fundBody']; fund_run: Run['fundRun']; fund_nested: Run['fundNested'];
  fund_construction: Run['fundEvidence'];
}>;
type Storage = Parameters<Parameters<NodeModelEvidenceLoan>[0]>[0] & {fund: Run['fundEvidence']};
type Predecessor = Readonly<{previous_id: string; store_binding: string; clock(): bigint}> &
  (Readonly<{lease: object; source_read?: never}> | Readonly<{source_read(): object; lease?: never}>);
type Input = Pick<Run, 'compiled' | 'request' | 'definition' | 'scope' | 'review'> &
  Pick<GateBody, 'continuation' | 'at' | 'authorities' | 'binding'> & Readonly<{
    body: string; decision_subject_cid: string; configuration_cid?: string; replaces?: Predecessor;
  }>;
type Runtime = Readonly<{
  clientCommitNodeModelWaitingCheckpoint(journal: Journal['scopedFacts'], input: Input,
    access: Authority, storage: Storage, reservationLimit: bigint): Readonly<{
      _0: string; _1: string; _2: string; _3: string; _4(at: string): boolean;
    }>;
}>;
const observers = new WeakMap<object, Readonly<{
  facts: Journal['facts']; scope: object; observe: ObserveCommitted;
}>>();
const waitingDecisions = new WeakMap<Checkpoint, (expected: Expected) => Waiting | undefined>();

export function isBoundNodeModelWaitingCheckpoint(
  port: unknown, facts?: Journal['facts'],
): port is ReturnType<typeof bindNodeModelWaitingCheckpoint> {
  const original = typeof port === 'function' ? observers.get(port) : undefined;
  return original !== undefined && (facts === undefined || facts === original.facts);
}

export function bindNodeModelWaitingCheckpointScope(port: object, scope: object): boolean {
  return observers.get(port)?.scope === scope;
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

export function bindNodeModelWaitingCheckpoint(moon: unknown, {facts, scopedFacts}: Journal,
    run: Run, withEvidence: NodeModelEvidenceLoan, now: () => string, onWaiting?: () => void,
    replaces?: Predecessor) {
  const runtime = moon as Runtime;
  const {compiled, request, definition, scope, review} = run;
  const access = {current: run.current, fund_body: run.fundBody, fund_run: run.fundRun, fund_nested: run.fundNested, fund_construction: run.fundEvidence};
  let confirmed: Readonly<{checkpoint: Waiting; observe(): boolean}> | undefined;
  const persist = (gate: GateBody) => withEvidence(evidence => {
    const {continuation, at, binding, authorities, decisionSubjectCid, configurationCid, bodyWire} = gate;
    const result = runtime.clientCommitNodeModelWaitingCheckpoint(scopedFacts,
      {compiled, request, definition: run.waitingDefinition ?? definition, scope, review,
        body: bodyWire, continuation, binding, authorities,
        decision_subject_cid: decisionSubjectCid, configuration_cid: configurationCid, at, replaces},
      access, {...evidence, fund: run.fundEvidence}, BigInt(localSqliteFormat.ordinaryReservationLimit));
    const checkpoint = Object.freeze({checkpointCid: result._0, checkpointId: result._1,
      runId: result._2, runState: result._3});
    confirmed = {checkpoint, observe: () => result._4(now())};
    onWaiting?.();
    return checkpoint;
  });
  const observeCommitted: ObserveCommitted = (checkpointCid, expected) => {
    const saved = confirmed;
    if (saved?.checkpoint.checkpointCid === checkpointCid && expected.facts === facts &&
        expected.request === request && expected.definition === definition && saved.observe()) {
      return saved.checkpoint;
    }
  };
  const port = Object.freeze(persist);
  observers.set(port, {facts, scope, observe: observeCommitted});
  return port;
}
