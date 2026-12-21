import {acquisitionOutcome, declaredReadRefusal} from '../host-common/acquisition-outcome.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {closeInstalledAccountConstruction, completeInstalledSourceInitialization,
  createInstalledHostServices, retireInstalledSourceInitialization} from './installed-host-services.mjs';
import {readInstalledSourceEnvironment} from './installed-funded-environment.mjs';
import {loadAdoptedInstalledEffect} from './installed-effect.mjs';
import {loadInstalledSource} from './installed-source.mjs';
import {installedRuntimeBundleCid} from './source-profile-json.mjs';
import type {createInstalledRowSource} from './installed-row-source.mjs';
import type {InstalledKeyedRowOperations} from './installed-row-run.mjs';
import type {ResourceDiscoveryHandler, ResourceDiscoveryRequest, ResourceDiscoveryVisibility} from './in-process-client.mjs';

type Load = Parameters<typeof loadInstalledSource>[1];
export type ConfiguredHttpsSiteRuntime = Load['moon'] &
  Parameters<typeof createInstalledHostServices>[0]['moon'];
export type ConfiguredHttpsSitePorts = Pick<Load, 'resolveSecret' | 'runtimeUrl'> &
  Readonly<{resolveEffectSecret?: Load['resolveSecret']}>;
type SiteDocuments = Readonly<{profile: string; site_file: string; site: Uint8Array; principal: string}>;
type EffectDocuments = SiteDocuments & Readonly<{
  publication_file: string; publication: Uint8Array; registration: string;
}>;
export type ConfiguredHttpsSiteMaterial = Readonly<{
  input: SiteDocuments;
  has_source: boolean;
  effect: EffectDocuments | undefined;
  capacity: unknown;
  root: string;
  registration: string;
  base_environment_wire: string;
  accept_cleanup(): void;
  prepare_publication(environment: unknown): unknown;
}>;
type SiteAdapter = Pick<Awaited<ReturnType<typeof createInstalledRowSource>>,
  'managedEffectPlanSelection' | 'openPhysicalCapture' | 'prepareKeyed' | 'openKeyed'>;
type Source = Awaited<ReturnType<typeof loadInstalledSource>> & Partial<SiteAdapter> &
  Readonly<{discovery?: ResourceDiscoveryHandler}>;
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

const stoppedRead = () => ({capture: undefined, close: () => true, stopped: true});

function failedRead(cause: unknown) {
  const {outcome, recovery} = acquisitionOutcome(cause);
  const refusal = declaredReadRefusal(cause);
  if (outcome === 'not_started' || outcome === 'stopped') return {...stoppedRead(), refusal};
  if (recovery === undefined) return {capture: undefined, close: () => false, stopped: false, refusal};
  const held = recovery as Recovery;
  return {refusal, recover: async () => {
    await held.close();
    return await held.cleanup() !== false && held.cleanupPending() === false;
  }};
}

export function configuredHttpsSite(runtime: ConfiguredHttpsSiteRuntime, ports?: ConfiguredHttpsSitePorts) {
  let services: ReturnType<typeof createInstalledHostServices> | undefined;
  let source: Source | undefined;
  let effect: Awaited<ReturnType<typeof loadAdoptedInstalledEffect>> | undefined;
  let closing = false;
  const discoveryLifetime = new AbortController();
  const discoveryReads = new Set<Promise<unknown>>();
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
      const {input, capacity, root, registration, base_environment_wire: baseEnvironmentWire} = original;
      services = createInstalledHostServices({
        root, principalId: input.principal, moon: runtime, assertCurrent, accountCurrent: assertCurrent,
        sourceMaterial: {input, capacity},
      });
      original.accept_cleanup();
      const options = {...ports, root, principalId: input.principal, moon: runtime, baseEnvironmentWire,
        installationServices: services, readRuntimeIdentity: async () => runtimeIdentity};
      if (original.has_source) {
        source = await loadInstalledSource({
          profile: input.profile, siteFile: input.site_file, site: input.site, registration, current: assertCurrent,
        }, options);
      }
      const selected = original.effect;
      if (selected !== undefined) {
        effect = await loadAdoptedInstalledEffect({
          profile: selected.profile, siteFile: selected.site_file, site: selected.site,
          publicationFile: selected.publication_file, publication: selected.publication,
          registration: selected.registration, current: assertCurrent,
        }, {...options, resolveSecret: ports?.resolveEffectSecret ?? ports?.resolveSecret});
      }
      const loaded = source === undefined ? effect?.environmentWire : source.environmentOriginal;
      if (loaded === undefined) throw new Error('ForeignInstalledEnvironmentOriginal');
      const environment = readInstalledSourceEnvironment(services, runtime, loaded);
      const publication = checked(original.prepare_publication(environment.admitted));
      completeInstalledSourceInitialization(services, input, publication, environment.wire, environment);
      return true;
    },
    async discover(input: ResourceDiscoveryRequest, visible: ResourceDiscoveryVisibility) {
      if (closing || source?.discovery === undefined) {
        throw Object.assign(new Error('ClientOperationUnavailable'), {code: 'ClientOperationUnavailable'});
      }
      const signal = input.request.signal === undefined ? discoveryLifetime.signal
        : AbortSignal.any([discoveryLifetime.signal, input.request.signal]);
      signal.throwIfAborted();
      const pending = Promise.resolve(source.discovery(
        {...input, request: {...input.request, signal}} as ResourceDiscoveryRequest, visible));
      discoveryReads.add(pending);
      try {
        const reply = await pending;
        signal.throwIfAborted();
        return reply;
      } finally { discoveryReads.delete(pending); }
    },
    request(signal: AbortSignal | undefined) {
      const stop = new AbortController();
      const sourceSignal = signal === undefined ? stop.signal : AbortSignal.any([signal, stop.signal]);
      let keyedPreparation: ReturnType<NonNullable<SiteAdapter['prepareKeyed']>> | undefined;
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
            return stoppedRead();
          }
          try {
            const {capture, close} = await source.openPhysicalCapture({preparedProgram, requestIdentity,
              occurrence, managedRun, ledger, current, sourceFacts, signal: sourceSignal});
            return {capture, close: () => {try {close(); return true;} catch {return false;}}, stopped: false};
          } catch (cause) {
            return failedRead(cause);
          }
        },
        async readKeyed(ref: string, preparedProgram: unknown, keyedAcquisition: unknown,
          request: unknown, requestIdentity: unknown, managedRun: unknown, ledger: unknown, current: () => boolean,
          sourceFacts: (acquisition: unknown) => unknown,
          target: () => unknown, rowAcquisition: () => unknown, rows: InstalledKeyedRowOperations,
          locator: () => Promise<unknown>, chargeVerification: (bytes: number) => unknown,
          captureContent: (bytes: Uint8Array, mediaType: string, cid: string, readSubjectCid: string) => unknown,
          referenceIssuer: unknown) {
          if (!source?.admitsSource(ref) || source.prepareKeyed === undefined ||
              source.openKeyed === undefined || !current()) return stoppedRead();
          let preparedKeyed;
          try {
            keyedPreparation ??= source.prepareKeyed({
              preparedProgram, keyedAcquisition, requestIdentity, sourceFacts, target,
            });
            ({prepared: preparedKeyed} = await keyedPreparation);
          } catch {
            return stoppedRead();
          }
          try {
            const {originalCapture, close, closePhysical} = await source.openKeyed({
              preparedProgram, keyedAcquisition, request, managedRun, ledger, preparedKeyed, signal: sourceSignal,
              originalSite: {source: ref, current, rowAcquisition, rows},
              capturedResourcePath: async () => checked(await locator()) as string,
              chargeVerification: bytes => checked(chargeVerification(bytes)),
              keyedContent: {referenceIssuer,
                capture: async ({bytes, mediaType, contentCid, readSubjectCid}) => JSON.parse(checked(
                  await captureContent(bytes, mediaType, contentCid, readSubjectCid)) as string)},
            });
            return {capture: originalCapture,
              ...(closePhysical === undefined ? {closeAsync: async () => {await close(); return true;}}
                : {close: () => {try {closePhysical(); return true;} catch {return false;}}})};
          } catch (cause) {
            return failedRead(cause);
          }
        },
      };
    },
    async close() {
      discoveryLifetime.abort();
      await Promise.allSettled(discoveryReads);
      if (effect !== undefined) {
        await effect.close();
        effect = undefined;
      }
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
