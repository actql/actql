import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {projectRemoteDispatchResponse} from './remote-site-client.mjs';
import type {bindDirectTransferHttps} from '../site-node/https-direct-transfer.mjs';

type SiteControl = ReturnType<typeof runtimeCore>['remoteSiteControl'];
type SiteBinding = Readonly<{siteKey: string; siteGeneration: number}>;
type DispatchOperation = {dispatch: Parameters<SiteControl['identity']>[0]; signal?: AbortSignal};
type DispatchAnswer = ReturnType<typeof projectRemoteDispatchResponse>;
type OriginalSiteObservation = Readonly<{
  binding: SiteBinding;
  body: string;
  response: ReturnType<SiteControl['admitResponseJson']>;
}>;
type OriginalSiteObserver<T extends object> =
  (observation: OriginalSiteObservation) => T | Promise<T>;
type ObservedDispatch<T extends object> = DispatchAnswer & Readonly<{originalObservation: T}>;
type DispatchDelivery = Pick<DispatchOperation, 'signal'> & (
  {dispatch: DispatchOperation['dispatch']; inputBindingBody: string; dispatchEnvelope?: undefined} |
  {dispatch?: DispatchOperation['dispatch']; inputBindingBody?: string; dispatchEnvelope: string});
type RetainedInput = Pick<typeof import('../../packages/run-host-core/index.mjs'),
  'retainedInputIntentFacts' | 'retainedInputPlanEnvelope' | 'admitRetainedInputPlan' |
  'retainedInputPlanFacts' | 'retainedInputTransferEnvelope' | 'admitRetainedInputResult' |
  'prepareRetainedInputCurrentQuery' | 'retainedInputCurrentEnvelope' | 'admitRetainedInputCurrentReply'>;
type RetainedPlan = ReturnType<RetainedInput['admitRetainedInputPlan']>;
type RetainedResult = ReturnType<RetainedInput['admitRetainedInputResult']>;
type RetainedCurrent = ReturnType<RetainedInput['admitRetainedInputCurrentReply']>;
type RetainedLimits = Parameters<RetainedInput['admitRetainedInputPlan']>[3];
type ObservationReceipt = Readonly<{
  outputAckWire?: string;
  canRetireReleaseDelivery?(): boolean;
  canRetireCancellationDelivery?(): boolean;
}>;
type RetainedObservation = Readonly<{
  operation: 'retained-plan' | 'retained-transfer' | 'retained-current';
  dispatch: DispatchOperation['dispatch'];
  binding: SiteBinding;
  saved: Readonly<{wire: string; cid: string}>;
  admitted: RetainedPlan | RetainedResult | RetainedCurrent;
}>;
type OutputAnswer = Readonly<{
  result: ReturnType<SiteControl['admitOutputResult']>;
  resultWire: string;
  resultCid: string;
  payloadRequestCid: string;
  payloadDigest: string;
  transferRequestCid: string;
  transferRevision: number;
}>;
type OutputDelivery = DispatchOperation & {
  intent: Parameters<SiteControl['admitOutputResult']>[1];
  payloadRequest: Parameters<SiteControl['admitOutputResult']>[2];
  transferRequest: Parameters<SiteControl['admitOutputResult']>[3];
};
type PlanDelivery = DispatchOperation & {
  intent: Parameters<SiteControl['admitOutputPlan']>[1];
  subject: Parameters<SiteControl['admitOutputPlan']>[2];
  maxChunks: number;
  maxManifestBytes: number;
  maxReferencedBytes: bigint;
};
type OriginalOutputObservation = Readonly<{body: string; binding: SiteBinding}>;
type WorkOutputDelivery = OutputDelivery & {envelope: string; observeOnly?: boolean; directDelivery?: unknown};
type WorkPlanDelivery = PlanDelivery & {envelope: string};
type PlanAnswer = Readonly<{
  plan: ReturnType<SiteControl['admitOutputPlan']>;
  planWire: string;
  payloadRequest: ReturnType<SiteControl['outputPlanPayloadRequest']>;
  transferRequest: ReturnType<SiteControl['outputPlanTransferRequest']>;
}>;
type OriginalRetainedPoll<Reply> = Readonly<{
  envelope: string;
  admit(saved: Readonly<{wire: string; cid: string}>): Reply;
}>;
type AdoptedGatewayOperations = {
  host?: string;
  port?: number;
  control: SiteControl;
  receiveObservation?(observation: Readonly<{body: string; binding: SiteBinding}>):
    ObservationReceipt | void | Promise<ObservationReceipt | void>;
  maxRequestBytes?: number;
  maxPendingDispatches?: number;
  idlePollMilliseconds?: number;
} & ({retainedInput: RetainedInput;
  receiveRetainedInput(observation: RetainedObservation): void | Promise<void>;} |
  {retainedInput?: undefined; receiveRetainedInput?: undefined});

type WorkCurrentReply = Readonly<{query: string; reply: string}>;
export type ReadRetainedConsumerCurrent = (
  request: Readonly<{binding: SiteBinding; consumerCid: string; queryId: string}>,
  signal: AbortSignal,
) => Promise<WorkCurrentReply | undefined>;

type WorkObservation<T extends object> = {
  receiveOriginalObservation: OriginalSiteObserver<T>;
  readRetainedConsumerCurrent?: ReadRetainedConsumerCurrent;
};
type OutboundSiteGateway = Readonly<{
  origin: string;
  port: number;
  returnRetainedConsumer(dispatch: DispatchOperation['dispatch']): void;
  observeSiteAdmission(options: {
    siteKey: string;
    siteGeneration: number;
    requestCid: string;
    envelope: string;
    admit(body: string): boolean;
    timeoutMilliseconds: number;
    signal?: AbortSignal;
  }): Promise<boolean>;
  dispatch<T extends object>(options: DispatchDelivery & WorkObservation<T>):
    Promise<ObservedDispatch<T>>;
  dispatch(options: DispatchDelivery): Promise<DispatchAnswer>;
  output<T>(options: WorkOutputDelivery & {
    receiveOriginal(observation: OriginalOutputObservation): Readonly<{outputAckWire: string; originalObservation: T}> |
      Promise<Readonly<{outputAckWire: string; originalObservation: T}>>;
  }): Promise<OutputAnswer & Readonly<{originalObservation: T}>>;
  output(options: OutputDelivery): Promise<OutputAnswer>;
  plan<T>(options: WorkPlanDelivery & {
    receiveOriginal(observation: OriginalOutputObservation): T | Promise<T>;
  }): Promise<PlanAnswer & Readonly<{originalObservation: T}>>;
  plan(options: PlanDelivery): Promise<PlanAnswer>;
  query<T extends object>(options: DispatchOperation & WorkObservation<T>):
    Promise<ObservedDispatch<T>>;
  query(options: DispatchOperation): Promise<DispatchAnswer>;
  retainedPlan<Reply>(options: DispatchOperation & {
    original: OriginalRetainedPoll<Reply>;
  }): Promise<Reply>;
  retainedPlan(options: DispatchOperation & {intent: Parameters<RetainedInput['admitRetainedInputPlan']>[0];
    current: Parameters<RetainedInput['admitRetainedInputPlan']>[2]; limits: RetainedLimits}): Promise<RetainedPlan>;
  retainedTransfer<Report, Receipt>(options: DispatchOperation & {
    original: OriginalRetainedPoll<Report> & {receive(report: Report): Receipt};
  }): Promise<Receipt>;
  retainedTransfer(options: DispatchOperation & {plan: RetainedPlan}): Promise<RetainedResult>;
  retainedCurrent<Reply>(options: DispatchOperation & {
    original: OriginalRetainedPoll<Reply> & {transferEnvelope: string};
  }): Promise<Reply>;
  retainedCurrent(options: DispatchOperation & {plan: RetainedPlan; queryId: string;
    limits: RetainedLimits}): Promise<RetainedCurrent>;
  release<T extends {canRetireReleaseDelivery(): boolean}>(options: DispatchOperation & {
    receiveOriginalObservation: OriginalSiteObserver<T>;
  }): Promise<ObservedDispatch<T>>;
  release(options: DispatchOperation): Promise<DispatchAnswer>;
  cancel<T extends {canRetireCancellationDelivery(): boolean}>(options: DispatchOperation & {
    receiveOriginalObservation: OriginalSiteObserver<T>;
  }): Promise<ObservedDispatch<T>>;
  cancel(options: DispatchOperation): Promise<DispatchAnswer>;
  withdraw(options: Pick<DispatchOperation, 'dispatch'>): boolean;
  pending(): number;
  close(): Promise<boolean>;
}>;

export type AdoptedOutboundSiteGatewayMaterial = Readonly<{
  host?: string;
  port?: number;
  key: string;
  cert: string;
  ca: string;
  peers: readonly Readonly<{
    fingerprint: string;
    site_key: string;
    site_generation: number;
  }>[];
}>;
export function outboundSiteCertificateFingerprint(certificate: string): string;
export function startAdoptedHttpsOutboundSiteGateway(
  material: AdoptedOutboundSiteGatewayMaterial,
  operations: AdoptedGatewayOperations,
): Promise<OutboundSiteGateway>;

export type AdoptedPlacedFileOutputMaterial = Readonly<{
  origin: string;
  route: "direct" | "store";
  destination_site_key: string;
  destination_site_generation: number;
  source_site_key: string;
  source_site_generation: number;
}>;

type WorkAbiReply<T> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: unknown}>;
type PlacedDirectBody = Readonly<{
  exact_bytes: number;
  receive(body: Uint8Array): Readonly<{status: number; body: Uint8Array}>;
}>;
type AdoptedPlacedFileMaterial = AdoptedOutboundSiteGatewayMaterial & Readonly<{
  output: AdoptedPlacedFileOutputMaterial;
  input: Readonly<{
    origin: string;
    key: string;
    cert: string;
    ca: string;
    peer_fingerprint: string;
  }>;
}>;
export type OpenBundleJournal = (path: string, fresh: boolean, maxRecordBytes: bigint) => WorkAbiReply<unknown>;
type PlacedFilePhysicalPorts = Readonly<{
  sealStoredOutput?(delivery: unknown): WorkAbiReply<void>;
}>;
type PlacedFileTransportPorts = Readonly<{
  transport: ReturnType<typeof bindPlacedFileGatewayDelivery<unknown>> &
    Pick<PlacedFilePhysicalPorts, 'sealStoredOutput'> & Readonly<{
      isOpen(): boolean;
      observeSiteAdmission(siteKey: string, siteGeneration: number, requestCid: string,
        envelope: string, timeoutMilliseconds: number, admit: (body: string) => boolean): Promise<boolean>;
    }>;
  exchangeInput: ReturnType<typeof bindDirectTransferHttps>;
}>;

export function initializeAdoptedPlacedFileSite<Original, Delivery = unknown>(
  abi: Readonly<{
    clientInitializeInstalledFileSite(original: Original, fingerprint: (pem: string) => string,
      construct: (material: AdoptedPlacedFileMaterial) => Promise<PlacedFileTransportPorts>,
      close: () => Promise<boolean>, openBundleJournal: OpenBundleJournal): Promise<WorkAbiReply<boolean>>;
    clientInstalledFileRetainedConsumerCurrentQuery: WorkCurrentBorrow<unknown>;
    clientBorrowPlacedDirectBody(delivery: Delivery, transportCid: string, peerSite: string, peerGeneration: number,
      verb: string, path: string, requestCid: string, manifestCid: string, observe: boolean,
      observationOnly: boolean):
      WorkAbiReply<PlacedDirectBody>;
  }>,
  original: Original,
  operations: AdoptedGatewayOperations |
    (() => Promise<AdoptedGatewayOperations>),
  physical: Readonly<{
    prepare(gateway: OutboundSiteGateway,
      output: AdoptedPlacedFileOutputMaterial): PlacedFilePhysicalPorts | Promise<PlacedFilePhysicalPorts>;
    close(): boolean | Promise<boolean>;
  }>,
  openBundleJournal: OpenBundleJournal,
): Promise<boolean>;

type WorkObservationReceiver<Observation extends object> = (
  site: string,
  generation: number,
  response: OriginalSiteObservation['response'],
) => WorkAbiReply<Observation>;
type WorkCurrentBorrow<CurrentPort> = (
  current: CurrentPort,
  consumerCid: string,
  peerSite: string,
  peerGeneration: number,
  queryId: string,
  signal: AbortSignal,
) => Promise<WorkAbiReply<WorkCurrentReply | undefined>>;

type PlacedOutputPlanPoll<Reply> = Readonly<{
  dispatch: PlanDelivery['dispatch'];
  intent: PlanDelivery['intent'];
  subject: PlanDelivery['subject'];
  envelope: string;
  max_chunks: number;
  max_manifest_bytes: number;
  max_referenced_bytes: bigint;
  admit(wire: string): WorkAbiReply<Reply>;
}>;
type PlacedOutputReportPoll<Receipt> = Readonly<{
  dispatch: OutputDelivery['dispatch'];
  intent: OutputDelivery['intent'];
  payload_request: OutputDelivery['payloadRequest'];
  transfer_request: OutputDelivery['transferRequest'];
  envelope: string;
  observe_only: boolean;
  direct: boolean;
  delivery: unknown;
  admit(wire: string): WorkAbiReply<Receipt>;
}>;

export function bindPlacedFileGatewayDelivery<CurrentPort>(
  gateway: OutboundSiteGateway,
  borrowCurrent: WorkCurrentBorrow<CurrentPort>,
): Readonly<{
  planOutput<Reply>(poll: PlacedOutputPlanPoll<Reply>, signal?: AbortSignal): Promise<Reply>;
  reportOutput<Receipt extends Readonly<{wire: string}>>(poll: PlacedOutputReportPoll<Receipt>,
    signal?: AbortSignal): Promise<Receipt>;
  send<Observation extends object>(dispatchEnvelope: string,
    receive: WorkObservationReceiver<Observation>, current: CurrentPort,
    signal?: AbortSignal): Promise<Observation>;
  observe<Observation extends object>(dispatch: DispatchOperation['dispatch'],
    receive: WorkObservationReceiver<Observation>, current: CurrentPort,
    signal?: AbortSignal): Promise<Observation>;
  prepareCleanup<Observation extends object>(dispatch: DispatchOperation['dispatch'], release: boolean,
    receive: WorkObservationReceiver<Observation>, confirmed: (observation: Observation) => boolean):
    (signal?: AbortSignal, alreadyRetired?: boolean) => Promise<boolean>;
}>;
