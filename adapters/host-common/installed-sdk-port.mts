import {ClientError} from '@actql/sdk';
import {connectInProcess} from '@actql/sdk/host-port';
import {markUnadmittedLocalSubmission} from '../../packages/sdk/internal/private-source-preparation.mjs';
import {clientErrorHttpStatus, type WireResolveItem} from '@actql/client-wire';
import {retainInstalledHostInitializationFailure, retainInstalledRuntimeOpening,
  type InstalledRuntimeOpening} from '../host-node/installed-host-cleanup.mjs';
import {requireInstalledHostOperation} from './runtime-result.mjs';

type InstalledEngineLoader = import('../host-node/configured-https-host.mjs').InstalledEngineLoader;
type InstalledSite = typeof import('../host-node/installed-site-initialization.mjs');
type SiteInitialization = Awaited<ReturnType<InstalledSite['initializeInstalledSite']>>;
type NodeSiteRequest = NonNullable<ReturnType<SiteInitialization['request']>>;
type SiteRequest = Readonly<{
  effectHttpSizing: NodeSiteRequest['effectHttpSizing'];
  prepareAdoptedCreateHttp(request: Parameters<NodeSiteRequest['prepareAdoptedCreateHttp']>[0]):
    Promise<{invoke(): Promise<unknown>; cleanup(): Promise<boolean>}>;
  abort(): void;
}>;
type CheckpointPorts = {
  site: SiteRequest | undefined;
  engine: InstalledEngineLoader;
  decide: ReturnType<InstalledSite['bindHostDecision']> | undefined;
};
type MoonResult<T, Issue = unknown> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: Issue}>;
type OperationIssue = Readonly<{_0: string; _1: unknown}>;

export type InstalledSdkOperations = {
  clientCloseInstalledLocalRuntime(host: unknown): Promise<MoonResult<unknown>>;
  clientAcquireInstalledLocalSdk(host: unknown, ownsRuntime: boolean): MoonResult<unknown, OperationIssue>;
  clientSealInstalledLocalSdk(lease: unknown): void;
  clientInstalledLocalConnect(lease: unknown, workspace: string, now: number): MoonResult<string, OperationIssue>;
  clientInstalledLocalCheck(lease: unknown, request: unknown): MoonResult<unknown, string>;
  clientInstalledLocalResourceDiscovery(lease: unknown): import(
    '../host-node/installed-site-initialization.mjs').ResourceDiscoveryAdmission;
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

function requireHostOperationReply<T>(reply: MoonResult<T, string | OperationIssue>): T {
  return requireInstalledHostOperation(reply, (code, cause) =>
    new ClientError(code, {cause, status: clientErrorHttpStatus(code)}));
}

export type InstalledSdkPorts = Readonly<{
  afterHostClose?: (() => void) | undefined;
  engine: (signal?: AbortSignal) => InstalledEngineLoader;
  requestSite: (signal?: AbortSignal) => SiteRequest | undefined;
  discoverSite: SiteInitialization['discover'];
  observeOperation: SiteInitialization['observeOperation'];
  decision: ((signal: AbortSignal) => ReturnType<InstalledSite['bindHostDecision']>) | undefined;
  authorizedLocalResultFrames: typeof import('../host-node/in-process-result.mjs').authorizedLocalResultFrames;
  yieldTurn: (signal?: AbortSignal) => Promise<boolean>;
  delay: (milliseconds: number, signal: AbortSignal) => Promise<boolean>;
  now: () => number;
}>;

// A timeout-backed composite can outlive the connection. Do not capture
// the closing client's stack in its abort reason.
const connectionClosed = Object.freeze(new DOMException('This operation was aborted', 'AbortError'));

// One SDK connection owns one lease. Host-owned work after a committed
// resolution must be able to finish after the requesting client disconnects.
function installedSdkConnector(host: InstalledSdkOperations, original: unknown,
  ownedByClient: boolean, connectionOptions: Parameters<typeof connectInProcess>[0], ports: InstalledSdkPorts) {
  const {requestSite, discoverSite, observeOperation, decision, authorizedLocalResultFrames, now} = ports;
  async function connect(...options: []) {
    if (options.length !== 0) throw new ClientError('InvalidConnectionOptions');
    const lease = requireHostOperationReply(host.clientAcquireInstalledLocalSdk(original, ownedByClient));
    const lifetime = new AbortController();
    const decisionPort = (signal?: AbortSignal) => decision?.(
      signal === undefined || signal === lifetime.signal ? lifetime.signal :
        AbortSignal.any([signal, lifetime.signal]));
    // Submit and reconcile pass their caller signals. A committed resolution
    // hands the Site and engine to Host-owned work with its own stop port.
    const requestPorts = (signal?: AbortSignal): CheckpointPorts => ({
      site: requestSite(signal),
      engine: ports.engine(signal),
      decide: decisionPort(signal),
    });
    const yieldTurn = (signal = lifetime.signal) => ports.yieldTurn(signal);
    let maxRowBytes: number;
    const port: Parameters<typeof connectInProcess>[1] = {
      async answerCheckpoint(summary, decision, signal) {
        signal?.throwIfAborted();
        const reply = host.clientInstalledLocalSignEffectCheckpoint(lease,
          summary.checkpointId, summary.checkpointCid, decision === 'approved', now());
        // Only this pre-sign refusal has a confirmed Host decision. Do not
        // infer the tuple from a Reviewer error or a failed resolve exchange.
        if (reply.$tag === 0 && reply._0 === 'CheckpointHostSignDenied') {
          const code = 'ExecutionAuthorizationDenied';
          throw new ClientError(code, {status: clientErrorHttpStatus(code),
            authorization: Object.freeze({action: 'deny', reason: 'explicit',
              tuple: Object.freeze({operation: 'sign'})})});
        }
        return requireHostOperationReply(reply);
      },
      async perform(operation, request, signal) {
        if (operation === 'connect') {
          const reply = host.clientInstalledLocalConnect(lease, request.connection.workspaceId ?? '', now());
          const profile = JSON.parse(requireHostOperationReply(reply));
          maxRowBytes = profile.limits.maxRowWireBytes;
          return profile;
        }
        if (operation === 'submit-intent' || operation === 'submit-named-intent' || operation === 'restart-intent') {
          const pending = signal === undefined ? lifetime.signal : AbortSignal.any([signal, lifetime.signal]);
          const submit = async () => {
            const dispatch = requestPorts(pending);
            const reply = await host.clientInstalledLocalSubmit(lease, JSON.stringify(request), now, pending,
              dispatch.engine, () => yieldTurn(pending), dispatch.site, dispatch.decide);
            if (reply.$tag === 0 && reply._0._0 === 'SubmissionNotSent') {
              const {_0: code, _1: cause} = reply._0;
              throw markUnadmittedLocalSubmission(request,
                new ClientError(code, {cause, status: clientErrorHttpStatus(code)}));
            }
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
          const reply = await host.clientInstalledLocalLookupSubmission(lease, JSON.stringify(request), now, decisionPort(signal));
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
            const reply = await host.clientInstalledLocalStatus(lease, JSON.stringify(request), now, decisionPort(signal));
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
          const reply = await host.clientInstalledLocalObserveOwners(lease, JSON.stringify(request), now, decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'resume-run') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalResume(lease, JSON.stringify(request), now,
            () => ports.yieldTurn(), requestPorts());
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
            request.checkpointId ?? '', now());
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'checkpoint-review' && 'checkpointCid' in request && 'maxBytes' in request) {
          signal?.throwIfAborted();
          const reply = host.clientInstalledLocalCheckpointReview(lease, request.checkpointCid, request.maxBytes,
            now());
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'resolve' && 'items' in request) {
          signal?.throwIfAborted();
          const answer = async () => {
            const reply = host.clientInstalledLocalResolve(lease, request.items, now,
              () => ports.yieldTurn(), requestPorts());
            return JSON.parse(requireHostOperationReply(reply));
          };
          return Array.isArray(request.items) && request.items.length === 1 && observeOperation !== undefined
            ? observeOperation('resolve', undefined, answer)
            : answer();
        }
        if (operation === 'reconcile') {
          signal?.throwIfAborted();
          const pending = signal === undefined ? lifetime.signal : AbortSignal.any([signal, lifetime.signal]);
          const reply = await host.clientInstalledLocalReconcile(lease, JSON.stringify(request), now, yieldTurn,
            requestPorts(pending));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'wait') {
          const pending = signal === undefined ? lifetime.signal : AbortSignal.any([signal, lifetime.signal]);
          const read = async () => {
            const reply = await host.clientInstalledLocalWait(lease, JSON.stringify(request), now,
              () => pending.aborted ? pending.reason?.name ?? 'AbortError' : '',
              milliseconds => ports.delay(milliseconds, pending), decisionPort(pending));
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
              now, deliverySignal ?? lifetime.signal, decisionPort(deliverySignal));
            requireHostOperationReply(reply);
          }, request, signal, {maxRowBytes});
        }
        if (operation === 'delivery-attempt') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalDeliveryAttempt(lease, JSON.stringify(request), now, decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        if (operation === 'result-describe') {
          signal?.throwIfAborted();
          const reply = await host.clientInstalledLocalDescribeResult(lease, JSON.stringify(request), now, decisionPort(signal));
          return JSON.parse(requireHostOperationReply(reply));
        }
        throw new ClientError('ClientExecutionProfileUnsupported');
      },
      seal() {
        host.clientSealInstalledLocalSdk(lease);
        lifetime.abort(connectionClosed);
      },
      async close() {
        requireHostOperationReply(await host.clientCloseInstalledLocalSdk(lease));
        if (ownedByClient) ports.afterHostClose?.();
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
  return connect;
}

// Opening and initialization can each leave the original runtime in custody.
// Return the same cleanup handle to either runtime's caller on failure.
export async function openInstalledSdkHost(host: InstalledSdkOperations, opened: InstalledRuntimeOpening<unknown>,
  ownedByClient: boolean, initialize: (original: unknown) => Promise<{
    connectionOptions: Parameters<typeof connectInProcess>[0];
    ports: InstalledSdkPorts;
  }>) {
  const {original, close} = await retainInstalledRuntimeOpening(opened,
    owner => host.clientCloseInstalledLocalRuntime(owner),
    (code, cause) => new ClientError(code, {cause}));
  try {
    const {connectionOptions, ports} = await initialize(original);
    const connect = installedSdkConnector(host, original, ownedByClient, connectionOptions, ports);
    return Object.freeze({connect, async close() {await close(); ports.afterHostClose?.();}});
  } catch (error) {
    const failure = await retainInstalledHostInitializationFailure(error, {initialControl: {close}});
    throw failure.cleanupPending ? failure : error;
  }
}
