// Client-Host HTTP ingress. Authentication and connection consent are installed
// by the Host; Run meaning and read admission stay with the existing services.
import {
  finishResponse, mayReply, readBoundedRequest, startResponse, writeResponse,
} from '../host-common/http-server-operations.mjs';
import {isLoopbackHttpRequest} from './loopback-http.mjs';
import {observeClientAuthorizationFailure} from
  './client-authentication-observation.mjs';
import {publicClientErrorReply} from './client-error-reply.mjs';
import type {describeAuthorizedResult, deliverAuthorizedResult} from '../host-common/result-access.mjs';
import {httpsRequestBodyBudget, httpsRoutePrefix, clientHostOperations, clientWorkspaceMatches,
  admitAttachedRun, prepareClientHostRequest, validResourceInspection, validResourceListing,
  validResourcePeek, validSubmissionAttempt} from
  '../../packages/client-wire/index.mjs';
import {validWireEffectfulStaticPlanViewShape, validWirePlanViewShape, validRunInspectView,
  validWireRunPlanViewShape, validWireRunExplanationViewShape, validWireRunExplanationContextViewShape, validWireRunSampleShape, validWireStaticExplanationViewShape,
  resumeControlOperationRef, validControlOperationLookup, withinResultDescriptionLimits} from '../../packages/client-wire/index.mjs';

import type {IncomingMessage, ServerResponse} from 'node:http';
import type {InstalledOperationObservation} from './installed-host-observation.mjs';
import type {NodeResultDelivery} from './in-process-result.mjs';
import type {ClientHostOperation, WireClientBody, WireClientBodyByOperation, WireConnection,
  WireOperationAttemptRef, WireRunRef, WireRunState} from '../../packages/client-wire/index.js';

type BodyByOperation = WireClientBodyByOperation;
type BodyKeys<Body> = Body extends unknown ? keyof Body : never;
type BodyField<Body, Key extends PropertyKey> =
  Body extends unknown ? Key extends keyof Body ? Body[Key] : never : never;
// The selected operation establishes which fields are available. This view
// follows the existing successful wire preparation (or its same retained copy).
type RoutedBody = Readonly<{[Key in Exclude<BodyKeys<WireClientBody>, 'ref'>]: BodyField<WireClientBody, Key>}> &
  Readonly<{ref?: WireRunRef}>;
type HostBody<Operation extends ClientHostOperation> = BodyByOperation[Operation] & Readonly<{
  principalId: string;
  signal?: AbortSignal;
  preparedProgram?: unknown;
}>;
type HostAttempt<Operation extends ClientHostOperation> = Operation extends 'submit-intent' | 'restart-intent'
  ? Readonly<{attemptRef: WireOperationAttemptRef}>
  : object;
type Handler<Operation extends ClientHostOperation, Reply = unknown> =
  (request: HostBody<Operation> & HostAttempt<Operation>) => Reply | PromiseLike<Reply>;
type ResourceDiscoveryOperation = 'resources' | 'resource-inspect' | 'resource-peek';
export type ResourceDiscoveryRequest = {
  [Operation in ResourceDiscoveryOperation]: Readonly<{
    operation: Operation;
    request: Omit<HostBody<Operation>, 'connection' | 'preparedProgram'>;
  }>;
}[ResourceDiscoveryOperation];
export type ResourceDiscoveryVisibility = (connection: string, resource: string) => boolean;
export type ResourceDiscoveryHandler = (request: ResourceDiscoveryRequest,
  visible?: ResourceDiscoveryVisibility) => unknown;
type ExplanationConsumer = (view: unknown) => unknown;
type ReplyConsumer = (view: unknown, assertCurrent: () => void) => unknown;
type HandlerPorts = Readonly<{
  submitIntent?: Handler<'submit-intent' | 'restart-intent'>;
  submitNamedIntent?: Handler<'submit-named-intent'>;
  lookupSubmission?: Handler<'lookup-submission'>;
  attach?: Handler<'attach'>;
  lookupRequest?: Handler<'lookup-request'>;
  observeRun?: Handler<'status', WireRunState>;
  observeOwners?: Handler<'owner-observations'>;
  wait?: Handler<'wait', WireRunState>;
  cancel?: Handler<'cancel'>;
  lookupCancellation?: Handler<'lookup-cancellation'>;
  cancelRequest?: Handler<'cancel-request'>;
  reconcile?: Handler<'reconcile', WireRunState>;
  deliveryAttempt?: Handler<'delivery-attempt'>;
  check?(request: Parameters<Handler<'check'>>[0], traceparent?: string): ReturnType<Handler<'check'>>;
  checkpoints?: Handler<'checkpoints'>;
  checkpointReview?: Handler<'checkpoint-review'>;
  resolve?: Handler<'resolve'>;
  discovery?: ResourceDiscoveryHandler;
  plan?: (request: HostBody<'plan'>, consume: ReplyConsumer) => unknown;
  inspectRun?: (request: HostBody<'inspect-run'>, consume: ExplanationConsumer) => unknown;
  runPlan?: Handler<'run-plan'>;
  runSample?: (request: HostBody<'run-sample'>, consume: ExplanationConsumer) => unknown;
  lookupControlOperation?: (request: HostBody<'lookup-control-operation'>, consume: ExplanationConsumer) => unknown;
  resumeRun?: (request: HostBody<'resume-run'>, consume: ExplanationConsumer) => unknown;
  runExplanation?: (request: HostBody<'run-explanation'>, consume: ExplanationConsumer) => unknown;
  runExplanationContext?: (request: HostBody<'run-explanation-context'>, consume: ExplanationConsumer) => unknown;
  staticEffectExplanation?: (request: HostBody<'static-explanation'>, consume: ExplanationConsumer) => unknown;
}>;
type DispatchedHandler = (request: Readonly<Record<string, unknown>>, consume?: ReplyConsumer) => unknown;

type Delivery = Parameters<typeof deliverAuthorizedResult>;
type DeliveryFormat = Delivery[1]['format'];
type Terminal = 'failed' | 'returned';
type RequestFields = Readonly<Record<string, unknown>>;
type RequestLifetime = Readonly<{
  body: object;
  beforeReply(): unknown;
  bindRequest(request: unknown): unknown;
  finish?(terminal: Terminal): unknown;
}>;
type BodyLifetime = Readonly<{
  beforeRead(bytes: number, chunks: number, quantum: number): unknown;
  beforeJson(wire: string): unknown;
  prepareRequest(request: RequestFields): RequestLifetime | PromiseLike<RequestLifetime>;
  finish(terminal: Terminal): unknown;
}>;
type AuthorizationReply = boolean | Readonly<{code: string}> | Readonly<{body: unknown}>;
type HttpInstallation = HandlerPorts & Readonly<{
  authenticate(authorization: string | undefined): unknown;
  authorizeConnection(input: Readonly<{principalId: string; connection: WireConnection;
    ref: WireRunRef | undefined; operation: ClientHostOperation}>): AuthorizationReply | PromiseLike<AuthorizationReply>;
  workspaceForPrincipal?: (principalId: string) => string | undefined | PromiseLike<string | undefined>;
  describeResult?: (request: Parameters<typeof describeAuthorizedResult>[1],
    signal?: AbortSignal) => ReturnType<typeof describeAuthorizedResult>;
  deliverResult?: NodeResultDelivery;
  observe?: unknown;
  captureResultObservation?: (ref: WireRunRef) => (() => unknown) | undefined;
  negotiate?: Handler<'connect'>;
  maxRequestBytes?: number;
  observeOperation?: InstalledOperationObservation;
  loopbackHttp?: boolean;
}> & (
  Readonly<{beforeBody(operation: ClientHostOperation, limit: number, signal: AbortSignal):
    BodyLifetime | PromiseLike<BodyLifetime>; prepareRequest?: never}> |
  Readonly<{beforeBody?: never; prepareRequest(operation: ClientHostOperation, request: RequestFields):
    RequestLifetime | PromiseLike<RequestLifetime>}>
);

const operations = new Set<ClientHostOperation>(clientHostOperations.filter(operation => operation !== 'submit'));

export type RemoteHostRequestRuntime = Readonly<{
  clientNodeOpenRemoteHostRequests(): object;
  clientNodeHandleRemoteHostRequest(owner: object, perform: () => Promise<void>, refuse: () => Promise<void>): Promise<void>;
  clientNodeCloseRemoteHostRequests<Result>(owner: object, closeHost: () => Promise<Result>): Promise<Result>;
}>;

export function bindRemoteHttpTransport<Result>(runtime: RemoteHostRequestRuntime,
  handle: (request: IncomingMessage, response: ServerResponse) => Promise<void>,
  closeHost: () => Promise<Result>) {
  const handling = runtime.clientNodeOpenRemoteHostRequests();
  return Object.freeze({
    handler(request: IncomingMessage, response: ServerResponse) {
      return runtime.clientNodeHandleRemoteHostRequest(handling, () => handle(request, response), () => {
        startResponse(response, 503, {'content-type': 'application/json'});
        finishResponse(response, JSON.stringify({code: 'ClientHostClosing'}));
        return Promise.resolve();
      });
    },
    close: () => runtime.clientNodeCloseRemoteHostRequests(handling, closeHost),
  });
}

function invalid(code: string): never {
  const error = new Error(code) as Error & {code: string};
  error.code = code;
  throw error;
}

async function boundedJson(request: IncomingMessage, maxBytes: number): Promise<unknown> {
  const bytes = await readBoundedRequest(request, maxBytes,
    () => invalid('ClientRequestTooLarge'), false);
  try {
    return JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(bytes));
  }
  catch { invalid('InvalidClientRequest'); }
}

// Own bounded copies only. IncomingMessage/socket producer allocations remain
// supplied by the transport owner, not by highWaterMark or this Request quote.
async function preparedJson(request: IncomingMessage, maxBytes: number, prepared: BodyLifetime): Promise<unknown> {
  if (typeof request.read !== 'function' || typeof request.once !== 'function' ||
      typeof request.off !== 'function' || request.readableObjectMode === true ||
      request.readableEncoding !== null && request.readableEncoding !== undefined) {
    invalid('InvalidClientRequest');
  }
  // Admit the empty copy/control inventory before constructing its chunk list.
  prepared.beforeRead(0, 1, 1);
  const chunks: Uint8Array[] = [];
  const budget = httpsRequestBodyBudget(maxBytes);
  let reservedBytes = 0, reservedChunks = 1, reservedQuantum = 1;
  const reserve = (bytes: number, count: number, read: number) => {
    reservedBytes = Math.max(reservedBytes, bytes);
    reservedChunks = Math.max(reservedChunks, count);
    reservedQuantum = Math.max(reservedQuantum, read);
    prepared.beforeRead(reservedBytes, reservedChunks, reservedQuantum);
  };
  const quantum = 65536;
  const disconnected = () => request.errored ?? new Error('ClientDisconnected');
  for (;;) {
    const available = request.readableLength;
    if (!Number.isSafeInteger(available) || available < 0) invalid('InvalidClientRequest');
    const size = budget.received();
    const count = budget.readCount(available, quantum);
    // The one-byte probe can detect a body beyond the installed attack limit
    // without retaining it. Fresh currentness precedes each read after a wait.
    reserve(size + count, chunks.length + 1, count);
    if (request.aborted || request.destroyed && !request.readableEnded) throw disconnected();
    const chunk = request.read(count);
    if (chunk === null) {
      if (request.readableEnded) break;
      await new Promise<void>((resolve, reject) => {
        let settled = false;
        const finish = (error?: unknown) => {
          if (settled) return;
          settled = true;
          request.off('readable', ready); request.off('end', ready);
          request.off('error', failed); request.off('aborted', closed);
          request.off('close', closed);
          error === undefined ? resolve() : reject(error);
        };
        const ready = () => finish();
        const failed = (error: unknown) => finish(error);
        const closed = () => request.readableEnded ? finish() : finish(disconnected());
        request.once('readable', ready); request.once('end', ready);
        request.once('error', failed); request.once('aborted', closed);
        request.once('close', closed);
        if (request.errored) failed(request.errored);
        else if (request.aborted || request.destroyed) closed();
        else if (request.readableEnded) ready();
      });
      continue;
    }
    if (!Buffer.isBuffer(chunk) || chunk.byteLength < 1 || chunk.byteLength > count) {
      invalid('InvalidClientRequest');
    }
    if (!budget.accept(chunk.byteLength)) invalid('ClientRequestTooLarge');
    // read(n) may execute the original stream's callbacks. Recheck before our
    // own retained copy; do not retain a borrowed transport chunk instead.
    reserve(size + count, chunks.length + 1, count);
    chunks.push(Buffer.from(chunk));
  }
  const size = budget.received();
  reserve(size + 1, chunks.length + 1, 1);
  let wire;
  try { wire = new TextDecoder('utf-8', {fatal: true}).decode(Buffer.concat(chunks, size)); }
  catch { invalid('InvalidClientRequest'); }
  // Resource/current/preflight failures keep their original primary. Only the
  // native decoder's own malformed JSON is an InvalidClientRequest here.
  prepared.beforeJson(wire);
  try { return JSON.parse(wire); }
  catch { invalid('InvalidClientRequest'); }
}

function sendError(response: ServerResponse, error: unknown) {
  if (!mayReply(response)) {
    response.destroy(error as Error);
    return;
  }
  const {status, code} = publicClientErrorReply(error);
  startResponse(response, status, {'content-type': 'application/json'});
  finishResponse(response, JSON.stringify({code}));
}

// Node can close a response without calling its pending write callback.
// Close and error retire the transport attempt without acknowledging bytes.
function acknowledgeResponse(response: ServerResponse, submit: (ack: (error?: Error | null) => void) => void) {
  return new Promise<void>((resolve, reject) => {
    let settled = false;
    const complete = (failed: boolean, error?: unknown) => {
      if (settled) return;
      settled = true;
      response.off('close', disconnected);
      response.off('error', failedWrite);
      if (failed) reject(error);
      else resolve();
    };
    const failedWrite = (error: unknown) => complete(true, error);
    const disconnected = () => failedWrite(new Error('ClientDisconnected'));
    response.once('close', disconnected);
    response.once('error', failedWrite);
    if (response.destroyed || response.closed) { disconnected(); return; }
    try { submit(error => complete(error != null, error)); }
    catch (error) { failedWrite(error); }
  });
}

async function write(response: ServerResponse, bytes: Uint8Array) {
  const confirmedBytes = bytes.byteLength;
  await acknowledgeResponse(response, ack => { writeResponse(response, bytes, ack); });
  return {confirmedBytes};
}

async function finish(response: ServerResponse, format: DeliveryFormat) {
  // Confirm the explicit payload end without closing HTTP. A raw record
  // separator cannot occur unescaped in JSON and is outside the payload
  // digest. EOF is withheld until the owner durably commits its receipt.
  await acknowledgeResponse(response, ack => {
    writeResponse(response, format === 'jsonl' ? Buffer.from([0x1e]) : Buffer.alloc(0), ack);
  });
  return {confirmed: true as const};
}

function observationAttempt(response: ServerResponse) {
  const controller = new AbortController();
  const disconnected = () => {
    if (!response.writableEnded) controller.abort();
  };
  response.on('close', disconnected);
  if (response.destroyed) disconnected();
  return Object.freeze({signal: controller.signal,
    release: () => response.off('close', disconnected)});
}

export function createClientHttpHandler({
  authenticate, authorizeConnection, workspaceForPrincipal, describeResult, deliverResult,
  captureResultObservation,
  negotiate, submitIntent, submitNamedIntent, lookupSubmission, attach, lookupRequest, observeRun, observeOwners, wait, cancel, lookupCancellation,
  reconcile, deliveryAttempt, checkpoints, checkpointReview,
  resolve, cancelRequest, discovery,
  check, plan, staticEffectExplanation, inspectRun, runPlan, runExplanation, runExplanationContext, runSample, lookupControlOperation, resumeRun,
  maxRequestBytes = 65536, observe, observeOperation, loopbackHttp = false,
  prepareRequest, beforeBody,
}: HttpInstallation) {
  if (typeof authenticate !== 'function' ||
      typeof authorizeConnection !== 'function' ||
      typeof loopbackHttp !== 'boolean' ||
      (prepareRequest === undefined && beforeBody === undefined) ||
      !Number.isSafeInteger(maxRequestBytes) || maxRequestBytes <= 0) {
    throw new TypeError('InvalidClientHostInstallation');
  }
  return async (request: IncomingMessage, response: ServerResponse) => {
    let requestLifetime: RequestLifetime | undefined, bodyLifetime: BodyLifetime | undefined, terminal: Terminal = 'failed';
    try {
      try {
      if (loopbackHttp && !isLoopbackHttpRequest(request)) {
        invalid('ClientConnectionDenied');
      }
      const path = request.url ?? '';
      const prefix = '/actql/client/0.1/';
      if (!httpsRoutePrefix(request.method ?? '', path, 'POST', prefix)) {
        invalid('UnknownClientOperation');
      }
      const operation = path.slice(prefix.length) as ClientHostOperation;
      if (!operations.has(operation)) invalid('UnknownClientOperation');
      if (request.headers['content-type'] !== 'application/json') {
        invalid('InvalidClientRequest');
      }
      let principal;
      try { principal = await authenticate(request.headers.authorization); }
      catch (cause) {
        await observeClientAuthorizationFailure(observe, operation,
          'authenticate', cause);
        invalid('ClientAuthenticationDenied');
      }
      if (typeof principal !== 'string' || principal.length === 0) {
        invalid('ClientAuthenticationDenied');
      }
      if (beforeBody !== undefined) {
        const bodyAttempt = observationAttempt(response);
        try {
          const original = await beforeBody(operation, maxRequestBytes, bodyAttempt.signal);
          bodyLifetime = {
            beforeRead: original.beforeRead.bind(original),
            beforeJson: original.beforeJson.bind(original),
            prepareRequest: original.prepareRequest.bind(original),
            finish: original.finish.bind(original),
          };
        } finally {
          bodyAttempt.release();
        }
      }
      const decoded = bodyLifetime === undefined ? await boundedJson(request, maxRequestBytes)
        : await preparedJson(request, maxRequestBytes, bodyLifetime);
      const prepared = prepareClientHostRequest(operation, decoded);
      if (prepared === undefined) invalid('InvalidClientRequest');
      const {body, connection} = prepared as Readonly<{body: RoutedBody; connection: WireConnection}>;
      const ref = body.ref === undefined ? undefined :
        Object.freeze({...body.ref});
      // Widening the structural wire schema must not let an old boolean
      // authorizer silently ignore a new Workspace assertion. Resolve only
      // from the authenticated principal and trusted installation context.
      if (connection.workspaceId !== undefined) {
        let workspaceId;
        try {
          workspaceId = typeof workspaceForPrincipal === 'function'
            ? await workspaceForPrincipal(principal) : undefined;
        } catch { invalid('ClientConnectionDenied'); }
        if (!clientWorkspaceMatches(connection, workspaceId)) {
          invalid('ClientConnectionDenied');
        }
      }
      let authorized;
      try {
        authorized = await authorizeConnection(Object.freeze({
          principalId: principal,
          connection, ref,
          operation,
        }));
      } catch (cause) {
        await observeClientAuthorizationFailure(observe, operation,
          'authorize_connection', cause);
        authorized = false;
      }
      const sendJson = (value: unknown) => {
        requestLifetime?.beforeReply();
        startResponse(response, 200, {'content-type': 'application/json'});
        finishResponse(response, JSON.stringify(value));
      };
      if (authorized !== true) {
        if (authorized === false) invalid('ClientConnectionDenied');
        if ('code' in authorized) invalid(authorized.code);
        sendJson(await authorized.body);
        return;
      }
      const originalRequest = Object.freeze({principalId: principal, connection,
        ...Object.fromEntries(Object.entries(body)
          .filter(([key]) => key !== 'connection' && key !== 'ref')),
        ...(ref === undefined ? {} : {ref})});
      requestLifetime = bodyLifetime === undefined ? await prepareRequest!(operation, originalRequest)
        : await bodyLifetime.prepareRequest(originalRequest);
      const admittedRequest = requestLifetime.body;
      const invoke = async (handler: HandlerPorts[keyof HandlerPorts] | DispatchedHandler,
        signal?: AbortSignal, preparedProgram?: unknown, consume?: ReplyConsumer) => {
        if (typeof handler !== 'function') invalid('ClientOperationUnavailable');
        const original = Object.freeze({...admittedRequest,
          ...(signal === undefined ? {} : {signal}),
          ...(preparedProgram === undefined ? {} : {preparedProgram}),
        });
        requestLifetime!.bindRequest(original);
        return consume === undefined ? (handler as DispatchedHandler)(original)
          : (handler as DispatchedHandler)(original, consume);
      };
      if (operation === 'connect') {
        sendJson(await invoke(negotiate));
      } else if (operation === 'submit-named-intent') {
        const submit = () => invoke(submitNamedIntent);
        sendJson(await (observeOperation?.('submit', {traceparent: request.headers.traceparent}, submit) ?? submit()));
      } else if (operation === 'lookup-submission') {
        sendJson(await invoke(lookupSubmission));
      } else if (operation === 'submit-intent' || operation === 'restart-intent') {
        const submit = () => invoke(submitIntent);
        const answer = await (observeOperation?.('submit', {traceparent: request.headers.traceparent}, submit) ?? submit());
        if (!validSubmissionAttempt(answer, connection, body.submissionRef,
          body.intentCid, body.attemptRef, body.unresolvedHistory)) invalid('InvalidClientHostSubmissionOutcome');
        sendJson(answer);
      } else if (operation === 'result-describe') {
        const observation = observationAttempt(response);
        try {
          const resultRequest: Parameters<typeof describeAuthorizedResult>[1] = {
            indexKey: ref!, principalId: principal, purpose: 'inspect',
            resultName: body.resultName, format: body.format as DeliveryFormat,
            attemptId: body.attemptId, maxWireBytes: body.maxWireBytes,
            maxNodes: body.maxNodes, maxDepth: body.maxDepth,
          };
          requestLifetime.bindRequest(resultRequest);
          if (describeResult === undefined) invalid('ClientOperationUnavailable');
          sendJson(await describeResult(resultRequest, observation.signal));
        } finally { observation.release(); }
      } else if (operation === 'attach') {
        const attached = admitAttachedRun(await invoke(attach), connection, ref!);
        if (attached.kind !== 'admitted') invalid('InvalidClientHostAdmission');
        sendJson(attached.admission);
      } else if (operation === 'lookup-request') {
        sendJson(await invoke(lookupRequest));
      } else if (operation === 'status') {
        const read = () => invoke(observeRun);
        sendJson(await (observeOperation?.('read', {traceparent: request.headers.traceparent}, read) ?? read()));
      } else if (operation === 'plan') {
        const observer = observationAttempt(response);
        try {
          await invoke(plan, observer.signal, undefined, function deliverStaticPlan(view, assertCurrent) {
            if (!validWirePlanViewShape(view) && !validWireEffectfulStaticPlanViewShape(view)) invalid('InvalidClientHostPlanView');
            const wire = JSON.stringify(view);
            requestLifetime!.beforeReply();
            assertCurrent();
            startResponse(response, 200, {'content-type': 'application/json'});
            finishResponse(response, wire);
          });
        } finally { observer.release(); }
      } else if (operation === 'run-plan') {
        const observer = observationAttempt(response);
        try {
          const view = await invoke(runPlan, observer.signal);
          if (!validWireRunPlanViewShape(view) ||
              (Object.keys(ref!) as (keyof WireRunRef)[]).some(key => view.run_ref[key] !== ref![key])) invalid('InvalidClientHostRunPlanView');
          sendJson(view);
        } finally { observer.release(); }
      } else if (operation === 'run-explanation' || operation === 'run-explanation-context' ||
            operation === 'static-explanation' || operation === 'run-sample' ||
            operation === 'lookup-control-operation' || operation === 'resume-run' || operation === 'inspect-run') {
        const staticRead = operation === 'static-explanation';
        const contextRead = operation === 'run-explanation-context';
        const sampleRead = operation === 'run-sample';
        const resuming = operation === 'resume-run';
        const controlLookup = resuming || operation === 'lookup-control-operation';
        const inspectRead = operation === 'inspect-run';
        const reader = resuming ? resumeRun : controlLookup ? lookupControlOperation : sampleRead ? runSample
          : inspectRead ? inspectRun : staticRead ? staticEffectExplanation : contextRead ? runExplanationContext : runExplanation;
        const validateRun = contextRead ? validWireRunExplanationContextViewShape : validWireRunExplanationViewShape;
        const observer = observationAttempt(response);
        try {
          await invoke(reader, observer.signal, undefined, async view => {
            if (controlLookup) {
              if (!withinResultDescriptionLimits(view, body) || !validControlOperationLookup(view, resuming ? resumeControlOperationRef(body.command) : body.operationRef)) {
                invalid('InvalidClientHostControlOperationLookup');
              }
            } else if (sampleRead) {
              if (!validWireRunSampleShape(view) || view.state === 'available' &&
                  (ref === undefined || (Object.keys(ref) as (keyof WireRunRef)[])
                    .some(key => view.source.run_ref[key] !== ref[key]))) invalid('InvalidClientHostRunSample');
            } else if (inspectRead) {
              if (!validRunInspectView(view, ref)) invalid('InvalidClientHostRunView');
            } else if (staticRead) {
              if (!validWireStaticExplanationViewShape(view)) invalid('InvalidClientHostStaticExplanationView');
            } else if (!validateRun(view) ||
                (Object.keys(ref!) as (keyof WireRunRef)[]).some(key => view.run_ref[key] !== ref![key])) invalid('InvalidClientHostRunExplanationView');
            const wire = JSON.stringify(view);
            if (wire.length > body.maxWireBytes || Buffer.byteLength(wire) > body.maxWireBytes) {
              invalid(controlLookup ? 'RunControlReadLimit' : sampleRead ? 'RunSampleReadLimit'
                : inspectRead ? 'InvalidClientHostRunView' : staticRead ? 'StaticExplanationReadLimit' : 'RunExplanationReadLimit');
            }
            const bytes = Buffer.from(wire);
            requestLifetime!.beforeReply();
            // The SAME read owns wire/buffer/view until the native end callback
            // confirms consumption. On error, retain it through actual close;
            // neither starting end nor a failed callback is a physical ACK.
            await new Promise<void>((resolve, reject) => {
              let settled = false, primary: unknown;
              const complete = () => {
                if (settled) return;
                settled = true;
                response.off('close', closed);
                response.off('error', failed);
                if (primary !== undefined) reject(primary);
                else resolve();
              };
              const closed = () => {
                primary ??= new Error('ClientDisconnected');
                complete();
              };
              const failed = (error: unknown) => {
                primary ??= error;
                if (response.closed) complete();
                else response.destroy();
              };
              response.once('close', closed);
              response.once('error', failed);
              if (response.closed) {closed(); return;}
              if (response.destroyed) return;
              try {
                startResponse(response, 200, {'content-type': 'application/json'});
                finishResponse(response, bytes, error => {
                  if (error) failed(error);
                  else if (primary === undefined) complete();
                });
              } catch (error) {failed(error);}
            });
          });
        } finally { observer.release(); }
      } else if (operation === 'owner-observations') {
        sendJson(await invoke(observeOwners));
      } else if (operation === 'wait') {
        const observer = observationAttempt(response);
        try {
          const read = () => invoke(wait, observer.signal);
          const state = await (observeOperation?.('read', {traceparent: request.headers.traceparent}, read) ?? read());
          sendJson(state);
        }
        finally { observer.release(); }
      } else if (operation === 'checkpoints') {
        sendJson(await invoke(checkpoints));
      } else if (operation === 'checkpoint-review') {
        // Aborting this read ends only the read attempt.
        const observer = observationAttempt(response);
        try {
          sendJson(await invoke(checkpointReview, observer.signal));
        } finally { observer.release(); }
      } else if (operation === 'resolve') {
        sendJson(await invoke(resolve));
      } else if (operation === 'cancel-request') {
        sendJson(await invoke(cancelRequest));
      } else if (operation === 'check') {
        const observer = observationAttempt(response);
        try {
          const header = request.headers.traceparent;
          const traceparent = typeof header === 'string' && header.length === 55 ? header : undefined;
          sendJson(await invoke(check === undefined ? undefined :
            (original: Parameters<Handler<'check'>>[0]) => check(original, traceparent), observer.signal));
        } finally { observer.release(); }
      } else if (operation === 'resources' ||
          operation === 'resource-inspect' || operation === 'resource-peek') {
        // Aborting a discovery read ends only that read.
        const observer = observationAttempt(response);
        try {
          const answer = await invoke(discovery === undefined ? undefined
            : (request: Readonly<Record<string, unknown>>) =>
              discovery({operation, request} as ResourceDiscoveryRequest), observer.signal);
          const {connection: _connection, ...expected} = body;
          if (!(operation === 'resources'
            ? validResourceListing(answer, {
              resourceConnection: body.resourceConnection, limit: body.limit})
            : operation === 'resource-inspect'
              ? validResourceInspection(answer, expected)
              : validResourcePeek(answer, expected))) {
            invalid('InvalidClientHostResourceReply');
          }
          sendJson(answer);
        } finally { observer.release(); }
      } else if (operation === 'cancel') {
        sendJson(await invoke(cancel));
      } else if (operation === 'lookup-cancellation') {
        sendJson(await invoke(lookupCancellation));
      } else if (operation === 'reconcile') {
        // The reply is the Run's current state after the Host's
        // reconciliation attempt; an unknown outcome stays unknown.
        const state = await invoke(reconcile);
        sendJson(state);
      } else if (operation === 'delivery-attempt') {
        sendJson(await invoke(deliveryAttempt));
      } else {
        if (!['json', 'jsonl', 'csv'].includes(body.format)) {
          invalid('InvalidClientRequest');
        }
        const contentType = {
          json: 'application/json',
          jsonl: 'application/x-ndjson',
          csv: 'text/csv',
        }[body.format as DeliveryFormat];
        const begin = () => {
          requestLifetime?.beforeReply();
          if (mayReply(response)) {
            startResponse(response, 200, {'content-type': contentType});
          }
        };
        const observer = observationAttempt(response);
        try {
          const resultRequest: Delivery[1] = {
            indexKey: body.ref!,
            principalId: principal,
            purpose: 'download',
            resultName: body.resultName,
            format: body.format as DeliveryFormat,
            attemptId: body.attemptId,
          };
          requestLifetime.bindRequest(resultRequest);
          const sink: Delivery[2] = {
            write: bytes => { begin(); return write(response, bytes); },
            finish: () => { begin(); return finish(response, body.format as DeliveryFormat); },
          };
          if (deliverResult === undefined) invalid('ClientOperationUnavailable');
          let observeConsumed;
          try {observeConsumed = captureResultObservation?.(resultRequest.indexKey);}
          catch { /* An unavailable observation is not a Result permission or failure. */ }
          await deliverResult(resultRequest, sink, observer.signal);
          // The shared owner confirms sink completion before issuing and
          // persisting its receipt and succeeded record. Only their successful
          // return authorizes HTTP EOF; failure destroys the partial response.
          // A saved receipt can return without invoking the sink at all.
          await acknowledgeResponse(response, ack => {
            begin();
            finishResponse(response, undefined, ack);
          });
          try {observeConsumed?.();}
          catch { /* Observation cannot change an acknowledged delivery. */ }
        } finally { observer.release(); }
      }
      terminal = 'returned';
      } finally {
        if (requestLifetime !== undefined) await requestLifetime.finish?.(terminal);
        else if (bodyLifetime !== undefined) {
          try { await bodyLifetime.finish(terminal); }
          catch (cause) { if (terminal !== 'failed') throw cause; }
        }
      }
    } catch (error) {
      sendError(response, error);
    }
  };
}
