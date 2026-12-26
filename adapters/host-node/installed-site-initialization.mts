import {installedConnectors} from '../connectors-builtin/installations.generated.mjs';
import {prepareInstalledHostObserver} from './installed-host-observation.mjs';
import {ClientError} from '@actql/sdk';
import {checked} from '../host-common/runtime-result.mjs';
import type {HostObservationConnection} from '../../packages/local-node/observation.js';

import type {configuredHttpsSite, ConfiguredHttpsRuntimeIo, ConfiguredHttpsRuntimeReadFailure,
  ConfiguredHttpsSiteMaterial, ConfiguredHttpsSitePorts, ConfiguredHttpsSiteRuntime} from './configured-https-site.mjs';
import type {ResourceDiscoveryRequest} from './in-process-client.mjs';
import type {initializeAdoptedPlacedFileSite, OpenBundleJournal} from './outbound-site-gateway.mjs';
import type {remoteSiteControl} from '../host-common/remote-site-control.mjs';

type SourceTransport = typeof import('./installed-source-http-transport.mjs');
type SourceHttp = ReturnType<SourceTransport['bindInstalledSourceHttp']>;
type ModelHttp = typeof import('./original-model-http-transport.mjs').prepareInstalledModelHttp;

const sourceProfiles = installedConnectors.flatMap(({source, registration}) =>
  source === undefined || registration === undefined ? [] : [{profile_version: source.profileVersion, registration}]);

export type ResourceDiscoveryPeek = (request: Extract<ResourceDiscoveryRequest,
  {operation: 'resource-peek'}>['request']) => Promise<Readonly<{ok: true; value: unknown}> |
    Readonly<{ok: false; code: string; violation?: string}>>;

type ResourceDiscoveryAuthority = Readonly<{principal: string;
  peek: ResourceDiscoveryPeek;
  select(connection: string, members: readonly (string | undefined)[]): number;
  visible(connection: string, resource: string):
    Readonly<{$tag: 1; _0: boolean}> | Readonly<{$tag: 0; _0: string}>}>;
export type ResourceDiscoveryAdmission = Readonly<{$tag: 1; _0: ResourceDiscoveryAuthority}> |
  Readonly<{$tag: 0; _0: string}>;

async function discoverInstalledSite(site: ReturnType<typeof configuredHttpsSite> | undefined,
  operation: ResourceDiscoveryRequest['operation'], request: object, admission: ResourceDiscoveryAdmission,
  lifetime: AbortSignal, pending: Set<Promise<unknown>>) {
  if (admission.$tag === 0) throw new ClientError(admission._0);
  const {principal, visible, select, peek} = admission._0;
  const original = request as {signal?: AbortSignal};
  const signal = original.signal === undefined ? lifetime : AbortSignal.any([lifetime, original.signal]);
  const input = {operation, request: {...request, principalId: principal, signal}} as ResourceDiscoveryRequest;
  try {
    signal.throwIfAborted();
    let result: Promise<unknown>;
    if (input.operation === 'resource-peek') {
      result = peek(input.request).then(reply => {
        if (reply.ok) return reply.value;
        const {code, violation} = reply;
        throw Object.assign(new Error(code), {code,
          ...(violation === undefined ? {} : {violation: Object.freeze(JSON.parse(violation))})});
      });
    } else {
      if (site === undefined) throw new ClientError('ClientOperationUnavailable');
      result = site.discover(input, select, (connection, resource) => {
        const decision = visible(connection, resource);
        if (decision.$tag === 0) throw new ClientError(decision._0);
        return decision._0;
      });
    }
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
  clientInitializeInstalledLocalPorts(original: unknown, loadedHostComponentCid: string, window: bigint,
    borrowSourceCatalog: () => readonly Readonly<{profile_version: string; registration: string}>[],
    readRuntime: (io: ConfiguredHttpsRuntimeIo) => Promise<Readonly<{
      cid: string; returned: boolean; recover(): Promise<boolean>;
    }>>, construct: (input: ConfiguredHttpsSiteMaterial, runtimeIdentity: string) => Promise<boolean>,
    close: () => Promise<boolean>, observe: () => Promise<ReturnType<typeof prepareInstalledHostObserver>>,
    prepareModelHttp: ModelHttp, initializeFileSite: () => Promise<boolean>, prepareSourceHttp: SourceHttp['prepare'],
    resolveSourceSecret: SourceHttp['resolve'],
    runSourceCredentialCommand: SourceTransport['runInstalledSourceCredentialCommand'] | undefined,
    decodeSourceBody: SourceTransport['decodeInstalledSourceGzip']):
    Promise<Readonly<{$tag: 1; _0: boolean}> | Readonly<{$tag: 0; _0: string}>>;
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
  runtime: () => Promise<ConfiguredHttpsSiteRuntime>, observe: unknown, prepareModelHttp: ModelHttp,
  ports?: ConfiguredHttpsSitePorts, observation?: HostObservationConnection, fileSite?: InstalledFileSiteStartup) {
  let site: ReturnType<typeof configuredHttpsSite> | undefined;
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
  const openTransport = async () => {
    const [physical, loaded] = await Promise.all([import('./configured-https-site.mjs'), runtime()]);
    return physical.configuredHttpsSite(loaded, ports);
  };
  const {installedConfigurationChunkBytes, installedRuntimeBundleCid} = await import('./source-profile-json.mjs');
  const initialized = await abi.clientInitializeInstalledLocalPorts(original, fileSite?.componentCid ?? '',
    BigInt(installedConfigurationChunkBytes),
    () => sourceProfiles,
    async io => {
      try {
        if (ports?.runtimeUrl === undefined) throw new Error('InstalledRuntimeIdentityUnavailable');
        const cid = await installedRuntimeBundleCid(ports.runtimeUrl, {io: Object.freeze({
          begin: (bytes: bigint) => checked(io.begin(bytes)),
          charge: (operation: unknown, bytes: bigint) => {checked(io.charge(operation, bytes));},
          uncertain: (operation: unknown) => {checked(io.uncertain(operation));},
          finish: (operation: unknown) => {checked(io.finish(operation));},
        })});
        return {cid, returned: true, recover: async () => true};
      } catch (cause) {
        failure = {cause};
        const pending = cause as ConfiguredHttpsRuntimeReadFailure | null | undefined;
        const cleanup = pending?.cleanupHandle;
        return {cid: '', returned: cleanup === undefined && pending?.cleanupPending !== true,
          recover: async () => cleanup !== undefined && !(await cleanup.retry()).pending};
      }
    }, async (input, runtimeIdentity) => {
      try {
        site = await openTransport();
        return await site.load(input, runtimeIdentity);
      }
      catch (cause) {failure = {cause}; return false;}
    }, async () => {
      discoveryLifetime.abort();
      await Promise.allSettled(discoveryReads);
      await sourceFiles?.close();
      await site?.close();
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
    throw Object.assign(new Error(initialized._0), {code: initialized._0});
  }
  const createHttp = initialized._0
    ? (await import('./installed-effect-http-transport.mjs')).bindInstalledCreateHttp
    : undefined;
  const request = (signal?: AbortSignal) => {
    if (createHttp === undefined) return undefined;
    const stop = new AbortController();
    const pending = signal === undefined ? stop.signal : AbortSignal.any([signal, stop.signal]);
    return {...site?.request(pending), ...createHttp(pending, ports?.resolveEffectSecret ?? ports?.resolveSecret),
      abort() {queueMicrotask(() => stop.abort());}};
  };
  const discover = (operation: ResourceDiscoveryRequest['operation'], request: object, admission: ResourceDiscoveryAdmission) =>
    discoverInstalledSite(site, operation, request, admission, discoveryLifetime.signal, discoveryReads);
  return {request, discover,
    observeOperation: observer !== undefined && 'observeOperation' in observer ? observer.observeOperation : undefined};
}
