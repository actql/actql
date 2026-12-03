import { finishResultDeliverySink, ResultDeliveryError, SinkWriteFailure, writeResultDeliverySink } from './result-delivery.mjs';
import { retainFirstAndLatestCleanupError } from './managed-failure.mjs';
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
            'nextResultDeliveryRow', 'finishResultDelivery',
            'existingDeliveryAttemptAction', 'deliveryFailureTerminalAction',
            'deliveryRecordRetryAction']
            .every(name => typeof control[name] === 'function')) {
        fail('InvalidResultDeliveryControl');
    }
}
function selectDeliveryAttempt(control, admitted, proposed, index, manifest, grant, request, limits, original) {
    try {
        if (typeof admitted?.created !== 'boolean')
            fail('InvalidResultDeliveryAttemptState');
        if (admitted.original !== undefined) {
            if (original === undefined || admitted.original !== original) {
                fail('InvalidResultDeliveryAttemptState');
            }
            // The physical owner selected this exact issued immutable attempt.
            // The opaque echo is not a claim, durability ACK or read permission.
            return proposed;
        }
        if (admitted.attempt === null ||
            typeof admitted.attempt !== 'object' || Array.isArray(admitted.attempt)) {
            fail('InvalidResultDeliveryAttemptState');
        }
        // Store selects the canonical birth time for a logical attempt. Admit its
        // complete contract, then check every binding through the existing issuer.
        const selected = control.admit('delivery_attempt', JSON.stringify(admitted.attempt), limits);
        const expected = control.issueDeliveryAttempt(index, manifest, grant, {
            ...request, requestedAt: JSON.parse(selected.wire).requested_at,
        }, limits);
        if (selected.identity !== expected.identity || selected.wire !== expected.wire ||
            admitted.created && selected.wire !== proposed.wire) {
            fail('InvalidResultDeliveryAttemptState');
        }
        return selected;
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
async function appendExactRecord(store, record) {
    return store.appendDeliveryRecord(record.wire);
}
class DeliveryRecordDurabilityFailure extends ResultDeliveryError {
}
function pendingRecordFailure(code, reason, store, control, records, recordFailure, appendRecord = record => appendExactRecord(store, record)) {
    const failure = new DeliveryRecordDurabilityFailure(code, reason);
    const errors = [recordFailure];
    let pending = true;
    let nextRecord = 0;
    let retrying;
    let pendingChild;
    const retainChild = (error) => {
        const child = error?.cleanupHandle;
        if (child !== undefined) {
            pendingChild = { child, status: child.status, retry: child.retry };
        }
    };
    retainChild(recordFailure);
    const status = () => Object.freeze({
        pending,
        errors: Object.freeze([...errors]),
    });
    const update = () => {
        const current = status();
        failure.cleanupPending = current.pending;
        failure.cleanupErrors = current.errors;
        return current;
    };
    failure.cleanupHandle = Object.freeze({
        status,
        retry() {
            if (retrying !== undefined)
                return retrying;
            // Install the shared flight before invoking either port. Only this loop
            // may advance the retained cursor; a later flight resumes after failure.
            retrying = Promise.resolve().then(async () => {
                while (true) {
                    const action = control.deliveryRecordRetryAction(nextRecord, records.length);
                    if (action === 'finished') {
                        pending = false;
                        break;
                    }
                    if (action !== 'append_next_record') {
                        fail('InvalidResultDeliveryRecordRetry');
                    }
                    try {
                        if (pendingChild !== undefined) {
                            const { child, status, retry } = pendingChild;
                            if (typeof status !== 'function' || typeof retry !== 'function') {
                                fail('ResultDeliveryDurabilityPending');
                            }
                            let observation = await Reflect.apply(status, child, []);
                            if (Object.getOwnPropertyDescriptor(observation ?? {}, 'pending')?.value !== false) {
                                await Reflect.apply(retry, child, []);
                                observation = await Reflect.apply(status, child, []);
                            }
                            if (Object.getOwnPropertyDescriptor(observation ?? {}, 'pending')?.value !== false) {
                                fail('ResultDeliveryDurabilityPending');
                            }
                            pendingChild = undefined;
                        }
                        await appendRecord(records[nextRecord]);
                        nextRecord++;
                    }
                    catch (error) {
                        if (pendingChild === undefined)
                            retainChild(error);
                        retainFirstAndLatestCleanupError(errors, error);
                        break;
                    }
                }
                pending = nextRecord < records.length;
                return update();
            }).finally(() => { retrying = undefined; });
            return retrying;
        },
    });
    update();
    return failure;
}
function pendingTerminalFailure(reason, store, control, terminal, recordFailure) {
    return pendingRecordFailure('ResultDeliveryFailed', reason, store, control, [terminal], recordFailure);
}
async function physicalRowReply(reply) {
    const result = await reply;
    if (result.failed)
        throw result.value;
    return result.value;
}
function emptyDeliveryRecord(state, observedAt) {
    return { state, confirmedByteCount: 0, exposure: 'exact', observedAt, cleanupOwnerCids: [],
        possibleUnconfirmedMaxBytes: undefined, deliveredSha256: undefined, receipt: undefined, failureCid: undefined };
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
    let attempt, streaming;
    let initialStreaming;
    let existing;
    let existingReceipt;
    let writeFailure;
    let completion;
    let digest;
    const authorizationFacts = () => ({ index, manifest, grant, resultName, format, attemptId });
    const drive = (await import(new URL('./dist/client_values_host_abi.js', import.meta.url).href)).clientDriveResultDelivery;
    await physicalRowReply(drive({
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
        async authorize(stage, observedAt, confirmedByteCount, nextByteCount) {
            const common = { ...authorizationFacts(), observedAt, sinkCallbackCount };
            switch (stage) {
                case 0: return await authorize(Object.freeze({ ...common, stage: 'attempt' })) === true;
                case 1: return await authorize(Object.freeze({ ...common, stage: 'write', attempt,
                    confirmedByteCount, nextByteCount })) === true;
                case 2: return await authorize(Object.freeze({ ...common, stage: 'finish', attempt,
                    confirmedByteCount })) === true;
                case 3: return await authorize(Object.freeze({ ...common, stage: 'receipt', attempt,
                    ...(existing === undefined ? { confirmedByteCount } : {}) })) === true;
            }
        },
        async start(requestedAt) {
            const proposed = control.issueDeliveryAttempt(index, manifest, grant, { resultName, format, attemptId, requestedAt }, limits);
            const original = typeof control.captureIssuedDeliveryAttempt === 'function'
                ? control.captureIssuedDeliveryAttempt(proposed, index, manifest, grant, limits) : undefined;
            initialStreaming = beginAttempt === undefined || original === undefined ? undefined :
                control.issueDeliveryRecord(proposed, undefined, emptyDeliveryRecord('streaming', requestedAt), limits);
            const admitted = initialStreaming === undefined
                ? await store.createDeliveryAttempt(proposed.wire, grant.wire, original)
                : await Reflect.apply(beginAttempt, store, [original, initialStreaming]);
            attempt = selectDeliveryAttempt(control, admitted, proposed, index, manifest, grant, { resultName, format, attemptId }, limits, original);
            if (admitted.created)
                return 0;
            const record = await store.latestDeliveryRecordContract(attempt.identity);
            if (record === undefined)
                return 2;
            const action = control.existingDeliveryAttemptAction(record);
            existing = record;
            existingReceipt = JSON.parse(record.wire);
            switch (action) {
                case 'confirm_succeeded_record': return 1;
                case 'reject_unresolved_attempt': return 2;
                case 'reject_terminal_attempt': return 3;
                default: return fail('InvalidResultDeliveryAttemptState');
            }
        },
        async confirmExisting() {
            const record = existing;
            try {
                await store.confirmDeliveryRecord(record.wire);
            }
            catch (recordFailure) {
                throw pendingRecordFailure('ResultDeliveryDurabilityPending', recordFailure, store, control, [record], recordFailure);
            }
        },
        async readReceipt() {
            const receipt = await store.readPublicationContract(existingReceipt.result_delivery_receipt_cid, 'result_delivery_receipt');
            completion = Object.freeze({ attempt, record: existing, receipt, idempotent: true,
                byteCount: existingReceipt.confirmed_byte_count, sha256: existingReceipt.delivered_sha256 });
        },
        async openStream() {
            streaming = initialStreaming ?? control.issueDeliveryRecord(attempt, undefined, emptyDeliveryRecord('streaming', trustedNow(now)), limits);
            if (initialStreaming !== undefined)
                return;
            try {
                await store.appendDeliveryRecord(streaming.wire);
            }
            catch (recordFailure) {
                const terminal = control.issueDeliveryRecord(attempt, streaming, emptyDeliveryRecord('failed', trustedNow(now)), limits);
                throw pendingRecordFailure('ResultDeliveryFailed', recordFailure, store, control, [streaming, terminal], recordFailure);
            }
        },
        async transfer(sendRows, offer) {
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
        async publish(deliveredSha256, committedAt, confirmedByteCount) {
            const { receipt, record } = control.prepareResultDeliverySuccess(index, manifest, grant, attempt, streaming, { byteCount: confirmedByteCount, sha256: deliveredSha256 }, committedAt, limits);
            if (appendCompletion === undefined)
                await store.putPublicationContract(receipt.name, receipt.wire);
            const appendSucceeded = appendCompletion === undefined ? undefined : (value) => Reflect.apply(appendCompletion, store, [attempt, receipt, value]);
            try {
                if (appendSucceeded === undefined)
                    await appendExactRecord(store, record);
                else
                    await appendSucceeded(record);
            }
            catch (recordFailure) {
                throw pendingRecordFailure('ResultDeliveryDurabilityPending', recordFailure, store, control, [record], recordFailure, appendSucceeded);
            }
            completion = Object.freeze({ attempt, record, receipt, idempotent: false,
                byteCount: confirmedByteCount, sha256: deliveredSha256 });
        },
        async fail(reason, confirmedByteCount) {
            if (reason instanceof DeliveryRecordDurabilityFailure)
                return;
            const state = control.deliveryFailureTerminalAction(signal?.aborted === true);
            if (state !== 'failed' && state !== 'cancelled')
                fail('InvalidResultDeliveryTerminalAction');
            const terminal = control.issueDeliveryRecord(attempt, streaming, {
                ...emptyDeliveryRecord(state, trustedNow(now)),
                confirmedByteCount: confirmedByteCount + (writeFailure?.confirmedBytes ?? 0),
                exposure: writeFailure?.exposure ?? 'exact',
                possibleUnconfirmedMaxBytes: writeFailure?.possibleUnconfirmedMaxBytes,
            }, limits);
            try {
                await appendExactRecord(store, terminal);
            }
            catch (recordFailure) {
                throw pendingTerminalFailure(reason, store, control, terminal, recordFailure);
            }
        },
        failure: code => new ResultDeliveryError(code),
    }));
    return completion;
}
