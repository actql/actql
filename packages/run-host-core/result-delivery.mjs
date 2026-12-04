export class ResultDeliveryError extends Error {
    constructor(code, cause) {
        super(code, cause === undefined ? undefined : { cause });
        this.code = code;
        this.primaryFailure = cause;
    }
}
const fail = (code, cause) => { throw new ResultDeliveryError(code, cause); };
const exactKeys = (value, keys) => value !== null &&
    typeof value === 'object' && !Array.isArray(value) &&
    Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');
export class SinkWriteFailure extends Error {
    constructor(cause, confirmedBytes, exposure, possibleUnconfirmedMaxBytes) {
        super('ResultDeliverySinkWriteFailed', { cause });
        this.cause = cause;
        this.confirmedBytes = confirmedBytes;
        this.exposure = exposure;
        this.possibleUnconfirmedMaxBytes = possibleUnconfirmedMaxBytes;
    }
}
function sinkFailure(reason, length) {
    try {
        const progress = reason !== null && typeof reason === 'object'
            ? reason.deliveryProgress : undefined;
        if (progress !== null && typeof progress === 'object') {
            const { confirmedBytes, exposure, possibleUnconfirmedMaxBytes } = progress;
            if (Number.isSafeInteger(confirmedBytes) && confirmedBytes >= 0 && confirmedBytes <= length &&
                (exposure === 'exact' && possibleUnconfirmedMaxBytes === undefined ||
                    exposure === 'unknown_additional' && possibleUnconfirmedMaxBytes !== undefined &&
                        Number.isSafeInteger(possibleUnconfirmedMaxBytes) && possibleUnconfirmedMaxBytes >= 0 &&
                        possibleUnconfirmedMaxBytes <= length - confirmedBytes)) {
                return new SinkWriteFailure(reason, confirmedBytes, exposure, possibleUnconfirmedMaxBytes);
            }
        }
    }
    catch {
        // Keep the original physical rejection when its optional progress is unreadable.
    }
    return new SinkWriteFailure(reason, 0, 'unknown_additional', length);
}
export async function writeResultDeliverySink(sink, bytes, signal) {
    let result;
    try {
        result = await sink.write(bytes, signal);
    }
    catch (reason) {
        throw sinkFailure(reason, bytes.byteLength);
    }
    let confirmedPrefix = 0;
    let observationFailure;
    let confirmed;
    try {
        const count = result?.confirmedBytes;
        confirmed = exactKeys(result, ['confirmedBytes']) && count === bytes.byteLength;
        if (count !== undefined && Number.isSafeInteger(count) && count >= 0 &&
            count <= bytes.byteLength)
            confirmedPrefix = count;
    }
    catch (reason) {
        confirmed = false;
        observationFailure = reason;
    }
    if (!confirmed) {
        throw new SinkWriteFailure(new ResultDeliveryError('InvalidResultDeliverySinkResult', observationFailure), confirmedPrefix, 'unknown_additional', bytes.byteLength - confirmedPrefix);
    }
}
export async function finishResultDeliverySink(sink, signal) {
    let result;
    try {
        result = await sink.finish(signal);
    }
    catch (cause) {
        fail('ResultDeliverySinkCompletionFailed', cause);
    }
    let confirmed;
    try {
        confirmed = exactKeys(result, ['confirmed']) && result.confirmed === true;
    }
    catch (cause) {
        fail('ResultDeliverySinkCompletionUnknown', cause);
    }
    if (!confirmed)
        fail('ResultDeliverySinkCompletionUnknown');
}
