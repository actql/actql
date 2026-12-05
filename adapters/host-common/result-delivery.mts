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

export type SinkWriteReport =
  | Readonly<{kind: 'reply'; count: number}>
  | Readonly<{kind: 'malformed'; count: number; cause?: unknown}>
  | Readonly<{kind: 'rejected'; count: number; possible?: number; cause: unknown}>;

export type SinkWriteProgress = Readonly<{confirmed: number; possible?: number}>;

const observedNumber = (value: unknown): number => typeof value === 'number' ? value : NaN;

function rejectedSinkWrite(cause: unknown): SinkWriteReport {
  try {
    const progress = cause !== null && typeof cause === 'object'
      ? (cause as Readonly<{deliveryProgress?: SinkProgress}>).deliveryProgress : undefined;
    if (progress !== null && typeof progress === 'object') {
      const {confirmedBytes, exposure, possibleUnconfirmedMaxBytes} = progress;
      if (exposure === 'exact' && possibleUnconfirmedMaxBytes === undefined) {
        return {kind: 'rejected', cause, count: observedNumber(confirmedBytes)};
      }
      if (exposure === 'unknown_additional') {
        return {kind: 'rejected', cause, count: observedNumber(confirmedBytes),
          possible: observedNumber(possibleUnconfirmedMaxBytes)};
      }
    }
  } catch {
    // The original rejection still describes the physical write.
  }
  return {kind: 'rejected', cause, count: NaN};
}

export async function writeResultDeliverySink(
  sink: Pick<ResultDeliverySink, 'write'>, bytes: Uint8Array, signal?: AbortSignal,
): Promise<SinkWriteReport> {
  let result: SinkObservation;
  try { result = await sink.write(bytes, signal) as SinkObservation; }
  catch (reason) { return rejectedSinkWrite(reason); }
  try {
    const count = observedNumber(result?.confirmedBytes);
    return exactKeys(result, ['confirmedBytes']) ? {kind: 'reply', count} : {kind: 'malformed', count};
  } catch (cause) {
    return {kind: 'malformed', count: NaN, cause};
  }
}

export function sinkWriteFailure(report: SinkWriteReport, progress: SinkWriteProgress): SinkWriteFailure {
  const cause = report.kind === 'rejected' ? report.cause
    : new ResultDeliveryError('InvalidResultDeliverySinkResult', report.kind === 'malformed' ? report.cause : undefined);
  return new SinkWriteFailure(cause, progress.confirmed,
    progress.possible === undefined ? 'exact' : 'unknown_additional', progress.possible);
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
