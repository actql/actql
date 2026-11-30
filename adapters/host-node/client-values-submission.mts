import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption}
  from '../host-common/compiler-binding.generated.mjs';
import {bindDeliveryStorageRead, decodeJournalWord64, encodeJournalWord64, stageSdkDeliveryStoragePlan}
  from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {validOperationAttemptRef, validSubmissionRef} from '../../packages/client-wire/index.mjs';
import type {WireOperationAttemptRef, WireSubmissionAttempt, WireSubmissionRef} from '../../packages/client-wire/index.js';
import {maxEpochTtlMs} from './client-request-journal-format.mjs';
import type {openNodeValuesJournal} from './client-values-journal-bootstrap.mjs';

type Journal = Pick<ReturnType<typeof openNodeValuesJournal>, 'epoch' | 'facts' | 'store'>;
type Rows = Parameters<Parameters<Journal['store']['read']>[0]>[0];
type RuntimeObject = object & {then?: never};
type Data = SynchronousRuntimeData;
type Authenticate = (payload: string, tag: Uint8Array) => boolean;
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
type ReadSubmissionArguments = [namespace: string, scope: string, reference: string, nowLow: number,
  nowHigh: number, withAuthority: WithAuthority, read: ReadBody, fundSubmission: FundDecode, fundRun: FundDecode];
type ReadSubmission = (...args: [...ReadSubmissionArguments, current: () => boolean]) => unknown;
type Runtime = Readonly<{
  clientSubmittedIntentCid(intent: RuntimeObject): string;
  clientReadNodeValuesSubmission: ReadSubmission;
  clientReadNodeValuesLookup: ReadSubmission;
  clientPreflightNodeValuesSubmission(...args: [...ReadSubmissionArguments,
    intent: RuntimeObject, current: () => boolean]): unknown;
  clientVisitNodeValuesLookupFloorStorage(plan: RuntimeObject, ...callbacks: Parameters<VisitStorage>): boolean;
  clientNodeValuesSubmissionOriginals(observed: RuntimeObject): unknown;
  clientPrepareNodeValuesReadyWrite(observed: RuntimeObject, expected: RuntimeObject,
    intentCid: string, definitionCid: string, admittedLow: number, admittedHigh: number,
    fund: FundEncode, requestObservedAt: string): unknown;
  clientVisitNodeValuesReadyWriteStorage(plan: RuntimeObject, ...callbacks: Parameters<VisitStorage>): boolean;
  clientNodeValuesReadySuccessor(plan: RuntimeObject): unknown;
  clientNodeValuesReadyMatchesReference(plan: RuntimeObject, reference: string): boolean;
  clientConfirmNodeValuesReadyWrite(plan: RuntimeObject, observed: RuntimeObject, read: ReadBody): unknown;
  clientReadRequestLookupDeadline(namespace: string, scope: string, requestId: string, read: ReadBody,
    fundSubmission: FundDecode, fundRun: FundDecode, current: () => boolean): unknown;
  clientNodeValuesReadyAdmissionWire(snapshot: RuntimeObject): unknown;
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
}>;
type Ready = Observation & Readonly<{
  expectedPreparing: RuntimeObject;
  intentCid: string;
  definitionCid: string;
  admissionRevision: bigint;
  requestObservedAt?: string;
  fundEncode: FundEncode;
}>;
type PreparingRuntime = Readonly<{
  clientSubmittedIntentCid(intent: RuntimeObject): string;
  clientPrepareNodeSubmissionPreparing(custody: object, clock: object, reference: string,
    intent: RuntimeObject, revisionLow: number, revisionHigh: number, body: Uint8Array,
    maxRecords: number, maxRetainedLow: number, maxRetainedHigh: number,
    read: ReadBody, fundSubmission: FundDecode, fundRun: FundDecode, fundEncode: FundEncode,
    current: () => boolean): unknown;
  clientVisitNodeSubmissionPreparingStorage(plan: RuntimeObject, ...callbacks: Parameters<VisitStorage>): boolean;
  clientConfirmNodeSubmissionPreparing(plan: RuntimeObject, reference: string, scope: string,
    withAuthority: (use: (revisionLow: number, revisionHigh: number, body: Uint8Array,
      authenticate: Authenticate) => Data) => Data, read: ReadBody, current: () => boolean): unknown;
}>;
type SubmissionPreflight = Omit<Observation, 'referenceWire'> & Readonly<{
  reference: WireSubmissionRef;
  intent: RuntimeObject;
}>;
type Preparing = SubmissionPreflight & Readonly<{
  maxRecords: number;
  maxRetainedIntentBytes: bigint;
  fundEncode: FundEncode;
  reauthorize(): boolean | Promise<boolean>;
}>;
type Preparation = Readonly<{kind: 'inserted' | 'retained' | 'observed'}>;
type EpochRefusal = 'expired' | 'not_yet_valid';
type AttemptRejection = Extract<WireSubmissionAttempt, {kind: 'conflict' | 'refused'}>;
type AttemptDecision = Readonly<{kind: 'conflict'; reason: 'intent'}> |
  Readonly<{kind: 'refused'; reason: 'admission_capacity' | 'epoch_expired' | 'epoch_not_yet_valid'}>;
type CertifyAttempt = (error: unknown, decision: AttemptDecision) => void;

const issue = (code: string) => Object.assign(new Error(code), {code});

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

const epochRefused = (validity: EpochRefusal) => issue(validity === 'expired'
  ? 'ClientSubmissionEpochExpired' : 'ClientSubmissionEpochNotYetValid');

// The live submission owner supplies its already captured intent and original
// authority. This operation acknowledges Preparing only, before Run admission.
export function installNodeValuesPreparing(moon: unknown, journal: Journal) {
  const runtime = moon as PreparingRuntime;
  if (typeof runtime?.clientSubmittedIntentCid !== 'function' ||
      typeof runtime.clientPrepareNodeSubmissionPreparing !== 'function' ||
      typeof runtime.clientVisitNodeSubmissionPreparingStorage !== 'function' ||
      typeof runtime.clientConfirmNodeSubmissionPreparing !== 'function') {
    throw issue('ClientNodeValuesPreparingUnavailable');
  }
  const record = async (input: Preparing, certify?: CertifyAttempt): Promise<Preparation> => {
    const {reference, intent, authorityScopeCid, observedAt, maxRecords, maxRetainedIntentBytes,
      current, reauthorize, fundBody, fundSubmission, fundRun, fundEncode} = input;
    if (!Number.isInteger(maxRecords) || maxRecords < 1 || maxRecords > 0x7fff_ffff ||
        maxRetainedIntentBytes < 0n) throw issue('ClientSubmittedIntentCapacity');
    const referenceWire = JSON.stringify(reference), epochWire = JSON.stringify(reference.epoch);
    const retainedLimit = encodeJournalWord64(maxRetainedIntentBytes, 'i64');
    let staged: Readonly<{plan: RuntimeObject; refusal?: EpochRefusal}> | undefined;
    let acknowledgedRollback = false;
    let semanticRefusal: Readonly<{error: Error; decision: AttemptDecision}> | undefined;
    let result: Preparation;
    try {
      ({result} = journal.facts.write(rows => {
        const authorized = currentLoan(rows, current);
        if (!authorized()) throw issue('ClientSubmissionEpochUnauthorized');
        return journal.epoch.withOriginal(rows, fundBody, authority => {
          const clock = journal.epoch.selectClock(authority, epochWire, authorityScopeCid, observedAt, undefined);
          const reply = runtime.clientPrepareNodeSubmissionPreparing(authority.custody, clock.original,
            referenceWire, intent, ...encodeJournalWord64(authority.revision, 'i64'), authority.body,
            maxRecords, ...retainedLimit, submissionPhysicalRead(rows, fundBody), fundSubmission, fundRun,
            fundEncode, authorized);
          if (runtimeIsError(reply)) {
            const code = runtimeField(reply, 0);
            if (code === 'ClientSubmittedIntentConflict' || code === 'ClientSubmittedIntentCapacity') {
              const error = issue(code);
              semanticRefusal = {error, decision: code === 'ClientSubmittedIntentConflict'
                ? {kind: 'conflict', reason: 'intent'}
                : {kind: 'refused', reason: 'admission_capacity'}};
              throw error;
            }
          }
          const selected = committedData(reply);
          const kind = runtimeField(selected, 0);
          if (kind === 'retained') return {kind: 'retained'} as const;
          if (kind !== 'preparing' && kind !== 'expired' && kind !== 'not_yet_valid') {
            throw issue('InvalidClientNodeValuesPreparingOriginal');
          }
          const plan = original(runtimeField(selected, 1));
          stageSdkDeliveryStoragePlan(rows, (guard, mutate) =>
            runtime.clientVisitNodeSubmissionPreparingStorage(plan, guard, mutate));
          if (!authorized()) throw issue('ClientSubmissionEpochUnauthorized');
          staged = {plan, refusal: kind === 'preparing' ? undefined : kind};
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
          const reply = runtime.clientConfirmNodeSubmissionPreparing(operation.plan, referenceWire,
            authorityScopeCid,
            use => journal.epoch.withOriginal(rows, fundBody, authority =>
              use(...encodeJournalWord64(authority.revision, 'i64'), authority.body,
                authority.authenticate)),
            submissionPhysicalRead(rows, fundBody), currentLoan(rows, current));
          const observed = optional(checked(reply));
          return (observed === undefined) === (operation.refusal !== undefined);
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
  const recordAttempt = async (input: Preparing, attemptRef: WireOperationAttemptRef, intentCid: string):
      Promise<Readonly<{kind: 'prepared'; attemptRef: WireOperationAttemptRef; preparation: Preparation}> | AttemptRejection> => {
    const original = originalSubmissionAttempt(input.reference, attemptRef, intentCid,
      () => runtime.clientSubmittedIntentCid(input.intent));
    let refusal: Readonly<{error: unknown; decision: AttemptDecision}> | undefined;
    try {
      const preparation = await record({...input, reference: original.submissionRef},
        (error, decision) => {refusal = {error, decision};});
      return Object.freeze({kind: 'prepared', attemptRef: original.attemptRef, preparation});
    } catch (error) {
      if (refusal === undefined || refusal.error !== error) throw error;
      return projectAttemptRejection(original, refusal.decision);
    }
  };
  return Object.assign((input: Preparing) => record(input), {recordAttempt});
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
    committedData(read(...readArguments(rows, input), current(rows, input)));
  const read = (rows: Rows, input: Observation) => {
    return optional(readSubmission(runtime.clientReadNodeValuesSubmission, rows, input));
  };
  const admissionWire = (snapshot: RuntimeObject) => {
    const wire = committedData(runtime.clientNodeValuesReadyAdmissionWire(snapshot));
    if (typeof wire !== 'string') throw issue('InvalidClientNodeValuesReadyAdmission');
    return wire;
  };
  const selected = (observed: RuntimeObject) => {
    const value = runtime.clientNodeValuesSubmissionOriginals(observed);
    const run = optional(runtimeField(value, 3));
    const definitionCid = run === undefined ? undefined : runtimeField(run, 0);
    if (run !== undefined && typeof definitionCid !== 'string') throw issue('InvalidClientNodeValuesSubmissionOriginal');
    const phase = runtimeField(value, 4), intentCid = runtimeField(value, 5);
    if ((phase !== 'ready' && phase !== 'preparing' && phase !== 'preparation_failed') ||
        typeof intentCid !== 'string') throw issue('InvalidClientNodeValuesSubmissionOriginal');
    const snapshot = original(runtimeField(value, 0));
    return Object.freeze({snapshot, outerRevision: revision(value, 1, 2), phase, intentCid,
      admissionWire: phase === 'ready' ? admissionWire(snapshot) : undefined,
      // The Run found while Preparing is private evidence for the existing
      // refresh authorizer. It is never an admission reply or start grant.
      internallyAccepted: run === undefined ? undefined
        : Object.freeze({definitionCid: definitionCid as string, revision: revision(run, 1, 2)})});
  };
  return Object.freeze({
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
            ...readArguments(rows, observation), input.intent, authorized));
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
    lookup(input: Observation) {
      const lookup = journal.facts.read(rows =>
        original(readSubmission(runtime.clientReadNodeValuesLookup, rows, input)));
      const floor = optional(runtimeField(lookup, 1));
      if (floor === undefined) {
        const observed = optional(runtimeField(lookup, 0));
        return observed === undefined ? undefined : selected(observed);
      }
      journal.facts.write(rows => {
        if (!current(rows, input)()) throw issue('ClientSubmissionEpochUnauthorized');
        stageSdkDeliveryStoragePlan(rows, (guard, mutate) =>
          runtime.clientVisitNodeValuesLookupFloorStorage(floor, guard, mutate));
        if (!current(rows, input)()) throw issue('ClientSubmissionEpochUnauthorized');
        return undefined;
      });
      return journal.facts.read(rows => {
        const observed = read(rows, input);
        return observed === undefined ? undefined : selected(observed);
      });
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
            ...encodeJournalWord64(input.admissionRevision, 'i64'), input.fundEncode, input.requestObservedAt ?? '')));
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
