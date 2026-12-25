import type {ResourceDiscoveryPeek} from './installed-site-initialization.mjs';
import {acquisitionOutcome, declaredReadRefusal} from '../host-common/acquisition-outcome.mjs';
import {checked, requireInstalledHostOperation} from '../host-common/runtime-result.mjs';
import {effectWriteValueRefusal, isEffectPreparationRefusal} from '../host-common/effect-preparation-result.mjs';
import {installedEffectConstructionIssue} from './installed-effect-child-construction.mjs';
import {borrowInstalledSourceInitialization, closeInstalledAccountConstruction, completeInstalledSourceInitialization,
  createInstalledHostServices, retireInstalledSourceInitialization} from './installed-host-services.mjs';
import {readInstalledSourceEnvironment, verifyInstalledEnvironmentConnectorBindings}
  from './installed-funded-environment.mjs';
import {loadAdoptedInstalledEffects} from './installed-effect.mjs';
import {installedEffectMemberOwner} from './installed-effect-inventory.mjs';
import {bindInstalledEffectHttpExchange, installedEffectHttpSizing} from './installed-effect-http-transport.mjs';
import {borrowInstalledRowEffectCreateTargets, borrowInstalledRowEffectSavedRows,
  installedRowEffectAdoptedMappingAccess, installedRowEffectMappingAccess} from './installed-row-effect.mjs';
import {loadAdoptedInstalledSources} from './installed-source.mjs';
import {findInstalledSource} from './installed-source-inventory.mjs';
import type {InventoryMember} from './installed-source-inventory.mjs';
import type {createInstalledRowSource} from './installed-row-source.mjs';
import type {InstalledKeyedRowOperations} from './installed-row-run.mjs';
import type {ResourceDiscoveryHandler, ResourceDiscoveryRequest, ResourceDiscoveryVisibility} from './in-process-client.mjs';

type Load = Parameters<typeof loadAdoptedInstalledSources>[1];
export type ConfiguredHttpsSiteRuntime = Load['moon'] &
  Parameters<typeof createInstalledHostServices>[0]['moon'];
export type ConfiguredHttpsSitePorts = Pick<Load, 'resolveSecret' | 'runtimeUrl'> &
  Readonly<{resolveEffectSecret?: Load['resolveSecret']}>;
type InstalledCreateHttpRequest = Readonly<{
  origin: string;
  credential_environment: string;
  ca?: Uint8Array;
  max_secret_bytes: number;
  max_response_bytes: number;
  url: string;
  path: string;
  operation: string;
  max_request_bytes: number;
  grant_cid: string;
  expires_at_milliseconds: number;
  principal: string;
  connector_registration: string;
  namespace_id: string;
  environment: string;
  site_key: string;
  site_generation: number;
  verb: string;
  headers: readonly Readonly<{name: string; value: string}>[];
  response_headers: readonly string[];
  names: readonly string[];
  values: readonly string[];
  body: string;
}>;

type SiteDocuments = Readonly<{profile: string; site_file: string; site: Uint8Array; principal: string}>;
type SourceDocuments = SiteDocuments & Readonly<{registration: string;
  selected_files?: readonly Readonly<{path: string; bytes: Uint8Array}>[]}>;
type SiteInput = Readonly<{principal: string; sources?: readonly SourceDocuments[]}>;
type EffectDocuments = SiteDocuments & Readonly<{
  publication_file: string; publication: Uint8Array; registration: string;
  linked_source?: Readonly<{path: string; profile: Uint8Array; site_path: string; publication_path: string}>;
}>;
export type ConfiguredHttpsSiteMaterial = Readonly<{
  input: SiteInput;
  effects: readonly EffectDocuments[];
  capacity: unknown;
  root: string;
  base_environment_wire: string;
  effect_base_environment_wire: string | undefined;
  shared_publication_environment?: unknown;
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
type RegisteredEffects = NonNullable<Awaited<ReturnType<typeof loadAdoptedInstalledEffects>>>;
type RegisteredEffect = RegisteredEffects['effects'][number];
type EffectPlan = NonNullable<RegisteredEffect['prepareManagedPlan']>;
type EffectMaterial = Pick<RegisteredEffect, 'effectSelectors'> & Readonly<{
  adapter: RegisteredEffect; profileOriginal: EffectDocuments; checker: unknown;
  access: NonNullable<ReturnType<typeof installedRowEffectMappingAccess>>; captureAvailable: boolean}>;
type SavedCreate = ReturnType<typeof borrowInstalledRowEffectSavedRows>;
type SavedRowsInput = Omit<Parameters<typeof borrowInstalledRowEffectSavedRows>[1], 'signal' | 'bindProfile'> &
  Readonly<{bindProfile(profile: EffectDocuments): import('./installed-row-effect.mjs').SavedEffectProfileLoan | undefined}>;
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
  let effects: RegisteredEffects | undefined;
  let effectMaterial: Readonly<{input: SiteInput; publication: unknown; publicationEnvironment: unknown;
    members: readonly EffectMaterial[]}> | undefined;
  let closing = false;
  const discoveryLifetime = new AbortController();
  const discoveryReads = new Set<Promise<unknown>>();
  const assertCurrent = (): undefined => {
    if (closing) throw new Error('InstalledSourceInitializationClosed');
    return undefined;
  };
  return {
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
        source = await loadAdoptedInstalledSources(input.sources.map(({profile, site_file, site, registration, selected_files}) =>
          ({profile, siteFile: site_file, site, registration, selectedFiles: selected_files, current: assertCurrent})), options);
      }
      if (original.effects.length !== 0) {
        if (source !== undefined && original.effect_base_environment_wire === undefined) {
          throw new Error('ForeignInstalledEnvironmentOriginal');
        }
        effects = await loadAdoptedInstalledEffects(original.effects.map(selected => ({
          profile: selected.profile, siteFile: selected.site_file, site: selected.site,
          publicationFile: selected.publication_file, publication: selected.publication,
          linkedSource: selected.linked_source,
          registration: selected.registration, current: assertCurrent,
        })), {...options, baseEnvironmentWire: original.effect_base_environment_wire ?? baseEnvironmentWire,
          resolveSecret: ports?.resolveEffectSecret ?? ports?.resolveSecret});
      }
      const sourceOriginal = source?.environmentOriginal;
      if (source !== undefined && sourceOriginal === undefined) throw new Error('ForeignInstalledEnvironmentOriginal');
      const sourceEnvironment = sourceOriginal === undefined ? undefined :
        readInstalledSourceEnvironment(services, runtime, sourceOriginal);
      const effectEnvironment = effects === undefined ? undefined :
        readInstalledSourceEnvironment(services, runtime, effects.environmentOriginal ?? effects.environmentWire);
      if (source !== undefined && sourceEnvironment !== undefined &&
          effects !== undefined && effectEnvironment !== undefined) {
        verifyInstalledEnvironmentConnectorBindings(services, runtime, sourceEnvironment, source.connectorBindings,
          effectEnvironment, effects.connectorBindings);
      }
      const environment = sourceEnvironment ?? effectEnvironment;
      if (environment === undefined) throw new Error('ForeignInstalledEnvironmentOriginal');
      let members: EffectMaterial[] | undefined;
      if (effects !== undefined && effectEnvironment !== undefined) {
        const loaded = effects.effects;
        const owner = services;
        members = loaded.flatMap((adapter, index): EffectMaterial[] => {
          const access = installedRowEffectMappingAccess(adapter);
          if (access === undefined) return [];
          const checker = loaded.length === 1 ? effectEnvironment :
            readInstalledSourceEnvironment(owner, runtime, adapter.environmentOriginal ?? adapter.environmentWire);
          return [{adapter, checker: checker.admitted, access, effectSelectors: adapter.effectSelectors,
            profileOriginal: original.effects[index],
            captureAvailable: installedRowEffectAdoptedMappingAccess(adapter, true) !== undefined}];
        });
      }
      const publication = requireInstalledHostOperation(
        original.prepare_publication(environment.admitted, environment.wire,
          sourceEnvironment === undefined ? undefined : effectEnvironment?.admitted),
        code => Object.assign(new Error(code), {code}));
      const sharedEnvironment = original.shared_publication_environment;
      completeInstalledSourceInitialization(services, input, publication, environment.wire,
        sharedEnvironment === undefined ? environment : undefined);
      if (members !== undefined) {
        effectMaterial = {input, publication, publicationEnvironment: sharedEnvironment ?? environment.admitted, members};
      }
      return true;
    },
    async discover(input: ResourceDiscoveryRequest,
      select: (connection: string, members: readonly (string | undefined)[]) => number,
      visible: ResourceDiscoveryVisibility, peek: ResourceDiscoveryPeek) {
      const members = source === undefined ? [] : 'sources' in source ? source.sources : [source];
      const selected = select(input.request.resourceConnection, members.map(member => member.sourceAccess?.connection));
      const discovery = members[selected]?.discovery;
      if (closing || (input.operation !== 'resource-peek' && discovery === undefined)) {
        throw Object.assign(new Error('ClientOperationUnavailable'), {code: 'ClientOperationUnavailable'});
      }
      const signal = input.request.signal === undefined ? discoveryLifetime.signal
        : AbortSignal.any([discoveryLifetime.signal, input.request.signal]);
      signal.throwIfAborted();
      const pending = input.operation === 'resource-peek'
        ? peek({...input.request, signal}).then(reply => {
          if (reply.ok) return reply.value;
          const {code, violation} = reply;
          throw Object.assign(new Error(code), {code,
            ...(violation === undefined ? {} : {violation: Object.freeze(JSON.parse(violation))})});
        })
        : Promise.resolve(discovery!(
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
        effectHttpSizing: installedEffectHttpSizing,
        async prepareAdoptedCreateHttp({
          origin, credential_environment, ca, max_secret_bytes, max_response_bytes, url, path,
          operation, max_request_bytes, grant_cid, expires_at_milliseconds,
          principal, connector_registration, namespace_id, environment, site_key, site_generation,
          verb, headers, response_headers, names, values, body,
        }: InstalledCreateHttpRequest) {
          const resolveSecret = ports?.resolveEffectSecret ?? ports?.resolveSecret;
          if (resolveSecret !== undefined && typeof resolveSecret !== 'function') {
            throw new TypeError('InstalledEffectCredentialSelectionUnavailable');
          }
          const credential = {
            scope: {principal, connectorRegistration: connector_registration, resourceOrigin: origin,
              namespaceId: namespace_id, environment, siteKey: site_key, siteGeneration: site_generation},
            ca, maxSecretBytes: max_secret_bytes, now: Date.now,
            resolveSecret(scope: Readonly<Record<string, unknown>>, signal: AbortSignal) {
              return resolveSecret === undefined ? process.env[credential_environment] : resolveSecret(scope, signal);
            },
          };
          const exchange = bindInstalledEffectHttpExchange({
            origin, path, method: verb, operation,
            secretPath: credential_environment,
            headers: headers.map(({name, value}) => [name, value] as const),
            responseHeaders: response_headers,
            body, maxRequestBytes: max_request_bytes, maxResponseBytes: max_response_bytes,
          }, credential, grant_cid, sourceSignal, () => sourceSignal.throwIfAborted());
          return exchange.prepare(url, credential_environment,
            expires_at_milliseconds, verb, names, values, body);
        },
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
          if (closing || sourceSignal.aborted || services === undefined || material === undefined) return undefined;
          const members = material.members.filter(({captureAvailable, access}) => (checking || captureAvailable) &&
            access.resources.every(resource => visible(access.connection, resource)));
          if (members.length === 0) return undefined;
          const borrowed = borrowInstalledSourceInitialization(services, material.input, material.publication);
          if (borrowed === undefined) return undefined;
          const original = () => {
            const publication = borrowed.environment();
            if (publication !== material.publication) {
              throw new Error('ForeignInstalledEnvironmentOriginal');
            }
            return {environments: members.map(member => member.checker),
              publication_environment: material.publicationEnvironment, publication};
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
          let planned = members.length === 1 ? members[0].adapter : undefined;
          return Object.freeze({
            original,
            prepareOnOriginal(facts: Parameters<EffectPlan>[0], inputs: Parameters<EffectPlan>[1],
              select: () => Readonly<{kind: string; target: string; mappingRef: string; mappingCid: string;
                effectId: string}> | undefined) {
              borrowed.environment();
              if (planned === undefined) {
                planned = installedEffectMemberOwner(members, select()).adapter;
              }
              return planned.prepareManagedPlan?.(facts, inputs);
            },
            borrowCreateTargets(input: Omit<Parameters<typeof borrowInstalledRowEffectCreateTargets>[1], 'signal'>) {
              borrowed.environment();
              if (targets !== undefined || saved !== undefined) throw new Error('InstalledEffectTargetCleanupPending');
              if (planned === undefined) throw new Error('ForeignInstalledEffectManagedRun');
              targets = 'opening';
              let loan: ReturnType<typeof borrowInstalledRowEffectCreateTargets>;
              try {
                loan = borrowInstalledRowEffectCreateTargets(planned, {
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
                    const constructionIssue = installedEffectConstructionIssue(cause);
                    if (constructionIssue !== undefined) return {constructionIssue};
                    const writeRefusal = effectWriteValueRefusal(cause);
                    if (writeRefusal !== undefined) return {writeRefusal};
                    if (isEffectPreparationRefusal(cause)) return undefined;
                    throw cause;
                  }
                },
                close: () => returnTarget(loan),
              });
            },
            borrowSavedRows(input: SavedRowsInput) {
              borrowed.environment();
              if (targets !== undefined || saved !== undefined || savedCreate !== undefined) {
                throw new Error('InstalledEffectTargetCleanupPending');
              }
              saved = 'opening';
              try {
                const member = input.member;
                const selected = members.length === 1 ? members[0] :
                  installedEffectMemberOwner(members, {kind: member.kind, target: member.target,
                    effectId: member.effect_id, mappingRef: member.mapping, mappingCid: member.mapping_cid});
                const loan = borrowInstalledRowEffectSavedRows(selected.adapter, {
                  ...input, signal: sourceSignal,
                  bindProfile: () => input.bindProfile(selected.profileOriginal),
                  current() {
                    borrowed.environment();
                    return !sourceSignal.aborted && input.current();
                  },
                });
                saved = savedCreate = loan;
                return Object.freeze({
                  profile: loan.profile,
                  physicalExtent: loan.physicalExtent,
                  rowChecks: loan.rowChecks.map(slot => Object.freeze({
                    physicalExtent: slot.physicalExtent,
                    checksTarget: slot.checksTarget,
                    prepare(...[index, head]: Parameters<typeof slot.prepare>) {
                      const check = slot.prepare(index, head);
                      return Object.freeze({
                        request: check.request,
                        selectEffectHttp(grantCid: string) {
                          return selectEffectHttp(check.prepareExchange(grantCid));
                        },
                        projectResponse: check.projectResponse,
                      });
                    },
                  })),
                  confirmationExtent: loan.confirmationExtent,
                  projectRequest: loan.projectRequest,
                  selectEffectHttp(...[index, head, grantCid]: Parameters<SavedCreate['prepareExchange']>) {
                    return selectEffectHttp(loan.prepareExchange(index, head, grantCid));
                  },
                  prepareMemberChecks() {
                    return loan.prepareMemberChecks().map(check => Object.freeze({
                      request: check.request,
                      physicalExtent: check.physicalExtent,
                      selectEffectHttp(grantCid: string) {
                        return selectEffectHttp(check.prepareExchange(grantCid));
                      },
                      projectResponse: check.projectResponse,
                    }));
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
            account: selected?.readAuthorization?.accountOriginal,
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
      if (effects !== undefined) {
        await effects.close();
        effects = undefined;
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
