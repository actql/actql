import {credentialHttpRequestHeaderLimit} from '@actql/client-wire';
import {
  httpsCredentialAuthorizationPrefix, httpsCredentialResponseHeaderByteLimit, httpsCredentialResponseReadQuantum,
} from '../host-common/node-http-request-validation.mjs';
import {
  bindOriginalUndiciCredentialPort, standardOriginalModelAcquisitionLimits,
} from './original-model-http-transport.mjs';

type InstalledRequest = Readonly<{
  operation: string;
  origin: string;
  method: string;
  path: string;
  secretPath: string;
  headers: readonly (readonly [string, string])[];
  responseHeaders: readonly string[];
  body?: string;
  maxRequestBytes: number;
  maxResponseBytes: number;
}>;

type SiteCredential = Readonly<{
  scope: Readonly<Record<string, unknown>>;
  authentication?: Readonly<{name: string; prefix: string}>;
  maxSecretBytes: number;
  ca: unknown;
  resolveSecret(scope: Readonly<Record<string, unknown>>, signal: AbortSignal): unknown;
  now(): number;
}>;

type PreparedTransport = Pick<Awaited<ReturnType<ReturnType<typeof bindOriginalUndiciCredentialPort>>>,
  'invoke' | 'cleanup'>;

export const installedEffectHttpSizing = Object.freeze({
  response_header_bytes: httpsCredentialResponseHeaderByteLimit,
  response_read_quantum: httpsCredentialResponseReadQuantum,
  max_reads: standardOriginalModelAcquisitionLimits.maxReads,
});

export type InstalledEffectHttpExchange = Readonly<{
  prepare(url: string, secretPath: string, expiresAt: number, verb: string,
    names: readonly string[], values: readonly string[], body: string): Promise<PreparedTransport>;
  maxResponseBytes: number;
  readQuantum: number;
  maxReads: number;
  maxHeaderBytes: number;
  acquisitionLimits: typeof standardOriginalModelAcquisitionLimits;
}>;

function refuse(code: string): never {throw Object.assign(new Error(code), {code});}

// The caller has already selected the installed operation and retained its
// physical extent. The prepared callback matches data and lends transport.
export function bindInstalledEffectHttpExchange(request: InstalledRequest, credential: SiteCredential,
  grantCid: string, signal: AbortSignal, current: () => void): InstalledEffectHttpExchange {
  if (!/^sha256:[0-9a-f]{64}$/u.test(grantCid)) refuse('InvalidInstalledEffectCredentialOriginal');
  const {origin, path, method, operation, body, maxRequestBytes, maxResponseBytes} = request;
  if (!origin.startsWith('https://') || credential.scope.resourceOrigin !== origin ||
      (method !== 'GET' && method !== 'POST' && method !== 'PATCH' && method !== 'PUT' && method !== 'DELETE') ||
      (method === 'DELETE' && ((body !== undefined && body !== '') || maxRequestBytes !== 0))) {
    refuse('ForeignInstalledEffectTransport');
  }
  const trust = credential.ca;
  if (trust !== undefined && (!(trust instanceof Uint8Array) || trust.byteLength === 0)) {
    refuse('ForeignInstalledEffectTransport');
  }
  const ca = trust === undefined ? undefined : Buffer.from(trust.buffer, trust.byteOffset, trust.byteLength);
  const endpoint = origin + path;
  // Use the same header order as NativeCredentialExchangeRequest.
  const headers = [...request.headers];
  if (!headers.some(([name]) => name === 'accept')) headers.push(['accept', 'application/json']);
  if (method !== 'GET' && method !== 'DELETE') headers.push(['content-type', 'application/json']);
  const maxHeaderBytes = httpsCredentialResponseHeaderByteLimit;
  const readQuantum = Math.min(maxResponseBytes, httpsCredentialResponseReadQuantum);
  const maxReads = standardOriginalModelAcquisitionLimits.maxReads;
  const responseLimits = {maxBytes: maxResponseBytes, maxChunkBytes: readQuantum, maxChunks: maxReads,
    observedHeaders: request.responseHeaders, maxHeaderBytes};
  const prepare = async (url: string, secretPath: string, expiresAt: number, verb: string,
    names: readonly string[], values: readonly string[], wireBody: string) => {
    current();
    signal.throwIfAborted();
    if (url !== endpoint || verb !== method || wireBody !== (body ?? '') ||
        names.length !== headers.length || values.length !== headers.length ||
        !headers.every(([name, value], index) => names[index] === name && values[index] === value) ||
        secretPath !== request.secretPath) {
      refuse('ForeignInstalledEffectTransport');
    }
    const now = credential.now();
    if (!Number.isSafeInteger(now) || !Number.isSafeInteger(expiresAt) || expiresAt <= now) {
      refuse('InstalledEffectCredentialExpired');
    }
    const remaining = Math.min(expiresAt - now, 2_147_483_647);
    const live = AbortSignal.any([signal, AbortSignal.timeout(remaining)]);
    const controller = new AbortController();
    const abort = () => controller.abort(live.reason);
    live.addEventListener('abort', abort, {once: true});
    const assertCurrent = () => {
      current();
      live.throwIfAborted();
      const observed = credential.now();
      if (!Number.isSafeInteger(observed) || observed >= expiresAt) refuse('InstalledEffectCredentialExpired');
    };
    try {
      const prepareOriginal = bindOriginalUndiciCredentialPort({endpoint, origin, path, method, responseLimits,
        requestLimits: {maxBytes: Math.max(1, maxRequestBytes), maxHeaderBytes,
          maxHeaders: credentialHttpRequestHeaderLimit() + 3},
        physicalAcquisitionLimits: standardOriginalModelAcquisitionLimits,
        certificateAuthority: ca,
      }, controller,
        async (selection, expiresAtMilliseconds) => {
          const token = await credential.resolveSecret(Object.freeze({
            ...credential.scope, operation, grantCid, secretPath: selection, expiresAtMilliseconds,
          }), live);
          assertCurrent();
          if (typeof token !== 'string' || token.length > credential.maxSecretBytes || !/^[\x21-\x7e]+$/u.test(token)) {
            return refuse('RemoteCredentialSecretUnavailable');
          }
          const auth = credential.authentication ?? {name: 'authorization', prefix: httpsCredentialAuthorizationPrefix};
          return [auth.name, auth.prefix + token];
        });
      const transport = await prepareOriginal(url, secretPath, expiresAt, verb, [...names], [...values], wireBody);
      // From here the caller owns the original. Even a late cancellation has
      // to return this carrier so the existing Native cleanup can join it.
      let started = false, stopping = false;
      return Object.freeze({
        invoke() {
          if (started || stopping) refuse('InstalledEffectTransportUnavailable');
          assertCurrent();
          started = true;
          return transport.invoke();
        },
        async cleanup() {
          stopping = true;
          const stopped = await transport.cleanup();
          if (stopped) live.removeEventListener('abort', abort);
          return stopped;
        },
      });
    } catch (issue) {
      live.removeEventListener('abort', abort);
      throw issue;
    }
  };
  return Object.freeze({prepare, maxResponseBytes, readQuantum, maxReads, maxHeaderBytes,
    acquisitionLimits: standardOriginalModelAcquisitionLimits});
}

type InstalledCreateHttpRequest = Readonly<{
  origin: string;
  credential_environment?: string;
  authentication_name?: string;
  authentication_prefix?: string;
  resolve_command?: () => Promise<Uint8Array | undefined>;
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

export function bindInstalledCreateHttp(sourceSignal: AbortSignal, resolveSecret: unknown) {
  return {
    effectHttpSizing: installedEffectHttpSizing,
    async prepareAdoptedCreateHttp({
      origin, credential_environment, authentication_name, authentication_prefix, resolve_command, ca,
      max_secret_bytes, max_response_bytes, url, path,
      operation, max_request_bytes, grant_cid, expires_at_milliseconds,
      principal, connector_registration, namespace_id, environment, site_key, site_generation,
      verb, headers, response_headers, names, values, body,
    }: InstalledCreateHttpRequest) {
      if (resolveSecret !== undefined && typeof resolveSecret !== 'function') {
        throw new TypeError('InstalledEffectCredentialSelectionUnavailable');
      }
      const credentialReference = credential_environment ?? site_key;
      const credential = {
        scope: {principal, connectorRegistration: connector_registration, resourceOrigin: origin,
          namespaceId: namespace_id, environment, siteKey: site_key, siteGeneration: site_generation},
        authentication: authentication_name === undefined || authentication_prefix === undefined
          ? undefined : {name: authentication_name, prefix: authentication_prefix},
        ca, maxSecretBytes: max_secret_bytes, now: Date.now,
        async resolveSecret(scope: Readonly<Record<string, unknown>>, signal: AbortSignal) {
          if (resolveSecret !== undefined) return resolveSecret(scope, signal);
          if (credential_environment !== undefined) return process.env[credential_environment];
          const token = await resolve_command?.();
          if (token === undefined) return undefined;
          try {
            signal.throwIfAborted();
            return new TextDecoder('utf-8', {fatal: true}).decode(token);
          } finally {
            token.fill(0);
          }
        },
      };
      const exchange = bindInstalledEffectHttpExchange({
        origin, path, method: verb, operation,
        secretPath: credentialReference,
        headers: headers.map(({name, value}) => [name, value] as const),
        responseHeaders: response_headers,
        body, maxRequestBytes: max_request_bytes, maxResponseBytes: max_response_bytes,
      }, credential, grant_cid, sourceSignal, () => sourceSignal.throwIfAborted());
      return exchange.prepare(url, credentialReference,
        expires_at_milliseconds, verb, names, values, body);
    },
  };
}
