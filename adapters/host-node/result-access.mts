// Node installation for the portable Result access service. Node owns the
// incremental physical delivery digest; grant and delivery meaning remain in
// the MoonBit publication control used by the common service.
import {createHash} from 'node:crypto';
import {
  deliverAuthorizedResult,
  describeAuthorizedResult,
  inspectAuthorizedDeliveryAttempt,
  installResultAccessAuthority,
  installResultDescription,
  installResultAccessService,
  ResultAccessError,
} from '../host-common/result-access.mjs';
import {journalNonnegativeI64, selectLocalNodeReadClock} from '../host-common/runtime-result-delivery-control.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {bindNodeValuesPublicationInstallation} from './client-values-publication-installation.mjs';
import type {Handler} from './in-process-client.mjs';
import type {NodeResultDelivery} from './in-process-result.mjs';
import type {createLocalReadAuthorizations} from './local-result-authorization.mjs';
import type {createLocalResultReadWorkspace} from './local-result-read-workspace.mjs';

type AttemptReader = ReturnType<typeof bindNodeValuesPublicationInstallation>['readDeliveryAttemptWire'];
type ResultAuthorization = Pick<ReturnType<typeof createLocalReadAuthorizations>, 'result' | 'resultCurrent'>;
type AttemptRequest = Parameters<Handler<'delivery-attempt'>>[0];
type Publication = ReturnType<typeof bindNodeValuesPublicationInstallation>;
type DescriptionRead = Publication['readResultDescriptionOriginals'];
type DescriptionInstallation = Parameters<typeof installResultDescription>[0];
type DescriptionStore = DescriptionInstallation['store'];
type DescriptionRequest = Parameters<DescriptionStore['read']>[0];
type DescriptionObservation = ReturnType<DescriptionRead>;
type ResultReadWorkspace = Pick<ReturnType<typeof createLocalResultReadWorkspace>,
  'begin' | 'metadata' | 'journalDecode' | 'journalConstruction' | 'construction' | 'close'>;
type PayloadIO = Parameters<Publication['deliverPayload']>[5];
type DeliveryFunding = Parameters<Publication['stageFirstDelivery']>[2];
type BorrowSavedJournal = NonNullable<DeliveryFunding['journalOriginal']>;
type DeliveryWorkspace = Pick<ReturnType<typeof createLocalResultReadWorkspace>,
  'begin' | 'close' | 'journalDecode' | 'journalConstruction' | 'construction' | 'metadata' |
  'metadataData' | 'metadataFinish' | 'prepare' | 'serializer' | 'row' | 'withCaptureScratch'>;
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
  request: Parameters<ResultReadWorkspace['journalDecode']>[0]): Parameters<DescriptionRead>[2] {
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
    body(extent) {
      const bytes = journalNonnegativeI64(extent);
      if (bytes > 2147483647n) return false;
      workspace.metadata(request, Number(bytes));
      return true;
    },
  };
}

export function installNodeValuesDeliveryAttempt({read, authorization, workspace, maxResults}: Readonly<{
  read: AttemptReader;
  authorization: ResultAuthorization;
  workspace: ResultReadWorkspace;
  maxResults: number;
}>): Handler<'delivery-attempt'> {
  if (typeof read !== 'function' ||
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
    workspace.begin(request);
    let failure;
    try {
      const wire = read(request.ref, current, bindNodeJournalReadFunding(workspace, request), {
        principal: facts.principalId, purpose: facts.purpose,
        resultName: facts.resultName, attemptId: facts.attemptId, maxResults,
      });
      workspace.metadata(request, Buffer.byteLength(wire));
      return JSON.parse(wire) as unknown;
    } catch (cause) {
      failure = cause;
      throw cause;
    } finally { workspace.close(request, failure); }
  };
}

export function installNodeValuesResultDescription({read, control, authority, authorization, now, limits,
  maxResults, workspace}: Readonly<{
  read: DescriptionRead;
  control: DescriptionInstallation['control'] & Parameters<DescriptionRead>[3]['control'];
  authority: DescriptionInstallation['authority'];
  authorization: Pick<ResultAuthorization, 'resultCurrent'>;
  now(): string;
  limits: DescriptionInstallation['limits'];
  maxResults: number;
  workspace: ResultReadWorkspace;
}>): ReturnType<typeof installResultDescription> {
  return async (input, signal) => {
    let selected: Readonly<{request: DescriptionRequest; observation: DescriptionObservation}> | undefined;
    let workspaceRequest: DescriptionRequest | undefined;
    let failure;
    const current = (request: DescriptionRequest) => {
      signal?.throwIfAborted();
      try {
        if (authorization.resultCurrent(request, request) === true) return true;
      } catch { /* The original current Account could not be admitted. */ }
      return denyResultAccess();
    };
    const describe = installResultDescription({authority, control, limits, now,
      store: {
        read(request) {
          current(request);
          workspace.begin(request, control);
          workspaceRequest = request;
          const observation = read(request.indexKey, () => current(request), bindNodeJournalReadFunding(workspace, request),
            {resultName: request.resultName, maxResults, control});
          selected = {request, observation};
          return observation.stored.kind === 'found' ? observation.stored.value : undefined;
        },
        consume(original, grant, request, maximumUses) {
          if (selected?.request !== request || selected.observation.stored.kind !== 'found' ||
              selected.observation.stored.value !== original) denyResultAccess();
          try { return selected.observation.consumeManifestRead(grant, request.attemptId, maximumUses); }
          catch (cause) {
            if ((cause as {code?: unknown} | undefined)?.code === 'RunStateObservationChanged') {
              throw new ResultAccessError('ResultDescriptionUnavailable', cause);
            }
            throw cause;
          }
        },
        current(original, request) {
          if (selected?.request !== request || selected.observation.stored.kind !== 'found' ||
              selected.observation.stored.value !== original) return false;
          try { return selected.observation.manifestReadCurrent(); }
          catch (cause) {
            if ((cause as {code?: unknown} | undefined)?.code === 'RunStateObservationChanged') return false;
            throw cause;
          }
        },
      },
      sampleClock(clockContractCid) {
        const observation = selected?.observation;
        if (observation?.stored.kind !== 'found' ||
            control.resultRetentionClockContractCid(observation.stored.value.retention) !== clockContractCid) {
          throw new ResultAccessError('InvalidResultAccessClock');
        }
        return observation.sampleClock(now);
      },
    });
    try { return await describe(input, signal); }
    catch (cause) { failure = cause; throw cause; }
    finally { if (workspaceRequest !== undefined) workspace.close(workspaceRequest, failure); }
  };
}

export function installNodeValuesResultDelivery({publication, moon, authorization, account, now, prepareReader,
  workspace, limits, frameLimits, payloadLimits, maxResults}: Readonly<{
  publication: Pick<Publication, 'stageFirstDelivery' | 'preparePayload' | 'deliverPayload' | 'observeSuccessfulPayload' | 'failBeforePayload'>;
  moon: unknown;
  authorization: ResultAuthorization;
  account(): unknown;
  now(): string;
  prepareReader: PayloadIO['prepareReader'];
  workspace: DeliveryWorkspace;
  limits: DeliveryLimits;
  frameLimits: FrameLimits;
  payloadLimits: PayloadIO['limits'];
  maxResults: number;
}>): NodeResultDelivery {
  return async (input, sink, signal) => {
    const request = Object.freeze({...input, indexKey: Object.freeze({...input.indexKey})});
    let retained: Readonly<{stamp: Parameters<BorrowSavedJournal>[0];
      original: ReturnType<BorrowSavedJournal>}> | null | undefined;
    const fund = Object.freeze<DeliveryFunding>({...bindNodeJournalReadFunding(workspace, request),
      journalOriginal(stamp, same, select) {
        if (retained !== undefined) {
          if (retained !== null && same(retained.stamp, stamp)) return retained.original;
          retained = null;
          return select();
        }
        // Keep the first original while its admitted workspace hold is live.
        // A changed stamp uses a fresh loan and retires the earlier original.
        const original = select();
        retained = {stamp, original};
        return original;
      },
      withCaptureScratch: <Value extends SynchronousRuntimeData>(use: (reserve: (peak: number) => boolean) => Value) =>
        workspace.withCaptureScratch(request, use),
    });
    let workspaceOpened = false;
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
      return {attemptId: request.attemptId, observedAt: now(), maxResults, account};
    };
    try {
      const operation = await authorize();
      workspace.begin(request);
      workspaceOpened = true;
      const clock = selectLocalNodeReadClock(moon, operation.observedAt).original;
      const first = publication.stageFirstDelivery(request.indexKey, current, fund, {
        ...operation, clock, requestedAt: operation.observedAt,
        resultName: request.resultName, format: request.format,
        principal: request.principalId, purpose: request.purpose, maxBytes: limits.maxWireBytes,
      });
      const unavailable = (): never => {
        throw Object.assign(new Error('ResultUnavailable'), {code: 'ResultUnavailable'});
      };
      if (first.kind !== 'found') return unavailable();
      let windowBytes = payloadLimits.windowBytes;
      let serializer: unknown;
      let payload;
      try {
        // Authorize the physical read before preparing its original, so one
        // scope can verify custody and select the input and output codecs.
        const read = await authorize();
        payload = publication.preparePayload(request.indexKey, first.value, current, fund, {
          ...read, maxRowBytes: frameLimits.maxRowBytes, inputChunkBytes: windowBytes,
          prepareCodecs(payloadBytes, rowCount, resultSchemaWire, resultFields) {
            // The first delivery and the current codec's inputs are still
            // live. Transfer their paid hold to the same READ before framing.
            workspace.metadataFinish(request, true);
            windowBytes = workspace.prepare(request, {payloadBytes, rowCount, resultSchemaWire, resultFields},
              limits, frameLimits, windowBytes);
            return windowBytes;
          },
          serializer(original) {
            serializer = original;
            return true;
          },
        });
        if (payload.kind !== 'found' || serializer === undefined) return unavailable();
        workspace.metadataFinish(request, true);
        workspace.serializer(request, serializer);
      } catch (cause) {
        publication.failBeforePayload(first.value, fund, cause, now, signal?.aborted === true);
        throw cause;
      }
      try {
        return await publication.deliverPayload(request.indexKey, first.value, payload.value, current, fund, {
          prepareReader, limits: {...payloadLimits, windowBytes},
          fundOffer(bytes) {
            if (bytes > 2147483647n) return false;
            workspace.metadata(request, Number(bytes));
            return true;
          },
          fundFrame(units) { return workspace.row(request, units).window === windowBytes; },
          fundRow(wire) { return workspace.row(request, wire); },
          finishReadFunding() { workspace.metadataFinish(request); },
          holdTerminalReadMetadata(bytes) {
            // One retained holding record backs the typed successor through
            // a separate currentness check and physical COMMIT reconciliation.
            workspace.metadataData(request, 10, bytes, 4 * bytes);
          },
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
              current, fund, observed);
          } catch { /* Keep the original uncertain COMMIT when reconciliation cannot prove it. */ }
        }
        throw primary;
      }
    } catch (cause) { failure = cause; throw cause; }
    finally { if (workspaceOpened) workspace.close(request, failure, true); }
  };
}
