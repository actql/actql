import {checked} from '../../../host-common/runtime-result.mjs';
import {callHttpsCredentialResource, withHttpsCredentialRunResponseOriginal} from
  '../../../site-node/https-credential-resource.mjs';
import {matchesSalesforceCredentialOrg} from
  './salesforce-credential-binding.mjs';
import {invocationBindingsMatch, invokeScopedCredentialOperation,
  ownInvocationAuthorization, ownInvocationLimits} from
  '../../../host-common/owned-invocation-context.mjs';

import type {SalesforceCatalogRequest, SalesforceCatalogRuntime, SalesforceCatalogScope,
  SalesforceReadAuthorization} from './salesforce-catalog-sync.mjs';

type CredentialOriginal = Parameters<typeof withHttpsCredentialRunResponseOriginal>;
type Response = CredentialOriginal[0];
type Credential = SalesforceCatalogRequest['credential'];
type PublicationCredential = Credential & Readonly<{control: CredentialOriginal[1]; journal: CredentialOriginal[2]}>;
type DescribeLimits = SalesforceCatalogRequest['describeLimits'];
type DescribeRuntime = Pick<SalesforceCatalogRuntime, 'salesforceCatalogCancel' | 'salesforceCatalogResponseSha256' |
  'salesforceCatalogAcceptHttpDescribe' | 'salesforcePrepareCatalogHttpEndpoint' | 'salesforceCatalogHttpPath' |
  'salesforceDriveCatalogDescribes' | 'salesforcePrepareCatalogObservation' | 'salesforceCatalogObservationJson' |
  'salesforceCatalogObservationCid'> & Readonly<{
    salesforceCatalogBeginNamed(names: readonly string[]): unknown;
    salesforceCatalogResourceState(sync: unknown, name: string): number;
    salesforceRetainNamedDescribeOriginals(result: unknown, credential: unknown, responses: readonly OriginalResponse[] | undefined): void;
    salesforceBorrowNamedDescribeOriginals(result: unknown, credential: unknown, names: readonly string[] | undefined):
      readonly OriginalResponse[] | undefined;
  }>;
type Evidence<Nullable> = Readonly<{
  version: typeof NAMED_EVIDENCE_VERSION; names: readonly string[]; outcomes: readonly number[];
  describeBodyBase64: readonly (string | null)[];
  describeUseCids: readonly (string | Nullable)[]; describeResponseSha256: readonly (string | Nullable)[];
  describeLimits: DescribeLimits; maxObservationBytes: number; observationJson: string;
}>;
type Construct = <Value>(scope: undefined, callback: () => Value, inputs: readonly []) => Value;
type ObserveLocalDescription = (sync: unknown, scope: SalesforceCatalogScope, useCid: string,
  digest: string, maxObservationBytes: number) => boolean;
type Describe = Omit<SalesforceCatalogRequest,
  'moon' | 'listLimits' | 'listAuthorization' | 'retainResponses' | 'resources'> & Readonly<{
    moon: DescribeRuntime; resources: readonly string[]; retainEvidence?: boolean;
    retainPublicationOriginals?: boolean; controlConstruction?: Construct; observeLocalDescription?: ObserveLocalDescription;
  }>;
type OriginalResponse = Readonly<{name: string; response: Response; path: string}>;
type DescribeResult = Awaited<ReturnType<typeof describeSalesforceResources>>;
type PublicationOriginals = Pick<DescribeResult, 'observation' | 'observationJson' | 'observationCid'> & Readonly<{
  evidence: Evidence<null>;
  operations: readonly (Parameters<CredentialOriginal[3]>[0] & Readonly<{name: string}>)[];
}>;
type RecoverBinding = Readonly<Record<'namespace_id' | 'principal' | 'environment' | 'connection_revision' |
  'org_id' | 'site_key' | 'connector_registration' | 'connector_revision' | 'resource_origin' |
  'run_invocation_cid' | 'dispatch_request_cid' | 'sync_occurrence', string> & {site_generation: number}>;
type RecoverRuntime = Pick<SalesforceCatalogRuntime, 'salesforceCatalogObservationCid'> & Readonly<{
  salesforceRecoverNamedCatalogObservation(observation: string, names: readonly string[],
    describes: readonly (Uint8Array | undefined)[], outcomes: readonly number[], namespace: string,
    principal: string, environment: string, revision: string, org: string, site: string, generation: number,
    registration: string, connectorRevision: string, origin: string, invocation: string, dispatch: string,
    occurrence: string, describeUses: readonly (string | undefined)[], responseDigests: readonly (string | undefined)[],
    describeBytes: number, describeNodes: number, describeDepth: number, describeFields: number,
    describeNameUnits: number, observationBytes: number): unknown;
}>;
type Recovery = Readonly<{moon: RecoverRuntime; evidence: Evidence<null | undefined>;
  expectedObservationCid: string; beforeRecover?: (evidence: Evidence<null | undefined>,
    bodies: readonly (Uint8Array | undefined)[] | undefined) => unknown}>;

const namePattern = /^[A-Za-z_][A-Za-z0-9_]*$/;
const describeOperation = 'salesforce:catalog:describe';
export {describeOperation as salesforceDescribeOperation};
export const NAMED_EVIDENCE_VERSION = 'actql-salesforce-named-evidence/0.1';

const count = (value: number) => Number.isInteger(value) && value >= 0 &&
  value <= 2_147_483_647;
const fail: (code: string) => never = code => {
  throw Object.assign(new Error(code), {code});
};

/// Describe exactly the named Resources, without the provider's full sObject
/// listing. Each describe uses its own authorization, which the caller issues
/// only after deciding metadata read authority for that Resource. The
/// observation is always incomplete; `retainEvidence` keeps the exact
/// describe responses so the observation can be reprojected later without
/// provider I/O.
export async function describeSalesforceResources({
  moon, apiVersion, connectionRevision, orgId, syncOccurrence,
  maxObservationBytes, resources, authorizationForDescribe, credential,
  describeLimits: requestedLimits, retainEvidence = false,
  retainPublicationOriginals = false,
  maxRetainedBytes = 0, callResource = callHttpsCredentialResource, signal, controlConstruction, observeLocalDescription,
}: Describe) {
  const endpoint = typeof apiVersion === 'string' ? moon?.salesforcePrepareCatalogHttpEndpoint(apiVersion) : undefined;
  if (!endpoint ||
      typeof connectionRevision !== 'string' || connectionRevision === '' ||
      !matchesSalesforceCredentialOrg(credential, orgId) ||
      typeof syncOccurrence !== 'string' || syncOccurrence === '' ||
      !count(maxObservationBytes) || maxObservationBytes === 0 ||
      !Array.isArray(resources) || resources.length === 0 ||
      resources.some(name => typeof name !== 'string' ||
        !namePattern.test(name)) ||
      new Set(resources).size !== resources.length ||
      typeof authorizationForDescribe !== 'function' ||
      typeof retainEvidence !== 'boolean' ||
      typeof retainPublicationOriginals !== 'boolean' ||
      (retainPublicationOriginals && !retainEvidence) ||
      (retainEvidence && (!count(maxRetainedBytes) ||
        maxRetainedBytes === 0)) ||
      typeof callResource !== 'function' ||
      controlConstruction !== undefined && typeof controlConstruction !== 'function') {
    fail('InvalidSalesforceNamedDescribe');
  }
  const limits = ownInvocationLimits(requestedLimits) as DescribeLimits;
  if (!count(limits.maxBytes) || limits.maxBytes === 0 ||
      !count(limits.maxNodes) || !count(limits.maxDepth) ||
      !count(limits.maxFields) || !count(limits.maxNameUnits)) {
    fail('InvalidSalesforceCatalogLimits');
  }
  // The same Run control frame backs each synchronous phase. The HTTP await
  // stays outside it; retained Catalog/evidence backing survives between phases.
  const construct = <Value,>(callback: () => Value) => controlConstruction === undefined ? callback()
    : controlConstruction(undefined, callback, []);
  const names = Object.freeze([...resources]);
  const sync = construct(() => checked(moon.salesforceCatalogBeginNamed(names)));
  let acceptedLocalDescribe = false;
  const described = await moon.salesforceDriveCatalogDescribes<Response>({
    authorize: async name => ownInvocationAuthorization(await authorizationForDescribe(name)),
    sameBinding: invocationBindingsMatch,
    cancelled: () => signal?.aborted === true,
    send: (authorization, path, maxResponseBytes, retainOriginal) => invokeScopedCredentialOperation({
      authorization, credential: retainOriginal ? {...credential, retainRunResponseOriginal: true} : credential,
      callResource, operation: describeOperation, method: 'GET', path, maxResponseBytes, signal,
    }) as Response | PromiseLike<Response>,
    acceptDescribe(name, response) {
      if (observeLocalDescription !== undefined) {
        acceptedLocalDescribe = response.accepted && response.statusCode === 200;
      }
      checked(moon.salesforceCatalogAcceptHttpDescribe(sync, name, response.accepted, response.statusCode ?? 0,
        response.body, limits.maxBytes, limits.maxNodes, limits.maxDepth, limits.maxFields, limits.maxNameUnits));
    },
    construct,
  }, sync, endpoint, undefined, names.length, limits.maxBytes, retainEvidence, maxRetainedBytes, 0,
  retainPublicationOriginals);
  if (!described.ok) throw described.cause;
  const {scope, bodies, useCids, digests, status, interruptionCode, originals} = described.value;
  if (observeLocalDescription !== undefined && status !== 'interrupted') {
    // Both projections use the exact same completed named sync and physical
    // receipt. The transient Local check returns before the Site evidence
    // constructor enters the existing synchronous frame.
    const admitted = construct(() => names.length === 1 && acceptedLocalDescribe &&
      scope.operation === describeOperation && typeof useCids[0] === 'string' &&
      typeof digests[0] === 'string' &&
      observeLocalDescription(sync, scope, useCids[0], digests[0], maxObservationBytes));
    if (!admitted) fail('SalesforceLocalCatalogDescribeNotAdmitted');
  }
  return construct(() => {
    const observation = checked(moon.salesforcePrepareCatalogObservation(
      sync, scope!.namespaceId, scope!.principal, scope!.environment,
      connectionRevision, orgId, scope!.siteKey, scope!.siteGeneration,
      scope!.connectorRegistration, scope!.connectorRevision,
      scope!.resourceOrigin, scope!.runInvocationCid, scope!.dispatchRequestCid,
      syncOccurrence, '', useCids, digests, maxObservationBytes));
    const observationJson = moon.salesforceCatalogObservationJson(observation);
    const outcomes = names.map(name =>
      moon.salesforceCatalogResourceState(sync, name));
    const result = Object.freeze({
      observation, observationJson,
      observationCid: moon.salesforceCatalogObservationCid(observation),
      status,
      interruptionCode,
      evidence: retainEvidence ? Object.freeze({
        version: NAMED_EVIDENCE_VERSION,
        names,
        outcomes: Object.freeze(outcomes),
        describeBodyBase64: Object.freeze(bodies.map(value => value ?? null)),
        describeUseCids: Object.freeze(useCids.map(value => value ?? null)),
        describeResponseSha256: Object.freeze(
          digests.map(value => value ?? null)),
        describeLimits: Object.freeze({...limits}),
        maxObservationBytes,
        observationJson,
      }) : undefined,
    });
    moon.salesforceRetainNamedDescribeOriginals(result, credential, originals);
    return result;
  });
}

// The same physical Credential Owner confirms the original grant/use and raw
// response. This synchronous projection issues neither authority nor custody.
export function withSalesforceNamedDescribeOriginals<Value>(moon: Pick<DescribeRuntime, 'salesforceBorrowNamedDescribeOriginals'>,
  result: DescribeResult, credential: PublicationCredential, consume: (originals: PublicationOriginals) => Value) {
  const responses = moon.salesforceBorrowNamedDescribeOriginals(result, credential, result.evidence?.names);
  if (responses === undefined || typeof consume !== 'function') {
    fail('SalesforceDescribeOriginalUnavailable');
  }
  const operations = responses.map(({name, response, path}, index) =>
    withHttpsCredentialRunResponseOriginal(response, credential.control,
      credential.journal, facts => {
        if (name !== result.evidence!.names[index] || facts.method !== 'GET' ||
            facts.scope.operation !== describeOperation || facts.path !== path ||
            facts.requestBodyBytes !== 0 ||
            facts.response !== response || response.useCid !== result.evidence!.describeUseCids[index] ||
            facts.responseSha256 !== result.evidence!.describeResponseSha256[index] ||
            response.body.toString('base64') !== result.evidence!.describeBodyBase64[index]) {
          fail('SalesforceDescribeOriginalChanged');
        }
        return Object.freeze({name, ...facts});
      }));
  // Raw aliases reach the synchronous finisher. The Credential Owner remains
  // the sole membership/hash authority before any result can leave this borrow.
  const recheckOriginals = () => {
    for (const {response} of responses) {
      withHttpsCredentialRunResponseOriginal(response, credential.control,
        credential.journal, () => undefined);
    }
  };
  let value: Value;
  try {
    value = consume(Object.freeze({observation: result.observation,
      observationJson: result.observationJson, observationCid: result.observationCid,
      evidence: result.evidence!, operations: Object.freeze(operations)}));
    if (value !== null && value !== undefined && typeof (value as {then?: unknown}).then === 'function') {
      void Promise.resolve(value).catch(() => {});
      fail('InvalidSalesforcePublicationConsumer');
    }
  } catch (cause) {
    // Observe and latch changed original membership even on failure, while
    // retaining the finisher's exact primary exception and cleanup carrier.
    try { recheckOriginals(); } catch { /* The original Credential Owner retains this failure. */ }
    throw cause;
  }
  recheckOriginals();
  return value;
}

/// Reproject retained describe-only evidence. It must reproduce the exact
/// observation (`expectedObservationCid`); no credential or provider I/O is
/// used, and the result stays incomplete.
export function recoverNamedSalesforceObservation({moon, evidence,
  expectedObservationCid, beforeRecover}: Recovery) {
  if (!moon || evidence?.version !== NAMED_EVIDENCE_VERSION ||
      !Array.isArray(evidence.names) ||
      typeof evidence.observationJson !== 'string' ||
      typeof expectedObservationCid !== 'string') {
    fail('InvalidSalesforceNamedEvidence');
  }
  const n = evidence.names.length;
  for (const key of ['outcomes', 'describeBodyBase64', 'describeUseCids',
    'describeResponseSha256'] as const) {
    if (!Array.isArray(evidence[key]) || evidence[key].length !== n) {
      fail('InvalidSalesforceNamedEvidence');
    }
  }
  const binding = JSON.parse(evidence.observationJson).binding as RecoverBinding;
  const limits = evidence.describeLimits;
  // The caller's existing member token already funds the encoded input and
  // binary/lexical prelude. Wider inventories keep the complete old quote
  // BEFORE allocation; the exact one-body case grows after observing bytes.
  if (beforeRecover !== undefined && typeof beforeRecover !== 'function') {
    fail('InvalidSalesforceNamedEvidence');
  }
  if (n !== 1) beforeRecover?.(evidence, undefined);
  const bodies = evidence.describeBodyBase64.map(value => value === null ? undefined
    : Buffer.from(value, 'base64'));
  if (n === 1) beforeRecover?.(evidence, bodies);
  const observation = checked(moon.salesforceRecoverNamedCatalogObservation(
    evidence.observationJson, [...evidence.names], bodies,
    [...evidence.outcomes],
    binding.namespace_id, binding.principal, binding.environment,
    binding.connection_revision, binding.org_id, binding.site_key,
    binding.site_generation, binding.connector_registration,
    binding.connector_revision, binding.resource_origin,
    binding.run_invocation_cid, binding.dispatch_request_cid,
    binding.sync_occurrence,
    evidence.describeUseCids.map(value => value ?? undefined),
    evidence.describeResponseSha256.map(value => value ?? undefined),
    limits.maxBytes, limits.maxNodes, limits.maxDepth, limits.maxFields,
    limits.maxNameUnits, evidence.maxObservationBytes));
  if (moon.salesforceCatalogObservationCid(observation) !==
      expectedObservationCid) {
    fail('ForeignSalesforceNamedEvidence');
  }
  return observation;
}
