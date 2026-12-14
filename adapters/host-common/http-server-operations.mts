import type {IncomingMessage, OutgoingHttpHeaders, ServerResponse} from 'node:http';
import {httpsDeclaredBodyFits, httpsExactRoute, httpsRequestBodyBudget, httpsResponseProgress} from '@actql/client-wire';

const responses = new WeakMap<ServerResponse, ReturnType<typeof httpsResponseProgress>>();
function responseProgress(response: ServerResponse) {
  let state = responses.get(response);
  if (state === undefined) {
    state = httpsResponseProgress();
    responses.set(response, state);
  }
  return state;
}

export function matchesRequest(request: IncomingMessage, method: string, path: string): boolean {
  return httpsExactRoute(request.method ?? '', request.url ?? '', method, path);
}

export async function readBoundedRequest(
  request: IncomingMessage, maxBytes: number, reject: () => never, checkAnnounced: boolean,
): Promise<Buffer> {
  const announced = request.headers['content-length'];
  if (checkAnnounced && announced !== undefined && !httpsDeclaredBodyFits(announced, maxBytes)) reject();
  const budget = httpsRequestBodyBudget(maxBytes);
  const chunks: Uint8Array[] = [];
  for await (const chunk of request as AsyncIterable<Uint8Array>) {
    if (!budget.accept(chunk.byteLength)) reject();
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, budget.received());
}

export function mayReply(response: ServerResponse): boolean {
  return responseProgress(response).mayReply(response.headersSent);
}

function responseUnavailable(): never {
  throw new Error('HttpResponseUnavailable');
}

export function startResponse(response: ServerResponse, status: number, headers: OutgoingHttpHeaders): void {
  const state = responseProgress(response);
  if (!state.start(status, response.headersSent, () => { response.writeHead(status, headers); })) {
    responseUnavailable();
  }
}

type Acknowledge = (error?: Error | null) => void;

export function writeResponse(response: ServerResponse, bytes: Uint8Array, ack?: Acknowledge): boolean {
  if (!responseProgress(response).write(bytes.byteLength)) responseUnavailable();
  return response.write(bytes, ack);
}

export function finishResponse(
  response: ServerResponse, bytes?: Uint8Array | string, ack?: Acknowledge,
): void {
  if (!responseProgress(response).end()) responseUnavailable();
  if (bytes !== undefined) response.end(bytes, ack);
  else if (ack !== undefined) response.end(ack);
  else response.end();
}

export function replyJsonBytes(response: ServerResponse, status: number, bytes: Uint8Array): void {
  startResponse(response, status, {
    'content-type': 'application/json',
    'content-length': String(bytes.byteLength),
    'cache-control': 'no-store',
  });
  finishResponse(response, bytes);
}
