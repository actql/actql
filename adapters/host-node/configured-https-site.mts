import {acquisitionOutcome} from '../host-common/acquisition-outcome.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {closeInstalledAccountConstruction, completeInstalledSourceInitialization,
  createInstalledHostServices, retireInstalledSourceInitialization} from './installed-host-services.mjs';
import {readInstalledSourceEnvironment} from './installed-funded-environment.mjs';
import {loadInstalledSource} from './installed-source.mjs';
import {installedRuntimeBundleCid} from './source-profile-json.mjs';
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
  accept_cleanup(): void;
  prepare_publication(environment: unknown): unknown;
}>;
type SiteAdapter = Pick<Awaited<ReturnType<typeof createInstalledRowSource>>,
  'managedEffectPlanSelection' | 'openPhysicalCapture'>;
type Source = Awaited<ReturnType<typeof loadInstalledSource>> & Partial<SiteAdapter>;
export type ConfiguredHttpsRuntimeIo = Readonly<{
  begin(bytes: bigint): unknown;
  charge(operation: unknown, bytes: bigint): unknown;
  uncertain(operation: unknown): unknown;
  finish(operation: unknown): unknown;
}>;
export type ConfiguredHttpsRuntimeReadFailure = Readonly<{cleanupHandle?: Readonly<{
  retry(): Promise<Readonly<{pending: boolean}>>;
}>; cleanupPending?: boolean}>;

type Occurrence = Readonly<{stage: number; input: number; task: number; computeTask: number}>;
type Recovery = {close(): unknown; cleanup(): unknown; cleanupPending(): boolean};

export function configuredHttpsSite(runtime: ConfiguredHttpsSiteRuntime, ports?: ConfiguredHttpsSitePorts) {
  let services: ReturnType<typeof createInstalledHostServices> | undefined;
  let source: Source | undefined;
  let closing = false;
  const assertCurrent = (): undefined => {
    if (closing) throw new Error('InstalledSourceInitializationClosed');
    return undefined;
  };
  return {
    async readRuntimeIdentity(io: ConfiguredHttpsRuntimeIo) {
      if (ports?.runtimeUrl === undefined) throw new Error('InstalledRuntimeIdentityUnavailable');
      return installedRuntimeBundleCid(ports.runtimeUrl, {io: Object.freeze({
        begin: (bytes: bigint) => checked(io.begin(bytes)),
        charge: (operation: unknown, bytes: bigint) => {checked(io.charge(operation, bytes));},
        uncertain: (operation: unknown) => {checked(io.uncertain(operation));},
        finish: (operation: unknown) => {checked(io.finish(operation));},
      })});
    },
    async load(original: ConfiguredHttpsSiteMaterial, runtimeIdentity: string) {
      const {input, capacity, root, base_environment_wire: baseEnvironmentWire} = original;
      services = createInstalledHostServices({
        root, principalId: input.principal, moon: runtime, assertCurrent, accountCurrent: assertCurrent,
        sourceMaterial: {input, capacity},
      });
      original.accept_cleanup();
      source = await loadInstalledSource({
        profile: input.profile, siteFile: input.site_file, site: input.site, current: assertCurrent,
      }, {...ports, root, principalId: input.principal, moon: runtime, baseEnvironmentWire,
        installationServices: services, readRuntimeIdentity: async () => runtimeIdentity});
      const loaded = source.environmentOriginal;
      if (loaded === undefined) throw new Error('ForeignInstalledEnvironmentOriginal');
      const environment = readInstalledSourceEnvironment(services, runtime, loaded);
      const publication = checked(original.prepare_publication(environment.admitted));
      completeInstalledSourceInitialization(services, input, publication, environment.wire, environment);
      return true;
    },
    request(signal: AbortSignal | undefined) {
      const stop = new AbortController();
      const sourceSignal = signal === undefined ? stop.signal : AbortSignal.any([signal, stop.signal]);
      return {
        abort() {queueMicrotask(() => stop.abort());},
        describe(ref: string) {
          if (!source?.admitsSource(ref)) return undefined;
          const connection = source.sourceAccess?.connection;
          if (connection === undefined) return undefined;
          const profile = source.managedEffectPlanSelection?.(undefined, ref);
          if (profile === undefined) return undefined;
          return {connection, declaration: profile.declaration, provider: profile.provider,
            listing_report: profile.listingReport, input_limits: profile.inputLimits,
            transfer_bytes: profile.transferBytes, execution_bytes: profile.executionBytes};
        },
        async read(ref: string, preparedProgram: unknown, requestIdentity: unknown,
          occurrence: Occurrence, managedRun: unknown, ledger: unknown, current: () => boolean,
          sourceFacts: (original: unknown) => unknown) {
          if (!source?.admitsSource(ref) || source.openPhysicalCapture === undefined) {
            return {capture: undefined, close: () => true, stopped: true};
          }
          try {
            const {capture, close} = await source.openPhysicalCapture({preparedProgram, requestIdentity,
              occurrence, managedRun, ledger, current, sourceFacts, signal: sourceSignal});
            return {capture, close: () => {try {close(); return true;} catch {return false;}}, stopped: false};
          } catch (cause) {
            const {outcome, recovery} = acquisitionOutcome(cause);
            if (outcome === 'not_started' || outcome === 'stopped') {
              return {capture: undefined, close: () => true, stopped: true};
            }
            if (recovery === undefined) {
              return {capture: undefined, close: () => false, stopped: false};
            }
            const held = recovery as Recovery;
            return {recover: async () => {
              await held.close();
              return await held.cleanup() !== false && held.cleanupPending() === false;
            }};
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
