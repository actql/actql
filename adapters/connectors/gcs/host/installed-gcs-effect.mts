import {createHash} from 'node:crypto';
import {isAbsolute} from 'node:path';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {installedRowEffectConstructionLimits} from '../../../host-node/installed-row-effect.mjs';
import {installedRowCredentialOperationSite} from '../../../host-node/installed-row-source.mjs';
import {prepareGcsObjectBinding} from '../site/gcs-owned-object-request.mjs';
import {createGcsDeleteDriver} from './gcs-delete-driver.mjs';
import {gcsDeleteBounds, gcsDeleteRecipe} from './gcs-delete-recipe.mjs';
import {installedGcsResourceOrigin, loadGcsSiteValidator, readInstalledGcsSite,
  type GcsInstalledSiteFieldValidator, type GcsSiteValidatorOptions} from './installed-gcs-site.mjs';

const profileVersion = 'actql-installed-gcs-effect/0.1';
const keys = ['accountConfigurationWire', 'bucket', 'catalogCid', 'connectorId', 'prefix', 'project',
  'publicationEvidenceCid', 'publicationPath', 'siteProfilePath', 'version'] as const;
const originalLimits = Object.freeze({maxBytes: 65536});
const fail = (code: string): never => {throw Object.assign(new Error(code), {code});};
const text = (value: unknown): value is string => typeof value === 'string' && value.length !== 0 &&
  value.isWellFormed() && !/[\u0000-\u001f\u007f]/u.test(value);
const digest = (value: unknown) => 'sha256:' + createHash('sha256')
  .update(canonicalJson(value, {dataKeys: true})).digest('hex');
const isCid = (value: unknown): value is string => typeof value === 'string' && /^sha256:[0-9a-f]{64}$/u.test(value);
type Profile = Readonly<Record<typeof keys[number], unknown>>;
type Reader = Parameters<typeof readInstalledGcsSite>[1];
type Recipe = Parameters<typeof gcsDeleteRecipe>[0];
type Driver = Parameters<typeof createGcsDeleteDriver>[0];
type Runtime = Recipe['moon'] & Readonly<{
  clientProgramInstalledSourceConstructionCapacity(
    nodes: bigint, text: bigint, wire: bigint, workspaceNodes: bigint, workspaceText: bigint, workspaceWire: bigint): unknown;
}>;
type Provider = Recipe['providerMoon'] & Driver['moon'] & Parameters<typeof prepareGcsObjectBinding>[0] &
  GcsInstalledSiteFieldValidator;
type Mapping = Readonly<{target_ref?: unknown; mapping_ref?: unknown; mapping_contract_cid?: unknown;
  permission_rules?: readonly Readonly<{effect_kind?: unknown}>[]}>;
type Construction = Readonly<{
  configurationReader: Readonly<{readJson: Reader;
    readText(path: string, limits: typeof originalLimits): PromiseLike<string>}>;
  preparePublishedEnvironment(wire: string, evidenceCid: string): Readonly<{body: Readonly<{
    mapping_contracts?: readonly Mapping[];
  }> }>;
  openRowSite(options: object): PromiseLike<Readonly<{site: Readonly<{credential: unknown; referenceCurrent(): boolean}>;
    authorization: Readonly<{context: Readonly<{contextCid: string}>}>}>>;
  prepareEffectDriverConstruction<Value>(projection: Readonly<{capacity(): unknown; project(): Value}>): Value;
  createRowEffect(options: object): PromiseLike<unknown>;
}>;
type Install = Readonly<{construction?: Construction; adopted?: Readonly<{registration: string; current(): void}>;
  moon: Runtime; providerMoon: Provider; runtimeBundleCid: string; ledgerRoot: string;
  resolveSecret?: (context: Readonly<Record<string, unknown>>, signal?: AbortSignal) => unknown;
  installation: Readonly<{registration: string; revision: string; responseHeaders: readonly string[]}>;
}>;

// The adopted Native reader owns scope and publication admission. This is the
// shape of its returned immutable profile, used by the standard loader.
export function checkInstalledGcsEffectProfile(profile: unknown) {
  if (profile === null || typeof profile !== 'object' || Array.isArray(profile) ||
      Object.keys(profile).length !== keys.length || !keys.every(key => Object.hasOwn(profile, key))) {
    return fail('InvalidInstalledGcsEffectProfile');
  }
  const {version, accountConfigurationWire, bucket, catalogCid, connectorId, prefix, project,
    publicationEvidenceCid, publicationPath, siteProfilePath} = profile as Profile;
  if (version !== profileVersion || typeof accountConfigurationWire !== 'string' ||
      !text(bucket) || !isCid(catalogCid) || !text(connectorId) || typeof prefix !== 'string' ||
      !prefix.isWellFormed() || !text(project) || !isCid(publicationEvidenceCid) ||
      !text(publicationPath) || !isAbsolute(publicationPath) || !text(siteProfilePath) || !isAbsolute(siteProfilePath)) {
    return fail('InvalidInstalledGcsEffectProfile');
  }
  return Object.freeze({version, accountConfigurationWire, bucket, catalogCid, connectorId, prefix,
    project, publicationEvidenceCid, publicationPath, siteProfilePath});
}

export async function installedGcsEffectIdentityParts(profile: unknown, read: Reader, _installation: unknown,
  validator?: GcsSiteValidatorOptions) {
  const checked = checkInstalledGcsEffectProfile(profile);
  const site = await readInstalledGcsSite(checked.siteProfilePath, read, await loadGcsSiteValidator(validator));
  return [checked, digest(checked), site];
}

export async function loadInstalledGcsEffect(profile: unknown, {construction, adopted, moon, providerMoon,
  runtimeBundleCid, resolveSecret, ledgerRoot, installation}: Install) {
  if (construction === undefined || adopted?.registration !== 'gcs' || installation.registration !== 'gcs' ||
      typeof providerMoon?.gcsInstalledSiteTextFieldValid !== 'function') {
    return fail('InstalledGcsEffectOriginalUnavailable');
  }
  const installed = checkInstalledGcsEffectProfile(profile);
  adopted.current();
  const publication = await construction.configurationReader.readText(installed.publicationPath, originalLimits);
  const environment = construction.preparePublishedEnvironment(publication, installed.publicationEvidenceCid);
  const siteProfile = await readInstalledGcsSite(installed.siteProfilePath, construction.configurationReader.readJson, providerMoon);
  const connection = `gcs:${installed.project}/${installed.bucket}`;
  adopted.current();
  const {site, authorization} = await construction.openRowSite({
    profile: Object.freeze({...siteProfile, resourceOrigin: installedGcsResourceOrigin}),
    connection,
    accountConfiguration: installed.accountConfigurationWire,
    // This recipe uses the installed Account's ordinary target-read decision.
    // It declares no external approval target or delegated acquisition.
    admitsApprovalTarget: () => false,
    admitsEffectTargetRead: () => false,
    responseHeaders: installation.responseHeaders,
    resolveSecret: resolveSecret ?? (() => {
      const secret = process.env[siteProfile.tokenEnvironment];
      if (!text(secret)) return fail('RemoteCredentialSecretUnavailable');
      return secret;
    }),
  });
  const current = () => {
    adopted.current();
    if (!site.referenceCurrent()) fail('InstalledGcsEffectOriginalUnavailable');
  };
  current();
  const limits = installedRowEffectConstructionLimits();
  const prepared = construction.prepareEffectDriverConstruction(Object.freeze({
    capacity: () => {
      const units = BigInt(installed.connectorId.length + installed.project.length + installed.bucket.length +
        installed.prefix.length + connection.length + siteProfile.tokenEnvironment.length);
      // The immutable binding, Mapping/driver closures and recipe vectors
      // stay live. Only the projection's identity/plan scratch is transient.
      return checked(moon.clientProgramInstalledSourceConstructionCapacity(
        256n, 4n * units + 1024n, 0n, 512n, 12n * units + 4096n, 6n * units + 4096n));
    },
    project: () => {
      const mappings = environment.body.mapping_contracts?.filter(mapping =>
        mapping.target_ref === 'connector://' + installed.connectorId + '/objects');
      const original = mappings?.[0];
      if (mappings?.length !== 1 || original?.permission_rules?.length !== 1 ||
          original.permission_rules[0].effect_kind !== 'delete' ||
          typeof original.mapping_ref !== 'string' || !isCid(original.mapping_contract_cid)) {
        return fail('GcsDeleteMappingNotInstalled');
      }
      const bindingCid = digest({registration: installation.registration, revision: installation.revision,
        runtimeBundleCid, site: siteProfile, contextCid: authorization.context.contextCid,
        connection, prefix: installed.prefix, catalogCid: installed.catalogCid,
        publicationEvidenceCid: installed.publicationEvidenceCid});
      const binding = prepareGcsObjectBinding(providerMoon, {
        kind: 'delete', bucket: installed.bucket, prefix: installed.prefix, catalogCid: installed.catalogCid,
        installationCid: bindingCid, contractCid: original.mapping_contract_cid,
        permissions: ['storage.objects.delete', 'storage.objects.get'], metadata: gcsDeleteBounds.metadata,
        maxPathBytes: gcsDeleteBounds.maxTargetBytes, maxBodyBytes: gcsDeleteBounds.maxRequestBytes,
        maxIdentityBytes: gcsDeleteBounds.maxIdentityBytes,
      });
      const credential = installedRowCredentialOperationSite(site.credential);
      if (!('construction' in credential) || credential.construction === undefined) {
        return fail('InstalledEffectCredentialPolicyUnavailable');
      }
      const {scope, issuer, limits: credentialLimits} = credential.construction;
      const identityUnits = BigInt(connection.length + original.mapping_ref.length + original.mapping_contract_cid.length +
        Object.values(scope).concat(Object.values(issuer)).reduce<number>((units, value) =>
          units + (typeof value === 'string' ? value.length : 0), 0));
      const driver = createGcsDeleteDriver({moon: providerMoon, binding, secretPath: siteProfile.tokenEnvironment,
        mapping: {mappingRef: original.mapping_ref, mappingCid: original.mapping_contract_cid, resource: 'objects'},
        catalogCid: installed.catalogCid, limits: {...gcsDeleteBounds, maxRows: limits.maxRows}, siteCurrent: current});
      return {driver, bindingCid, recipe: gcsDeleteRecipe({moon, providerMoon, limits, identityUnits,
        maxSecretBytes: credentialLimits.maxSecretBytes})};
    },
  }));
  current();
  return construction.createRowEffect({connection, ledgerRoot, installation, runtimeBundleCid,
    bindingCid: prepared.bindingCid, continuationBinding: installed.publicationEvidenceCid,
    driver: prepared.driver, managedPlanRecipes: Object.freeze({delete: prepared.recipe})});
}
