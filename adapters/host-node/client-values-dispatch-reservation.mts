import {observeOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import type {openLocalPublicationStore} from '../store-local/publication-store.mjs';
import type {RunCancellationFacts} from '../host-common/runtime-run-state-control.mjs';
import {matchesSettledDispatchExecution, type settleOriginalDispatchExecution} from './client-dispatch-cleanup.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, encodeJournalWord64, stageSdkDeliveryStoragePlan} from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {captureOriginalLocalExecutionOwner} from '../store-local/prepared-publication-store-ownership.mjs';
import type {bindLocalSqliteStore} from '../store-local/local-sqlite-store.mjs';
import {matchesNodeValuesFirstWritePlan, type AcceptedNodeValuesFirstWrite,
  type NodeValuesPublicationBinding} from './client-values-first-write.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import {observeNodeModelWaitingDecision} from './model-checkpoint-waiting-journal.mjs';
import type {SourceCaptureStore} from './acquired-effect-continuation.mjs';

type Store = Pick<ReturnType<typeof bindLocalSqliteStore>, 'readStamped' | 'writeStamped'>;
type Rows = Parameters<Parameters<Store['readStamped']>[0]>[0];
type Ref = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;
type FundBody = Parameters<typeof bindDeliveryStorageRead>[1];
type ReadBody = (namespace: string, key: string, low: number, high: number,
  present: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => SynchronousRuntimeData,
  absent: SynchronousRuntimeData) => SynchronousRuntimeData;
type FundDecode = (stage: string, bytes: number, retainedLow: number, retainedHigh: number,
  nodes: number, depth: number) => boolean;
type FundEncode = (bytes: number, nodes: number, depth: number) => boolean;
type VisitStorage = Parameters<typeof stageSdkDeliveryStoragePlan>[1];
type RuntimeObject = object & {then?: never};
type Runtime = Readonly<{
  clientReadNodeValuesPendingStart(accepted: AcceptedNodeValuesFirstWrite, reference: string, request: object,
    read: ReadBody, fundSubmission: FundDecode, current: () => boolean): unknown;
  clientPrepareNodeValuesStartStep(pending: RuntimeObject, request: object, authorized: boolean,
    publication: NodeValuesPublicationBinding, read: ReadBody,
    fundSubmission: FundDecode, fundDecode: FundDecode, fundEncode: FundEncode, current: () => boolean): unknown;
  clientVisitNodeValuesStartStepStorage(step: RuntimeObject, ...callbacks: Parameters<VisitStorage>): boolean;
  clientObserveNodeValuesStartStep(step: RuntimeObject, reference: string, read: ReadBody,
    fundSubmission: FundDecode, current: () => boolean): unknown;
  clientNodeValuesDispatchRevision(dispatch: RuntimeObject): bigint;
}>;
export type NodeValuesPendingStart = Readonly<{
  ref: Ref;
  definition: RuntimeObject;
  pending: RuntimeObject;
}>;
type Reserved = NodeValuesPendingStart & Readonly<{
  kind: 'reserved';
  dispatch: RuntimeObject;
  revision: number;
}>;
export type NodeValuesDispatchReservation = Pick<Reserved, 'ref' | 'dispatch'>;
type PhysicalClaimRuntime = Readonly<{
  clientPrepareNodeValuesPhysicalClaim(pending: RuntimeObject, requested: object, dispatch: RuntimeObject,
    reference: string, token: string, anchorIdentity: string,
    publication: NodeValuesPublicationBinding, read: ReadBody, fundSubmission: FundDecode,
    fundDecode: FundDecode, fundEncode: FundEncode, current: () => boolean, debugEntry?: RuntimeObject,
    sampleProfile?: RuntimeObject): unknown;
  clientVisitNodeValuesPhysicalClaimStorage(claim: RuntimeObject,
    ...callbacks: Parameters<VisitStorage>): boolean;
  clientObserveNodeValuesPhysicalClaim(claim: RuntimeObject, reference: string,
    read: ReadBody, fundSubmission: FundDecode, current: () => boolean): unknown;
  clientNodeValuesPhysicalSampleRevision(claim: RuntimeObject): number;
  clientRecordNodeValuesDebugBoundary(claim: RuntimeObject, boundary: RuntimeObject): boolean;
  clientNodeValuesPreworkCleanupReady(facts: PreworkCustody & Readonly<{execution_bound: boolean}>,
    publicationCommitted: boolean): boolean;
}>;
type StopCauses = Omit<RunCancellationFacts, 'publicationCommitted' |
  'physicalStopConfirmed' | 'cleanupConfirmed' | 'revisionUnchanged'> &
  Readonly<{failureObserved: boolean}>;
type PhysicalExecution = Parameters<typeof settleOriginalDispatchExecution>[1];
type WaitingCheckpoint = Parameters<typeof observeNodeModelWaitingDecision>[0];
type WaitingStop = (row: RuntimeObject) => boolean;
type ObserveWaitingCheckpoint = (checkpointCid: string) => WaitingStop | false | undefined;
type StopStatus = 'observed';
type StopExecutionBinding = (execution: PhysicalExecution, observeWaiting?: ObserveWaitingCheckpoint) =>
  (settled: object, outcome: Readonly<{causes: StopCauses}> |
    Readonly<{checkpoint: WaitingCheckpoint; causes?: StopCauses}>) => Promise<StopStatus>;
type PreworkCustody = Readonly<{
  aborted: boolean;
  source_or_compute_entered: boolean;
  compute_attempted: boolean;
  setup_returned: boolean;
  source_returned: boolean;
  cleanup_returned: boolean;
}>;
type ObserveStopBeforeWork = (causes: StopCauses, observe: () => PreworkCustody) => Promise<StopStatus>;
type Publisher = Pick<Awaited<ReturnType<typeof openLocalPublicationStore>>, 'confirmCommittedIndex'>;
type ObservePublication = (ref: Ref) => boolean | Promise<boolean>;
declare const settledStopBrand: unique symbol;
export type NodeValuesSettledStop = Readonly<{
  ref: Ref;
  publicationCommitted: boolean;
  causes: StopCauses;
  preworkCancellation: boolean;
  waitingStop?: WaitingStop;
  [settledStopBrand]: true;
}>;
const settledStops = new WeakMap<NodeValuesSettledStop, () => RuntimeObject>();

export function borrowNodeValuesSettledStop(stop: NodeValuesSettledStop, ref: Ref): RuntimeObject {
  const borrow = settledStops.get(stop);
  if (borrow === undefined || stop.ref.namespaceId !== ref.namespaceId ||
      stop.ref.authorityScopeCid !== ref.authorityScopeCid ||
      stop.ref.runDefinitionCid !== ref.runDefinitionCid) {
    throw new Error('ClientRunStopCleanupOriginalUnavailable');
  }
  return borrow();
}

type Input = Readonly<{
  requested: object;
  facts: NodeValuesJournal['facts'];
  referenceWire: string;
  ref: Ref;
  current(): boolean;
  selectPublicationBinding(definition: object): NodeValuesPublicationBinding;
  authorizeRunStart(input: Readonly<{ref: Ref; definition: RuntimeObject}>): unknown;
  fundBody: FundBody;
  fundSubmission: FundDecode;
  fundDecode: FundDecode;
  fundEncode: FundEncode;
  settle?(stop: NodeValuesSettledStop): Promise<void>;
}> & (Readonly<{accepted: AcceptedNodeValuesFirstWrite}> |
  Readonly<{committed: NodeValuesPendingStart}>);

function original(value: unknown): RuntimeObject {
  if (typeof value !== 'object' || value === null || Reflect.has(value, 'then')) {
    throw new TypeError('InvalidClientNodeValuesStartOriginal');
  }
  return value as RuntimeObject;
}

export function nodeValuesPendingStart(value: unknown): NodeValuesPendingStart {
  const selected = original(value);
  return Object.freeze({pending: original(runtimeField(selected, 0)), definition: original(runtimeField(selected, 1)),
    ref: Object.freeze({namespaceId: runtimeField(selected, 2) as string,
      authorityScopeCid: runtimeField(selected, 3) as string, runDefinitionCid: runtimeField(selected, 4) as string})});
}

function createRead(rows: Rows, fund: FundBody): ReadBody {
  const read = bindDeliveryStorageRead(rows, fund);
  return (namespace, key, low, high, present, absent) => {
    const selected = read(namespace, key, [low, high]);
    return selected === undefined ? absent : present(selected.key, ...selected.revision, selected.body);
  };
}

function currentLoan(rows: Rows, current: () => boolean) {
  return () => {
    rows.matchExact([]);
    return current() === true;
  };
}

const denied = () => Object.assign(new Error('ClientRunStartDenied'), {code: 'ClientRunStartDenied'});

export function installNodeValuesDispatchReservation(moon: unknown, store: Store) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientReadNodeValuesPendingStart !== 'function' ||
      typeof runtime.clientPrepareNodeValuesStartStep !== 'function' ||
      typeof runtime.clientVisitNodeValuesStartStepStorage !== 'function' ||
      typeof runtime.clientObserveNodeValuesStartStep !== 'function') {
    throw new TypeError('ClientNodeValuesDispatchReservationUnavailable');
  }
  return async (input: Input) => {
    const {requested, referenceWire, current, authorizeRunStart, fundBody, fundSubmission, fundDecode, fundEncode} = input;
    if (current() !== true) throw denied();
    const isCurrent = (rows: Rows) => currentLoan(rows, current);
    const {pending, definition, ref} = 'committed' in input ? input.committed : store.readStamped(rows =>
      nodeValuesPendingStart(checked(runtime.clientReadNodeValuesPendingStart(input.accepted,
        referenceWire, requested, createRead(rows, fundBody), fundSubmission, isCurrent(rows)))));
    if (ref.namespaceId !== input.ref.namespaceId || ref.authorityScopeCid !== input.ref.authorityScopeCid ||
        ref.runDefinitionCid !== input.ref.runDefinitionCid) throw denied();
    let authorized;
    try { authorized = await authorizeRunStart(Object.freeze({ref, definition})); }
    catch { authorized = false; }
    if (authorized !== true || current() !== true) throw denied();

    const step = store.writeStamped(rows => {
      const currentStart = isCurrent(rows);
      const selected = original(checked(runtime.clientPrepareNodeValuesStartStep(pending, requested, true,
        input.selectPublicationBinding(definition), createRead(rows, fundBody), fundSubmission, fundDecode, fundEncode, currentStart)));
      stageSdkDeliveryStoragePlan(rows,
        (guard, mutation) => runtime.clientVisitNodeValuesStartStepStorage(selected, guard, mutation));
      if (!currentStart()) throw denied();
      return selected;
    });
    // An exception from the physical Write is still the original outcome.
    // Reobserving a durable row only supplies this live caller's later claim.
    return store.readStamped(rows => {
      const dispatch = original(checked(runtime.clientObserveNodeValuesStartStep(step,
        referenceWire, createRead(rows, fundBody), fundSubmission, isCurrent(rows))));
      const revision = Number(runtime.clientNodeValuesDispatchRevision(dispatch));
      return Object.freeze({kind: 'reserved' as const, ref, definition, pending, dispatch, revision});
    });
  };
}

type PhysicalClaimInput = Pick<Input, 'requested' | 'facts' | 'referenceWire' | 'current' |
  'selectPublicationBinding' | 'fundBody' | 'fundSubmission' | 'fundDecode' | 'fundEncode' | 'settle'> &
  Readonly<{observePublication?: (ref: Ref) => boolean | Promise<boolean>}>;

type PhysicalEntry<Output> = Readonly<{
  kind: 'entered';
  output: Output;
  sampleRevision: number;
  recordDebugBoundary(boundary: RuntimeObject): void;
  observeStopBeforeWork: ObserveStopBeforeWork;
  observeUnenteredCompute(confirmed: () => boolean, causes: StopCauses): Promise<'observed'>;
}> | Readonly<{kind: 'not_entered'}>;

export type NodeValuesPhysicalContinuation<Output> = (bindStop: StopExecutionBinding,
  committed: RuntimeObject, assertSameOwner: () => void) => Output;
export type BindNodeSourceCaptures = (committed: RuntimeObject, assertSameOwner: () => void) => SourceCaptureStore;

// The installed dispatch supervisor owns scheduling and settlement. This
// continuation supplies the two exact Journal boundaries for one live call.
export function bindNodeValuesDispatch(
  reserve: ReturnType<typeof installNodeValuesDispatchReservation>,
  claim: ReturnType<typeof installNodeValuesPhysicalClaim>,
  input: Input & Pick<PhysicalClaimInput, 'observePublication'> & Readonly<{plan: object; allowPreworkCancellation?: true;
    bindSourceCaptures?: BindNodeSourceCaptures}>,
  stopCauses: (failureObserved: boolean) => Omit<StopCauses, 'failureObserved'>,
  failPreDispatch?: (reserved: NodeValuesDispatchReservation) => void,
) {
  let reservation: Reserved | undefined;
  let reservationAttempted = false;
  let recordDebugBoundary: ((boundary: RuntimeObject) => void) | undefined;
  const matches = (plan: object, request: unknown, ref: Ref) => !reservationAttempted &&
    request === input.requested && ref.namespaceId === input.ref.namespaceId &&
    ref.authorityScopeCid === input.ref.authorityScopeCid && ref.runDefinitionCid === input.ref.runDefinitionCid &&
    ('accepted' in input ? matchesNodeValuesFirstWritePlan(input.accepted, plan, request) : input.plan === plan);
  return Object.freeze({
    matches,
    originalReference() {
      if (reservation === undefined || input.current() !== true) throw denied();
      return input.referenceWire;
    },
    recordDebugBoundary(boundary: RuntimeObject) {
      if (recordDebugBoundary === undefined) throw denied();
      recordDebugBoundary(boundary);
    },
    debugFunding() {
      if (input.current() !== true) throw denied();
      return {
        body: (bytes: bigint) => input.fundBody(encodeJournalWord64(bytes, 'i64')),
        submission: input.fundSubmission,
        run: input.fundDecode,
        construction: (bytes: bigint) => bytes <= 2147483647n && input.fundEncode(Number(bytes), 1, 1),
        nested: input.fundEncode,
      };
    },
    acceptedForObservation: (): AcceptedNodeValuesFirstWrite | undefined => 'accepted' in input ? input.accepted : undefined,
    async reserve(plan: object, request: unknown, ref: Ref) {
      if (!matches(plan, request, ref)) throw denied();
      reservationAttempted = true;
      reservation = await reserve(input);
      return {ref: reservation.ref, revision: reservation.revision};
    },
    recordPreDispatchFailure: failPreDispatch === undefined ? undefined : () => {
      if (reservation === undefined) throw denied();
      failPreDispatch(reservation);
      reservation = undefined;
    },
    claim(debugEntry?: RuntimeObject, sampleProfile?: RuntimeObject) {
      const original = reservation;
      if (original === undefined) throw denied();
      reservation = undefined;
      const entered = claim(original, input, (bindStop, committed, assertSameOwner) => ({
        sourceCaptures: input.bindSourceCaptures?.(committed, assertSameOwner),
        observeStop(execution: PhysicalExecution) {
          const observe = bindStop(execution);
          return (receipt: object, failureObserved: boolean, checkpoint?: WaitingCheckpoint) =>
            observe(receipt, checkpoint === undefined
              ? {causes: Object.freeze({...stopCauses(failureObserved), failureObserved})}
              : {checkpoint});
        },
      }), debugEntry, sampleProfile);
      if (entered.kind !== 'entered') return entered;
      recordDebugBoundary = entered.recordDebugBoundary;
      return Object.freeze({kind: entered.kind, output: entered.output.observeStop,
        sourceCaptures: entered.output.sourceCaptures,
        sampleRevision: entered.sampleRevision,
        observeStopBeforeWork: input.allowPreworkCancellation !== true ? undefined
          : (observe: () => PreworkCustody) =>
            entered.observeStopBeforeWork(Object.freeze({...stopCauses(false), failureObserved: false}), observe),
        observeSourceStop: (confirmed: () => boolean, failureObserved: boolean) =>
          entered.observeUnenteredCompute(confirmed, {...stopCauses(failureObserved), failureObserved}),
      });
    },
  });
}

export function installNodeValuesPhysicalClaim(moon: unknown, store: Store, publicationOwner: object,
  ...publisherSelection: [publisher: Publisher] | [publisher: object, observe: ObservePublication]) {
  const publisher = publisherSelection[0];
  const runtime = moon as PhysicalClaimRuntime;
  if (typeof runtime?.clientPrepareNodeValuesPhysicalClaim !== 'function' ||
      typeof runtime.clientVisitNodeValuesPhysicalClaimStorage !== 'function' ||
      typeof runtime.clientObserveNodeValuesPhysicalClaim !== 'function' ||
      typeof runtime.clientNodeValuesPreworkCleanupReady !== 'function') {
    throw new TypeError('ClientNodeValuesPhysicalClaimUnavailable');
  }

  observeOriginalLocalPublisherDatabase(publisher, publicationOwner);
  const confirmPublication = publisherSelection.length === 2 ? publisherSelection[1] : (() => {
    const [legacy] = publisherSelection;
    const confirm = legacy.confirmCommittedIndex;
    return async (ref: Ref) => await Reflect.apply(confirm, legacy, [ref]) !== undefined;
  })();
  return <Output,>(reservation: Reserved, input: PhysicalClaimInput,
    enter: NodeValuesPhysicalContinuation<Output>, debugEntry?: RuntimeObject,
    sampleProfile?: RuntimeObject): PhysicalEntry<Output> => {
    if (typeof enter !== 'function') throw new TypeError('ClientNodeValuesPhysicalEntryUnavailable');
    const {requested, referenceWire, current, fundBody, fundSubmission, fundDecode, fundEncode} = input;
    if (current() !== true) throw denied();
    const owner = captureOriginalLocalExecutionOwner(publicationOwner);
    const {token, identity} = owner;
    const assertSameOwner = () => {
      const active = captureOriginalLocalExecutionOwner(publicationOwner);
      if (active !== owner) throw denied();
    };
    const committed = store.writeStamped(rows => {
      const isCurrent = currentLoan(rows, current);
      if (!isCurrent()) throw denied();
      const claim = original(checked(runtime.clientPrepareNodeValuesPhysicalClaim(reservation.pending, requested,
        reservation.dispatch, referenceWire, token, identity,
        input.selectPublicationBinding(reservation.definition),
        createRead(rows, fundBody), fundSubmission, fundDecode, fundEncode, isCurrent, debugEntry, sampleProfile)));
      stageSdkDeliveryStoragePlan(rows, (guard, mutation) =>
        runtime.clientVisitNodeValuesPhysicalClaimStorage(claim, guard, mutation));
      assertSameOwner();
      if (!isCurrent()) throw denied();
      return claim;
    });

    // Both physical operations must return before entering Compute. The
    // observer checks durable data and cannot recover a lost start right.
    const observeClaim = () => store.readStamped(rows => {
      const isCurrent = currentLoan(rows, current);
      checked(runtime.clientObserveNodeValuesPhysicalClaim(committed, referenceWire,
        createRead(rows, fundBody), fundSubmission, isCurrent));
      assertSameOwner();
      if (!isCurrent()) throw denied();
      return undefined;
    });
    observeClaim();
    if (current() !== true) throw denied();
    assertSameOwner();
    let bound = false;
    let observing = false;
    const settle = async (causes: StopCauses, proof: Readonly<
        {preworkCancellation: false; confirm(): boolean} |
        {preworkCancellation: true; confirm(publicationCommitted: boolean): boolean}>, waitingStop?: WaitingStop): Promise<StopStatus> => {
      if (observing) throw new Error('ClientRunStopObservationPending');
      observing = true;
      try {
        if (!proof.preworkCancellation && !proof.confirm()) throw new Error('ClientRunStopCleanupOriginalUnavailable');
        assertSameOwner();
        observeOriginalLocalPublisherDatabase(publisher, publicationOwner);
        const publicationCommitted = await (input.observePublication ?? confirmPublication)(reservation.ref);
        observeOriginalLocalPublisherDatabase(publisher, publicationOwner);
        const confirmsStop = proof.preworkCancellation ? () => proof.confirm(publicationCommitted) : proof.confirm;
        if (proof.preworkCancellation && !confirmsStop()) throw new Error('ClientRunStopCleanupOriginalUnavailable');
        if (input.settle === undefined) observeClaim();
        else {
          const stop = Object.freeze({ref: reservation.ref, publicationCommitted, causes,
            preworkCancellation: proof.preworkCancellation, waitingStop}) as NodeValuesSettledStop;
          settledStops.set(stop, () => {
            if (current() !== true || !confirmsStop()) throw denied();
            assertSameOwner();
            observeOriginalLocalPublisherDatabase(publisher, publicationOwner);
            return committed;
          });
          try {await input.settle(stop);}
          finally {settledStops.delete(stop);}
        }
        return 'observed';
      } finally {observing = false;}
    };
    const bindStop: StopExecutionBinding = (execution, observeWaiting) => {
      if (bound) throw new Error('ClientRunStopOriginalAlreadyBound');
      bound = true;
      return async (settled, outcome) => {
        const confirmsStop = () => matchesSettledDispatchExecution(settled, execution);
        if (!('checkpoint' in outcome)) return settle(outcome.causes, {preworkCancellation: false, confirm: confirmsStop});
        if (!confirmsStop()) {
          throw new Error('ClientRunStopCleanupOriginalUnavailable');
        }
        if (observing) throw new Error('ClientRunStopObservationPending');
        observing = true;
        let waiting: boolean | WaitingStop;
        try {
          assertSameOwner();
          observeOriginalLocalPublisherDatabase(publisher, publicationOwner);
          if (current() !== true) throw denied();
          waiting = observeWaiting?.(outcome.checkpoint.checkpointCid) ??
            (observeNodeModelWaitingDecision(outcome.checkpoint, {
              facts: input.facts, request: requested, definition: reservation.definition,
            }) !== undefined);
          if (!waiting || current() !== true) throw new Error('InstalledInferWaitingNotCommitted');
          assertSameOwner();
          observeOriginalLocalPublisherDatabase(publisher, publicationOwner);
        } finally { observing = false; }
        if (typeof waiting === 'function') {
          if (outcome.causes === undefined) throw new Error('ClientRunStopCleanupOriginalUnavailable');
          return settle(outcome.causes, {preworkCancellation: false, confirm: confirmsStop}, waiting);
        }
        return 'observed';
      };
    };
    return Object.freeze({kind: 'entered', output: enter(bindStop, committed, assertSameOwner),
      sampleRevision: runtime.clientNodeValuesPhysicalSampleRevision(committed),
      recordDebugBoundary(boundary: RuntimeObject) {
        if (current() !== true) throw denied();
        assertSameOwner();
        if (runtime.clientRecordNodeValuesDebugBoundary(committed, boundary) !== true) throw denied();
      },
      observeStopBeforeWork: (causes: StopCauses, observe: () => PreworkCustody) =>
        // The saved Run validates the borrowed claim and live cancellation head.
        settle(causes, {preworkCancellation: true, confirm: publicationCommitted =>
          runtime.clientNodeValuesPreworkCleanupReady({...observe(), execution_bound: bound}, publicationCommitted)}),
      observeUnenteredCompute(confirmed: () => boolean, causes: StopCauses) {
        if (bound || observing) throw new Error('ClientRunStopObservationPending');
        return settle(causes, {preworkCancellation: false, confirm: () => !bound && confirmed()});
      },
    });
  };
}
