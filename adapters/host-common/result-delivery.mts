// Physical receipt observations for a Result delivery sink. Confirm only
// bytes reported by the original writer and the original terminal reply.
type Awaitable<T> = T | PromiseLike<T>;
type Exposure = 'exact' | 'unknown_additional';
export type ResultDeliverySink = Readonly<{
  write(bytes: Uint8Array, signal?: AbortSignal): Awaitable<unknown>;
  finish(signal?: AbortSignal): Awaitable<unknown>;
}>;
type SinkProgress = Readonly<{
  confirmedBytes: number;
  exposure: Exposure;
  possibleUnconfirmedMaxBytes?: number;
}>;
type SinkObservation = Readonly<{confirmedBytes: number}> | null | undefined;
export class ResultDeliveryError extends Error {
  declare readonly code: string;
  declare readonly primaryFailure: unknown;

  constructor(code: string, cause?: unknown) {
    super(code, cause === undefined ? undefined : {cause});
    this.code = code;
    this.primaryFailure = cause;
  }
}

const fail: (code: string, cause?: unknown) => never = (code, cause) => { throw new ResultDeliveryError(code, cause); };
const exactKeys = (value: unknown, keys: readonly string[]) => value !== null &&
  typeof value === 'object' && !Array.isArray(value) &&
  Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');

export class SinkWriteFailure extends Error {
  declare readonly confirmedBytes: number;
  declare readonly exposure: Exposure;
  declare readonly possibleUnconfirmedMaxBytes: number | undefined;

  constructor(cause: unknown, confirmedBytes: number, exposure: Exposure, possibleUnconfirmedMaxBytes: number | undefined) {
    super('ResultDeliverySinkWriteFailed', {cause});
    this.cause = cause;
    this.confirmedBytes = confirmedBytes;
    this.exposure = exposure;
    this.possibleUnconfirmedMaxBytes = possibleUnconfirmedMaxBytes;
  }
}

function sinkFailure(reason: unknown, length: number) {
  try {
    const progress = reason !== null && typeof reason === 'object'
      ? (reason as Readonly<{deliveryProgress?: SinkProgress}>).deliveryProgress : undefined;
    if (progress !== null && typeof progress === 'object') {
      const {confirmedBytes, exposure, possibleUnconfirmedMaxBytes} = progress;
      if (Number.isSafeInteger(confirmedBytes) && confirmedBytes >= 0 && confirmedBytes <= length &&
          (exposure === 'exact' && possibleUnconfirmedMaxBytes === undefined ||
           exposure === 'unknown_additional' && possibleUnconfirmedMaxBytes !== undefined &&
             Number.isSafeInteger(possibleUnconfirmedMaxBytes) && possibleUnconfirmedMaxBytes >= 0 &&
             possibleUnconfirmedMaxBytes <= length - confirmedBytes)) {
        return new SinkWriteFailure(reason, confirmedBytes, exposure, possibleUnconfirmedMaxBytes);
      }
    }
  } catch {
    // Keep the original physical rejection when its optional progress is unreadable.
  }
  return new SinkWriteFailure(reason, 0, 'unknown_additional', length);
}

export async function writeResultDeliverySink(sink: Pick<ResultDeliverySink, 'write'>, bytes: Uint8Array, signal?: AbortSignal) {
  let result: SinkObservation;
  try { result = await sink.write(bytes, signal) as SinkObservation; }
  catch (reason) {
    throw sinkFailure(reason, bytes.byteLength);
  }
  let confirmedPrefix = 0;
  let observationFailure: unknown;
  let confirmed: boolean;
  try {
    const count = result?.confirmedBytes;
    confirmed = exactKeys(result, ['confirmedBytes']) && count === bytes.byteLength;
    if (count !== undefined && Number.isSafeInteger(count) && count >= 0 &&
        count <= bytes.byteLength) confirmedPrefix = count;
  } catch (reason) {
    confirmed = false;
    observationFailure = reason;
  }
  if (!confirmed) {
    throw new SinkWriteFailure(
      new ResultDeliveryError('InvalidResultDeliverySinkResult', observationFailure),
      confirmedPrefix,
      'unknown_additional',
      bytes.byteLength - confirmedPrefix,
    );
  }
}

export async function finishResultDeliverySink(sink: Pick<ResultDeliverySink, 'finish'>, signal?: AbortSignal) {
  let result: Readonly<{confirmed: unknown}> | null | undefined;
  try { result = await sink.finish(signal) as typeof result; }
  catch (cause) {
    fail('ResultDeliverySinkCompletionFailed', cause);
  }
  let confirmed: boolean;
  try { confirmed = exactKeys(result, ['confirmed']) && result!.confirmed === true; }
  catch (cause) { fail('ResultDeliverySinkCompletionUnknown', cause); }
  if (!confirmed) fail('ResultDeliverySinkCompletionUnknown');
}
