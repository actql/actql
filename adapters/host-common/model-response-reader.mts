/// <reference types="node" />
// Private physical reading only. This does not admit a Model response, issue
// evidence, decide remote success/stop, or enable an installed async profile.
// Fund the fixed backing buffer, one borrowed stream chunk, header originals,
// reader, pending read/abort wait and cancellation in the shared retention sum
// before use. Returning an incomplete view does not release those obligations.
interface ResponseLimits {maxBytes: number; maxChunkBytes: number; maxChunks: number;
  observedHeaders?: readonly string[]; maxHeaderBytes: number}
interface ReaderPort {
  read(): {done?: unknown; value?: unknown} | PromiseLike<{done?: unknown; value?: unknown}>;
  cancel?(): unknown;
  releaseLock(): void;
}
// An unchecked physical response view. The existing status/header/reader and
// chunk guards below still decide validity; no Model admission is inferred.
interface PhysicalResponse {status: number; headers: {get(name: string): unknown};
  body: null | {getReader(): ReaderPort}}
interface ReadObservation {next?: {done?: unknown; value?: unknown}; failed?: boolean; cancelled?: boolean}

const positive = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) > 0;
const fail: (code: string) => never = code => { throw Object.assign(new TypeError(code), {code}); };

// Fixed once before the final Core send gate, never rebuilt from Run values.
export function fixedInferResponseLimits({
  maxBytes, maxChunkBytes, maxChunks, observedHeaders = [], maxHeaderBytes,
}: ResponseLimits): Readonly<ResponseLimits> & {observedHeaders: readonly string[]} {
  if (!positive(maxBytes) || maxBytes > 2_147_483_647 ||
      !positive(maxChunkBytes) || maxChunkBytes > maxBytes ||
      !positive(maxChunks) || maxChunks > 2_147_483_647 ||
      !positive(maxHeaderBytes) || maxHeaderBytes > 65_536 ||
      !Array.isArray(observedHeaders) || observedHeaders.length > 16 ||
      new Set(observedHeaders).size !== observedHeaders.length ||
      observedHeaders.some(name => typeof name !== 'string' ||
        name.length > 64 || !/^[a-z0-9][a-z0-9-]*$/u.test(name))) {
    fail('InvalidInferResponseReader');
  }
  return Object.freeze({maxBytes, maxChunkBytes, maxChunks, maxHeaderBytes,
    observedHeaders: Object.freeze([...observedHeaders])});
}

export async function readBoundedInferResponse(response: PhysicalResponse, inputLimits: ResponseLimits, signal?: AbortSignal) {
  const {maxBytes, maxChunkBytes, maxChunks, observedHeaders, maxHeaderBytes} =
    fixedInferResponseLimits(inputLimits);
  const {status, headers: originalHeaders, body} = response ?? {};
  if ((signal !== undefined && !(signal instanceof AbortSignal)) ||
      !Number.isInteger(status) || status < 200 || status > 599 ||
      typeof originalHeaders?.get !== 'function' ||
      (body !== null && typeof body?.getReader !== 'function')) {
    fail('InvalidInferResponseReader');
  }
  const headers: (readonly [string, string])[] = [];
  let headerBytes = 0;
  for (const name of observedHeaders) {
    const value = originalHeaders.get(name);
    if (value === null) continue;
    if (typeof value !== 'string' || value.length > maxHeaderBytes) {
      fail('InferResponseHeaderLimit');
    }
    const bytes = Buffer.byteLength(value);
    if (bytes > maxHeaderBytes - headerBytes) fail('InferResponseHeaderLimit');
    headerBytes += bytes;
    headers.push(Object.freeze([name, value]));
  }
  if (body === null) {
    // An actually empty HTTP body is not a NULL answer or an adopted success.
    return Object.freeze({status, headers: Object.freeze(headers),
      body: new Uint8Array(0), observedBytes: 0, transportComplete: true,
      issue: undefined, readerRetirement: Promise.resolve(true),
      retryReaderRetirement: () => Promise.resolve(true)});
  }
  // Content-Length is never used as the decoded-body bound. Do not call
  // text/json/arrayBuffer, clone or tee before the finite byte check.
  const backing = new Uint8Array(maxBytes);
  const reader = body.getReader();
  let heldReader: ReaderPort | undefined = reader;
  let retiring: Promise<boolean> | undefined;
  let pendingRead: Promise<ReadObservation> | undefined;
  let streamFailure: {error: unknown} | undefined;
  if (reader instanceof ReadableStreamDefaultReader) {
    // The stream may error from the next pull even if the last read returned
    // a chunk that exceeded our limit.
    void reader.closed.catch(error => {
      if (heldReader !== undefined) streamFailure = {error};
    });
  }
  let wakeRead: ((value: ReadObservation) => void) | undefined;
  const retryReaderRetirement = () => {
    if (heldReader === undefined) return Promise.resolve(true);
    if (retiring !== undefined) return retiring;
    let cancellation;
    try { cancellation = heldReader.cancel!(); }
    catch { cancellation = Promise.reject(new Error('InferReaderCancelFailed')); }
    // An abort-ignoring read remains an original physical obligation even
    // when cancel resolves. Never report reader retirement from cancel alone.
    retiring = Promise.resolve(cancellation).catch(error => {
      // An errored Web stream rejects cancel with its read failure. The
      // Undici port still needs its own physical close acknowledgement.
      if (pendingRead !== undefined || streamFailure === undefined ||
          !Object.is(error, streamFailure.error)) throw error;
    }).then(() => pendingRead).then(() => {
      try {
        heldReader!.releaseLock();
        heldReader = undefined;
        streamFailure = undefined;
        return true;
      } catch { return false; }
    }, () => false).finally(() => { retiring = undefined; });
    return retiring;
  };
  let aborted = signal?.aborted ?? false;
  const abort = () => {
    aborted = true;
    wakeRead?.({cancelled: true});
    void retryReaderRetirement();
  };
  signal?.addEventListener('abort', abort, {once: true});
  let length = 0;
  let observedBytes: number | undefined = 0;
  let chunks = 0;
  let issue: string | undefined;
  for (;;) {
    if (aborted) { issue = 'InferResponseReadCancelled'; break; }
    let chunk: Uint8Array;
    let size: number;
    try {
      let observed: ReadObservation;
      // Preserve the same physical read, including its late rejection/value.
      // Cancellation can expose an incomplete prefix without waiting for a
      // read that ignores abort; cleanup still owns that pending operation.
      pendingRead = Promise.resolve(reader.read()).then(next => {
        pendingRead = undefined;
        return {next};
      }, () => {
        pendingRead = undefined;
        return {failed: true};
      });
      if (aborted) { issue = 'InferResponseReadCancelled'; break; }
      observed = signal === undefined ? await pendingRead
        : await new Promise<ReadObservation>(resolve => {
          wakeRead = resolve;
          pendingRead!.then(resolve);
        });
      wakeRead = undefined;
      if (aborted) { issue = 'InferResponseReadCancelled'; break; }
      if (observed.failed) { issue = 'InferResponseReadFailed'; break; }
      // A fulfilled read can still throw while observing its result. Keep
      // the acquired reader and the same accepted prefix on this path.
      const next = observed.next!;
      if (next.done) break;
      const value = next.value;
      if (!(value instanceof Uint8Array)) { issue = 'InferResponseChunkInvalid'; break; }
      chunk = value;
      size = chunk.byteLength;
    } catch { issue = 'InferResponseReadFailed'; break; }
    observedBytes = observedBytes !== undefined &&
      size <= Number.MAX_SAFE_INTEGER - observedBytes
      ? observedBytes + size : undefined;
    if (chunks === maxChunks) { issue = 'InferResponseChunkCountLimit'; break; }
    chunks++;
    if (size > maxChunkBytes || size > maxBytes - length) {
      issue = size > maxChunkBytes
        ? 'InferResponseChunkLimit' : 'InferResponseByteLimit';
      break;
    }
    try { backing.set(chunk, length); }
    catch { issue = 'InferResponseChunkInvalid'; break; }
    length += size;
  }
  signal?.removeEventListener('abort', abort);
  if (issue === undefined) {
    try { reader.releaseLock(); heldReader = undefined; }
    catch { /* Retain the same physical reader for cleanup retry. */ }
    return Object.freeze({status,
      headers: Object.freeze(headers), body: backing.subarray(0, length),
      observedBytes, transportComplete: true, issue: undefined,
      readerRetirement: Promise.resolve(heldReader === undefined),
      retryReaderRetirement});
  }
  // Retain the exact accepted prefix on failure. It is explicitly incomplete,
  // not an adopted answer or evidence that the original call was unexecuted.
  // Cancellation may still be pending after this observation. Its promise is
  // not physical-stop or Core-cleanup proof; a failed retirement stays false.
  const readerRetirement = retryReaderRetirement();
  return Object.freeze({status,
    headers: Object.freeze(headers), body: backing.subarray(0, length),
    observedBytes, transportComplete: false, issue, readerRetirement,
    retryReaderRetirement});
}
