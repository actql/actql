// Use the same Common status operation with the accepted client_requests
// layout. This adapter only joins the Journal's nominal frame to its Store.
import {authorizeRunStateRequest, inspectAuthorizedRunState} from
  '../host-common/run-state-access.mjs';
import {observeOriginalClientRequestJournalCustody, type openClientRequestJournal} from './client-request-journal.mjs';
import {sameRunStateRow} from './client-request-journal-records.mjs';
import type {WireRunRef, WireRunState} from '../../packages/client-wire/index.js';
import type {RunStateRequest, RunStateService} from '../host-common/run-state-access.mjs';

type Journal = Pick<ReturnType<typeof openClientRequestJournal>, 'lookupRunDefinition' |
  'retainedRunStateRow' | 'commitRunStateObservation'>;
type Frame = NonNullable<ReturnType<Journal['lookupRunDefinition']>>;
type State = Partial<WireRunState>;
type Row = ReturnType<Journal['retainedRunStateRow']>;
type Original = Readonly<{frame: Frame; row: Row; runId: string; revision: bigint; priorKey: string | undefined}>;
type Selection = Readonly<{
  journal: Journal;
  requestControl: Parameters<Journal['retainedRunStateRow']>[1];
  publicationControl: Parameters<Journal['retainedRunStateRow']>[2];
}>;
type Evidence = Readonly<{state: State; current(): boolean}>;
type Outcome = Readonly<{ok: boolean; wireOrCode: string; cause: unknown}>;
type RequestStatusSource = Readonly<{
  authorize(): void | Promise<void>;
  read(): Original;
  observe(original: Original, at: string): Promise<Readonly<{wire: string; current(): boolean}>>;
  publish(original: Original, revision: number, key: string): void;
  same(before: Original, after: Original, change?: Readonly<{revision: number; key: string}>): boolean;
}>;
type Runtime = Readonly<{clientNodeRequestStatusRun(source: RequestStatusSource): Promise<Outcome>}>;
type Operation = Readonly<{
  ref: WireRunRef;
  original?: Frame;
  authorize(): void | Promise<void>;
  observe(frame: Frame, at: string): Promise<Evidence>;
  retain?(frame: Frame): void;
}>;

const failure = (code: string, cause?: unknown) => Object.assign(new Error(code, {cause}), {code});

export function bindNodeRequestRunStatus({journal, requestControl, publicationControl}: Selection) {
  const runtime = requestControl as unknown as Runtime;
  return async ({ref, original, authorize, observe, retain}: Operation): Promise<WireRunState> => {
    if (typeof runtime.clientNodeRequestStatusRun !== 'function') {
      await authorize();
      throw failure('RunStateObservationUnavailable');
    }
    let latestFrame = original;
    const result = await runtime.clientNodeRequestStatusRun({
      authorize,
      read: () => {
        const frame = journal.lookupRunDefinition(ref, requestControl, publicationControl, latestFrame);
        if (frame === undefined) throw failure('RunStateAccessDenied');
        latestFrame = frame;
        const row = journal.retainedRunStateRow(frame, requestControl, publicationControl);
        return {frame, row, runId: publicationControl.runDefinitionRunId(frame.runDefinition),
          revision: BigInt(row.state_revision), priorKey: row.state_observation_key ?? undefined};
      },
      observe: async ({frame}, at) => {
        const observed = await observe(frame, at);
        return {wire: JSON.stringify(observed.state), current: () => observed.current()};
      },
      publish: ({frame}, revision, key) => journal.commitRunStateObservation(frame, requestControl, publicationControl, revision, key),
      same: (before, after, change) => sameRunStateRow(after.row, before.row, change),
    });
    if (!result.ok) {
      if (result.wireOrCode === 'MoonBitHostFailure') throw failure(result.wireOrCode, result.cause);
      if (result.cause !== undefined) throw result.cause;
      throw failure(result.wireOrCode);
    }
    if (latestFrame !== undefined) retain?.(latestFrame);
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
