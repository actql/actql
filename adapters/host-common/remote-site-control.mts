import {checked} from './runtime-result.mjs';

type Quantity = number | bigint;
// The compiled Common bindings own opaque values and Result admission.
type GatewayPort = unknown;
type GatewayReply =
  | {action: 'unmatched'}
  | {action: 'not_seen'; work: GatewayPort}
  | {action: 'replay'; receiver: GatewayPort}
  | {action: 'report'; work: GatewayPort; receiver: GatewayPort}
  | {action: 'observe'; work: GatewayPort; operation: unknown; response: unknown; statusReply: boolean; receiver: GatewayPort; original: boolean};
type GatewayReceiver = (work: GatewayPort) => void;
type CommonSiteBindings = {
  strategyRemoteGatewayRetainedReceipts(): (binding: string, reportCid: string) => (() => void) | undefined;
  strategyRemoteGatewayQueue(limit: number, absent: undefined, coordinator: GatewayPort): unknown;
  strategyRemoteGatewayOffer(queue: unknown, operation: string, dispatch: unknown, peer: unknown,
    work: GatewayPort, receive: unknown, direct: unknown, read: unknown, admit: unknown,
    input: string, wire: string, subject: string, transfer: string,
    chunks: number, manifest: number, referenced: bigint, observe: boolean,
    encode: () => string, accept: GatewayReceiver, cancel: GatewayReceiver): string;
  strategyRemoteGatewayAdmission(queue: unknown, peer: unknown, work: GatewayPort,
    cid: string, wire: string, absent: undefined): boolean;
  strategyRemoteGatewayGetAdmission(queue: unknown, peer: unknown, cid: string, absent: undefined): GatewayPort;
  strategyRemoteGatewayPoll(queue: unknown, peer: unknown): string | undefined;
  strategyRemoteGatewayReply(queue: unknown, peer: unknown, body: string, admit: (work: GatewayPort) => boolean,
    report: (work: GatewayPort, receiver: GatewayPort) => void, notSeen: GatewayReceiver,
    observe: (work: GatewayPort, operation: unknown, response: unknown, statusReply: boolean,
      receiver: GatewayPort, original: boolean) => void, replay: GatewayReceiver): void;
  strategyRemoteGatewayDelivery(queue: unknown, work: GatewayPort, operation: unknown, response: unknown,
    durable: boolean, current: (method: string) => boolean): 'await_execution' | 'retain' | 'complete';
  strategyRemoteGatewayDetach(queue: unknown, work: GatewayPort, lastWaiter: boolean): void;
  strategyRemoteGatewayWithdraw(queue: unknown, dispatch: unknown, reject: GatewayReceiver): boolean;
  strategyRemoteGatewayCurrent(queue: unknown, peer: unknown, cid: string,
    lend: (read: GatewayPort, current: () => boolean) => void): void;
  strategyRemoteGatewayReturn(queue: unknown, dispatch: unknown): void;
  strategyRemoteGatewayDirect(queue: unknown, peer: unknown,
    lend: (work: GatewayPort, transfer: string, observe: boolean, current: () => boolean) => boolean): number;
  strategyRemoteGatewaySize(queue: unknown): number;
  strategyRemoteGatewayClose(queue: unknown): void;
  strategyRemoteGatewayDrain(queue: unknown, reject: GatewayReceiver): void;
  strategyRemoteGatewayReplayAck(version: string, hasAck: boolean): 'output' | 'reject' | 'confirm';
  strategyRemoteDispatchIdentity(request: unknown): string;
  strategyRemoteInputBindingPrepare(body: string, maxBytes: number): unknown;
  strategyRemotePollDispatchJson(request: unknown, binding: unknown): unknown;
  strategyRemotePollOutputRequest(output: unknown): unknown;
  strategyRemotePollOutputJson(request: unknown, intent: unknown): unknown;
  strategyRemotePollOutputPlanJson(request: unknown, intent: unknown): unknown;
  strategyRemotePollOutputAdmit(body: string): unknown;
  strategyRemotePollOutputPlanAdmit(body: string): unknown;
  strategyRemoteOutputPlanAdmit(
    body: string, output: unknown, subject: unknown, maxChunks: number, maxManifestBytes: number,
    maxReferencedBytes: bigint,
  ): unknown;
  strategyRemoteOutputPlanPayloadRequest(plan: unknown): unknown;
  strategyRemoteOutputPlanTransferRequest(plan: unknown): unknown;
  strategyRemoteOutputResultAdmit(
    body: string, output: unknown, payloadRequest: unknown, transferRequest: unknown,
  ): unknown;
  strategyRemoteOutputReportReplyAdmit(body: string, result: unknown): unknown;
  strategyRemoteOutputResultProjection(result: unknown, transferRequest: unknown): unknown;
  strategyRemoteOutputExpectedIdentity(payloadRequest: unknown, transferRequest: unknown): unknown;
  strategyRemotePollDispatchAdmit(body: string): unknown;
  strategyRemotePollDispatchRequest(dispatch: unknown): unknown;
  strategyRemotePollDispatchBindingBody(dispatch: unknown): string;
  strategyRemotePollQueryJson(request: unknown): unknown;
  strategyRemotePollCancelJson(request: unknown): unknown;
  strategyRemotePollReleaseJson(request: unknown): unknown;
  strategyRemoteDispatchResponseAdmitJson(body: string, request: unknown, statusReply: boolean): unknown;
  strategyRemoteDispatchResponseProjection(response: unknown): readonly number[];
  strategyRemoteDispatchResponseEvidence(response: unknown): unknown;
  strategyRemoteDispatchResponseSubject(response: unknown): unknown;
  strategyRemoteDispatchResponseMeasurement(response: unknown): unknown;
  strategyRemoteDispatchJournalKey(request: unknown): readonly string[];
  strategyRemoteManagedOutputMeasurementIdentity(measurement: unknown): string;
  strategyRemoteManagedOutputMeasurementJson(measurement: unknown): unknown;
  strategyRemoteManagedOutputSubjectIdentity(subject: unknown): string;
  strategyRemoteManagedOutputSubjectJson(subject: unknown): unknown;
  strategyRemoteExecutionEvidenceIdentity(evidence: unknown): string;
  strategyRemoteExecutionEvidenceJson(evidence: unknown): unknown;
};

const remoteSiteControls = new WeakMap<object, ReturnType<typeof createRemoteSiteControl>>();

export function remoteSiteControl(moon: CommonSiteBindings) {
  let control = remoteSiteControls.get(moon);
  if (control !== undefined) return control;
  control = createRemoteSiteControl(moon);
  remoteSiteControls.set(moon, control);
  return control;
}

function createRemoteSiteControl(moon: CommonSiteBindings) {
  const int64 = (value: Quantity, label: string) => {
    if (typeof value === 'bigint' && value >= 0n) return value;
    if (Number.isSafeInteger(value) && value >= 0) return BigInt(value);
    throw new TypeError(`Invalid remote output ${label}`);
  };
  return Object.freeze({
    identity: moon.strategyRemoteDispatchIdentity,
    prepareInputBinding: (body: string, maxBytes: number = 1_048_576) => checked(
      moon.strategyRemoteInputBindingPrepare(body, maxBytes),
    ),
    pollJson: (value: unknown, binding: unknown) => checked(
      moon.strategyRemotePollDispatchJson(value, binding),
    ) as string,
    pollOutputRequest: moon.strategyRemotePollOutputRequest,
    pollOutputJson: (request: unknown, intent: unknown) => checked(
      moon.strategyRemotePollOutputJson(request, intent),
    ) as string,
    pollOutputPlanJson: (request: unknown, intent: unknown) => checked(
      moon.strategyRemotePollOutputPlanJson(request, intent),
    ) as string,
    admitPollOutput: (body: string) => checked(
      moon.strategyRemotePollOutputAdmit(body),
    ),
    admitPollOutputPlan: (body: string) => checked(
      moon.strategyRemotePollOutputPlanAdmit(body),
    ),
    admitOutputPlan: (
      body: string,
      output: unknown,
      subject: unknown,
      maxChunks: number,
      maxManifestBytes: number,
      maxReferencedBytes: Quantity,
    ) => checked(moon.strategyRemoteOutputPlanAdmit(
      body,
      output,
      subject,
      maxChunks,
      maxManifestBytes,
      int64(maxReferencedBytes, 'remote output plan capacity'),
    )),
    outputPlanPayloadRequest: moon.strategyRemoteOutputPlanPayloadRequest,
    outputPlanTransferRequest: moon.strategyRemoteOutputPlanTransferRequest,
    admitOutputResult: (body: string, output: unknown, payloadRequest: unknown, transferRequest: unknown) => checked(moon.strategyRemoteOutputResultAdmit(
      body,
      output,
      payloadRequest,
      transferRequest,
    )),
    admitOutputReportReply: (body: string, result: unknown) => checked(
      moon.strategyRemoteOutputReportReplyAdmit(body, result)) as boolean,
    outputResultProjection: (result: unknown, transferRequest: unknown) => checked(
      moon.strategyRemoteOutputResultProjection(result, transferRequest),
    ),
    outputExpectedIdentity: (payloadRequest: unknown, transferRequest: unknown) => moon.strategyRemoteOutputExpectedIdentity(
        payloadRequest,
        transferRequest,
      ),
    admitPollDispatch: (body: string) => checked(
      moon.strategyRemotePollDispatchAdmit(body),
    ),
    pollDispatchRequest: moon.strategyRemotePollDispatchRequest,
    pollDispatchBindingBody: moon.strategyRemotePollDispatchBindingBody,
    pollQueryJson: (value: unknown) => checked(moon.strategyRemotePollQueryJson(value)) as string,
    pollCancelJson: (value: unknown) => checked(moon.strategyRemotePollCancelJson(value)) as string,
    pollReleaseJson: (value: unknown) => checked(
      moon.strategyRemotePollReleaseJson(value),
    ) as string,
    admitResponseJson: (body: string, request: unknown, statusReply: boolean) => checked(
      moon.strategyRemoteDispatchResponseAdmitJson(
        body,
        request,
        statusReply,
      ),
    ),
    responseProjection: moon.strategyRemoteDispatchResponseProjection,
    gatewayQueue: moon.strategyRemoteGatewayQueue,
    gatewayOffer: moon.strategyRemoteGatewayOffer,
    gatewayAdmission: moon.strategyRemoteGatewayAdmission,
    gatewayGetAdmission: moon.strategyRemoteGatewayGetAdmission,
    gatewayPoll: moon.strategyRemoteGatewayPoll,
    gatewayReply(queue: unknown, peer: unknown, body: string, admit: (work: GatewayPort) => boolean): GatewayReply {
      let next: GatewayReply = {action: 'unmatched'};
      moon.strategyRemoteGatewayReply(queue, peer, body, admit,
        (work, receiver) => { next = {action: 'report', work, receiver}; },
        work => { next = {action: 'not_seen', work}; },
        (work, operation, response, statusReply, receiver, original) => {
          next = {action: 'observe', work, operation, response, statusReply, receiver, original};
        },
        receiver => { next = {action: 'replay', receiver}; });
      return next;
    },
    gatewayRetainedReceipts: moon.strategyRemoteGatewayRetainedReceipts,
    gatewayDelivery: moon.strategyRemoteGatewayDelivery,
    gatewayDetach: moon.strategyRemoteGatewayDetach,
    gatewayWithdraw: moon.strategyRemoteGatewayWithdraw,
    gatewayCurrent: moon.strategyRemoteGatewayCurrent,
    gatewayReturn: moon.strategyRemoteGatewayReturn,
    gatewayDirect: moon.strategyRemoteGatewayDirect,
    gatewaySize: moon.strategyRemoteGatewaySize,
    gatewayClose: moon.strategyRemoteGatewayClose,
    gatewayDrain: moon.strategyRemoteGatewayDrain,
    gatewayReplayAck(body: string, ack: unknown) {
      let version: unknown;
      try { version = JSON.parse(body)?.version; } catch {}
      return moon.strategyRemoteGatewayReplayAck(typeof version === 'string' ? version : '', typeof ack === 'string');
    },
    responseEvidence: moon.strategyRemoteDispatchResponseEvidence,
    responseSubject: moon.strategyRemoteDispatchResponseSubject,
    responseMeasurement: moon.strategyRemoteDispatchResponseMeasurement,
    journalKey: moon.strategyRemoteDispatchJournalKey,
    managedOutputMeasurementIdentity:
      moon.strategyRemoteManagedOutputMeasurementIdentity,
    managedOutputMeasurementJson: (value: unknown) => checked(
      moon.strategyRemoteManagedOutputMeasurementJson(value),
    ) as string,
    managedOutputSubjectIdentity:
      moon.strategyRemoteManagedOutputSubjectIdentity,
    managedOutputSubjectJson: (value: unknown) => checked(
      moon.strategyRemoteManagedOutputSubjectJson(value),
    ) as string,
    evidenceIdentity: moon.strategyRemoteExecutionEvidenceIdentity,
    evidenceJson: (value: unknown) => checked(
      moon.strategyRemoteExecutionEvidenceJson(value),
    ) as string,
  });
}
