import {acquisitionOutcome} from '../host-common/acquisition-outcome.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {closeInstalledAccountConstruction, completeInstalledSourceInitialization,
  createInstalledHostServices, retireInstalledSourceInitialization} from './installed-host-services.mjs';
import {readInstalledSourceEnvironment} from './installed-funded-environment.mjs';
import {loadInstalledSource} from './installed-source.mjs';
import type {createInstalledRowSource} from './installed-row-source.mjs';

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
type SiteAdapter = Pick<Awaited<ReturnType<typeof createInstalledRowSource>>,
  'managedEffectPlanSelection' | 'openPhysicalCapture'>;
type Source = Awaited<ReturnType<typeof loadInstalledSource>> & Partial<SiteAdapter>;
type Occurrence = Readonly<{stage: number; input: number; task: number; computeTask: number}>;
type Recovery = {close(): unknown; cleanup(): unknown; cleanupPending(): boolean};

function closeAfterFailure(recovery: Recovery) {
  let pending = false;
  let returned = false;
  return () => {
    if (returned) return true;
    if (pending) return false;
    pending = true;
    Promise.resolve().then(async () => {
      await recovery.close();
      returned = await recovery.cleanup() !== false && recovery.cleanupPending() === false;
    }).catch(() => {}).finally(() => {pending = false;});
    return false;
  };
}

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
    request(signal: AbortSignal | undefined) {
      return {
        describe(ref: string) {
          if (!source?.admitsSource(ref)) return undefined;
          const profile = source.managedEffectPlanSelection?.(undefined, ref);
          if (profile === undefined) return undefined;
          return {declaration: profile.declaration, provider: profile.provider, input_limits: profile.inputLimits,
            transfer_bytes: profile.transferBytes, execution_bytes: profile.executionBytes};
        },
        async read(ref: string, preparedProgram: unknown, requestIdentity: unknown,
          occurrence: Occurrence, managedRun: unknown, ledger: unknown, current: () => boolean) {
          if (!source?.admitsSource(ref) || source.openPhysicalCapture === undefined) {
            return {capture: undefined, close: () => true, stopped: true};
          }
          try {
            const {capture, close} = await source.openPhysicalCapture({preparedProgram, requestIdentity,
              occurrence, managedRun, ledger, current, signal});
            return {capture, close: () => {try {close(); return true;} catch {return false;}}, stopped: false};
          } catch (cause) {
            const {outcome, recovery} = acquisitionOutcome(cause);
            if (outcome === 'not_started' || outcome === 'stopped') {
              return {capture: undefined, close: () => true, stopped: true};
            }
            return {capture: undefined, close: recovery === undefined ? () => false
              : closeAfterFailure(recovery as Recovery), stopped: false};
          }
        },
      };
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
