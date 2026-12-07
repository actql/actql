import {exchangeLimits, ownHttpByteRequest} from '../host-common/http-exchange.mjs';
import type {credentialHttpAdmission} from '../host-common/remote-credential-control.mjs';

type NonemptyText = (value: unknown) => value is string;
type Refusal = (code: string, cause?: unknown) => never;
type ScopeSelection = Readonly<{operation?: unknown; resourceOrigin?: unknown}>;
type RegisteredOperation = Readonly<{
  method?: unknown;
  path?: unknown;
  body?: unknown;
  bodyBytes?: unknown;
  bodyMediaType?: unknown;
  maxBodyBytes?: unknown;
  headers?: unknown;
  responseHeaders?: unknown;
}>;

// The unchanged default of the original request constructor below. Installed
// recipe assembly consumes this same bound instead of copying its number.
export const httpsCredentialDefaultRequestBytes = 1_048_576;

export function operationFor(operations: unknown, scope: ScopeSelection | null | undefined,
  maxRequestBytes: number, text: NonemptyText, fail: Refusal,
  admit: ReturnType<typeof credentialHttpAdmission>['clientCredentialHttpAdmission']) {
  if (!(operations instanceof Map) || !text(scope?.operation) ||
      !text(scope?.resourceOrigin)) {
    fail('InvalidRemoteCredentialOperation');
  }
  const operation = operations.get(scope.operation) as RegisteredOperation | null | undefined;
  if (operation === undefined || operation === null || typeof operation !== 'object') {
    fail('UnsupportedRemoteCredentialOperation');
  }
  const {method, path, body: inputBody, bodyBytes, bodyMediaType: mediaType, maxBodyBytes} = operation;
  if (!text(path) || typeof method !== 'string') fail('UnsupportedRemoteCredentialOperation');
  const requestLimit = Math.min(maxRequestBytes, httpsCredentialDefaultRequestBytes);
  const binary = bodyBytes !== undefined || mediaType !== undefined || maxBodyBytes !== undefined;
  let body = inputBody, bodyMediaType = 'application/json';
  try {
    if (binary) {
      // Reject the outer call mismatch before allocating the physical copy.
      // This is an independent transport ceiling, not proof of funding.
      if (typeof maxBodyBytes !== 'number' || !Number.isSafeInteger(maxBodyBytes) ||
          maxBodyBytes > maxRequestBytes) fail('InvalidRemoteCredentialOperation');
      const request = ownHttpByteRequest({method, path,
        body, bodyBytes, bodyMediaType: mediaType, maxBodyBytes: Math.min(maxBodyBytes, requestLimit)});
      body = request.bodyBytes;
      bodyMediaType = request.bodyMediaType as string;
    } else if (body !== undefined && typeof body !== 'string') {
      fail('InvalidRemoteCredentialOperation');
    }
  } catch (error) {
    fail((error as {code?: unknown} | null | undefined)?.code === 'InvalidHttpRequestMethod'
      ? 'UnsupportedRemoteCredentialOperation'
      : 'InvalidRemoteCredentialOperation', error);
  }
  const requestBytes = body === undefined ? 0 : Buffer.byteLength(body as string | Buffer);
  // Own the JS input before lending it to Common. Header sizes and the
  // reserved-name, target, method and body rules are decided there.
  if (requestBytes > httpsCredentialDefaultRequestBytes) fail('InvalidRemoteCredentialOperation');
  const {headers = [], responseHeaders: responseNames = []} = operation;
  if (!Array.isArray(headers) || headers.length > exchangeLimits.maxRequestHeaders) fail('InvalidHttpRequestHeaders');
  if (!Array.isArray(responseNames) || responseNames.length > exchangeLimits.maxObservedHeaders) fail('InvalidHttpResponseHeaderNames');
  const requestFields: (readonly [string, string])[] = [];
  for (let index = 0, size = headers.length; index < size; index++) {
    const entry = headers[index];
    if (!Array.isArray(entry) || entry.length !== 2) fail('InvalidHttpRequestHeaders');
    const name = entry[0], value = entry[1];
    if (typeof name !== 'string' || typeof value !== 'string') fail('InvalidHttpRequestHeaders');
    requestFields.push(Object.freeze([name, value]));
  }
  const responseHeaders: string[] = [];
  for (let index = 0, size = responseNames.length; index < size; index++) {
    const name = responseNames[index];
    if (typeof name !== 'string') fail('InvalidHttpResponseHeaderNames');
    responseHeaders.push(name);
  }
  const issue = admit(method, path, body !== undefined, requestBytes, requestLimit,
    requestFields.map(field => field[0]), requestFields.map(field => field[1]), responseHeaders);
  if (issue !== '') fail(issue);
  let origin: URL;
  try {
    origin = new URL(scope.resourceOrigin);
  } catch (error) {
    fail('InvalidRemoteCredentialOperation', error);
  }
  if (origin.protocol !== 'https:' || origin.origin !== scope.resourceOrigin ||
      origin.username !== '' || origin.password !== '') {
    fail('InvalidRemoteCredentialOperation');
  }
  return Object.freeze({
    method,
    hostname: origin.hostname,
    port: origin.port || undefined,
    path,
    body: body as string | Buffer | undefined,
    bodyMediaType,
    requestBytes,
    headers: Object.freeze(requestFields),
    responseHeaders: Object.freeze(responseHeaders),
  });
}
