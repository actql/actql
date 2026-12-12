import {runtimeField, runtimeIsError, runtimeTupleFromFields, runtimeUnboxedReferenceOption}
  from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, decodeJournalWord64, encodeJournalWord64, journalNonnegativeI64, stageSdkDeliveryStoragePlan}
  from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {validOperationAttemptRef, validSubmissionRef} from '../../packages/client-wire/index.mjs';
import type {WireOperationAttemptRef, WireSubmissionAttempt, WireSubmissionOutcome, WireSubmissionRef, WireSubmissionRestart}
  from '../../packages/client-wire/index.js';
import {maxEpochTtlMs} from './client-request-journal-format.mjs';
import type {openNodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {NodeValuesPublicationBinding} from './client-values-first-write.mjs';
import {nodeValuesPendingStart} from './client-values-dispatch-reservation.mjs';

type Journal = Pick<ReturnType<typeof openNodeValuesJournal>, 'epoch' | 'facts' | 'store' | 'scopedFacts' | 'submissionLimits'>;
type Rows = Parameters<Parameters<Journal['store']['read']>[0]>[0];
type RuntimeObject = object & {then?: never};
type Data = SynchronousRuntimeData;
type Authenticate = (payload: string, tag: Uint8Array) => boolean;
type RestartRequest = Readonly<{actorId: string; unresolvedHistory?: WireSubmissionRestart}>;
type RestartArgument = ReturnType<typeof runtimeTupleFromFields> | undefined;
type Remove = Parameters<VisitStorage>[0];
type Retire = Pick<Preparing, 'reference' | 'authorityScopeCid' | 'observedAt' | 'current' | 'fundBody' | 'fundSubmission'> &
  Readonly<{expectedRevision: bigint}>;
type WithAuthority = (use: (original: object, revisionLow: number, revisionHigh: number,
  body: Uint8Array, authenticate: Authenticate) => Data) => Data;
type ReadBody = (namespace: string, key: string, low: number, high: number,
  present: (key: string, revisionLow: number, revisionHigh: number, body: Uint8Array) => Data,
  absent: Data) => Data;
type FundBody = Parameters<typeof bindDeliveryStorageRead>[1];
type FundDecode = (stage: string, bytes: number, retainedLow: number, retainedHigh: number,
  nodes: number, depth: number) => boolean;
type FundEncode = (bytes: number, nodes: number, depth: number) => boolean;
type VisitStorage = Parameters<typeof stageSdkDeliveryStoragePlan>[1];
type ObserveNameHeader = (namespace: string, key: string, after: boolean,
  present: (key: string, low: number, high: number) => Data, absent: Data) => Data;
type Seal = (input: Uint8Array) => Uint8Array;
type EpochOriginal = Parameters<Parameters<Journal['epoch']['withOriginal']>[2]>[0];
type NameRuntime = Readonly<{
  clientReadNodeSubmissionName(namespace: string, principal: string, name: string, scope: string,
    intent: RuntimeObject, maxRecords: number, read: ReadBody, observe: ObserveNameHeader,
    seal: Seal, fund: FundDecode, current: () => boolean): unknown;
  clientPrepareNodeSubmissionNameAppend(vacancy: RuntimeObject, preparing: RuntimeObject, reference: string,
    maxRecords: number, seal: Seal, fundSubmission: FundDecode, fund: FundEncode, current: () => boolean): unknown;
  clientVisitNodeSubmissionNameAppend(plan: RuntimeObject, ...callbacks: Parameters<VisitStorage>): boolean;
}>;
type ReadSubmissionArguments = [namespace: string, scope: string, reference: string, nowLow: number,
  nowHigh: number, withAuthority: WithAuthority, read: ReadBody, fundSubmission: FundDecode, fundRun: FundDecode];
type ReadSubmission = (...args: [...ReadSubmissionArguments, current: () => boolean,
  retainedRead: RuntimeObject]) => unknown;
type Problem = Extract<WireSubmissionOutcome, {kind: 'not_accepted' | 'preparation_failed'}>['problem'];
type Runtime = NameRuntime & Readonly<{
  clientSubmittedIntentCid(intent: RuntimeObject): string;
  clientReadNodeValuesSubmission: ReadSubmission;
  clientReadNodeRetainedSubmissionReplay: ReadSubmission;
  clientReadNodeValuesLookup: ReadSubmission;
  clientPreflightNodeValuesSubmission(...args: [...ReadSubmissionArguments,
    intent: RuntimeObject, current: () => boolean, retainedRead: RuntimeObject, restart: RestartArgument]): unknown;
  clientVisitNodeValuesLookupFloorStorage(plan: RuntimeObject, ...callbacks: Parameters<VisitStorage>): boolean;
  clientNodeValuesSubmissionOriginals(observed: RuntimeObject): unknown;
  clientPrepareNodeValuesPreparationFailure(observed: RuntimeObject, intent: RuntimeObject,
    code: string, classification: string, fund: FundEncode): unknown;
  clientPrepareNodeValuesReadyWrite(observed: RuntimeObject, expected: RuntimeObject,
    intentCid: string, definitionCid: string, admittedLow: number, admittedHigh: number,
    fund: FundEncode, requestObservedAt: string, read: ReadBody): unknown;
  clientVisitNodeValuesReadyWriteStorage(plan: RuntimeObject, ...callbacks: Parameters<VisitStorage>): boolean;
  clientNodeValuesReadySuccessor(plan: RuntimeObject): unknown;
  clientNodeValuesReadyMatchesReference(plan: RuntimeObject, reference: string): boolean;
  clientConfirmNodeValuesReadyWrite(plan: RuntimeObject, observed: RuntimeObject, read: ReadBody): unknown;
  clientReadRequestLookupDeadline(namespace: string, scope: string, requestId: string, read: ReadBody,
    fundSubmission: FundDecode, fundRun: FundDecode, current: () => boolean): unknown;
  clientNodeValuesReadyAdmissionWire(snapshot: RuntimeObject): unknown;
  clientCommitNodeEffectFirstWrite(journal: Journal['scopedFacts'], managedRun: object, materials: object,
    intent: RuntimeObject, submission: (rows: Rows) => RuntimeObject, policy: object, publisher: NodeValuesPublicationBinding,
    startedAt: number, observedAt: string, maxRecords: number, fundBody: (bytes: bigint) => boolean,
    fundCandidate: (held: bigint, scratch: bigint) => boolean, fundEncode: FundEncode, assertCurrent: () => void): unknown;
}>;
type Observation = Readonly<{
  namespaceId: string;
  authorityScopeCid: string;
  referenceWire: string;
  observedAt: bigint;
  current(): boolean;
  fundBody: FundBody;
  fundSubmission: FundDecode;
  fundRun: FundDecode;
  retainedRead: RuntimeObject;
}>;
type Ready = Observation & Readonly<{
  expectedPreparing: RuntimeObject;
  intentCid: string;
  definitionCid: string;
  admissionRevision: bigint;
  requestObservedAt?: string;
  fundEncode: FundEncode;
}>;
type EffectFirstWrite = Observation & Readonly<{
  managedRun: object; materials: object; intent: RuntimeObject; policy: object; publisher: NodeValuesPublicationBinding;
  startedAt: number; requestObservedAt: string; maxRecords: number; fundEncode: FundEncode;
  fundCandidate(held: bigint, scratch: bigint): boolean;
}>;
type PreparingRuntime = NameRuntime & Readonly<{
  clientSubmittedIntentCid(intent: RuntimeObject): string;
  clientStageNodeSubmittedRetirement(clock: object, reference: string, expectedLow: number, expectedHigh: number,
    authorityLow: number, authorityHigh: number, authorityBody: Uint8Array, maxRecords: number,
    read: ReadBody, fund: FundDecode, current: () => boolean, mutate: Parameters<VisitStorage>[1], remove: Remove): unknown;
  clientPrepareNodeSubmissionPreparing(custody: object, clock: object, reference: string,
    intent: RuntimeObject, revisionLow: number, revisionHigh: number, body: Uint8Array,
    maxRecords: number, maxRetainedLow: number, maxRetainedHigh: number,
    read: ReadBody, fundSubmission: FundDecode, fundRun: FundDecode, fundEncode: FundEncode,
    current: () => boolean, initialProblem: ReturnType<typeof runtimeTupleFromFields> | undefined,
    restart: RestartArgument, authenticate: Authenticate, retirement: ReturnType<typeof runtimeTupleFromFields> | undefined): unknown;
  clientBindNodeSubmissionPreparingAttempt(plan: RuntimeObject, namespace: string, attemptId: string,
    fund: FundEncode): unknown;
  clientVisitNodeSubmissionPreparingStorage(plan: RuntimeObject, ...callbacks: [...Parameters<VisitStorage>, Remove]): boolean;
  clientConfirmNodeSubmissionPreparing(plan: RuntimeObject, reference: string, scope: string,
    withAuthority: (use: (revisionLow: number, revisionHigh: number, body: Uint8Array,
      authenticate: Authenticate) => Data) => Data, read: ReadBody, current: () => boolean): unknown;
}>;
type SubmissionPreflight = Omit<Observation, 'referenceWire'> & Partial<RestartRequest> & Readonly<{
  reference: WireSubmissionRef;
  intent: RuntimeObject;
}>;
type Name = Readonly<{principal: string; name: string}>;
type NamedObservation = Name & Pick<SubmissionPreflight, 'namespaceId' | 'authorityScopeCid' | 'observedAt' |
  'intent' | 'current' | 'fundBody' | 'fundSubmission'> &
  Readonly<{maxRecords: number}>;
type RetainedName = Readonly<{kind: 'retained-name'; reference: WireSubmissionRef}>;
type NamedSelection = RetainedName | Readonly<{kind: 'missing'; vacancy: RuntimeObject}> |
  Readonly<{kind: 'full' | 'conflict' | 'unresolvable'}>;
type Preparing = SubmissionPreflight & Readonly<{
  maxRecords: number;
  maxRetainedIntentBytes: bigint;
  fundEncode: FundEncode;
  reauthorize(): boolean | Promise<boolean>;
  initialProblem?: Problem;
  retirementRevision?: bigint;
}>;
type Preparation = Readonly<{kind: 'inserted' | 'retained' | 'observed'}>;
type EpochRefusal = 'expired' | 'not_yet_valid';
type AttemptDecision = Readonly<{kind: 'conflict'; reason: 'intent'}> |
  Readonly<{kind: 'refused'; reason: 'admission_capacity' | 'epoch_expired' | 'epoch_not_yet_valid'}>;
type AttemptRejection = Extract<WireSubmissionAttempt, {kind: 'conflict' | 'refused'}> & AttemptDecision;
type CertifyAttempt = (error: unknown, decision: AttemptDecision) => void;

const issue = (code: string) => Object.assign(new Error(code), {code});

function removeSubmissionRecord(rows: Pick<Parameters<Parameters<Journal['facts']['write']>[0]>[0], 'removeExact'>): Remove {
  return (namespace, key, low, high, body) => {
    rows.removeExact({key: {namespace, key}, revision: journalNonnegativeI64([low, high]), body});
    return true;
  };
}

function restartArgument(input: Partial<RestartRequest>): RestartArgument {
  return input.unresolvedHistory === undefined ? undefined : runtimeTupleFromFields({
    0: JSON.stringify(input.unresolvedHistory.submissionRef),
    1: input.actorId, 2: input.unresolvedHistory.acknowledgement,
  });
}

function originalSubmissionAttempt(reference: WireSubmissionRef, attemptRef: WireOperationAttemptRef, intentCid: string,
  actualIntentCid: () => string) {
  if (!validSubmissionRef(reference) || !validOperationAttemptRef(attemptRef) ||
      attemptRef.operation !== 'submit' || actualIntentCid() !== intentCid) {
    throw issue('InvalidClientSubmissionAttempt');
  }
  return Object.freeze({attemptRef: Object.freeze({operation: 'submit' as const, attemptId: attemptRef.attemptId}),
    submissionRef: Object.freeze({epoch: Object.freeze({...reference.epoch}), nonce: reference.nonce}), intentCid});
}

function projectAttemptRejection(original: ReturnType<typeof originalSubmissionAttempt>, decision: AttemptDecision):
    AttemptRejection {
  return decision.kind === 'conflict'
    ? Object.freeze({...original, ...decision})
    : Object.freeze({...original, ...decision, guarantee: 'attempt_uncommitted_unconsumed' as const});
}

function committedData(value: unknown): unknown {
  if (runtimeIsError(value)) {
    const code = runtimeField(value, 0);
    if (typeof code === 'string') throw issue(code);
  }
  return checked(value);
}

function original(value: unknown): RuntimeObject {
  if (typeof value !== 'object' || value === null || Reflect.has(value, 'then')) {
    throw issue('InvalidClientNodeValuesSubmissionOriginal');
  }
  return value as RuntimeObject;
}

function optional(value: unknown): RuntimeObject | undefined {
  const selected = runtimeUnboxedReferenceOption(value);
  return selected === undefined ? undefined : original(selected);
}

function revision(value: unknown, lowAt: number, highAt: number): bigint {
  const low = runtimeField(value, lowAt), high = runtimeField(value, highAt);
  if (typeof low !== 'number' || typeof high !== 'number') throw issue('InvalidClientNodeValuesSubmissionRevision');
  const result = decodeJournalWord64(low, high, 'i64');
  if (result < 0n) throw issue('InvalidClientNodeValuesSubmissionRevision');
  return result;
}

function currentLoan(rows: Rows, current: () => boolean) {
  return () => {
    rows.matchExact([]);
    return current() === true;
  };
}

function submissionPhysicalRead(rows: Rows, fundBody: FundBody): ReadBody {
  const read = bindDeliveryStorageRead(rows, fundBody);
  return (namespace, key, low, high, present, absent) => {
    const row = read(namespace, key, [low, high]);
    return row === undefined ? absent : present(row.key, ...row.revision, row.body);
  };
}

function sealName(authority: EpochOriginal): Seal {
  const decoder = new TextDecoder('utf-8', {fatal: true});
  return input => Buffer.from(authority.seal(decoder.decode(input)), 'hex');
}

function readName(runtime: NameRuntime, rows: Rows, input: NamedObservation, authority: EpochOriginal,
  authorized: () => boolean): NamedSelection {
  const {namespaceId, principal, name, authorityScopeCid, intent, maxRecords, fundBody, fundSubmission} = input;
  if (typeof runtime.clientReadNodeSubmissionName !== 'function') throw issue('ClientSubmissionNameCustodyLost');
  const raw = runtime.clientReadNodeSubmissionName(namespaceId, principal, name, authorityScopeCid,
    intent, maxRecords, submissionPhysicalRead(rows, fundBody),
    (namespace, key, after, present, absent) => {
      const header = rows.observe({kind: after ? 'after' : 'key', key: {namespace, key}});
      return header === undefined ? absent : present(header.key, ...encodeJournalWord64(header.revision, 'i64'));
    },
    sealName(authority), fundSubmission, authorized);
  if (runtimeIsError(raw)) {
    throw issue(runtimeField(raw, 0) === 1 ? 'ClientSubmissionEpochUnauthorized' : 'ClientSubmissionNameCustodyLost');
  }
  const result = checked(raw);
  const kind = runtimeField(result, 0);
  if (kind === 'retained') {
    const wire = runtimeField(result, 1);
    if (typeof wire !== 'string') throw issue('ClientSubmissionNameCustodyLost');
    const reference: unknown = JSON.parse(wire);
    if (!validSubmissionRef(reference)) throw issue('ClientSubmissionNameCustodyLost');
    return Object.freeze({kind: 'retained-name', reference});
  }
  if (kind === 'missing') return Object.freeze({kind, vacancy: original(optional(runtimeField(result, 2)))});
  if (kind === 'full' || kind === 'conflict' || kind === 'unresolvable') return Object.freeze({kind});
  throw issue('ClientSubmissionNameCustodyLost');
}

function authenticateRetainedName(journal: Journal, authority: EpochOriginal, input: NamedObservation,
  retained: RetainedName, authorized: () => boolean) {
  journal.epoch.selectClock(authority, JSON.stringify(retained.reference.epoch), input.authorityScopeCid,
    input.observedAt, undefined);
  if (!authorized()) throw issue('ClientSubmissionEpochUnauthorized');
}

const epochRefused = (validity: EpochRefusal) => issue(validity === 'expired'
  ? 'ClientSubmissionEpochExpired' : 'ClientSubmissionEpochNotYetValid');

// The live submission owner supplies its already captured intent and original
// authority. This operation acknowledges Preparing only, before Run admission.
export function installNodeValuesPreparing(moon: unknown, journal: Journal) {
  const runtime = moon as PreparingRuntime;
  if (typeof runtime?.clientSubmittedIntentCid !== 'function' ||
      typeof runtime.clientPrepareNodeSubmissionPreparing !== 'function' ||
      typeof runtime.clientBindNodeSubmissionPreparingAttempt !== 'function' ||
      typeof runtime.clientVisitNodeSubmissionPreparingStorage !== 'function' ||
      typeof runtime.clientConfirmNodeSubmissionPreparing !== 'function') {
    throw issue('ClientNodeValuesPreparingUnavailable');
  }
  const record = async (input: Preparing, certify?: CertifyAttempt, name?: Name, attemptId?: string):
      Promise<Preparation | RetainedName> => {
    const {reference, intent, authorityScopeCid, observedAt, maxRecords, maxRetainedIntentBytes,
      current, reauthorize, fundBody, fundSubmission, fundRun, fundEncode} = input;
    if (!Number.isInteger(maxRecords) || maxRecords < 1 || maxRecords > 0x7fff_ffff ||
        maxRetainedIntentBytes < 0n) throw issue('ClientSubmittedIntentCapacity');
    const referenceWire = JSON.stringify(reference), epochWire = JSON.stringify(reference.epoch);
    const retainedLimit = encodeJournalWord64(maxRetainedIntentBytes, 'i64');
    const initialProblem = input.initialProblem === undefined || attemptId === undefined ? undefined :
      runtimeTupleFromFields({0: input.namespaceId, 1: attemptId,
        2: input.initialProblem.code, 3: input.initialProblem.classification});
    const prepare = (rows: Rows, authority: EpochOriginal, authorized: () => boolean) => {
      const clock = journal.epoch.selectClock(authority, epochWire, authorityScopeCid, observedAt, undefined);
      return runtime.clientPrepareNodeSubmissionPreparing(authority.custody, clock.original,
        referenceWire, intent, ...encodeJournalWord64(authority.revision, 'i64'), authority.body,
        maxRecords, ...retainedLimit, submissionPhysicalRead(rows, fundBody), fundSubmission, fundRun,
        fundEncode, authorized, initialProblem, restartArgument(input), authority.authenticate,
        input.retirementRevision === undefined ? undefined : runtimeTupleFromFields({
          ...encodeJournalWord64(input.retirementRevision, 'i64'),
        }));
    };
    // A committed composite request can be answered from its retained binding
    // on the original Read, without acquiring a second Write.
    if (input.retirementRevision !== undefined) {
      const retained = journal.facts.read(rows => {
        const authorized = currentLoan(rows, current);
        if (!authorized()) throw issue('ClientSubmissionEpochUnauthorized');
        return journal.epoch.withOriginal(rows, fundBody, authority => {
          const decision = committedData(prepare(rows, authority, authorized));
          if (!authorized()) throw issue('ClientSubmissionEpochUnauthorized');
          return runtimeField(decision, 0) === 'retained';
        });
      });
      if (retained) return Object.freeze({kind: 'retained'});
    }
    let staged: Readonly<{plan: RuntimeObject; refusal?: EpochRefusal; name?: NamedObservation}> | undefined;
    let acknowledgedRollback = false;
    let semanticRefusal: Readonly<{error: Error; decision: AttemptDecision}> | undefined;
    let result: Preparation | RetainedName;
    const namedInput = name === undefined ? undefined : {...input, ...name};
    const refuse = (error: Error, decision: AttemptDecision): never => {
      semanticRefusal = {error, decision};
      throw error;
    };
    try {
      ({result} = journal.facts.write(rows => {
        const authorized = currentLoan(rows, current);
        if (!authorized()) throw issue('ClientSubmissionEpochUnauthorized');
        return journal.epoch.withOriginal(rows, fundBody, authority => {
          let vacancy: RuntimeObject | undefined;
          if (namedInput !== undefined) {
            const selected = readName(runtime, rows, namedInput, authority, authorized);
            if (selected.kind === 'retained-name') {
              authenticateRetainedName(journal, authority, namedInput, selected, authorized);
              return selected;
            }
            if (selected.kind === 'conflict') {
              refuse(issue('ClientSubmittedIntentConflict'), {kind: 'conflict', reason: 'intent'});
            }
            if (selected.kind === 'full') {
              refuse(issue('ClientSubmissionNameCapacity'), {kind: 'refused', reason: 'admission_capacity'});
            }
            if (selected.kind !== 'missing') throw issue('ClientSubmissionNameUnresolvable');
            vacancy = selected.vacancy;
          }
          const reply = prepare(rows, authority, authorized);
          if (runtimeIsError(reply)) {
            const code = runtimeField(reply, 0);
            if (code === 'ClientSubmittedIntentConflict' || code === 'ClientSubmittedIntentCapacity') {
              if (vacancy !== undefined && code === 'ClientSubmittedIntentConflict') {
                throw issue('ClientSubmissionNameReferenceUsed');
              }
              const error = issue(code);
              refuse(error, code === 'ClientSubmittedIntentConflict'
                ? {kind: 'conflict', reason: 'intent'}
                : {kind: 'refused', reason: 'admission_capacity'});
            }
          }
          const selected = committedData(reply);
          const kind = runtimeField(selected, 0);
          if (kind === 'retained') {
            if (vacancy !== undefined) throw issue('ClientSubmissionNameReferenceUsed');
            return {kind: 'retained'} as const;
          }
          if (kind !== 'preparing' && kind !== 'expired' && kind !== 'not_yet_valid') {
            throw issue('InvalidClientNodeValuesPreparingOriginal');
          }
          const acceptedPlan = original(runtimeField(selected, 1));
          let plan = acceptedPlan;
          if (kind === 'preparing' && attemptId !== undefined && initialProblem === undefined) {
            const bound = runtime.clientBindNodeSubmissionPreparingAttempt(acceptedPlan, input.namespaceId, attemptId, fundEncode);
            if (runtimeIsError(bound) && runtimeField(bound, 0) === 'ClientSubmittedIntentCapacity') {
              refuse(issue('ClientSubmittedIntentCapacity'), {kind: 'refused', reason: 'admission_capacity'});
            }
            plan = original(committedData(bound));
          }
          const preparing = (guard: Parameters<VisitStorage>[0], mutate: Parameters<VisitStorage>[1]) =>
            runtime.clientVisitNodeSubmissionPreparingStorage(plan, guard, mutate, removeSubmissionRecord(rows));
          if (vacancy !== undefined && kind === 'preparing') {
            const reply = runtime.clientPrepareNodeSubmissionNameAppend(vacancy, plan, referenceWire,
              maxRecords, sealName(authority), fundSubmission, fundEncode, authorized);
            if (runtimeIsError(reply) && runtimeField(reply, 0) === 'ClientSubmissionNameCapacity') {
              refuse(issue('ClientSubmissionNameCapacity'), {kind: 'refused', reason: 'admission_capacity'});
            }
            const namePlan = original(committedData(reply));
            stageSdkDeliveryStoragePlan(rows, (guard, mutate) =>
              runtime.clientVisitNodeSubmissionNameAppend(namePlan, guard, () => true) &&
              preparing(guard, mutate) &&
              runtime.clientVisitNodeSubmissionNameAppend(namePlan, () => true, mutate));
          } else stageSdkDeliveryStoragePlan(rows, preparing);
          if (!authorized()) throw issue('ClientSubmissionEpochUnauthorized');
          staged = {plan, refusal: kind === 'preparing' ? undefined : kind,
            name: kind === 'preparing' ? namedInput : undefined};
          return {kind: 'inserted'} as const;
        });
      }, () => {
        acknowledgedRollback = true;
        return undefined;
      }));
    } catch (primary) {
      const operation = staged;
      if (acknowledgedRollback && semanticRefusal !== undefined && semanticRefusal.error === primary) {
        certify?.(primary, semanticRefusal.decision);
      }
      if (operation === undefined || acknowledgedRollback) throw primary;
      try {
        if (await reauthorize() !== true) throw primary;
        const confirmed = journal.facts.recoverConfirmedWrite(primary, rows => {
          const authorized = currentLoan(rows, current);
          if (!authorized()) return false;
          return journal.epoch.withOriginal(rows, fundBody, authority => {
            const named = operation.name === undefined ? undefined : readName(runtime, rows, operation.name, authority, authorized);
            if (named !== undefined && named.kind !== 'retained-name') return false;
            const retainedWire = named === undefined ? referenceWire : JSON.stringify(named.reference);
            const reply = runtime.clientConfirmNodeSubmissionPreparing(operation.plan, retainedWire,
              authorityScopeCid, use => use(...encodeJournalWord64(authority.revision, 'i64'),
                authority.body, authority.authenticate),
              submissionPhysicalRead(rows, fundBody), authorized);
            const observed = optional(checked(reply));
            return (observed === undefined) === (operation.refusal !== undefined);
          });
        });
        if (!confirmed) throw primary;
      } catch {
        throw primary;
      }
      // Only a normal ACK of the expiry transaction can certify this
      // invocation as unconsumed. Keep the original missing return otherwise.
      if (operation.refusal !== undefined && certify !== undefined) throw primary;
      result = {kind: 'observed'};
    }
    if (staged?.refusal !== undefined) {
      const error = epochRefused(staged.refusal);
      certify?.(error, {kind: 'refused', reason: staged.refusal === 'expired' ? 'epoch_expired' : 'epoch_not_yet_valid'});
      throw error;
    }
    return Object.freeze(result);
  };
  const recordAttemptWithName = async (input: Preparing, attemptRef: WireOperationAttemptRef, intentCid: string, name?: Name):
      Promise<Readonly<{kind: 'prepared'; attemptRef: WireOperationAttemptRef; preparation: Preparation | RetainedName}> | AttemptRejection> => {
    const original = originalSubmissionAttempt(input.reference, attemptRef, intentCid,
      () => runtime.clientSubmittedIntentCid(input.intent));
    let refusal: Readonly<{error: unknown; decision: AttemptDecision}> | undefined;
    try {
      const preparation = await record({...input, reference: original.submissionRef},
        (error, decision) => {refusal = {error, decision};}, name, original.attemptRef.attemptId);
      return Object.freeze({kind: 'prepared', attemptRef: original.attemptRef, preparation});
    } catch (error) {
      if (refusal === undefined || refusal.error !== error) throw error;
      return projectAttemptRejection(original, refusal.decision);
    }
  };
  const bare = (result: Preparation | RetainedName): Preparation => {
    if (result.kind === 'retained-name') throw issue('ClientSubmissionNameCustodyLost');
    return result;
  };
  const recordAttempt = async (input: Preparing, attemptRef: WireOperationAttemptRef, intentCid: string) => {
    const result = await recordAttemptWithName(input, attemptRef, intentCid);
    return result.kind === 'prepared'
      ? Object.freeze({...result, preparation: bare(result.preparation)})
      : result;
  };
  return Object.assign(async (input: Preparing) => bare(await record(input)), {
    recordAttempt,
    retire(input: Retire) {
      return journal.facts.write(rows => {
        const current = currentLoan(rows, input.current);
        return journal.epoch.withOriginal(rows, input.fundBody, authority => {
          const clock = journal.epoch.selectClock(authority, JSON.stringify(input.reference.epoch), input.authorityScopeCid,
            input.observedAt, undefined);
          let retired = false;
          stageSdkDeliveryStoragePlan(rows, (_guard, mutate) => {
            retired = committedData(runtime.clientStageNodeSubmittedRetirement(clock.original, JSON.stringify(input.reference),
              ...encodeJournalWord64(input.expectedRevision, 'i64'), ...encodeJournalWord64(authority.revision, 'i64'), authority.body,
              journal.submissionLimits.maxRecords, submissionPhysicalRead(rows, input.fundBody), input.fundSubmission, current,
              mutate, removeSubmissionRecord(rows))) === true;
            return true;
          });
          return retired;
        });
      }).result;
    },
    recordNamedAttempt: (input: Preparing, attemptRef: WireOperationAttemptRef, intentCid: string, name: Name) =>
      recordAttemptWithName(input, attemptRef, intentCid, name),
  });
}

export function installNodeValuesSubmission(moon: unknown, journal: Journal) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientSubmittedIntentCid !== 'function' ||
      typeof runtime.clientReadNodeValuesSubmission !== 'function' ||
      typeof runtime.clientReadNodeValuesLookup !== 'function' ||
      typeof runtime.clientPreflightNodeValuesSubmission !== 'function' ||
      typeof runtime.clientVisitNodeValuesLookupFloorStorage !== 'function' ||
      typeof runtime.clientNodeValuesSubmissionOriginals !== 'function' ||
      typeof runtime.clientPrepareNodeValuesReadyWrite !== 'function' ||
      typeof runtime.clientVisitNodeValuesReadyWriteStorage !== 'function' ||
      typeof runtime.clientNodeValuesReadySuccessor !== 'function' ||
      typeof runtime.clientNodeValuesReadyMatchesReference !== 'function' ||
      typeof runtime.clientConfirmNodeValuesReadyWrite !== 'function' ||
      typeof runtime.clientNodeValuesReadyAdmissionWire !== 'function' ||
      typeof runtime.clientReadRequestLookupDeadline !== 'function') {
    throw issue('ClientNodeValuesSubmissionUnavailable');
  }
  function observeName(input: NamedObservation) {
    return journal.facts.read(rows => {
      const authorized = currentLoan(rows, input.current);
      if (!authorized()) throw issue('ClientSubmissionEpochUnauthorized');
      return journal.epoch.withOriginal(rows, input.fundBody, authority => {
        const selected = readName(runtime, rows, input, authority, authorized);
        if (selected.kind === 'retained-name') {
          authenticateRetainedName(journal, authority, input, selected, authorized);
          return Object.freeze({kind: 'retained' as const, reference: selected.reference});
        }
        return Object.freeze({kind: selected.kind});
      });
    });
  }
  const current = (rows: Rows, input: Observation) => currentLoan(rows, () => input.current());
  const readArguments = (rows: Rows, input: Observation): ReadSubmissionArguments => [
    input.namespaceId, input.authorityScopeCid, input.referenceWire,
    ...encodeJournalWord64(input.observedAt, 'i64'),
    (use: Parameters<WithAuthority>[0]) => journal.epoch.withOriginal(rows, input.fundBody, retained =>
      use(retained.custody, ...encodeJournalWord64(retained.revision, 'i64'), retained.body,
        retained.authenticate)),
    submissionPhysicalRead(rows, input.fundBody), input.fundSubmission, input.fundRun,
  ];
  const readSubmission = (read: ReadSubmission, rows: Rows, input: Observation) =>
    committedData(read(...readArguments(rows, input), current(rows, input), input.retainedRead));
  const read = (rows: Rows, input: Observation) => {
    return optional(readSubmission(runtime.clientReadNodeValuesSubmission, rows, input));
  };
  const admissionWire = (snapshot: RuntimeObject) => {
    const wire = committedData(runtime.clientNodeValuesReadyAdmissionWire(snapshot));
    if (typeof wire !== 'string') throw issue('InvalidClientNodeValuesReadyAdmission');
    return wire;
  };
  const restartFrom = (value: unknown) => {
    const restart = optional(value);
    return restart === undefined ? undefined : Object.freeze({
      submissionRef: JSON.parse(runtimeField(restart, 0) as string) as WireSubmissionRef,
      acknowledgement: runtimeField(restart, 1) as WireSubmissionRestart['acknowledgement'],
    });
  };
  const selected = (observed: RuntimeObject) => {
    const value = runtime.clientNodeValuesSubmissionOriginals(observed);
    const run = optional(runtimeField(value, 3));
    const definitionCid = run === undefined ? undefined : runtimeField(run, 0);
    if (run !== undefined && typeof definitionCid !== 'string') throw issue('InvalidClientNodeValuesSubmissionOriginal');
    const phase = runtimeField(value, 4), intentCid = runtimeField(value, 5);
    const failure = phase === 'not_accepted' || phase === 'preparation_failed';
    if ((!failure && phase !== 'ready' && phase !== 'preparing') ||
        typeof intentCid !== 'string') throw issue('InvalidClientNodeValuesSubmissionOriginal');
    const snapshot = original(runtimeField(value, 0));
    const retainedProblem = failure ? optional(runtimeField(value, 6)) : undefined;
    if (failure && retainedProblem === undefined) throw issue('InvalidClientNodeValuesSubmissionOriginal');
    const problem = retainedProblem === undefined ? undefined :
      {code: runtimeField(retainedProblem, 0), classification: runtimeField(retainedProblem, 1)} as Problem;
    const unresolvedHistory = restartFrom(runtimeField(value, 7));
    const intentWire = failure ? runtimeUnboxedReferenceOption(runtimeField(value, 8)) : undefined;
    return Object.freeze({snapshot, outerRevision: revision(value, 1, 2), phase, intentCid, problem, unresolvedHistory,
      intentWire: typeof intentWire === 'string' ? intentWire : undefined,
      admissionWire: phase === 'ready' ? admissionWire(snapshot) : undefined,
      // The Run found while Preparing is private evidence for the existing
      // refresh authorizer. It is never an admission reply or start grant.
      internallyAccepted: run === undefined ? undefined
        : Object.freeze({definitionCid: definitionCid as string, revision: revision(run, 1, 2)})});
  };
  return Object.freeze({
    observeName,
    effectFirstWrite(input: EffectFirstWrite) {
      const first = runtime.clientCommitNodeEffectFirstWrite(journal.scopedFacts, input.managedRun, input.materials, input.intent,
        rows => {
          const observed = read(rows, input);
          if (observed === undefined) throw issue('ClientSubmittedIntentCustodyLost');
          return observed;
        }, input.policy, input.publisher, input.startedAt, input.requestObservedAt, input.maxRecords,
        bytes => input.fundBody(encodeJournalWord64(bytes, 'i64')), input.fundCandidate, input.fundEncode,
        () => {if (!input.current()) throw issue('ClientSubmissionEpochUnauthorized');});
      return {pending: nodeValuesPendingStart(runtimeField(first, 0)), admissionWire: runtimeField(first, 1) as string};
    },
    lookupRequest(input: Omit<Observation, 'referenceWire' | 'observedAt'> & {requestId: string}) {
      return journal.facts.read(rows => {
        const found = optional(committedData(runtime.clientReadRequestLookupDeadline(
          input.namespaceId, input.authorityScopeCid, input.requestId, submissionPhysicalRead(rows, input.fundBody),
          input.fundSubmission, input.fundRun, currentLoan(rows, input.current))));
        if (found === undefined) return undefined;
        const runDefinitionCid = runtimeField(found, 0), lookupExpiresAt = runtimeField(found, 1);
        if (typeof runDefinitionCid !== 'string' || typeof lookupExpiresAt !== 'string') {
          throw issue('InvalidClientRequestLookup');
        }
        return Object.freeze({ref: Object.freeze({namespaceId: input.namespaceId,
          authorityScopeCid: input.authorityScopeCid, runDefinitionCid}), durability: 'durable' as const, lookupExpiresAt});
      });
    },
    checkAttempt(input: SubmissionPreflight, attemptRef: WireOperationAttemptRef, intentCid: string) {
      const original = originalSubmissionAttempt(input.reference, attemptRef, intentCid,
        () => runtime.clientSubmittedIntentCid(input.intent));
      if (input.observedAt < 0n || input.observedAt > BigInt(Number.MAX_SAFE_INTEGER - maxEpochTtlMs)) {
        throw issue('ClientSubmissionEpochClockInvalid');
      }
      const observation = {...input, referenceWire: JSON.stringify(original.submissionRef)};
      const conflict = issue('ClientSubmittedIntentConflict');
      let acknowledgedRollback = false;
      try {
        const {result} = journal.facts.write(rows => {
          const authorized = current(rows, observation);
          const decision = committedData(runtime.clientPreflightNodeValuesSubmission(
            ...readArguments(rows, observation), input.intent, authorized, input.retainedRead, restartArgument(input)));
          const requestId = runtimeField(decision, 0), disposition = runtimeField(decision, 1);
          if (typeof requestId !== 'string') throw issue('InvalidClientNodeValuesSubmissionOriginal');
          if (disposition === 'conflict') throw conflict;
          if (disposition !== 'unused' && disposition !== 'retained' &&
              disposition !== 'expired' && disposition !== 'not_yet_valid') {
            throw issue('InvalidClientNodeValuesSubmissionOriginal');
          }
          const retained = optional(runtimeField(decision, 2));
          if ((retained !== undefined) !== (disposition === 'retained')) {
            throw issue('InvalidClientNodeValuesSubmissionOriginal');
          }
          const floor = optional(runtimeField(decision, 3));
          if (floor !== undefined) {
            stageSdkDeliveryStoragePlan(rows, (guard, mutate) =>
              runtime.clientVisitNodeValuesLookupFloorStorage(floor, guard, mutate));
          }
          if (!authorized()) throw issue('ClientSubmissionEpochUnauthorized');
          return {requestId, disposition, retained: retained === undefined ? undefined : selected(retained)};
        }, () => {acknowledgedRollback = true; return undefined;});
        if (result.disposition === 'expired' || result.disposition === 'not_yet_valid') {
          return projectAttemptRejection(original, {kind: 'refused',
            reason: result.disposition === 'expired' ? 'epoch_expired' : 'epoch_not_yet_valid'});
        }
        return Object.freeze({kind: 'checked' as const, attemptRef: original.attemptRef,
          requestId: result.requestId, retained: result.retained});
      } catch (error) {
        if (acknowledgedRollback && error === conflict) {
          return projectAttemptRejection(original, {kind: 'conflict', reason: 'intent'});
        }
        throw error;
      }
    },
    observe(input: Observation) {
      return journal.facts.read(rows => {
        const observed = read(rows, input);
        return observed === undefined ? undefined : selected(observed);
      });
    },
    observeRetainedReplay(input: Observation) {
      return journal.facts.read(rows => {
        const replay = optional(readSubmission(runtime.clientReadNodeRetainedSubmissionReplay, rows, input));
        if (replay === undefined) return undefined;
        const intentCid = runtimeField(replay, 0), admissionWire = runtimeField(replay, 1);
        if (typeof intentCid !== 'string' || typeof admissionWire !== 'string') {
          throw issue('InvalidClientNodeValuesSubmissionOriginal');
        }
        return Object.freeze({intentCid, admissionWire, unresolvedHistory: restartFrom(runtimeField(replay, 2))});
      });
    },
    lookup(input: Observation) {
      const readLookup = (rows: Rows) => original(readSubmission(runtime.clientReadNodeValuesLookup, rows, input));
      const selectedLookup = (lookup: RuntimeObject) => {
        const observed = optional(runtimeField(lookup, 0));
        return observed === undefined ? undefined : selected(observed);
      };
      const lookup = journal.facts.read(readLookup);
      const floor = optional(runtimeField(lookup, 1));
      if (floor === undefined) return selectedLookup(lookup);
      journal.facts.write(rows => {
        if (!current(rows, input)()) throw issue('ClientSubmissionEpochUnauthorized');
        stageSdkDeliveryStoragePlan(rows, (guard, mutate) =>
          runtime.clientVisitNodeValuesLookupFloorStorage(floor, guard, mutate));
        if (!current(rows, input)()) throw issue('ClientSubmissionEpochUnauthorized');
        return undefined;
      });
      return journal.facts.read(rows => {
        const confirmed = readLookup(rows);
        if (optional(runtimeField(confirmed, 1)) !== undefined) throw issue('ClientSubmittedIntentCustodyLost');
        return selectedLookup(confirmed);
      });
    },
    preparationFailed(input: Observation & Pick<Preparing, 'intent' | 'fundEncode'>, expectedRevision: bigint, problem: Problem) {
      let successor: Parameters<Rows['matchExact']>[0][number] | undefined;
      let acknowledgedRollback = false;
      try {
        journal.facts.write(rows => {
          const observed = read(rows, input);
          if (observed === undefined) throw issue('ClientSubmittedIntentCustodyLost');
          const mutation = committedData(runtime.clientPrepareNodeValuesPreparationFailure(observed, input.intent,
            problem.code, problem.classification, input.fundEncode));
          const key = {namespace: runtimeField(mutation, 0) as string, key: runtimeField(mutation, 1) as string};
          const body = runtimeField(mutation, 4) as Uint8Array;
          const revisionBefore = revision(mutation, 2, 3);
          if (revisionBefore !== expectedRevision) throw issue('ClientSubmittedIntentCustodyLost');
          const revisionAfter = rows.compareExchange(key, revisionBefore, body);
          if (!current(rows, input)()) throw issue('ClientSubmissionEpochUnauthorized');
          successor = {key, revision: revisionAfter, body};
          return undefined;
        }, () => {acknowledgedRollback = true; return undefined;});
      } catch (primary) {
        const exact = successor;
        if (exact !== undefined && !acknowledgedRollback) {
          try {
            if (journal.facts.recoverConfirmedWrite(primary, rows =>
              current(rows, input)() && rows.matchExact([exact]))) return;
          } catch { /* Preserve the original COMMIT issue. */ }
        }
        throw primary;
      }
    },
    // The ordinary caller reaches this only after its original submit/lookup
    // reply and renewed authorization. No SQL loan crosses those awaits.
    ready(input: Ready) {
      let staged: RuntimeObject | undefined;
      let acknowledgedRollback = false;
      let completed: ReturnType<typeof selected>['snapshot'];
      try {
        ({result: completed} = journal.facts.write(rows => {
          const observed = read(rows, input);
          if (observed === undefined) throw issue('ClientSubmittedIntentCustodyLost');
          const plan = optional(committedData(runtime.clientPrepareNodeValuesReadyWrite(observed,
            input.expectedPreparing, input.intentCid, input.definitionCid,
            ...encodeJournalWord64(input.admissionRevision, 'i64'), input.fundEncode, input.requestObservedAt ?? '',
            submissionPhysicalRead(rows, input.fundBody))));
          if (plan === undefined) return original(runtimeField(runtime.clientNodeValuesSubmissionOriginals(observed), 0));
          stageSdkDeliveryStoragePlan(rows, (guard, mutate) =>
            runtime.clientVisitNodeValuesReadyWriteStorage(plan, guard, mutate));
          if (!current(rows, input)()) throw issue('ClientSubmissionEpochUnauthorized');
          const successor = original(runtime.clientNodeValuesReadySuccessor(plan));
          staged = plan;
          return successor;
        }, () => {
          acknowledgedRollback = true;
          return undefined;
        }));
      } catch (primary) {
        const plan = staged;
        if (plan === undefined || acknowledgedRollback) throw primary;
        try {
          if (runtime.clientNodeValuesReadyMatchesReference(plan, input.referenceWire) !== true) throw primary;
          let wire: string | undefined;
          const confirmed = journal.facts.recoverConfirmedWrite(primary, rows => {
            const observed = read(rows, input);
            if (observed === undefined) return false;
            const snapshot = optional(runtime.clientConfirmNodeValuesReadyWrite(plan, observed, submissionPhysicalRead(rows, input.fundBody)));
            if (snapshot === undefined) return false;
            wire = admissionWire(snapshot);
            return current(rows, input)();
          });
          if (confirmed && wire !== undefined) {
            return Object.freeze({kind: 'observed' as const, admissionWire: wire});
          }
        } catch {
          // A failed reconciliation cannot replace the original COMMIT issue.
        }
        throw primary;
      }
      return Object.freeze({kind: staged === undefined ? 'retained' as const : 'committed' as const,
        admissionWire: admissionWire(completed)});
    },
  });
}
