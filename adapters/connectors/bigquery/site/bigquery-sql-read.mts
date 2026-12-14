// Physical transport of one original accounted Common Job. The installed
// Journal supplies the original-operation callback; this driver cannot issue it.
import {createHash} from 'node:crypto';
import {gunzipSync} from 'node:zlib';
import {setTimeout as delay} from 'node:timers/promises';
import {waitAfterHttpReadFollowUp} from '@actql/client-wire';
import {runtimeField} from '../../../host-common/compiler-binding.generated.mjs';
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
  signal?: AbortSignal; callResource?: typeof callHttpsCredentialResource;
}>;

export const BIGQUERY_SQL_READ_OPERATION = 'bigquery:sql:read';
const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
const count = (value: number) => Number.isSafeInteger(value) && value >= 0 && value <= 2147483647;
const sha = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');

function queryLimits(moon: Runtime, limits: BigQueryLimits) {
  for (const name of ['maxBytes', 'maxNodes', 'maxDepth', 'maxFields',
    'maxNameBytes', 'maxSchemaBytes', 'maxRows', 'maxValueNodes',
    'maxValueTextBytes', 'maxJobBytes', 'maxPageTokenBytes', 'maxPages',
    'maxResults', 'timeoutMs', 'maxRequests', 'maxRequestBytes', 'maxSecretBytes',
    'pollDelayMs'] as const) {
    if (!count(limits[name]) || limits[name] === 0 &&
        !['maxRows', 'timeoutMs', 'pollDelayMs'].includes(name)) {
      fail('InvalidBigQueryReadLimits');
    }
  }
  if (typeof limits.maxTotalRows !== 'bigint' || limits.maxTotalRows < 0n ||
      limits.maxTotalRows > 9223372036854775807n ||
      typeof limits.maximumBytesBilled !== 'bigint' || limits.maximumBytesBilled <= 0n ||
      limits.maximumBytesBilled > 9223372036854775807n) fail('InvalidBigQueryReadLimits');
  return moon.clientProgramBigQueryQueryLimits(
    moon.clientProgramBigQueryDescriptionLimits(limits.maxBytes, limits.maxNodes,
      limits.maxDepth, limits.maxFields, limits.maxNameBytes, limits.maxSchemaBytes),
    limits.maxRows, limits.maxTotalRows, limits.maxValueNodes,
    limits.maxValueTextBytes, limits.maxJobBytes, limits.maxPageTokenBytes);
}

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

function decodeResponse(response: ResourceResponse, limit: number) {
  const encoding = response.headers?.find(pair => pair[0] === 'content-encoding')?.[1];
  if (encoding === undefined || encoding.toLowerCase() === 'identity') return response.body;
  if (encoding.toLowerCase() !== 'gzip') fail('UnsupportedBigQueryResponseEncoding');
  return gunzipSync(response.body, {maxOutputLength: limit});
}

export async function readBigQuerySqlApi({moon, prepared, rowRun, job, limits,
  authorizationFor, credential, verifyRead, withOriginalJob, signal,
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
  const admitted = queryLimits(moon, bounds);
  let read: unknown, jobRead: unknown, binding: Binding | undefined, originalScope: InvocationScope | undefined, bound = false, processing = true;
  let attempted = 0, exchanges = 0, wireBytes = 0n, decodedBytes = 0n;
  let firstOperationEntered = false, firstOperationOpen = false, firstSendEntered = false;
  let firstSendPromise: Promise<void> | undefined;
  let transportLost = false, recordingFailure: unknown, lastObservation: ResourceResponse | undefined,
    lastExchange: Exchange | undefined, failure: unknown, result: ReadResult | undefined;
  let failed = false, recordingFailed = false, sendFailed = false, sendFailure: unknown;
  let cleanupFailed = false, cleanupFailure: unknown;
  try {
    signal?.throwIfAborted();
    await verifyRead();
    signal?.throwIfAborted();
    const initial = authorizeRead(await authorizationFor(0), frame);
    signal?.throwIfAborted();
    await verifyRead();
    signal?.throwIfAborted();
    originalScope = initial.scope;
    binding = openHttpsCredentialBinding({...physicalCredential,
      scope: originalScope, maxSecretBytes: bounds.maxSecretBytes} as BindingOptions);
    read = checked(moon.clientProgramBigQueryBorrowRead(prepared, frame.run, job,
      admitted, bounds.maxPages));
    // The same original stop observer must exist before Common admits any Job
    // preparation. Opening this binding neither resolves a secret nor sends.
    checked(moon.clientProgramBigQueryBindReadTransport(read, () =>
      closeHttpsCredentialBinding(binding!) === 'closed' && !processing));
    bound = true;
    jobRead = checked(moon.clientProgramBigQueryPrepareJob(read, bounds.maximumBytesBilled,
      bounds.maxResults, bounds.timeoutMs, bounds.maxRequests, bounds.maxRequestBytes));
    const recordLimits = moon.clientProgramBigQueryJobRecordLimits(bounds.maxRequestBytes,
      bounds.maxNodes, bounds.maxDepth, bounds.maxJobBytes, bounds.maxRequestBytes);
    const record = checked(moon.clientProgramBigQueryJobOriginalRecord(jobRead, recordLimits));
    const wire = moon.clientProgramBigQueryJobOriginalRecordWire(record);
    const send = async (request: unknown) => {
      const material = moon.clientProgramBigQueryRequestMaterial(request);
      const method = runtimeField(material, 0) as string, path = runtimeField(material, 1) as string;
      const body = runtimeField(material, 2), sequence = runtimeField(material, 3) as number;
      const authorization = sequence === 0 ? initial :
        authorizeRead(await authorizationFor(sequence), frame, originalScope);
      signal?.throwIfAborted();
      await verifyRead();
      signal?.throwIfAborted();
      checked(moon.clientProgramBigQueryAttemptRequest(jobRead, request));
      attempted++;
      let response: ResourceResponse;
      try {
        response = await invokeScopedCredentialOperation({authorization,
          credential: Object.freeze({...physicalCredential, binding, currentBeforeSend: verifyRead}),
          callResource, operation: BIGQUERY_SQL_READ_OPERATION, method, path,
          ...(body === undefined || body === null ? {} : {body}),
          headers: [['user-agent', 'actql-bigquery/0.1']], responseHeaders: ['content-encoding'],
          maxRequestBytes: bounds.maxRequestBytes, maxResponseBytes: bounds.maxBytes, signal}) as ResourceResponse;
      } catch (error) {
        transportLost = true;
        try { checked(moon.clientProgramBigQueryRecordResponseLoss(jobRead, request)); }
        catch (secondary) { recordingFailed = true; recordingFailure = secondary; }
        throw error;
      }
      lastObservation = response;
      const ticket = checked(moon.clientProgramBigQueryChargeResponse(jobRead, request,
        response.statusCode!, response.body));
      exchanges++;
      wireBytes += BigInt(response.body.byteLength);
      await verifyRead();
      signal?.throwIfAborted();
      let decoded;
      try { decoded = decodeResponse(response, bounds.maxBytes); }
      catch (error) {
        try { checked(moon.clientProgramBigQueryRecordDecoderRefusal(jobRead, ticket)); }
        catch (secondary) { recordingFailed = true; recordingFailure = secondary; }
        throw error;
      }
      decodedBytes += BigInt(decoded.byteLength);
      await verifyRead();
      signal?.throwIfAborted();
      checked(moon.clientProgramBigQueryAcceptResponse(jobRead, ticket, decoded));
      lastExchange = Object.freeze({sequence, method, path, statusCode: response.statusCode,
        useCid: response.useCid, wireSha256: sha(response.body), decodedSha256: sha(decoded)});
    };
    while (true) {
      const request = checked(moon.clientProgramBigQueryNextRequest(jobRead));
      if (request === undefined || request === null) break;
      const sequence = runtimeField(moon.clientProgramBigQueryRequestMaterial(request), 3);
      if (sequence === 0) {
        if (!moon.clientProgramBigQueryJobOriginalRecordMatchesRequest(jobRead, request, record)) {
          fail('ForeignBigQueryOriginalJob');
        }
        firstOperationEntered = firstOperationOpen = true;
        let originalOperationFailure: unknown;
        let originalOperationFailed = false;
        try {
          await withOriginalJob(Object.freeze({jobRead, request, record, wire, frame}), () => {
            if (!firstOperationOpen || firstSendEntered) fail('BigQueryOriginalJobAlreadyAttempted');
            firstSendEntered = true;
            // The original callback cannot move dispatch past a failed await
            // or return. Recheck the same live material before physical use.
            if (!moon.clientProgramBigQueryJobOriginalRecordMatchesRequest(jobRead, request, record)) {
              fail('ForeignBigQueryOriginalJob');
            }
            firstSendPromise = send(request);
            // Retain and observe the original send even if a trusted caller
            // returns or throws without awaiting the supplied operation.
            void firstSendPromise.catch(() => {});
            return firstSendPromise;
          });
        } catch (error) { originalOperationFailed = true; originalOperationFailure = error; }
        finally { firstOperationOpen = false; }
        if (firstSendPromise !== undefined) {
          try { await firstSendPromise; }
          catch (error) {
            sendFailed = true;
            sendFailure = error;
            if (!originalOperationFailed) {
              originalOperationFailed = true;
              originalOperationFailure = error;
            }
          }
        }
        if (originalOperationFailed) throw originalOperationFailure;
        if (!firstSendEntered) fail('BigQueryOriginalJobUnresolved');
      } else {
        await send(request);
        const waiting = waitAfterHttpReadFollowUp(bounds.pollDelayMs,
          milliseconds => delay(milliseconds, undefined, {signal}));
        if (waiting !== null) await waiting;
      }
    }
    if (!moon.clientProgramBigQueryJobComplete(jobRead)) fail('BigQueryReadIncomplete');
    const original = moon.clientProgramBigQueryJobOriginal(jobRead);
    const usage = moon.clientProgramBigQueryReadUsage(read);
    result = Object.freeze({project: runtimeField(original, 0) as string, jobId: runtimeField(original, 1) as string,
      location: runtimeField(original, 2) as string, pages: runtimeField(usage, 0) as number, rows: runtimeField(usage, 1) as bigint,
      exchanges, wireBytes, decodedBytes, lastExchange});
  } catch (error) {
    // Any JavaScript value, including undefined, is a legitimate rejection.
    // Presence must not depend on its value or replace it after another await.
    failed = true;
    failure = error;
    if (read !== undefined) moon.clientProgramBigQueryInterruptRead(read);
  }
  processing = false;
  let stopped = binding === undefined;
  try {
    if (bound) {
      checked(moon.clientProgramBigQueryRetireReadBorrow(read));
      stopped = true;
    } else {
      if (binding !== undefined) stopped = closeHttpsCredentialBinding(binding) === 'closed';
      if (read !== undefined) checked(moon.clientProgramBigQueryRetireReadBorrow(read));
    }
  } catch (error) {
    cleanupFailed = true;
    cleanupFailure = error;
    if (!failed) {
      failed = true;
      failure = Object.assign(new Error('BigQueryReadCleanupPending', {cause: error}),
        {code: 'BigQueryReadCleanupPending'});
    }
  }
  if (!stopped && !failed) {
    failed = true;
    failure = Object.assign(new Error('BigQueryReadCleanupPending'), {code: 'BigQueryReadCleanupPending'});
  }
  if (failed) {
    const remoteDone = jobRead !== undefined && moon.clientProgramBigQueryJobRemoteDone(jobRead);
    const outcome = !stopped || transportLost || firstOperationEntered && !firstSendEntered ||
      attempted !== 0 && !remoteDone ? 'unknown' : attempted === 0 ? 'not_started' : 'stopped';
    const error = new AcquisitionOpenError(failure, outcome) as AcquisitionOpenError & {originalJob?: JobIdentity};
    if (lastObservation !== undefined) Object.defineProperty(error, 'observation', {value: lastObservation});
    if (recordingFailed) Object.defineProperty(error, 'recordingFailure', {value: recordingFailure});
    if (sendFailed) Object.defineProperty(error, 'sendFailure', {value: sendFailure});
    if (cleanupFailed) Object.defineProperty(error, 'cleanupFailure', {value: cleanupFailure});
    if (jobRead !== undefined) {
      const original = moon.clientProgramBigQueryJobOriginal(jobRead);
      error.originalJob = Object.freeze({project: runtimeField(original, 0) as string,
        jobId: runtimeField(original, 1) as string, location: runtimeField(original, 2) as string});
    }
    throw error;
  }
  return result;
}
