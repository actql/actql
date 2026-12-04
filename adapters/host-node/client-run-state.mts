// Observe the legacy client_requests layout through its original Journal CAS.
import {authorizeRunStateRequest, inspectAuthorizedRunState} from
  '../host-common/run-state-access.mjs';
import {observeOriginalClientRequestJournalCustody, type openClientRequestJournal} from './client-request-journal.mjs';
import {validRunState} from '../../packages/client-wire/index.mjs';
import type {WireRunRef, WireRunState} from '../../packages/client-wire/index.js';
import type {RunStateRequest, RunStateService} from '../host-common/run-state-access.mjs';

type Journal = Pick<ReturnType<typeof openClientRequestJournal>, 'lookupRunDefinition' | 'publishRunState'>;
type Frame = NonNullable<ReturnType<Journal['lookupRunDefinition']>>;
type State = Parameters<Journal['publishRunState']>[1];
type Selection = Readonly<{
  journal: Journal;
  requestControl: Parameters<Journal['publishRunState']>[2];
  publicationControl: Parameters<Journal['publishRunState']>[3];
}>;
type Evidence = Readonly<{state: State; current(): boolean}>;
type Operation = Readonly<{
  ref: WireRunRef;
  original?: Frame;
  authorize(): void | Promise<void>;
  observe(frame: Frame, at: string): Promise<Evidence>;
  retain?(frame: Frame): void;
}>;

const failure = (code: string, cause?: unknown) => Object.assign(new Error(code, {cause}), {code});

// An injected handler returns an unadmitted value. Installed handlers already
// return the MoonBit issuer's reply.
export function validateInjectedRunState<Request>(observe?: (request: Request) => unknown) {
  if (typeof observe !== 'function') return observe;
  return async (request: Request) => {
    const state = await observe(request);
    if (!validRunState(state)) throw failure('InvalidClientHostRunState');
    return state;
  };
}

export function bindNodeRequestRunStatus({journal, requestControl, publicationControl}: Selection) {
  return async ({ref, original, authorize, observe, retain}: Operation): Promise<WireRunState> => {
    for (let attempt = 0; attempt < 8; attempt++) {
      await authorize();
      const frame = journal.lookupRunDefinition(ref, requestControl, publicationControl, original);
      if (frame === undefined) throw failure('RunStateAccessDenied');
      try {
        const evidence = await observe(frame, new Date().toISOString());
        await authorize();
        if (!evidence.current()) continue;
        const wire = journal.publishRunState(frame, evidence.state, requestControl, publicationControl);
        retain?.(frame);
        return Object.freeze(JSON.parse(wire) as WireRunState);
      } catch (cause) {
        if ((cause as {code?: unknown} | undefined)?.code !== 'RunStateObservationChanged') throw cause;
      }
    }
    throw failure('RunStateObservationUnstable');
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
