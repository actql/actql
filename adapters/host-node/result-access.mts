// Node ports for Result access owned by the installed MoonBit Host.
import type {describeAuthorizedResult} from '../host-common/result-access.mjs';
import {finishResultDeliverySink, ResultDeliveryError, sinkWriteFailure, writeResultDeliverySink}
  from '../host-common/result-delivery.mjs';
import type {bindNodeValuesPublicationInstallation} from './client-values-publication-installation.mjs';
import type {Handler} from './in-process-client.mjs';
import type {NodeResultDelivery} from './in-process-result.mjs';
import type {createLocalReadAuthorizations} from './local-result-authorization.mjs';
import type {createLocalResultReadWorkspace} from './local-result-read-workspace.mjs';
import type {openOrdinaryValuesPublisher} from './ordinary-values-publication-owner.mjs';

type AttemptReader = ReturnType<typeof bindNodeValuesPublicationInstallation>['readDeliveryAttemptWire'];
type ResultAuthorization = Pick<ReturnType<typeof createLocalReadAuthorizations>, 'result'>;
type AttemptRequest = Parameters<Handler<'delivery-attempt'>>[0];
type Publication = ReturnType<typeof bindNodeValuesPublicationInstallation>;
type DescriptionRead = Publication['describeResultWire'];
type DescriptionRequest = Parameters<typeof describeAuthorizedResult>[1];
type ResultReadWorkspace = Pick<ReturnType<typeof createLocalResultReadWorkspace>,
  'begin' | 'journalFunding' | 'metadata' | 'close'>;
type PayloadReader = ReturnType<Awaited<ReturnType<typeof openOrdinaryValuesPublisher>>['preparePayloadReader']>;
type DeliveryWorkspace = Pick<ReturnType<typeof createLocalResultReadWorkspace>,
  'begin' | 'close' | 'deliveryJournalFunding' | 'journalFunding' | 'metadata' |
  'metadataFinish' | 'prepare' | 'serializer' | 'row' | 'rows'>;
type DeliveryLimits = Parameters<DeliveryWorkspace['prepare']>[2];
type FrameLimits = Parameters<DeliveryWorkspace['prepare']>[3];

export type {deliverAuthorizedResult, describeAuthorizedResult} from '../host-common/result-access.mjs';

export function bindNodeJournalReadFunding(workspace: ResultReadWorkspace,
  request: Parameters<ResultReadWorkspace['journalFunding']>[0],
  reserveBody?: (bytes: number) => undefined,
): Parameters<DescriptionRead>[2] {
  return workspace.journalFunding(request, reserveBody);
}

type InspectSavedAttempt = (request: AttemptRequest,
  authorize: (facts: Parameters<ResultAuthorization['result']>[0]) => Promise<boolean>,
  begin: () => void, read: (operation: Parameters<AttemptReader>[3], cancelled: () => boolean) => string,
  measure: (bytes: number) => void, close: (failure: unknown) => void) => Promise<unknown>;

export function installNodeValuesDeliveryAttempt({inspect, read, authorization, now, workspace}: Readonly<{
  inspect: InspectSavedAttempt;
  read: AttemptReader;
  authorization: Pick<ResultAuthorization, 'result'>;
  now(): string;
  workspace: ResultReadWorkspace;
}>): Handler<'delivery-attempt'> {
  return request => inspect(request, facts => authorization.result(facts, facts),
    () => workspace.begin(request),
    (operation, cancelled) => read(request.ref, cancelled, bindNodeJournalReadFunding(workspace, request), operation, now),
    bytes => workspace.metadata(request, bytes), failure => workspace.close(request, failure));
}

type DescribeSavedResult = (input: DescriptionRequest, signal: AbortSignal | undefined,
  authorize: (request: DescriptionRequest) => Promise<boolean>, begin: (request: DescriptionRequest) => void,
  read: (request: DescriptionRequest) => string,
  close: (request: DescriptionRequest, failure: unknown) => void) => ReturnType<typeof describeAuthorizedResult>;

export function installNodeValuesResultDescription({describe, read, authorization, now, limits,
  maximumBytes, workspace}: Readonly<{
  describe: DescribeSavedResult;
  read: DescriptionRead;
  authorization: Pick<ResultAuthorization, 'result'>;
  now(): string;
  limits: Parameters<DescriptionRead>[4];
  maximumBytes: number;
  workspace: ResultReadWorkspace;
}>): (request: DescriptionRequest, signal?: AbortSignal) => ReturnType<typeof describeAuthorizedResult> {
  return (input, signal) => describe(input, signal,
    request => authorization.result(request, request), request => workspace.begin(request),
    request => read(request.indexKey, () => signal?.aborted === true, bindNodeJournalReadFunding(workspace, request),
      request, limits, maximumBytes, now, () => signal?.reason),
    (request, failure) => workspace.close(request, failure));
}

type SavedDeliveryRequest = Parameters<NodeResultDelivery>[0];
type SavedDeliverySignal = Parameters<NodeResultDelivery>[2];
type RunSavedDelivery = (input: SavedDeliveryRequest, signal: SavedDeliverySignal, owners: object,
  authorize: (request: SavedDeliveryRequest) => Promise<boolean>, begin: (request: SavedDeliveryRequest) => void,
  initialWindow: number, deliver: (request: SavedDeliveryRequest, window: () => number,
    resize: (prepare: (previous: number) => number) => number, funded: (fund: () => number) => boolean) => Promise<unknown>,
  close: (request: SavedDeliveryRequest, failure: unknown) => void) => Promise<unknown>;

type ResultPayloadOffer = Parameters<ReturnType<Parameters<Publication['deliverSavedResult']>[3]['open']>['receive']>[0];
type NodeValuesResultDeliveryRuntime = Readonly<{
  clientNodeRunValuesResultDelivery: RunSavedDelivery;
  clientNodeValuesResultDeliveryChunk(offer: ResultPayloadOffer): Parameters<PayloadReader['start']>[2];
  clientNodeCloseValuesResultDeliveryReader(reader: PayloadReader): Promise<void>;
  clientKeepNodeValuesResultDeliveryCleanup(error: ResultDeliveryError, retry?: () => Promise<boolean>): ResultDeliveryError;
}>;

export function installNodeValuesResultDelivery({runtime, publication, authorization, now, prepareReader,
  workspace, deliveryOwners, limits, frameLimits, payloadLimits}: Readonly<{
  runtime: NodeValuesResultDeliveryRuntime;
  publication: Pick<Publication, 'deliverSavedResult'>;
  authorization: ResultAuthorization;
  now(): string;
  prepareReader: (assertCurrent: () => undefined) => PayloadReader;
  workspace: DeliveryWorkspace;
  deliveryOwners: object;
  limits: DeliveryLimits;
  frameLimits: FrameLimits;
  payloadLimits: Parameters<PayloadReader['start']>[1];
}>): NodeResultDelivery {
  return (input, sink, signal) => runtime.clientNodeRunValuesResultDelivery(input, signal, deliveryOwners,
    request => authorization.result(request, request), request => workspace.begin(request),
    payloadLimits.windowBytes, async (request, window, resize, funded) => {
      const checkCancellation = (): undefined => { signal?.throwIfAborted(); };
      const fund = bindNodeJournalReadFunding(workspace, request, workspace.deliveryJournalFunding(request));
      return await publication.deliverSavedResult(request.indexKey, fund, {
        attemptId: request.attemptId, resultName: request.resultName, format: request.format,
        principal: request.principalId, purpose: request.purpose, maxBytes: limits.maxWireBytes,
        maxRowBytes: frameLimits.maxRowBytes, maxChunkBytes: window(),
      }, {
        prepare(payloadBytes, rowCount, resultSchemaWire, resultFields) {
          workspace.metadataFinish(request, true);
          return resize(previous => workspace.prepare(request, {
            payloadBytes: Number(payloadBytes), rowCount: Number(rowCount), resultSchemaWire, resultFields,
          }, limits, frameLimits, previous));
        },
        retain(serializer) { workspace.serializer(request, serializer); },
        open(payload) {
          const reader = prepareReader(checkCancellation);
          return {checkCancellation,
            fundFrame(units) { return funded(() => workspace.row(request, units).window); },
            fundRows(rows) { workspace.rows(request, rows); },
            receive(offer) {
              return reader.start(payload, {...payloadLimits, windowBytes: window()},
                runtime.clientNodeValuesResultDeliveryChunk(offer), signal).then(() => undefined);
            },
            close: () => runtime.clientNodeCloseValuesResultDeliveryReader(reader),
          };
        },
        releaseOutput() { workspace.metadataFinish(request); },
        fundOutput(size) { workspace.metadata(request, size); },
        write(bytes) {
          return writeResultDeliverySink(sink, Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength), signal);
        },
        writeFailed: sinkWriteFailure,
        finish() { return finishResultDeliverySink(sink, signal); },
        cancelled() { return signal?.aborted === true; },
        cancelledError() { return signal?.reason ?? new DOMException('The read was cancelled', 'AbortError'); },
        cleanupError(primary, cleanup, retry) {
          return runtime.clientKeepNodeValuesResultDeliveryCleanup(
            Object.assign(new ResultDeliveryError('ResultDeliveryFailed', primary), {
              cleanupErrors: Object.freeze([cleanup]),
            }), retry);
        },
      }, now);
    }, (request, failure) => workspace.close(request, failure, true));
}
