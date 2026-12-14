import {checked} from '../../../host-common/runtime-result.mjs';
import {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';
import {invokeScopedCredentialOperation, ownInvocationContext} from
  '../../../host-common/owned-invocation-context.mjs';

import {salesforceHttpInt32} from './salesforce-http-boundary.mjs';
import {ownSalesforceWriteHttpLimits} from './salesforce-single-write.mjs';
import type {SalesforceWriteObservation, SalesforceWriteLimits, SalesforceWriteInvocation,
  SalesforceRequestScope, SalesforceWriteHttpLimitsRuntime, SalesforceWriteHttpRequest, SalesforceUntypedWriteReply} from './salesforce-single-write.mjs';

type CollectionLimits = SalesforceWriteLimits & Readonly<{maxRows: number}>;
type SalesforceCollectionWriteReply = SalesforceUntypedWriteReply |
  Readonly<{kind: 'typed-row-response'; observation: SalesforceWriteObservation; result: unknown; rowCount: number}>;
type Runtime = SalesforceWriteHttpLimitsRuntime & Readonly<{
  salesforceAuthorizeCollectionWriteHttp(request: unknown, current: unknown, credential: unknown, scope: unknown, maxRows: number): unknown;
  salesforceClassifyCollectionWriteObservation(request: unknown, status: number, body: Uint8Array,
    bytes: number, nodes: number, depth: number, rows: number,
    observation: SalesforceWriteObservation): SalesforceCollectionWriteReply;
  salesforceCollectionWriteRequestRowCount(request: unknown): number;
  salesforceCollectionWriteRequestGrantOperation(request: unknown): string;
  salesforceCollectionWriteRequestOrgId(request: unknown): string;
  salesforceCollectionWriteRequestMethod(request: unknown): string;
  salesforceCollectionWriteRequestPath(request: unknown): string;
  salesforceCollectionWriteRequestBody(request: unknown): string;
  salesforceCollectionWriteRequestScopeMatches(request: unknown, ...scope: SalesforceRequestScope): boolean;
  salesforceRecheckCollectionWriteRequest(request: unknown, current: unknown): unknown;
}>;
type Projection = Readonly<{moon: Runtime; request: unknown; observation: SalesforceWriteObservation; limits: CollectionLimits}>;
type Write = SalesforceWriteInvocation<Runtime, CollectionLimits>;

const fail: (code: string) => never = code => {
  throw Object.assign(new Error(code), {code});
};

// The same MoonBit projection is used for a fresh HTTPS observation and a
// durable batch response recovered after restart. It never performs I/O.
export function projectSalesforceCollectionObservation({
  moon, request, observation, limits,
}: Projection) {
  if (!moon || !request || !observation || !limits ||
      !ownSalesforceWriteHttpLimits(moon, limits, limits.maxRows, true) ||
      !Number.isSafeInteger(observation.statusCode) ||
      observation.statusCode! < 100 || observation.statusCode! > 599 ||
      !(observation.body instanceof Uint8Array)) {
    fail('InvalidSalesforceCollectionObservation');
  }
  return moon.salesforceClassifyCollectionWriteObservation(
    request, observation.statusCode!, observation.body,
    limits.maxResponseBytes, limits.maxNodes, limits.maxDepth, limits.maxRows, observation);
}

// One physical Collections call for rows of one admitted continue member.
// This is not apply admission, a dispatch permit, or an Effect receipt.
export async function sendRawSalesforceContinueCollection({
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
      !ownSalesforceWriteHttpLimits(moon, limits, limits.maxRows, true)) {
    fail('InvalidSalesforceCollectionWrite');
  }
  const context = ownInvocationContext({authorization, credential, limits,
    callbacks: {callResource}});
  const http = checked(moon.salesforceAuthorizeCollectionWriteHttp(
    request, currentObservation, context.credential, context.scope, context.limits.maxRows as number)) as
    SalesforceWriteHttpRequest;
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
  return Object.freeze({observation, limits: context.limits as CollectionLimits});
}

export async function writeSalesforceContinueCollection(options: Write) {
  const raw = await sendRawSalesforceContinueCollection(options);
  return projectSalesforceCollectionObservation({
    moon: options.moon, request: options.request,
    observation: raw.observation, limits: raw.limits,
  });
}
