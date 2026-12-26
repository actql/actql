import {createHash} from 'node:crypto';
import {types} from 'node:util';
import {checked} from '../host-common/runtime-result.mjs';
import {runtimeField, runtimeIsError} from '../host-common/compiler-binding.generated.mjs';
import {credentialInvocationBindingKeys} from
  '../host-common/credential-scope-fields.generated.mjs';
import {installationPreparationSubjectKeys} from
  '../host-common/installation-preparation-fields.generated.mjs';
import {captureSourceResponseCustody} from '../host-common/source-response-custody.mjs';
import {receive} from './https-credential-response.mjs';
import {httpsCredentialDefaultRequestBytes, operationFor} from './https-credential-request.mjs';

import type {ClientRequest} from 'node:http';
import type {RequestOptions} from 'node:https';
import {credentialHttpAdmission, credentialHttpResponseLimits, type remoteCredentialControl} from '../host-common/remote-credential-control.mjs';
import type {createInstallationPreparationMetadata} from '../host-common/installation-preparation-metadata.mjs';
import type {openSqliteCredentialJournal} from './sqlite-credential-journal.mjs';
import type {CredentialHttpOutcome} from '../host-common/remote-credential-control.mjs';

type RunControl = ReturnType<typeof remoteCredentialControl> & {kind?: never};
type MetadataControl = ReturnType<ReturnType<typeof createInstallationPreparationMetadata>['forSubject']>;
type CredentialControl = RunControl | MetadataControl;
type RunScope = Parameters<RunControl['prepareUse']>[1]['scope'];
type Journal = Pick<ReturnType<typeof openSqliteCredentialJournal>, 'claim' | 'authorize' | 'finish'>;
type CredentialClaim = ReturnType<Journal['claim']>;
type PhysicalResponse = Awaited<ReturnType<typeof receive>>;
type TlsOptions = Pick<RequestOptions, 'ca' | 'cert' | 'key' | 'signal'>;
type CurrentRead = () => unknown;
type SecretPresentation = 'bearer' | 'kintone-api-token';
type SecretResolver = {
  (occurrence: Readonly<Record<string, unknown>>, signal?: AbortSignal): unknown;
  invalidate?: (secret: string) => unknown;
};
type InvocationAuthority =
  | {scope: RunScope; control: RunControl}
  | {scope: object; control: MetadataControl};
type Invocation = InvocationAuthority & {
  resolveSecret: SecretResolver;
  journal: Journal;
  bindingBorrow?: object;
};
type OpenBindingOptions = Invocation & {
  maxSecretBytes: number;
  assertCurrent?: CurrentRead;
  secretPresentation?: SecretPresentation;
  originalSecretBinding?: object;
};

type BorrowToken = Readonly<{
  available(): boolean;
  close(): 'closed' | 'pending';
  retire(): boolean;
}>;
type BindingBorrow = {token: BorrowToken | undefined; closing: boolean; retired: boolean};
type BindingState = {
  original: Readonly<Record<string, unknown>>;
  control: CredentialControl;
  journal: Journal;
  resolveSecret: SecretResolver;
  metadata: boolean;
  assertCurrent: CurrentRead | undefined;
  pendingOutcome: unknown;
  receivedResponse: PhysicalResponse | undefined;
  unjoinedResponseCustody: {original: Promise<unknown>; cause: unknown} | undefined;
  maxSecretBytes: number;
  secretPresentation: SecretPresentation;
  secret: string | undefined;
  active: boolean;
  retiring: boolean;
  closed: boolean;
  changed: boolean;
  request: ClientRequest | undefined;
  secretOriginal?: BindingState;
  secretChildren?: number;
  borrow?: BindingBorrow;
};
type ResourceOptions = Invocation & TlsOptions & {
  binding?: object;
  grant: unknown;
  useId: string;
  operations: unknown;
  now?: () => number;
  maxRequestBytes?: number;
  maxResponseBytes?: number;
  returnRejectedResponse?: boolean;
  retainRunResponseOriginal?: boolean;
  isolateRunResponseBody?: boolean;
  currentBeforeSend?: CurrentRead;
  beginPhysicalAttempt?: () => void;
  responseCustody?: unknown;
  observeResponseBytes?: (count: number) => unknown;
};
type ResourceResponse = Readonly<{
  useCid: string;
  accepted: boolean;
  statusCode: PhysicalResponse['statusCode'];
  headers: ReturnType<typeof observeCredentialResponseHeaders>['pairs'];
  retryAfter?: readonly [value: string, occurrences: number];
  body: Buffer;
}>;
type RunResponseFacts = Readonly<{
  grant: CredentialClaim['grant'];
  use: CredentialClaim['use'];
  scope: RunScope;
  response: ResourceResponse;
  isolatedBody: boolean;
  method: string;
  path: string;
  requestBodyBytes: number;
  requestBodyText: string | undefined;
  requestRepresentation: PhysicalResponse['requestRepresentation'];
  responseRepresentation: PhysicalResponse['responseRepresentation'];
  responseSha256: string;
}>;
type RunResponseOriginal = {
  control: CredentialControl;
  journal: Journal;
  mutableBody: {body: Buffer; snapshot: Uint8Array} | undefined;
  confirmed: boolean;
  failure: Error | undefined;
  facts: RunResponseFacts;
};


export {httpsCredentialDefaultRequestBytes} from './https-credential-request.mjs';

export {
  httpsCredentialAuthorizationPrefix,
  httpsCredentialResponseHeaderByteLimit,
  httpsCredentialResponseReadQuantum,
} from '../host-common/node-http-request-validation.mjs';

const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const count = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) >= 0;

// Acquisition custody stays in the Credential Owner, not in Connector-visible
// fields. Scope equality is only identity; each operation still claims and
// authorizes its own nominal use in the original journal.
const bindings = new WeakMap<object, BindingState>();

// Optional original-response correspondence remains in this Credential Owner.
// The exact returned response is the key; bytes/CIDs or a replayed Journal row
// cannot construct the original physical claim. This contains no secret.
const runResponseOriginals = new WeakMap<object, RunResponseOriginal>();
const isolatedResponseBodies = new WeakMap<object, Uint8Array>();
const compareBodyBytes = Buffer.compare;
const ResponseBytes = Uint8Array;
const bufferFromResponseBytes = Buffer.from;

function withIsolatedBody<Value extends object>(fields: Value, original: Uint8Array) {
  const response = Object.freeze({...fields,
    // Use dedicated backing even for short replies. A pooled copy can expose
    // other live bytes through its ArrayBuffer.
    get body() {return bufferFromResponseBytes(new ResponseBytes(original).buffer);},
  });
  isolatedResponseBodies.set(response, original);
  return response;
}

export function isolatedCredentialResponseByteLength(response: unknown): number | undefined {
  return isolatedResponseBodies.get(response as object)?.byteLength;
}

export function sameIsolatedCredentialResponseBody(first: object | undefined, second: object | undefined) {
  const original = isolatedResponseBodies.get(first as object);
  return original !== undefined && original === isolatedResponseBodies.get(second as object);
}

// Private synchronous consumer for an original legacy Run response. This is
// historical DATA, not current authority, a new use, Store custody or an ACK.
// Consumer exceptions never reclassify the already confirmed Journal outcome.
export function withHttpsCredentialRunResponseOriginal<Result>(response: ResourceResponse,
  control: CredentialControl, journal: Journal, consume: (facts: RunResponseFacts) => Result): Result {
  const original = runResponseOriginals.get(response);
  if (original === undefined || !original.confirmed ||
      original.control !== control || original.journal !== journal ||
      typeof consume !== 'function') {
    fail('RemoteCredentialRunResponseOriginalUnavailable');
  }
  if (original.failure !== undefined) throw original.failure;
  if (original.mutableBody !== undefined) {
    const body = response.body;
    const {body: originalBody, snapshot} = original.mutableBody;
    if (body !== originalBody || body.byteLength !== snapshot.byteLength ||
        compareBodyBytes(body, snapshot) !== 0) {
      original.failure = Object.assign(new Error('RemoteCredentialRunResponseChanged'),
        {code: 'RemoteCredentialRunResponseChanged'});
      throw original.failure;
    }
  }
  const result = consume(original.facts);
  if (result !== null && result !== undefined && typeof (result as {then?: unknown}).then === 'function') {
    void Promise.resolve(result).catch(() => {});
    fail('InvalidRemoteCredentialRunResponseConsumer');
  }
  return result;
}

export function openHttpsCredentialBinding({scope, control, journal,
  resolveSecret, maxSecretBytes, assertCurrent,
  secretPresentation = 'bearer', originalSecretBinding}: OpenBindingOptions) {
  const purpose = control === null || typeof control !== 'object' ? undefined
    : Object.getOwnPropertyDescriptor(control, 'kind');
  if (purpose !== undefined && (!Object.hasOwn(purpose, 'value') ||
      purpose.value !== 'installation-metadata')) fail('InvalidRemoteCredentialBinding');
  const metadata = purpose?.value === 'installation-metadata';
  if (!scope || typeof scope !== 'object' ||
      typeof control?.identity !== 'function' ||
      typeof journal?.claim !== 'function' ||
      typeof journal?.authorize !== 'function' ||
      typeof journal?.finish !== 'function' ||
      typeof resolveSecret !== 'function' ||
      (assertCurrent !== undefined && typeof assertCurrent !== 'function') ||
      !count(maxSecretBytes) ||
      maxSecretBytes === 0 || (!metadata && credentialInvocationBindingKeys.some(key =>
        !['string', 'number', 'bigint'].includes(typeof (scope as RunScope)[key])))) {
    fail('InvalidRemoteCredentialBinding');
  }
  if (metadata && (!Object.isFrozen(control) ||
      typeof (control as MetadataControl).subjectFields !== 'function' ||
      typeof (control as MetadataControl).scopeFields !== 'function' ||
      typeof assertCurrent !== 'function')) fail('InvalidRemoteCredentialBinding');
  const originalScope = metadata ? (control as MetadataControl).subjectFields() : scope;
  if (metadata) (control as MetadataControl).scopeFields(scope);
  const original = Object.freeze(Object.fromEntries(
    (metadata ? installationPreparationSubjectKeys : credentialInvocationBindingKeys)
      .map(key => [key, (originalScope as Readonly<Record<string, unknown>>)[key]])));
  // Installation selects a closed presentation inside this original binding.
  // It grants no operation and cannot expose a secret to the provider driver.
  if (secretPresentation !== 'bearer' &&
      (secretPresentation !== 'kintone-api-token' ||
        original.connectorRegistration !== 'kintone')) {
    fail('InvalidRemoteCredentialSecretPresentation');
  }
  // Only the existing Credential owner can recognize this original. Separate
  // Resource grants/current/physical children keep their own states, while one
  // invocation's resolved material is pinned at the original parent binding.
  const secretOriginal = originalSecretBinding === undefined ? undefined : bindings.get(originalSecretBinding);
  if (originalSecretBinding !== undefined && (!secretOriginal || metadata || secretOriginal.metadata ||
      secretOriginal.secretOriginal !== undefined || secretOriginal.control !== control ||
      secretOriginal.journal !== journal || secretOriginal.resolveSecret !== resolveSecret ||
      typeof secretOriginal.assertCurrent !== 'function' || typeof assertCurrent !== 'function' ||
      secretOriginal.maxSecretBytes !== maxSecretBytes || secretOriginal.secretPresentation !== secretPresentation ||
      credentialInvocationBindingKeys.some(key => secretOriginal.original[key] !== original[key]) ||
      secretOriginal.retiring || secretOriginal.closed || secretOriginal.borrow?.closing || secretOriginal.changed ||
      secretOriginal.pendingOutcome !== undefined || !bindingQuiescent(secretOriginal) ||
      (secretOriginal.secretChildren ?? 0) === Number.MAX_SAFE_INTEGER)) {
    fail('ForeignRemoteCredentialSecretOriginal');
  }
  const binding: object = Object.freeze(Object.create(null));
  const state: BindingState = {original, control, journal, resolveSecret,
    metadata, assertCurrent,
    pendingOutcome: undefined, receivedResponse: undefined, unjoinedResponseCustody: undefined,
    maxSecretBytes, secretPresentation, secret: undefined, active: false, retiring: false,
    closed: false, changed: false, request: undefined};
  if (secretOriginal !== undefined) {
    state.secretOriginal = secretOriginal;
    secretOriginal.secretChildren = (secretOriginal.secretChildren ?? 0) + 1;
  }
  bindings.set(binding, state);
  return binding;
}

function bindingQuiescent(state: BindingState) {
  return !state.active && state.request === undefined && state.unjoinedResponseCustody === undefined;
}

function retireBinding(state: BindingState) {
  if (state.retiring && state.borrow === undefined && !state.secretChildren && bindingQuiescent(state)) {
    state.secret = undefined;
    state.receivedResponse = undefined;
    state.closed = true;
    const original = state.secretOriginal;
    if (original !== undefined) {
      state.secretOriginal = undefined;
      original.secretChildren!--;
      retireBinding(original);
    }
  }
}

// One exclusive read child of this SAME physical owner. The original binding
// remains the key; the opaque borrow is only an association, not another
// binding, grant, resolver, Journal or Ledger.
export function retainHttpsCredentialBindingReadChild(binding: object) {
  const state = bindings.get(binding);
  if (state === undefined || state.metadata) fail('InvalidRemoteCredentialBindingBorrow');
  if (state.borrow !== undefined || !bindingQuiescent(state)) fail('RemoteCredentialBindingBorrowBusy');
  if (state.retiring || state.closed) fail('RemoteCredentialBindingRetiring');
  if (state.changed) fail('RemoteCredentialBindingChanged');
  if (state.pendingOutcome !== undefined) throw state.pendingOutcome;
  const original: BindingBorrow = {token: undefined, closing: false, retired: false};
  const borrow: BorrowToken = Object.freeze({
    available() {
      if (this !== borrow) fail('ForeignRemoteCredentialBindingBorrow');
      return !original.closing && !original.retired && state.borrow === original &&
        !state.retiring && !state.changed && state.pendingOutcome === undefined;
    },
    close() {
      if (this !== borrow) fail('ForeignRemoteCredentialBindingBorrow');
      if (original.retired) return 'closed';
      original.closing = true;
      state.request?.destroy(Object.assign(new Error('RemoteCredentialBindingBorrowRetiring'),
        {code: 'RemoteCredentialBindingBorrowRetiring'}));
      return bindingQuiescent(state) ? 'closed' : 'pending';
    },
    retire() {
      if (this !== borrow) fail('ForeignRemoteCredentialBindingBorrow');
      if (original.retired) return true;
      if (!original.closing || !bindingQuiescent(state)) return false;
      if (state.borrow !== original) fail('ForeignRemoteCredentialBindingBorrow');
      original.retired = true;state.borrow = undefined;
      retireBinding(state);
      return true;
    },
  });
  original.token = borrow;state.borrow = original;
  return borrow;
}

function credentialOutcomeFailure(originalFailure: unknown, outcomeFailure: unknown, useCid: string) {
  // Keep the original physical failure in the established cause position; its
  // original cleanup handle/receiver must not disappear behind a data record.
  return Object.assign(new Error('RemoteCredentialAuthenticationOutcomeUnknown',
    {cause: originalFailure}), {code: 'RemoteCredentialAuthenticationOutcomeUnknown',
    outcomeFailure, useCid});
}

// Pending is the same original custody, never a close ACK. No timer, resolver
// lookup or new nominal use is started by cleanup. The active call observes
// request/socket retirement before relinquishing its original material.
export function closeHttpsCredentialBinding(binding: object) {
  const state = bindings.get(binding);
  if (!state) fail('InvalidRemoteCredentialBinding');
  state.retiring = true;
  state.request?.destroy(Object.assign(
    new Error('RemoteCredentialBindingRetiring'),
    {code: 'RemoteCredentialBindingRetiring'}));
  retireBinding(state);
  return state.closed ? 'closed' : 'pending';
}

function requireSecretOriginalCurrent(state: BindingState) {
  const original = state.secretOriginal;
  if (original === undefined) return;
  if (original.retiring || original.closed || original.borrow?.closing) fail('RemoteCredentialBindingRetiring');
  if (original.changed) fail('RemoteCredentialBindingChanged');
  if (original.pendingOutcome !== undefined) throw original.pendingOutcome;
}

function acquireBinding(binding: object | undefined,
  {scope, control, journal, resolveSecret, bindingBorrow}: Invocation) {
  if (binding === undefined) {
    if (bindingBorrow !== undefined) fail('ForeignRemoteCredentialBindingBorrow');
    if (control?.kind === 'installation-metadata') fail('InvalidRemoteCredentialBinding');
    return undefined;
  }
  const state = bindings.get(binding);
  if (!state || state.control !== control || state.journal !== journal ||
      state.resolveSecret !== resolveSecret) {
    fail('ForeignRemoteCredentialBinding');
  }
  if (state.metadata) {
    (control as MetadataControl).scopeFields(scope);
    const subject = (control as MetadataControl).subjectFields();
    if (installationPreparationSubjectKeys.some(key => subject[key] !== state.original[key])) {
      fail('ForeignRemoteCredentialBinding');
    }
  } else if (credentialInvocationBindingKeys.some(key => (scope as RunScope)?.[key] !== state.original[key])) {
    fail('ForeignRemoteCredentialBinding');
  }
  requireSecretOriginalCurrent(state);
  if (state.retiring) fail('RemoteCredentialBindingRetiring');
  if (state.borrow === undefined ? bindingBorrow !== undefined : state.borrow.token !== bindingBorrow) {
    fail('ForeignRemoteCredentialBindingBorrow');
  }
  if (state.borrow?.closing) fail('RemoteCredentialBindingBorrowRetiring');
  if (state.changed) fail('RemoteCredentialBindingChanged');
  if (state.pendingOutcome !== undefined) throw state.pendingOutcome;
  // A completed call/socket cannot retire an unjoined callback's original.
  // This applies to unfenced bindings too, before another claim or send.
  if (state.active || state.unjoinedResponseCustody !== undefined) fail('RemoteCredentialBindingBusy');
  state.active = true;
  return state;
}

function credentialBindingCurrent(binding: BindingState, scope: object, signal?: AbortSignal) {
  requireSecretOriginalCurrent(binding);
  if (binding.retiring) fail('RemoteCredentialBindingRetiring');
  if (binding.borrow?.closing) fail('RemoteCredentialBindingBorrowRetiring');
  if (binding.changed) fail('RemoteCredentialBindingChanged');
  signal?.throwIfAborted();
  if (binding.metadata) (binding.control as MetadataControl).scopeFields(scope);
  // Captured from the original private Host/Site preparation. It must finish
  // synchronously after the awaited current observation, before claim/send or
  // disclosure. A Promise/boolean is not a current authorization certificate.
  const result: unknown = Reflect.apply(binding.assertCurrent!, undefined, []);
  if (result !== undefined) {
    if (typeof (result as {then?: unknown} | null)?.then === 'function') void Promise.resolve(result).catch(() => {});
    fail(binding.metadata ? 'InvalidInstallationMetadataCurrentFence'
      : 'InvalidRemoteCredentialCurrentFence');
  }
  requireSecretOriginalCurrent(binding);
  if (binding.retiring) fail('RemoteCredentialBindingRetiring');
  if (binding.changed) fail('RemoteCredentialBindingChanged');
  signal?.throwIfAborted();
}

// One selected original binary reader may consume ONE extra byte to observe
// refusal. This is an implementation extent, never an observed byte count,
// transfer permission, protocol body-cap increase or all-wire/RSS claim.
export function httpsCredentialResponseWindowBytes(maxResponseBytes: unknown) {
  if (!count(maxResponseBytes) || maxResponseBytes === 0) fail('InvalidRemoteCredentialResponseWindow');
  return BigInt(maxResponseBytes) + 1n;
}

function observeCredentialResponseHeaders(received: readonly string[], names: readonly string[],
  observe: ReturnType<typeof credentialHttpAdmission>['clientCredentialHttpObserveResponseHeaders']) {
  const observed = observe(names, received);
  if (runtimeIsError(observed)) fail(runtimeField(observed, 0) as string);
  const fields = checked(observed) as Array<[string, string, string]>;
  const retryAfter = fields.find(([name]) => name === 'retry-after');
  return {pairs: Object.freeze(fields.map(([name, value]) => Object.freeze([name, value] as const))),
    ...(retryAfter === undefined ? {} : {retryAfter: Object.freeze([retryAfter[1], Number(retryAfter[2])] as const)})};
}

/// Execute one pre-registered HTTPS operation. Credential material is resolved
/// and applied inside this adapter and is never returned to Connector code.
/// An operation is `{method, path, body?, headers?, responseHeaders?}`: the
/// optional entries are the typed exchange's allowed request headers and the
/// declared response header names (`adapters/host-common/http-exchange.mjs`).
async function callCredentialResource({
  grant,
  useId,
  scope,
  control,
  journal,
  operations,
  resolveSecret,
  ca,
  cert,
  key,
  now = Date.now,
  maxRequestBytes = httpsCredentialDefaultRequestBytes,
  maxResponseBytes = 1_048_576,
  returnRejectedResponse = false,
  retainRunResponseOriginal = false,
  isolateRunResponseBody = false,
  currentBeforeSend,
  beginPhysicalAttempt,
  responseCustody,
  observeResponseBytes,
  signal,
}: ResourceOptions, binding: BindingState | undefined): Promise<ResourceResponse> {
  if (typeof control?.identity !== 'function' ||
      typeof journal?.claim !== 'function' ||
      typeof journal?.authorize !== 'function' ||
      typeof journal?.finish !== 'function' ||
      typeof resolveSecret !== 'function' || typeof now !== 'function' ||
      !text(useId) || !count(maxRequestBytes) || maxRequestBytes === 0 ||
      !count(maxResponseBytes) || maxResponseBytes === 0 ||
      typeof returnRejectedResponse !== 'boolean' ||
      typeof retainRunResponseOriginal !== 'boolean' ||
      typeof isolateRunResponseBody !== 'boolean' ||
      (isolateRunResponseBody && !retainRunResponseOriginal) ||
      (currentBeforeSend !== undefined && typeof currentBeforeSend !== 'function') ||
      (beginPhysicalAttempt !== undefined && typeof beginPhysicalAttempt !== 'function')) {
    fail('InvalidRemoteCredentialCall');
  }
  const retainResponse = captureSourceResponseCustody(responseCustody, () =>
    Object.assign(new Error('InvalidRemoteCredentialResponseCustody'), {code: 'InvalidRemoteCredentialResponseCustody'}),
  (original, cause) => {
    // No join exists to observe this task's retirement. Keep it and its body
    // on this SAME binding; another close attempt cannot infer an ACK from the
    // primary error, a later Promise resolution or the socket's termination.
    if (binding) binding.unjoinedResponseCustody ??= {original, cause};
  });
  if (observeResponseBytes !== undefined &&
      (typeof observeResponseBytes !== 'function' || binding === undefined)) {
    fail('InvalidRemoteCredentialResponseByteObserver');
  }
  if (observeResponseBytes !== undefined) httpsCredentialResponseWindowBytes(maxResponseBytes);
  const metadata = binding?.metadata === true;
  const fenced = binding?.assertCurrent !== undefined;
  if (!metadata && fenced && typeof currentBeforeSend !== 'function') {
    fail('InvalidRemoteCredentialCall');
  }
  // The installation-metadata alternative has its own opaque Subject/Scope.
  // It must not be interpreted as the existing Run-purpose grant/use pair.
  if (retainRunResponseOriginal && (metadata || Object.hasOwn(control, 'kind') ||
      types.isProxy(scope) || !Object.isFrozen(scope))) {
    fail('InvalidRemoteCredentialRunResponseCapture');
  }
  const selectedScope = metadata ? (control as MetadataControl).scopeFields(scope) : scope as RunScope;
  const admission = credentialHttpAdmission(control);
  const responseLimits = credentialHttpResponseLimits(admission);
  const operation = operationFor(operations, selectedScope, maxRequestBytes, text, fail, admission);
  if (metadata && (typeof currentBeforeSend !== 'function' ||
      (selectedScope as Readonly<Record<string, unknown>>).requestMethod !== 'GET' || operation.method !== 'GET' ||
      (selectedScope as Readonly<Record<string, unknown>>).requestPath !== operation.path || operation.requestBytes !== 0 ||
      (selectedScope as Readonly<Record<string, unknown>>).requestBodyCid !== 'sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855')) {
    fail('InvalidRemoteCredentialOperation');
  }
  signal?.throwIfAborted();
  if (fenced) {
    credentialBindingCurrent(binding, scope, signal);
    await currentBeforeSend!();
    credentialBindingCurrent(binding, scope, signal);
  }
  const claimed = journal.claim(control.identity(grant), useId, BigInt(now()), scope, control);
  if (claimed.replayed) fail('RemoteCredentialUseAlreadyClaimed');
  let requestStarted = false, finishing = false;
  let refusedResponse: CredentialHttpOutcome | undefined;
  try {
    const currentSecret = await resolveSecret(Object.freeze(metadata ? {
      grantCid: claimed.record.grantCid, ...binding.original, ...selectedScope,
    } : {
      grantCid: claimed.record.grantCid,
      principal: (scope as RunScope).principal,
      namespaceId: (scope as RunScope).namespaceId,
      environment: (scope as RunScope).environment,
      operation: (scope as RunScope).operation,
      resourceOrigin: (scope as RunScope).resourceOrigin,
      siteKey: (scope as RunScope).siteKey,
      siteGeneration: (scope as RunScope).siteGeneration,
      connectorRegistration: (scope as RunScope).connectorRegistration,
    }), signal);
    if (!text(currentSecret)) fail('RemoteCredentialSecretUnavailable');
    if (binding && (currentSecret.length > binding.maxSecretBytes ||
        Buffer.byteLength(currentSecret) > binding.maxSecretBytes)) {
      fail('RemoteCredentialSecretLimitExceeded');
    }
    // The original Host's current read check may require an asynchronous
    // configuration read. Run it after the resolver await, without passing
    // credential material or manufacturing a grant from its return value.
    // Recheck the original binding and journal after this await as well.
    if (currentBeforeSend !== undefined) {
      // Preserve the original refusal before starting another Host read when
      // retirement, cancellation or a replacement credential is already known.
      if (binding?.retiring) fail('RemoteCredentialBindingRetiring');
      if (binding?.borrow?.closing) fail('RemoteCredentialBindingBorrowRetiring');
      if (binding) requireSecretOriginalCurrent(binding);
      const originalSecret = binding?.secretOriginal ?? binding;
      if (originalSecret?.secret !== undefined && originalSecret.secret !== currentSecret) {
        originalSecret.changed = true;binding!.changed = true;
        fail('RemoteCredentialBindingChanged');
      }
      signal?.throwIfAborted();
      await currentBeforeSend();
    }
    // Debit the original Source once it enters the send path. The final
    // fences also cover synchronous reentry from the ledger's current check.
    beginPhysicalAttempt?.();
    if (binding?.retiring) fail('RemoteCredentialBindingRetiring');
    if (binding?.borrow?.closing) fail('RemoteCredentialBindingBorrowRetiring');
    if (binding) requireSecretOriginalCurrent(binding);
    const originalSecret = binding?.secretOriginal ?? binding;
    if (originalSecret?.secret !== undefined && originalSecret.secret !== currentSecret) {
      originalSecret.changed = true;binding!.changed = true;
      fail('RemoteCredentialBindingChanged');
    }
    signal?.throwIfAborted();
    if (fenced) credentialBindingCurrent(binding, scope, signal);
    journal.authorize(
      claimed.use,
      BigInt(now()),
      scope,
      control,
    );
    // No await separates the current authority fence, retained-material
    // selection and physical request construction. A later resolver result
    // cannot replace the original acquisition's privately retained secret.
    if (originalSecret && originalSecret.secret === undefined) originalSecret.secret = currentSecret;
    const secret = originalSecret ? originalSecret.secret : currentSecret;
    requestStarted = true;
    const response = await receive({
      ...operation,
      secret,
      ca,
      cert,
      key,
      signal,
      maxResponseBytes,
      responseLimits,
      binding,
      retainRunResponseOriginal,
      observeResponseBytes,
    } as Parameters<typeof receive>[0], fail);
    // A response awaiting its original current check remains in this binding's
    // custody. A refusal or unconfirmed outcome cannot publish it or discard it
    // before the caller has retired this original binding. This is not durable
    // publication storage or evidence of resource reclamation.
    if (fenced) binding.receivedResponse = response;
    // The same Source owns the actual bounded body even when the following
    // current/Journal/outcome check refuses. Retention is DATA, not authority
    // or a response outcome. Its original caller still owns the real charge.
    const isolatedBody = isolateRunResponseBody ? new ResponseBytes(response.body) : undefined;
    if (retainResponse !== undefined) {
      const retained = retainResponse(isolatedBody === undefined
        ? Object.freeze({body: response.body}) : withIsolatedBody({}, isolatedBody));
      if (retained !== undefined) await retained;
    }
    if (fenced) {
      // Known retirement/cancellation closes even further configuration reads.
      credentialBindingCurrent(binding, scope, signal);
      await currentBeforeSend!();
      credentialBindingCurrent(binding, scope, signal);
      journal.authorize(claimed.use, BigInt(now()), scope, control);
    }
    if (response.statusCode === 401 && typeof resolveSecret.invalidate === 'function') {
      resolveSecret.invalidate(secret!);
    }
    const recorded = checked(admission.clientCredentialHttpOutcome(
      operation.method, true, true, response.statusCode!)) as CredentialHttpOutcome;
    const accepted = recorded.outcome === 'succeeded';
    if (recorded.redirected || (!accepted && !returnRejectedResponse)) {
      refusedResponse = recorded;
      fail(recorded.redirected ? 'RemoteCredentialRedirectRejected' : 'RemoteCredentialResourceRejected');
    }
    // Only the declared response headers are observed, as bounded pairs; an
    // observation beyond the caps is a refusal of this exchange, recorded
    // below like any other failure after the request started.
    const {pairs: headers, retryAfter} = observeCredentialResponseHeaders(response.rawHeaders,
      operation.responseHeaders, admission.clientCredentialHttpObserveResponseHeaders);
    if (!retainRunResponseOriginal) {
      finishing = true;
      journal.finish(claimed.record.useCid, recorded.outcome);
      if (fenced) binding.receivedResponse = undefined;
      return Object.freeze({useCid: claimed.record.useCid, accepted,
        statusCode: response.statusCode, headers, body: response.body,
        ...(retryAfter === undefined ? {} : {retryAfter})});
    }
    const receipt = {
      useCid: claimed.record.useCid,
      accepted,
      statusCode: response.statusCode,
      headers,
      ...(retryAfter === undefined ? {} : {retryAfter}),
    };
    const result = isolatedBody === undefined
      ? Object.freeze({...receipt, body: response.body})
      : withIsolatedBody(receipt, isolatedBody);
    // All fallible allocation/hash work precedes the outcome COMMIT. No
    // receiver runs here, and a failed COMMIT publishes no original response.
    const retained: RunResponseOriginal = {control, journal,
      // A mutable reply still needs the byte comparison against its snapshot.
      mutableBody: isolatedBody === undefined
        ? {body: response.body, snapshot: new ResponseBytes(response.body)} : undefined,
      confirmed: false,
      failure: undefined, facts: Object.freeze({grant: claimed.grant,
        use: claimed.use, scope: scope as RunScope, response: result,
        isolatedBody: isolatedBody !== undefined, method: operation.method,
        path: operation.path, requestBodyBytes: operation.requestBytes,
        // Retain only the actual immutable text sent by this original operation.
        // This private historical projection is not a request reconstructed from
        // a byte count, CID or provider result; binary bodies remain unprojected.
        requestBodyText: typeof operation.body === 'string' ? operation.body : undefined,
        requestRepresentation: response.requestRepresentation,
        responseRepresentation: response.responseRepresentation,
        responseSha256: createHash('sha256').update(response.body).digest('hex')})};
    runResponseOriginals.set(result, retained);
    finishing = true;
    journal.finish(claimed.record.useCid, recorded.outcome);
    retained.confirmed = true;
    if (fenced) binding.receivedResponse = undefined;
    return result;
  } catch (error) {
    // Do not repeat a fallible outcome COMMIT on the protected typed paths. The
    // existing Journal and its original unknown claim retain responsibility.
    if ((fenced || retainRunResponseOriginal) && finishing) {
      if (fenced) binding.pendingOutcome = error;
      throw error;
    }
    // A Host callback can throw any error code. Only the response observed
    // by this physical exchange supplies a definite remote rejection.
    const {outcome} = refusedResponse ?? checked(admission.clientCredentialHttpOutcome(
      operation.method, requestStarted, false, 0)) as CredentialHttpOutcome;
    if (fenced) {
      try { journal.finish(claimed.record.useCid, outcome); }
      catch (outcomeFailure) {
        const pending = credentialOutcomeFailure(error, outcomeFailure, claimed.record.useCid);
        binding.pendingOutcome = pending;
        throw pending;
      }
    } else journal.finish(claimed.record.useCid, outcome);
    // A later current result cannot authorize a different request in place of
    // this acquisition's unresolved original physical attempt. Cleanup may
    // retire the binding; only the original Journal owns reconciliation.
    if (fenced && outcome === 'unknown') binding.pendingOutcome = error;
    throw error;
  }
}

export async function callHttpsCredentialResource(options: ResourceOptions): Promise<ResourceResponse> {
  const binding = acquireBinding(options.binding, options);
  try {
    return await callCredentialResource(options, binding);
  } finally {
    if (binding) {
      binding.active = false;
      retireBinding(binding);
    }
  }
}
