import {request as httpsRequest} from 'node:https';
import type {ClientRequest, IncomingMessage, OutgoingHttpHeaders} from 'node:http';
import {checkServerIdentity} from 'node:tls';
import type {PeerCertificate, TlsOptions} from 'node:tls';

type TransferTls = Required<Pick<TlsOptions, 'key' | 'cert' | 'ca'>>;

type Request = TransferTls & {url: URL; method: string; servername?: string;
  headers: OutgoingHttpHeaders | string[]; signal?: AbortSignal;
  write(request: ClientRequest): void | Promise<void>; maxResponseBytes: number;
  peerFingerprint?: string};
type BoundedReply = Readonly<{status: number; body: Buffer}>;
export const defaultDirectResponseBytes = 16_384;
type DirectExchangeTls = TransferTls & {
  origin: string;
  peerFingerprint: string;
  maxResponseBytes?: number;
};
type DirectExchangeRequest = {
  url: string;
  method: string;
  headers: readonly Readonly<{name: string; value: string}>[];
  body: Uint8Array;
  signal?: AbortSignal;
};

const fail: (code: string, cause?: unknown, details?: object) => never = (code, cause, details = {}) => {
  throw Object.assign(new Error(code, {cause}), {code, ...details});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const integer = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) >= 0;

async function responseBody(response: IncomingMessage, maxBytes: number): Promise<Buffer> {
  const chunks: Buffer[] = [];
  let length = 0;
  for await (const chunk of response as AsyncIterable<Buffer>) {
    length += chunk.byteLength;
    if (length > maxBytes) fail('RemoteTransferResponseTooLarge');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, length);
}

export async function exchangeDirectTransferHttps({
  url,
  method,
  ca,
  cert,
  key,
  servername,
  headers,
  signal,
  write,
  maxResponseBytes,
  peerFingerprint,
}: Request): Promise<BoundedReply> {
  return await new Promise((resolve, reject) => {
    let writing = Promise.resolve();
    const request = httpsRequest(url, {
      method,
      ca,
      cert,
      key,
      servername,
      minVersion: 'TLSv1.3',
      signal,
      headers,
      ...(peerFingerprint === undefined ? {} : {
        // One connection per exchange keeps the peer pin attached to this
        // request, including when the same CA signs several Site certificates.
        agent: false as const,
        rejectUnauthorized: true,
        checkServerIdentity(hostname: string, peer: PeerCertificate) {
          return checkServerIdentity(hostname, peer) ??
            (peer.fingerprint256 === peerFingerprint ? undefined :
              Object.assign(new Error('RemoteTransferPeerMismatch'), {code: 'RemoteTransferPeerMismatch'}));
        },
      }),
    }, response => {
      const status = response.statusCode;
      if (status === undefined) {
        request.destroy(new Error('RemoteTransferResponseUnavailable'));
        return;
      }
      responseBody(response, maxResponseBytes).then(
        body => writing.then(() => resolve({status, body}), reject),
        error => writing.then(() => reject(error), () => reject(error)),
      );
    });
    request.once('error', error => {
      writing.then(
        () => reject(error),
        () => reject(error),
      );
    });
    writing = Promise.resolve().then(() => write(request));
    writing.catch(error => {
      request.destroy(error as Error | undefined);
    });
  });
}

// One HTTPS exchange for the common sender. The bound physical destination
// cannot be replaced by a request. Keep every HTTP status and the exact body.
export function bindDirectTransferHttps({origin, maxResponseBytes = defaultDirectResponseBytes, ...tls}: DirectExchangeTls) {
  const endpoint = new URL(origin);
  if (endpoint.protocol !== 'https:' || endpoint.username || endpoint.password ||
      endpoint.pathname !== '/' || endpoint.search || endpoint.hash ||
      !text(tls.peerFingerprint) || !integer(maxResponseBytes) || maxResponseBytes === 0) {
    fail('InvalidDirectTransferSenderConfiguration');
  }
  return async ({url, method, headers, body, signal}: DirectExchangeRequest): Promise<BoundedReply> => {
    const target = new URL(url);
    if (target.origin !== endpoint.origin || target.username || target.password ||
        target.search || target.hash) {
      fail('RemoteTransferOriginMismatch');
    }
    // With raw header pairs Node leaves Host to the caller. Take it from
    // the bound URL and preserve the remaining fields in their supplied order.
    const fields = ['host', target.host];
    for (const {name, value} of headers) {
      if (name.toLowerCase() !== 'host') fields.push(name, value);
    }
    return await exchangeDirectTransferHttps({
      ...tls,
      maxResponseBytes,
      url: target,
      method,
      headers: fields,
      signal,
      write(outgoing) { outgoing.end(body); },
    });
  };
}
