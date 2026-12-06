// Node installation for the portable Result access service. Node owns the
// incremental physical delivery digest; grant and delivery meaning remain in
// the MoonBit publication control used by the common service.
import {createHash} from 'node:crypto';
import {
  deliverAuthorizedResult,
  describeAuthorizedResult,
  inspectAuthorizedDeliveryAttempt,
  installResultAccessAuthority,
  installResultAccessService,
} from '../host-common/result-access.mjs';
import {journalNonnegativeI64} from '../host-common/runtime-result-delivery-control.mjs';
import {finishResultDeliverySink, ResultDeliveryError, sinkWriteFailure, writeResultDeliverySink}
  from '../host-common/result-delivery.mjs';
import type {bindNodeValuesPublicationInstallation} from './client-values-publication-installation.mjs';
import type {Handler} from './in-process-client.mjs';
import type {NodeResultDelivery} from './in-process-result.mjs';
import type {createLocalReadAuthorizations} from './local-result-authorization.mjs';
import type {createLocalResultReadWorkspace} from './local-result-read-workspace.mjs';
import type {openOrdinaryValuesPublisher} from './ordinary-values-publication-owner.mjs';

type AttemptReader = ReturnType<typeof bindNodeValuesPublicationInstallation>['readDeliveryAttemptWire'];
type ResultAuthorization = Pick<ReturnType<typeof createLocalReadAuthorizations>, 'result'>;
type AttemptRequest = Parameters<Handler<'delivery-attempt'>>[0];
type Publication = ReturnType<typeof bindNodeValuesPublicationInstallation>;
type DescriptionRead = Publication['describeResultWire'];
type DescriptionRequest = Parameters<typeof describeAuthorizedResult>[1];
type ResultReadWorkspace = Pick<ReturnType<typeof createLocalResultReadWorkspace>,
  'begin' | 'metadata' | 'journalDecode' | 'journalConstruction' | 'construction' | 'close'>;
type PayloadReader = ReturnType<Awaited<ReturnType<typeof openOrdinaryValuesPublisher>>['preparePayloadReader']>;
type DeliveryWorkspace = Pick<ReturnType<typeof createLocalResultReadWorkspace>,
  'begin' | 'close' | 'deliveryJournalFunding' | 'journalDecode' | 'journalConstruction' | 'construction' | 'metadata' |
  'metadataFinish' | 'prepare' | 'serializer' | 'row' | 'rows'>;
type DeliveryLimits = Parameters<DeliveryWorkspace['prepare']>[2];
type FrameLimits = Parameters<DeliveryWorkspace['prepare']>[3];

const exactKeys = (value: unknown, keys: readonly string[]) => value !== null &&
  typeof value === 'object' && !Array.isArray(value) &&
  Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');

function denyResultAccess(): never {
  throw Object.assign(new Error('ResultAccessDenied'), {code: 'ResultAccessDenied'});
}

export {deliverAuthorizedResult, describeAuthorizedResult, inspectAuthorizedDeliveryAttempt,
  installResultAccessAuthority};

export function installNodeResultAccessService(
  configuration: Omit<Parameters<typeof installResultAccessService>[0], 'createDigest'>,
) {
  if (!exactKeys(configuration, [
    'store', 'control', 'authority', 'now', 'limits', 'frameLimits',
    ...(Object.hasOwn(configuration ?? {}, 'readWorkspace') ? ['readWorkspace'] : []),
  ])) {
    throw new TypeError('InvalidNodeResultAccessService');
  }
  return installResultAccessService({
    ...configuration,
    createDigest() {
      const hash = createHash('sha256');
      return Object.freeze({
        update: bytes => hash.update(bytes),
        finish: () => hash.digest('hex'),
      });
    },
  });
}

export function bindNodeResultDelivery(service: Parameters<typeof deliverAuthorizedResult>[0]): NodeResultDelivery {
  return (request, sink, signal) => deliverAuthorizedResult(service, request, sink, signal);
}

export function bindNodeResultAccess(service: Parameters<typeof deliverAuthorizedResult>[0]) {
  const deliveryAttempt: Handler<'delivery-attempt'> = ({ref, principalId, resultName, attemptId}) =>
    inspectAuthorizedDeliveryAttempt(service, {indexKey: ref, principalId, purpose: 'download',
      resultName, attemptId});
  const describeResult: (request: Parameters<typeof describeAuthorizedResult>[1],
    signal?: AbortSignal) => ReturnType<typeof describeAuthorizedResult> =
    (request, signal) => describeAuthorizedResult(service, request, signal);
  return Object.freeze({deliveryAttempt, describeResult, deliverResult: bindNodeResultDelivery(service)});
}

export function bindNodeJournalReadFunding(workspace: ResultReadWorkspace,
  request: Parameters<ResultReadWorkspace['journalDecode']>[0],
  reserveBody = (bytes: number) => workspace.metadata(request, bytes),
): Parameters<DescriptionRead>[2] {
  return {
    submission(phase, bytes, low, high, nodes, depth) {
      return workspace.journalDecode(request, true, phase, bytes,
        journalNonnegativeI64([low, high]), nodes, depth);
    },
    run(phase, bytes, low, high, nodes, depth) {
      return workspace.journalDecode(request, false, phase, bytes,
        journalNonnegativeI64([low, high]), nodes, depth);
    },
    construction(growth) {
      if (growth > 2147483647n) return false;
      workspace.construction(request, Number(growth));
      return true;
    },
    nested(bytes, nodes, depth) {
      return workspace.journalConstruction(request, bytes, nodes, depth);
    },
    body(bytes) {
      if (bytes > 2147483647n) return false;
      reserveBody(Number(bytes));
      return true;
    },
  };
}

export function installNodeValuesDeliveryAttempt({read, authorization, now, workspace}: Readonly<{
  read: AttemptReader;
  authorization: Pick<ResultAuthorization, 'result'>;
  now(): string;
  workspace: ResultReadWorkspace;
}>): Handler<'delivery-attempt'> {
  if (typeof read !== 'function') {
    throw new TypeError('InvalidNodeResultAccessService');
  }
  return async request => {
    request.signal?.throwIfAborted();
    const facts = Object.freeze({indexKey: request.ref, principalId: request.principalId,
      resultName: request.resultName, purpose: 'download', attemptId: request.attemptId});
    let allowed: boolean;
    try { allowed = await authorization.result(facts, facts); }
    catch { return denyResultAccess(); }
    if (!allowed) return denyResultAccess();
    request.signal?.throwIfAborted();
    workspace.begin(request);
    let failure;
    try {
      const wire = read(request.ref, () => request.signal?.aborted === true, bindNodeJournalReadFunding(workspace, request), {
        principal: facts.principalId, purpose: facts.purpose,
        resultName: facts.resultName, attemptId: facts.attemptId,
      }, now);
      request.signal?.throwIfAborted();
      workspace.metadata(request, Buffer.byteLength(wire));
      return JSON.parse(wire) as unknown;
    } catch (cause) {
      failure = cause;
      throw cause;
    } finally { workspace.close(request, failure); }
  };
}

export function installNodeValuesResultDescription({read, authorization, now, limits,
  maximumBytes, workspace}: Readonly<{
  read: DescriptionRead;
  authorization: Pick<ResultAuthorization, 'result'>;
  now(): string;
  limits: Parameters<DescriptionRead>[4];
  maximumBytes: number;
  workspace: ResultReadWorkspace;
}>): (request: DescriptionRequest, signal?: AbortSignal) => ReturnType<typeof describeAuthorizedResult> {
  return async (input, signal) => {
    const request = Object.freeze({...input, indexKey: Object.freeze({...input.indexKey})});
    signal?.throwIfAborted();
    let allowed: boolean;
    try { allowed = await authorization.result(request, request); }
    catch { return denyResultAccess(); }
    if (!allowed) return denyResultAccess();
    signal?.throwIfAborted();
    workspace.begin(request);
    let failure: unknown;
    try {
      const wire = read(request.indexKey, () => signal?.aborted === true, bindNodeJournalReadFunding(workspace, request),
        request, limits, maximumBytes, now, () => signal?.reason);
      signal?.throwIfAborted();
      return JSON.parse(wire) as Awaited<ReturnType<typeof describeAuthorizedResult>>;
    } catch (cause) {
      failure = cause;
      throw cause;
    } finally { workspace.close(request, failure); }
  };
}

export function installNodeValuesResultDelivery({publication, authorization, now, prepareReader,
  workspace, limits, frameLimits, payloadLimits}: Readonly<{
  publication: Pick<Publication, 'deliverSavedResult'>;
  authorization: ResultAuthorization;
  now(): string;
  prepareReader: (assertCurrent: () => undefined) => PayloadReader;
  workspace: DeliveryWorkspace;
  limits: DeliveryLimits;
  frameLimits: FrameLimits;
  payloadLimits: Parameters<PayloadReader['start']>[1];
}>): NodeResultDelivery {
  return async (input, sink, signal) => {
    const request = Object.freeze({...input, indexKey: Object.freeze({...input.indexKey})});
    signal?.throwIfAborted();
    let allowed: boolean;
    try { allowed = await authorization.result(request, request); }
    catch { return denyResultAccess(); }
    if (!allowed) return denyResultAccess();
    signal?.throwIfAborted();
    workspace.begin(request);
    let failure: unknown;
    let window = payloadLimits.windowBytes;
    const checkCancellation = (): undefined => { signal?.throwIfAborted(); };
    try {
      const fund = bindNodeJournalReadFunding(workspace, request, workspace.deliveryJournalFunding(request));
      return await publication.deliverSavedResult(request.indexKey, fund, {
        attemptId: request.attemptId, resultName: request.resultName, format: request.format,
        principal: request.principalId, purpose: request.purpose, maxBytes: limits.maxWireBytes,
        maxRowBytes: frameLimits.maxRowBytes, maxChunkBytes: window,
      }, {
        prepare(payloadBytes, rowCount, resultSchemaWire, resultFields) {
          workspace.metadataFinish(request, true);
          window = workspace.prepare(request, {payloadBytes: Number(payloadBytes), rowCount: Number(rowCount),
            resultSchemaWire, resultFields}, limits, frameLimits, window);
          return window;
        },
        retain(serializer) { workspace.serializer(request, serializer); },
        open(payload) {
          const reader = prepareReader(checkCancellation);
          return {checkCancellation,
            fundFrame(units) { return workspace.row(request, units).window === window; },
            fundRows(rows) { workspace.rows(request, rows); },
            async receive(offer) {
              await reader.start(payload, {...payloadLimits, windowBytes: window}, async chunk => {
                const refusal = await offer(chunk);
                if (refusal !== undefined) throw refusal.cause;
              }, signal);
            },
            async close() {
              let closed = false, closeFailure: unknown;
              try { closed = await reader.close(); }
              catch (cause) { closeFailure = cause; }
              if (!closed) throw Object.assign(new Error('PublicationStoreCleanupPending', {
                cause: closeFailure,
              }), {code: 'PublicationStoreCleanupPending', cleanupPending: true, cleanupHandle: Object.freeze({
                status: reader.status,
                async retry() { await reader.close(); return reader.status(); },
              })});
            },
          };
        },
        releaseOutput() { workspace.metadataFinish(request); },
        fundOutput(size) { workspace.metadata(request, size); },
        write(bytes) {
          return writeResultDeliverySink(sink, Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength), signal);
        },
        writeFailed: sinkWriteFailure,
        finish() { return finishResultDeliverySink(sink, signal); },
        cancelled() { return signal?.aborted === true; },
        cancelledError() { return signal?.reason ?? new DOMException('The read was cancelled', 'AbortError'); },
        cleanupError(primary, cleanup, retry) {
          const error = Object.assign(new ResultDeliveryError('ResultDeliveryFailed', primary),
            {cleanupErrors: Object.freeze([cleanup])});
          if (retry === undefined) return error;
          let pending = true;
          return Object.assign(error, {cleanupPending: true, cleanupHandle: Object.freeze({
            status: () => Object.freeze({pending}),
            async retry() {
              if (pending) pending = !await retry();
              return Object.freeze({pending});
            },
          })});
        },
      }, now);
    } catch (cause) { failure = cause; throw cause; }
    finally { workspace.close(request, failure, true); }
  };
}
