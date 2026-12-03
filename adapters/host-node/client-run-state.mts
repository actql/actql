// Use the same Common status operation with the accepted client_requests
// layout. This adapter only joins the Journal's nominal frame to its Store.
import {authorizeRunStateRequest, inspectAuthorizedRunState} from
  '../host-common/run-state-access.mjs';
import {observeOriginalClientRequestJournalCustody, type openClientRequestJournal} from './client-request-journal.mjs';

import type {WireRunRef, WireRunState} from '../../packages/client-wire/index.js';
import type {RunStateRequest, RunStateService} from '../host-common/run-state-access.mjs';

type Journal = Pick<ReturnType<typeof openClientRequestJournal>, 'lookupRunDefinition' |
  'statusOriginal' | 'statusProjection' | 'sameStatusFrame' | 'commitStatusFrame'>;
type Frame = NonNullable<ReturnType<Journal['lookupRunDefinition']>>;
type State = Parameters<Journal['statusProjection']>[1];
type Selection = Readonly<{
  journal: Journal;
  requestControl: Parameters<Journal['statusOriginal']>[1];
  publicationControl: Parameters<Journal['statusOriginal']>[2];
}>;
type Evidence = Readonly<{state: State; current(): boolean}>;
type RuntimeData = object & Readonly<{then?: never}>;
type Outcome = Readonly<{ok: boolean; wireOrCode: string; cause: unknown}>;
type Runtime = Readonly<{
  clientNodeRequestStatusRead(frame: Frame, runId: string, revision: bigint, priorKey: string | undefined): RuntimeData;
  clientNodeStatusObservation(wire: string, manifest: undefined, evidence: Evidence): RuntimeData;
  clientNodeStatusUnit(): RuntimeData;
  clientNodeStatusMatch(same: boolean): RuntimeData;
  clientNodeStatusClock(sample: bigint): RuntimeData;
  clientNodeStatusProblem(kind: string, cause: unknown): RuntimeData;
  clientNodeStatusCommit(acknowledged: boolean, stamp: undefined, attempt: undefined, cause: unknown): RuntimeData;
  clientNodeRequestStatusRun(
    authorize: () => Promise<RuntimeData>,
    read: () => RuntimeData,
    observe: (frame: Frame, sample: bigint) => Promise<RuntimeData>,
    current: (evidence: Evidence) => RuntimeData,
    commit: (frame: Frame, evidence: Evidence, revision: bigint, key: string) => RuntimeData,
    sameFrame: (before: Frame, after: Frame, changed: boolean, revision: bigint, key: string) => RuntimeData,
    clock: (monotonic: boolean) => RuntimeData,
    finish: (ok: boolean, wireOrCode: string, cause: unknown) => Outcome,
  ): Promise<Outcome>;
}>;
type Operation = Readonly<{
  ref: WireRunRef;
  original?: Frame;
  authorize(): void | Promise<void>;
  observe(frame: Frame, at: string): Promise<Evidence>;
  retain?(frame: Frame): void;
}>;

const codeOf = (cause: unknown) => (cause as {code?: unknown} | null)?.code;
const failure = (code: string, cause?: unknown) => Object.assign(new Error(code, {cause}), {code});

export function bindNodeRequestRunStatus({journal, requestControl, publicationControl}: Selection) {
  const runtime = requestControl as unknown as Runtime;
  return async ({ref, original, authorize, observe, retain}: Operation): Promise<WireRunState> => {
    if (typeof runtime.clientNodeRequestStatusRun !== 'function') {
      await authorize();
      throw failure('RunStateObservationUnavailable');
    }
    let observedFrame: Frame | undefined;
    let latestFrame = original;
    const problem = (cause: unknown, context: 'journal' | 'observation') =>
      runtime.clientNodeStatusProblem(codeOf(cause) === 'RunStateObservationChanged' ? 'changed' : context, cause);
    const current = (evidence: Evidence) => {
      try {
        return evidence.current() === true ? runtime.clientNodeStatusUnit() :
          runtime.clientNodeStatusProblem('changed', undefined);
      } catch (cause) {return problem(cause, 'observation');}
    };
    const result = await runtime.clientNodeRequestStatusRun(
      async () => {
        try {await authorize(); return runtime.clientNodeStatusUnit();}
        catch (cause) {return problem(cause, 'observation');}
      },
      () => {
        try {
          const saved = journal.lookupRunDefinition(ref, requestControl, publicationControl, latestFrame);
          if (saved === undefined) throw failure('RunStateAccessDenied');
          latestFrame = saved;
          const retained = journal.statusOriginal(saved, requestControl, publicationControl);
          return runtime.clientNodeRequestStatusRead(saved, retained.runId,
            BigInt(retained.revision), retained.priorKey ?? undefined);
        } catch (cause) {return problem(cause, 'journal');}
      },
      async (frame, sample) => {
        try {
          const observed = await observe(frame, new Date(Number(sample)).toISOString());
          observedFrame = frame;
          const projected = journal.statusProjection(frame, observed.state, requestControl, publicationControl);
          return runtime.clientNodeStatusObservation(JSON.stringify(projected), undefined, observed);
        } catch (cause) {return problem(cause, 'observation');}
      },
      current,
      (frame, evidence, revision, key) => {
        try {
          if (!evidence.current()) return runtime.clientNodeStatusProblem('changed', undefined);
          journal.commitStatusFrame(frame, requestControl, publicationControl, Number(revision), key);
          return runtime.clientNodeStatusCommit(true, undefined, undefined, undefined);
        } catch (cause) {
          if (codeOf(cause) === 'ClientRunStateObservationUnknown')
            return runtime.clientNodeStatusCommit(false, undefined, undefined, cause);
          return problem(cause, 'journal');
        }
      },
      (before, after, changed, revision, key) => {
        try {
          return runtime.clientNodeStatusMatch(journal.sameStatusFrame(before, after,
            requestControl, publicationControl, changed ? {revision: Number(revision), key} : undefined));
        } catch (cause) {return problem(cause, 'journal');}
      },
      monotonic => runtime.clientNodeStatusClock(monotonic ? process.hrtime.bigint() / 1_000_000n : BigInt(Date.now())),
      (ok, wireOrCode, cause) => Object.freeze({ok, wireOrCode, cause}),
    );
    if (!result.ok) {
      if (result.wireOrCode === 'MoonBitHostFailure') throw failure(result.wireOrCode, result.cause);
      if (result.cause !== undefined) throw result.cause;
      throw failure(result.wireOrCode);
    }
    if (observedFrame !== undefined) retain?.(observedFrame);
    return Object.freeze(JSON.parse(result.wireOrCode) as WireRunState);
  };
}

declare const observationBrand: unique symbol;
type Observation = Readonly<{[observationBrand]: true}>;
const observations = new WeakMap<Observation, ReturnType<typeof bindNodeRequestRunStatus>>();

export function installNodeClientRunStateObservation(selection: Selection): Observation {
  // The physical Journal constructor owns the nominal original.
  if (observeOriginalClientRequestJournalCustody(selection.journal).journalClosed)
    throw failure('RunStateObservationUnavailable');
  const observation = Object.freeze({}) as Observation;
  observations.set(observation, bindNodeRequestRunStatus(selection));
  return observation;
}

export async function observeClientRunState(observation: Observation | undefined,
  service: RunStateService, request: RunStateRequest): Promise<WireRunState> {
  const selected = Object.freeze({...request, indexKey: Object.freeze({...request.indexKey})});
  const installed = observation === undefined ? undefined : observations.get(observation);
  if (installed === undefined) {
    await authorizeRunStateRequest(service, selected);
    throw failure('RunStateObservationUnavailable');
  }
  return installed({
    ref: selected.indexKey,
    authorize: () => authorizeRunStateRequest(service, selected),
    observe: async () => ({state: await inspectAuthorizedRunState(service, selected), current: () => true}),
  });
}
