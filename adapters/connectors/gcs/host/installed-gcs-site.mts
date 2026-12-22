import {isAbsolute} from 'node:path';

export const INSTALLED_GCS_SITE_VERSION = 'actql-installed-gcs-site/0.1';
export const installedGcsResourceOrigin = 'https://storage.googleapis.com';
const siteLimits = Object.freeze({maxBytes: 1024 * 1024});
const siteKeys = ['version', 'credentialAuthorityId', 'credentialKeyId',
  'credentialPrivateKeyPath', 'environment', 'journalRoot', 'namespaceId',
  'siteGeneration', 'siteKey', 'tokenEnvironment'];
type ReadSite = (path: string, options: Readonly<{maxBytes: number}>) => unknown;
type CleanupError = {code?: unknown; cleanupHandle?: unknown; cleanupPending?: unknown} | null | undefined;

const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0 &&
  value.isWellFormed() && !/[\u0000-\u001f\u007f]/u.test(value);
const siteIdentityText = (value: unknown): value is string => text(value) && Buffer.byteLength(value) <= 256;
const absolute = (value: unknown): value is string => text(value) && isAbsolute(value);
const fail: (cause?: unknown) => never = cause => {
  throw Object.assign(new Error('InvalidInstalledGcsSite', {cause}), {code: 'InvalidInstalledGcsSite'});
};

function siteDocument(value: unknown): value is Record<string, unknown> {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) return false;
  const keys = Object.keys(value);
  return keys.length === siteKeys.length && keys.every(key => siteKeys.includes(key));
}

// The borrowed configuration reader owns the Site original. Checking this
// document neither opens its credential paths nor calls the provider.
export async function readGcsSiteProfile(path: string, read: ReadSite) {
  const site = await read(path, siteLimits);
  if (!siteDocument(site)) fail();
  const {version, credentialAuthorityId, credentialKeyId, credentialPrivateKeyPath, environment,
    journalRoot, namespaceId, siteGeneration, siteKey, tokenEnvironment} = site;
  if (version !== INSTALLED_GCS_SITE_VERSION || !siteIdentityText(credentialAuthorityId) ||
      !siteIdentityText(credentialKeyId) || !siteIdentityText(environment) || !siteIdentityText(namespaceId) ||
      !siteIdentityText(siteKey) || !absolute(credentialPrivateKeyPath) || !absolute(journalRoot) ||
      typeof siteGeneration !== 'number' || !Number.isSafeInteger(siteGeneration) || siteGeneration < 0 ||
      typeof tokenEnvironment !== 'string' || !/^[A-Z_][A-Z0-9_]{0,63}$/u.test(tokenEnvironment)) fail();
  return Object.freeze({version, credentialAuthorityId, credentialKeyId, credentialPrivateKeyPath,
    environment, journalRoot, namespaceId, siteGeneration, siteKey, tokenEnvironment});
}

export type InstalledGcsSiteProfile = Awaited<ReturnType<typeof readGcsSiteProfile>>;

export async function readInstalledGcsSite(path: string, read: ReadSite) {
  try {
    return await readGcsSiteProfile(path, read);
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
