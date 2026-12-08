import {inspectHttpBodyBytes} from '../host-common/http-exchange.mjs';
import {credentialDefaultRequestBytes} from '../host-common/credential-http-reserved.generated.mjs';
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
export const httpsCredentialDefaultRequestBytes = credentialDefaultRequestBytes;

export function operationFor(operations: unknown, scope: ScopeSelection | null | undefined,
  maxRequestBytes: number, text: NonemptyText, fail: Refusal,
  admission: Pick<ReturnType<typeof credentialHttpAdmission>,
    'clientCredentialHttpAdmission' | 'clientCredentialHttpHeaderCounts'>) {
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
  const binary = bodyBytes !== undefined || mediaType !== undefined || maxBodyBytes !== undefined;
  let binaryView: ReturnType<typeof inspectHttpBodyBytes> | undefined;
  let bodyMediaType = 'application/json';
  try {
    if (binary) {
      if (inputBody !== undefined || typeof maxBodyBytes !== 'number' || typeof mediaType !== 'string') {
        fail('InvalidRemoteCredentialOperation');
      }
      binaryView = inspectHttpBodyBytes(bodyBytes);
      bodyMediaType = mediaType;
    } else if (inputBody !== undefined && typeof inputBody !== 'string') {
      fail('InvalidRemoteCredentialOperation');
    }
  } catch (error) {
    fail('InvalidRemoteCredentialOperation', error);
  }
  const requestBytes = binaryView?.length ?? (typeof inputBody === 'string' ? Buffer.byteLength(inputBody) : 0);
  const requestFields: (readonly [string, string])[] = [];
  const responseHeaders: string[] = [];
  let body: string | Buffer | undefined = typeof inputBody === 'string' ? inputBody : undefined;
  const issue = admission.clientCredentialHttpAdmission(method, path, binary || inputBody !== undefined,
    requestBytes, maxRequestBytes, binary, typeof maxBodyBytes === 'number' ? maxBodyBytes : 0, bodyMediaType, () => {
      if (binaryView !== undefined) {
        try { body = binaryView.copy(); }
        catch (error) { fail('InvalidRemoteCredentialOperation', error); }
      }
      const {headers = [], responseHeaders: responseNames = []} = operation;
      if (!Array.isArray(headers)) fail('InvalidHttpRequestHeaders');
      if (!Array.isArray(responseNames)) fail('InvalidHttpResponseHeaderNames');
      const requestCount = headers.length, responseCount = responseNames.length;
      const countIssue = admission.clientCredentialHttpHeaderCounts(requestCount, responseCount);
      if (countIssue !== '') fail(countIssue);
      for (let index = 0; index < requestCount; index++) {
        const entry = headers[index];
        if (!Array.isArray(entry) || entry.length !== 2) fail('InvalidHttpRequestHeaders');
        const name = entry[0], value = entry[1];
        if (typeof name !== 'string' || typeof value !== 'string') fail('InvalidHttpRequestHeaders');
        requestFields.push(Object.freeze([name, value]));
      }
      for (let index = 0; index < responseCount; index++) {
        const name = responseNames[index];
        if (typeof name !== 'string') fail('InvalidHttpResponseHeaderNames');
        responseHeaders.push(name);
      }
      return [responseHeaders, ...requestFields];
    });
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
    body,
    bodyMediaType,
    requestBytes,
    headers: Object.freeze(requestFields),
    responseHeaders: Object.freeze(responseHeaders),
  });
}
