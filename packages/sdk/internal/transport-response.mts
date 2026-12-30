import {controlResponseWireLimit, countResponseBytes,
  resourceResponseWireLimit} from './client-observation.generated.mjs';

export const jsonPayloadWireBytes = resourceResponseWireLimit;

const refuseControlResponseLimit = () => { throw new Error('HostControlResponseLimit'); };

export async function boundedHostJson(response: Pick<Response, 'headers' | 'body'>,
  maxWireBytes = controlResponseWireLimit()): Promise<unknown> {
  const declared = response.headers.get('content-length');
  const reader = response.body?.getReader();
  if (!reader) throw new Error('InvalidHostControlResponse');
  let complete = false;
  try {
    // A malformed hint never replaces the original measured body.
    countResponseBytes(maxWireBytes, 0, Number(declared), refuseControlResponseLimit);
    const chunks: Uint8Array[] = [];
    let size = 0;
    while (true) {
      const {done, value} = await reader.read();
      if (done) break;
      size = countResponseBytes(maxWireBytes, size, value.byteLength, refuseControlResponseLimit);
      chunks.push(value);
    }
    const bytes = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) {
      bytes.set(chunk, offset);
      offset += chunk.byteLength;
    }
    const parsed: unknown = JSON.parse(new TextDecoder('utf-8', {fatal: true})
      .decode(bytes));
    complete = true;
    return parsed;
  } finally {
    if (!complete) {
      try { await reader.cancel(); } catch {}
    }
    reader.releaseLock();
  }
}

export const controlValue = <T,>(response: T, maxWireBytes?: number): T | Promise<unknown> => response instanceof Response
  ? boundedHostJson(response, maxWireBytes) : response;
