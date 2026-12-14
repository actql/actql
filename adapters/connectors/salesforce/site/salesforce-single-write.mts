import {checked} from '../../../host-common/runtime-result.mjs';
import {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';
import {matchesSalesforceCredentialOrg} from
  './salesforce-credential-binding.mjs';
import {salesforceHttpInt32} from './salesforce-http-boundary.mjs';
import {invokeScopedCredentialOperation, ownInvocationContext} from
  '../../../host-common/owned-invocation-context.mjs';


export type SalesforceWriteObservation = Readonly<{statusCode: number | undefined; body: Uint8Array}>;
export type SalesforceWriteLimits = Readonly<{maxRequestBytes: number; maxResponseBytes: number; maxNodes: number; maxDepth: number}>;
export type SalesforceWriteInvocation<Runtime, Limits> = Readonly<{moon: Runtime; request: unknown; currentObservation: unknown;
  authorization: Readonly<{grant: unknown; useId: string; scope: object}>;
  credential: NonNullable<Parameters<typeof matchesSalesforceCredentialOrg>[0]>;
  limits: Limits; signal?: AbortSignal; callResource?: typeof callHttpsCredentialResource}>;
export type SalesforceRequestScope = [namespace: unknown, principal: unknown, environment: unknown, site: unknown,
  generation: unknown, registration: unknown, revision: unknown, origin: unknown, run: unknown, dispatch: unknown];
export type SalesforceWriteScope = Readonly<Record<'operation' | 'namespaceId' | 'principal' | 'environment' | 'siteKey' | 'siteGeneration' |
  'connectorRegistration' | 'connectorRevision' | 'resourceOrigin' | 'runInvocationCid' | 'dispatchRequestCid', unknown>>;
export type SalesforceUntypedWriteReply =
  Readonly<{kind: 'provider-response'; observation: SalesforceWriteObservation}> |
  Readonly<{kind: 'unclassified-response'; observation: SalesforceWriteObservation; cause: unknown}>;
type SalesforceSingleWriteReply = SalesforceUntypedWriteReply |
  Readonly<{kind: 'typed-failure-response'; observation: SalesforceWriteObservation; response: unknown}> |
  Readonly<{kind: 'typed-success-response'; observation: SalesforceWriteObservation; response: unknown; result: unknown}>;
type Runtime = SalesforceWriteHttpLimitsRuntime & Readonly<{
  salesforceAuthorizeSingleWriteHttp(request: unknown, current: unknown, credential: unknown, scope: unknown): unknown;
  salesforceClassifySingleWriteObservation(request: unknown, status: number, body: Uint8Array,
    bytes: number, nodes: number, depth: number, observation: SalesforceWriteObservation): SalesforceSingleWriteReply;
  salesforceSingleWriteRequestGrantOperation(request: unknown): string;
  salesforceSingleWriteRequestOrgId(request: unknown): string;
  salesforceSingleWriteRequestMethod(request: unknown): string;
  salesforceSingleWriteRequestPath(request: unknown): string;
  salesforceSingleWriteRequestBody(request: unknown): string;
  salesforceSingleWriteRequestScopeMatches(request: unknown, ...scope: SalesforceRequestScope): boolean;
  salesforceRecheckSingleWriteRequest(request: unknown, current: unknown): unknown;
}>;
type Projection = Readonly<{moon: Runtime; request: unknown; observation: SalesforceWriteObservation; limits: SalesforceWriteLimits}>;
type Write = SalesforceWriteInvocation<Runtime, SalesforceWriteLimits>;

export type SalesforceWriteHttpRequest = Readonly<{operation: string; method: string; path: string; body: string}>;
export type SalesforceWriteHttpLimitsRuntime = Readonly<{
  salesforceHttpWriteLimitsValid(bytes: number, nodes: number, depth: number, rows: number, collections: boolean): boolean;
  salesforceHttpWriteRequestBytesValid(maxBytes: number): boolean;
}>;
export function ownSalesforceWriteHttpLimits(moon: SalesforceWriteHttpLimitsRuntime,
  limits: SalesforceWriteLimits, rows: number, collections: boolean) {
  return salesforceHttpInt32(limits.maxResponseBytes) && salesforceHttpInt32(limits.maxNodes) &&
    salesforceHttpInt32(limits.maxDepth) && salesforceHttpInt32(rows) &&
    moon.salesforceHttpWriteLimitsValid(limits.maxResponseBytes, limits.maxNodes, limits.maxDepth, rows, collections);
}
const fail: (code: string) => never = code => {
  throw Object.assign(new Error(code), {code});
};

// Reclassify the same bounded physical bytes after a ledger restart. MoonBit
// owns the typed Salesforce response judgment; this function never sends.
export function projectSalesforceSingleObservation({
  moon, request, observation, limits,
}: Projection) {
  if (!moon || !request || !observation || !limits ||
      !ownSalesforceWriteHttpLimits(moon, limits, 1, false) ||
      !Number.isSafeInteger(observation.statusCode) ||
      observation.statusCode! < 100 || observation.statusCode! > 599 ||
      !(observation.body instanceof Uint8Array)) {
    fail('InvalidSalesforceSingleObservation');
  }
  return moon.salesforceClassifySingleWriteObservation(
    request, observation.statusCode!, observation.body,
    limits.maxResponseBytes, limits.maxNodes, limits.maxDepth, observation);
}

// This reports a bounded physical observation, not an Effect outcome. The
// Host must own preflight, durable dispatch, receipt admission and recovery.
export async function sendRawSalesforceSingleRecord({
  moon,
  request,
  currentObservation,
  authorization,
  credential,
  limits,
  signal,
  callResource = callHttpsCredentialResource,
}: Write) {
  if (!moon || !request || !currentObservation || !authorization?.grant ||
      typeof authorization.useId !== 'string' ||
      authorization.useId.length === 0 || !authorization.scope ||
      !credential || typeof credential !== 'object' ||
      typeof callResource !== 'function' || !limits ||
      !salesforceHttpInt32(limits.maxRequestBytes) ||
      !moon.salesforceHttpWriteRequestBytesValid(limits.maxRequestBytes) ||
      !ownSalesforceWriteHttpLimits(moon, limits, 1, false)) {
    fail('InvalidSalesforceSingleWrite');
  }
  const context = ownInvocationContext({authorization, credential, limits,
    callbacks: {callResource}});
  const http = checked(moon.salesforceAuthorizeSingleWriteHttp(
    request, currentObservation, context.credential, context.scope)) as SalesforceWriteHttpRequest;
  signal?.throwIfAborted();
  const response = await invokeScopedCredentialOperation({
    authorization: context.authorization,
    credential: context.credential,
    callResource: context.callbacks.callResource, ...http,
    maxRequestBytes: context.limits.maxRequestBytes as number,
    maxResponseBytes: context.limits.maxResponseBytes as number,
    signal,
  }) as Awaited<ReturnType<typeof callHttpsCredentialResource>>;
  const observation = Object.freeze({
    useCid: response.useCid,
    statusCode: response.statusCode,
    body: response.body,
  });
  return Object.freeze({observation, limits: context.limits as SalesforceWriteLimits});
}

export async function writeSalesforceSingleRecord(options: Write) {
  const raw = await sendRawSalesforceSingleRecord(options);
  return projectSalesforceSingleObservation({
    moon: options.moon, request: options.request,
    observation: raw.observation, limits: raw.limits,
  });
}
