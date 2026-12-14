import {checked} from '../../../host-common/runtime-result.mjs';
import {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';
import {matchesSalesforceCredentialOrg} from
  './salesforce-credential-binding.mjs';
import {invocationBindingsMatch, invokeScopedCredentialOperation,
  ownInvocationAuthorization, ownInvocationContext, ownInvocationLimits} from
  '../../../host-common/owned-invocation-context.mjs';

type HttpsResource = typeof callHttpsCredentialResource;
export type SalesforceReadResponse = Pick<Awaited<ReturnType<HttpsResource>>,
  'accepted' | 'statusCode' | 'body' | 'useCid'>;
export type SalesforceReadCall = (request: Parameters<HttpsResource>[0]) =>
  SalesforceReadResponse | PromiseLike<SalesforceReadResponse>;
export type SalesforceCatalogScope = Readonly<{
  operation: string; namespaceId: string; principal: string; environment: string; siteKey: string;
  siteGeneration: number; connectorRegistration: string; connectorRevision: string; resourceOrigin: string;
  runInvocationCid: string; dispatchRequestCid: string;
}>;
export type SalesforceReadAuthorization = Readonly<{grant: unknown; useId: string; scope: SalesforceCatalogScope}>;
type Credential = NonNullable<Parameters<typeof matchesSalesforceCredentialOrg>[0]>;
type ReadOptions = Readonly<{credential: object; callResource: SalesforceReadCall; signal?: AbortSignal}>;
type Bounds = Readonly<{maxBytes: number; maxNodes: number; maxDepth: number; maxNameUnits: number}>;
type ListLimits = Bounds & Readonly<{maxResources: number; maxSelected: number}>;
type DescribeLimits = Bounds & Readonly<{maxFields: number}>;
type DescribeAuthorization = (name: string) => unknown | PromiseLike<unknown>;
type Context = Omit<ReturnType<typeof ownInvocationContext>, 'authorization' | 'limits' | 'callbacks'> &
  Readonly<{authorization: SalesforceReadAuthorization; limits: ListLimits; callbacks: Readonly<{
    callResource: SalesforceReadCall; authorizationForDescribe: DescribeAuthorization;
  }>}>;

type ProjectionBounds = [body: Uint8Array, bytes: number, nodes: number, depth: number,
  maxResources: number, maxSelected: number, nameUnits: number];
export type CatalogDescribePorts<Response extends SalesforceReadResponse> = Readonly<{
  authorize(name: string): unknown | PromiseLike<unknown>;
  sameBinding(scope: unknown, original: unknown): boolean;
  cancelled(): boolean;
  send(authorization: SalesforceReadAuthorization, path: string, maxBytes: number, retainOriginal: boolean):
    Response | PromiseLike<Response>;
  acceptDescribe(name: string, response: Response): void;
  construct(action: () => void): void;
}>;
type CatalogDescribes<Response> = Readonly<{
  scope: SalesforceCatalogScope; status: 'observed' | 'interrupted' | 'complete' | 'partial';
  interruptionCode: string | undefined;
  bodies: readonly (string | undefined)[]; useCids: readonly (string | undefined)[];
  digests: readonly (string | undefined)[];
  originals?: readonly Readonly<{name: string; path: string; response: Response}>[];
}>;
export type CatalogDescribeResult<Response> =
  Readonly<{ok: true; value: CatalogDescribes<Response>}> | Readonly<{ok: false; cause: unknown}>;
export type SalesforceCatalogRuntime = Readonly<{
  salesforceCatalogListAuthorizationScope(authorization: SalesforceReadAuthorization): SalesforceCatalogScope;
  salesforceCatalogListingRequest(endpoint: unknown, maxBytes: number, retain: boolean, maxRetained: number):
    Readonly<{operation: string; method: 'GET'; path: string; maxResponseBytes: number}>;
  salesforceProjectHttpListing(accepted: boolean, status: number, ...input:
    [...bounds: ProjectionBounds, resources: readonly string[] | undefined]): unknown;
  salesforceDriveCatalogDescribes<Response extends SalesforceReadResponse>(ports: CatalogDescribePorts<Response>,
    sync: unknown, endpoint: unknown, scope: SalesforceCatalogScope | undefined, total: number, maxBytes: number,
    retainBodies: boolean, retainedLimit: number, initialBytes: number, retainOriginals: boolean):
    Promise<CatalogDescribeResult<Response>>;
  salesforceCatalogHttpFailure(status: number | undefined, body: Uint8Array, maxBytes: number): number;
  salesforceProjectListing(...bounds: ProjectionBounds): unknown;
  salesforceProjectListingFor(...input: [...bounds: ProjectionBounds, resources: readonly string[]]): unknown;
  salesforceCatalogBegin(listing: unknown): unknown;
  salesforceCatalogResourceNames(listing: unknown): readonly string[];
  salesforceCatalogNext(sync: unknown): string | null | undefined;
  salesforceCatalogCancel(sync: unknown): unknown;
  salesforceCatalogResponseSha256(body: Uint8Array): string;
  salesforcePrepareCatalogHttpEndpoint(version: string): unknown;
  salesforceCatalogHttpPath(endpoint: unknown, resource: string | undefined): string | undefined;
  salesforceCatalogAcceptHttpDescribe(sync: unknown, name: string, accepted: boolean, status: number,
    body: Uint8Array, bytes: number, nodes: number, depth: number, fields: number, nameUnits: number): unknown;
  salesforceCatalogFinish(sync: unknown): unknown;
  salesforcePrepareCatalogObservation(sync: unknown, namespace: string, principal: string, environment: string,
    connectionRevision: string, orgId: string, site: string, generation: number, registration: string,
    revision: string, origin: string, invocation: string, dispatch: string, occurrence: string,
    listUse: string, describeUses: readonly (string | undefined)[], responseDigests: readonly (string | undefined)[],
    maxBytes: number): unknown;
  salesforceCatalogObservationCid(value: unknown): string;
  salesforceCatalogObservationJson(value: unknown): string;
}>;
export type SalesforceCatalogRequest = Readonly<{
  moon: SalesforceCatalogRuntime; apiVersion: string; connectionRevision: string; orgId: string; syncOccurrence: string;
  maxObservationBytes: number; listAuthorization: SalesforceReadAuthorization;
  authorizationForDescribe: DescribeAuthorization; credential: Credential;
  listLimits: ListLimits; describeLimits: DescribeLimits; retainResponses?: boolean; maxRetainedBytes?: number;
  callResource?: SalesforceReadCall; signal?: AbortSignal; resources?: readonly string[];
}>;

const namePattern = /^[A-Za-z_][A-Za-z0-9_]*$/;
const count = (value: number) => Number.isInteger(value) && value >= 0 &&
  value <= 2_147_483_647;
const fail: (code: string) => never = code => {
  throw Object.assign(new Error(code), {code});
};

function validateLimits(limits: ListLimits) {
  if (limits === null || typeof limits !== 'object' ||
      !count(limits.maxBytes) || limits.maxBytes === 0 ||
      !count(limits.maxNodes) || !count(limits.maxDepth) ||
      !count(limits.maxResources) || !count(limits.maxSelected) ||
      !count(limits.maxNameUnits) ||
      limits.maxSelected > limits.maxResources) {
    fail('InvalidSalesforceCatalogLimits');
  }
}

async function scopedGet({authorization, path, maxBytes, credential,
  callResource, signal}: ReadOptions & Readonly<{authorization: SalesforceReadAuthorization; path: string; maxBytes: number}>) {
  return await invokeScopedCredentialOperation({
    authorization, credential, callResource,
    operation: authorization.scope.operation, method: 'GET', path,
    maxResponseBytes: maxBytes,
    signal,
  }) as SalesforceReadResponse;
}

/// Run one bounded catalog observation at the Site. The MoonBit sync owns
/// resource identity and completeness; this adapter only performs scoped I/O.
export async function syncSalesforceCatalog({
  moon,
  apiVersion,
  connectionRevision,
  orgId,
  syncOccurrence,
  maxObservationBytes,
  listAuthorization,
  authorizationForDescribe,
  credential,
  listLimits: requestedListLimits,
  describeLimits: requestedDescribeLimits,
  retainResponses = false,
  maxRetainedBytes = 0,
  callResource = callHttpsCredentialResource,
  signal,
  // Describe only these listed resources. The observation is then marked
  // truncated unless it covers the whole visible listing: a targeted sync is
  // never a complete Catalog. Without it, the first `maxSelected` are
  // described.
  resources,
}: SalesforceCatalogRequest) {
  const endpoint = typeof apiVersion === 'string' ? moon?.salesforcePrepareCatalogHttpEndpoint(apiVersion) : undefined;
  if (!endpoint ||
      typeof connectionRevision !== 'string' ||
      connectionRevision.length === 0 ||
      !matchesSalesforceCredentialOrg(credential, orgId) ||
      typeof syncOccurrence !== 'string' || syncOccurrence.length === 0 ||
      !count(maxObservationBytes) || maxObservationBytes === 0 ||
      typeof retainResponses !== 'boolean' ||
      (retainResponses && (!count(maxRetainedBytes) ||
        maxRetainedBytes === 0)) ||
      typeof authorizationForDescribe !== 'function' ||
      !credential || typeof callResource !== 'function' ||
      (resources !== undefined && (!Array.isArray(resources) ||
        resources.length === 0 ||
        resources.some(name => typeof name !== 'string' ||
          !namePattern.test(name)) ||
        new Set(resources).size !== resources.length ||
        (retainResponses && resources !== undefined)))) {
    fail('InvalidSalesforceCatalogSync');
  }
  validateLimits(requestedListLimits);
  validateLimits({...requestedDescribeLimits,
    maxResources: requestedDescribeLimits?.maxFields,
    maxSelected: requestedDescribeLimits?.maxFields,
  });
  const context = ownInvocationContext({
    authorization: listAuthorization, credential,
    limits: requestedListLimits,
    callbacks: {authorizationForDescribe, callResource},
  }) as Context;
  const listLimits = context.limits;
  const describeLimits = ownInvocationLimits(requestedDescribeLimits) as DescribeLimits;
  const listScope = moon.salesforceCatalogListAuthorizationScope(context.authorization);
  signal?.throwIfAborted();
  const listResponse = await invokeScopedCredentialOperation({
    ...moon.salesforceCatalogListingRequest(endpoint, listLimits.maxBytes, retainResponses, maxRetainedBytes),
    authorization: context.authorization, credential: context.credential,
    callResource: context.callbacks.callResource, signal,
  }) as SalesforceReadResponse;
  const listing = checked(moon.salesforceProjectHttpListing(listResponse.accepted, listResponse.statusCode ?? 0,
    listResponse.body, listLimits.maxBytes, listLimits.maxNodes, listLimits.maxDepth, listLimits.maxResources,
    listLimits.maxSelected, listLimits.maxNameUnits, resources === undefined ? undefined : [...resources]));
  const sync = moon.salesforceCatalogBegin(listing);
  const selectedNames = moon.salesforceCatalogResourceNames(listing);
  const listBytes = retainResponses ? Buffer.from(listResponse.body) : undefined;
  const described = await moon.salesforceDriveCatalogDescribes({
    authorize: async name => ownInvocationAuthorization(await context.callbacks.authorizationForDescribe(name)),
    sameBinding: invocationBindingsMatch,
    cancelled: () => signal?.aborted === true,
    send: (authorization, path, maxBytes) => scopedGet({
      authorization, path, maxBytes, credential: context.credential,
      callResource: context.callbacks.callResource, signal,
    }),
    acceptDescribe(name, response) {
      checked(moon.salesforceCatalogAcceptHttpDescribe(sync, name, response.accepted, response.statusCode ?? 0,
        response.body, describeLimits.maxBytes, describeLimits.maxNodes, describeLimits.maxDepth,
        describeLimits.maxFields, describeLimits.maxNameUnits));
    },
    construct: action => action(),
  }, sync, endpoint, listScope, selectedNames.length, describeLimits.maxBytes,
  retainResponses, maxRetainedBytes, listBytes?.byteLength ?? 0, false);
  if (!described.ok) throw described.cause;
  const {bodies: describeBodies, useCids: describeUseCids, digests: describeResponseSha256,
    status, interruptionCode} = described.value;
  const observation = checked(moon.salesforcePrepareCatalogObservation(
    sync,
    listScope.namespaceId,
    listScope.principal,
    listScope.environment,
    connectionRevision,
    orgId,
    listScope.siteKey,
    listScope.siteGeneration,
    listScope.connectorRegistration,
    listScope.connectorRevision,
    listScope.resourceOrigin,
    listScope.runInvocationCid,
    listScope.dispatchRequestCid,
    syncOccurrence,
    listResponse.useCid,
    describeUseCids,
    describeResponseSha256,
    maxObservationBytes,
  ));
  return Object.freeze({
    sync,
    listing,
    observation,
    observationCid: moon.salesforceCatalogObservationCid(observation),
    observationJson: moon.salesforceCatalogObservationJson(observation),
    status,
    interruptionCode,
    listUseCid: listResponse.useCid,
    describeUseCids: Object.freeze(describeUseCids),
    describeResponseSha256: Object.freeze(describeResponseSha256),
    retainedResponses: retainResponses ? Object.freeze({
      observationJson: moon.salesforceCatalogObservationJson(observation),
      listBodyBase64: listBytes!.toString('base64'),
      describeBodyBase64: Object.freeze(describeBodies.map(value => value ?? null)),
      listLimits: Object.freeze({...listLimits}),
      describeLimits: Object.freeze({...describeLimits}),
      maxObservationBytes,
    }) : undefined,
  });
}
