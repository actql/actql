import {homedir} from 'node:os';
import {resolve} from 'node:path';
import {setImmediate as yieldImmediate, setTimeout as sleep} from 'node:timers/promises';
import {types as nodeTypes} from 'node:util';
import {ClientError} from '@actql/sdk';
import {connectInProcess} from '@actql/sdk/host-port';
import {retainInstalledHostInitializationFailure, retainInstalledRuntimeOpening} from
  './adapters/host-node/installed-host-cleanup.mjs';
import {requireInstalledHostOperation} from './adapters/host-common/runtime-result.mjs';
import type {InstalledProjectDirectoryAbi} from '../../adapters/host-node/installed-project-directory.mjs';
import type {HostDecider, RestConnectorOptions} from './index.js';
import {clientErrorHttpStatus, type WireResolveItem} from '@actql/client-wire';
import type {InstalledRuntimeOpening} from '../../adapters/host-node/installed-host-cleanup.mjs';

type RegisteredSdk = typeof import('../../adapters/host-node/verified-model-sdk.mjs');
type RegisteredSdkInstallation = Awaited<ReturnType<RegisteredSdk['loadSharedRegisteredSdkInstallation']>>;
type RegisteredSdkAttempt = ReturnType<RegisteredSdkInstallation['prepare']>;
type RegisteredSdkProjection = Readonly<{_0: string; _1: string; _2: string}>;
type RegisteredSdkPhysicalLimits = Readonly<{
  request_bytes: number; response_bytes: number; chunk_bytes: number; chunks: number; header_bytes: number;
}>;

type InstalledEngineLoader = import('../../adapters/host-node/configured-https-host.mjs').InstalledEngineLoader;
type ModelHttp = typeof import('../../adapters/host-node/original-model-http-transport.mjs');

type InstalledSite = typeof import('../../adapters/host-node/installed-site-initialization.mjs');
type OpenBundleJournal = import('../../adapters/host-node/outbound-site-gateway.mjs').OpenBundleJournal;
type SiteInitialization = Awaited<ReturnType<InstalledSite['initializeInstalledSite']>>;
type SiteRequest = ReturnType<SiteInitialization['request']>;
type CheckpointPorts = {
  site: SiteRequest | undefined;
  engine: InstalledEngineLoader;
  decide: ReturnType<InstalledSite['bindHostDecision']> | undefined;
};
type Options = Parameters<typeof import('./index.d.ts').connect>[0];
type MoonResult<T, Issue = unknown> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: Issue}>;
type OperationIssue = Readonly<{_0: string; _1: unknown}>;
type RestPageDecoder = (rowsJson: string) => string | undefined;
type InstalledRestPageDecoder = (rowsJson: string, received: (rowsJson: string) => void) => void;
type OptionAdmission = {
  clientAdmitInstalledLocalOptions(options: unknown, isProxy: (value: unknown) => boolean):
    MoonResult<unknown, Readonly<{_0: string; _1: string}>>;
};

export function admitInstalledNodeOptions(host: OptionAdmission, options: unknown) {
  return host.clientAdmitInstalledLocalOptions(options, nodeTypes.isProxy);
}

type RegisteredSdkPort = {
  clientInstalledLocalRegisteredSdkSelected(options: unknown): boolean;
  clientInstalledLocalRegisteredSdkRouteMatches(admission: unknown, selector: string, modelId: string,
    apiMode: string, endpoint: string): boolean;
  clientInstallLocalRegisteredSdk(host: unknown, providerOriginal: (id: string) => string | undefined, prepare: (provider: string, selector: string,
    credential: string, admission: unknown, projection: RegisteredSdkProjection, generation: unknown,
    limits: RegisteredSdkPhysicalLimits) => RegisteredSdkAttempt | undefined): boolean;
};

type HostPort = RegisteredSdkPort & OptionAdmission & import('../../adapters/host-node/installed-site-initialization.mjs').InstalledSiteAbi &
  InstalledProjectDirectoryAbi & {
  clientOpenInstalledLocalSdk(root: string, artifact: string, state: string, operatorHome: string,
    profile: unknown, filesystem: unknown, crypto: unknown, openJournal: unknown, now: () => number, projectDirectory: string): InstalledRuntimeOpening<unknown>;
  clientConfigureInstalledProjectRest(host: unknown, projectDirectory: string,
    select: (connection: string, receive: (decoder: InstalledRestPageDecoder) => void) => void):
    Promise<MoonResult<boolean, string>>;
  clientCloseInstalledLocalRuntime(host: unknown): Promise<MoonResult<unknown>>;
  clientAcquireInstalledLocalSdk(host: unknown, ownsRuntime: boolean): MoonResult<unknown, OperationIssue>;
  clientSealInstalledLocalSdk(lease: unknown): void;
  clientInstalledLocalConnect(lease: unknown, workspace: string, now: number): MoonResult<string, OperationIssue>;
  clientInstalledLocalCheck(lease: unknown, request: unknown): MoonResult<unknown, string>;
  clientInstalledLocalResourceDiscovery(lease: unknown): import(
    '../../adapters/host-node/installed-site-initialization.mjs').ResourceDiscoveryAdmission;
  clientInstalledLocalStaticPlan(lease: unknown, request: unknown,
    explanation: boolean): MoonResult<string, string>;
  clientInstalledLocalSubmit(lease: unknown, request: string, now: () => number, signal: AbortSignal,
    loadEngine: InstalledEngineLoader,
    yieldTurn: () => Promise<boolean>, site: SiteRequest | undefined,
    decide?: ReturnType<InstalledSite['bindHostDecision']>): Promise<MoonResult<string, OperationIssue>>;
  clientInstalledLocalLookupRequest(lease: unknown, requestId: string, decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalCancelRequest(lease: unknown, requestId: string): MoonResult<string, string>;
  clientInstalledLocalLookupSubmission(lease: unknown, request: string, now: () => number,
    decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalAttach(lease: unknown, request: string, decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, OperationIssue>>;
  clientInstalledLocalStatus(lease: unknown, request: string, now: () => number,
    decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, OperationIssue>>;
  clientInstalledLocalCancellation(lease: unknown, request: string, record: boolean): MoonResult<string, string>;
  clientInstalledLocalObserveOwners(lease: unknown, request: string, now: () => number, decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalInspect(lease: unknown, request: string, decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalRunPlan(lease: unknown, request: string, decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalRunSample(lease: unknown, request: string, decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalRunExplanation(lease: unknown, request: string, context: boolean, decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalResume(lease: unknown, request: string, now: () => number,
    yieldTurn: () => Promise<boolean>, ports: CheckpointPorts): Promise<MoonResult<string, string>>;
  clientInstalledLocalLookupControlOperation(lease: unknown, request: string, decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalCheckpoints(lease: unknown, after: string, limit: number,
    checkpointId: string, now: number): MoonResult<string, OperationIssue>;
  clientInstalledLocalCheckpointReview(lease: unknown, checkpointCid: string,
    maxBytes: number, now: number): MoonResult<string, string>;
  clientInstalledLocalSignEffectCheckpoint(lease: unknown, checkpointId: string,
    checkpointCid: string, approve: boolean, now: number): MoonResult<WireResolveItem, string>;
  clientInstalledLocalResolve(lease: unknown, items: readonly WireResolveItem[], now: () => number,
    yieldTurn: () => Promise<boolean>, ports: CheckpointPorts): MoonResult<string, string>;
  clientInstalledLocalReconcile(lease: unknown, request: string, now: () => number,
    yieldTurn: () => Promise<boolean>, ports: CheckpointPorts): Promise<MoonResult<string, OperationIssue>>;
  clientInstalledLocalWait(lease: unknown, request: string, now: () => number, stopped: () => string,
    delay: (milliseconds: number) => Promise<boolean>,
    decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalDeliveryAttempt(lease: unknown, request: string, now: () => number,
    decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, OperationIssue>>;
  clientInstalledLocalDescribeResult(lease: unknown, request: string, now: () => number,
    decide: CheckpointPorts['decide']):
    Promise<MoonResult<string, string>>;
  clientInstalledLocalRead(lease: unknown, request: string,
    write: (bytes: Uint8Array) => Promise<boolean>, finish: () => Promise<boolean>,
    now: () => number, signal: AbortSignal, decide: CheckpointPorts['decide']):
    Promise<MoonResult<void, OperationIssue>>;
  clientCloseInstalledLocalSdk(lease: unknown): Promise<MoonResult<void, OperationIssue>>;
};
type LocalIo = {
  nodeLocalFilesystem(openLinuxAdvisoryDescriptor:
    (path: string, directory: boolean, shared: boolean) => number): unknown;
  nodeLocalCrypto(): unknown;
  openNodeLocalJournal: OpenBundleJournal;
  openNodeConfiguredHttpsJournal: unknown;
};
type ResultFrames = typeof import('../../adapters/host-node/in-process-result.mjs');

function requireHostOperationReply<T>(reply: MoonResult<T, string | OperationIssue>): T {
  return requireInstalledHostOperation(reply, (code, cause) =>
    new ClientError(code, {cause, status: clientErrorHttpStatus(code)}));
}

type HostComponent = typeof import('../../adapters/host-node/installed-host-component.mjs');

export async function loadInstalledNodeHostAbi<Host>() {
  const boundary = new URL('./adapters/host-node/installed-host-component.mjs', import.meta.url);
  const {instantiateInstalledNodeHost}: HostComponent = await import(boundary.href);
  return instantiateInstalledNodeHost<Host>();
}

export function loadInstalledNodeEngine(signal?: AbortSignal): InstalledEngineLoader {
  return async registration => {
    const url = new URL('./adapters/connectors-builtin/physical-engines.generated.mjs', import.meta.url);
    const {loadPhysicalEngine}: typeof import('../../adapters/connectors-builtin/physical-engines.generated.mjs') =
      await import(url.href);
    return loadPhysicalEngine(registration, signal);
  };
}

export async function loadInstalledNodeRuntimeOriginals() {
  const disk = new URL('./_build/js/release/build/platform_node/local_filesystem/local_filesystem.js',
    import.meta.url);
  const {openLocalAdvisoryLock, readNodeLocalRuntime} = await import(
    new URL('./adapters/host-node/local-files-native.mjs', import.meta.url).href) as
    typeof import('../../adapters/host-node/local-files-native.mjs');
  const [io, original]: [LocalIo, Awaited<ReturnType<typeof readNodeLocalRuntime>>] = await Promise.all([
    import(disk.href), readNodeLocalRuntime(),
  ]);
  const filesystem = io.nodeLocalFilesystem(openLocalAdvisoryLock);
  return {...original, io, filesystem};
}

export const prepareInstalledNodeModelHttp: ModelHttp['prepareInstalledModelHttp'] = async (...args) => {
  const url = new URL('./adapters/host-node/original-model-http-transport.mjs', import.meta.url);
  const transport: ModelHttp = await import(url.href);
  return transport.prepareInstalledModelHttp(...args);
};

function selectedRestConnectors(options: RestConnectorOptions | undefined) {
  if (options === undefined) return undefined;
  const decoders = new Map<string, RestPageDecoder>();
  const read = options.decodePage ?? {};
  for (const [connection, field] of Object.entries(Object.getOwnPropertyDescriptors(read))) {
    const decode = field.value as ((rowsJson: string) => unknown) | undefined;
    if (decode === undefined) continue;
    if (nodeTypes.isAsyncFunction(decode) || nodeTypes.isProxy(decode)) {
      throw new ClientError('InvalidInstalledHostOptions', {cause: 'restConnectors.decodePage'});
    }
    decoders.set(connection, rowsJson => {
      try {
        const rows = decode(rowsJson);
        if (typeof rows === 'string') return rows;
        if (nodeTypes.isPromise(rows)) void Promise.prototype.then.call(rows, undefined, () => undefined);
      } catch {
        return undefined;
      }
      return undefined;
    });
  }
  return {
    directory: options.projectDirectory === undefined ? '' : resolve(options.projectDirectory),
    select(connection: string, receive: (decoder: InstalledRestPageDecoder) => void) {
      const decode = decoders.get(connection);
      if (decode !== undefined) receive((rows, projected) => {
        const result = decode(rows);
        if (result !== undefined) projected(result);
      });
    },
  };
}

export async function installRegisteredNodeSdk(host: RegisteredSdkPort, original: unknown,
  selected: unknown, configuration: object | undefined) {
  const registeredSdk = new URL('./adapters/host-node/verified-model-sdk.mjs', import.meta.url);
  if (host.clientInstalledLocalRegisteredSdkSelected(selected)) {
    const loader: RegisteredSdk = await import(registeredSdk.href);
    const registrations = Object.getOwnPropertyDescriptor(configuration!, 'modelSdkRegistrations')!.value;
    const llm = Object.getOwnPropertyDescriptor(configuration!, 'llm')!.value as object;
    const transport = Object.getOwnPropertyDescriptor(llm, 'transport')!.value;
    const installation = await loader.loadSharedRegisteredSdkInstallation(registrations, transport);
    const route = Object.freeze({
      clientProgramAdmittedStructuredSdkRouteMatches: host.clientInstalledLocalRegisteredSdkRouteMatches,
    });
    if (!host.clientInstallLocalRegisteredSdk(original, installation.providerOriginal,
      (provider, selector, credential, admission, projection, generation, limits) => {
        try {
          return installation.prepare(provider, selector, credential, {
            moon: route, admission, instructions: projection._0, inputWire: projection._1,
            schemaWire: projection._2, generation,
            request: {maxBytes: limits.request_bytes, maxHeaderBytes: limits.header_bytes, maxHeaders: 64},
            response: {maxBytes: limits.response_bytes, maxChunkBytes: limits.chunk_bytes, maxChunks: limits.chunks,
              maxHeaderBytes: limits.header_bytes, observedHeaders: ['content-type', 'x-request-id']},
          });
        } catch {return undefined;}
      })) throw new ClientError('LocalHostOpeningUnavailable');
  }
}

async function openInstalledLocalHost(options: Options, ownedByClient: boolean, beforeInstall?: () => void) {
  const frames = new URL('./adapters/host-node/in-process-result.mjs', import.meta.url);
  const {host, componentCid} = await loadInstalledNodeHostAbi<HostPort>();
  const openFailure = (code: string, cause: unknown) => new ClientError(code, {cause});
  const selected = requireInstalledHostOperation(admitInstalledNodeOptions(host, options), openFailure);
  const hasProject = Object.getOwnPropertyDescriptor(options, 'project')?.value !== undefined;
  const restConnectors = selectedRestConnectors(options.installation?.restConnectors ?? (hasProject ? {} : undefined));
  const authorization = options.installation === undefined ? undefined :
    Object.getOwnPropertyDescriptor(options.installation, 'authorization')?.value;
  const observation = options.installation === undefined ? undefined :
    Object.getOwnPropertyDescriptor(options.installation, 'observation')?.value;
  const observe = authorization === undefined ? undefined :
    Object.getOwnPropertyDescriptor(authorization, 'observe')?.value;
  const decide: HostDecider | undefined = authorization === undefined ? undefined :
    Object.getOwnPropertyDescriptor(authorization, 'decide')?.value;
  const projectDirectory = (restConnectors?.directory || (hasProject || options.profile === 'mock' ? process.cwd() : ''));
  const stateDirectory = options.installation?.directory ?? process.env.ACTQL_LOCAL_STATE_DIR;
  const directory = (options.profile === 'mock' || hasProject) && stateDirectory === undefined
    ? '' : resolve(stateDirectory ?? resolve(homedir(), '.actql-node'));
  const [{runtime, io, artifact, filesystem}, {authorizedLocalResultFrames}] = await Promise.all([
    loadInstalledNodeRuntimeOriginals(), import(frames.href) as Promise<ResultFrames>,
  ]);
  const opened = host.clientOpenInstalledLocalSdk(runtime,
    artifact, directory, homedir(), selected, filesystem, io.nodeLocalCrypto(), io.openNodeLocalJournal,
    Date.now, projectDirectory);
  const {original, close: closeHost} = await retainInstalledRuntimeOpening(opened,
    owner => host.clientCloseInstalledLocalRuntime(owner), openFailure);
  let requestSite: SiteInitialization['request'];
  let observeOperation: SiteInitialization['observeOperation'];
  let discoverSite: SiteInitialization['discover'];
  let bindHostDecision: InstalledSite['bindHostDecision'];
  try {
    beforeInstall?.();
    const {installProjectDirectory}: typeof import('../../adapters/host-node/installed-project-directory.mjs') =
      await import(new URL('./adapters/host-node/installed-project-directory.mjs', import.meta.url).href);
    installProjectDirectory(host, original);
    if (restConnectors !== undefined) {
      const configured = await host.clientConfigureInstalledProjectRest(
        original, hasProject ? projectDirectory : restConnectors.directory, restConnectors.select);
      requireInstalledHostOperation(configured, openFailure);
    }
    const siteModule = new URL('./adapters/host-node/installed-site-initialization.mjs', import.meta.url);
    const installedSite: InstalledSite = await import(siteModule.href);
    const {initializeInstalledSite} = installedSite;
    bindHostDecision = installedSite.bindHostDecision;
    const resolveSecret = options.installation === undefined ? undefined :
      Object.getOwnPropertyDescriptor(options.installation, 'resolveSourceSecret')?.value;
    const resolveEffectSecret = options.installation === undefined ? undefined :
      Object.getOwnPropertyDescriptor(options.installation, 'resolveEffectSecret')?.value;
    ({request: requestSite, discover: discoverSite, observeOperation} = await initializeInstalledSite(host, original,
      observe, prepareInstalledNodeModelHttp,
      {resolveSecret, resolveEffectSecret}, observation,
      {componentCid, openBundleJournal: io.openNodeLocalJournal}));
    await installRegisteredNodeSdk(host, original, selected, options.installation);
  } catch (error) {
    const failure = await retainInstalledHostInitializationFailure(error, {initialControl: {close: closeHost}});
    throw failure.cleanupPending ? failure : error;
  }
  const {mode, runtime: executionRuntime, durability, consentRefs} = options;
  const connectionOptions = {mode, owner: 'local' as const, runtime: executionRuntime, durability, consentRefs};
  async function connect(...options: []) {
    if (options.length !== 0) throw new ClientError('InvalidConnectionOptions');
    const lease = requireHostOperationReply(host.clientAcquireInstalledLocalSdk(original, ownedByClient));
    const lifetime = new AbortController();
    const decisionPort = (signal?: AbortSignal) => decide === undefined ? undefined :
      bindHostDecision(decide, signal === undefined || signal === lifetime.signal ? lifetime.signal :
        AbortSignal.any([signal, lifetime.signal]));
    // Submit and reconcile pass their caller signals. A committed resolution
    // hands the Site and engine to Host-owned work with its own stop port.
    const requestPorts = (signal?: AbortSignal): CheckpointPorts => ({
      site: requestSite(signal),
      engine: loadInstalledNodeEngine(signal),
      decide: decisionPort(signal),
    });
    const yieldTurn = (signal = lifetime.signal) => yieldImmediate(true, {signal}).catch(() => false);
    let maxRowBytes: number;
    const port: Parameters<typeof connectInProcess>[1] = {
      async answerCheckpoint(summary, decision, signal) {
        signal?.throwIfAborted();
        const reply = host.clientInstalledLocalSignEffectCheckpoint(lease,
          summary.checkpointId, summary.checkpointCid, decision === 'approved', Date.now());
        return requireHostOperationReply(reply);
      },
      async perform(operation, request, signal) {
        if (operation === 'connect') {
          const reply = host.clientInstalledLocalConnect(lease, request.connection.workspaceId ?? '', Date.now());
          const profile = JSON.parse(requireHostOperationReply(reply));
          maxRowBytes = profile.limits.maxRowWireBytes;
          return profile;
        }
        if (operation === 'submit-intent' || operation === 'submit-named-intent' || operation === 'restart-intent') {
          const pending = signal === undefined ? lifetime.signal : AbortSignal.any([signal, lifetime.signal]);
          const submit = async () => {
            const ports = requestPorts(pending);
            const reply = await host.clientInstalledLocalSubmit(lease, JSON.stringify(request), Date.now, pending,
              ports.engine, () => yieldTurn(pending), ports.site, ports.decide);
            return JSON.parse(requireHostOperationReply(reply));
          };
          return observeOperation?.('submit', undefined, submit) ?? submit();
        }
        if (operation === 'check') {
          signal?.throwIfAborted();
          const reply = host.clientInstalledLocalCheck(lease, request);
          signal?.throwIfAborted();
          return requireHostOperationReply(reply);
        }
        if (operation === 'resources' || operation === 'resource-inspect' || operation === 'resource-peek') {
          const pending = signal === undefined ? lifetime.signal : AbortSignal.any([signal, lifetime.signal]);
          return discoverSite(operation, {...request, signal: pending},
            host.clientInstalledLocalResourceDiscovery(lease));
        }
        if (operation === 'plan' || operation === 'static-explanation') {
          signal?.throwIfAborted();
          const reply = host.clientInstalledLocalStaticPlan(
            lease, request, operation === 'static-explanation');
          signal?.throwIfAborted();
          return JSON.parse(requireHostOperationReply(reply));
        }
        if ((operation === 'lookup-request' || operation === 'cancel-request') && 'requestId' in request) {
          signal?.throwIfAborted();
          const reply = operation === 'cancel-request'
            ? host.clientInstalledLocalCancelRequest(lease, request.requestId)
            : await host.clientInstalledLocalLookupRequest(lease, request.requestId, decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'lookup-submission') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalLookupSubmission(lease, JSON.stringify(request), Date.now, decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'attach') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalAttach(lease, JSON.stringify(request), decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'cancel' || operation === 'lookup-cancellation') {
          signal?.throwIfAborted();
          const reply = host.clientInstalledLocalCancellation(lease, JSON.stringify(request), operation === 'cancel');
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'status') {
          signal?.throwIfAborted();
          const read = async () => {
            const reply = await host.clientInstalledLocalStatus(lease, JSON.stringify(request), Date.now, decisionPort(signal));
            return JSON.parse(requireHostOperationReply(reply));
          };
          return observeOperation?.('read', undefined, read) ?? read();
        }
        if (operation === 'run-explanation' || operation === 'run-explanation-context') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalRunExplanation(lease, JSON.stringify(request),
            operation === 'run-explanation-context', decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'owner-observations') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalObserveOwners(lease, JSON.stringify(request), Date.now, decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'resume-run') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalResume(lease, JSON.stringify(request), Date.now,
            () => yieldImmediate(true), requestPorts());
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'inspect-run' || operation === 'run-plan' || operation === 'run-sample' || operation === 'lookup-control-operation') {
          signal?.throwIfAborted();
          const wire = JSON.stringify(request);
          const reply = operation === 'inspect-run' ? await host.clientInstalledLocalInspect(lease, wire, decisionPort(signal)) :
            operation === 'run-plan' ? await host.clientInstalledLocalRunPlan(lease, wire, decisionPort(signal)) :
            operation === 'run-sample' ? await host.clientInstalledLocalRunSample(lease, wire, decisionPort(signal)) :
            await host.clientInstalledLocalLookupControlOperation(lease, wire, decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'checkpoints' && 'after' in request && 'limit' in request) {
          signal?.throwIfAborted();
          const reply = host.clientInstalledLocalCheckpoints(lease, request.after, request.limit,
            request.checkpointId ?? '', Date.now());
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'checkpoint-review' && 'checkpointCid' in request && 'maxBytes' in request) {
          signal?.throwIfAborted();
          const reply = host.clientInstalledLocalCheckpointReview(lease, request.checkpointCid, request.maxBytes,
            Date.now());
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'resolve' && 'items' in request) {
          signal?.throwIfAborted();
          const answer = async () => {
            const reply = host.clientInstalledLocalResolve(lease, request.items, Date.now,
              () => yieldImmediate(true), requestPorts());
            return JSON.parse(requireHostOperationReply(reply));
          };
          return Array.isArray(request.items) && request.items.length === 1 && observeOperation !== undefined
            ? observeOperation('resolve', undefined, answer)
            : answer();
        }
        if (operation === 'reconcile') {
          signal?.throwIfAborted();
          const pending = signal === undefined ? lifetime.signal : AbortSignal.any([signal, lifetime.signal]);
          const reply = await host.clientInstalledLocalReconcile(lease, JSON.stringify(request), Date.now, yieldTurn,
            requestPorts(pending));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'wait') {
          const pending = signal === undefined ? lifetime.signal : AbortSignal.any([signal, lifetime.signal]);
          const read = async () => {
            const reply = await host.clientInstalledLocalWait(lease, JSON.stringify(request), Date.now,
              () => pending.aborted ? pending.reason?.name ?? 'AbortError' : '',
              milliseconds => sleep(milliseconds, true, {signal: pending}).catch(() => false), decisionPort(pending));
            return JSON.parse(requireHostOperationReply(reply));
          };
          return observeOperation?.('read', undefined, read) ?? read();
        }
        if (operation === 'read') {
          return authorizedLocalResultFrames(async (input, sink, deliverySignal) => {
            const reply = await host.clientInstalledLocalRead(lease, JSON.stringify(input),
              async bytes => {
                try { await sink.write(bytes); return true; } catch { return false; }
              },
              async () => {
                try { await sink.finish(); return true; } catch { return false; }
              },
              Date.now, deliverySignal ?? lifetime.signal, decisionPort(deliverySignal));
            requireHostOperationReply(reply);
          }, request, signal, {maxRowBytes});
        }
        if (operation === 'delivery-attempt') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalDeliveryAttempt(lease, JSON.stringify(request), Date.now, decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'result-describe') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalDescribeResult(lease, JSON.stringify(request), Date.now, decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        throw new ClientError('ClientExecutionProfileUnsupported');
      },
      seal() {
        host.clientSealInstalledLocalSdk(lease);
        lifetime.abort();
      },
      async close() {
        requireHostOperationReply(await host.clientCloseInstalledLocalSdk(lease));
      },
    };
    try {
      return await connectInProcess(connectionOptions, port);
    } catch (cause) {
      port.seal?.();
      await port.close?.();
      throw cause;
    }
  }
  return Object.freeze({connect,
    async close() {await closeHost();}});
}

export async function openSharedLocalHost(options: Options) {
  const {connect, close} = await openInstalledLocalHost(options, false);
  return Object.freeze({connect, close});
}

export function openSharedProjectPublication(options: Options, beforeInstall: () => void) {
  return openInstalledLocalHost(options, false, beforeInstall);
}

export async function connectSharedLocal(options: Options) {
  const host = await openInstalledLocalHost(options, true);
  return host.connect();
}
