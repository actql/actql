import { finishResultDeliverySink, ResultDeliveryError, SinkWriteFailure, writeResultDeliverySink } from './result-delivery.mjs';
const fail = (code, cause) => { throw new ResultDeliveryError(code, cause); };
const cidPattern = /^sha256:[0-9a-f]{64}$/u;
const exactKeys = (value, keys) => value !== null &&
    typeof value === 'object' && !Array.isArray(value) &&
    Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');
const contractShape = (value) => exactKeys(value, ['name', 'identityField', 'identity', 'wire']) &&
    typeof value.name === 'string' && value.name.length !== 0 &&
    typeof value.identityField === 'string' &&
    cidPattern.test(value.identity) && typeof value.wire === 'string';
function validateStore(store) {
    if (store === null || typeof store !== 'object' ||
        !['confirmCommittedIndex', 'readPublicationContract',
            'createDeliveryAttempt', 'latestDeliveryRecord',
            'latestDeliveryRecordContract', 'confirmDeliveryRecord',
            'appendDeliveryRecord',
            'putPublicationContract', 'withCommittedResultRows']
            .every(name => typeof store[name] === 'function')) {
        fail('InvalidResultDeliveryStore');
    }
}
function validateControl(control) {
    if (control === null || typeof control !== 'object' ||
        !['admit', 'issueDeliveryAttempt', 'deliveryResultDefinitionCid',
            'resultReadGrantAllowsBytes', 'resultReadGrantValidAt',
            'issueDeliveryRecord', 'prepareResultDeliverySuccess',
            'prepareResultDeliverySerializer', 'beginResultDelivery',
            'nextResultDeliveryRow', 'finishResultDelivery', 'deliveryRecordOriginal']
            .every(name => typeof control[name] === 'function')) {
        fail('InvalidResultDeliveryControl');
    }
}
function captureDeliveryClaim(control, admitted, issued, limits, streaming) {
    try {
        if (typeof admitted?.created !== 'boolean')
            fail('InvalidResultDeliveryAttemptState');
        let original;
        if (admitted.original !== undefined) {
            if (admitted.original !== issued)
                fail('InvalidResultDeliveryAttemptState');
            original = { kind: 'issued' };
        }
        else {
            if (admitted.attempt === null ||
                typeof admitted.attempt !== 'object' || Array.isArray(admitted.attempt)) {
                fail('InvalidResultDeliveryAttemptState');
            }
            const contract = control.admit('delivery_attempt', JSON.stringify(admitted.attempt), limits);
            original = { kind: 'stored', contract,
                requestedAt: JSON.parse(contract.wire).requested_at };
        }
        return admitted.created ? { kind: 'new', original, streaming } : { kind: 'retained', original };
    }
    catch (cause) {
        if (cause instanceof ResultDeliveryError)
            throw cause;
        fail('InvalidResultDeliveryAttemptState', cause);
    }
}
function validateRequest(options) {
    if (!exactKeys(options, [
        'store', 'control', 'indexKey', 'grant', 'resultName', 'format',
        'attemptId', 'limits', 'frameLimits', 'now', 'sink', 'createDigest',
        'authorize', 'signal',
    ]) || !exactKeys(options.indexKey, [
        'namespaceId', 'authorityScopeCid', 'runDefinitionCid',
    ]) || typeof options.indexKey.namespaceId !== 'string' ||
        options.indexKey.namespaceId.length === 0 ||
        !cidPattern.test(options.indexKey.authorityScopeCid) ||
        !cidPattern.test(options.indexKey.runDefinitionCid) ||
        !contractShape(options.grant) ||
        typeof options.resultName !== 'string' ||
        options.resultName.length === 0 ||
        !['json', 'jsonl', 'csv'].includes(options.format) ||
        typeof options.attemptId !== 'string' ||
        options.attemptId.length === 0 ||
        !exactKeys(options.limits, [
            'maxWireBytes', 'maxNodes', 'maxDepth',
        ]) || !Object.values(options.limits).every(value => Number.isSafeInteger(value) && value > 0) ||
        !exactKeys(options.frameLimits, [
            'maxRowBytes', 'maxDepth', 'maxFrameBytes',
        ]) || !Object.values(options.frameLimits).every(value => Number.isSafeInteger(value) && value > 0) ||
        typeof options.now !== 'function' ||
        typeof options.sink?.write !== 'function' ||
        typeof options.sink?.finish !== 'function' ||
        typeof options.createDigest !== 'function' ||
        typeof options.authorize !== 'function' ||
        options.signal !== undefined &&
            (options.signal === null ||
                typeof options.signal.throwIfAborted !== 'function')) {
        fail('InvalidResultDeliveryRequest');
    }
}
async function requireCurrentAuthorization(authorize, facts, sinkCallbackCount) {
    if (await authorize(Object.freeze({ ...facts, sinkCallbackCount })) !== true) {
        fail('ResultDeliveryDenied');
    }
}
function trustedNow(now) {
    const value = now();
    if (typeof value !== 'string' || value.length === 0) {
        fail('InvalidResultDeliveryClock');
    }
    return value;
}
class DeliveryRecordDurabilityFailure extends ResultDeliveryError {
}
function deliveryChild(error, use) {
    const child = error?.cleanupHandle;
    if (child === undefined)
        return;
    const { status, retry } = child;
    const stopped = typeof status === 'function' && typeof retry === 'function'
        ? async () => {
            const observation = await Reflect.apply(status, child, []);
            return Object.getOwnPropertyDescriptor(observation ?? {}, 'pending')?.value === false;
        }
        : async () => fail('ResultDeliveryDurabilityPending');
    use(stopped, async () => { await Reflect.apply(retry, child, []); });
}
function pendingRecordFailure(code, reason, cleanup) {
    const failure = new DeliveryRecordDurabilityFailure(code, reason);
    let retrying;
    const update = (current) => {
        failure.cleanupPending = current.pending;
        failure.cleanupErrors = current.errors;
        return current;
    };
    failure.cleanupHandle = Object.freeze({
        status: cleanup.status,
        retry() {
            return retrying ??= Promise.resolve().then(() => physicalRowReply(cleanup.retry()))
                .then(update).finally(() => { retrying = undefined; });
        },
    });
    update(cleanup.status());
    return failure;
}
function unwrapReply(result) {
    if (result.failed)
        throw result.value;
    return result.value;
}
async function physicalRowReply(reply) {
    return unwrapReply(await reply);
}
function emptyDeliveryRecord(state, observedAt) {
    return { state, confirmedByteCount: 0, exposure: 'exact', observedAt, cleanupOwnerCids: [],
        possibleUnconfirmedMaxBytes: undefined, deliveredSha256: undefined, receipt: undefined, failureCid: undefined };
}
function resultDeliveryRuntime() {
    return import(new URL('./dist/client_values_host_abi.js', import.meta.url).href);
}
export async function resultAccessClock() {
    const runtime = await resultDeliveryRuntime();
    return runtime.clientBindResultAccessClock;
}
export async function deliverPublishedResult(options, resolvedPublication, workspace) {
    validateRequest(options);
    validateStore(options.store);
    validateControl(options.control);
    const { store, control, indexKey, grant, resultName, format, attemptId, limits, frameLimits, now, sink, createDigest, authorize, signal } = options;
    // Existing delivery-local state identifies actual application output
    // callbacks, not internal awaits or another public authorization frame.
    let sinkCallbackCount = 0;
    const readDemand = workspace?.metadata;
    const demandArgument = readDemand === undefined ? [] : [readDemand];
    const appendCompletion = store.appendDeliveryCompletion;
    if (appendCompletion !== undefined && typeof appendCompletion !== 'function') {
        fail('InvalidResultDeliveryStore');
    }
    const beginAttempt = store.beginDeliveryAttempt;
    if (beginAttempt !== undefined && typeof beginAttempt !== 'function') {
        fail('InvalidResultDeliveryStore');
    }
    // The access owner has already read these immutable typed contracts. This
    // operation-local handoff is neither a read grant nor a cross-call cache.
    // Capture it before the current-head await and preserve the generic path
    // for callers that have not resolved a publication in this operation.
    if (resolvedPublication !== undefined) {
        if (!exactKeys(resolvedPublication, ['store', 'control', 'index', 'manifest']) ||
            resolvedPublication.store !== store || resolvedPublication.control !== control ||
            !contractShape(resolvedPublication.index) ||
            !contractShape(resolvedPublication.manifest) ||
            resolvedPublication.index.name !== 'public_index_entry' ||
            resolvedPublication.manifest.name !== 'result_manifest' ||
            !Object.isFrozen(resolvedPublication.index) ||
            !Object.isFrozen(resolvedPublication.manifest)) {
            fail('InvalidResultDeliveryRequest');
        }
    }
    const retainedIndex = resolvedPublication?.index;
    const retainedManifest = resolvedPublication?.manifest;
    const indexCid = retainedIndex?.identity;
    const manifestCid = retainedManifest?.identity;
    let index, manifest;
    let writeFailure;
    let digest;
    const authorizationFacts = () => ({ index, manifest, grant, resultName, format, attemptId });
    const authorizeAt = async (observedAt, stage) => await authorize(Object.freeze({ ...authorizationFacts(), observedAt, sinkCallbackCount, ...stage })) === true;
    const drive = (await resultDeliveryRuntime()).clientDriveResultDelivery;
    return physicalRowReply(drive({
        async resolve() {
            signal?.throwIfAborted();
            const entry = await store.confirmCommittedIndex(indexKey, ...demandArgument);
            if (entry === undefined || retainedIndex !== undefined &&
                (entry.public_index_entry_cid !== indexCid || entry.result_manifest_cid !== manifestCid))
                return false;
            index = retainedIndex ?? await store.readPublicationContract(entry.public_index_entry_cid, 'public_index_entry', ...demandArgument);
            manifest = retainedManifest ?? await store.readPublicationContract(entry.result_manifest_cid, 'result_manifest', ...demandArgument);
            return true;
        },
        clock: () => trustedNow(now),
        authorizeAttempt: at => authorizeAt(at, { stage: 'attempt' }),
        authorizeWrite: (at, attempt, confirmedByteCount, nextByteCount) => authorizeAt(at, { stage: 'write', attempt, confirmedByteCount, nextByteCount }),
        authorizeFinish: (at, attempt, confirmedByteCount) => authorizeAt(at, { stage: 'finish', attempt, confirmedByteCount }),
        authorizeReceipt: (at, attempt, confirmedByteCount) => authorizeAt(at, { stage: 'receipt', attempt,
            ...(confirmedByteCount === undefined ? {} : { confirmedByteCount }) }),
        async transfer(attempt, sendRows, offer) {
            const resultDefinitionCid = control.deliveryResultDefinitionCid(manifest, attempt);
            digest = createDigest();
            if (digest === null || typeof digest !== 'object' ||
                typeof digest.update !== 'function' || typeof digest.finish !== 'function') {
                fail('InvalidResultDeliveryDigest');
            }
            const encoder = new TextEncoder();
            const asBytes = (value) => {
                if (typeof value === 'string')
                    return encoder.encode(value);
                if (value instanceof Uint8Array)
                    return value;
                return fail('InvalidResultDeliveryChunk');
            };
            await store.withCommittedResultRows(indexKey, resultDefinitionCid, authorization => authorization.resultDefinitionCid === resultDefinitionCid, frameLimits, async (metadata, readRows) => {
                await requireCurrentAuthorization(authorize, {
                    ...authorizationFacts(), attempt, stage: 'read', observedAt: trustedNow(now),
                    durableResultBindingCid: metadata.durableResultBindingCid,
                    logicalResultCid: metadata.logicalResultCid,
                    resultSchemaCid: metadata.resultSchemaCid,
                    rowCount: metadata.rowCount, payloadBytes: metadata.payloadBytes,
                }, sinkCallbackCount);
                const extent = (value) => Number.isSafeInteger(value) ? value : NaN;
                const admission = (row) => [extent(row?.units), extent(row?.window)];
                let serializer;
                await physicalRowReply(sendRows({
                    window: () => extent(workspace.prepare(metadata)),
                    grow: units => admission(workspace.row(units)),
                    fund: async (row) => admission(await workspace.row(row)),
                    encode(part, row) {
                        if (part === 0) {
                            serializer = control.prepareResultDeliverySerializer(format, metadata.resultSchemaWire, metadata.resultFields, limits);
                            workspace?.serializer(serializer);
                            return asBytes(control.beginResultDelivery(serializer));
                        }
                        return asBytes(part === 1 ? control.nextResultDeliveryRow(serializer, row)
                            : control.finishResultDelivery(serializer));
                    },
                    async read(accept, grow, funded) {
                        const row = (text) => physicalRowReply(accept(text));
                        if (funded)
                            await readRows(row, needed => physicalRowReply(grow(needed)));
                        else
                            await readRows(row);
                    },
                    write: bytes => physicalRowReply(offer(bytes)),
                    current: () => signal?.throwIfAborted(),
                    failure: code => new ResultDeliveryError(code),
                }, workspace !== undefined, Math.min(frameLimits.maxFrameBytes, limits.maxWireBytes)));
            }, control, attempt.identity, ...demandArgument);
        },
        async write(bytes) {
            signal?.throwIfAborted();
            sinkCallbackCount++;
            try {
                await writeResultDeliverySink(sink, bytes, signal);
            }
            catch (cause) {
                if (cause instanceof SinkWriteFailure)
                    writeFailure = cause;
                throw cause;
            }
        },
        async finish() {
            signal?.throwIfAborted();
            sinkCallbackCount++;
            await finishResultDeliverySink(sink, signal);
        },
        grantValidAt: observedAt => control.resultReadGrantValidAt(grant, observedAt),
        grantAllowsBytes: bytes => control.resultReadGrantAllowsBytes(grant, bytes),
        hash(bytes) { digest.update(bytes); },
        async digest() {
            const delivered = await digest.finish();
            return typeof delivered === 'string' ? delivered : '';
        },
        cancellationObserved: () => signal?.aborted === true,
        store: {
            issueAttempt: requestedAt => control.issueDeliveryAttempt(index, manifest, grant, { resultName, format, attemptId, requestedAt }, limits),
            async claim(attempt, initial) {
                const original = typeof control.captureIssuedDeliveryAttempt === 'function'
                    ? control.captureIssuedDeliveryAttempt(attempt, index, manifest, grant, limits) : undefined;
                if (beginAttempt === undefined || original === undefined) {
                    const admitted = await store.createDeliveryAttempt(attempt.wire, grant.wire, original);
                    return captureDeliveryClaim(control, admitted, original, limits, undefined);
                }
                const streaming = unwrapReply(initial());
                const admitted = await Reflect.apply(beginAttempt, store, [original, streaming]);
                return captureDeliveryClaim(control, admitted, original, limits, streaming);
            },
            async latest(attempt) {
                const record = await store.latestDeliveryRecordContract(attempt.identity);
                return record === undefined ? undefined : { record, original: control.deliveryRecordOriginal(record) };
            },
            async confirm(record) { await store.confirmDeliveryRecord(record.wire); },
            readReceipt: cid => store.readPublicationContract(cid, 'result_delivery_receipt'),
            issueStreaming: (attempt, at) => control.issueDeliveryRecord(attempt, undefined, emptyDeliveryRecord('streaming', at), limits),
            issueFailure: (attempt, streaming, state, confirmedByteCount, at) => control.issueDeliveryRecord(attempt, streaming, {
                ...emptyDeliveryRecord(state, at),
                confirmedByteCount: confirmedByteCount + (writeFailure?.confirmedBytes ?? 0),
                exposure: writeFailure?.exposure ?? 'exact',
                possibleUnconfirmedMaxBytes: writeFailure?.possibleUnconfirmedMaxBytes,
            }, limits),
            issueSuccess: (attempt, streaming, sha256, at, byteCount) => control.prepareResultDeliverySuccess(index, manifest, grant, attempt, streaming, { byteCount, sha256 }, at, limits),
            async putReceipt(receipt) { await store.putPublicationContract(receipt.name, receipt.wire); },
            async append(record) { await store.appendDeliveryRecord(record.wire); },
            appendCompletion: appendCompletion === undefined ? undefined : async (attempt, receipt, record) => {
                await Reflect.apply(appendCompletion, store, [attempt, receipt, record]);
            },
            child: deliveryChild,
            retainFailure: pendingRecordFailure,
        },
        failure: (code, cause) => cause instanceof ResultDeliveryError ? cause : new ResultDeliveryError(code, cause),
    }));
}
