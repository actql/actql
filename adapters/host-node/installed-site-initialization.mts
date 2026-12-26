import {prepareInstalledHostObserver} from './installed-host-observation.mjs';
import {ClientError} from '@actql/sdk';
import type {HostDecider, HostDecisionView} from '../../packages/local-node/index.js';
import type {HostObservationConnection} from '../../packages/local-node/observation.js';

import type {ResourceDiscoveryRequest} from './client-http.mjs';
import type {initializeAdoptedPlacedFileSite, OpenBundleJournal} from './outbound-site-gateway.mjs';
import type {remoteSiteControl} from '../host-common/remote-site-control.mjs';

type SourceTransport = typeof import('./installed-source-http-transport.mjs');
type SourceHttp = ReturnType<SourceTransport['bindInstalledSourceHttp']>;
type ModelHttp = typeof import('./original-model-http-transport.mjs').prepareInstalledModelHttp;

// Lend the callback and its original cancellation signal to the installed Host.
export function bindHostDecision(decide: HostDecider, signal: AbortSignal) {
  return Object.freeze({
    cancelled: () => signal.aborted,
    invoke: (view: HostDecisionView) => decide(view, {signal}),
  });
}

export type InstalledSiteCredentials = Readonly<{
  resolveSecret?: unknown;
  resolveEffectSecret?: unknown;
}>;

type DiscoveryRequest<Operation extends ResourceDiscoveryRequest['operation']> =
  Omit<Extract<ResourceDiscoveryRequest, {operation: Operation}>['request'], 'principalId'>;
type DiscoveryReply = Readonly<{ok: true; value: unknown}> |
  Readonly<{ok: false; code: string; violation?: string}>;
type ResourceDiscoveryAuthority = Readonly<{
  peek(request: DiscoveryRequest<'resource-peek'>): Promise<DiscoveryReply>;
  list(request: DiscoveryRequest<'resources'>): DiscoveryReply;
  inspect(request: DiscoveryRequest<'resource-inspect'>): DiscoveryReply;
}>;
export type ResourceDiscoveryAdmission = Readonly<{$tag: 1; _0: ResourceDiscoveryAuthority}> |
  Readonly<{$tag: 0; _0: string}>;

async function discoverInstalledSite(operation: ResourceDiscoveryRequest['operation'], request: object,
  admission: ResourceDiscoveryAdmission, lifetime: AbortSignal, pending: Set<Promise<unknown>>) {
  if (admission.$tag === 0) throw new ClientError(admission._0);
  const {list, inspect, peek} = admission._0;
  const original = request as {signal?: AbortSignal};
  const signal = original.signal === undefined ? lifetime : AbortSignal.any([lifetime, original.signal]);
  try {
    signal.throwIfAborted();
    const input = {...request, signal};
    let selected: DiscoveryReply | Promise<DiscoveryReply>;
    switch (operation) {
      case 'resources': selected = list(input as DiscoveryRequest<'resources'>); break;
      case 'resource-inspect': selected = inspect(input as DiscoveryRequest<'resource-inspect'>); break;
      case 'resource-peek': selected = peek(input as DiscoveryRequest<'resource-peek'>); break;
    }
    const result = Promise.resolve(selected).then(reply => {
      if (reply.ok) return reply.value;
      const {code, violation} = reply;
      throw Object.assign(new Error(code), {code,
        ...(violation === undefined ? {} : {violation: Object.freeze(JSON.parse(violation))})});
    });
    pending.add(result);
    try {
      const reply = await result;
      signal.throwIfAborted();
      return reply;
    } finally {pending.delete(result);}
  } catch (cause) {
    if (cause instanceof ClientError) throw cause;
    if (cause instanceof Error && 'code' in cause && typeof cause.code === 'string') {
      throw new ClientError(cause.code, {cause});
    }
    throw cause;
  }
}

export type InstalledSiteAbi = Readonly<{
  clientInitializeInstalledLocalPorts(original: unknown, loadedHostComponentCid: string,
    close: () => Promise<boolean>, observe: () => Promise<ReturnType<typeof prepareInstalledHostObserver>>,
    prepareModelHttp: ModelHttp, initializeFileSite: () => Promise<boolean>, prepareSourceHttp: SourceHttp['prepare'],
    resolveSourceSecret: SourceHttp['resolve'],
    runSourceCredentialCommand: SourceTransport['runInstalledSourceCredentialCommand'] | undefined,
    decodeSourceBody: SourceTransport['decodeInstalledSourceGzip']):
    Promise<Readonly<{$tag: 1; _0: boolean}> |
      Readonly<{$tag: 0; _0: Readonly<{code: string; cause?: string}>}>>;
}> & InstalledFileSiteAbi;

export type InstalledFileSiteAbi = Parameters<typeof initializeAdoptedPlacedFileSite<unknown>>[0] &
  Parameters<typeof remoteSiteControl>[0];

type InstalledFileSiteStartup = Readonly<{componentCid?: string; openBundleJournal: OpenBundleJournal}>;

async function initializeInstalledFileSite(
  abi: InstalledFileSiteAbi, original: unknown, openBundleJournal: OpenBundleJournal,
) {
  const {initializeAdoptedPlacedFileSite} = await import('./outbound-site-gateway.mjs');
  try {
    await initializeAdoptedPlacedFileSite(abi, original, async () => {
      const {remoteSiteControl} = await import('../host-common/remote-site-control.mjs');
      return {control: remoteSiteControl(abi)};
    }, {
      // Direct Transfer is owned by the installed gateway.
      prepare: () => ({}),
      close: () => true,
    }, openBundleJournal);
  } catch (cause) {
    throw new ClientError('LocalHostOpeningUnavailable', {cause});
  }
}

export async function initializeInstalledSite(abi: InstalledSiteAbi, original: unknown,
  observe: unknown, prepareModelHttp: ModelHttp, ports?: InstalledSiteCredentials,
  observation?: HostObservationConnection, fileSite?: InstalledFileSiteStartup) {
  let observer: ReturnType<typeof prepareInstalledHostObserver>;
  let failure: {cause: unknown} | undefined;
  let sourceFiles: ReturnType<SourceTransport['createInstalledSourcePhysicalFiles']> | undefined;
  let sourceHttp: SourceHttp | undefined;
  let decodeSourceGzip: SourceTransport['decodeInstalledSourceGzip'] | undefined;
  const discoveryLifetime = new AbortController();
  const discoveryReads = new Set<Promise<unknown>>();
  const loadSourcePhysical = async () => {
    const transport = await import('./installed-source-http-transport.mjs');
    decodeSourceGzip = transport.decodeInstalledSourceGzip;
    const files = sourceFiles ??= transport.createInstalledSourcePhysicalFiles();
    return sourceHttp ??= transport.bindInstalledSourceHttp(files, ports?.resolveSecret);
  };
  const initialized = await abi.clientInitializeInstalledLocalPorts(original, fileSite?.componentCid ?? '',
    async () => {
      discoveryLifetime.abort();
      await Promise.allSettled(discoveryReads);
      await sourceFiles?.close();
      return true;
    }, async () => observer = prepareInstalledHostObserver(observe, observation), prepareModelHttp,
    async () => {
      if (fileSite === undefined) return true;
      try {
        await initializeInstalledFileSite(abi, original, fileSite.openBundleJournal);
        return true;
      } catch (cause) {
        failure = {cause};
        return false;
      }
    }, async (...args) => (await loadSourcePhysical()).prepare(...args),
    async (...args) => (await loadSourcePhysical()).resolve(...args),
    typeof ports?.resolveSecret === 'function' ? undefined : async (...args) => {
      const {runInstalledSourceCredentialCommand} = await import('./installed-source-http-transport.mjs');
      return runInstalledSourceCredentialCommand(...args);
    }, (body, limit) => decodeSourceGzip?.(body, limit) ?? {kind: 'invalid'});
  if (failure !== undefined) throw failure.cause;
  if (initialized.$tag === 0) {
    const {code, cause} = initialized._0;
    throw Object.assign(new Error(code, cause === undefined ? undefined : {cause}), {code});
  }
  const createHttp = initialized._0
    ? (await import('./installed-effect-http-transport.mjs')).bindInstalledCreateHttp
    : undefined;
  const request = (signal?: AbortSignal) => {
    if (createHttp === undefined) return undefined;
    const stop = new AbortController();
    const pending = signal === undefined ? stop.signal : AbortSignal.any([signal, stop.signal]);
    return {...createHttp(pending, ports?.resolveEffectSecret ?? ports?.resolveSecret),
      abort() {queueMicrotask(() => stop.abort());}};
  };
  const discover = (operation: ResourceDiscoveryRequest['operation'], request: object, admission: ResourceDiscoveryAdmission) =>
    discoverInstalledSite(operation, request, admission, discoveryLifetime.signal, discoveryReads);
  return {request, discover,
    observeOperation: observer !== undefined && 'observeOperation' in observer ? observer.observeOperation : undefined};
}
