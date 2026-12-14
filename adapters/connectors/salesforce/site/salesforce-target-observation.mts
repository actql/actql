import {salesforceHttpInt32} from './salesforce-http-boundary.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {invocationBindingsMatch, invokeScopedCredentialOperation, ownInvocationContext,
  ownInvocationLimits} from
  '../../../host-common/owned-invocation-context.mjs';
import {callHttpsCredentialResource, withHttpsCredentialRunResponseOriginal} from
  '../../../site-node/https-credential-resource.mjs';
import {matchesSalesforceCredentialOrg} from
  './salesforce-credential-binding.mjs';

import type {SalesforceReadAuthorization} from './salesforce-catalog-sync.mjs';
import type {SalesforceRequestScope} from './salesforce-single-write.mjs';

type RunOriginal = Parameters<typeof withHttpsCredentialRunResponseOriginal>;
type Response = RunOriginal[0];
type Control = RunOriginal[1];
type Journal = RunOriginal[2];
type Credential = NonNullable<Parameters<typeof matchesSalesforceCredentialOrg>[0]> &
  Readonly<{control: Control; journal: Journal}>;
type CredentialFacts = Parameters<RunOriginal[3]>[0];
type CallResource = (input: Parameters<typeof callHttpsCredentialResource>[0]) => Response | PromiseLike<Response>;
type TargetLimits = Readonly<{maxResponseBytes: number; maxNodes: number; maxDepth: number; maxIdentityBytes: number}>;
type TargetRuntime = Readonly<{
  salesforceAuthorizeTargetObservationHttp(request: unknown, catalog: unknown, credential: unknown,
    scope: unknown, conditional: boolean): unknown;
  salesforceProjectTargetHttpObservation(request: unknown, response: unknown, body: Uint8Array,
    bytes: number, nodes: number, depth: number, identityBytes: number): unknown;
  salesforceHttpTargetLimitsValid(bytes: number, nodes: number, depth: number, identityBytes: number): boolean;
  salesforceDriveTargetHttp(members: readonly Member[], maxMembers: number, maxRows: number, maxTotalBytes: number,
    checkCurrent: () => void, capture: (member: Member) => OwnedMember,
    read: (member: OwnedMember, row: number, cap: number) => Promise<Observed>):
      Promise<Readonly<{ok: true; observations: readonly (readonly Observed[])[]}> | Readonly<{ok: false; cause: unknown}>>;
  salesforceSingleWriteRequestMethod(request: unknown): string;
  salesforceSingleWriteRequestOrgId(request: unknown): string;
  salesforceSingleWriteRequestGrantOperation(request: unknown): string;
  salesforceSingleWriteRequestScopeMatches(request: unknown, ...scope: SalesforceRequestScope): boolean;
  salesforceRecheckSingleWriteRequest(request: unknown, catalog: unknown): unknown;
  salesforceSingleWriteRequestPath(request: unknown): string;
  salesforcePrepareTargetObservation(request: unknown, status: number, body: Uint8Array, bytes: number,
    nodes: number, depth: number, identityBytes: number): unknown;
  salesforceTargetObservationVersionCid(observation: unknown): string;
  salesforceTargetObservationBeforeValueWire(observation: unknown): string;
}>;
type TargetOptions = Readonly<{
  moon: TargetRuntime; request: unknown; currentCatalog: unknown; authorization: SalesforceReadAuthorization;
  credential: Credential; limits: TargetLimits; signal?: AbortSignal; callResource?: CallResource;
}>;
type Context = Omit<ReturnType<typeof ownInvocationContext>, 'authorization' | 'credential' | 'scope' | 'limits' | 'callbacks'> &
  Readonly<{authorization: SalesforceReadAuthorization; credential: Credential;
    scope: SalesforceReadAuthorization['scope']; limits: TargetLimits; callbacks: Readonly<{callResource: CallResource}>}>;
type Observed = Readonly<{
  request: unknown; useCid: string; statusCode: 200 | 404; body: Uint8Array; record: unknown;
  versionCid: string | undefined; beforeWire: string | undefined;
}>;
type AccountFacts = Readonly<{request: unknown; targetObservation: unknown; versionCid: string | undefined;
  etag: string; response: Response; credentialFacts: CredentialFacts}>;
type AccountOriginal = {
  moon: TargetRuntime; request: unknown; currentCatalog: unknown; control: Control; journal: Journal;
  scope: SalesforceReadAuthorization['scope']; expectedGrantCid: unknown; expectedUseId: string;
  useProjection: Control['useProjection'] | undefined; response: Response; signal?: AbortSignal;
  failure: unknown; facts: AccountFacts | undefined;
};
type Originals = Pick<TargetOptions, 'moon' | 'request' | 'currentCatalog' | 'credential'>;
type Member = Readonly<{
  requests: readonly unknown[]; currentCatalog: unknown; credential: Credential; limits: TargetLimits;
  authorizationForRow(index: number): SalesforceReadAuthorization | PromiseLike<SalesforceReadAuthorization>;
  readChild?(authorization: SalesforceReadAuthorization, input: Parameters<CallResource>[0],
    rowIndex: number): ReturnType<CallResource>;
}>;
type OwnedMember = Readonly<{requests: readonly unknown[]; currentCatalog: unknown;
  credential: Credential; limits: TargetLimits; authorizationForRow: Member['authorizationForRow'];
  readChild: Member['readChild']}>;
type TargetSet = Readonly<{moon: TargetRuntime; members: readonly Member[];
  maxMembers: number; maxRows: number; maxTotalResponseBytes: number; signal?: AbortSignal}>;

const fail: (code: string) => never = code => {
  throw Object.assign(new Error(code), {code});
};
// Membership is issued only by the actual Account read below, never by a
// restored Catalog, copied response, ETag string or equal content identity.
const accountTargetOriginals = new WeakMap<Observed, AccountOriginal>();
const validLimits = (moon: TargetRuntime, limits: TargetLimits) =>
  salesforceHttpInt32(limits?.maxResponseBytes) && salesforceHttpInt32(limits.maxNodes) &&
  salesforceHttpInt32(limits.maxDepth) && salesforceHttpInt32(limits.maxIdentityBytes) &&
  moon.salesforceHttpTargetLimitsValid(limits.maxResponseBytes, limits.maxNodes, limits.maxDepth, limits.maxIdentityBytes);
type TargetHttpRequest = Readonly<{operation: string; method: 'GET'; path: string; retainOriginal: boolean;
  headers?: Parameters<typeof invokeScopedCredentialOperation>[0]['headers']; responseHeaders?: Parameters<typeof invokeScopedCredentialOperation>[0]['responseHeaders']}>;

// Acquire bounded physical bytes for a prospective update-side Preview.
// This is neither a target guard nor evidence that a write may be sent. The
// Connector must project the returned record and bind its exact target before
// the common Preview and apply admission can use it.
async function observeSingleTarget({
  moon, request, currentCatalog, authorization, credential, limits,
  signal, callResource = callHttpsCredentialResource,
}: TargetOptions, accountConditional: boolean) {
  if (!moon || !request || !currentCatalog || !authorization?.grant ||
      !credential || typeof callResource !== 'function' ||
      !validLimits(moon, limits)) {
    fail('InvalidSalesforceTargetObservation');
  }
  const context = ownInvocationContext({authorization, credential, limits,
    callbacks: {callResource}}) as Context;
  const scope = context.scope;
  const {retainOriginal, ...http} = checked(moon.salesforceAuthorizeTargetObservationHttp(
    request, currentCatalog, context.credential, scope, accountConditional)) as TargetHttpRequest;
  const useProjection = retainOriginal ? context.credential.control.useProjection : undefined;
  const grantIdentity = retainOriginal ? context.credential.control.identity : undefined;
  const expectedGrantCid = retainOriginal
    ? Reflect.apply(grantIdentity!, context.credential.control, [context.authorization.grant]) : undefined;
  signal?.throwIfAborted();
  const response = await invokeScopedCredentialOperation({
    authorization: context.authorization,
    credential: retainOriginal ? {...context.credential,
      retainRunResponseOriginal: true} : context.credential,
    callResource: context.callbacks.callResource,
    ...http,
    maxResponseBytes: context.limits.maxResponseBytes,
    signal,
  }) as Response;
  const observed = checked(moon.salesforceProjectTargetHttpObservation(
    request, response, response.body, context.limits.maxResponseBytes,
    context.limits.maxNodes, context.limits.maxDepth, context.limits.maxIdentityBytes)) as Observed;
  if (retainOriginal) {
    accountTargetOriginals.set(observed, {moon, request, currentCatalog,
      control: context.credential.control, journal: context.credential.journal,
      scope: context.scope, expectedGrantCid, expectedUseId: context.authorization.useId,
      useProjection,
      response, signal, failure: undefined, facts: undefined});
  }
  return observed;
}

export function observeSalesforceSingleTarget(options: TargetOptions) {
  return observeSingleTarget(options, false);
}

// A distinct physical read profile. Each call still needs its original read
// grant and consumes one ordinary Credential use. This issues no write permit,
// request identity, saved evidence, currentness or conditional send authority.
export function observeSalesforceAccountConditionalTarget(options: TargetOptions) {
  return observeSingleTarget(options, true);
}

// A synchronous historical borrow, not a transport or digest authority.
// The existing Credential Owner checks the original received body both before
// and after the finisher, including result inspection. An observed mutation
// is terminal even if another alias later restores the bytes.
export function withSalesforceAccountTargetOriginal<Value>(observed: Observed, originals: Originals,
  consume: (facts: AccountFacts) => Value) {
  const original = accountTargetOriginals.get(observed);
  if (original === undefined || original.moon !== originals?.moon ||
      original.request !== originals.request ||
      original.currentCatalog !== originals.currentCatalog ||
      original.control !== originals.credential?.control ||
      original.journal !== originals.credential?.journal || typeof consume !== 'function') {
    fail('SalesforceAccountTargetOriginalUnavailable');
  }
  if (original.failure !== undefined) throw original.failure;
  const check = () => {
    try {
      if (accountTargetOriginals.get(observed) !== original) {
        fail('SalesforceAccountTargetOriginalUnavailable');
      }
      original.signal?.throwIfAborted();
      return withHttpsCredentialRunResponseOriginal(original.response,
        original.control, original.journal, credentialFacts => {
          const use = Reflect.apply(original.useProjection!, original.control, [credentialFacts.use]) as readonly unknown[];
          const {requestRepresentation: sent, responseRepresentation: received} = credentialFacts;
          const values = (name: string) => original.response.headers
            .filter(pair => pair[0] === name).map(pair => pair[1]);
          const etags = values('etag');
          const encodings = values('content-encoding');
          if (observed.record === undefined || observed.statusCode !== 200 ||
              credentialFacts.response !== original.response ||
              credentialFacts.scope.operation !== 'salesforce:record:observe' ||
              !invocationBindingsMatch(credentialFacts.scope, original.scope) ||
              use[0] !== original.response.useCid || use[1] !== original.expectedGrantCid ||
              use[2] !== original.expectedUseId ||
              credentialFacts.method !== 'GET' ||
              credentialFacts.path !== original.moon.salesforceSingleWriteRequestPath(original.request) ||
              credentialFacts.requestBodyBytes !== 0 ||
              sent?.accept !== 'application/json' || sent.acceptEncoding !== 'identity' ||
              sent.ifMatch !== undefined || received?.etagCount !== 1 ||
              received.contentEncodingCount > 1 || etags.length !== 1 ||
              typeof etags[0] !== 'string' || etags[0].length > 1024 ||
              !/^"[\x21\x23-\x7e\x80-\xff]*"$/u.test(etags[0]) ||
              encodings.length !== received.contentEncodingCount ||
              (encodings.length !== 0 && encodings[0] !== 'identity')) {
            fail('SalesforceAccountConditionalRepresentationUnavailable');
          }
          original.facts ??= Object.freeze({request: original.request,
            targetObservation: observed.record, versionCid: observed.versionCid,
            etag: etags[0], response: original.response, credentialFacts});
          return original.facts;
        });
    } catch (cause) { original.failure = cause; throw cause; }
  };
  const facts = check();
  let primary: unknown;
  let failed = false;
  let result!: Value;
  try {
    result = consume(facts);
    if (result !== null && result !== undefined && typeof (result as {then?: unknown}).then === 'function') {
      void Promise.resolve(result).catch(() => {});
      fail('InvalidSalesforceAccountTargetConsumer');
    }
  } catch (cause) { failed = true; primary = cause; }
  try { check(); }
  catch (cause) { if (!failed) throw cause; }
  if (failed) throw primary;
  return result;
}

// Retire this borrow only. Escaped response aliases, confirmed Credential
// outcomes and physical child/Store cleanup remain their original owners'.
export function retireSalesforceAccountTargetOriginal(observed: Observed) {
  accountTargetOriginals.delete(observed);
}

// Keep the complete physical target-read inventory under one bounded Site
// operation. The caller still owns the Preview and MoonBit whole-set guard
// admission; no observation here is a write permit.
export async function observeSalesforceTargetSet({
  moon, members, maxMembers, maxRows, maxTotalResponseBytes, signal,
}: TargetSet) {
  if (!moon || !Array.isArray(members) || !salesforceHttpInt32(maxMembers) ||
      !salesforceHttpInt32(maxRows) || !salesforceHttpInt32(maxTotalResponseBytes)) {
    fail('InvalidSalesforceTargetSet');
  }
  const observed = await moon.salesforceDriveTargetHttp(members, maxMembers, maxRows, maxTotalResponseBytes,
    () => signal?.throwIfAborted(),
    member => {
      const readChild = member?.readChild;
      if (!Array.isArray(member?.requests) || typeof member.authorizationForRow !== 'function' ||
          readChild !== undefined && typeof readChild !== 'function' ||
          !member.currentCatalog || !member.credential || !validLimits(moon, member.limits)) {
        fail('InvalidSalesforceTargetSet');
      }
      return Object.freeze({
        requests: Object.freeze([...member.requests]), currentCatalog: member.currentCatalog,
        authorizationForRow: member.authorizationForRow,
        readChild: readChild === undefined ? undefined
          : (...args: Parameters<NonNullable<Member['readChild']>>) => Reflect.apply(readChild, member, args),
        credential: Object.freeze({...member.credential}),
        limits: ownInvocationLimits(member.limits) as TargetLimits,
      });
    },
    async (member, rowIndex, maxResponseBytes) => {
      const authorization = await member.authorizationForRow(rowIndex);
      return observeSalesforceSingleTarget({moon, request: member.requests[rowIndex],
        currentCatalog: member.currentCatalog, authorization, credential: member.credential,
        ...(member.readChild === undefined ? {} : {callResource: input =>
          member.readChild!(authorization, input, rowIndex)}),
        limits: {...member.limits, maxResponseBytes}, signal});
    });
  if (!observed.ok) throw observed.cause;
  return observed.observations;
}
