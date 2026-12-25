import {runtimeField, runtimeIsError} from '../../../../host-common/compiler-binding.generated.mjs';
import {checked} from '../../../../host-common/runtime-result.mjs';
import {callHttpsCredentialResource} from '../../../../site-node/https-credential-resource.mjs';
import {syncSalesforceCatalog} from '../../site/salesforce-catalog-sync.mjs';
import {invocationBindingsMatch, invokeScopedCredentialOperation,
  ownInvocationAuthorization, ownInvocationContext} from
  '../../../../host-common/owned-invocation-context.mjs';

import type {SalesforceCatalogRequest, SalesforceCatalogRuntime, SalesforceCatalogScope, SalesforceReadAuthorization,
  SalesforceReadCall} from '../../site/salesforce-catalog-sync.mjs';

type QueryLimits = Readonly<{maxBytes: number; maxNodes: number; maxDepth: number; maxRows: number;
  maxLocatorUnits: number; maxPages: number; maxTotalRows: number}>;
type QueryInput = [plan: unknown, apiVersion: string, bytes: number, nodes: number, depth: number, rows: number,
  locatorUnits: number, pages: number, totalRows: bigint];
type QueryRuntime = Readonly<{
  salesforceReadProjectionScopeMatches(plan: unknown, namespace: string, principal: string, environment: string,
    site: string, generation: number, registration: string, revision: string, origin: string,
    invocation: string, dispatch: string): boolean;
  salesforceRecheckReadProjection(plan: unknown, current: unknown): unknown;
  salesforceQueryPageResponseSha256(page: unknown): string;
  salesforceQueryPageRowCount(page: unknown): number;
  salesforceBeginQueryRead(...input: QueryInput): unknown;
  salesforceQueryReadNextPath(read: unknown): unknown;
  salesforceQueryReadAcceptPage(read: unknown, path: string, body: Uint8Array): unknown;
  salesforceQueryReadValueViolation(plan: unknown, issue: unknown): string | undefined;
  salesforceQueryReadAcknowledgePage(read: unknown, page: unknown): unknown;
  salesforceQueryReadComplete(read: unknown): boolean;
  salesforceQueryReadRowCount(read: unknown): bigint;
  salesforceQueryReadInterrupt(read: unknown): boolean;
}>;
type CatalogFacts = Readonly<{status: string; observation: unknown; observationCid?: string; observationJson?: string;
  listUseCid?: string; describeUseCids?: readonly (string | undefined)[]}>;
type CatalogRefresh = (options: Readonly<{signal?: AbortSignal}>) => CatalogFacts | PromiseLike<CatalogFacts>;
type CatalogInputs = Omit<SalesforceCatalogRequest, 'moon' | 'credential' | 'callResource' | 'signal'>;
type PageAuthorization = (path: string, index: number) => unknown;
type ConsumePage = (page: unknown, info: Readonly<{path: string; pageIndex: number; charge: unknown}>) => unknown;
type ChargePage = (body: Uint8Array) => unknown;
type ProjectionRuntime = Pick<QueryRuntime, 'salesforceReadProjectionScopeMatches' | 'salesforceRecheckReadProjection'>;
type QueryCallbacks = Readonly<{authorizationForPage: PageAuthorization; consumePage: ConsumePage;
  chargePage?: ChargePage; callResource: SalesforceReadCall}>;
type Context = Omit<ReturnType<typeof ownInvocationContext>, 'authorization' | 'scope' | 'limits' | 'callbacks'> &
  Readonly<{authorization: SalesforceReadAuthorization; scope: SalesforceCatalogScope; limits: QueryLimits;
    callbacks: QueryCallbacks; refreshCatalog: CatalogRefresh | CatalogInputs}>;
type ReadOptions = Readonly<{moon: ProjectionRuntime; plan: unknown; initialAuthorization: SalesforceReadAuthorization;
  credential: object; limits: QueryLimits; refreshCatalog: CatalogRefresh | CatalogInputs;
  apiVersion: string; signal?: AbortSignal}> & Omit<QueryCallbacks, 'callResource'> &
  Readonly<{callResource?: SalesforceReadCall}>;
type QueryOptions = Omit<ReadOptions, 'moon'> & Readonly<{moon: QueryRuntime; onQueryRead?: (read: unknown) => unknown}>;
type RecheckOptions = Pick<ReadOptions, 'moon' | 'plan' | 'credential' | 'refreshCatalog' | 'callResource' | 'signal'>;
type DriveOptions = Pick<ReadOptions, 'initialAuthorization' | 'credential' | 'limits' | 'signal'> & QueryCallbacks &
  Readonly<{moon: Pick<QueryRuntime, 'salesforceQueryPageResponseSha256' | 'salesforceQueryPageRowCount'>}>;
type Page = Readonly<{path: string; useCid: string; responseSha256: string; rows: number}>;
type ReadOwner<Completion> = Readonly<{nextPath(): unknown; acceptPage(path: string, body: Uint8Array): unknown;
  acknowledgePage?(page: unknown): unknown; complete(): boolean; rowCount(): bigint; finish(): Completion;
  interrupt(): unknown}>;

const operation = 'salesforce:query:read';
const count = (value: number) => Number.isSafeInteger(value) && value >= 0;
const fail: (code: string) => never = code => {
  throw Object.assign(new Error(code), {code});
};

function validateLimits(limits: QueryLimits) {
  if (!limits || !count(limits.maxBytes) || limits.maxBytes === 0 ||
      !count(limits.maxNodes) || limits.maxNodes === 0 ||
      !count(limits.maxDepth) || limits.maxDepth === 0 ||
      !count(limits.maxRows) || limits.maxRows === 0 ||
      !count(limits.maxLocatorUnits) || limits.maxLocatorUnits === 0 ||
      !count(limits.maxPages) || limits.maxPages === 0 ||
      !count(limits.maxTotalRows)) {
    fail('InvalidSalesforceQueryLimits');
  }
}

async function validateRead({
  moon,
  plan,
  initialAuthorization,
  authorizationForPage,
  credential,
  refreshCatalog,
  limits,
  consumePage,
  chargePage,
  callResource = callHttpsCredentialResource,
}: ReadOptions) {
  if (!moon || !plan ||
      typeof authorizationForPage !== 'function' ||
      typeof consumePage !== 'function' ||
      (chargePage !== undefined && typeof chargePage !== 'function') || !credential ||
      typeof credential !== 'object' ||
      !refreshCatalog || (typeof refreshCatalog !== 'object' &&
        typeof refreshCatalog !== 'function') ||
      typeof callResource !== 'function') {
    fail('InvalidSalesforceQueryRead');
  }
  validateLimits(limits);
  const context = ownInvocationContext({
    authorization: initialAuthorization, credential, limits,
    callbacks: {authorizationForPage, consumePage, chargePage, callResource},
  });
  const {salesforceQueryAuthorizationScope} = await import(queryDriverUrl.href);
  const scope = salesforceQueryAuthorizationScope(context.authorization, undefined, invocationBindingsMatch) as SalesforceCatalogScope;
  if (!moon.salesforceReadProjectionScopeMatches(
    plan, scope.namespaceId, scope.principal, scope.environment,
    scope.siteKey, scope.siteGeneration, scope.connectorRegistration,
    scope.connectorRevision, scope.resourceOrigin, scope.runInvocationCid,
    scope.dispatchRequestCid,
  )) {
    fail('ForeignSalesforceQueryProjection');
  }
  return Object.freeze({...context,
    refreshCatalog: typeof refreshCatalog === 'function' ? refreshCatalog
      : Object.freeze({...refreshCatalog}),
  }) as Context;
}

// `refreshCatalog` is either a full-sync request or a function returning a
// fresh observation (for example a describe-only recheck of the Resource).
async function recheckCurrentCatalog(options: RecheckOptions) {
  const {moon, plan, credential, refreshCatalog, callResource, signal} = options;
  const refreshed = typeof refreshCatalog === 'function'
    ? await refreshCatalog({signal})
    : await syncSalesforceCatalog({
      ...refreshCatalog,
      moon: moon as ProjectionRuntime & SalesforceCatalogRuntime,
      credential,
      callResource,
      signal,
    });
  const {salesforceCheckQueryCatalogRefresh} = await import(queryDriverUrl.href);
  salesforceCheckQueryCatalogRefresh(refreshed.status, () => {
    checked(moon.salesforceRecheckReadProjection(plan, refreshed.observation));
  });
  return Object.freeze({
    observationCid: refreshed.observationCid,
    observationJson: refreshed.observationJson,
    listUseCid: refreshed.listUseCid,
    describeUseCids: refreshed.describeUseCids,
  });
}

const queryDriverUrl = new URL(
  '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js', import.meta.url);

async function driveQueryPages<Completion extends object>({
  moon,
  initialAuthorization,
  authorizationForPage,
  credential,
  limits,
  consumePage,
  chargePage,
  callResource,
  signal,
}: DriveOptions, scope: SalesforceCatalogScope, owner: ReadOwner<Completion>) {
  const {salesforceDriveQueryHttp, salesforceQueryAuthorizationScope} = await import(queryDriverUrl.href);
  const send = (path: string, supplied: unknown) => {
    const authorization = ownInvocationAuthorization(supplied) as SalesforceReadAuthorization;
    salesforceQueryAuthorizationScope(authorization, scope, invocationBindingsMatch);
    signal?.throwIfAborted();
    return invokeScopedCredentialOperation({authorization, credential, callResource, operation,
      method: 'GET', path, maxResponseBytes: limits.maxBytes, signal});
  };
  const result = await salesforceDriveQueryHttp({
    nextPath: () => checked(owner.nextPath()),
    sendInitial(path: string) {
      signal?.throwIfAborted();
      return send(path, initialAuthorization);
    },
    async sendNext(path: string, index: number) {
      signal?.throwIfAborted();
      return send(path, await authorizationForPage(path, index));
    },
    charge: (body: Uint8Array) => chargePage?.(body),
    acceptPage: (path: string, body: Uint8Array) => checked(owner.acceptPage(path, body)),
    consumePage,
    acknowledgePage: (page: unknown) => owner.acknowledgePage?.(page),
    pageDigest: (page: unknown) => moon.salesforceQueryPageResponseSha256(page),
    pageRows: (page: unknown) => moon.salesforceQueryPageRowCount(page),
    complete: owner.complete,
    finish() {
      const rowCount = owner.rowCount();
      return {...owner.finish(), rowCount};
    },
    interrupt: owner.interrupt,
  }) as Readonly<{ok: true; value: Completion & Readonly<{pages: readonly Page[]; rowCount: bigint}>}> |
    Readonly<{ok: false; cause: unknown}>;
  if (!result.ok) throw result.cause;
  return result.value;
}

/// Read one bounded query and its locator chain at the Site. The MoonBit
/// owner chooses every request path and decides when observation is complete.
/// The caller receives bounded pages, never an implied Acquisition receipt.
export async function readSalesforceQuery(options: QueryOptions) {
  const {moon, plan, apiVersion, limits} = options;
  if (typeof apiVersion !== 'string') fail('InvalidSalesforceQueryRead');
  const context = await validateRead(options);
  const currentCatalog = await recheckCurrentCatalog({
    ...options, credential: context.credential,
    refreshCatalog: context.refreshCatalog,
    callResource: context.callbacks.callResource,
  });
  const ownedLimits = context.limits;
  const read = checked(moon.salesforceBeginQueryRead(
    plan, apiVersion, ownedLimits.maxBytes, ownedLimits.maxNodes,
    ownedLimits.maxDepth, ownedLimits.maxRows,
    ownedLimits.maxLocatorUnits, ownedLimits.maxPages,
    BigInt(ownedLimits.maxTotalRows),
  ));
  try { options.onQueryRead?.(read); }
  catch (cause) {
    moon.salesforceQueryReadInterrupt(read);
    throw cause;
  }
  const result = await driveQueryPages({
    ...options, initialAuthorization: context.authorization,
    authorizationForPage: context.callbacks.authorizationForPage,
    consumePage: context.callbacks.consumePage,
    chargePage: context.callbacks.chargePage,
    callResource: context.callbacks.callResource,
    credential: context.credential, limits: ownedLimits,
  }, context.scope, {
    nextPath: () => moon.salesforceQueryReadNextPath(read),
    acceptPage: (path, body) => {
      const result = moon.salesforceQueryReadAcceptPage(read, path, body);
      const violation = runtimeIsError(result)
        ? moon.salesforceQueryReadValueViolation(plan, runtimeField(result, 0))
        : undefined;
      if (typeof violation === 'string') {
        throw Object.assign(new Error('SalesforceValueViolation'), {
          code: 'SalesforceValueViolation',
          violation: Object.freeze(JSON.parse(violation))});
      }
      return result;
    },
    acknowledgePage: page => checked(
      moon.salesforceQueryReadAcknowledgePage(read, page)),
    complete: () => moon.salesforceQueryReadComplete(read),
    rowCount: () => moon.salesforceQueryReadRowCount(read),
    finish: () => ({read}),
    interrupt: () => moon.salesforceQueryReadInterrupt(read),
  });
  return Object.freeze({...result, currentCatalog});
}
