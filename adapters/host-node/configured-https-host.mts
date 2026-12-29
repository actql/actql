import {channel} from 'node:diagnostics_channel';
import {runtimeField, runtimeTag} from '../host-common/compiler-binding.generated.mjs';
import {setImmediate as nextCheck, setTimeout as sleep} from 'node:timers/promises';
import {bindRemoteHttpTransport, createClientHttpHandler} from './client-http.mjs';
import {bindHostDecision, initializeInstalledSite,
  type InstalledSiteAbi, type InstalledSiteCredentials, type ResourceDiscoveryAdmission} from './installed-site-initialization.mjs';
import {retainInstalledHostInitializationFailure, retainInstalledRuntimeOpening,
  type InstalledRuntimeOpening} from './installed-host-cleanup.mjs';
import {finishResultDeliverySink, writeResultDeliverySink} from '../host-common/result-delivery.mjs';
import {requireInstalledHostOperation} from '../host-common/runtime-result.mjs';
import {installProjectDirectory, type InstalledProjectDirectoryAbi} from './installed-project-directory.mjs';

import type {RemoteHostRequestRuntime} from './client-http.mjs';

// A due timer can resume a checkpoint before the next socket poll. Cross
// two check phases so the original Model transport gets a poll between them.
async function yieldCheckpointTurn(): Promise<boolean> {
  await nextCheck();
  return nextCheck(true);
}

type Reply<T, Issue = unknown> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: Issue}>;
type CurrentAccount = () => Uint8Array | undefined;
const checkpointAnswerTiming = channel('actql:test:checkpoint-answer-timing');
type CheckpointAnswerSpan = Readonly<{stage: string; began: number; ended: number}>;
type BeginCheckpointAnswerSpan = (stage: string) => () => void;
type SiteRequest = ReturnType<Awaited<ReturnType<typeof initializeInstalledSite>>['request']>;
type CheckpointPorts = {
  site: SiteRequest;
  engine: InstalledEngineLoader;
  decide: ReturnType<typeof bindHostDecision> | undefined;
};
type ModelHttp = typeof import('./original-model-http-transport.mjs').prepareInstalledModelHttp;
type AccountRead = (original: unknown, principal: string, account: CurrentAccount, wire: string,
  decide: CheckpointPorts['decide']) => Promise<Reply<string, string>>;
export type InstalledEngineLoader = (registration: string) => Promise<unknown>;
type ConsumeBytes = (bytes: Uint8Array) => Promise<boolean>;
type FinishBytes = () => Promise<boolean>;
type OperationIssue = Readonly<{_0: string; _1: unknown}>;

export type ConfiguredHttpsAbi = InstalledSiteAbi & InstalledProjectDirectoryAbi & Readonly<{
  clientOpenInstalledConfiguredHttps(root: string, artifact: string, state: string,
    configured: unknown, options: unknown, filesystem: unknown, crypto: unknown, journalOpen: unknown,
    operatorHome: string): InstalledRuntimeOpening<unknown>;
  clientOpenAdoptedConfiguredHttps(root: string, artifact: string, state: string,
    principal: string, connection: string, account: Uint8Array, options: unknown,
    filesystem: unknown, crypto: unknown, journalOpen: unknown, operatorHome: string): InstalledRuntimeOpening<unknown>;
  clientInitializeInstalledConfiguredHttps(root: string, artifact: string, parent: string, name: string,
    configured: unknown, options: unknown, filesystem: unknown, crypto: unknown, journalOpen: unknown,
    now: number): InstalledRuntimeOpening<unknown>;
  clientInstalledConfiguredHttpsScope(original: unknown): Reply<string>;
  clientBeginConfiguredHttpsRequestBody(original: unknown, signal: AbortSignal, operation: string):
    Promise<Reply<Readonly<{_0: unknown; _1: boolean}>>>;
  clientReserveConfiguredHttpsRequestBody(body: unknown, bytes: number, chunks: number,
    quantum: number, limit: number): Reply<void>;
  clientPrepareConfiguredHttpsRequestBody(body: unknown, wire: string): Reply<void>;
  clientCloseConfiguredHttpsRequestBody(body: unknown): Reply<void>;
  clientAdmitInstalledConfiguredHttpsPeer(original: unknown, mode: string, principal: string,
    operation: string): Reply<string | undefined, string>;
  clientInstalledConfiguredHttpsConnect(original: unknown, principal: string, account: CurrentAccount,
    workspace: string, now: number): Reply<string>;
  clientInstalledConfiguredHttpsCheck(original: unknown, principal: string, account: CurrentAccount,
    request: unknown, traceparent: string): Reply<unknown, string>;
  clientInstalledConfiguredHttpsResourceDiscovery(original: unknown, principal: string,
    account: CurrentAccount): ResourceDiscoveryAdmission;
  clientInstalledConfiguredHttpsStaticPlan(original: unknown, principal: string, account: CurrentAccount,
    request: unknown, explanation: boolean): Reply<string, string>;
  clientInstalledConfiguredHttpsSubmit(original: unknown, principal: string, realization: string,
    account: CurrentAccount, wire: string, now: () => number, signal: AbortSignal, loadEngine: InstalledEngineLoader,
    yieldTurn: () => Promise<boolean>,
    site: SiteRequest,
    body: unknown, decide?: ReturnType<typeof bindHostDecision>): Promise<Reply<string, OperationIssue>>;
  clientInstalledConfiguredHttpsCheckpoints(original: unknown, principal: string, account: Uint8Array,
    after: string, limit: number, checkpointId: string, now: number): Reply<string, OperationIssue>;
  clientInstalledConfiguredHttpsResolve(original: unknown, principal: string, account: (principal: string) => Uint8Array | undefined,
    items: Parameters<NonNullable<HttpInputs['resolve']>>[0]['items'], now: () => number,
    yieldTurn: () => Promise<boolean>,
    ports: CheckpointPorts, realization: string, beginTiming: BeginCheckpointAnswerSpan): Promise<Reply<string, string>>;
  clientInstalledConfiguredHttpsCheckpointReview(original: unknown, principal: string, account: Uint8Array,
    checkpointCid: string, maxBytes: number, now: number): Reply<string, string>;
  clientInstalledConfiguredHttpsLookupRequest(original: unknown, principal: string, account: CurrentAccount,
    requestId: string, decide: CheckpointPorts['decide']):
    Promise<Reply<string, string>>;
  clientInstalledConfiguredHttpsLookupSubmission(original: unknown, principal: string, realization: string,
    account: CurrentAccount, wire: string, now: () => number,
    decide: CheckpointPorts['decide']):
    Promise<Reply<string, string>>;
  clientInstalledConfiguredHttpsCancelRequest(original: unknown, principal: string, account: CurrentAccount,
    requestId: string): Reply<string, string>;
  clientInstalledConfiguredHttpsCancellation(original: unknown, principal: string, account: CurrentAccount,
    wire: string, record: boolean): Reply<string, string>;
  clientInstalledConfiguredHttpsAttach(original: unknown, principal: string, realization: string,
    account: CurrentAccount, wire: string, decide: CheckpointPorts['decide']):
    Promise<Reply<string, OperationIssue>>;
  clientInstalledConfiguredHttpsStatus(original: unknown, principal: string, realization: string, account: CurrentAccount,
    wire: string, now: () => number, decide: CheckpointPorts['decide']):
    Promise<Reply<string, OperationIssue>>;
  clientInstalledConfiguredHttpsReconcile(original: unknown, principal: string, account: (principal: string) => Uint8Array | undefined,
    wire: string, now: () => number, yieldTurn: () => Promise<boolean>,
    ports: CheckpointPorts, realization: string): Promise<Reply<string, OperationIssue>>;
  clientInstalledConfiguredHttpsWait(original: unknown, principal: string, realization: string, account: CurrentAccount,
    wire: string, now: () => number, stopped: () => string,
    delay: (milliseconds: number) => Promise<boolean>,
    decide: CheckpointPorts['decide']):
    Promise<Reply<string, string>>;
  clientInstalledConfiguredHttpsObserveOwners(original: unknown, principal: string, account: CurrentAccount,
    wire: string, now: () => number, decide: CheckpointPorts['decide']):
    Promise<Reply<string, string>>;
  clientInstalledConfiguredHttpsInspect: AccountRead;
  clientInstalledConfiguredHttpsRunPlan: AccountRead;
  clientInstalledConfiguredHttpsRunSample: AccountRead;
  clientInstalledConfiguredHttpsRunExplanation(original: unknown, principal: string, account: CurrentAccount,
    wire: string, context: boolean, decide: CheckpointPorts['decide']):
    Promise<Reply<string, string>>;
  clientInstalledConfiguredHttpsResume(original: unknown, principal: string, account: CurrentAccount,
    wire: string, now: () => number, yieldTurn: () => Promise<boolean>, ports: CheckpointPorts,
    realization: string): Promise<Reply<string, string>>;
  clientInstalledConfiguredHttpsLookupControlOperation: AccountRead;
  clientInstalledConfiguredHttpsDescribeResult(original: unknown, principal: string, account: CurrentAccount,
    wire: string, now: () => number, decide: CheckpointPorts['decide']):
    Promise<Reply<string, string>>;
  clientInstalledConfiguredHttpsDeliveryAttempt(original: unknown, principal: string, account: CurrentAccount,
    wire: string, now: () => number, decide: CheckpointPorts['decide']):
    Promise<Reply<string, OperationIssue>>;
  clientInstalledConfiguredHttpsRead(original: unknown, principal: string, account: CurrentAccount,
    wire: string, write: ConsumeBytes, finish: FinishBytes, now: () => number,
    signal: AbortSignal, decide: CheckpointPorts['decide']):
    Promise<Reply<void, OperationIssue>>;
  clientCloseInstalledLocalRuntime(original: unknown): Promise<Reply<void>>;
}>;
type HttpInputs = Parameters<typeof createClientHttpHandler>[0];
type Startup = Readonly<{
  root: string;
  artifact: string;
  options: unknown;
  filesystem: unknown;
  crypto: unknown;
  openConfiguredHttpsJournal: unknown;
  installRegisteredSdk?: (original: unknown) => Promise<void>;
  fileSite?: Parameters<typeof initializeInstalledSite>[6];
}> & (Readonly<{state: string; operatorHome: string; adopted: Readonly<{
  principal: string; connection: string; account: Uint8Array;
}>; initialize?: undefined; configured?: undefined}> |
  Readonly<{state: string; operatorHome: string; configured: unknown; initialize?: undefined; adopted?: undefined}> |
  Readonly<{configured: unknown; initialize: Readonly<{parent: string; name: string}>; adopted?: undefined}>);
const configuredRequestBody = Symbol('configuredRequestBody');
type Request = Readonly<{principalId: string; connection: unknown; signal?: AbortSignal; preparedProgram?: unknown;
  [configuredRequestBody]?: unknown}>;
type HttpObservation = Pick<HttpInputs, 'observe' | 'captureResultObservation'>;
type Ingress = Pick<HttpInputs, 'authenticate' | 'workspaceForPrincipal' |
  'maxRequestBytes' | 'loopbackHttp'> & HttpObservation;

const uncancelledRequest = new AbortController().signal;

function failure(code: string, cause?: unknown) {
  return Object.assign(new Error(code, {cause}), {code});
}

function reply<T>(result: Reply<T>, fallback: string): T {
  if (result.$tag === 1) return result._0;
  throw failure(typeof result._0 === 'string' ? result._0 : fallback, result._0);
}

function operationReply<T>(result: Reply<T, string | OperationIssue>): T {
  return requireInstalledHostOperation(result, failure);
}

function requestWire({principalId: _principal, connection, signal: _signal, preparedProgram: _prepared, ...body}: Request) {
  return JSON.stringify({...body, connection});
}

function configuredRequestPreparation(abi: ConfiguredHttpsAbi, host: unknown) {
  return async (operation: string, wireLimit: number, signal: AbortSignal) => {
    const {_0: body, _1: submitting} = reply(
      await abi.clientBeginConfiguredHttpsRequestBody(host, signal, operation), 'ClientHostFailure');
    function finish(terminal: 'returned' | 'failed') {
      const closed = abi.clientCloseConfiguredHttpsRequestBody(body);
      if (terminal === 'returned') reply(closed, 'ClientCleanupPending');
    }
    return {
      beforeRead(bytes: number, chunks: number, quantum: number) {
        reply(abi.clientReserveConfiguredHttpsRequestBody(body, bytes, chunks, quantum, wireLimit),
          'InvalidClientRequest');
      },
      beforeJson(wire: string) {
        reply(abi.clientPrepareConfiguredHttpsRequestBody(body, wire), 'InvalidClientRequest');
      },
      prepareRequest(request: Request) {
        if (submitting) {
          let submitted: Request | undefined = Object.freeze({...request, [configuredRequestBody]: body});
          return {
            get body() {
              if (submitted === undefined) throw failure('ClientOperationUnavailable');
              return submitted;
            },
            takeSubmissionBody() {
              const request = this.body;
              submitted = undefined;
              return request;
            },
            beforeReply() {}, bindRequest() {}, finish,
          };
        }
        finish('returned');
        return {body: request, beforeReply() {}, bindRequest() {}};
      },
      finish,
    };
  };
}

// Installation, Account and Request admission remain with their existing owners.
// This binder lends them to the fixed Host and adapts the Node wire/sink.
export async function bindConfiguredHttpsHost({abi, runtime, startup, ingress, currentAccount,
  realization, loadEngine, prepareModelHttp, sitePorts, observeAuthorization, observation, decide, now = Date.now}: Readonly<{
  abi: ConfiguredHttpsAbi;
  runtime: RemoteHostRequestRuntime;
  startup: Startup;
  ingress: Ingress;
  currentAccount(principal: string): Uint8Array | undefined;
  realization: string;
  sitePorts?: InstalledSiteCredentials;
  observeAuthorization?: unknown;
  observation?: Parameters<typeof initializeInstalledSite>[5];
  decide?: Parameters<typeof bindHostDecision>[0];
  loadEngine(signal: AbortSignal | undefined): InstalledEngineLoader;
  prepareModelHttp: ModelHttp;
  now?: () => number;
}>) {
  const {root, artifact, configured, options, filesystem, crypto, openConfiguredHttpsJournal, initialize} = startup;
  const opened = startup.adopted !== undefined
    ? abi.clientOpenAdoptedConfiguredHttps(root, artifact, startup.state, startup.adopted.principal,
      startup.adopted.connection, startup.adopted.account, options, filesystem, crypto,
      openConfiguredHttpsJournal, startup.operatorHome)
    : initialize === undefined
      ? abi.clientOpenInstalledConfiguredHttps(root, artifact, startup.state, configured, options,
        filesystem, crypto, openConfiguredHttpsJournal, startup.operatorHome)
      : abi.clientInitializeInstalledConfiguredHttps(root, artifact, initialize.parent, initialize.name,
        configured, options, filesystem, crypto, openConfiguredHttpsJournal, now());
  const {original, close} = await retainInstalledRuntimeOpening(opened,
    owner => abi.clientCloseInstalledLocalRuntime(owner), failure);
  const observedAccount = (principal: string) => () => currentAccount(principal);
  const accountBytes = (principal: string, code: string) => {
    const bytes = currentAccount(principal);
    if (bytes === undefined) throw failure(code);
    return bytes;
  };
  const decisionPort = (signal?: AbortSignal) => decide === undefined ? undefined :
    bindHostDecision(decide, signal ?? uncancelledRequest);
  const readRun = async (operation: AccountRead, request: Request) => JSON.parse(operationReply(
    await operation(original, request.principalId, observedAccount(request.principalId), requestWire(request),
      decisionPort(request.signal))));
  const cancellation = (request: Request, record: boolean) => JSON.parse(operationReply(
    abi.clientInstalledConfiguredHttpsCancellation(original, request.principalId,
      observedAccount(request.principalId), requestWire(request), record)));
  try {
    installProjectDirectory(abi, original);
    const scope = reply(abi.clientInstalledConfiguredHttpsScope(original), 'LocalHostOpeningUnavailable');
    const {request: requestSite, discover: discoverSite, observeOperation} = await initializeInstalledSite(abi, original,
      observeAuthorization, prepareModelHttp, sitePorts, observation, startup.fileSite);
    await startup.installRegisteredSdk?.(original);
    const staticRead = ({principalId, signal, ...request}: Request, explanation: boolean) => {
      signal?.throwIfAborted();
      const view = operationReply(abi.clientInstalledConfiguredHttpsStaticPlan(original, principalId,
        observedAccount(principalId), request, explanation));
      signal?.throwIfAborted();
      return JSON.parse(view);
    };
    const requestPorts = (signal?: AbortSignal): CheckpointPorts => ({
      site: requestSite(signal),
      engine: loadEngine(signal),
      decide: decisionPort(signal),
    });
    function submitIntent(request: Request) {
      const {principalId, signal} = request;
      const ports = requestPorts(signal);
      return abi.clientInstalledConfiguredHttpsSubmit(original, principalId, realization,
        observedAccount(principalId), requestWire(request), now, signal ?? uncancelledRequest, ports.engine,
        () => sleep(0, true, {signal}).catch(() => false), ports.site, request[configuredRequestBody], ports.decide)
        .then(result => JSON.parse(operationReply(result)));
    }
    const handler = createClientHttpHandler({...ingress, observeOperation,
      authorizeConnection: ({principalId, connection, operation}) => {
        const admitted = abi.clientAdmitInstalledConfiguredHttpsPeer(original, connection.mode, principalId, operation);
        if (admitted.$tag === 0) return {code: admitted._0};
        return admitted._0 === undefined ? true : {body: JSON.parse(admitted._0)};
      },
      check({principalId, signal, ...request}: Request, traceparent?: string) {
        signal?.throwIfAborted();
        const reply = operationReply(abi.clientInstalledConfiguredHttpsCheck(original, principalId,
          observedAccount(principalId), request, traceparent ?? ''));
        signal?.throwIfAborted();
        return reply;
      },
      discovery({operation, request}) {
        const principal = request.principalId;
        return discoverSite(operation, request,
          abi.clientInstalledConfiguredHttpsResourceDiscovery(original, principal, observedAccount(principal)));
      },
      beforeBody: configuredRequestPreparation(abi, original),
      negotiate({principalId, connection}) {
        return JSON.parse(reply(abi.clientInstalledConfiguredHttpsConnect(original, principalId,
          observedAccount(principalId), connection.workspaceId ?? '', now()),
        'ClientConnectionDenied'));
      },
      plan(request, consume) {
        return consume(staticRead(request, false), () => request.signal?.throwIfAborted());
      },
      staticEffectExplanation(request, consume) {
        return consume(staticRead(request, true));
      },
      submitIntent,
      submitNamedIntent: submitIntent,
      checkpoints({principalId, after, limit, checkpointId}) {
        return JSON.parse(operationReply(abi.clientInstalledConfiguredHttpsCheckpoints(
          original, principalId, accountBytes(principalId, 'RunStateAccessDenied'),
          after, limit, checkpointId ?? '', now())));
      },
      async resolve({principalId, items, signal}) {
        signal?.throwIfAborted();
        const spans: CheckpointAnswerSpan[] = [];
        const beginTiming: BeginCheckpointAnswerSpan = checkpointAnswerTiming.hasSubscribers ? stage => {
          const began = performance.now();
          return () => { spans.push({stage, began, ended: performance.now()}); };
        } : () => () => {};
        // The explicit clock callback only queues clock readings. Publish at
        // the ABI's existing free turns or after the answer Read returns.
        const flushTiming = () => {
          for (const span of spans) checkpointAnswerTiming.publish(span);
          spans.length = 0;
        };
        try {
          const result = await abi.clientInstalledConfiguredHttpsResolve(
            original, principalId, currentAccount, items, now, () => {
              flushTiming();
              return yieldCheckpointTurn();
            }, requestPorts(), realization, beginTiming);
          return JSON.parse(operationReply(result));
        } finally {
          flushTiming();
        }
      },
      async lookupRequest({principalId, requestId, signal}) {
        return JSON.parse(operationReply(await abi.clientInstalledConfiguredHttpsLookupRequest(original, principalId,
          observedAccount(principalId), requestId, decisionPort(signal))));
      },
      async lookupSubmission(request) {
        const {principalId} = request;
        return JSON.parse(operationReply(await abi.clientInstalledConfiguredHttpsLookupSubmission(original, principalId,
          realization, observedAccount(principalId), requestWire(request), now, decisionPort(request.signal))));
      },
      async attach(request) {
        const {principalId, signal} = request;
        signal?.throwIfAborted();
        return JSON.parse(operationReply(await abi.clientInstalledConfiguredHttpsAttach(original, principalId,
          realization, observedAccount(principalId), requestWire(request), decisionPort(signal))));
      },
      checkpointReview({principalId, signal, checkpointCid, maxBytes}) {
        signal?.throwIfAborted();
        const result = abi.clientInstalledConfiguredHttpsCheckpointReview(original, principalId,
          accountBytes(principalId, 'CheckpointReviewDenied'), checkpointCid, maxBytes, now());
        return JSON.parse(operationReply(result));
      },
      cancel: request => cancellation(request, true),
      cancelRequest({principalId, requestId, signal}) {
        signal?.throwIfAborted();
        const result = abi.clientInstalledConfiguredHttpsCancelRequest(original, principalId,
          observedAccount(principalId), requestId);
        return JSON.parse(operationReply(result));
      },
      lookupCancellation: request => cancellation(request, false),
      async observeRun(request) {
        const {principalId} = request;
        const result = await abi.clientInstalledConfiguredHttpsStatus(original, principalId,
          realization, observedAccount(principalId), requestWire(request), now, decisionPort(request.signal));
        if (result.$tag === 0 && result._0._0 === 'RunStateObservationUnavailable') {
          const tags: number[] = [];
          let issue = result._0._1;
          while (issue != null && tags.length < 4) {
            const tag = runtimeTag(issue);
            if (typeof tag !== 'number' || !Number.isSafeInteger(tag)) break;
            tags.push(tag);
            issue = runtimeField(issue, 0);
          }
          channel('actql:test:batch-status-issue').publish(tags);
        }
        return JSON.parse(operationReply(result));
      },
      async observeOwners(request) {
        const {principalId, signal} = request;
        signal?.throwIfAborted();
        return JSON.parse(operationReply(await abi.clientInstalledConfiguredHttpsObserveOwners(original, principalId,
          observedAccount(principalId), requestWire(request), now, decisionPort(signal))));
      },
      async reconcile(request) {
        const {principalId, signal} = request;
        signal?.throwIfAborted();
        return JSON.parse(operationReply(await abi.clientInstalledConfiguredHttpsReconcile(original, principalId,
          currentAccount, requestWire(request), now, () => sleep(0, true), requestPorts(signal), realization)));
      },
      async wait(request) {
        const {principalId, signal} = request;
        return JSON.parse(operationReply(await abi.clientInstalledConfiguredHttpsWait(original, principalId,
          realization, observedAccount(principalId), requestWire(request), now,
          () => signal?.aborted ? (signal.reason?.name ?? 'AbortError') : '',
          milliseconds => sleep(milliseconds, true, {signal}).catch(() => false), decisionPort(signal))));
      },
      inspectRun: async (request, consume) =>
        consume(await readRun(abi.clientInstalledConfiguredHttpsInspect, request)),
      runSample: async (request, consume) => consume(await readRun(abi.clientInstalledConfiguredHttpsRunSample, request)),
      runPlan: request => readRun(abi.clientInstalledConfiguredHttpsRunPlan, request),
      runExplanation: async (request, consume) => consume(await readRun(
        (host, peer, account, wire, decide) =>
          abi.clientInstalledConfiguredHttpsRunExplanation(host, peer, account, wire, false, decide), request)),
      runExplanationContext: async (request, consume) => consume(await readRun(
        (host, peer, account, wire, decide) =>
          abi.clientInstalledConfiguredHttpsRunExplanation(host, peer, account, wire, true, decide), request)),
      resumeRun: async (request, consume) => consume(await readRun(
        (host, peer, account, wire) => abi.clientInstalledConfiguredHttpsResume(
          host, peer, account, wire, now, () => sleep(0, true), requestPorts(), realization), request)),
      lookupControlOperation: async (request, consume) =>
        consume(await readRun(abi.clientInstalledConfiguredHttpsLookupControlOperation, request)),
      async describeResult({indexKey: ref, principalId, resultName, format, attemptId, maxWireBytes, maxNodes, maxDepth}, signal) {
        return JSON.parse(operationReply(await abi.clientInstalledConfiguredHttpsDescribeResult(original, principalId,
          observedAccount(principalId),
          JSON.stringify({ref, resultName, format, attemptId, maxWireBytes, maxNodes, maxDepth}), now, decisionPort(signal))));
      },
      async deliveryAttempt(request) {
        const {principalId} = request;
        return JSON.parse(operationReply(await abi.clientInstalledConfiguredHttpsDeliveryAttempt(original, principalId,
          observedAccount(principalId), requestWire(request), now, decisionPort(request.signal))));
      },
      async deliverResult({indexKey: ref, principalId, resultName, format, attemptId}, sink, signal) {
        const result = await abi.clientInstalledConfiguredHttpsRead(original, principalId,
          observedAccount(principalId), JSON.stringify({ref, resultName, format, attemptId}),
          async bytes => {
            const observed = await writeResultDeliverySink(sink, bytes, signal);
            return observed.kind === 'reply' && observed.count === bytes.byteLength;
          },
          async () => {
            try {await finishResultDeliverySink(sink, signal); return true;}
            catch {return false;}
          }, now, signal ?? uncancelledRequest, decisionPort(signal));
        operationReply(result);
      },
    });
    return Object.freeze({...bindRemoteHttpTransport(runtime, handler, close), scope});
  } catch (cause) {
    throw await retainInstalledHostInitializationFailure(cause, {initialControl: {close}});
  }
}
