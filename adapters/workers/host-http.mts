import {originalHttpDeadline} from '@actql/client-wire';
import {ClientError} from '@actql/sdk';
import {instantiate} from '../../_build/workers/modules/bridge.mjs';
import type {InstalledSiteInitialization} from '../host-node/installed-site-initialization.mjs';
import {checked} from '../host-common/runtime-result.mjs';

type HttpHost = {
  clientWorkerdHttp(customCA: boolean, pinnedAddress: boolean, connectDeadline: boolean,
    responseBound: number): unknown;
};
type Authentication = Readonly<{name: string; prefix: string}>;
type ModelHttpOriginal = [maxChunkBytes: number, maxChunks: number, maxHeaderBytes: number,
  observed: readonly string[], method: string, endpoint: string, names: readonly string[],
  values: readonly string[], body: string];

// The owner calls invoke only after rechecking the original authority.
// Keep an unfinished response borrowed through cleanup, including a stop
// while fetch is still pending.
export function prepareWorkerdFetch(request: Request, controller: AbortController, expiresAt: number,
    quantum: number, observed: readonly string[], keyedDeadline = false, timeout = Infinity) {
  let invocation: Promise<Response> | undefined;
  let reader: ReadableStreamBYOBReader | undefined;
  let response: Response | undefined;
  let stopping: Promise<boolean> | undefined;
  let timer: ReturnType<typeof setTimeout> | undefined;
  let closedFailure: {error: unknown} | undefined;
  let finished = false;
  let started = false;
  const keyedTimeout = keyedDeadline
    ? Object.freeze(Object.assign(new Error('OriginalKeyedSourceDeadline'), {code:'OriginalKeyedSourceDeadline'}))
    : undefined;
  const keyedExpired = () => keyedTimeout !== undefined && controller.signal.reason === keyedTimeout;
  const release = () => {
    reader?.releaseLock();
    reader = undefined;
  };
  const borrowReader = (body: Response['body'] | undefined) => {
    const original = body?.getReader({mode: 'byob'});
    if (original) {
      reader = original;
      // A late response or the last delivered chunk may never be read again.
      void original.closed.catch(error => {
        if (reader === original) closedFailure = {error};
      });
    }
    return original;
  };
  const requireActive = () => {
    if (stopping) throw new Error('OriginalHttpStopped');
    if (controller.signal.aborted) throw keyedExpired() ? keyedTimeout : new Error('OriginalHttpStopped');
  };
  return {
    async invoke() {
      if (started || stopping || controller.signal.aborted) throw new Error('OriginalHttpUnavailable');
      const deadline = originalHttpDeadline(Date.now(), expiresAt, timeout, keyedDeadline);
      if (deadline.remaining <= 0) throw new Error('OriginalHttpExpired');
      const timeoutReason = deadline.keyed ? keyedTimeout : undefined;
      started = true;
      timer = setTimeout(() => controller.abort(timeoutReason), deadline.remaining);
      invocation = fetch(request);
      response = await invocation;
      requireActive();
      const {headers, status, body} = response;
      // Fetch supplies combined values. Only the original declaration
      // can decide whether the field requires a count.
      const fields = new Map<string, string>();
      for (const name of observed) {
        const value = headers.get(name);
        if (value === null) continue;
        fields.set(name, value);
      }
      return {status, headers: {
        get: (name: string) => fields.get(name),
        combined: true,
      }, body: {getReader() {
        requireActive();
        const original = borrowReader(body);
        if (!original) finished = true;
        let returned = false;
        const requireBorrowed = () => {
          requireActive();
          if (returned) throw new Error('OriginalHttpStopped');
        };
        return {
          async read() {
            requireBorrowed();
            if (!original || finished) return {done: true};
            const chunk = await original.read(new Uint8Array(quantum));
            // A cancelled BYOB pull may resolve with done just like EOF.
            requireBorrowed();
            if (chunk.done) finished = true;
            return chunk;
          },
          releaseLock() {
            returned = true;
            if (finished && original === reader) release();
          },
        };
      }}};
    },
    cleanup() {
      return stopping ??= Promise.resolve().then(async () => {
        clearTimeout(timer);
        if (!invocation) return true;
        try {
          if (finished) {
            release();
            return true;
          }
          if (!response) controller.abort();
          const original = reader ?? borrowReader((response ?? await invocation.catch(() => undefined))?.body);
          if (!original) return true;
          try {
            await original.cancel();
          } catch (error) {
            // A stream error confirms termination only when it is the
            // original reader's error from before its lock was released.
            if (closedFailure === undefined || !Object.is(error, closedFailure.error)) return false;
          } finally {
            release();
          }
          return true;
        } catch {
          // A second cancel on an already closed stream cannot confirm
          // that the underlying source acknowledged the first one.
          return false;
        }
      });
    },
  };
}

function workerdHttpPorts(host: HttpHost, checkedModelBody: boolean) {
  return Object.freeze({
    async prepareSource(ca: Uint8Array | undefined, responseBound: number, quantum: number, _requestBound: number,
      origin: string, url: string, credential: Uint8Array, authentication: Authentication,
      expiresAt: number, timeout: number, method: string, names: readonly string[],
      values: readonly string[], observed: readonly string[], body: string, keyedDeadline = false) {
      checked(host.clientWorkerdHttp(ca !== undefined, false, false, responseBound));
      const endpoint = new URL(url);
      const {remaining} = originalHttpDeadline(Date.now(), expiresAt, timeout, keyedDeadline);
      if (!Number.isFinite(remaining) || remaining <= 0 ||
          !Number.isSafeInteger(quantum) || quantum < 1 || quantum > responseBound ||
          (method !== 'GET' && method !== 'POST') || (method === 'GET' && body !== '') ||
          endpoint.protocol !== 'https:' || endpoint.origin !== origin || endpoint.href !== url ||
          endpoint.hash || endpoint.username || endpoint.password || names.length !== values.length) {
        throw new Error('InvalidInstalledSourceHttp');
      }
      const headers = new Headers();
      names.forEach((name, index) => headers.append(name, values[index]));
      if (method === 'POST' && !headers.has('content-type')) headers.set('content-type', 'application/json');
      const token = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(credential);
      const value = authentication.prefix + token;
      if (headers.has(authentication.name)) throw new Error('InvalidInstalledSourceHttp');
      headers.set(authentication.name, value);
      if (headers.get(authentication.name) !== value) throw new Error('InvalidInstalledSourceHttp');
      const controller = new AbortController();
      const request = new Request(url, {method, headers, body: method === 'GET' ? undefined : body,
        redirect: 'manual', signal: controller.signal});
      if (request.url !== url || request.headers.get(authentication.name) !== value) {
        throw new Error('InvalidInstalledSourceHttp');
      }
      return prepareWorkerdFetch(request, controller, expiresAt, quantum, observed, keyedDeadline, timeout);
    },
    async prepareModel(ca: Uint8Array | undefined, connectMs: number | undefined, operationMs: number,
      requestBound: number, responseBound: number, ...original: ModelHttpOriginal | []) {
      checked(host.clientWorkerdHttp(ca !== undefined, false, connectMs !== undefined, responseBound));
      if (original.length === 0) throw new Error('InvalidInstalledModelHttp');
      const [maxChunkBytes, maxChunks, maxHeaderBytes, observed, method, endpoint, names, values, body] = original;
      const url = new URL(endpoint);
      if (!Number.isSafeInteger(operationMs) || operationMs < 1 || operationMs > 2_147_483_647 ||
          !Number.isSafeInteger(requestBound) || requestBound < 1 ||
          !Number.isSafeInteger(responseBound) || responseBound < 1 ||
          !Number.isSafeInteger(maxChunkBytes) || maxChunkBytes < 1 ||
          !Number.isSafeInteger(maxChunks) || maxChunks < 1 ||
          !Number.isSafeInteger(maxHeaderBytes) || maxHeaderBytes < 1 ||
          method !== 'POST' || url.protocol !== 'https:' || url.href !== endpoint ||
          url.username || url.password || url.hash || names.length !== values.length ||
          body.length > requestBound ||
          (!checkedModelBody && new TextEncoder().encode(body).byteLength > requestBound)) {
        throw new Error('InvalidInstalledModelHttp');
      }
      const headers = new Headers();
      names.forEach((name, index) => headers.append(name, values[index]));
      const controller = new AbortController();
      const request = new Request(url, {method, headers, body, redirect: 'manual', signal: controller.signal});
      if (request.url !== endpoint) throw new Error('InvalidInstalledModelHttp');
      const transport = prepareWorkerdFetch(request, controller, Infinity,
        Math.min(responseBound, maxChunkBytes), observed, false, operationMs);
      return {
        async invoke() {
          const response = await transport.invoke();
          const encoder = new TextEncoder();
          let extent = 0;
          for (const name of observed) {
            const value = response.headers.get(name);
            if (value === undefined) continue;
            if (name.length + value.length > maxHeaderBytes - extent) {
              throw new Error('InvalidInstalledModelHttp');
            }
            extent += encoder.encode(name).byteLength + encoder.encode(value).byteLength;
            if (extent > maxHeaderBytes) throw new Error('InvalidInstalledModelHttp');
          }
          return response;
        },
        cleanup: transport.cleanup,
      };
    },
  });
}

export function workerdHttp(host: HttpHost) {
  return workerdHttpPorts(host, false);
}

type HttpPorts = ReturnType<typeof workerdHttp>;
type Initialization = InstalledSiteInitialization<HttpPorts['prepareSource'], HttpPorts['prepareModel']>;
type Ports = Parameters<Initialization['clientInitializeInstalledLocalPorts']>;

export function instantiateWorkerdHttp(hashSeed: number) {
  const host = instantiate({hashSeed});
  const open = host.clientOpenInstalledWorkerdSdk.bind(host);
  const initialize = host.clientInitializeInstalledLocalPorts.bind(host);
  const http = workerdHttpPorts({clientWorkerdHttp: host.clientWorkerdHttp.bind(host)}, true);
  return {
    host,
    openLocalSdk(...options: Parameters<typeof open>) {
      const opened = open(...options);
      const adopted = opened.$tag === 1 ? opened._0 : undefined;
      return {
        opened,
        initializeLocalPorts(original: Ports[0], close: Ports[2], observe: Ports[3], initializeFileSite: Ports[5],
          resolveSourceSecret: Ports[7], decodeSourceBody: Ports[9]) {
          if (adopted === undefined || original !== adopted) throw new ClientError('LocalHostOpeningUnavailable');
          // This Runtime alone receives the callback for its original. Model
          // Work admits the original Bytes against the same bound, strictly
          // decodes them, and supplies that immutable String and bound directly.
          return initialize(original, '', close, observe, http.prepareModel,
            initializeFileSite, http.prepareSource, resolveSourceSecret, undefined, decodeSourceBody);
        },
      };
    },
  };
}
