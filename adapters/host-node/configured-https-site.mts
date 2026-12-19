import {checked} from '../host-common/runtime-result.mjs';
import {closeInstalledAccountConstruction, completeInstalledSourceInitialization,
  createInstalledHostServices, retireInstalledSourceInitialization} from './installed-host-services.mjs';
import {readInstalledSourceEnvironment} from './installed-funded-environment.mjs';
import {loadInstalledSource} from './installed-source.mjs';

type Load = Parameters<typeof loadInstalledSource>[1];
export type ConfiguredHttpsSiteRuntime = Load['moon'] &
  Parameters<typeof createInstalledHostServices>[0]['moon'];
export type ConfiguredHttpsSitePorts = Pick<Load, 'resolveSecret' | 'runtimeUrl' | 'connectorTable'>;
export type ConfiguredHttpsSiteMaterial = Readonly<{
  input: Readonly<{profile: string; site_file: string; site: Uint8Array; principal: string}>;
  capacity: unknown;
  root: string;
  base_environment_wire: string;
  prepare_publication(environment: unknown): unknown;
}>;
type Source = Awaited<ReturnType<typeof loadInstalledSource>>;

export function configuredHttpsSite(runtime: ConfiguredHttpsSiteRuntime, ports?: ConfiguredHttpsSitePorts) {
  let services: ReturnType<typeof createInstalledHostServices> | undefined;
  let source: Source | undefined;
  let closing = false;
  const assertCurrent = (): undefined => {
    if (closing) throw new Error('InstalledSourceInitializationClosed');
    return undefined;
  };
  return {
    async load(original: ConfiguredHttpsSiteMaterial) {
      const {input, capacity, root, base_environment_wire: baseEnvironmentWire} = original;
      services = createInstalledHostServices({
        root, principalId: input.principal, moon: runtime, assertCurrent, accountCurrent: assertCurrent,
        sourceMaterial: {input, capacity},
      });
      source = await loadInstalledSource({
        profile: input.profile, siteFile: input.site_file, site: input.site, current: assertCurrent,
      }, {...ports, root, principalId: input.principal, moon: runtime, baseEnvironmentWire, installationServices: services});
      const loaded = source.environmentOriginal;
      if (loaded === undefined) throw new Error('ForeignInstalledEnvironmentOriginal');
      const environment = readInstalledSourceEnvironment(services, runtime, loaded);
      const publication = checked(original.prepare_publication(environment.admitted));
      completeInstalledSourceInitialization(services, input, publication, environment.wire, environment);
      return true;
    },
    async close() {
      if (source !== undefined) {
        await source.close();
        source = undefined;
      }
      if (services !== undefined) {
        if (await closeInstalledAccountConstruction(services) !== true ||
            retireInstalledSourceInitialization(services) !== true) {
          throw new Error('InstalledSourceInitializationCleanupPending');
        }
        services = undefined;
      }
      closing = true;
    },
  };
}
