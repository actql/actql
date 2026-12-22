import {acquisitionOutcome, declaredReadRefusal} from '../host-common/acquisition-outcome.mjs';
import {checked, requireInstalledHostOperation} from '../host-common/runtime-result.mjs';
import {isEffectPreparationRefusal} from '../host-common/effect-preparation-result.mjs';
import {borrowInstalledSourceInitialization, closeInstalledAccountConstruction, completeInstalledSourceInitialization,
  createInstalledHostServices, retireInstalledSourceInitialization} from './installed-host-services.mjs';
import {readInstalledSourceEnvironment, verifyInstalledEnvironmentConnectorBindings}
  from './installed-funded-environment.mjs';
import {loadAdoptedInstalledEffect} from './installed-effect.mjs';
import {borrowInstalledRowEffectCreateTargets, borrowInstalledRowEffectSavedRows,
  installedRowEffectAdoptedMappingAccess, installedRowEffectMappingAccess} from './installed-row-effect.mjs';
import {loadAdoptedInstalledSources} from './installed-source.mjs';
import {findInstalledSource} from './installed-source-inventory.mjs';
import type {InventoryMember} from './installed-source-inventory.mjs';
import {installedRuntimeBundleCid} from './source-profile-json.mjs';
import type {createInstalledRowSource} from './installed-row-source.mjs';
import type {InstalledKeyedRowOperations} from './installed-row-run.mjs';
import type {ResourceDiscoveryHandler, ResourceDiscoveryRequest, ResourceDiscoveryVisibility} from './in-process-client.mjs';

type Load = Parameters<typeof loadAdoptedInstalledSources>[1];
export type ConfiguredHttpsSiteRuntime = Load['moon'] &
  Parameters<typeof createInstalledHostServices>[0]['moon'];
export type ConfiguredHttpsSitePorts = Pick<Load, 'resolveSecret' | 'runtimeUrl'> &
  Readonly<{resolveEffectSecret?: Load['resolveSecret']}>;
type SiteDocuments = Readonly<{profile: string; site_file: string; site: Uint8Array; principal: string}>;
type SourceDocuments = SiteDocuments & Readonly<{registration: string}>;
type SiteInput = Readonly<{principal: string; sources?: readonly SourceDocuments[]}>;
type EffectDocuments = SiteDocuments & Readonly<{
  publication_file: string; publication: Uint8Array; registration: string;
}>;
export type ConfiguredHttpsSiteMaterial = Readonly<{
  input: SiteInput;
  effect: EffectDocuments | undefined;
  capacity: unknown;
  root: string;
  base_environment_wire: string;
  effect_base_environment_wire: string | undefined;
  accept_cleanup(): void;
  prepare_publication(environment: unknown, wire: string, effect: unknown):
    Readonly<{$tag: 1; _0: unknown}> | Readonly<{$tag: 0; _0: string}>;
}>;
type SiteAdapter = Pick<Awaited<ReturnType<typeof createInstalledRowSource>>,
  'managedEffectPlanSelection' | 'openPhysicalCapture' | 'prepareKeyed' | 'openKeyed'>;
type SourceMember = InventoryMember & Partial<SiteAdapter> & Readonly<{discovery?: ResourceDiscoveryHandler}>;
type SourceInventory = Awaited<ReturnType<typeof loadAdoptedInstalledSources>>;
type PhysicalSourceInventory = SourceMember |
  (Omit<Extract<NonNullable<SourceInventory>, {sources: unknown}>, 'sources'> &
    Readonly<{sources: readonly SourceMember[]}>);
type RegisteredEffect = Awaited<ReturnType<typeof loadAdoptedInstalledEffect>>;
type EffectPlan = NonNullable<RegisteredEffect['prepareManagedPlan']>;
type SavedCreate = ReturnType<typeof borrowInstalledRowEffectSavedRows>;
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
  let source: PhysicalSourceInventory | undefined;
  let effect: RegisteredEffect | undefined;
  let effectMaterial: Readonly<{input: SiteInput; publication: unknown; checker: unknown;
    publicationEnvironment: unknown;
    access: NonNullable<ReturnType<typeof installedRowEffectMappingAccess>>;
    captureAvailable: boolean;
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
      const {input, capacity, root, base_environment_wire: baseEnvironmentWire} = original;
      services = createInstalledHostServices({
        root, principalId: input.principal, moon: runtime, assertCurrent, accountCurrent: assertCurrent,
        sourceMaterial: {input, capacity},
      });
      original.accept_cleanup();
      const options = {...ports, root, principalId: input.principal, moon: runtime, baseEnvironmentWire,
        installationServices: services, readRuntimeIdentity: async () => runtimeIdentity};
      if (input.sources !== undefined) {
        source = await loadAdoptedInstalledSources(input.sources.map(({profile, site_file, site, registration}) =>
          ({profile, siteFile: site_file, site, registration, current: assertCurrent})), options);
      }
      const selected = original.effect;
      if (selected !== undefined) {
        if (source !== undefined && original.effect_base_environment_wire === undefined) {
          throw new Error('ForeignInstalledEnvironmentOriginal');
        }
        effect = await loadAdoptedInstalledEffect({
          profile: selected.profile, siteFile: selected.site_file, site: selected.site,
          publicationFile: selected.publication_file, publication: selected.publication,
          registration: selected.registration, current: assertCurrent,
        }, {...options, baseEnvironmentWire: original.effect_base_environment_wire ?? baseEnvironmentWire,
          resolveSecret: ports?.resolveEffectSecret ?? ports?.resolveSecret});
      }
      const sourceOriginal = source?.environmentOriginal;
      if (source !== undefined && sourceOriginal === undefined) throw new Error('ForeignInstalledEnvironmentOriginal');
      const sourceEnvironment = sourceOriginal === undefined ? undefined :
        readInstalledSourceEnvironment(services, runtime, sourceOriginal);
      const effectEnvironment = effect === undefined ? undefined :
        readInstalledSourceEnvironment(services, runtime, effect.environmentWire);
      if (source !== undefined && sourceEnvironment !== undefined &&
          effect !== undefined && effectEnvironment !== undefined) {
        verifyInstalledEnvironmentConnectorBindings(services, runtime, sourceEnvironment, source.connectorBindings,
          effectEnvironment, effect.connectorBindings);
      }
      const environment = sourceEnvironment ?? effectEnvironment;
      if (environment === undefined) throw new Error('ForeignInstalledEnvironmentOriginal');
      const publication = requireInstalledHostOperation(
        original.prepare_publication(environment.admitted, environment.wire,
          sourceEnvironment === undefined ? undefined : effectEnvironment?.admitted),
        code => Object.assign(new Error(code), {code}));
      completeInstalledSourceInitialization(services, input, publication, environment.wire, environment);
      if (effect !== undefined && effectEnvironment !== undefined) {
        const access = installedRowEffectMappingAccess(effect);
        if (access !== undefined) {
          const captureAvailable = installedRowEffectAdoptedMappingAccess(effect, true) !== undefined;
          effectMaterial = {input, checker: effectEnvironment.admitted, publication,
            publicationEnvironment: environment.admitted, access, captureAvailable,
            prepareManagedPlan: effect.prepareManagedPlan};
        }
      }
      return true;
    },
    async discover(input: ResourceDiscoveryRequest,
      select: (connection: string, members: readonly (string | undefined)[]) => number,
      visible: ResourceDiscoveryVisibility) {
      const members = source === undefined ? [] : 'sources' in source ? source.sources : [source];
      const selected = select(input.request.resourceConnection, members.map(member => member.sourceAccess?.connection));
      const discovery = members[selected]?.discovery;
      if (closing || discovery === undefined) {
        throw Object.assign(new Error('ClientOperationUnavailable'), {code: 'ClientOperationUnavailable'});
      }
      const signal = input.request.signal === undefined ? discoveryLifetime.signal
        : AbortSignal.any([discoveryLifetime.signal, input.request.signal]);
      signal.throwIfAborted();
      const pending = Promise.resolve(discovery(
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
      let keyedPreparations: Map<unknown, ReturnType<NonNullable<SiteAdapter['prepareKeyed']>>> | undefined;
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
        async projectSavedResponse(...[index, head, receipt]: Parameters<SavedCreate['projectResponse']>) {
          if (savedCreate === undefined) throw new Error('InstalledEffectRecoveryUnavailable');
          return savedCreate.projectResponse(index, head, receipt);
        },
        borrowEffectMapping(visible: (connection: string, resource: string) => boolean, checking = false) {
          const material = effectMaterial;
          const originalEffect = effect;
          // The Check and physical loans select the same published Mapping under current read authority.
          if (closing || sourceSignal.aborted || services === undefined || material === undefined || originalEffect === undefined ||
              (!checking && !material.captureAvailable) ||
              !material.access.resources.every(resource => visible(material.access.connection, resource))) return undefined;
          const borrowed = borrowInstalledSourceInitialization(services, material.input, material.publication);
          if (borrowed === undefined) return undefined;
          const original = () => {
            const publication = borrowed.environment();
            if (publication !== material.publication) {
              throw new Error('ForeignInstalledEnvironmentOriginal');
            }
            return {environment: material.checker, publication_environment: material.publicationEnvironment, publication};
          };
          if (checking) return Object.freeze({original, release: () => borrowed.release()});
          let targets: ReturnType<typeof borrowInstalledRowEffectCreateTargets> | 'opening' | undefined;
          let saved: ReturnType<typeof borrowInstalledRowEffectSavedRows> | 'opening' | undefined;
          const returnTarget = async (loan: ReturnType<typeof borrowInstalledRowEffectCreateTargets>) => {
            if (targets !== loan) return true;
            if (!await loan.close()) return false;
            if (targets === loan) targets = undefined;
            return true;
          };
          return Object.freeze({
            original,
            prepareOnOriginal(facts: Parameters<EffectPlan>[0], inputs: Parameters<EffectPlan>[1]) {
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
                async observe() {
                  try {return await loan.observe();}
                  catch (cause) {
                    if (isEffectPreparationRefusal(cause)) return undefined;
                    throw cause;
                  }
                },
                close: () => returnTarget(loan),
              });
            },
            borrowSavedRows(input: Omit<Parameters<typeof borrowInstalledRowEffectSavedRows>[1], 'signal'>) {
              borrowed.environment();
              if (targets !== undefined || saved !== undefined || savedCreate !== undefined) {
                throw new Error('InstalledEffectTargetCleanupPending');
              }
              saved = 'opening';
              try {
                const loan = borrowInstalledRowEffectSavedRows(originalEffect, {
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
                  selectEffectHttp(...[index, head, grantCid]: Parameters<SavedCreate['prepareExchange']>) {
                    return selectEffectHttp(loan.prepareExchange(index, head, grantCid));
                  },
                  prepareMemberCheck() {
                    if (!('prepareMemberCheck' in loan)) return undefined;
                    const check = loan.prepareMemberCheck();
                    return Object.freeze({
                      request: check.request,
                      physicalExtent: check.physicalExtent,
                      selectEffectHttp(grantCid: string) {
                        return selectEffectHttp(check.prepareExchange(grantCid));
                      },
                      projectResponse: check.projectResponse,
                    });
                  },
                  prepareCheck(...[index, head]: Parameters<SavedCreate['prepareCheck']>) {
                    const check = loan.prepareCheck(index, head);
                    return Object.freeze({
                      request: check.request,
                      selectEffectHttp(grantCid: string) {
                        return selectEffectHttp(check.prepareExchange(grantCid));
                      },
                      projectResponse: check.projectResponse,
                    });
                  },
                  prepareConfirmation(...[index, head, evidence]: Parameters<SavedCreate['prepareConfirmation']>) {
                    const confirmation = loan.prepareConfirmation(index, head, evidence);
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
          const selected = findInstalledSource<SourceMember>(source, ref);
          const connection = selected?.sourceAccess?.connection;
          if (connection === undefined) return undefined;
          const profile = selected?.managedEffectPlanSelection?.(undefined, ref);
          if (profile === undefined) return undefined;
          return {connection, declaration: profile.declaration, provider: profile.provider,
            listing_report: profile.listingReport, input_limits: profile.inputLimits,
            transfer_bytes: profile.transferBytes, execution_bytes: profile.executionBytes};
        },
        async read(ref: string, prepared: Readonly<{preparedProgram: unknown} | {preparedEffect: unknown}>, requestIdentity: unknown,
          occurrence: Occurrence, managedRun: unknown, ledger: unknown, current: () => boolean,
          sourceFacts: (original: unknown) => unknown) {
          const selected = findInstalledSource<SourceMember>(source, ref);
          if (selected?.openPhysicalCapture === undefined) {
            return stoppedRead();
          }
          try {
            const {capture, close} = await selected.openPhysicalCapture({...prepared, requestIdentity,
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
          const selected = findInstalledSource<SourceMember>(source, ref);
          if (selected?.prepareKeyed === undefined || selected.openKeyed === undefined || !current()) return stoppedRead();
          let preparedKeyed;
          try {
            keyedPreparations ??= new Map();
            let preparation = keyedPreparations.get(keyedAcquisition);
            if (preparation === undefined) {
              preparation = selected.prepareKeyed({preparedProgram, keyedAcquisition, requestIdentity, sourceFacts, target});
              keyedPreparations.set(keyedAcquisition, preparation);
            }
            ({prepared: preparedKeyed} = await preparation);
          } catch {
            return stoppedRead();
          }
          try {
            const {originalCapture, close, closePhysical} = await selected.openKeyed({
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
