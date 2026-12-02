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
import {selectLocalNodeReadClock} from '../host-common/runtime-result-delivery-control.mjs';
import type {bindNodeValuesPublicationInstallation} from './client-values-publication-installation.mjs';
import type {Handler} from './in-process-client.mjs';
import type {NodeResultDelivery} from './in-process-result.mjs';
import type {createLocalReadAuthorizations} from './local-result-authorization.mjs';

type AttemptReader = ReturnType<typeof bindNodeValuesPublicationInstallation>['readDeliveryAttemptWire'];
type ResultAuthorization = Pick<ReturnType<typeof createLocalReadAuthorizations>, 'result' | 'resultCurrent'>;
type AttemptRequest = Parameters<Handler<'delivery-attempt'>>[0];
type Publication = ReturnType<typeof bindNodeValuesPublicationInstallation>;
type DeliveryRequest = Parameters<NodeResultDelivery>[0];
type PayloadIO = Parameters<Publication['deliverPayload']>[5];
type PayloadPreparation = Parameters<Publication['preparePayload']>[4];
type DeliveryResources = Pick<PayloadIO, 'limits' | 'fundOffer' | 'fundFrame'> &
  Pick<PayloadPreparation, 'prepareCodecs' | 'serializer'> & Readonly<{
  fund: Parameters<Publication['deliverPayload']>[4];
  maxBytes: number;
  maxResults: number;
  maxRowBytes: number;
  close(failure: unknown): unknown;
}>;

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

export function installNodeValuesDeliveryAttempt({read, authorization, fund, maxResults}: Readonly<{
  read: AttemptReader;
  authorization: ResultAuthorization;
  fund(request: AttemptRequest): Parameters<AttemptReader>[2];
  maxResults: number;
}>): Handler<'delivery-attempt'> {
  if (typeof read !== 'function' || typeof fund !== 'function' ||
      !Number.isSafeInteger(maxResults) || maxResults < 1) {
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
    const current = () => {
      request.signal?.throwIfAborted();
      try {
        if (authorization.resultCurrent(facts, facts) === true) return true;
      } catch { /* The original current Account could not be admitted. */ }
      return denyResultAccess();
    };
    current();
    const wire = read(request.ref, current, fund(request), {
      principal: facts.principalId, purpose: facts.purpose,
      resultName: facts.resultName, attemptId: facts.attemptId, maxResults,
    });
    return JSON.parse(wire) as unknown;
  };
}

export function installNodeValuesResultDelivery({publication, moon, authorization, account, now, prepareReader,
  prepare}: Readonly<{
  publication: Pick<Publication, 'stageFirstDelivery' | 'preparePayload' | 'deliverPayload' | 'observeSuccessfulPayload' | 'failBeforePayload'>;
  moon: unknown;
  authorization: ResultAuthorization;
  account(): unknown;
  now(): string;
  prepareReader: PayloadIO['prepareReader'];
  prepare(request: DeliveryRequest): DeliveryResources;
}>): NodeResultDelivery {
  return async (input, sink, signal) => {
    const request = Object.freeze({...input, indexKey: Object.freeze({...input.indexKey})});
    const resource = prepare(request);
    let failure;
    let sinkCallbackCount = 0;
    const facts = () => ({...request, delivery: {sinkCallbackCount}});
    const current = () => {
      signal?.throwIfAborted();
      try {
        if (authorization.resultCurrent(facts(), request) === true) return true;
      } catch { /* The original current Account could not be admitted. */ }
      return denyResultAccess();
    };
    const authorize = async () => {
      signal?.throwIfAborted();
      let allowed: boolean;
      try { allowed = await authorization.result(facts(), request); }
      catch { return denyResultAccess(); }
      if (!allowed) return denyResultAccess();
      current();
      return {attemptId: request.attemptId, observedAt: now(), maxResults: resource.maxResults, account};
    };
    try {
      const operation = await authorize();
      const clock = selectLocalNodeReadClock(moon, operation.observedAt).original;
      const first = publication.stageFirstDelivery(request.indexKey, current, resource.fund, {
        ...operation, clock, requestedAt: operation.observedAt,
        resultName: request.resultName, format: request.format,
        principal: request.principalId, purpose: request.purpose, maxBytes: resource.maxBytes,
      });
      const unavailable = (): never => {
        throw Object.assign(new Error('ResultUnavailable'), {code: 'ResultUnavailable'});
      };
      if (first.kind !== 'found') return unavailable();
      let payload;
      try {
        payload = publication.preparePayload(request.indexKey, first.value, current, resource.fund, {
          ...operation, maxRowBytes: resource.maxRowBytes, inputChunkBytes: resource.limits.windowBytes,
          prepareCodecs: resource.prepareCodecs, serializer: resource.serializer,
        });
        if (payload.kind !== 'found') return unavailable();
      } catch (cause) {
        publication.failBeforePayload(first.value, resource.fund, cause, now, signal?.aborted === true);
        throw cause;
      }
      try {
        return await publication.deliverPayload(request.indexKey, first.value, payload.value, current, resource.fund, {
          prepareReader, limits: resource.limits, fundOffer: resource.fundOffer, fundFrame: resource.fundFrame,
          signal, authorize, failedAt: now,
          sink: {
            write(bytes, cancellation) { sinkCallbackCount++; return sink.write(bytes, cancellation); },
            finish(cancellation) { sinkCallbackCount++; return sink.finish(cancellation); },
          },
        });
      } catch (primary) {
        if ((primary as {code?: unknown} | undefined)?.code === 'LocalSqliteStoreCommitOutcomeUnknown') {
          try {
            const observed = await authorize();
            return publication.observeSuccessfulPayload(request.indexKey, first.value, payload.value,
              current, resource.fund, observed);
          } catch { /* Keep the original uncertain COMMIT when reconciliation cannot prove it. */ }
        }
        throw primary;
      }
    } catch (cause) { failure = cause; throw cause; }
    finally { await resource.close(failure); }
  };
}
