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
const observedNumber = (value) => typeof value === 'number' ? value : NaN;
function rejectedSinkWrite(cause) {
    try {
        const progress = cause !== null && typeof cause === 'object'
            ? cause.deliveryProgress : undefined;
        if (progress !== null && typeof progress === 'object') {
            const { confirmedBytes, exposure, possibleUnconfirmedMaxBytes } = progress;
            if (exposure === 'exact' && possibleUnconfirmedMaxBytes === undefined) {
                return { kind: 'rejected', cause, count: observedNumber(confirmedBytes) };
            }
            if (exposure === 'unknown_additional') {
                return { kind: 'rejected', cause, count: observedNumber(confirmedBytes),
                    possible: observedNumber(possibleUnconfirmedMaxBytes) };
            }
        }
    }
    catch {
        // The original rejection still describes the physical write.
    }
    return { kind: 'rejected', cause, count: NaN };
}
export async function writeResultDeliverySink(sink, bytes, signal) {
    let result;
    try {
        result = await sink.write(bytes, signal);
    }
    catch (reason) {
        return rejectedSinkWrite(reason);
    }
    try {
        const count = observedNumber(result?.confirmedBytes);
        return exactKeys(result, ['confirmedBytes']) ? { kind: 'reply', count } : { kind: 'malformed', count };
    }
    catch (cause) {
        return { kind: 'malformed', count: NaN, cause };
    }
}
export function sinkWriteFailure(report, progress) {
    const cause = report.kind === 'rejected' ? report.cause
        : new ResultDeliveryError('InvalidResultDeliverySinkResult', report.kind === 'malformed' ? report.cause : undefined);
    return new SinkWriteFailure(cause, progress.confirmed, progress.possible === undefined ? 'exact' : 'unknown_additional', progress.possible);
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
