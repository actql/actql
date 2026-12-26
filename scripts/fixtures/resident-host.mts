import {checked} from '../../adapters/host-common/runtime-result.mjs';
import type {remoteSiteControl} from '../../adapters/host-common/remote-site-control.mjs';

type ResidentHost = {
  strategyRemoteCoordinatorJournalCreate(authority: string): unknown;
  strategyRemoteCoordinatorIntentPrepare(journal: unknown, request: unknown): unknown;
  clientResidentAdmissionDurableJson(admission: unknown): unknown;
  clientResidentAdmitDurableJson(body: string): unknown;
  clientResidentRestoreDurable(journal: unknown, durable: unknown): unknown;
  clientResidentDurableRevision(durable: unknown): number;
  clientResidentDurableRequest(durable: unknown): unknown;
  clientResidentPrepareResponseObservation(record: unknown, response: unknown): unknown;
  clientResidentResponseDurableJson(durable: unknown, transition: unknown, response: unknown): unknown;
  clientResidentCanRetireReleaseDelivery(record: unknown): boolean;
  clientResidentPollMaterials(request: unknown, binding: unknown, materials: string): unknown;
  strategyRemoteCoordinatorRecordStatus(record: unknown): readonly string[];
  clientResidentAcceptedSiteOutput(durable: unknown): unknown;
};

// The physical gateway and the recovering receiver borrow one Host instance.
// The receiver never imports a separately compiled Coordinator.
export function residentHost(host: ResidentHost, site: ReturnType<typeof remoteSiteControl>) {
  return Object.freeze({
    dispatchCid: site.identity,
    dispatchJson: site.requestJson,
    dispatchRoute: site.journalKey,
    admitDispatchJson: site.admitJson,
    deliveryEnvelopeJson: site.coordinatorDeliveryEnvelopeJson,
    createJournal: (authority: string) => checked(host.strategyRemoteCoordinatorJournalCreate(authority)),
    prepareIntent: (journal: unknown, request: unknown) =>
      checked(host.strategyRemoteCoordinatorIntentPrepare(journal, request)),
    admissionDurableJson: (value: unknown) => checked(host.clientResidentAdmissionDurableJson(value)) as string,
    admitDurableJson: (body: string) => checked(host.clientResidentAdmitDurableJson(body)),
    durableDispatchCid: (value: unknown) => site.identity(host.clientResidentDurableRequest(value)),
    durableRequest: host.clientResidentDurableRequest,
    durableRevision: host.clientResidentDurableRevision,
    restoreDurable: (journal: unknown, durable: unknown) =>
      checked(host.clientResidentRestoreDurable(journal, durable)),
    admitResponseJson: site.admitResponseJson,
    prepareResponseObservation: (record: unknown, response: unknown) =>
      checked(host.clientResidentPrepareResponseObservation(record, response)),
    transitionIsReplay: site.coordinatorTransitionIsReplay,
    responseDurableJson: (durable: unknown, transition: unknown, response: unknown) =>
      checked(host.clientResidentResponseDurableJson(durable, transition, response)) as string,
    canRetireReleaseDelivery: host.clientResidentCanRetireReleaseDelivery,
    canRetireCancellationDelivery: site.coordinatorCanRetireCancellationDelivery,
    pollDispatchMaterialsJson: (request: unknown, body: string, limit: number, materials: string) =>
      checked(host.clientResidentPollMaterials(request, site.prepareInputBinding(body, limit), materials)) as string,
    recordStateCodes: host.strategyRemoteCoordinatorRecordStatus,
    acceptedSiteOutput: (durable: unknown) => {
      const fields = checked(host.clientResidentAcceptedSiteOutput(durable));
      if (Array.isArray(fields) && fields.length === 0) return undefined;
      if (!Array.isArray(fields) || fields.length !== 14 || !fields.every(value => typeof value === 'string')) {
        throw new Error('InvalidCoordinatorOutputProjection');
      }
      return {evidenceCid: fields[0] as string};
    },
  });
}
