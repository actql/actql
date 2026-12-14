import {createHash} from 'node:crypto';
import {types} from 'node:util';
import {prepareGoogleServiceAccountAssertion, googleServiceAccountAssertionRequest}
  from './google-service-account-assertion.mjs';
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
type Journal = Pick<ReturnType<typeof openSqliteCredentialJournal>, 'checkGrant' | 'claim' | 'authorize' | 'finish'>;
type CredentialClaim = ReturnType<Journal['claim']>;
type ParentClaim = Extract<CredentialClaim, {replayed: false}>;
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
  authentication?: unknown;
  assertCurrent?: CurrentRead;
  secretPresentation?: SecretPresentation;
  originalSecretBinding?: object;
};

type SigningLimit = 'maxScopes' | 'maxScopeBytes' | 'maxIdentityBytes' |
  'maxClaimBytes' | 'maxAssertionBytes' | 'maxRequestBytes' | 'maxKeyBits';
type ResponseLimit = 'maxBytes' | 'maxNodes' | 'maxDepth' | 'maxTokenBytes' |
  'maxLifetimeSeconds' | 'maxScopes' | 'maxScopeBytes';
type BoundLimits<Name extends string> = Readonly<Record<Name, number>>;
type SelectedMaterial = Readonly<{
  privateKey: unknown;
  keyGeneration: unknown;
  clientEmail: unknown;
  delegate?: unknown;
  scopes: unknown;
  expiresUnixMilliseconds: bigint;
}>;
type MaterialResolver = (occurrence: Readonly<Record<string, unknown>>, signal?: AbortSignal) => unknown;
type AssertCurrentMaterial = (material: SelectedMaterial) => unknown;
type RegistrationInput = Readonly<{
  resolveMaterial: unknown;
  assertCurrentMaterial: unknown;
  clientEmail: unknown;
  keyGeneration: unknown;
  scopes: unknown;
  delegate?: unknown;
  lifetimeSeconds: number;
  signingLimits: BoundLimits<SigningLimit> | undefined;
  tokenRuntime?: unknown;
  responseLimits?: BoundLimits<ResponseLimit>;
}>;
type AuthenticationRegistration = NonNullable<ReturnType<typeof ownAuthenticationRegistration>>;
type AuthenticationDependency = Readonly<{grantCid: string; scope: RunScope; expires: bigint}>;
type AuthenticationMaterial = {
  material: object;
  selected: SelectedMaterial;
  privateKey: unknown;
  expiresUnixMilliseconds: bigint;
  parentClaim: ParentClaim;
  parentScope: RunScope;
  dependency: AuthenticationDependency | undefined;
  assertion: object | undefined;
};
type AuthenticationExchange = {
  claim: ParentClaim;
  scope: RunScope;
  body: Buffer;
  request?: unknown;
  operation?: unknown;
  deadline?: bigint;
};
type AuthenticationToken = {
  value: string;
  response: unknown;
  physicalResponse: PhysicalResponse;
  expires: bigint;
  parentAvailable: boolean;
  pendingOutcome?: unknown;
};
type TokenCodec = {
  googleServiceAccountReadTokenResponse: (statusCode: number, body: Uint8Array,
    maxBytes: number, maxNodes: number, maxDepth: number, maxTokenBytes: number,
    maxLifetimeSeconds: number, maxScopes: number, maxScopeBytes: number) => unknown;
  googleServiceAccountTokenResponseAccessToken: (original: unknown) => string;
  googleServiceAccountTokenResponseLifetimeSeconds: (original: unknown) => number;
  googleServiceAccountTokenResponseScopes: (original: unknown) => unknown;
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
  authentication: AuthenticationRegistration | undefined;
  authenticationAttempted: boolean;
  authenticationMaterial: AuthenticationMaterial | undefined;
  authenticationExchangeAttempted: boolean;
  authenticationExchange: AuthenticationExchange | undefined;
  authenticationToken: AuthenticationToken | undefined;
  secretOriginal?: BindingState;
  secretChildren?: number;
  borrow?: BindingBorrow;
};
type AuthenticationInvocation = {
  binding: object;
  scope: RunScope;
  control: RunControl;
  journal: Journal;
  resolveSecret: SecretResolver;
  now?: () => number;
  signal?: AbortSignal;
};
type PrepareAuthenticationOptions = AuthenticationInvocation & {
  parentClaim: CredentialClaim;
  currentBeforeSign: CurrentRead;
  authenticationGrant?: unknown;
  authenticationScope?: RunScope;
};
type ExchangeAuthenticationOptions = AuthenticationInvocation & TlsOptions & {
  material: object;
  authGrant: unknown;
  authScope: RunScope;
  useId: string;
  currentBeforeSend: CurrentRead;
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
} from './https-credential-response.mjs';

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

// Private trusted installation input, never a Program/wire-selected dependency.
// Vendor claim/signature validation remains in the original signer.
function ownAuthenticationRegistration(value: unknown) {
  if (value === undefined) return undefined;
  if (value === null || typeof value !== 'object' || types.isProxy(value)) {
    fail('InvalidRemoteCredentialAuthenticationRegistration');
  }
  const {resolveMaterial, assertCurrentMaterial, clientEmail, keyGeneration,
    scopes: inputScopes, delegate, lifetimeSeconds, signingLimits,
    tokenRuntime, responseLimits} = value as RegistrationInput;
  const limits = signingLimits !== null && typeof signingLimits === 'object' &&
    !types.isProxy(signingLimits) ? Object.freeze({...signingLimits}) : undefined;
  const requiredLimits = ['maxScopes', 'maxScopeBytes', 'maxIdentityBytes',
    'maxClaimBytes', 'maxAssertionBytes', 'maxRequestBytes', 'maxKeyBits'] as const;
  if (typeof resolveMaterial !== 'function' || typeof assertCurrentMaterial !== 'function' ||
      !text(clientEmail) || !text(keyGeneration) ||
      !Array.isArray(inputScopes) || types.isProxy(inputScopes) || inputScopes.length === 0 ||
      !Number.isSafeInteger(lifetimeSeconds) || lifetimeSeconds <= 0 || lifetimeSeconds > 3600 ||
      limits === undefined || Object.keys(limits).length !== requiredLimits.length ||
      requiredLimits.some(name => !Number.isSafeInteger(limits[name]) ||
        limits[name] <= 0 || limits[name] > 2147483647) ||
      Buffer.byteLength(keyGeneration) > limits.maxIdentityBytes) {
    fail('InvalidRemoteCredentialAuthenticationRegistration');
  }
  const scopes = inputScopes.slice();
  if (scopes.some(scope => !text(scope)) || scopes.length !== Object.keys(scopes).length) {
    fail('InvalidRemoteCredentialAuthenticationRegistration');
  }
  return Object.freeze({resolveMaterial: resolveMaterial as MaterialResolver,
    assertCurrentMaterial: assertCurrentMaterial as AssertCurrentMaterial,
    clientEmail, keyGeneration, scopes: Object.freeze(scopes as string[]), delegate,
    lifetimeSeconds, signingLimits: limits, tokenRuntime,
    responseLimits: responseLimits === undefined ? undefined : Object.freeze({...responseLimits})});
}

export function openHttpsCredentialBinding({scope, control, journal,
  resolveSecret, maxSecretBytes, authentication, assertCurrent,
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
  // The Run authentication pair does not admit a metadata Subject. An explicit
  // dependency must not silently fall back to a static bearer acquisition.
  if (metadata && authentication !== undefined) fail('RemoteCredentialAuthenticationUnavailable');
  const originalScope = metadata ? (control as MetadataControl).subjectFields() : scope;
  if (metadata) (control as MetadataControl).scopeFields(scope);
  const original = Object.freeze(Object.fromEntries(
    (metadata ? installationPreparationSubjectKeys : credentialInvocationBindingKeys)
      .map(key => [key, (originalScope as Readonly<Record<string, unknown>>)[key]])));
  // Installation selects a closed presentation inside this original binding.
  // It grants no operation and cannot expose a secret to the provider driver.
  if (secretPresentation !== 'bearer' &&
      (secretPresentation !== 'kintone-api-token' ||
        original.connectorRegistration !== 'kintone' || authentication !== undefined)) {
    fail('InvalidRemoteCredentialSecretPresentation');
  }
  // Only the existing Credential owner can recognize this original. Separate
  // Resource grants/current/physical children keep their own states, while one
  // invocation's resolved material is pinned at the original parent binding.
  const secretOriginal = originalSecretBinding === undefined ? undefined : bindings.get(originalSecretBinding);
  if (originalSecretBinding !== undefined && (!secretOriginal || metadata || secretOriginal.metadata ||
      secretOriginal.secretOriginal !== undefined || secretOriginal.control !== control ||
      secretOriginal.journal !== journal || secretOriginal.resolveSecret !== resolveSecret ||
      secretOriginal.authentication !== undefined || authentication !== undefined ||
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
    closed: false, changed: false, request: undefined,
    authentication: ownAuthenticationRegistration(authentication),
    authenticationAttempted: false, authenticationMaterial: undefined,
    authenticationExchangeAttempted: false, authenticationExchange: undefined,
    authenticationToken: undefined};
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
    state.authenticationMaterial = undefined;
    state.authenticationExchange = undefined;
    state.authenticationToken = undefined;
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
// binding, grant, resolver, Journal, Ledger or authentication dependency.
export function retainHttpsCredentialBindingReadChild(binding: object) {
  const state = bindings.get(binding);
  if (state === undefined || state.metadata) fail('InvalidRemoteCredentialBindingBorrow');
  if (state.borrow !== undefined || !bindingQuiescent(state)) fail('RemoteCredentialBindingBorrowBusy');
  if (state.retiring || state.closed) fail('RemoteCredentialBindingRetiring');
  if (state.changed) fail('RemoteCredentialBindingChanged');
  if (state.pendingOutcome !== undefined) throw state.pendingOutcome;
  if (state.authentication !== undefined && state.authenticationToken === undefined) fail('RemoteCredentialAuthenticationUnavailable');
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

// The original native material never leaves this Credential binding. The
// selected resolver owns its generation/current observation; a key ID, equal
// key bytes or Site generation cannot supply missing material membership.
function checkAuthenticationSelection(state: BindingState, original: AuthenticationMaterial) {
  const registration = state.authentication!;
  const selected = original.selected;
  if (selected.privateKey !== original.privateKey ||
      selected.keyGeneration !== registration.keyGeneration ||
      selected.clientEmail !== registration.clientEmail ||
      selected.delegate !== registration.delegate ||
      !Array.isArray(selected.scopes) ||
      selected.scopes.length !== registration.scopes.length ||
      selected.scopes.some((scope, index) => scope !== registration.scopes[index]) ||
      selected.expiresUnixMilliseconds !== original.expiresUnixMilliseconds) {
    fail('RemoteCredentialAuthenticationMaterialChanged');
  }
  // This is the original supplier's synchronous physical-current check, not
  // Account/Checkpoint authority or a successful grant inferred from equality.
  if (registration.assertCurrentMaterial(selected) !== undefined) {
    fail('RemoteCredentialAuthenticationCurrentUnavailable');
  }
}

function authenticationDependency(state: BindingState, parentScope: RunScope, grant: unknown,
  scope: RunScope | undefined, control: RunControl, journal: Journal,
  trustedNow: number): AuthenticationDependency | undefined {
  if (grant === undefined && scope === undefined) return undefined;
  const selectedScope = Object.freeze({...scope}) as RunScope;
  if (selectedScope.resourceOrigin !== 'https://oauth2.googleapis.com' ||
      !text(selectedScope.operation) || selectedScope.operation === parentScope.operation ||
      credentialInvocationBindingKeys.some(name => name !== 'resourceOrigin' &&
        selectedScope[name] !== state.original[name]) || typeof journal.checkGrant !== 'function') {
    fail('ForeignRemoteCredentialAuthenticationScope');
  }
  const grantCid = control.identity(grant);
  const original = journal.checkGrant(grantCid, BigInt(trustedNow), selectedScope, control);
  // Prospective signed admission supplies metadata/current only. The later
  // actual claim's own grant, never this separate object, binds the Common pair.
  const expires = BigInt(JSON.parse(control.json(original)).expires_unix_ms);
  return Object.freeze({grantCid, scope: selectedScope, expires});
}

// Prepare one bounded native-key assertion inside the existing binding. The
// caller's original current/capacity boundary is required before resolution
// and after its await. This does not send, claim an auth use or return secret
// request bytes; the separate original authentication operation remains next.
export async function prepareHttpsCredentialAuthenticationMaterial({binding,
  scope, control, journal, resolveSecret, parentClaim, currentBeforeSign,
  authenticationGrant, authenticationScope, now = Date.now, signal}: PrepareAuthenticationOptions) {
  const state = acquireBinding(binding, {scope, control, journal, resolveSecret});
  if (state === undefined) fail('InvalidRemoteCredentialBinding');
  try {
    const registration = state.authentication;
    if (registration === undefined) fail('RemoteCredentialAuthenticationUnavailable');
    if (state.authenticationAttempted) fail('RemoteCredentialAuthenticationAlreadyPrepared');
    if (typeof currentBeforeSign !== 'function' || typeof now !== 'function' ||
        parentClaim?.replayed !== false || parentClaim?.record?.outcome !== 'claimed') {
      fail('InvalidRemoteCredentialAuthenticationParent');
    }
    state.authenticationAttempted = true;
    const time = () => {
      const value = now();
      if (!Number.isSafeInteger(value) || value < 0) fail('InvalidRemoteCredentialAuthenticationTime');
      return value;
    };
    const current = () => {
      if (state.retiring) fail('RemoteCredentialBindingRetiring');
      signal?.throwIfAborted();
      const observed = journal.authorize(parentClaim.use, BigInt(time()), scope, control);
      if (observed.useCid !== parentClaim.record.useCid || observed.outcome !== 'claimed' ||
          observed.grantCid !== control.identity(parentClaim.grant)) {
        fail('InvalidRemoteCredentialAuthenticationParent');
      }
    };
    signal?.throwIfAborted();
    await currentBeforeSign();
    current();
    const dependency = authenticationDependency(state, scope, authenticationGrant,
      authenticationScope, control, journal, time());
    const selected = await registration.resolveMaterial(Object.freeze({
      ...state.original, operation: scope.operation,
      grantCid: parentClaim.record.grantCid}), signal) as SelectedMaterial | null;
    if (selected === null || typeof selected !== 'object' || types.isProxy(selected) ||
        typeof selected.expiresUnixMilliseconds !== 'bigint') {
      fail('RemoteCredentialAuthenticationMaterialUnavailable');
    }
    const material: object = Object.freeze(Object.create(null));
    const original: AuthenticationMaterial = {material, selected, privateKey: selected.privateKey,
      expiresUnixMilliseconds: selected.expiresUnixMilliseconds,
      parentClaim, parentScope: Object.freeze({...scope}), dependency, assertion: undefined};
    // Retain the same original material through a failed later fence until the
    // binding retires. Resolver failures propagate with their original custody.
    state.authenticationMaterial = original;
    if (state.retiring) fail('RemoteCredentialBindingRetiring');
    signal?.throwIfAborted();
    checkAuthenticationSelection(state, original);
    await currentBeforeSign();
    current();
    checkAuthenticationSelection(state, original);
    const trustedNow = time(), issuedAt = Math.floor(trustedNow / 1000);
    // Read only metadata of the same signed claim grant; never re-admit or
    // manufacture an original from this canonical public grant projection.
    const parentExpiry = BigInt(JSON.parse(control.json(parentClaim.grant)).expires_unix_ms);
    const currentDependency = dependency === undefined ? undefined :
      authenticationDependency(state, original.parentScope, authenticationGrant,
        dependency.scope, control, journal, trustedNow);
    const proposedExpiry = BigInt(issuedAt + registration.lifetimeSeconds) * 1000n;
    const deadline = [parentExpiry, original.expiresUnixMilliseconds, proposedExpiry,
      currentDependency?.expires ?? parentExpiry]
      .reduce((minimum, value) => value < minimum ? value : minimum);
    const lifetime = deadline / 1000n - BigInt(issuedAt);
    if (deadline <= BigInt(trustedNow) || lifetime <= 0n) {
      fail('RemoteCredentialAuthenticationMaterialExpired');
    }
    // The supplier's current callback and metadata readers may reenter the
    // original Journal. Re-authorize after them, immediately before signing.
    current();
    // No await separates this final original authorization and signing.
    original.assertion = prepareGoogleServiceAccountAssertion({
      privateKey: original.privateKey, clientEmail: registration.clientEmail,
      scopes: registration.scopes, delegate: registration.delegate,
      issuedAtUnixSeconds: issuedAt, lifetimeSeconds: Number(lifetime),
      limits: registration.signingLimits});
    return material;
  } finally {
    state.active = false;
    retireBinding(state);
  }
}

function authenticationTokenReader(registration: AuthenticationRegistration, maxSecretBytes: number) {
  const runtime = registration.tokenRuntime, limits = registration.responseLimits;
  if (!types.isModuleNamespaceObject(runtime) || limits === undefined ||
      !(['maxBytes', 'maxNodes', 'maxDepth', 'maxTokenBytes', 'maxLifetimeSeconds',
        'maxScopes', 'maxScopeBytes'] as const).every(name => Number.isSafeInteger(limits[name]) &&
          limits[name] > 0 && limits[name] <= 2147483647)) {
    fail('RemoteCredentialAuthenticationUnavailable');
  }
  const read = (runtime as TokenCodec).googleServiceAccountReadTokenResponse;
  const token = (runtime as TokenCodec).googleServiceAccountTokenResponseAccessToken;
  const lifetime = (runtime as TokenCodec).googleServiceAccountTokenResponseLifetimeSeconds;
  const scopes = (runtime as TokenCodec).googleServiceAccountTokenResponseScopes;
  if ([read, token, lifetime, scopes].some(value => typeof value !== 'function')) {
    fail('RemoteCredentialAuthenticationUnavailable');
  }
  return Object.freeze({maxBytes: limits.maxBytes, read(response: PhysicalResponse) {
    const original = checked(read(response.statusCode!, response.body, limits.maxBytes,
      limits.maxNodes, limits.maxDepth, Math.min(maxSecretBytes, limits.maxTokenBytes),
      limits.maxLifetimeSeconds, limits.maxScopes, limits.maxScopeBytes));
    const observed = scopes(original);
    if (observed !== undefined) {
      if (!Array.isArray(observed)) fail('RemoteCredentialAuthenticationResponseUnavailable');
      // Present response scopes may narrow the declared set.
      if (observed.some(scope => !registration.scopes.includes(scope))) {
        fail('RemoteCredentialAuthenticationScopeMismatch');
      }
    }
    return Object.freeze({original, value: token(original), lifetimeSeconds: lifetime(original)});
  }});
}

function authenticationCurrent(state: BindingState, original: AuthenticationMaterial, scope: object,
  control: RunControl, journal: Journal, now: () => number, signal?: AbortSignal) {
  if (state.retiring) fail('RemoteCredentialBindingRetiring');
  signal?.throwIfAborted();
  checkAuthenticationSelection(state, original);
  const time = now();
  if (!Number.isSafeInteger(time) || time < 0) fail('InvalidRemoteCredentialAuthenticationTime');
  // Both original supplier and trusted-clock callbacks may synchronously
  // retire/cancel this very binding. Their return is not a physical permit.
  if (state.retiring) fail('RemoteCredentialBindingRetiring');
  signal?.throwIfAborted();
  const parent = journal.authorize(original.parentClaim.use, BigInt(time),
    original.parentScope, control);
  if (parent.outcome !== 'claimed' && parent.outcome !== 'succeeded') {
    fail('InvalidRemoteCredentialAuthenticationParent');
  }
  if (state.authenticationExchange !== undefined) {
    const exchange = state.authenticationExchange;
    journal.authorize(exchange.claim.use, BigInt(time), exchange.scope, control);
    control.checkAuthenticationOperation(exchange.operation, exchange.request,
      original.parentClaim.use, exchange.claim.use, original.material,
      'POST', '/token', 'application/x-www-form-urlencoded', exchange.body, BigInt(time));
  }
  return time;
}

function authenticationOutcomeFailure(originalFailure: unknown, outcomeFailure: unknown, useCid: string) {
  // Keep the original physical failure in the established cause position; its
  // original cleanup handle/receiver must not disappear behind a data record.
  return Object.assign(new Error('RemoteCredentialAuthenticationOutcomeUnknown',
    {cause: originalFailure}), {code: 'RemoteCredentialAuthenticationOutcomeUnknown',
    outcomeFailure, useCid});
}

// This fixed form placement belongs only to the original registered Google
// dependency. It is not a general unauthenticated transport or a token getter.
export async function exchangeHttpsCredentialAuthentication({binding, material,
  scope, control, journal, resolveSecret, authGrant, authScope, useId,
  currentBeforeSend, now = Date.now, signal, ca, cert, key}: ExchangeAuthenticationOptions) {
  const state = acquireBinding(binding, {scope, control, journal, resolveSecret});
  if (state === undefined) fail('InvalidRemoteCredentialBinding');
  let started = false, finishing = false, claimedHere: AuthenticationExchange | undefined;
  try {
    const original = state.authenticationMaterial, registration = state.authentication;
    if (registration === undefined || original === undefined ||
        original.material !== material || original.assertion === undefined || original.dependency === undefined ||
        typeof currentBeforeSend !== 'function' || typeof now !== 'function' ||
        !text(useId) || typeof journal.checkGrant !== 'function' ||
        (['prepareAuthenticationRequest', 'bindAuthenticationUse', 'checkAuthenticationOperation'] as const)
          .some(name => typeof control[name] !== 'function')) {
      fail('RemoteCredentialAuthenticationUnavailable');
    }
    if (state.authenticationExchangeAttempted) fail('RemoteCredentialAuthenticationAlreadyClaimed');
    if (control.identity(authGrant) !== original.dependency.grantCid) {
      fail('ForeignRemoteCredentialAuthenticationScope');
    }
    const reader = authenticationTokenReader(registration, state.maxSecretBytes);
    const responseLimits = credentialHttpResponseLimits(credentialHttpAdmission(control));
    const selectedScope = Object.freeze({...authScope});
    if (selectedScope.resourceOrigin !== 'https://oauth2.googleapis.com' ||
        !text(selectedScope.operation) || selectedScope.operation === original.parentScope.operation ||
        credentialInvocationBindingKeys.some(name => name !== 'resourceOrigin' &&
          selectedScope[name] !== state.original[name]) ||
        credentialInvocationBindingKeys.some(name => selectedScope[name] !== original.dependency!.scope[name]) ||
        selectedScope.operation !== original.dependency.scope.operation) {
      fail('ForeignRemoteCredentialAuthenticationScope');
    }
    await currentBeforeSend();
    const trustedNow = authenticationCurrent(state, original, scope, control, journal, now, signal);
    const request = googleServiceAccountAssertionRequest(original.assertion);
    // Own the exact already bounded form before claiming; never encode it into
    // a Bearer header or accept replacement bytes from the Connector caller.
    const body = Buffer.from(request.body, 'utf8');
    if (body.byteLength !== request.requestBytes ||
        body.byteLength > registration.signingLimits.maxRequestBytes) {
      fail('RemoteCredentialAuthenticationBodyLimitExceeded');
    }
    journal.checkGrant(control.identity(authGrant), BigInt(trustedNow), selectedScope, control);
    // Neither a fallible COMMIT nor a lost response may trigger another claim
    // or a replacement assertion on this original binding.
    state.authenticationExchangeAttempted = true;
    const claim = journal.claim(control.identity(authGrant), useId,
      BigInt(trustedNow), selectedScope, control);
    if (claim.replayed) fail('RemoteCredentialUseAlreadyClaimed');
    // Capture the original claimed responsibility before a fallible pure pair
    // check. A failed pair still belongs to this original Journal/use.
    const exchange: AuthenticationExchange = {claim, scope: selectedScope, body};
    state.authenticationExchange = exchange;
    claimedHere = exchange;
    const grantExpiry = BigInt(JSON.parse(control.json(claim.grant)).expires_unix_ms);
    const deadline = grantExpiry < BigInt(request.expiresAtUnixSeconds) * 1000n
      ? grantExpiry : BigInt(request.expiresAtUnixSeconds) * 1000n;
    const paired = control.prepareAuthenticationRequest(original.parentClaim.use,
      claim.grant, material, 'POST', '/token', 'application/x-www-form-urlencoded',
      body, registration.signingLimits.maxRequestBytes, deadline);
    const operation = control.bindAuthenticationUse(paired, original.parentClaim.use,
      claim.use, material, 'POST', '/token', 'application/x-www-form-urlencoded',
      body, BigInt(trustedNow));
    Object.assign(exchange, {request: paired, operation, deadline});
    await currentBeforeSend();
    // The server generates its response after this trusted sample. Starting
    // expires_in here is conservative: transport/current-check delay must not
    // renew a token whose original response has already consumed its lifetime.
    const sentAt = authenticationCurrent(state, original, scope, control, journal, now, signal);
    started = true;
    const response = await receive({hostname: 'oauth2.googleapis.com', path: '/token',
      method: 'POST', body, bodyMediaType: 'application/x-www-form-urlencoded',
      requestBytes: body.byteLength, authenticationForm: true, headers: [],
      ca, cert, key, signal, maxResponseBytes: reader.maxBytes, responseLimits, binding: state}, fail);
    // Observe the original current authority after the actual response/socket
    // await and before exposing any use of the private token.
    await currentBeforeSend();
    authenticationCurrent(state, original, scope, control, journal, now, signal);
    const decoded = reader.read(response);
    const advertised = BigInt(sentAt) + BigInt(decoded.lifetimeSeconds) * 1000n;
    const expires = [advertised, deadline, original.expiresUnixMilliseconds]
      .reduce((minimum, value) => value < minimum ? value : minimum);
    const finalNow = authenticationCurrent(state, original, scope, control, journal, now, signal);
    if (expires <= BigInt(finalNow)) fail('RemoteCredentialAuthenticationMaterialExpired');
    finishing = true;
    journal.finish(claim.record.useCid, 'succeeded');
    state.authenticationToken = {value: decoded.value, response: decoded.original,
      physicalResponse: response, expires, parentAvailable: true};
    return Object.freeze({useCid: claim.record.useCid});
  } catch (error) {
    // A refusal before this invocation acquired a claim must not settle an
    // earlier completed/Unknown operation retained by the same binding.
    const exchange = claimedHere;
    if (exchange !== undefined && !finishing) {
      finishing = true;
      try {
        journal.finish(exchange.claim.record.useCid, started ? 'unknown' : 'failed');
      } catch (outcomeFailure) {
        throw authenticationOutcomeFailure(error, outcomeFailure, exchange.claim.record.useCid);
      }
    }
    throw error;
  } finally {
    state.active = false;
    retireBinding(state);
  }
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
  const authenticated = binding?.authentication !== undefined;
  const original = authenticated ? binding.authenticationMaterial! : undefined;
  const token = authenticated ? binding.authenticationToken : undefined;
  if (authenticated) {
    if (token === undefined || typeof currentBeforeSend !== 'function') {
      fail('RemoteCredentialAuthenticationUnavailable');
    }
    if (token.pendingOutcome !== undefined) throw token.pendingOutcome;
    const trustedNow = authenticationCurrent(binding, original!, scope, control as RunControl, journal, now, signal);
    if (token!.expires <= BigInt(trustedNow)) fail('RemoteCredentialAuthenticationMaterialExpired');
  }
  if (fenced) {
    credentialBindingCurrent(binding, scope, signal);
    await currentBeforeSend!();
    credentialBindingCurrent(binding, scope, signal);
  }
  // The first API call consumes the already claimed original parent use. It
  // must not claim a second use or turn a replay into permission to send.
  let claimed: CredentialClaim;
  if (authenticated && token!.parentAvailable) {
    claimed = original!.parentClaim;
    if (useId !== claimed.record.useId || control.identity(grant) !== claimed.record.grantCid) {
      fail('ForeignRemoteCredentialAuthenticationParent');
    }
    token!.parentAvailable = false;
  } else claimed = journal.claim(control.identity(grant), useId, BigInt(now()), scope, control);
  if (claimed.replayed) fail('RemoteCredentialUseAlreadyClaimed');
  let requestStarted = false, finishing = false;
  let refusedResponse: CredentialHttpOutcome | undefined;
  try {
    const currentSecret = authenticated ? token!.value : await resolveSecret(Object.freeze(metadata ? {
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
    if (authenticated) {
      const trustedNow = authenticationCurrent(binding, original!, scope, control as RunControl, journal, now, signal);
      if (token!.expires <= BigInt(trustedNow)) fail('RemoteCredentialAuthenticationMaterialExpired');
    }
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
    if (authenticated) {
      if (!fenced) await currentBeforeSend!();
      const trustedNow = authenticationCurrent(binding, original!, scope, control as RunControl, journal, now, signal);
      if (token!.expires <= BigInt(trustedNow)) fail('RemoteCredentialAuthenticationMaterialExpired');
      journal.authorize(claimed.use, BigInt(trustedNow), scope, control);
    }
    if (response.statusCode === 401 &&
        authenticated) binding.changed = true;
    else if (response.statusCode === 401 && typeof resolveSecret.invalidate === 'function') {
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
    if ((authenticated || fenced || retainRunResponseOriginal) && finishing) {
      if (fenced) binding.pendingOutcome = error;
      else if (authenticated) token!.pendingOutcome = error;
      throw error;
    }
    // A Host callback can throw any error code. Only the response observed
    // by this physical exchange supplies a definite remote rejection.
    const {outcome} = refusedResponse ?? checked(admission.clientCredentialHttpOutcome(
      operation.method, requestStarted, false, 0)) as CredentialHttpOutcome;
    if (authenticated || fenced) {
      try { journal.finish(claimed.record.useCid, outcome); }
      catch (outcomeFailure) {
        const pending = authenticationOutcomeFailure(error, outcomeFailure, claimed.record.useCid);
        if (fenced) binding.pendingOutcome = pending;
        else token!.pendingOutcome = pending;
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
    // An explicitly registered auth dependency cannot fall back to a static
    // Bearer resolver while its separate original exchange is not connected.
    if (binding?.authentication !== undefined && binding.authenticationToken === undefined) {
      fail('RemoteCredentialAuthenticationUnavailable');
    }
    return await callCredentialResource(options, binding);
  } finally {
    if (binding) {
      binding.active = false;
      retireBinding(binding);
    }
  }
}
