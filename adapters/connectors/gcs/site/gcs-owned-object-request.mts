// Physical projections borrow their original provider handles. DTO equality,
// a copied marker, or a successful projection is not a permission or receipt.
import {createHash} from 'node:crypto';
import {checked} from '../../../host-common/runtime-result.mjs';
import {runtimePair} from '../../../host-common/compiler-binding.generated.mjs';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {invokeScopedCredentialOperation} from
  '../../../host-common/owned-invocation-context.mjs';
import {openHttpsCredentialBinding, closeHttpsCredentialBinding} from
  '../../../site-node/https-credential-resource.mjs';

import type {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';

type ResultRuntime = Readonly<{gcsObjectFailureCode(cause: unknown): string}>;
type MetadataLimits = Readonly<{maxBytes: number; maxNodes: number; maxDepth: number; maxEntries: number}>;
type MetadataArguments = [bytes: number, nodes: number, depth: number, entries: number];
type MetadataBinding = Readonly<{kind: string; bucket: string; prefix: string; catalogCid: string;
  installationCid: string; contractCid: string; permissions: readonly string[]; metadata: MetadataLimits;
  maxPathBytes: number; maxBodyBytes: number; maxIdentityBytes: number}>;
type MetadataRuntime = ResultRuntime & Readonly<{
  gcsObjectMutationBinding(kind: string, bucket: string, prefix: string, catalogCid: string,
    installationCid: string, contractCid: string, permissions: readonly string[],
    ...bounds: [...MetadataArguments, path: number, body: number, identity: number]): unknown;
  gcsObjectMetadata(bytes: Uint8Array, bucket: string, prefix: string, name: string | undefined,
    ...bounds: MetadataArguments): unknown;
  gcsObjectMetadataJson(original: unknown, ...bounds: MetadataArguments): unknown;
}>;
type HeaderPairs = readonly (readonly [string, string])[];
type RuntimeHeader = ReturnType<typeof runtimePair<string, string>>;
type Observation = Readonly<{useCid?: string; accepted?: boolean; statusCode?: number; body?: unknown}>;
type TargetResponse = Readonly<{observation?: Observation; headers?: HeaderPairs}>;
type OriginalTargetResponse = Readonly<{
  observation: Readonly<{useCid: string; accepted?: boolean; statusCode?: number; body: Uint8Array}>;
  headers: HeaderPairs;
}>;
type Response = Awaited<ReturnType<typeof callHttpsCredentialResource>>;
type ReadRuntime = ResultRuntime & Readonly<{
  gcsObjectMetadataPath(binding: unknown, name: string): unknown;
  gcsObjectMetadataMaxBytes(binding: unknown): number;
  gcsObjectTargetObservation(binding: unknown, name: string, status: number, body: Uint8Array,
    headers: RuntimeHeader[]): unknown;
}>;
type ObjectRuntime = ReadRuntime & Readonly<{
  gcsObjectMutationKind(binding: unknown): string;
  gcsObjectRequestProjection(binding: unknown, request: unknown, maxBytes: number): unknown;
  gcsObjectRequestBody(binding: unknown, request: unknown): unknown;
  gcsObjectRequestChanges(binding: unknown, request: unknown): unknown;
  gcsObjectPreparePatch(binding: unknown, original: unknown, changes: Uint8Array, marker: string): unknown;
  gcsObjectPrepareEffectPatch(binding: unknown, original: unknown, changes: Uint8Array, marker: string): unknown;
  gcsObjectPrepareDelete(binding: unknown, original: unknown): unknown;
  gcsObjectRestoreMutationValue(binding: unknown, name: string, status: number, headers: RuntimeHeader[],
    response: Uint8Array, responseSha256: string, changes: Uint8Array, body: string, requestCid: string): unknown;
  gcsObjectCheckPatchInput(binding: unknown, changes: Uint8Array, marker: string, effectValue: boolean): unknown;
  gcsObjectPatchEffectTarget(binding: unknown, request: unknown, maxBytes: number): unknown;
  gcsObjectDeleteEffectTarget(binding: unknown, request: unknown, maxBytes: number): unknown;
  gcsObjectRecheck(binding: unknown, request: unknown, current: unknown): unknown;
  gcsObjectResponseMatches(binding: unknown, request: unknown, observation: unknown): boolean;
  gcsObjectResponseProjection(binding: unknown, request: unknown, status: number, body: Uint8Array,
    maxBytes: number): unknown;
}>;
type RegisteredDeleteRuntime = ObjectRuntime & Readonly<{
  gcsObjectTargetVersionCid(original: unknown): string;
  gcsObjectRestoreDeleteRecovery(binding: unknown, wire: string, maxBytes: number): unknown;
}>;
type Projection = Readonly<{request_cid: string; origin: string; operation: string; method: string;
  path: string; has_body: boolean; original_response_sha256: string; before: Readonly<{name: string}>}>;
type ObjectRequest = Projection & Readonly<{body: string; value: unknown}>;
type Original = Readonly<{moon: ObjectRuntime; binding: unknown; handle: unknown;
  lifetime?: {retiring: boolean}; previewCurrent?: () => void;
  deleteRecoveryOriginal?: () => Readonly<{
    name: string; response: OriginalTargetResponse;
  }>;
}>;
type PrepareDelete = Readonly<{moon: ObjectRuntime; binding: unknown; original: unknown; maxProjectionBytes: number}>;
type PreparePatch = PrepareDelete & Readonly<{value: unknown; marker: string}>;
type Restore = Readonly<{moon: ObjectRuntime; binding: unknown; name: string;
  responseStatus: number; responseHeaders: HeaderPairs; responseBytes: Uint8Array; responseSha256: string;
  changesBytes: Uint8Array; body: string; requestCid: string; maxProjectionBytes: number}>;
type Authorization = Readonly<{scope?: Readonly<{resourceOrigin?: unknown; operation?: unknown}>}> | undefined;
type Invocation = Pick<Parameters<typeof invokeScopedCredentialOperation>[0], 'credential' | 'callResource' | 'signal'> &
  Readonly<{authorization: Authorization; maxRequestBytes: number}>;
type ReadTarget = Invocation & Readonly<{moon: ReadRuntime; binding: unknown; name: string}>;
type Send = Invocation & Readonly<{request: ObjectRequest; maxResponseBytes: number}>;
type OpenBinding = Parameters<typeof openHttpsCredentialBinding>[0];
type Credential = Omit<OpenBinding, 'scope' | 'maxSecretBytes'> & {binding?: unknown};
type MutationChild = Omit<Invocation, 'authorization' | 'credential'> & Readonly<{
  moon: ObjectRuntime; binding: unknown; kind: 'patch_metadata' | 'delete'; name: string;
  value: unknown; marker?: string; maxProjectionBytes: number; maxSecretBytes: number;
  credential: Credential; authorizationForRow(): Authorization | PromiseLike<Authorization>;
  assertCurrent(): unknown; valueEncoding?: 'source_json' | 'effect_value';
}>;
type ChildConfiguration = MutationChild & Required<Pick<MutationChild, 'valueEncoding'>>;
type Prepared = Readonly<{request: ObjectRequest; requestCid: string}>;
type Cleanup = Readonly<{status?: () => {pending?: unknown}; retry?: () => unknown}>;
type PreparationFailure = Readonly<{cleanupHandle?: Cleanup; cleanupPending?: boolean}> | null | undefined;

const originals = new WeakMap<ObjectRequest, Original>();
const targetRequestHeaders = Object.freeze([['accept', 'application/json'], ['accept-encoding', 'identity']] as const);
const targetResponseHeaders = Object.freeze(['content-encoding', 'x-goog-generation', 'x-goog-metageneration']);
const wire = (value: unknown) => canonicalJson(value, {dataKeys: true});
const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
const integer = (value: unknown, minimum = 1): value is number => Number.isSafeInteger(value) &&
  (value as number) >= minimum && (value as number) <= 2147483647;
const viewBacking = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(Uint8Array.prototype),
  'buffer')!.get!;
const viewLength = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(Uint8Array.prototype),
  'byteLength')!.get!;
const bufferLength = Object.getOwnPropertyDescriptor(ArrayBuffer.prototype, 'byteLength')!.get!;
const freeze = <T,>(value: T): T => {
  if (value !== null && typeof value === 'object') {
    for (const child of Object.values(value)) freeze(child);
    Object.freeze(value);
  }
  return value;
};

export function gcsOwnedResult(moon: ResultRuntime, result: unknown) {
  try { return checked(result); }
  catch (failure) {
    if ((failure as {code?: unknown} | null | undefined)?.code !== 'MoonBitHostFailure') throw failure;
    const code = moon.gcsObjectFailureCode((failure as {cause?: unknown}).cause);
    throw Object.assign(new Error(code, {cause: (failure as {cause?: unknown}).cause}), {code});
  }
}

function metadataArguments(limits: MetadataLimits): MetadataArguments {
  if (!limits || !integer(limits.maxBytes) || !integer(limits.maxNodes) ||
      !integer(limits.maxDepth) || !integer(limits.maxEntries, 0)) {
    fail('InvalidGcsObjectAbiLimits');
  }
  return [limits.maxBytes, limits.maxNodes, limits.maxDepth, limits.maxEntries];
}

export function prepareGcsObjectBinding(moon: Pick<MetadataRuntime, 'gcsObjectMutationBinding' | 'gcsObjectFailureCode'>, {kind, bucket, prefix, catalogCid,
  installationCid, contractCid, permissions, metadata, maxPathBytes,
  maxBodyBytes, maxIdentityBytes}: MetadataBinding) {
  if ([kind, bucket, prefix, catalogCid, installationCid, contractCid]
    .some(value => typeof value !== 'string') || !Array.isArray(permissions) ||
      permissions.some(value => typeof value !== 'string')) {
    fail('InvalidGcsObjectAbiBinding');
  }
  if (![maxPathBytes, maxBodyBytes, maxIdentityBytes].every(value => integer(value))) {
    fail('InvalidGcsObjectAbiLimits');
  }
  return gcsOwnedResult(moon, moon.gcsObjectMutationBinding(kind, bucket, prefix,
    catalogCid, installationCid, contractCid, permissions, ...metadataArguments(metadata),
    maxPathBytes, maxBodyBytes, maxIdentityBytes));
}

export function admitGcsObjectMetadata(moon: Pick<MetadataRuntime, 'gcsObjectMetadata' | 'gcsObjectFailureCode'>,
  {bytes, bucket, prefix, name, limits}: Readonly<{bytes: Uint8Array; bucket: string; prefix: string;
    name?: string; limits: MetadataLimits}>) {
  return gcsOwnedResult(moon, moon.gcsObjectMetadata(bytes, bucket, prefix, name,
    ...metadataArguments(limits)));
}

export function projectGcsObjectMetadata(moon: Pick<MetadataRuntime, 'gcsObjectMetadataJson' | 'gcsObjectFailureCode'>,
  original: unknown, limits: MetadataLimits) {
  return freeze<unknown>(JSON.parse(gcsOwnedResult(moon, moon.gcsObjectMetadataJson(original,
    ...metadataArguments(limits))) as string));
}

export function projectOwnedGcsObjectRequest(moon: ObjectRuntime, binding: unknown, handle: unknown,
  maxProjectionBytes: number) {
  if (!integer(maxProjectionBytes)) fail('InvalidGcsObjectAbiLimits');
  const projection: Projection = JSON.parse(gcsOwnedResult(moon,
    moon.gcsObjectRequestProjection(binding, handle, maxProjectionBytes)) as string);
  const body = gcsOwnedResult(moon, moon.gcsObjectRequestBody(binding, handle)) as string;
  const value: unknown = JSON.parse(gcsOwnedResult(moon, moon.gcsObjectRequestChanges(binding, handle)) as string);
  const request = freeze({...projection, body, value});
  originals.set(request, Object.freeze({moon, binding, handle}));
  return request;
}

export function prepareOwnedGcsMetadataPatch({moon, binding, original, value,
  marker, maxProjectionBytes}: PreparePatch) {
  const handle = gcsOwnedResult(moon, moon.gcsObjectPreparePatch(binding, original,
    Buffer.from(wire(value), 'utf8'), marker));
  return projectOwnedGcsObjectRequest(moon, binding, handle, maxProjectionBytes);
}

// Installed Effect input already carries the existing typed Value wire. Its
// Json envelope is admitted by the same portable Value/GCS owners, never
// unwrapped or guessed from arbitrary JavaScript objects at this boundary.
export function prepareOwnedGcsEffectMetadataPatch({moon, binding, original, value,
  marker, maxProjectionBytes}: PreparePatch) {
  if (typeof moon?.gcsObjectPrepareEffectPatch !== 'function') {
    fail('GcsOriginalMutationPreparationUnavailable');
  }
  const handle = gcsOwnedResult(moon, moon.gcsObjectPrepareEffectPatch(binding, original,
    Buffer.from(wire(value), 'utf8'), marker));
  return projectOwnedGcsObjectRequest(moon, binding, handle, maxProjectionBytes);
}

export function prepareOwnedGcsObjectDelete({moon, binding, original, maxProjectionBytes}: PrepareDelete) {
  const handle = gcsOwnedResult(moon, moon.gcsObjectPrepareDelete(binding, original));
  return projectOwnedGcsObjectRequest(moon, binding, handle, maxProjectionBytes);
}

// The existing capture/Store Owner authenticates this exact retained material
// before calling. Restore only new local binding membership: no live child,
// current fence, dispatch claim, fresh marker or replacement GET is issued.
export function restoreOwnedGcsObjectMutationRequest({moon, binding, name,
  responseStatus, responseHeaders, responseBytes, responseSha256,
  changesBytes, body, requestCid, maxProjectionBytes}: Restore) {
  if (typeof moon?.gcsObjectRestoreMutationValue !== 'function') {
    fail('GcsOriginalMutationRecoveryUnavailable');
  }
  if (!integer(maxProjectionBytes) || typeof name !== 'string' ||
      !Number.isInteger(responseStatus) || responseStatus < 100 || responseStatus > 599 ||
      typeof responseSha256 !== 'string' || typeof body !== 'string' ||
      typeof requestCid !== 'string' || !Array.isArray(responseHeaders) ||
      responseHeaders.length > 3 || responseHeaders.some(pair =>
        !Array.isArray(pair) || pair.length !== 2 ||
        typeof pair[0] !== 'string' || typeof pair[1] !== 'string')) {
    fail('InvalidGcsObjectRecovery');
  }
  // These synchronous Core inputs may borrow ordinary byte backing, never a
  // concurrently mutable shared backing. Core keeps the existing byte/tree/
  // body limits and checks the separately retained hash before interpretation.
  try {
    for (const bytes of [responseBytes, changesBytes]) {
      if (!(bytes instanceof Uint8Array) || viewLength.call(bytes) > 2147483647) {
        fail('InvalidGcsObjectRecovery');
      }
      bufferLength.call(viewBacking.call(bytes));
    }
  } catch { fail('InvalidGcsObjectRecovery'); }
  const handle = gcsOwnedResult(moon, moon.gcsObjectRestoreMutationValue(binding,
    name, responseStatus, responseHeaders.map(([key, value]) => runtimePair(key, value)),
    responseBytes, responseSha256, changesBytes, body, requestCid));
  return projectOwnedGcsObjectRequest(moon, binding, handle, maxProjectionBytes);
}

// Retain the same raw response before this DATA interpretation. Port fields
// are observations, not Account authority or a physical-response cleanup ACK.
export function admitGcsObjectTargetObservation(moon: ReadRuntime, binding: unknown, name: string, response: TargetResponse) {
  const observation = response?.observation;
  if (typeof moon?.gcsObjectTargetObservation !== 'function') {
    fail('GcsObjectTargetObservationUnavailable');
  }
  if (typeof name !== 'string' || observation?.accepted !== true ||
      !/^sha256:[0-9a-f]{64}$/u.test(observation.useCid ?? '') ||
      !integer(observation.statusCode, 100) || observation.statusCode > 599 ||
      !Array.isArray(response?.headers) || response.headers.length > 3 ||
      response.headers.some(pair => !Array.isArray(pair) || pair.length !== 2 ||
        typeof pair[0] !== 'string' || typeof pair[1] !== 'string')) {
    fail('GcsInvalidObjectTargetReadObservation');
  }
  const body = observation.body;
  try {
    if (!(body instanceof Uint8Array) || viewLength.call(body) > 2147483647) {
      fail('GcsInvalidObjectTargetReadObservation');
    }
    bufferLength.call(viewBacking.call(body));
  } catch { fail('GcsInvalidObjectTargetReadObservation'); }
  return gcsOwnedResult(moon, moon.gcsObjectTargetObservation(binding, name,
    observation.statusCode, body, response.headers.map(([key, value]) => runtimePair(key, value))));
}

// The existing Effect/capture Owner supplies funding and the original read
// approval before this call, retains the response before interpretation, and
// keeps cleanup pending through the final physical borrower. No local retry.
export async function readGcsObjectTarget({moon, binding, name, authorization,
  credential, callResource, maxRequestBytes, signal}: ReadTarget) {
  if (typeof name !== 'string' || !integer(maxRequestBytes)) fail('GcsInvalidObjectTargetRead');
  if (typeof moon?.gcsObjectMetadataPath !== 'function' ||
      typeof moon?.gcsObjectMetadataMaxBytes !== 'function') fail('GcsObjectTargetReadUnavailable');
  const path = gcsOwnedResult(moon, moon.gcsObjectMetadataPath(binding, name)) as string;
  const maxResponseBytes = moon.gcsObjectMetadataMaxBytes(binding);
  if (!integer(maxResponseBytes)) fail('GcsInvalidObjectTargetRead');
  if (authorization?.scope?.resourceOrigin !== 'https://storage.googleapis.com' ||
      authorization?.scope?.operation !== 'gcs:file:read') fail('ForeignGcsObjectTargetReadAuthorization');
  signal?.throwIfAborted();
  const response = await invokeScopedCredentialOperation({authorization, credential,
    callResource, operation: 'gcs:file:read', method: 'GET', path,
    headers: targetRequestHeaders,
    responseHeaders: targetResponseHeaders,
    maxRequestBytes, maxResponseBytes, signal}) as Response;
  return Object.freeze({observation: Object.freeze({useCid: response.useCid,
    accepted: response.accepted, statusCode: response.statusCode, body: response.body}),
    headers: response.headers});
}

function originalRequest(request: ObjectRequest, binding?: unknown) {
  const original = originals.get(request);
  if (original === undefined || original.lifetime?.retiring) fail('ForeignGcsObjectRequest');
  const {moon, handle} = original;
  // This same-object borrow is checked by the portable provider Owner. A JS
  // copy, equal body/CID or changed permission binding cannot substitute it.
  gcsOwnedResult(moon, moon.gcsObjectRequestBody(binding ?? original.binding, handle));
  return original;
}

// Common owns the funded GET and the original response aliases. This
// projection can issue the conditional request only while that loan is current.
export function prepareRegisteredGcsDeleteFromTarget({moon, binding, name, response, maxProjectionBytes, current}:
  Omit<PrepareDelete, 'original'> & Readonly<{
    name: string; response: OriginalTargetResponse; current(): void;
  }>) {
  current();
  const original = admitManagedGcsDeleteTarget(moon, binding, name, response);
  const request = prepareOwnedGcsObjectDelete({moon, binding, original, maxProjectionBytes});
  current();
  const owned = originalRequest(request, binding);
  originals.set(request, Object.freeze({...owned, previewCurrent: current,
    deleteRecoveryOriginal: () => {
      current();
      return {name, response};
    }}));
  return request;
}

function admitManagedGcsDeleteTarget(moon: ObjectRuntime, binding: unknown, name: string,
  {observation, headers}: OriginalTargetResponse) {
  if (moon.gcsObjectMutationKind(binding) !== 'delete') fail('GcsInvalidObjectBinding');
  // The Common continuation projects a response after its credential-use
  // admission. It may omit that admission flag in the physical observation.
  return admitGcsObjectTargetObservation(moon, binding, name,
    {observation: {accepted: true, ...observation}, headers});
}

export function registeredGcsDeleteHttp({moon, binding, secretPath}: Readonly<{
  moon: RegisteredDeleteRuntime; binding: unknown; secretPath: string;
}>) {
  const targetForName = (name: string) => Object.freeze({
    method: 'GET' as const,
    path: gcsOwnedResult(moon, moon.gcsObjectMetadataPath(binding, name)) as string,
    headers: targetRequestHeaders,
    responseHeaders: targetResponseHeaders,
    project(observation: OriginalTargetResponse['observation'], headers: HeaderPairs) {
      const original = admitManagedGcsDeleteTarget(moon, binding, name, {observation, headers});
      return Object.freeze({versionCid: moon.gcsObjectTargetVersionCid(original)});
    },
  });
  const requestFor = (candidate: unknown) => {
    const request = candidate as ObjectRequest;
    originalRequest(request, binding).previewCurrent?.();
    if (request.operation !== 'gcs:object:delete' || request.method !== 'DELETE' ||
        request.has_body || request.body !== '') fail('GcsInvalidObjectBinding');
    return request;
  };
  return Object.freeze({secretPath, targetForName,
    targetName(candidate: unknown) {return requestFor(candidate).before.name;},
    target(candidate: unknown) {return targetForName(requestFor(candidate).before.name);},
    write(candidate: unknown) {
      const {path} = requestFor(candidate);
      return Object.freeze({method: 'DELETE', path, body: ''});
    },
  });
}

export function restoreRegisteredGcsDelete({moon, binding, wire, maxBytes, maxProjectionBytes}:
  Omit<PrepareDelete, 'moon' | 'original'> & Readonly<{
    moon: RegisteredDeleteRuntime; wire: string; maxBytes: number;
  }>) {
  if (typeof wire !== 'string' || !integer(maxBytes)) fail('InvalidGcsObjectRecovery');
  const request = gcsOwnedResult(moon, moon.gcsObjectRestoreDeleteRecovery(binding, wire, maxBytes));
  return projectOwnedGcsObjectRequest(moon, binding, request, maxProjectionBytes);
}

// The original installed capture retains this child before prepare(). Its
// caller must already own the real read/preparation envelope: these clamps
// and this Credential binding do not reserve material or issue approval.
// No normal installer selects this child without that original supplier.
export function createGcsMutationRequestChild({moon, binding, kind, name, value,
  marker, maxProjectionBytes, maxRequestBytes, maxSecretBytes, credential,
  callResource, authorizationForRow, assertCurrent, signal, valueEncoding = 'source_json'}: MutationChild) {
  const lifetime = {retiring: false};
  let configuration: ChildConfiguration | undefined = {moon, binding, kind, name, value, marker,
    maxProjectionBytes, maxRequestBytes, maxSecretBytes, credential,
    callResource, authorizationForRow, assertCurrent, signal, valueEncoding};
  let preparing = false, prepared: Prepared | undefined;
  let response: Awaited<ReturnType<typeof readGcsObjectTarget>> | undefined;
  let physicalBinding: ReturnType<typeof openHttpsCredentialBinding> | undefined;
  let changes: Buffer | undefined, credentialSnapshot: Credential | undefined;
  let preparation: Promise<Prepared> | undefined, releaseFlight: Promise<boolean> | undefined;
  let retired = false;
  let fencePending = false, fenceFlight: Promise<void> | undefined;
  let failure: unknown, cleanup: Cleanup | undefined;
  let cleanupStatus: Cleanup['status'], cleanupRetry: Cleanup['retry'];
  let invalidCleanup = false, failed = false;
  const unavailable: () => never = () => fail('GcsOriginalMutationPreparationUnavailable');
  const current = (original: ChildConfiguration) => {
    if (lifetime.retiring || configuration !== original) unavailable();
    original.signal?.throwIfAborted();
    const result = original.assertCurrent();
    if (result !== undefined) {
      if (typeof (result as {then?: unknown} | null)?.then === 'function') {
        // An invalid asynchronous fence is still an outstanding borrower.
        // Refuse admission without dropping that same pending continuation.
        fencePending = true;
        fenceFlight = Promise.resolve(result).then(
          () => { fencePending = false;fenceFlight = undefined; },
          () => { fencePending = false;fenceFlight = undefined; });
      }
      unavailable();
    }
    if (lifetime.retiring || configuration !== original) unavailable();
    original.signal?.throwIfAborted();
  };
  const rememberFailure = (primary: unknown) => {
    failed = true;
    failure = primary;
    // Diagnostic property access must not replace the original thrown value.
    // A malformed/throwing cleanup facet stays pending, not assumed absent.
    try {
      cleanup = (primary as PreparationFailure)?.cleanupHandle;
      if (cleanup !== undefined) {
        cleanupStatus = cleanup?.status;
        cleanupRetry = cleanup?.retry;
        invalidCleanup = typeof cleanupStatus !== 'function' || typeof cleanupRetry !== 'function';
      } else if ((primary as PreparationFailure)?.cleanupPending === true) invalidCleanup = true;
    } catch { invalidCleanup = true; }
  };
  const release = () => {
    lifetime.retiring = true;
    if (retired) return Promise.resolve(false);
    if (releaseFlight !== undefined) return releaseFlight;
    releaseFlight = (async () => {
      let closed = true;
      // Drive only this original Credential binding, even while its prepare
      // Promise remains unresolved. Pending close is never physical ACK.
      if (physicalBinding !== undefined) {
        closed = closeHttpsCredentialBinding(physicalBinding) === 'closed';
      }
      if (preparing || fencePending || !closed || invalidCleanup) return false;
      if (cleanup !== undefined) {
        if (Reflect.apply(cleanupStatus!, cleanup, [])?.pending !== false) {
          if (await Reflect.apply(cleanupRetry!, cleanup, []) === false) return false;
          if (Reflect.apply(cleanupStatus!, cleanup, [])?.pending !== false) return false;
        }
      }
      if (prepared !== undefined) originals.delete(prepared.request);
      prepared = undefined;
      preparation = undefined;
      fenceFlight = undefined;
      response = undefined;
      changes = undefined;
      credentialSnapshot = undefined;
      configuration = undefined;
      physicalBinding = undefined;
      failure = undefined;
      failed = false;
      cleanup = cleanupStatus = cleanupRetry = undefined;
      retired = true;
      return true;
    })().finally(() => { releaseFlight = undefined; });
    return releaseFlight;
  };
  return Object.freeze({
    prepare() {
      if (lifetime.retiring) return Promise.reject(Object.assign(
        new Error('GcsOriginalMutationPreparationUnavailable'), {code: 'GcsOriginalMutationPreparationUnavailable'}));
      if (preparation !== undefined) return preparation;
      const original = configuration!;
      preparing = true;
      preparation = (async () => {
        if (!['patch_metadata', 'delete'].includes(original.kind) ||
            !['source_json', 'effect_value'].includes(original.valueEncoding) ||
            ![original.maxRequestBytes, original.maxProjectionBytes, original.maxSecretBytes].every(n => integer(n)) ||
            typeof original.authorizationForRow !== 'function' ||
            typeof original.assertCurrent !== 'function' ||
            typeof original.callResource !== 'function' ||
            ['gcsObjectMutationKind', 'gcsObjectMetadataPath', 'gcsObjectMetadataMaxBytes',
              'gcsObjectTargetObservation', 'gcsObjectFailureCode', 'gcsObjectRequestProjection',
              'gcsObjectRequestBody', 'gcsObjectRequestChanges',
              ...(original.kind === 'patch_metadata'
                ? ['gcsObjectCheckPatchInput', original.valueEncoding === 'effect_value'
                  ? 'gcsObjectPrepareEffectPatch' : 'gcsObjectPreparePatch'] : ['gcsObjectPrepareDelete'])]
              .some(name => typeof original.moon?.[name as keyof ObjectRuntime] !== 'function') ||
            original.moon.gcsObjectMutationKind(original.binding) !== original.kind) unavailable();
        // Path/binding refusal must precede a fresh read decision or secret.
        gcsOwnedResult(original.moon, original.moon.gcsObjectMetadataPath(original.binding, original.name));
        credentialSnapshot = Object.freeze({...original.credential});
        // This child owns its one new binding. It cannot close or replace a
        // caller's already-owned binding without that original borrow seam.
        if (credentialSnapshot.binding !== undefined) unavailable();
        if (original.kind === 'patch_metadata') {
          // Snapshot the original admitted row DATA before the first await.
          // This additional wire/Buffer overlaps the caller row and raw GET;
          // it belongs to that caller's funded preparation workspace.
          changes = Buffer.from(wire(original.value), 'utf8');
          if (changes.byteLength > original.moon.gcsObjectMetadataMaxBytes(original.binding)) {
            fail('GcsObjectRequestCapacityExceeded');
          }
          if (!/^sha256:[0-9a-f]{64}$/u.test(original.marker ?? '')) unavailable();
          gcsOwnedResult(original.moon, original.moon.gcsObjectCheckPatchInput(
            original.binding, changes, original.marker!, original.valueEncoding === 'effect_value'));
        } else if (wire(original.value) !== '{}') fail('GcsInvalidObjectChanges');
        current(original);
        const authorization = await original.authorizationForRow();
        current(original);
        physicalBinding = openHttpsCredentialBinding({...credentialSnapshot,
          scope: authorization?.scope, maxSecretBytes: original.maxSecretBytes} as OpenBinding);
        response = await readGcsObjectTarget({moon: original.moon, binding: original.binding,
          name: original.name, authorization, credential: {...credentialSnapshot, binding: physicalBinding},
          callResource: original.callResource, maxRequestBytes: original.maxRequestBytes, signal: original.signal});
        current(original);
        const before = admitGcsObjectTargetObservation(original.moon, original.binding, original.name, response);
        const request = original.kind === 'patch_metadata'
          ? projectOwnedGcsObjectRequest(original.moon, original.binding,
            gcsOwnedResult(original.moon, original.moon[original.valueEncoding === 'effect_value'
              ? 'gcsObjectPrepareEffectPatch' : 'gcsObjectPreparePatch'](original.binding,
              before, changes!, original.marker!)), original.maxProjectionBytes)
          : prepareOwnedGcsObjectDelete({moon: original.moon, binding: original.binding,
            original: before, maxProjectionBytes: original.maxProjectionBytes});
        const owned = originals.get(request);
        originals.set(request, {...owned!, lifetime, previewCurrent: () => current(original),
          ...(original.kind === 'delete' && original.valueEncoding === 'effect_value' ? {
            deleteRecoveryOriginal: () => {
              current(original);
              if (response === undefined) unavailable();
              return {name: original.name, response};
            },
          } : {})});
        prepared = Object.freeze({request, requestCid: request.request_cid});
        current(original);
        return prepared;
      })().catch(primary => { rememberFailure(primary);throw primary; })
        .finally(() => { preparing = false; });
      return preparation;
    },
    release,
    retry: release,
    status() {
      return Object.freeze({pending: !retired,
        ...(failed ? {errors: Object.freeze([failure])} : {})});
    },
  });
}

export function ownedGcsObjectRequestCid(request: ObjectRequest, binding?: unknown) {
  originalRequest(request, binding);
  return request.request_cid;
}

// Project inside the caller's funded capture. The original target child owns
// the byte and header aliases. Only serialized material leaves the child.
export function projectOwnedGcsDeleteRecovery(request: ObjectRequest, binding: unknown, maxBytes: number) {
  const original = originalRequest(request, binding);
  const {deleteRecoveryOriginal, previewCurrent, moon, handle} = original;
  if (!integer(maxBytes) || deleteRecoveryOriginal === undefined || previewCurrent === undefined) {
    fail('GcsOriginalMutationRecoveryUnavailable');
  }
  const {name, response} = deleteRecoveryOriginal();
  const {statusCode, body} = response.observation;
  if (statusCode === undefined) fail('GcsOriginalMutationRecoveryUnavailable');
  const changesWire = gcsOwnedResult(moon, moon.gcsObjectRequestChanges(original.binding, handle)) as string;
  const encodedBytes = 4 * Math.ceil(body.byteLength / 3);
  const headerBytes = response.headers.reduce((total, [key, value]) =>
    total + Buffer.byteLength(key) + Buffer.byteLength(value), 0);
  if (encodedBytes + headerBytes + Buffer.byteLength(name) +
      Buffer.byteLength(changesWire) + Buffer.byteLength(request.body) > maxBytes) {
    fail('GcsObjectRequestCapacityExceeded');
  }
  const responseSha256 = createHash('sha256').update(body).digest('hex');
  if (responseSha256 !== request.original_response_sha256) fail('GcsStaleObjectObservation');
  const responseBase64 = Buffer.from(body.buffer, body.byteOffset, body.byteLength).toString('base64');
  const projected = wire({name, responseStatus: statusCode, responseHeaders: response.headers,
    responseBase64, responseSha256, changesWire, body: request.body, requestCid: request.request_cid});
  previewCurrent();
  if (Buffer.byteLength(projected) > maxBytes) {
    fail('GcsObjectRequestCapacityExceeded');
  }
  return Object.freeze({observationCid: `sha256:${responseSha256}`, wire: projected});
}

// A detached initial-capture projection of this same request's original GET.
// It never performs a replacement read or supplies an apply-current proof.
export function projectOwnedGcsMetadataPatchTarget(request: ObjectRequest, maxProjectionBytes: number, binding?: unknown) {
  const original = originalRequest(request, binding);
  if (!integer(maxProjectionBytes)) fail('InvalidGcsObjectAbiLimits');
  if (typeof original.moon?.gcsObjectPatchEffectTarget !== 'function') {
    fail('GcsOriginalMutationPreparationUnavailable');
  }
  return freeze<unknown>(JSON.parse(gcsOwnedResult(original.moon,
    original.moon.gcsObjectPatchEffectTarget(binding ?? original.binding,
      original.handle, maxProjectionBytes)) as string));
}

// A same-request projection borrow, not an issuer or permission. Only the
// existing preparation child supplies its actual current/lifetime closure.
// The installed Preview owner must separately bind and authorize these facts.
export function borrowOwnedGcsMetadataPatchTarget(request: ObjectRequest, maxProjectionBytes: number, binding?: unknown) {
  if (!integer(maxProjectionBytes)) fail('InvalidGcsObjectAbiLimits');
  const original = originalRequest(request, binding);
  if (typeof original.previewCurrent !== 'function') fail('GcsOriginalMutationPreparationUnavailable');
  original.previewCurrent();
  if (original.moon.gcsObjectMutationKind(original.binding) !== 'patch_metadata') fail('GcsInvalidObjectBinding');
  let retainedRequest: ObjectRequest | undefined = request, retainedBinding = binding;
  const view = Object.freeze({
    readFor(candidate: ObjectRequest) {
      if (this !== view || retainedRequest === undefined || candidate !== retainedRequest) {
        fail('ForeignGcsObjectPreview');
      }
      originalRequest(retainedRequest, retainedBinding).previewCurrent!();
      const projection = projectOwnedGcsMetadataPatchTarget(retainedRequest, maxProjectionBytes, retainedBinding);
      originalRequest(retainedRequest, retainedBinding).previewCurrent!();
      return projection;
    },
    // Alias retirement only. It does not close the preparation child, confirm
    // its raw response/FD/credential retirement or return physical capacity.
    retire() {
      if (this !== view) fail('ForeignGcsObjectPreview');
      retainedRequest = retainedBinding = undefined;
    },
  });
  return view;
}

// DELETE uses the same original child/GET lifetime but never a PATCH value,
// marker or fabricated after. The Common selection/Run owner still checks
// the original DELETE Header, Mapping, occurrence and current authority.
export function borrowOwnedGcsObjectDeleteTarget(request: ObjectRequest, maxProjectionBytes: number, binding?: unknown) {
  if (!integer(maxProjectionBytes)) fail('InvalidGcsObjectAbiLimits');
  const original = originalRequest(request, binding);
  if (typeof original.previewCurrent !== 'function' ||
      typeof original.moon.gcsObjectDeleteEffectTarget !== 'function') {
    fail('GcsOriginalMutationPreparationUnavailable');
  }
  original.previewCurrent();
  if (original.moon.gcsObjectMutationKind(original.binding) !== 'delete') fail('GcsInvalidObjectBinding');
  let retainedRequest: ObjectRequest | undefined = request, retainedBinding = binding;
  const view = Object.freeze({
    readFor(candidate: ObjectRequest) {
      if (this !== view || retainedRequest === undefined || candidate !== retainedRequest) {
        fail('ForeignGcsObjectPreview');
      }
      let current = originalRequest(retainedRequest, retainedBinding);
      current.previewCurrent!();
      const row = freeze<unknown>(JSON.parse(gcsOwnedResult(current.moon,
        current.moon.gcsObjectDeleteEffectTarget(retainedBinding ?? current.binding,
          current.handle, maxProjectionBytes)) as string));
      current = originalRequest(retainedRequest, retainedBinding);
      current.previewCurrent!();
      return row;
    },
    // Drop only these managed aliases. The original child still owns raw
    // response, physical binding and pending cleanup until its own ACK.
    retire() {
      if (this !== view) fail('ForeignGcsObjectPreview');
      retainedRequest = retainedBinding = undefined;
    },
  });
  return view;
}

export function recheckOwnedGcsObjectRequest(request: ObjectRequest, current: unknown, binding?: unknown) {
  const original = originalRequest(request, binding);
  return gcsOwnedResult(original.moon, original.moon.gcsObjectRecheck(
    binding ?? original.binding, original.handle, current));
}

// Called only by the installed Effect owner's original durable dispatch claim.
// This transport neither issues that claim nor interprets provider settlement.
// Rejected responses and the original thrown failure pass to that Owner.
export async function sendOwnedGcsObjectRequest({request, authorization, credential,
  callResource, maxRequestBytes, maxResponseBytes, signal}: Send) {
  originalRequest(request);
  if (!integer(maxRequestBytes) || !integer(maxResponseBytes)) {
    fail('InvalidGcsObjectTransportLimits');
  }
  if (authorization?.scope?.resourceOrigin !== request.origin ||
      authorization?.scope?.operation !== request.operation) {
    fail('ForeignGcsObjectAuthorization');
  }
  signal?.throwIfAborted();
  const response = await invokeScopedCredentialOperation({authorization, credential,
    callResource, operation: request.operation, method: request.method, path: request.path,
    body: request.has_body ? request.body : undefined,
    // Content framing belongs to the existing physical HTTP/credential owner.
    headers: [['accept', 'application/json']],
    responseHeaders: ['x-goog-generation', 'x-goog-metageneration'],
    maxRequestBytes, maxResponseBytes, signal}) as Response;
  return Object.freeze({observation: Object.freeze({useCid: response.useCid,
    accepted: response.accepted, statusCode: response.statusCode, body: response.body}),
    headers: response.headers});
}

// A matching metadata body is correlation only. The original Effect/Store
// still authenticates dispatch and retained response before settlement.
export function ownedGcsObjectResponseMatches(request: ObjectRequest, observed: unknown, binding?: unknown) {
  const original = originalRequest(request, binding);
  if (typeof original.moon.gcsObjectResponseMatches !== 'function') fail('GcsObjectResponseUnavailable');
  return original.moon.gcsObjectResponseMatches(original.binding, original.handle, observed);
}

// Use only with that same authenticated direct response, including retained
// response recovery. Never pass a later GET failure as a DELETE confirmation.
export function projectOwnedGcsObjectResponse(request: ObjectRequest, observation: Observation, maxProjectionBytes: number) {
  const original = originalRequest(request);
  if (typeof original.moon.gcsObjectResponseProjection !== 'function') fail('GcsObjectResponseUnavailable');
  const status = observation?.statusCode;
  if (!integer(maxProjectionBytes) || !Number.isInteger(status) || status! < 100 || status! > 599) {
    fail('InvalidGcsObjectResponse');
  }
  const body = observation?.body;
  try {
    if (!(body instanceof Uint8Array) || viewLength.call(body) > 2147483647) fail('InvalidGcsObjectResponse');
    // No concurrent SharedArrayBuffer mutation between admission and meaning.
    bufferLength.call(viewBacking.call(body));
  } catch { fail('InvalidGcsObjectResponse'); }
  return freeze<unknown>(JSON.parse(gcsOwnedResult(original.moon,
    original.moon.gcsObjectResponseProjection(original.binding, original.handle,
      status!, body, maxProjectionBytes)) as string));
}
