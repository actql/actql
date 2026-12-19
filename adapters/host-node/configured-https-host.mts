import {setTimeout as sleep} from 'node:timers/promises';
import {bindRemoteHttpTransport, createClientHttpHandler} from './client-http.mjs';
import {configuredHttpsSite} from './configured-https-site.mjs';
import {installedConfigurationChunkBytes} from './source-profile-json.mjs';
import {retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';
import {bindPhysicalStartObserver} from '../host-common/diagnostic-observer.mjs';
import {finishResultDeliverySink, writeResultDeliverySink} from '../host-common/result-delivery.mjs';

import type {ConfiguredHttpsRuntimeIo, ConfiguredHttpsRuntimeReadFailure, ConfiguredHttpsSiteMaterial, ConfiguredHttpsSitePorts, ConfiguredHttpsSiteRuntime} from './configured-https-site.mjs';
import type {RemoteHostRequestRuntime} from './client-http.mjs';
import type {bindCooperativeDuckDBCompute, bindCooperativeDuckDBRead} from '../connectors/duckdb/node/host.mjs';

type Reply<T, Issue = unknown> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: Issue}>;
type CurrentAccount = () => Uint8Array | undefined;
type AccountRead = (original: unknown, principal: string, account: CurrentAccount, wire: string) => Reply<string>;
type Read = (limits: string) => ReturnType<typeof bindCooperativeDuckDBRead>;
type Compute = (limits: string) => ReturnType<typeof bindCooperativeDuckDBCompute>;
type ConsumeBytes = (bytes: Uint8Array) => Promise<boolean>;
type FinishBytes = () => Promise<boolean>;
type OperationIssue = Readonly<{_0: string; _1: unknown}>;

type OpenIssue = Readonly<{$tag: 0; _0: unknown}> |
  Readonly<{$tag: 1; _0: unknown; _1: unknown; _2: unknown}>;

export type ConfiguredHttpsAbi = Readonly<{
  clientOpenInstalledConfiguredHttps(root: string, artifact: string, state: string,
    configured: unknown, options: unknown, filesystem: unknown, crypto: unknown, journalOpen: unknown,
    operatorHome: string): Reply<unknown, OpenIssue>;
  clientOpenAdoptedConfiguredHttps(root: string, artifact: string, state: string,
    principal: string, connection: string, account: Uint8Array, options: unknown,
    filesystem: unknown, crypto: unknown, journalOpen: unknown, operatorHome: string): Reply<unknown, OpenIssue>;
  clientInitializeInstalledConfiguredHttps(root: string, artifact: string, parent: string, name: string,
    configured: unknown, options: unknown, filesystem: unknown, crypto: unknown, journalOpen: unknown,
    now: number): Reply<unknown, OpenIssue>;
  clientInstalledConfiguredHttpsScope(original: unknown): Reply<string>;
  clientInstallLocalAuthorizationObserver(original: unknown,
    emit: (namespaceId: string, authorityScopeCid: string, runDefinitionCid: string) => void): boolean;
  clientBeginConfiguredHttpsRequestBody(original: unknown, signal: AbortSignal, operation: string): Promise<Reply<unknown>>;
  clientReserveConfiguredHttpsRequestBody(body: unknown, bytes: number, chunks: number,
    quantum: number, limit: number): Reply<void>;
  clientPrepareConfiguredHttpsRequestBody(body: unknown, wire: string): Reply<void>;
  clientCloseConfiguredHttpsRequestBody(body: unknown): Reply<void>;
  clientInitializeConfiguredHttpsSiteMaterial(original: unknown,
    window: bigint, readRuntime: (io: ConfiguredHttpsRuntimeIo) => Promise<Readonly<{
      cid: string; returned: boolean; recover(): Promise<boolean>;
    }>>, construct: (value: ConfiguredHttpsSiteMaterial, runtimeIdentity: string) => Promise<boolean>): Promise<Reply<boolean>>;
  clientInstalledConfiguredHttpsConnect(original: unknown, principal: string, account: CurrentAccount,
    workspace: string, now: number): Reply<string>;
  clientInstalledConfiguredHttpsCheck(original: unknown, principal: string, account: CurrentAccount,
    request: unknown, site: ReturnType<ReturnType<typeof configuredHttpsSite>['request']> | undefined): Reply<string>;
  clientInstalledConfiguredHttpsStaticPlan(original: unknown, principal: string, account: CurrentAccount,
    request: unknown, site: ReturnType<ReturnType<typeof configuredHttpsSite>['request']> | undefined): Reply<string>;
  clientInstalledCheckUnavailable(original: unknown): Reply<string>;
  clientInstalledConfiguredHttpsSubmit(original: unknown, principal: string, realization: string,
    account: CurrentAccount, wire: string, now: number, read: Read, compute: Compute,
    yieldTurn: () => Promise<boolean>,
    site: ReturnType<ReturnType<typeof configuredHttpsSite>['request']> | undefined,
    body: unknown): Promise<Reply<string, OperationIssue>>;
  clientInstalledConfiguredHttpsLookupSubmission(original: unknown, principal: string, realization: string,
    account: CurrentAccount, wire: string, now: number): Reply<string>;
  clientInstalledConfiguredHttpsCancellation(original: unknown, principal: string, account: CurrentAccount,
    wire: string, record: boolean): Reply<string>;
  clientInstalledConfiguredHttpsAttach(original: unknown, principal: string, account: Uint8Array,
    wire: string): Reply<string, OperationIssue>;
  clientInstalledConfiguredHttpsStatus(original: unknown, principal: string, account: CurrentAccount,
    wire: string, now: () => number): Promise<Reply<string, OperationIssue>>;
  clientInstalledConfiguredHttpsWait(original: unknown, principal: string, account: CurrentAccount,
    wire: string, now: () => number, stopped: () => string,
    delay: (milliseconds: number) => Promise<boolean>): Promise<Reply<string>>;
  clientInstalledConfiguredHttpsInspect: AccountRead;
  clientInstalledConfiguredHttpsRunPlan: AccountRead;
  clientInstalledConfiguredHttpsLookupControlOperation: AccountRead;
  clientInstalledConfiguredHttpsDescribeResult(original: unknown, principal: string, account: Uint8Array,
    wire: string, now: number): Reply<string>;
  clientInstalledConfiguredHttpsDeliveryAttempt(original: unknown, principal: string, account: CurrentAccount,
    wire: string, now: number): Reply<string>;
  clientInstalledConfiguredHttpsRead(original: unknown, principal: string, account: CurrentAccount,
    wire: string, write: ConsumeBytes, finish: FinishBytes, now: () => number,
    signal: AbortSignal): Promise<Reply<void, OperationIssue>>;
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
}> & (Readonly<{state: string; operatorHome: string; adopted: Readonly<{
  principal: string; connection: string; account: Uint8Array;
}>; initialize?: undefined; configured?: undefined}> |
  Readonly<{state: string; operatorHome: string; configured: unknown; initialize?: undefined; adopted?: undefined}> |
  Readonly<{configured: unknown; initialize: Readonly<{parent: string; name: string}>; adopted?: undefined}>);
const configuredRequestBody = Symbol('configuredRequestBody');
type Request = Readonly<{principalId: string; connection: unknown; signal?: AbortSignal; preparedProgram?: unknown;
  [configuredRequestBody]?: unknown}>;
type HttpObservation = Pick<HttpInputs, 'observe' | 'captureResultObservation'>;
type Ingress = Pick<HttpInputs, 'authenticate' | 'authorizeConnection' | 'workspaceForPrincipal' |
  'maxRequestBytes' | 'loopbackHttp'> & HttpObservation;

const uncancelledRequest = new AbortController().signal;

function failure(code: string, cause?: unknown) {
  return Object.assign(new Error(code, {cause}), {code});
}

function reply<T>(result: Reply<T>, fallback: string): T {
  if (result.$tag === 1) return result._0;
  throw failure(typeof result._0 === 'string' ? result._0 : fallback, result._0);
}

function operationReply<T>(result: Reply<T, OperationIssue>): T {
  if (result.$tag === 0) throw failure(result._0._0, result._0._1);
  return result._0;
}

function requestWire({principalId: _principal, connection, signal: _signal, preparedProgram: _prepared, ...body}: Request) {
  return JSON.stringify({...body, connection});
}

function configuredRequestPreparation(abi: ConfiguredHttpsAbi, host: unknown) {
  const prepare: HttpInputs['prepareRequest'] = () => {throw failure('InvalidClientHostPreparation');};
  Object.defineProperty(prepare, 'beforeBody', {async value(operation: string, wireLimit: number, signal: AbortSignal) {
    const body = reply(await abi.clientBeginConfiguredHttpsRequestBody(host, signal, operation), 'ClientHostFailure');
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
        const submitting = operation === 'submit-intent' || operation === 'submit-named-intent' || operation === 'restart-intent';
        if (!submitting) finish('returned');
        return {body: submitting ? Object.freeze({...request, [configuredRequestBody]: body}) : request,
          beforeReply() {}, bindRequest() {}, finish};
      },
      finish,
    };
  }});
  return prepare;
}

// Installation, Account and Request admission remain with their existing owners.
// This binder lends them to the fixed Host and adapts the Node wire/sink.
export async function bindConfiguredHttpsHost({abi, runtime, startup, ingress, currentAccount,
  realization, duckdb, sitePorts, observeAuthorization, now = Date.now}: Readonly<{
  abi: ConfiguredHttpsAbi;
  runtime: RemoteHostRequestRuntime & ConfiguredHttpsSiteRuntime;
  startup: Startup;
  ingress: Ingress;
  currentAccount(principal: string): Uint8Array | undefined;
  realization: string;
  sitePorts?: ConfiguredHttpsSitePorts;
  observeAuthorization?: unknown;
  duckdb(signal: AbortSignal | undefined): Readonly<{read: Read; compute: Compute}>;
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
  if (opened.$tag === 0) {
    const issue = opened._0;
    if (issue.$tag === 0) throw failure('LocalHostOpeningUnavailable', issue._0);
    throw await retainInstalledHostInitializationFailure(failure('LocalHostOpeningUnavailable', issue._1),
      {initialControl: {close: async () => reply(await abi.clientCloseInstalledLocalRuntime(issue._0),
        'ClientCleanupPending')}});
  }
  const original = opened._0;
  const site = configuredHttpsSite(runtime, sitePorts);
  let observer: ReturnType<typeof bindPhysicalStartObserver>;
  const close = async () => {
    await site.close();
    reply(await abi.clientCloseInstalledLocalRuntime(original), 'ClientCleanupPending');
    observer?.close();
    return {pending: false as const};
  };
  const observedAccount = (principal: string) => () => currentAccount(principal);
  const accountBytes = (principal: string, code: string) => {
    const bytes = currentAccount(principal);
    if (bytes === undefined) throw failure(code);
    return bytes;
  };
  const readRun = (operation: AccountRead, request: Request) => JSON.parse(reply(
    operation(original, request.principalId, observedAccount(request.principalId), requestWire(request)),
    'RunStateObservationUnavailable'));
  const cancellation = (request: Request, record: boolean) => JSON.parse(reply(
    abi.clientInstalledConfiguredHttpsCancellation(original, request.principalId,
      observedAccount(request.principalId), requestWire(request), record), 'ClientCancellationDenied'));
  try {
    const scope = reply(abi.clientInstalledConfiguredHttpsScope(original), 'LocalHostOpeningUnavailable');
    observer = bindPhysicalStartObserver(observeAuthorization,
      emit => abi.clientInstallLocalAuthorizationObserver(original, emit),
      () => failure('LocalHostOpeningUnavailable'));
    let siteFailure: {cause: unknown} | undefined;
    const initialized = await abi.clientInitializeConfiguredHttpsSiteMaterial(original,
      BigInt(installedConfigurationChunkBytes), async io => {
        try {
          return {cid: await site.readRuntimeIdentity(io), returned: true, recover: async () => true};
        } catch (cause) {
          siteFailure = {cause};
          const pending = cause as ConfiguredHttpsRuntimeReadFailure | null | undefined;
          const cleanup = pending?.cleanupHandle;
          return {cid: '', returned: cleanup === undefined && pending?.cleanupPending !== true,
            recover: async () => cleanup !== undefined && !(await cleanup.retry()).pending};
        }
      }, async (input, runtimeIdentity) => {
      try {return await site.load(input, runtimeIdentity);}
      catch (cause) {siteFailure = {cause}; return false;}
    });
    if (siteFailure !== undefined) throw siteFailure.cause;
    const hasSite = reply(initialized, 'InstalledSourceInitializationUnavailable');
    async function submitIntent(request: Request) {
      const {principalId, signal} = request;
      const {read, compute} = duckdb(signal);
      const result = await abi.clientInstalledConfiguredHttpsSubmit(original, principalId, realization,
        observedAccount(principalId), requestWire(request), now(), read, compute,
        () => sleep(0, true, {signal}).catch(() => false), hasSite ? site.request(signal) : undefined,
        request[configuredRequestBody]);
      return JSON.parse(operationReply(result));
    }
    const check = Object.assign(({principalId, signal, ...request}: Request) => {
      return JSON.parse(reply(abi.clientInstalledConfiguredHttpsCheck(original, principalId,
        observedAccount(principalId), request, hasSite ? site.request(signal) : undefined), 'ClientHostFailure'));
    }, {unavailable: () => JSON.parse(reply(abi.clientInstalledCheckUnavailable(original), 'ClientHostFailure'))});
    const handler = createClientHttpHandler({...ingress,
      prepareRequest: configuredRequestPreparation(abi, original),
      negotiate({principalId, connection}) {
        return JSON.parse(reply(abi.clientInstalledConfiguredHttpsConnect(original, principalId,
          observedAccount(principalId), connection.workspaceId ?? '', now()),
        'ClientConnectionDenied'));
      },
      check,
      plan({principalId, signal, ...request}, consume) {
        signal?.throwIfAborted();
        const view = reply(abi.clientInstalledConfiguredHttpsStaticPlan(original, principalId,
          observedAccount(principalId), request, hasSite ? site.request(signal) : undefined), 'ClientHostFailure');
        return consume(JSON.parse(view), () => signal?.throwIfAborted());
      },
      submitIntent,
      submitNamedIntent: submitIntent,
      lookupSubmission(request) {
        const {principalId} = request;
        return JSON.parse(reply(abi.clientInstalledConfiguredHttpsLookupSubmission(original, principalId, realization,
          observedAccount(principalId), requestWire(request), now()), 'ClientConnectionDenied'));
      },
      attach(request) {
        const {principalId} = request;
        return JSON.parse(operationReply(abi.clientInstalledConfiguredHttpsAttach(original, principalId,
          accountBytes(principalId, 'ClientConnectionDenied'), requestWire(request))));
      },
      cancel: request => cancellation(request, true),
      lookupCancellation: request => cancellation(request, false),
      async observeRun(request) {
        const {principalId} = request;
        return JSON.parse(operationReply(await abi.clientInstalledConfiguredHttpsStatus(original, principalId,
          observedAccount(principalId), requestWire(request), now)));
      },
      async wait(request) {
        const {principalId, signal} = request;
        return JSON.parse(reply(await abi.clientInstalledConfiguredHttpsWait(original, principalId,
          observedAccount(principalId), requestWire(request), now,
          () => signal?.aborted ? (signal.reason?.name ?? 'AbortError') : '',
          milliseconds => sleep(milliseconds, true, {signal}).catch(() => false)), 'RunStateObservationUnavailable'));
      },
      inspectRun: (request, consume) => consume(readRun(abi.clientInstalledConfiguredHttpsInspect, request)),
      runPlan: request => readRun(abi.clientInstalledConfiguredHttpsRunPlan, request),
      lookupControlOperation: (request, consume) =>
        consume(readRun(abi.clientInstalledConfiguredHttpsLookupControlOperation, request)),
      describeResult({indexKey: ref, principalId, resultName, format, attemptId, maxWireBytes, maxNodes, maxDepth}) {
        return JSON.parse(reply(abi.clientInstalledConfiguredHttpsDescribeResult(original, principalId,
          accountBytes(principalId, 'ResultAccessDenied'),
          JSON.stringify({ref, resultName, format, attemptId, maxWireBytes, maxNodes, maxDepth}), now()),
        'ResultDescriptionUnavailable'));
      },
      deliveryAttempt(request) {
        const {principalId} = request;
        return JSON.parse(reply(abi.clientInstalledConfiguredHttpsDeliveryAttempt(original, principalId,
          observedAccount(principalId), requestWire(request), now()), 'ResultAccessDenied'));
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
          }, now, signal ?? uncancelledRequest);
        if (result.$tag === 0) throw failure(result._0._0, result._0._1);
      },
    });
    return Object.freeze({...bindRemoteHttpTransport(runtime, handler, close), scope});
  } catch (cause) {
    throw await retainInstalledHostInitializationFailure(cause, {initialControl: {close}});
  }
}
