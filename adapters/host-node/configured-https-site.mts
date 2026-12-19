import {sourceAliasPublication, sourceAliasPublicationOriginal} from './source-alias-publication.mjs';
import {closeInstalledAccountConstruction, completeInstalledSourceInitialization,
  createInstalledHostServices, retireInstalledSourceInitialization} from './installed-host-services.mjs';
import {readInstalledSourceEnvironment} from './installed-funded-environment.mjs';
import {loadInstalledSource} from './installed-source.mjs';

type Load = Parameters<typeof loadInstalledSource>[1];
export type ConfiguredHttpsSiteRuntime = Load['moon'] &
  Parameters<typeof createInstalledHostServices>[0]['moon'] & Parameters<typeof sourceAliasPublication>[0];
export type ConfiguredHttpsSitePorts = Pick<Load, 'resolveSecret' | 'runtimeUrl' | 'connectorTable'>;
export type ConfiguredHttpsSiteMaterial = Readonly<{
  input: Readonly<{profile: string; site_file: string; site: Uint8Array; principal: string}>;
  capacity: unknown;
  root: string;
  base_environment_wire: string;
  environment_cid: string;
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
      if (loaded === undefined || loaded.evidenceCid !== original.environment_cid) {
        throw new Error('ForeignInstalledEnvironmentOriginal');
      }
      const environment = readInstalledSourceEnvironment(services, runtime, loaded);
      const publication = sourceAliasPublication(runtime, environment.admitted, source.queryAliases);
      const checked = sourceAliasPublicationOriginal(runtime, environment.admitted, publication);
      completeInstalledSourceInitialization(services, input, checked?.preparedEnvironment, environment.wire, environment);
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
