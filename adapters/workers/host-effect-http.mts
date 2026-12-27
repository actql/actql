import {credentialHttpBearerPrefix, credentialTokenFits, effectHttpOriginal, validCredentialGrantCid} from '@actql/client-wire';
import type {InstalledSdkPorts} from '../host-common/installed-sdk-port.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {prepareWorkerdFetch, type workerdHttp} from './host-http.mjs';

type EffectSite = NonNullable<ReturnType<InstalledSdkPorts['requestSite']>>;
type EffectRequest = Parameters<EffectSite['prepareAdoptedCreateHttp']>[0];
type EffectCredentialSelection = Readonly<{
  principal: string; connectorRegistration: string; resourceOrigin: string;
  namespaceId: string; environment: string; siteKey: string; siteGeneration: number;
  operation: string; grantCid: string; secretPath: string; expiresAtMilliseconds: number;
}>;
export type WorkerdEffectSecret = (selection: EffectCredentialSelection, signal: AbortSignal) =>
  string | undefined | Promise<string | undefined>;

const effectHttpSizing = Object.freeze({response_header_bytes: 16_384, response_read_quantum: 16_384, max_reads: 256});

function refuse(code: string): never {
  throw Object.assign(new Error(code), {code});
}

function checkHeaderExtent(fields: Iterable<readonly [string, string]>) {
  const encode = new TextEncoder();
  const limit = effectHttpSizing.response_header_bytes;
  let bytes = 0;
  for (const [name, value] of fields) {
    if (bytes + name.length + value.length > limit) refuse('InstalledEffectHeaderLimit');
    bytes += encode.encode(name).length + encode.encode(value).length;
    if (bytes > limit) refuse('InstalledEffectHeaderLimit');
  }
}

// The installed MoonBit Host feeds this physical port only through its
// adopted Effect and rechecks the current grant immediately before invoke.
export function bindWorkerdEffectHttp(host: Parameters<typeof workerdHttp>[0],
  resolveSecret: WorkerdEffectSecret, sourceSignal?: AbortSignal) {
  const stop = new AbortController();
  const signal = sourceSignal === undefined ? stop.signal : AbortSignal.any([sourceSignal, stop.signal]);
  return {
    effectHttpSizing,
    abort: () => {queueMicrotask(() => stop.abort());},
    async prepareAdoptedCreateHttp(request: EffectRequest) {
      const {origin, path, verb, body, url, headers, names, values, ca, response_headers,
        max_request_bytes, max_response_bytes, max_secret_bytes, grant_cid, expires_at_milliseconds} = request;
      checked(host.clientWorkerdHttp(ca !== undefined, false, false, max_response_bytes));
      if (!validCredentialGrantCid(grant_cid)) refuse('InvalidInstalledEffectCredentialOriginal');
      if (!Number.isSafeInteger(max_request_bytes) || max_request_bytes < 0 ||
          !Number.isSafeInteger(max_response_bytes) || max_response_bytes <= 0) refuse('ForeignInstalledEffectTransport');
      const secretPath = request.credential_environment ?? request.site_key;
      const match = effectHttpOriginal(origin, origin, path, verb, secretPath, body, max_request_bytes,
        headers.map(({name, value}) => [name, value] as const));
      const method = match?.(url, secretPath, verb, names, values, body);
      if (method === undefined) refuse('ForeignInstalledEffectTransport');
      const endpoint = new URL(url);
      if (endpoint.protocol !== 'https:' || endpoint.origin !== origin || endpoint.href !== url ||
          endpoint.username || endpoint.password || endpoint.hash) refuse('ForeignInstalledEffectTransport');
      if (body.length > max_request_bytes || new TextEncoder().encode(body).length > max_request_bytes) {
        refuse('ForeignInstalledEffectTransport');
      }
      const physicalHeaders = new Headers();
      names.forEach((name, i) => physicalHeaders.append(name, values[i]));
      const [authName, prefix] = request.authentication_name === undefined || request.authentication_prefix === undefined
        ? ['authorization', credentialHttpBearerPrefix()] : [request.authentication_name, request.authentication_prefix];
      if (physicalHeaders.has(authName)) refuse('ForeignInstalledEffectTransport');
      checkHeaderExtent(physicalHeaders);
      const remaining = expires_at_milliseconds - Date.now();
      if (!Number.isSafeInteger(remaining) || remaining <= 0) refuse('InstalledEffectCredentialExpired');
      signal.throwIfAborted();
      const live = AbortSignal.any([signal, AbortSignal.timeout(Math.min(remaining, 2_147_483_647))]);
      const token = await resolveSecret(Object.freeze({
        principal: request.principal, connectorRegistration: request.connector_registration, resourceOrigin: origin,
        namespaceId: request.namespace_id, environment: request.environment, siteKey: request.site_key,
        siteGeneration: request.site_generation, operation: request.operation, grantCid: grant_cid, secretPath,
        expiresAtMilliseconds: expires_at_milliseconds,
      }), live);
      live.throwIfAborted();
      if (Date.now() >= expires_at_milliseconds) refuse('InstalledEffectCredentialExpired');
      if (typeof token !== 'string' || !credentialTokenFits(token, max_secret_bytes)) {
        refuse('RemoteCredentialSecretUnavailable');
      }
      const authorization = prefix + token;
      physicalHeaders.set(authName, authorization);
      if (physicalHeaders.get(authName) !== authorization) refuse('ForeignInstalledEffectTransport');
      checkHeaderExtent(physicalHeaders);
      const controller = new AbortController();
      const outbound = new Request(endpoint, {method, headers: physicalHeaders,
        body: method === 'GET' || method === 'DELETE' ? undefined : body,
        redirect: 'manual', signal: controller.signal});
      const abort = () => controller.abort(signal.reason);
      signal.addEventListener('abort', abort, {once: true});
      const original = prepareWorkerdFetch(outbound, controller, expires_at_milliseconds,
        Math.min(max_response_bytes, effectHttpSizing.response_read_quantum), response_headers);
      return {
        async invoke() {
          const response = await original.invoke();
          const observed: [string, string][] = [];
          for (const name of response_headers) {
            const value = response.headers.get(name);
            if (value !== undefined) observed.push([name, value]);
          }
          checkHeaderExtent(observed);
          return response;
        },
        async cleanup() {
          const returned = await original.cleanup();
          if (returned) signal.removeEventListener('abort', abort);
          return returned;
        },
      };
    },
  } satisfies EffectSite;
}
