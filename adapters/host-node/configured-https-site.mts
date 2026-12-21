import {acquisitionOutcome, declaredReadRefusal} from '../host-common/acquisition-outcome.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {borrowInstalledSourceInitialization, closeInstalledAccountConstruction, completeInstalledSourceInitialization,
  createInstalledHostServices, retireInstalledSourceInitialization} from './installed-host-services.mjs';
import {readInstalledSourceEnvironment} from './installed-funded-environment.mjs';
import {loadAdoptedInstalledEffect} from './installed-effect.mjs';
import {borrowInstalledRowEffectCreateTargets, borrowInstalledRowEffectSavedCreate, installedRowEffectMappingAccess} from './installed-row-effect.mjs';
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
type RegisteredEffect = Awaited<ReturnType<typeof loadAdoptedInstalledEffect>>;
type EffectPlan = NonNullable<RegisteredEffect['prepareManagedPlan']>;
type SavedCreate = ReturnType<typeof borrowInstalledRowEffectSavedCreate>;
type EffectHttpExchange = ReturnType<SavedCreate['prepareExchange']>;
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
  let effect: RegisteredEffect | undefined;
  let effectMaterial: Readonly<{input: SiteDocuments; publication: unknown; checker: unknown;
    access: NonNullable<ReturnType<typeof installedRowEffectMappingAccess>>;
    prepareManagedPlan: EffectPlan | undefined}> | undefined;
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
      if (source === undefined && effect !== undefined) {
        const access = installedRowEffectMappingAccess(effect);
        if (access !== undefined) effectMaterial = {input, checker: environment.admitted, publication, access,
          prepareManagedPlan: effect.prepareManagedPlan};
      }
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
      let savedCreate: SavedCreate | undefined;
      let effectHttp: EffectHttpExchange | undefined;
      const selectEffectHttp = (exchange: EffectHttpExchange) => {
        if (effectHttp !== undefined) throw new Error('InstalledEffectTargetCleanupPending');
        effectHttp = exchange;
        const {maxResponseBytes, readQuantum, maxReads, maxHeaderBytes, acquisitionLimits} = exchange;
        return {maxResponseBytes, readQuantum, maxReads, maxHeaderBytes, acquisitionLimits};
      };
      return {
        abort() {queueMicrotask(() => stop.abort());},
        async prepareEffectHttp(...args: Parameters<EffectHttpExchange['prepare']>) {
          const selected = effectHttp;
          if (selected === undefined) throw new Error('InstalledEffectCredentialSelectionUnavailable');
          effectHttp = undefined;
          return selected.prepare(...args);
        },
        async projectSavedResponse(...args: Parameters<SavedCreate['projectResponse']>) {
          if (savedCreate === undefined) throw new Error('InstalledEffectRecoveryUnavailable');
          return savedCreate.projectResponse(...args);
        },
        borrowEffectMapping(visible: (connection: string, resource: string) => boolean) {
          const material = effectMaterial;
          const originalEffect = effect;
          if (closing || sourceSignal.aborted || services === undefined || material === undefined || originalEffect === undefined ||
              !material.access.resources.every(resource => visible(material.access.connection, resource))) return undefined;
          const borrowed = borrowInstalledSourceInitialization(services, material.input, material.publication);
          if (borrowed === undefined) return undefined;
          let targets: ReturnType<typeof borrowInstalledRowEffectCreateTargets> | 'opening' | undefined;
          let saved: ReturnType<typeof borrowInstalledRowEffectSavedCreate> | 'opening' | undefined;
          const returnTarget = async (loan: ReturnType<typeof borrowInstalledRowEffectCreateTargets>) => {
            if (targets !== loan) return true;
            if (!await loan.close()) return false;
            if (targets === loan) targets = undefined;
            return true;
          };
          return Object.freeze({
            original() {
              const publication = borrowed.environment();
              if (publication !== material.publication) {
                throw new Error('ForeignInstalledEnvironmentOriginal');
              }
              return {environment: material.checker, publication};
            },
            prepareSourceFree(facts: Parameters<EffectPlan>[0], inputs: Parameters<EffectPlan>[1]) {
              borrowed.environment();
              return material.prepareManagedPlan?.(facts, inputs);
            },
            borrowCreateTargets(input: Omit<Parameters<typeof borrowInstalledRowEffectCreateTargets>[1], 'signal'>) {
              borrowed.environment();
              if (targets !== undefined || saved !== undefined) throw new Error('InstalledEffectTargetCleanupPending');
              targets = 'opening';
              let loan: ReturnType<typeof borrowInstalledRowEffectCreateTargets>;
              try {
                loan = borrowInstalledRowEffectCreateTargets(originalEffect, {
                  ...input, signal: sourceSignal,
                  current() {
                    borrowed.environment();
                    return input.current();
                  },
                });
              } catch (cause) {
                targets = undefined;
                throw cause;
              }
              targets = loan;
              return Object.freeze({
                observe: loan.observe,
                close: () => returnTarget(loan),
              });
            },
            borrowSavedCreate(input: Omit<Parameters<typeof borrowInstalledRowEffectSavedCreate>[1], 'signal'>) {
              borrowed.environment();
              if (targets !== undefined || saved !== undefined || savedCreate !== undefined) {
                throw new Error('InstalledEffectTargetCleanupPending');
              }
              saved = 'opening';
              try {
                const loan = borrowInstalledRowEffectSavedCreate(originalEffect, {
                  ...input, signal: sourceSignal,
                  current() {
                    borrowed.environment();
                    return !sourceSignal.aborted && input.current();
                  },
                });
                saved = savedCreate = loan;
                return Object.freeze({
                  physicalExtent: loan.physicalExtent,
                  checkExtent: loan.checkExtent,
                  confirmationExtent: loan.confirmationExtent,
                  projectRequest: loan.projectRequest,
                  selectEffectHttp(...args: Parameters<SavedCreate['prepareExchange']>) {
                    return selectEffectHttp(loan.prepareExchange(...args));
                  },
                  prepareCheck(...args: Parameters<SavedCreate['prepareCheck']>) {
                    const check = loan.prepareCheck(...args);
                    return Object.freeze({
                      request: check.request,
                      selectEffectHttp(grantCid: string) {
                        return selectEffectHttp(check.prepareExchange(grantCid));
                      },
                      projectResponse: check.projectResponse,
                    });
                  },
                  prepareConfirmation(...args: Parameters<SavedCreate['prepareConfirmation']>) {
                    const confirmation = loan.prepareConfirmation(...args);
                    return Object.freeze({
                      request: confirmation.request,
                      physicalExtent: confirmation.physicalExtent,
                      selectEffectHttp(grantCid: string) {
                        return selectEffectHttp(confirmation.prepareExchange(grantCid));
                      },
                      projectResponse: confirmation.projectResponse,
                    });
                  },
                });
              } catch (cause) {
                saved = undefined;
                throw cause;
              }
            },
            release() {
              if (targets !== undefined || saved === 'opening') throw new Error('InstalledEffectTargetCleanupPending');
              if (saved !== undefined && saved === savedCreate) {
                effectHttp = savedCreate = undefined;
              }
              saved?.close();
              saved = undefined;
              return borrowed.release();
            },
            retainRecovery(keys: readonly unknown[]) {
              borrowed.environment();
              if (targets === undefined || targets === 'opening') throw new Error('InstalledEffectRecoveryUnavailable');
              return targets.retainRecovery(keys);
            },
            returnTargets: () => targets === 'opening' ? Promise.resolve(false)
              : targets === undefined ? Promise.resolve(true) : returnTarget(targets),
          });
        },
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
      effectMaterial = undefined;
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
