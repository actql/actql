// Physical adapter over the same portable request. No read approval, resource
// loan, dispatch claim, response ACK or retry permission is issued here.
import {checked} from '../../../host-common/runtime-result.mjs';
import {invokeScopedCredentialOperation} from '../../../host-common/owned-invocation-context.mjs';

import type {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';

type ResultRuntime = Readonly<{gcsComposeFailureCode(cause: unknown): string}>;
type BindingRuntime = ResultRuntime & Readonly<{
  gcsComposeBinding(target: unknown, maxSources: number, maxResultBytes: bigint): unknown;
}>;
type ComposeRuntime = ResultRuntime & Readonly<{
  gcsComposePrepare(binding: unknown, before: unknown, sources: unknown[], marker: string): unknown;
  gcsComposeProjection(binding: unknown, request: unknown, maxBytes: number): unknown;
  gcsComposeBody(binding: unknown, request: unknown): unknown;
  gcsComposeRecheck(binding: unknown, request: unknown, current: unknown, sources: unknown[]): unknown;
  gcsComposeResponseMatches(binding: unknown, request: unknown, observed: unknown): boolean;
  gcsComposeResponseProjection(binding: unknown, request: unknown, status: number,
    body: Uint8Array, maxBytes: number): unknown;
}>;
type ComposeRequest = Readonly<{origin: string; operation: string; method: string;
  path: string; body_byte_length: number}>;
type Prepare = Readonly<{moon: ComposeRuntime; binding: unknown; before: unknown;
  sources: readonly unknown[]; marker: string; maxProjectionBytes: number}>;
type Response = Awaited<ReturnType<typeof callHttpsCredentialResource>>;
type Observation = Readonly<{statusCode?: number; body?: unknown}>;
type Transport = Pick<Parameters<typeof invokeScopedCredentialOperation>[0], 'credential' | 'callResource' | 'signal'> &
  Readonly<{request: ComposeRequest; authorization?: Readonly<{scope?: Readonly<{
    resourceOrigin?: unknown; operation?: unknown
  }>}>; maxRequestBytes: number; maxResponseBytes: number}>;
const originals = new WeakMap<object, Readonly<{moon: ComposeRuntime; binding: unknown; handle: unknown}>>();
const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
const integer = (value: number) => Number.isSafeInteger(value) && value > 0 && value <= 2147483647;
const viewBacking = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(Uint8Array.prototype),
  'buffer')!.get!;
const viewLength = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(Uint8Array.prototype),
  'byteLength')!.get!;
const bufferLength = Object.getOwnPropertyDescriptor(ArrayBuffer.prototype, 'byteLength')!.get!;
function bytes(value: unknown): Uint8Array {
  try {
    if (!(value instanceof Uint8Array) || viewLength.call(value) > 2147483647) {
      fail('GcsInvalidComposeResponse');
    }
    // Reject concurrent SharedArrayBuffer writers; the same synchronous parse
    // must see the retained original response, not a moving byte projection.
    bufferLength.call(viewBacking.call(value));
  } catch { fail('GcsInvalidComposeResponse'); }
  return value as Uint8Array;
}
function abi(moon: ComposeRuntime, name: keyof ComposeRuntime) {
  if (typeof moon?.[name] !== 'function') fail('GcsComposeRuntimeUnavailable');
}
function result(moon: ResultRuntime, operation: () => unknown) {
  if (typeof moon?.gcsComposeFailureCode !== 'function') fail('GcsComposeRuntimeUnavailable');
  try { return checked(operation()); }
  catch (cause) {
    const failure = cause as {code?: unknown; cause?: unknown} | null | undefined;
    if (failure?.code !== 'MoonBitHostFailure') throw cause;
    const code = moon.gcsComposeFailureCode(failure.cause);
    throw Object.assign(new Error(code, {cause: failure.cause}), {code});
  }
}
const freeze = <T,>(value: T): T => {
  if (value !== null && typeof value === 'object') {
    Object.values(value).forEach(freeze);
    Object.freeze(value);
  }
  return value;
};

export function prepareGcsComposeBinding(moon: BindingRuntime, target: unknown,
  {maxSources, maxResultBytes}: Readonly<{maxSources: number; maxResultBytes: bigint}>) {
  if (!integer(maxSources) || maxSources > 32 || typeof maxResultBytes !== 'bigint' ||
      maxResultBytes < 0n || maxResultBytes > 5497558138880n) fail('GcsInvalidComposeLimits');
  if (typeof moon?.gcsComposeBinding !== 'function') fail('GcsComposeRuntimeUnavailable');
  return result(moon, () => moon.gcsComposeBinding(target, maxSources, maxResultBytes));
}

export function prepareOwnedGcsComposition({moon, binding, before, sources, marker,
  maxProjectionBytes}: Prepare) {
  if (!Array.isArray(sources) || sources.length < 1 || sources.length > 32 ||
      typeof marker !== 'string' || !integer(maxProjectionBytes)) fail('GcsInvalidComposeInput');
  if (typeof moon?.gcsComposePrepare !== 'function' ||
      typeof moon.gcsComposeProjection !== 'function') fail('GcsComposeRuntimeUnavailable');
  const handle = result(moon, () => moon.gcsComposePrepare(binding, before, [...sources], marker));
  const projection = result(moon, () => moon.gcsComposeProjection(binding, handle, maxProjectionBytes));
  const request: ComposeRequest = freeze(JSON.parse(projection as string));
  originals.set(request, Object.freeze({moon, binding, handle}));
  return request;
}

function original(request: object, binding?: unknown) {
  const owner = originals.get(request);
  if (owner === undefined || binding !== undefined && binding !== owner.binding) {
    fail('ForeignGcsComposeRequest');
  }
  return owner;
}

export function ownedGcsCompositionBody(request: object, binding?: unknown) {
  const owner = original(request, binding);
  abi(owner.moon, 'gcsComposeBody');
  return result(owner.moon, () => owner.moon.gcsComposeBody(owner.binding, owner.handle)) as string;
}

export function recheckOwnedGcsComposition(request: object, current: unknown, sources: readonly unknown[],
  binding?: unknown) {
  const owner = original(request, binding);
  abi(owner.moon, 'gcsComposeRecheck');
  if (!Array.isArray(sources) || sources.length < 1 || sources.length > 32) {
    fail('GcsInvalidComposeInput');
  }
  return result(owner.moon, () => owner.moon.gcsComposeRecheck(owner.binding, owner.handle,
    current, [...sources]));
}

export function ownedGcsCompositionResponseMatches(request: object, observed: unknown, binding?: unknown) {
  const owner = original(request, binding);
  abi(owner.moon, 'gcsComposeResponseMatches');
  return owner.moon.gcsComposeResponseMatches(owner.binding, owner.handle, observed);
}

// Exactly one invocation under the existing Effect's original durable claim.
// Reject/throw (including original cleanup facets) propagates without resend.
export async function sendOwnedGcsComposition({request, authorization, credential,
  callResource, maxRequestBytes, maxResponseBytes, signal}: Transport) {
  original(request);
  if (!integer(maxRequestBytes) || !integer(maxResponseBytes) ||
      request.body_byte_length > maxRequestBytes) fail('GcsInvalidComposeTransportLimits');
  if (authorization?.scope?.resourceOrigin !== request.origin ||
      authorization?.scope?.operation !== request.operation) fail('ForeignGcsComposeAuthorization');
  signal?.throwIfAborted();
  const response = await invokeScopedCredentialOperation({authorization, credential, callResource,
    operation: request.operation, method: request.method, path: request.path,
    body: ownedGcsCompositionBody(request), headers: [['accept', 'application/json']],
    responseHeaders: ['x-goog-generation', 'x-goog-metageneration'],
    maxRequestBytes, maxResponseBytes, signal}) as Response;
  return Object.freeze({observation: Object.freeze({useCid: response.useCid,
    accepted: response.accepted, statusCode: response.statusCode, body: response.body}),
    headers: response.headers});
}

// A later GET cannot classify an original send failure. This projection is for
// the separately authenticated same dispatch/retained direct response only.
export function projectOwnedGcsCompositionResponse(request: object,
  observation: Observation, maxProjectionBytes: number) {
  const owner = original(request);
  abi(owner.moon, 'gcsComposeResponseProjection');
  const status = observation?.statusCode;
  if (!integer(maxProjectionBytes) || !Number.isInteger(status) || status! < 100 || status! > 599 ||
      !(observation?.body instanceof Uint8Array)) fail('GcsInvalidComposeResponse');
  return freeze<unknown>(JSON.parse(result(owner.moon, () => owner.moon.gcsComposeResponseProjection(
    owner.binding, owner.handle, status!, bytes(observation.body), maxProjectionBytes)) as string));
}
