import {prepareLocalRunObserver} from '../host-common/diagnostic-observer.mjs';

import type {configuredHttpsSite, ConfiguredHttpsRuntimeIo, ConfiguredHttpsRuntimeReadFailure,
  ConfiguredHttpsSiteMaterial, ConfiguredHttpsSitePorts, ConfiguredHttpsSiteRuntime} from './configured-https-site.mjs';

type ModelHttp = typeof import('./original-model-http-transport.mjs').prepareInstalledModelHttp;

export type InstalledSiteAbi = Readonly<{
  clientInitializeInstalledLocalPorts(original: unknown, loadedHostComponentCid: string, window: bigint,
    readRuntime: (io: ConfiguredHttpsRuntimeIo) => Promise<Readonly<{
      cid: string; returned: boolean; recover(): Promise<boolean>;
    }>>, construct: (input: ConfiguredHttpsSiteMaterial, runtimeIdentity: string) => Promise<boolean>,
    close: () => Promise<boolean>, observe: () => ReturnType<typeof prepareLocalRunObserver>,
    prepareModelHttp: ModelHttp): Promise<Readonly<{$tag: 1; _0: boolean}> | Readonly<{$tag: 0; _0: string}>>;
}>;

export async function initializeInstalledSite(abi: InstalledSiteAbi, original: unknown,
  runtime: () => Promise<ConfiguredHttpsSiteRuntime>, observe: unknown, prepareModelHttp: ModelHttp,
  ports?: ConfiguredHttpsSitePorts, loadedHostComponentCid?: string) {
  let site: ReturnType<typeof configuredHttpsSite> | undefined;
  let failure: {cause: unknown} | undefined;
  const {installedConfigurationChunkBytes} = await import('./source-profile-json.mjs');
  const initialized = await abi.clientInitializeInstalledLocalPorts(original, loadedHostComponentCid ?? '',
    BigInt(installedConfigurationChunkBytes), async io => {
      try {
        const [physical, loaded] = await Promise.all([import('./configured-https-site.mjs'), runtime()]);
        site = physical.configuredHttpsSite(loaded, ports);
        return {cid: await site.readRuntimeIdentity(io), returned: true, recover: async () => true};
      } catch (cause) {
        failure = {cause};
        const pending = cause as ConfiguredHttpsRuntimeReadFailure | null | undefined;
        const cleanup = pending?.cleanupHandle;
        return {cid: '', returned: cleanup === undefined && pending?.cleanupPending !== true,
          recover: async () => cleanup !== undefined && !(await cleanup.retry()).pending};
      }
    }, async (input, runtimeIdentity) => {
      try {return await site!.load(input, runtimeIdentity);}
      catch (cause) {failure = {cause}; return false;}
    }, async () => {
      await site?.close();
      return true;
    }, () => prepareLocalRunObserver(observe), prepareModelHttp);
  if (failure !== undefined) throw failure.cause;
  if (initialized.$tag === 0) {
    throw Object.assign(new Error(initialized._0), {code: initialized._0});
  }
  return initialized._0 ? site : undefined;
}
