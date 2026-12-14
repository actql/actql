// Physical transport of one original accounted Common Job. The installed
// Journal supplies the original-operation callback; this driver cannot issue it.
import {createHash} from 'node:crypto';
import {gunzipSync} from 'node:zlib';
import {setTimeout as delay} from 'node:timers/promises';
import {checked} from '../../../host-common/runtime-result.mjs';
import {AcquisitionOpenError} from '../../../host-common/acquisition-outcome.mjs';
import {ownInvocationAuthorization, ownInvocationLimits, invocationBindingsMatch,
  invokeScopedCredentialOperation} from '../../../host-common/owned-invocation-context.mjs';
import {callHttpsCredentialResource, openHttpsCredentialBinding,
  closeHttpsCredentialBinding} from '../../../site-node/https-credential-resource.mjs';

type LimitName = 'maxBytes' | 'maxNodes' | 'maxDepth' | 'maxFields' | 'maxNameBytes' | 'maxSchemaBytes' |
  'maxRows' | 'maxValueNodes' | 'maxValueTextBytes' | 'maxJobBytes' | 'maxPageTokenBytes' |
  'maxPages' | 'maxResults' | 'timeoutMs' | 'maxRequests' | 'maxRequestBytes' | 'maxSecretBytes' | 'pollDelayMs';
type BigQueryLimits = Readonly<Record<LimitName, number> & {maxTotalRows: bigint; maximumBytesBilled: bigint}>;
type Runtime = Readonly<{
  clientProgramBigQueryRunHttp(prepared: unknown, run: unknown, job: unknown, bounds: BigQueryLimits,
    ports: BigQueryHttpPorts): Promise<HttpRunResult>;
  clientProgramBigQueryDescriptionLimits(bytes: number, nodes: number, depth: number, fields: number, nameBytes: number, schemaBytes: number): unknown;
  clientProgramBigQueryQueryLimits(description: unknown, maxRows: number, maxTotalRows: bigint,
    valueNodes: number, valueTextBytes: number, jobBytes: number, pageTokenBytes: number): unknown;
  clientProgramBigQueryReadAcquisition(prepared: unknown): object;
  clientProgramBigQueryBorrowRead(prepared: unknown, run: unknown, job: unknown, admitted: unknown, pages: number): unknown;
  clientProgramBigQueryBindReadTransport(read: unknown, stop: () => boolean): unknown;
  clientProgramBigQueryPrepareJob(read: unknown, maximumBilled: bigint, results: number, timeout: number, requests: number, requestBytes: number): unknown;
  clientProgramBigQueryJobRecordLimits(bytes: number, nodes: number, depth: number, jobBytes: number, materialBytes: number): unknown;
  clientProgramBigQueryJobOriginalRecord(read: unknown, limits: unknown): unknown;
  clientProgramBigQueryJobOriginalRecordWire(record: unknown): string;
  clientProgramBigQueryRequestMaterial(request: unknown): unknown;
  clientProgramBigQueryAttemptRequest(read: unknown, request: unknown): unknown;
  clientProgramBigQueryRecordResponseLoss(read: unknown, request: unknown): unknown;
  clientProgramBigQueryChargeResponse(read: unknown, request: unknown, status: number, body: Uint8Array): unknown;
  clientProgramBigQueryRecordDecoderRefusal(read: unknown, ticket: unknown): unknown;
  clientProgramBigQueryAcceptResponse(read: unknown, ticket: unknown, decoded: Uint8Array): unknown;
  clientProgramBigQueryNextRequest(read: unknown): unknown;
  clientProgramBigQueryJobOriginalRecordMatchesRequest(read: unknown, request: unknown, record: unknown): boolean;
  clientProgramBigQueryJobComplete(read: unknown): boolean;
  clientProgramBigQueryJobOriginal(read: unknown): unknown;
  clientProgramBigQueryReadUsage(read: unknown): unknown;
  clientProgramBigQueryInterruptRead(read: unknown): void;
  clientProgramBigQueryRetireReadBorrow(read: unknown): unknown;
  clientProgramBigQueryJobRemoteDone(read: unknown): boolean;
}>;
type Frame = Readonly<{
  run: unknown; acquisition: object; requestId: string; runInvocationCid: string; dispatchRequestCid: string;
}>;
type OwnedAuthorization = ReturnType<typeof ownInvocationAuthorization>;
type InvocationScope = OwnedAuthorization['scope'] & Readonly<{
  operation?: string; connectorRegistration?: string; runInvocationCid?: string; dispatchRequestCid?: string;
}>;
type BindingOptions = Parameters<typeof openHttpsCredentialBinding>[0];
type Binding = ReturnType<typeof openHttpsCredentialBinding>;
type Credential = Omit<BindingOptions, 'scope' | 'maxSecretBytes'> & Readonly<{binding?: unknown}>;
type ResourceResponse = Awaited<ReturnType<typeof callHttpsCredentialResource>>;
type JobIdentity = Readonly<{project: string; jobId: string; location: string}>;
type Exchange = Readonly<{sequence: number; method: string; path: string; statusCode: ResourceResponse['statusCode']; useCid: string;
  wireSha256: string; decodedSha256: string}>;
type ReadResult = JobIdentity & Readonly<{pages: number; rows: bigint; exchanges: number; wireBytes: bigint;
  decodedBytes: bigint; lastExchange?: Exchange}>;
type OriginalJob = Readonly<{jobRead: unknown; request: unknown; record: unknown; wire: string; frame: Frame}>;
type ReadOptions = Readonly<{
  moon: Runtime; prepared: unknown; rowRun: Frame; job: unknown; limits: BigQueryLimits;
  authorizationFor(sequence: number): unknown;
  credential: Credential; verifyRead(): unknown; withOriginalJob(job: OriginalJob, send: () => Promise<void>): unknown;
  beginPhysicalAttempt?(): void;
  signal?: AbortSignal; callResource?: typeof callHttpsCredentialResource;
}>;

export const BIGQUERY_SQL_READ_OPERATION = 'bigquery:sql:read';
const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
function authorizeRead(value: unknown, frame: Frame, original?: InvocationScope) {
  const owned = ownInvocationAuthorization(value) as OwnedAuthorization & Readonly<{scope: InvocationScope}>;
  if (owned.scope.operation !== BIGQUERY_SQL_READ_OPERATION ||
      owned.scope.connectorRegistration !== 'bigquery' ||
      owned.scope.runInvocationCid !== frame.runInvocationCid ||
      owned.scope.dispatchRequestCid !== frame.dispatchRequestCid ||
      original !== undefined && !invocationBindingsMatch(owned.scope, original)) {
    fail('ForeignBigQueryReadAuthorization');
  }
  return owned;
}

type HttpRunResult = Readonly<{ok: true; value: ReadResult} |
  {ok: false; cause: unknown; outcome: unknown; details: readonly (readonly [string, PropertyDescriptor])[]}>;
type BigQueryHttpPorts = Readonly<{
  current(): Promise<void>;
  initial(): Promise<OwnedAuthorization>;
  authorization(sequence: number, original: OwnedAuthorization): Promise<OwnedAuthorization>;
  open(authorization: OwnedAuthorization, maxSecretBytes: number): void;
  close(): boolean;
  retire(read: unknown): void;
  original(jobRead: unknown, request: unknown, record: unknown, wire: string, send: () => Promise<void>): unknown;
  send(authorization: OwnedAuthorization, method: string, path: string, body: string | undefined,
    maxRequestBytes: number, maxResponseBytes: number): Promise<ResourceResponse>;
  gunzip(body: Uint8Array, maxOutputLength: number): Uint8Array;
  sha256(body: Uint8Array): string;
  waitAfterRead(milliseconds: number): Promise<void>;
}>;

export async function readBigQuerySqlApi({moon, prepared, rowRun, job, limits,
  authorizationFor, credential, verifyRead, withOriginalJob, beginPhysicalAttempt, signal,
  callResource = callHttpsCredentialResource}: ReadOptions) {
  // This private trusted assembly port must bind the same accepted Run/task,
  // Store epoch and actual prepared occurrence. It confirms the original CAS
  // before invoking sendOriginal once. A record, function or equal CID cannot
  // supply a missing production issuer, credential or current authorization.
  if (typeof withOriginalJob !== 'function') fail('BigQueryOriginalOperationUnavailable');
  const bounds = ownInvocationLimits(limits) as BigQueryLimits;
  const frame = Object.freeze({...rowRun});
  const physicalCredential = Object.freeze({...credential});
  if (!moon || !prepared || !job || !frame.run || !frame.acquisition ||
      typeof frame.requestId !== 'string' || typeof frame.runInvocationCid !== 'string' ||
      typeof frame.dispatchRequestCid !== 'string' || typeof verifyRead !== 'function' ||
      typeof authorizationFor !== 'function' || typeof callResource !== 'function' ||
      physicalCredential.binding !== undefined) fail('InvalidBigQueryPhysicalRead');
  if (moon.clientProgramBigQueryReadAcquisition(prepared) !== frame.acquisition) {
    fail('ForeignBigQueryReadPreparation');
  }
  let binding: Binding;
  const result = await moon.clientProgramBigQueryRunHttp(prepared, frame.run, job, bounds, {
    async current() {
      signal?.throwIfAborted();
      await verifyRead();
      signal?.throwIfAborted();
    },
    async initial() {
      return authorizeRead(await authorizationFor(0), frame);
    },
    async authorization(sequence, original) {
      return authorizeRead(await authorizationFor(sequence), frame, original.scope as InvocationScope);
    },
    open(authorization, maxSecretBytes) {
      binding = openHttpsCredentialBinding({...physicalCredential, scope: authorization.scope, maxSecretBytes} as BindingOptions);
    },
    close() {return closeHttpsCredentialBinding(binding) === 'closed';},
    retire(read) {checked(moon.clientProgramBigQueryRetireReadBorrow(read));},
    original(jobRead, request, record, wire, send) {
      return withOriginalJob(Object.freeze({jobRead, request, record, wire, frame}), send);
    },
    send(authorization, method, path, body, maxRequestBytes, maxResponseBytes) {
      return invokeScopedCredentialOperation({authorization,
        credential: Object.freeze({...physicalCredential, binding, currentBeforeSend: verifyRead}),
        callResource, beginPhysicalAttempt, operation: BIGQUERY_SQL_READ_OPERATION, method, path,
        ...(body === undefined || body === null ? {} : {body}),
        headers: [['user-agent', 'actql-bigquery/0.1']], responseHeaders: ['content-encoding'],
        maxRequestBytes, maxResponseBytes, signal}) as Promise<ResourceResponse>;
    },
    gunzip(body, maxOutputLength) {return gunzipSync(body, {maxOutputLength});},
    sha256(body) {return createHash('sha256').update(body).digest('hex');},
    waitAfterRead(milliseconds) {return delay(milliseconds, undefined, {signal});},
  });
  if (result.ok) return result.value;
  const error = new AcquisitionOpenError(result.cause, result.outcome);
  for (const [key, descriptor] of result.details) Object.defineProperty(error, key, descriptor);
  throw error;
}
