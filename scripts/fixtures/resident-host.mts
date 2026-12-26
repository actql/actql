import {checked} from '../../adapters/host-common/runtime-result.mjs';

// The test receiver runs the common Coordinator in its own link unit.
// Only exact dispatch, observation and acknowledgement wires cross to the
// gateway. Opaque requests, journals and records stay with this instance.
type Receiver = {
  coordinatorDispatchCid(request: unknown): string;
  coordinatorDispatchJson(request: unknown): unknown;
  coordinatorDispatchRoute(request: unknown): readonly string[];
  coordinatorAdmitDispatchJson(body: string, cid: string): unknown;
  coordinatorDeliveryEnvelopeJson(request: unknown, body: string): unknown;
  coordinatorCreateJournal(authority: string): unknown;
  coordinatorPrepareIntent(journal: unknown, request: unknown): unknown;
  coordinatorAdmissionDurableJson(admission: unknown): unknown;
  coordinatorAdmitDurableJson(body: string): unknown;
  coordinatorRestoreDurable(journal: unknown, durable: unknown): unknown;
  coordinatorDurableRevision(durable: unknown): number;
  coordinatorDurableDispatchCid(durable: unknown): string;
  coordinatorDurableRequest(durable: unknown): unknown;
  coordinatorAdmitResponseJson(body: string, request: unknown, status: boolean): unknown;
  coordinatorPrepareResponseObservation(record: unknown, response: unknown): unknown;
  coordinatorTransitionIsReplay(transition: unknown): boolean;
  coordinatorResponseDurableJson(durable: unknown, transition: unknown, response: unknown): unknown;
  coordinatorCanRetireCancellationDelivery(record: unknown): boolean;
  coordinatorCanRetireReleaseDelivery(record: unknown): boolean;
  coordinatorPollDispatchMaterialsJson(request: unknown, body: string, limit: number, materials: string): unknown;
  coordinatorRecordStateCodes(record: unknown): readonly string[];
  coordinatorAcceptedSiteOutput(durable: unknown): unknown;
};

const receiver: Receiver = await import(new URL(
  '../../_build/js/release/build/remote_coordinator_abi/remote_coordinator_abi.js', import.meta.url,
).href);

export const residentHost = Object.freeze({
  dispatchCid: receiver.coordinatorDispatchCid,
  dispatchJson: (request: unknown) => checked(receiver.coordinatorDispatchJson(request)) as string,
  dispatchRoute: receiver.coordinatorDispatchRoute,
  admitDispatchJson: (body: string, cid: string) => checked(receiver.coordinatorAdmitDispatchJson(body, cid)),
  deliveryEnvelopeJson: (request: unknown, body: string) =>
    checked(receiver.coordinatorDeliveryEnvelopeJson(request, body)) as string,
  createJournal: (authority: string) => checked(receiver.coordinatorCreateJournal(authority)),
  prepareIntent: (journal: unknown, request: unknown) => checked(receiver.coordinatorPrepareIntent(journal, request)),
  admissionDurableJson: (value: unknown) => checked(receiver.coordinatorAdmissionDurableJson(value)) as string,
  admitDurableJson: (body: string) => checked(receiver.coordinatorAdmitDurableJson(body)),
  durableDispatchCid: receiver.coordinatorDurableDispatchCid,
  durableRequest: receiver.coordinatorDurableRequest,
  durableRevision: receiver.coordinatorDurableRevision,
  restoreDurable: (journal: unknown, durable: unknown) => checked(receiver.coordinatorRestoreDurable(journal, durable)),
  admitResponseJson: (body: string, request: unknown, status: boolean) =>
    checked(receiver.coordinatorAdmitResponseJson(body, request, status)),
  prepareResponseObservation: (record: unknown, response: unknown) =>
    checked(receiver.coordinatorPrepareResponseObservation(record, response)),
  transitionIsReplay: receiver.coordinatorTransitionIsReplay,
  responseDurableJson: (durable: unknown, transition: unknown, response: unknown) =>
    checked(receiver.coordinatorResponseDurableJson(durable, transition, response)) as string,
  canRetireReleaseDelivery: receiver.coordinatorCanRetireReleaseDelivery,
  canRetireCancellationDelivery: receiver.coordinatorCanRetireCancellationDelivery,
  pollDispatchMaterialsJson: (request: unknown, body: string, limit: number, materials: string) =>
    checked(receiver.coordinatorPollDispatchMaterialsJson(request, body, limit, materials)) as string,
  recordStateCodes: receiver.coordinatorRecordStateCodes,
  acceptedSiteOutput: (durable: unknown) => {
    const fields = checked(receiver.coordinatorAcceptedSiteOutput(durable));
    if (Array.isArray(fields) && fields.length === 0) return undefined;
    if (!Array.isArray(fields) || fields.length !== 14 || !fields.every(value => typeof value === 'string')) {
      throw new Error('InvalidCoordinatorOutputProjection');
    }
    return {evidenceCid: fields[0] as string};
  },
});
