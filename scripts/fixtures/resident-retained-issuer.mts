// Runtime handles and current Coordinator callbacks stay with the same
// original compiler instance. Only admitted wires go to the HTTPS gateway.
import {dispatchFacts, siteArguments, value} from './resident-program-issuer.mjs';
import type {Admission, Definition, Dispatch, EffectAdmission, Handle, Program,
  Request, ResidentProgramBindings, Result, SiteSelection, Tasks} from './resident-program-issuer.mjs';

type Edge = Handle<'retained-edge'>;
type Producer = Handle<'retained-producer'>;
type IntentValue = Handle<'retained-intent'>;
type Intent = {producer: Producer; original: IntentValue};
type Plan = Handle<'retained-plan'>;
type Transfer = Handle<'retained-transfer'>;
type Query = Handle<'retained-query'>;
type Reply = Handle<'retained-reply'>;
type Input = Handle<'retained-input'>;
type Wire = {cid: string; wire: string};
type Destination = Pick<SiteSelection, 'siteKey' | 'siteGeneration' | 'runtimeBundleCid'>;
type Scope = {
  siteBindingCurrent: (key: string, generation: number, bundle: string) => boolean;
  authority: () => string;
  nowUnixMs: () => bigint;
  authorized: (cid: string, wire: string) => boolean;
  destination?: Destination;
};
type Limits = {maxChunks: number; maxManifestBytes: number; maxReferencedBytes: bigint};
type BindingLimits = Limits & {maxBindingBytes: number};
type TaskOriginal = [Program, Tasks, Admission, Definition];

function currentPorts({siteBindingCurrent, authority, nowUnixMs, authorized}: Scope) {
  return [(key: string, generation: string, bundle: string) =>
    siteBindingCurrent(key, Number(generation), bundle), authority, nowUnixMs, authorized] as const;
}

function limitArguments(limits: Limits) {
  return [limits.maxChunks, limits.maxManifestBytes, limits.maxReferencedBytes] as const;
}

export interface ResidentRetainedBindings extends ResidentProgramBindings {
  clientValuesHostRetainedInputEdge(...args: [...TaskOriginal, number, number]): Result<Edge>;
  clientValuesHostEffectRetainedInputEdge(allowed: EffectAdmission, definition: Definition): Result<Edge>;
  clientValuesHostRetainedInputEdgeFacts(edge: Edge): string[];
  clientValuesHostRetainedInputProducer(edge: Edge, current: () => string[]): Result<Producer>;
  clientValuesHostPrepareRetainedInputIntent(producer: Producer, destinationGrant: string, route: string,
    sourceGrant: string, attempt: string, expires: bigint, bytes: bigint, destination?: Destination): Result<IntentValue>;
  clientValuesHostAdmitRetainedInputIntent(producer: Producer, wire: string, cid: string): Result<IntentValue>;
  clientValuesHostRetainedInputIntentFacts(intent: IntentValue): string[];
  clientValuesHostRetainedInputPlanEnvelope(producer: Producer, intent: IntentValue): Result<string>;
  clientValuesHostAdmitRetainedInputPlan(...args: [Producer, IntentValue, string, string,
    ...ReturnType<typeof currentPorts>, ...ReturnType<typeof limitArguments>, Destination?]): Result<Plan>;
  clientValuesHostRetainedInputPlanFacts(plan: Plan): Result<string[]>;
  clientValuesHostRetainedInputTransferEnvelope(plan: Plan): Result<string>;
  clientValuesHostAdmitRetainedInputResult(plan: Plan, wire: string, cid: string): Result<Transfer>;
  clientValuesHostRetainedInputResultFacts(transfer: Transfer): Result<string[]>;
  clientValuesHostPrepareRetainedInputCurrentQuery(plan: Plan, id: string): Result<Query>;
  clientValuesHostPrepareRetainedConsumerCurrentQuery(...args: [Producer, string, string, string,
    string, number, string, ...ReturnType<typeof currentPorts>, Destination | undefined,
    number, ...ReturnType<typeof limitArguments>]): Result<Query>;
  clientValuesHostRetainedInputCurrentEnvelope(query: Query): Result<string>;
  clientValuesHostAdmitRetainedInputCurrentReply(...args: [Query, string, string,
    ...ReturnType<typeof limitArguments>]): Result<Reply>;
  clientValuesHostRetainedInputCurrentReplyFacts(reply: Reply): Result<string[]>;
  clientValuesHostPrepareRetainedTaskInput(...args: [Producer, () => string, string, string,
    string, ...ReturnType<typeof currentPorts>, ...ReturnType<typeof limitArguments>, number, Destination?]): Result<Input>;
  clientValuesHostRetainedTaskInputFacts(input: Input): string[];
  clientValuesHostPrepareRetainedTaskDispatch(...args: [...TaskOriginal, Request,
    number, ...ReturnType<typeof siteArguments>, Input]): Result<Dispatch>;
  clientValuesHostPrepareEffectRetainedTaskDispatch(...args: [EffectAdmission, Definition,
    Request, ...ReturnType<typeof siteArguments>, Input]): Result<Dispatch>;
}

export function residentRetainedIssuer(host: ResidentRetainedBindings) {
  return {
    prepareRetainedTaskInputEdge: (...args: [...TaskOriginal, number, number]) =>
      value(host.clientValuesHostRetainedInputEdge(...args)),
    prepareEffectRetainedTaskInputEdge: (allowed: EffectAdmission, definition: Definition) =>
      value(host.clientValuesHostEffectRetainedInputEdge(allowed, definition)),
    retainedTaskInputEdgeFacts(edge: Edge) {
      const [runDefinitionCid, producerTaskKey, producerOutputPort, producerLogicalCid, carrierContractCid,
        consumerTaskKey, consumerLogicalCid, consumerInputPort, physicalSchemaCid] =
        host.clientValuesHostRetainedInputEdgeFacts(edge);
      return {runDefinitionCid, producerTaskKey, producerOutputPort, producerLogicalCid, carrierContractCid,
        consumerTaskKey, consumerLogicalCid, consumerInputPort, physicalSchemaCid};
    },
    prepareRetainedInputProducer(edge: Edge, read: () => {authority: string; durableRecordWire: string}) {
      return value(host.clientValuesHostRetainedInputProducer(edge, () => {
        const {authority, durableRecordWire} = read();
        return [authority, durableRecordWire];
      }));
    },
    prepareRetainedInputIntent(producer: Producer, policy: {destinationGrantCid: string; routeCapabilityCid: string;
      sourceGrantCid: string; transferAttempt: string; transferExpiresUnixMs: bigint; transferMaxBytes: bigint},
      destination?: Destination): Intent {
      return {producer, original: value(host.clientValuesHostPrepareRetainedInputIntent(producer,
        policy.destinationGrantCid, policy.routeCapabilityCid, policy.sourceGrantCid, policy.transferAttempt,
        policy.transferExpiresUnixMs, policy.transferMaxBytes, destination))};
    },
    admitRetainedInputIntent(producer: Producer, saved: Wire): Intent {
      return {producer, original: value(host.clientValuesHostAdmitRetainedInputIntent(producer, saved.wire, saved.cid))};
    },
    retainedInputIntentFacts(intent: Intent): Wire {
      const [cid, wire] = host.clientValuesHostRetainedInputIntentFacts(intent.original);
      return {cid, wire};
    },
    retainedInputPlanEnvelope: (intent: Intent) =>
      value(host.clientValuesHostRetainedInputPlanEnvelope(intent.producer, intent.original)),
    admitRetainedInputPlan(intent: Intent, saved: Wire, current: Scope, limits: Limits) {
      const admitted = host.clientValuesHostAdmitRetainedInputPlan(intent.producer, intent.original,
        saved.wire, saved.cid, ...currentPorts(current), ...limitArguments(limits), current.destination);
      if (admitted.$tag === 0) {
        throw Object.assign(new Error('RunHostRetainedInputPlanRejected', {cause: admitted._0}),
          {code: 'RunHostRetainedInputPlanRejected'});
      }
      return value(admitted);
    },
    retainedInputPlanFacts(plan: Plan) {
      const [cid, wire, transferCid, transferWire, manifestCid, manifestWire] =
        value(host.clientValuesHostRetainedInputPlanFacts(plan));
      return {cid, wire, transfer: {cid: transferCid, wire: transferWire},
        manifest: {cid: manifestCid, wire: manifestWire}};
    },
    retainedInputTransferEnvelope: (plan: Plan) => value(host.clientValuesHostRetainedInputTransferEnvelope(plan)),
    admitRetainedInputResult: (plan: Plan, saved: Wire) =>
      value(host.clientValuesHostAdmitRetainedInputResult(plan, saved.wire, saved.cid)),
    retainedInputResultFacts(result: Transfer) {
      const [cid, wire, planCid, requestCid, replyWire, receiptCid, receiptWire] =
        value(host.clientValuesHostRetainedInputResultFacts(result));
      return {cid, wire, planCid, transferReply: {requestCid, wire: replyWire},
        receipt: {cid: receiptCid, wire: receiptWire}};
    },
    prepareRetainedInputCurrentQuery: (plan: Plan, id: string) =>
      value(host.clientValuesHostPrepareRetainedInputCurrentQuery(plan, id)),
    prepareRetainedConsumerCurrentQuery(original: {producer: Producer; consumer: {deliveryWire: string; cid: string};
      consumerRecordWire: string; current: Scope; limits: Limits; maxBindingBytes: number},
      peer: Pick<Destination, 'siteKey' | 'siteGeneration'>, queryId: string) {
      return value(host.clientValuesHostPrepareRetainedConsumerCurrentQuery(original.producer,
        original.consumer.deliveryWire, original.consumer.cid, original.consumerRecordWire,
        peer.siteKey, peer.siteGeneration, queryId, ...currentPorts(original.current),
        original.current.destination, original.maxBindingBytes, ...limitArguments(original.limits)));
    },
    retainedInputCurrentEnvelope: (query: Query) => value(host.clientValuesHostRetainedInputCurrentEnvelope(query)),
    admitRetainedInputCurrentReply: (query: Query, saved: Wire, limits: Limits) =>
      value(host.clientValuesHostAdmitRetainedInputCurrentReply(query, saved.wire, saved.cid, ...limitArguments(limits))),
    retainedInputCurrentReplyFacts(reply: Reply) {
      const [cid, wire, transferRecordWire, receiptCid, receiptWire] = value(host.clientValuesHostRetainedInputCurrentReplyFacts(reply));
      return {cid, wire, transferRecordWire, receipt: {cid: receiptCid, wire: receiptWire}};
    },
    prepareRetainedTaskInput(producer: Producer, receipt: Wire, destinationUseId: string,
      current: Scope & {readTransfer: () => string}, limits: BindingLimits) {
      return value(host.clientValuesHostPrepareRetainedTaskInput(producer, current.readTransfer,
        receipt.wire, receipt.cid, destinationUseId, ...currentPorts(current), ...limitArguments(limits),
        limits.maxBindingBytes, current.destination));
    },
    retainedTaskInputFacts(input: Input): Wire {
      const [cid, wire] = host.clientValuesHostRetainedTaskInputFacts(input);
      return {cid, wire};
    },
    issueRetainedTaskDispatch(...args: [...TaskOriginal, Request, number, SiteSelection, Input]) {
      const [program, tasks, admission, definition, request, task, site, input] = args;
      return dispatchFacts(host, host.clientValuesHostPrepareRetainedTaskDispatch(
        program, tasks, admission, definition, request, task, ...siteArguments(site), input));
    },
    issueEffectRetainedTaskDispatch(allowed: EffectAdmission, definition: Definition,
      request: Request, site: SiteSelection, input: Input) {
      return dispatchFacts(host, host.clientValuesHostPrepareEffectRetainedTaskDispatch(
        allowed, definition, request, ...siteArguments(site), input));
    },
  };
}
