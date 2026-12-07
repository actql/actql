// The common typed HTTP exchange between a provider's meaning (its MoonBit
// hooks or Node driver) and the physical credential resource. A provider
// selects the method, the exact path, query parameters, allowed non-secret
// request headers and body; this boundary assembles one exact request target
// and admits only the response headers an installation declared, under fixed
// caps. No secret passes here: the credential resource attaches it.
//
import {createRequire} from 'node:module';
import {types as nodeTypes} from 'node:util';
import {reservedCredentialHeaders} from './credential-http-reserved.generated.mjs';

type UncheckedRequest = {method: unknown; path: unknown; query?: unknown; headers?: unknown; body?: unknown};
type QueryConstruction = {maxQueryBytes?: number; maxTargetBytes?: number};
type HttpDraftBodyValidation = (method: string, present: boolean, requireBody: boolean) => string;
type HttpRequestHeaderValidation = (count: number, nameAt: (index: number) => string,
  valueAt: (index: number) => string) => string;
export type HttpRequestValidation = Readonly<{
  body?: HttpDraftBodyValidation;
  headers?: HttpRequestHeaderValidation;
  mediaType?: (value: string) => boolean;
  responseHeaderNames?: (names: readonly string[]) => boolean;
}>;

type CommonRequestValidation = {
  clientCredentialHttpDraftBody: HttpDraftBodyValidation;
  clientCredentialHttpRequestHeaders: HttpRequestHeaderValidation;
  clientCredentialHttpMediaType: NonNullable<HttpRequestValidation['mediaType']>;
  clientCredentialHttpResponseHeaderNames: NonNullable<HttpRequestValidation['responseHeaderNames']>;
};

const require = createRequire(import.meta.url);
let defaultValidation: CommonRequestValidation | undefined;
function commonRequestValidation() {
  // The authoring toolkit also imports the constants and reserved-name data
  // from this module. Request construction alone needs the shipped runtime.
  defaultValidation ??= require('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js') as
    CommonRequestValidation;
  return defaultValidation;
}

// Capture the Common methods used to construct a request before borrowing a
// credential. Installed invocations acquire the full policy from their control.
export function ownRuntimeRequestValidation(runtime: unknown): HttpRequestValidation | undefined {
  if (runtime === null || typeof runtime !== 'object' || nodeTypes.isProxy(runtime)) return undefined;
  function method<Type>(name: string): Type | undefined {
    const field = Object.getOwnPropertyDescriptor(runtime, name);
    return field && Object.hasOwn(field, 'value') && typeof field.value === 'function'
      ? Function.prototype.bind.call(field.value, runtime)
      : undefined;
  }
  const body = method<HttpDraftBodyValidation>('clientCredentialHttpDraftBody');
  const headers = method<HttpRequestHeaderValidation>('clientCredentialHttpRequestHeaders');
  if (body === undefined) return headers === undefined ? undefined : Object.freeze({headers});
  return headers === undefined ? Object.freeze({body}) : Object.freeze({body, headers});
}

const fail: (code: string) => never = code => {
  throw Object.assign(new Error(code), {code});
};

export const exchangeLimits = Object.freeze({
  maxRequestHeaders: 16,
  maxHeaderNameBytes: 64,
  maxHeaderValueBytes: 1024,
  maxQueryPairs: 32,
  maxQueryBytes: 4096,
  maxObservedHeaders: 16,
});

// The typed request and physical resource share one method/body policy. The
// typed boundary historically allows an absent POST/PATCH body; the physical
// resource requires it. PUT always requires a string; GET/DELETE never take
// one. This validates transport shape, not JSON or provider Effect meaning.
export function checkHttpRequestMethodBody(method: unknown, body: unknown,
  {requireBody = false, validate = commonRequestValidation().clientCredentialHttpDraftBody} = {}) {
  const issue = validate(typeof method === 'string' ? method : '', body !== undefined, requireBody);
  if (issue !== '') fail(issue);
  if (body !== undefined && typeof body !== 'string') fail('InvalidHttpRequestBody');
}

// Headers the credential resource owns, that carry credentials, or that
// reshape the connection. A provider never sets them, and an installation
// never declares them as observed response headers.
const reservedRequestHeaders = new Set(reservedCredentialHeaders);

// Allowed non-secret request headers, as ordered `[name, value]` pairs with
// lowercase names. `accept` may be replaced here; everything the resource
// owns is reserved.
export function ownRequestHeaders(headers: unknown = [], validate?: HttpRequestHeaderValidation) {
  if (!Array.isArray(headers)) fail('InvalidHttpRequestHeaders');
  const validateHeaders = validate ?? commonRequestValidation().clientCredentialHttpRequestHeaders;
  const owned: (readonly [string, string])[] = [];
  let pair: unknown[];
  let name: string;
  const issue = validateHeaders(headers.length, index => {
    const selected: unknown = headers[index];
    if (!Array.isArray(selected) || selected.length !== 2) fail('InvalidHttpRequestHeaders');
    const field: unknown = selected[0];
    if (typeof field !== 'string') fail('InvalidHttpRequestHeaders');
    pair = selected;
    name = field;
    return name;
  }, () => {
    const value: unknown = pair[1];
    if (typeof value !== 'string') fail('InvalidHttpRequestHeaders');
    owned.push(Object.freeze([name, value] as const));
    return value;
  });
  if (issue !== '') fail(issue);
  return Object.freeze(owned);
}

// RFC 3986 unreserved characters only; the credential resource re-checks the
// whole exact request target before sending.
const encodeComponent = (value: string) => encodeURIComponent(value)
  .replace(/[!'()*]/gu, character =>
    `%${character.charCodeAt(0).toString(16).toUpperCase()}`);

// Physical RFC 3986 encoding demand, before allocating encoded strings. Stop
// at the SAME owner's bound; this does not interpret provider query meaning.
function componentBytes(value: string, remaining: number) {
  let bytes = 0;
  for (const unit of value) {
    const point = unit.codePointAt(0)!;
    if (point >= 0xd800 && point <= 0xdfff) throw new URIError('URI malformed');
    bytes += /^[A-Za-z0-9._~-]$/u.test(unit) ? 1
      : point < 128 ? 3 : point < 2048 ? 6 : point < 65536 ? 9 : 12;
    if (bytes > remaining) fail('InvalidHttpRequestQuery');
  }
  return bytes;
}

// The exact request target: the provider's path plus its ordered query
// pairs, encoded here so that no caller text reaches the wire unencoded. A
// path that already carries its own encoded query (a provider-built locator)
// takes no further pairs; the credential resource re-checks the whole target.
export function requestTarget(path: unknown, query: unknown = [], {maxQueryBytes = exchangeLimits.maxQueryBytes, maxTargetBytes}: QueryConstruction = {}) {
  if (typeof path !== 'string' || path.length === 0) {
    fail('InvalidHttpRequestTarget');
  }
  // A selected installed Reader may supply its separately funded query
  // constructor bound. It is not the request-body bound or provider DATA.
  if (!Number.isSafeInteger(maxQueryBytes) || maxQueryBytes < 1 || maxQueryBytes > 2147483647 ||
      !Array.isArray(query) || query.length > exchangeLimits.maxQueryPairs) {
    fail('InvalidHttpRequestQuery');
  }
  if (maxTargetBytes !== undefined) {
    if (!Number.isSafeInteger(maxTargetBytes) || maxTargetBytes < 1 || maxTargetBytes > 2147483647 ||
        path.length > maxTargetBytes) fail('InvalidHttpRequestTarget');
    const pathBytes = Buffer.byteLength(path);
    if (pathBytes > maxTargetBytes) fail('InvalidHttpRequestTarget');
    if (query.length > 0) {
      // Include the separator before encoding any pair. The running query
      // guard below now bounds the complete result, not only the suffix.
      maxQueryBytes = Math.min(maxQueryBytes, maxTargetBytes - pathBytes - 1);
      if (maxQueryBytes < 1) fail('InvalidHttpRequestQuery');
    }
  } else if (arguments[2] !== undefined && Buffer.byteLength(path) > maxQueryBytes) {
    fail('InvalidHttpRequestTarget');
  }
  if (query.length === 0) return path;
  if (path.includes('?')) fail('InvalidHttpRequestTarget');
  let bytes = query.length - 1;
  const encoded = query.map((pair: unknown) => {
    if (!Array.isArray(pair) || pair.length !== 2) {
      fail('InvalidHttpRequestQuery');
    }
    const key = pair[0], value = pair[1];
    if (typeof key !== 'string' || !key || typeof value !== 'string') fail('InvalidHttpRequestQuery');
    bytes += 1 + componentBytes(key, maxQueryBytes - bytes - 1);
    bytes += componentBytes(value, maxQueryBytes - bytes);
    if (bytes > maxQueryBytes) fail('InvalidHttpRequestQuery');
    return `${encodeComponent(key)}=${encodeComponent(value)}`;
  }).join('&');
  if (Buffer.byteLength(encoded) > maxQueryBytes) {
    fail('InvalidHttpRequestQuery');
  }
  return `${path}?${encoded}`;
}

// One owned request: method, exact target, owned headers and an optional
// string body (POST/PATCH/PUT only).
export function ownHttpRequest({method, path, query, headers, body}: UncheckedRequest,
  queryConstruction?: QueryConstruction, validation?: HttpRequestValidation) {
  checkHttpRequestMethodBody(method, body, {validate: validation?.body});
  return Object.freeze({
    method,
    target: requestTarget(path, query, queryConstruction),
    headers: ownRequestHeaders(headers, validation?.headers),
    ...(body === undefined ? {} : {body}),
  });
}

const typedArrayPrototype: object = Object.getPrototypeOf(Uint8Array.prototype);
const viewByteLength = Object.getOwnPropertyDescriptor(typedArrayPrototype, 'byteLength')!.get as (this: unknown) => number;
const viewBacking = Object.getOwnPropertyDescriptor(typedArrayPrototype, 'buffer')!.get as (this: unknown) => unknown;
const arrayBufferByteLength = Object.getOwnPropertyDescriptor(ArrayBuffer.prototype, 'byteLength')!.get as (this: unknown) => number;
const copyViewBytes = Uint8Array.prototype.set;

// An explicitly bounded binary request is a separate transport shape. Keep
// the legacy String/JSON shape unchanged. Copy only the selected Uint8Array
// view, before any await or credential use; never decode/re-encode its bytes.
// These clamps are not a ContentRef issuer, original holding or reservation.
export function ownHttpByteRequest({method, path, query, headers, body,
  bodyBytes, bodyMediaType, maxBodyBytes}: UncheckedRequest & {bodyBytes?: unknown; bodyMediaType?: unknown; maxBodyBytes?: unknown},
  validation?: HttpRequestValidation) {
  if (body !== undefined ||
      !Number.isSafeInteger(maxBodyBytes) || (maxBodyBytes as number) < 0) fail('InvalidHttpRequestBody');
  const selected = inspectHttpBodyBytes(bodyBytes);
  if (selected.length > (maxBodyBytes as number)) fail('InvalidHttpRequestBody');
  const validateMediaType = validation?.mediaType ?? commonRequestValidation().clientCredentialHttpMediaType;
  if (typeof bodyMediaType !== 'string' || !validateMediaType(bodyMediaType)) {
    fail('InvalidHttpRequestBody');
  }
  // Keep the legacy request policy for callers outside the credential owner.
  const {body: _, ...request} = ownHttpRequest({method, path, query, headers, body: ''}, undefined, validation);
  return Object.freeze({...request, bodyBytes: selected.copy(), bodyMediaType, maxBodyBytes});
}

// Measure and copy the original JS view. Request policy remains with the
// caller so the credential owner can admit text and binary in one place.
export function inspectHttpBodyBytes(bodyBytes: unknown) {
  if (!(bodyBytes instanceof Uint8Array)) fail('InvalidHttpRequestBody');
  let length: number;
  try {
    // Intrinsic brands/lengths cannot be replaced by own JS properties. The
    // ArrayBuffer getter also refuses cross-realm SharedArrayBuffer backing.
    arrayBufferByteLength.call(viewBacking.call(bodyBytes));
    length = viewByteLength.call(bodyBytes);
  } catch { fail('InvalidHttpRequestBody'); }
  return {length, copy() {
    // The intervening property reads may resize or detach the original view.
    if (viewByteLength.call(bodyBytes) !== length) fail('InvalidHttpRequestBody');
    const owned = Buffer.allocUnsafeSlow(length);
    try { copyViewBytes.call(owned, bodyBytes); }
    catch { fail('InvalidHttpRequestBody'); }
    return owned;
  }};
}

// Whether a lowercase header name may be declared or set by a provider.
export function reservedHttpHeader(name: unknown) {
  return reservedRequestHeaders.has(name as string);
}

// The response header names an installation declared it reads. A reserved
// name refuses the declaration here, before any credential use or request.
export function ownResponseHeaderNames(names: unknown = [],
  validate?: (names: readonly string[]) => boolean) {
  if (!Array.isArray(names) || names.length > exchangeLimits.maxObservedHeaders) {
    fail('InvalidHttpResponseHeaderNames');
  }
  const owned = Array.from({length: names.length}, (_, index) => {
    const name: unknown = names[index];
    if (typeof name !== 'string') fail('InvalidHttpResponseHeaderNames');
    return name;
  });
  const validateNames = validate ?? commonRequestValidation().clientCredentialHttpResponseHeaderNames;
  if (!validateNames(owned)) fail('InvalidHttpResponseHeaderNames');
  return Object.freeze(owned);
}
