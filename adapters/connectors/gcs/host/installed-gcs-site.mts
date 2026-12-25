import {installedConnectors} from '../../../connectors-builtin/installations.generated.mjs';
import {installedConnectorForRegistration, providerBundleUrl} from '../../../host-node/installed-connectors.mjs';

export const INSTALLED_GCS_SITE_VERSION = 'actql-installed-gcs-site/0.1';
export const installedGcsResourceOrigin = 'https://storage.googleapis.com';
const siteLimits = Object.freeze({maxBytes: 1024 * 1024});
const siteKeys = ['version', 'credentialAuthorityId', 'credentialKeyId',
  'credentialPrivateKeyPath', 'environment', 'journalRoot', 'namespaceId',
  'siteGeneration', 'siteKey', 'tokenEnvironment'];
type ReadSite = (path: string, options: Readonly<{maxBytes: number}>) => unknown;
export type GcsInstalledSiteFieldValidator = Readonly<{
  gcsInstalledSiteTextFieldValid(field: string, value: string, maxPathBytes: number): boolean;
}>;
export type GcsSiteValidatorOptions = Readonly<{loadProvider?: () => Promise<unknown>}>;
type CleanupError = {code?: unknown; cleanupHandle?: unknown; cleanupPending?: unknown} | null | undefined;

const wireText = (value: unknown): value is string => typeof value === 'string' && value.isWellFormed();
const fail: (cause?: unknown) => never = cause => {
  throw Object.assign(new Error('InvalidInstalledGcsSite', {cause}), {code: 'InvalidInstalledGcsSite'});
};

// Site identity and Source-only installations need the catalog validator
// independently of whether the installation exposes collection operations.
export async function loadBuiltinGcsProvider<T = GcsInstalledSiteFieldValidator>(): Promise<Partial<T>> {
  const bundle = providerBundleUrl(installedConnectorForRegistration(installedConnectors, 'source', 'gcs'));
  if (bundle === undefined) fail();
  return import(bundle.href);
}

export async function loadGcsSiteValidator({loadProvider}: GcsSiteValidatorOptions = {}): Promise<GcsInstalledSiteFieldValidator> {
  const selected = await loadProvider?.() as Partial<GcsInstalledSiteFieldValidator> | undefined;
  const {gcsInstalledSiteTextFieldValid} = selected ?? await loadBuiltinGcsProvider();
  if (typeof gcsInstalledSiteTextFieldValid !== 'function') fail();
  return {gcsInstalledSiteTextFieldValid};
}

function siteDocument(value: unknown): value is Record<string, unknown> {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) return false;
  const keys = Object.keys(value);
  return keys.length === siteKeys.length && keys.every(key => siteKeys.includes(key));
}

// The borrowed configuration reader owns the Site original. Checking this
// document neither opens its credential paths nor calls the provider.
export async function readGcsSiteProfile(path: string, read: ReadSite, validator: GcsInstalledSiteFieldValidator) {
  const site = await read(path, siteLimits);
  if (!siteDocument(site)) fail();
  const {version, credentialAuthorityId, credentialKeyId, credentialPrivateKeyPath, environment,
    journalRoot, namespaceId, siteGeneration, siteKey, tokenEnvironment} = site;
  if (version !== INSTALLED_GCS_SITE_VERSION || !wireText(credentialAuthorityId) ||
      !wireText(credentialKeyId) || !wireText(environment) || !wireText(namespaceId) ||
      !wireText(siteKey) || !wireText(credentialPrivateKeyPath) || !wireText(journalRoot) ||
      !wireText(tokenEnvironment) || typeof siteGeneration !== 'number' ||
      !Number.isSafeInteger(siteGeneration) || siteGeneration < 0) fail();
  const values = {credentialAuthorityId, credentialKeyId, credentialPrivateKeyPath, environment,
    journalRoot, namespaceId, siteKey, tokenEnvironment};
  for (const [field, value] of Object.entries(values)) {
    if (!validator.gcsInstalledSiteTextFieldValid(field, value, siteLimits.maxBytes)) fail();
  }
  return Object.freeze({version, credentialAuthorityId, credentialKeyId, credentialPrivateKeyPath,
    environment, journalRoot, namespaceId, siteGeneration, siteKey, tokenEnvironment});
}

export type InstalledGcsSiteProfile = Awaited<ReturnType<typeof readGcsSiteProfile>>;

export async function readInstalledGcsSite(path: string, read: ReadSite, validator: GcsInstalledSiteFieldValidator) {
  try {
    return await readGcsSiteProfile(path, read, validator);
  } catch (error) {
    const original = error as CleanupError;
    if (original?.cleanupHandle !== undefined || original?.cleanupPending === true) {
      throw Object.assign(new Error('InvalidInstalledGcsSite', {cause: error}), {
        code: 'InvalidInstalledGcsSite', cleanupHandle: original.cleanupHandle, cleanupPending: original.cleanupPending,
      });
    }
    if (original?.code === 'InvalidInstalledGcsSite') throw error;
    fail(error);
  }
}
