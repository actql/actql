import {prepareInstalledHostObserver} from './installed-host-observation.mjs';
import {ClientError} from '@actql/sdk';
import type {HostDecider, HostDecisionView} from '../../packages/local-node/index.js';
import type {HostObservationConnection} from '../../packages/local-node/observation.js';

import {openInstalledResourceDiscovery} from '../host-common/installed-resource-discovery.mjs';
export type {ResourceDiscoveryAdmission} from '../host-common/installed-resource-discovery.mjs';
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

export type InstalledSiteInitialization<SourcePrepare, ModelPrepare> = Readonly<{
  clientInitializeInstalledLocalPorts(original: unknown, loadedHostComponentCid: string,
    close: () => Promise<boolean>, observe: () => Promise<ReturnType<typeof prepareInstalledHostObserver>>,
    prepareModelHttp: ModelPrepare, initializeFileSite: () => Promise<boolean>, prepareSourceHttp: SourcePrepare,
    resolveSourceSecret: SourceHttp['resolve'],
    runSourceCredentialCommand: SourceTransport['runInstalledSourceCredentialCommand'] | undefined,
    decodeSourceBody: SourceTransport['decodeInstalledSourceGzip']):
    Promise<Readonly<{$tag: 1; _0: boolean}> |
      Readonly<{$tag: 0; _0: Readonly<{code: string; cause?: string}>}>>;
}>;

export type InstalledSiteAbi = InstalledSiteInitialization<SourceHttp['prepare'], ModelHttp> & InstalledFileSiteAbi;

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
  const discovery = openInstalledResourceDiscovery();
  const loadSourcePhysical = async () => {
    const transport = await import('./installed-source-http-transport.mjs');
    decodeSourceGzip = transport.decodeInstalledSourceGzip;
    const files = sourceFiles ??= transport.createInstalledSourcePhysicalFiles();
    return sourceHttp ??= transport.bindInstalledSourceHttp(files, ports?.resolveSecret);
  };
  const initialized = await abi.clientInitializeInstalledLocalPorts(original, fileSite?.componentCid ?? '',
    async () => {
      await discovery.close();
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
  return {request, discover: discovery.discover,
    observeOperation: observer !== undefined && 'observeOperation' in observer ? observer.observeOperation : undefined};
}
