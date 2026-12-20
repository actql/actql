import {httpsExactRequestBody, httpsListenerProgress} from '@actql/client-wire';
import {matchesRequest, mayReply, readBoundedRequest, replyJsonBytes} from '../host-common/http-server-operations.mjs';
import {openHttpsListener} from './https-listener.mjs';
import {once} from 'node:events';
import {randomUUID} from 'node:crypto';
import {request as httpsRequest} from 'node:https';
import type {ClientRequest, IncomingMessage, OutgoingHttpHeaders, ServerResponse} from 'node:http';
import {checkServerIdentity} from 'node:tls';
import type {PeerCertificate, TlsOptions, TLSSocket} from 'node:tls';
import type {remoteTransferControl} from '../host-common/remote-transfer-control.mjs';
import type {LocalRetainedStore} from '../store-local/files.mjs';
import type {openSqliteTransferJournal} from './sqlite-transfer-journal.mjs';

type TransferControl = ReturnType<typeof remoteTransferControl>;
type TransferTls = Required<Pick<TlsOptions, 'key' | 'cert' | 'ca'>>;
type Writer = ReturnType<LocalRetainedStore['reserve']>;
type SealedBody = Awaited<ReturnType<Writer['sealPhysical']>>;
type TransferPeer = Readonly<{sourceSite: string; sourceSiteGeneration: number}>;
type TransferAuthorization = Readonly<{
  request: unknown;
  phase: 'admit' | 'write' | 'commit' | 'cancel' | 'consume';
  peer: TransferPeer;
}>;
type TransferClaim = Readonly<{
  request: unknown;
  bodies: readonly SealedBody[];
  materialGeneration: string;
  destinationReceipt: unknown;
  destinationReceiptCid: string;
}>;

type ReceiverOptions = TransferTls & {
  host?: string;
  port?: number;
  sourceAuthorities: Map<string, {siteKey: string; siteGeneration: number}>;
  destinationSiteKey: string;
  destinationSiteGeneration: number;
  control: TransferControl;
  journal: ReturnType<typeof openSqliteTransferJournal>;
  store: LocalRetainedStore;
  authorize: (operation: TransferAuthorization) => boolean | Promise<boolean>;
  clock?: () => number;
  maxControlBytes?: number;
  maxManifestBytes?: number;
  maxChunks?: number;
  maxReferencedBytes?: bigint;
  maxFrameBytes?: number;
};

type TransferReceiver = Readonly<{
  origin: string;
  port: number;
  claim(requestCid: string): TransferClaim;
  consume(requestCid: string, authorizeConsumer: (claim: TransferClaim) => boolean | Promise<boolean>,
    accept: (index: number, frame: Uint8Array) => unknown, signal?: AbortSignal): Promise<TransferClaim>;
  release(requestCid: string): Promise<boolean>;
  retryCleanup(requestCid: string, options?: {sourceStopped?: boolean}): Promise<boolean>;
  close(): Promise<boolean>;
}>;

type SenderOptions = TransferTls & {
  origin: string; servername?: string; control: TransferControl; request: unknown;
  sourceBodies: ReadonlyArray<Pick<SealedBody, 'cid' | 'bytes'> & {
    consume(accept: Parameters<SealedBody['consume']>[0], signal?: AbortSignal): Promise<unknown>;
  }>;
  signal?: AbortSignal; maxResponseBytes?: number;
};
type TransferReply = Readonly<{
  requestCid: string;
  state: Readonly<ReturnType<TransferControl['recordProjection']>>;
}>;
type Request = TransferTls & {url: URL; method: string; servername?: string;
  headers: OutgoingHttpHeaders | string[]; signal?: AbortSignal;
  write(request: ClientRequest): void | Promise<void>; maxResponseBytes: number;
  peerFingerprint?: string};
type BoundedReply = Readonly<{status: number; body: Buffer}>;
const defaultDirectResponseBytes = 16_384;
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
type Entry = TransferPeer & {
  request: unknown; record: unknown; chunks: ReturnType<TransferControl['chunks']>;
  writers: Writer[]; bodies: SealedBody[]; nextChunk: number; operationInFlight: boolean;
  cleanupInFlight: Promise<boolean> | undefined; cleanupError: unknown; materialGeneration: string;
  receipt: ReturnType<TransferControl['prepareDestinationReceipt']> | undefined;
};
type Clock = () => number | bigint;

const fail: (code: string, cause?: unknown, details?: object) => never = (code, cause, details = {}) => {
  throw Object.assign(new Error(code, {cause}), {code, ...details});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const integer = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) >= 0;

function siteBinding(value: {siteKey: string; siteGeneration: number}) {
  if (value === null || typeof value !== 'object' ||
      !text(value.siteKey) || !integer(value.siteGeneration)) {
    fail('InvalidDirectTransferReceiverConfiguration');
  }
  return Object.freeze({
    siteKey: value.siteKey,
    siteGeneration: value.siteGeneration,
  });
}

function reply(response: ServerResponse, status: number, body: unknown) {
  replyJsonBytes(response, status, Buffer.from(JSON.stringify(body), 'utf8'));
}

function replyCanonical(response: ServerResponse, status: number, body: string) {
  replyJsonBytes(response, status, Buffer.from(body, 'utf8'));
}

async function readControlBody(request: IncomingMessage, maxBytes: number) {
  const bytes = await readBoundedRequest(request, maxBytes, () => fail('RemoteTransferControlBodyTooLarge'), true);
  return new TextDecoder('utf-8', {fatal: true}).decode(bytes);
}

function currentTime(clock: Clock) {
  const value = clock();
  if (typeof value === 'bigint' && value >= 0n) return value;
  if (integer(value)) return BigInt(value);
  fail('InvalidRemoteTransferClock');
}

async function cleanupPhysical(entry: Entry) {
  if (entry.cleanupInFlight !== undefined) return await entry.cleanupInFlight;
  const attempt = (async () => {
    const errors = [];
    for (let index = entry.writers.length - 1; index >= 0; index--) {
      const body = entry.bodies[index];
      const writer = entry.writers[index]!;
      try { body?.close(); }
      catch (error) { errors.push(error); }
      if (body === undefined) {
        try { writer.cancel(); }
        catch (error) { errors.push(error); }
      }
      try { await writer.cleanupHandle.retry(); }
      catch (error) { errors.push(error); }
    }
    const pending = entry.writers.some(
      writer => writer.cleanupHandle.status().pending,
    );
    if (errors.length) {
      throw new AggregateError(errors, 'Remote Transfer cleanup failed');
    }
    return !pending;
  })();
  entry.cleanupInFlight = attempt;
  try { return await attempt; }
  finally {
    if (entry.cleanupInFlight === attempt) entry.cleanupInFlight = undefined;
  }
}

async function authorizeUse(
  entry: Pick<Entry, 'request'>,
  authorize: ReceiverOptions['authorize'],
  control: TransferControl,
  clock: Clock,
  phase: TransferAuthorization['phase'],
  peer: TransferPeer,
  requireActive = true,
) {
  if (requireActive && !control.activeAt(entry.request, currentTime(clock))) {
    fail('RemoteTransferExpired');
  }
  if (await authorize(Object.freeze({
    request: entry.request,
    phase,
    peer,
  })) !== true) {
    fail('RemoteTransferUnauthorized');
  }
  if (requireActive && !control.activeAt(entry.request, currentTime(clock))) {
    fail('RemoteTransferExpired');
  }
}

export async function startHttpsDirectTransferReceiver({
  host = '127.0.0.1',
  port = 0,
  key,
  cert,
  ca,
  sourceAuthorities,
  destinationSiteKey,
  destinationSiteGeneration,
  control,
  journal,
  store,
  authorize,
  clock = () => Date.now(),
  maxControlBytes = 131_072,
  maxManifestBytes = 65_536,
  maxChunks = 4096,
  maxReferencedBytes = 9_007_199_254_740_991n,
  maxFrameBytes = 1024 * 1024,
}: ReceiverOptions = {} as ReceiverOptions): Promise<TransferReceiver> {
  if (!text(host) || !integer(port) || key === undefined ||
      cert === undefined || ca === undefined ||
      !(sourceAuthorities instanceof Map) ||
      !text(destinationSiteKey) || !integer(destinationSiteGeneration) ||
      control === null || typeof control !== 'object' ||
      typeof control.admitJson !== 'function' ||
      typeof control.admitAdmissionEnvelopeJson !== 'function' ||
      typeof control.identity !== 'function' ||
      typeof control.requestProjection !== 'function' ||
      typeof control.chunks !== 'function' ||
      typeof control.activeAt !== 'function' ||
      typeof control.prepareStart !== 'function' ||
      typeof control.prepareSourceSettled !== 'function' ||
      typeof control.prepareDestinationCommit !== 'function' ||
      typeof control.prepareFailure !== 'function' ||
      typeof control.prepareCleanup !== 'function' ||
      typeof control.recordProjection !== 'function' ||
      typeof control.recordIsDestinationCommitted !== 'function' ||
      typeof control.directCleanupConfirmed !== 'function' ||
      typeof control.directTransferProgress !== 'function' ||
      typeof control.directCancelDecision !== 'function' ||
      typeof control.prepareDestinationReceipt !== 'function' ||
      typeof control.destinationReceiptIdentity !== 'function' ||
      typeof control.replyJson !== 'function' ||
      journal === null || typeof journal !== 'object' ||
      typeof journal.accept !== 'function' ||
      typeof journal.advance !== 'function' ||
      store === null || typeof store !== 'object' ||
      typeof store.reserve !== 'function' || typeof authorize !== 'function' ||
      typeof clock !== 'function' || !integer(maxControlBytes) ||
      maxControlBytes === 0 || !integer(maxManifestBytes) ||
      maxManifestBytes === 0 || !integer(maxChunks) ||
      typeof maxReferencedBytes !== 'bigint' || maxReferencedBytes < 0n ||
      !integer(maxFrameBytes) || maxFrameBytes === 0) {
    fail('InvalidDirectTransferReceiverConfiguration');
  }
  const base = `/v1/sites/${encodeURIComponent(destinationSiteKey)}/` +
    `generations/${destinationSiteGeneration}/transfers`;
  const entries = new Map<string, Entry>();
  const progress = httpsListenerProgress();
  let closeInFlight: Promise<boolean> | undefined;

  const stateReply = (entry: Entry) => control.replyJson(entry.record);
  const peerFor = (request: IncomingMessage) => {
    const certificate = (request.socket as TLSSocket).getPeerCertificate() as PeerCertificate;
    const source = sourceAuthorities.get(certificate.fingerprint256);
    if (!(request.socket as TLSSocket).authorized || source === undefined) {
      fail('RemoteTransferUnauthorized');
    }
    const binding = siteBinding(source);
    return Object.freeze({
      sourceSite: binding.siteKey,
      sourceSiteGeneration: binding.siteGeneration,
    });
  };
  const entryFor = (requestCid: string, peer: TransferPeer) => {
    const entry = entries.get(requestCid);
    if (entry === undefined || entry.sourceSite !== peer.sourceSite ||
        entry.sourceSiteGeneration !== peer.sourceSiteGeneration) {
      fail('RemoteTransferUnavailable');
    }
    return entry;
  };
  const persistFailure = async (
    entry: Entry,
    {cancelled = false, sourceStopped = false} = {},
  ) => {
    if (control.recordIsDestinationCommitted(entry.record)) return false;
    const state = control.recordProjection(entry.record);
    if (state[1] !== 2 && state[4] !== 1) {
      entry.record = journal.advance(
        control.prepareFailure(entry.record, cancelled, sourceStopped),
        control,
      );
    }
    let reclaimed = false;
    try { reclaimed = await cleanupPhysical(entry); }
    catch (error) {
      entry.cleanupError = error;
      return false;
    }
    if (reclaimed) {
      const next = control.recordProjection(entry.record);
      if (next[4] !== 1) {
        entry.record = journal.advance(
          control.prepareCleanup(
            entry.record,
            sourceStopped,
            true,
            true,
          ),
          control,
        );
      }
      entries.delete(control.identity(entry.request));
    }
    return reclaimed;
  };

  const listener = await openHttpsListener({key, cert, ca}, host, port, progress, async (request, response) => {
    try {
      const peer = peerFor(request);
      if (matchesRequest(request, 'POST', base)) {
        if (!progress.accepting() || request.headers['content-type'] !==
            'application/json') {
          fail('RemoteTransferUnavailable');
        }
        const claimedRequestCid = request.headers['actql-transfer-cid'];
        const claimedManifestCid = request.headers['actql-manifest-cid'];
        if (!text(claimedRequestCid) || !text(claimedManifestCid)) {
          fail('InvalidRemoteTransferEnvelope');
        }
        const admitted = control.admitAdmissionEnvelopeJson(
          await readControlBody(request, maxControlBytes),
          claimedRequestCid,
          claimedManifestCid,
          {maxChunks, maxManifestBytes, maxReferencedBytes},
        );
        const projection = control.requestProjection(admitted);
        if (projection[1] !== 'direct' || projection[2] !== peer.sourceSite ||
            Number(projection[3]) !== peer.sourceSiteGeneration ||
            projection[4] !== destinationSiteKey ||
            Number(projection[5]) !== destinationSiteGeneration) {
          fail('RemoteTransferUnauthorized');
        }
        const transient = {request: admitted};
        await authorizeUse(transient, authorize, control, clock, 'admit', peer);
        const existing = entries.get(claimedRequestCid);
        if (existing !== undefined) {
          replyCanonical(response, 200, stateReply(existing));
          return;
        }
        const accepted = journal.accept(admitted, control);
        if (!accepted.created) {
          if (control.directCleanupConfirmed(accepted.record)) {
            replyCanonical(response, 200, control.replyJson(accepted.record));
            return;
          }
          fail('RemoteTransferReconciliationRequired');
        }
        const entry: Entry = {
          request: accepted.request,
          record: accepted.record,
          sourceSite: peer.sourceSite,
          sourceSiteGeneration: peer.sourceSiteGeneration,
          chunks: control.chunks(accepted.request),
          writers: [],
          bodies: [],
          nextChunk: 0,
          operationInFlight: false,
          cleanupInFlight: undefined,
          cleanupError: undefined,
          materialGeneration: `direct:${randomUUID()}`,
          receipt: undefined,
        };
        entries.set(claimedRequestCid, entry);
        try {
          for (const chunk of entry.chunks) {
            const writer = store.reserve(Number(chunk.byteLength));
            entry.writers.push(writer);
            await writer.start();
          }
          entry.record = journal.advance(
            control.prepareStart(entry.record),
            control,
          );
        } catch (error) {
          try { await persistFailure(entry, {sourceStopped: true}); }
          catch (cleanupError) { entry.cleanupError = cleanupError; }
          throw error;
        }
        replyCanonical(response, 201, stateReply(entry));
        return;
      }

      const prefix = `${base}/`;
      if (!request.url?.startsWith(prefix)) {
        fail('RemoteTransferUnavailable');
      }
      const suffix = request.url.slice(prefix.length);
      const parts = suffix.split('/');
      const requestCid = decodeURIComponent(parts[0] ?? '');
      const entry = entryFor(requestCid, peer);
      if (request.method === 'PUT' && parts.length === 3 &&
          parts[1] === 'chunks') {
        const index = Number(parts[2]);
        if (!integer(index) || index >= entry.chunks.length ||
            request.headers['content-type'] !== 'application/octet-stream') {
          fail('InvalidRemoteTransferChunk');
        }
        await authorizeUse(entry, authorize, control, clock, 'write', peer);
        if (entry.bodies[index] !== undefined) {
          replyCanonical(response, 200, stateReply(entry));
          return;
        }
        if (entry.operationInFlight) fail('RemoteTransferBusy');
        if (index !== entry.nextChunk) fail('RemoteTransferChunkOrder');
        const expected = entry.chunks[index]!;
        const bodyBudget = httpsExactRequestBody(request.headers['content-length'] ?? '', String(expected.byteLength));
        if (bodyBudget === null) {
          fail('RemoteTransferChunkLengthMismatch');
        }
        const writer = entry.writers[index]!;
        entry.operationInFlight = true;
        try {
          for await (const frame of request as AsyncIterable<Buffer>) {
            if (!bodyBudget.accept(frame.byteLength)) {
              fail('RemoteTransferChunkLengthMismatch');
            }
            for (let offset = 0; offset < frame.byteLength;
              offset += maxFrameBytes) {
              await writer.appendBytes(
                frame.subarray(offset, offset + maxFrameBytes),
              );
            }
          }
          if (!bodyBudget.complete()) {
            fail('RemoteTransferChunkLengthMismatch');
          }
          const body = await writer.sealPhysical();
          if (body.cid !== expected.cid || BigInt(body.bytes) !==
              expected.byteLength) {
            body.close();
            fail('RemoteTransferChunkIntegrityMismatch');
          }
          entry.bodies[index] = body;
          entry.nextChunk++;
        } catch (error) {
          try { await persistFailure(entry); }
          catch (cleanupError) { entry.cleanupError = cleanupError; }
          throw error;
        } finally {
          entry.operationInFlight = false;
        }
        replyCanonical(response, 200, stateReply(entry));
        return;
      }
      if (request.method === 'POST' && parts.length === 2 &&
          parts[1] === 'commit') {
        await readControlBody(request, 0);
        await authorizeUse(entry, authorize, control, clock, 'commit', peer);
        if (entry.operationInFlight) fail('RemoteTransferBusy');
        if (entry.nextChunk !== entry.chunks.length ||
            entry.bodies.length !== entry.chunks.length) {
          fail('RemoteTransferIncomplete');
        }
        let progress = control.directTransferProgress(entry.record);
        if (progress === 1) {
          entry.record = journal.advance(
            control.prepareSourceSettled(entry.record, true, false),
            control,
          );
          progress = control.directTransferProgress(entry.record);
        }
        if (progress === 2) {
          entry.record = journal.advance(
            control.prepareDestinationCommit(entry.record),
            control,
          );
          progress = control.directTransferProgress(entry.record);
        }
        if (progress !== 3) {
          fail('RemoteTransferReconciliationRequired');
        }
        entry.receipt ??= control.prepareDestinationReceipt(
          entry.request,
          entry.materialGeneration,
        );
        replyCanonical(response, 200, stateReply(entry));
        return;
      }
      if (request.method === 'POST' && parts.length === 2 &&
          parts[1] === 'cancel') {
        await readControlBody(request, 0);
        await authorizeUse(
          entry,
          authorize,
          control,
          clock,
          'cancel',
          peer,
          false,
        );
        const decision = control.directCancelDecision(entry.record);
        if (decision === 0) {
          await persistFailure(entry, {cancelled: true, sourceStopped: true});
        } else if (decision === 3) {
          fail('RemoteTransferReconciliationRequired');
        }
        replyCanonical(response, 200, stateReply(entry));
        return;
      }
      fail('RemoteTransferUnavailable');
    } catch (error) {
      if (mayReply(response)) {
        const hidden = (error as {code?: unknown} | undefined)?.code === 'RemoteTransferUnauthorized' ||
          (error as {code?: unknown} | undefined)?.code === 'RemoteTransferUnavailable';
        reply(response, hidden ? 404 : 409, {
          error: hidden ? 'not_found' : 'transfer_rejected',
        });
      } else {
        response.destroy(error as Error | undefined);
      }
    }
  }, () => fail('DirectTransferReceiverAddressUnavailable'));

  const claim = (requestCid: string): TransferClaim => {
    const entry = entries.get(requestCid);
    if (entry === undefined ||
        control.recordProjection(entry.record)[1] !== 2 ||
        entry.receipt === undefined) {
      fail('RemoteTransferUnavailable');
    }
    return Object.freeze({
      request: entry.request,
      bodies: Object.freeze([...entry.bodies]),
      materialGeneration: entry.materialGeneration,
      destinationReceipt: entry.receipt,
      destinationReceiptCid:
        control.destinationReceiptIdentity(entry.receipt),
    });
  };

  return Object.freeze({
    origin: listener.origin,
    port: listener.port,
    claim,
    async consume(requestCid, authorizeConsumer, accept, signal) {
      if (typeof authorizeConsumer !== 'function' ||
          typeof accept !== 'function') {
        fail('InvalidRemoteTransferConsumer');
      }
      const entry = entries.get(requestCid);
      if (entry === undefined) fail('RemoteTransferUnavailable');
      const peer = Object.freeze({
        sourceSite: entry.sourceSite,
        sourceSiteGeneration: entry.sourceSiteGeneration,
      });
      await authorizeUse(
        entry, authorize, control, clock, 'consume', peer,
      );
      const claimed = claim(requestCid);
      if (await authorizeConsumer(claimed) !== true) {
        fail('RemoteTransferUnauthorized');
      }
      for (let index = 0; index < claimed.bodies.length; index++) {
        signal?.throwIfAborted();
        await claimed.bodies[index]!.consume(async frame => {
          signal?.throwIfAborted();
          await accept(index, frame);
        }, signal);
      }
      signal?.throwIfAborted();
      await authorizeUse(
        entry, authorize, control, clock, 'consume', peer,
      );
      const current = claim(requestCid);
      if (current.materialGeneration !== claimed.materialGeneration ||
          current.destinationReceiptCid !== claimed.destinationReceiptCid) {
        fail('RemoteTransferUnavailable');
      }
      if (await authorizeConsumer(current) !== true) {
        fail('RemoteTransferUnauthorized');
      }
      return claimed;
    },
    async release(requestCid) {
      const entry = entries.get(requestCid);
      if (entry === undefined || control.recordProjection(entry.record)[1] !== 2) {
        fail('RemoteTransferUnavailable');
      }
      if (!await cleanupPhysical(entry)) return false;
      entry.record = journal.advance(
        control.prepareCleanup(entry.record, true, true, true),
        control,
      );
      entries.delete(requestCid);
      return true;
    },
    async retryCleanup(requestCid, {sourceStopped = false} = {}) {
      const entry = entries.get(requestCid);
      if (entry === undefined) return false;
      return await persistFailure(entry, {sourceStopped});
    },
    async close() {
      progress.stopAdmission();
      if (progress.finished()) return false;
      if (closeInFlight !== undefined) return await closeInFlight;
      const attempt = (async () => {
        await listener.closeListener();
        if (entries.size !== 0) fail('RemoteTransferCleanupPending');
        progress.finish();
        return true;
      })();
      closeInFlight = attempt;
      try { return await attempt; }
      finally {
        if (closeInFlight === attempt) closeInFlight = undefined;
      }
    },
  });
}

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

async function exchangeRequest({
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

async function sendRequest({origin, path, ...request}: Omit<Request, 'url'> & {
  origin: string; path: string;
}): Promise<string> {
  const {status, body} = await exchangeRequest({...request, url: new URL(path, origin)});
  const text = body.toString('utf8');
  if (status !== 200 && status !== 201) {
    let value: {error?: unknown} | undefined;
    try { value = JSON.parse(text); } catch {}
    fail('RemoteTransferRejected', undefined, {remoteError: value?.error, statusCode: status});
  }
  return text;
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
    return await exchangeRequest({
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

export async function sendHttpsDirectTransfer({
  origin,
  ca,
  cert,
  key,
  servername = 'localhost',
  control,
  request,
  sourceBodies,
  signal,
  maxResponseBytes = defaultDirectResponseBytes,
}: SenderOptions = {} as SenderOptions): Promise<TransferReply> {
  if (!text(origin) || ca === undefined || cert === undefined ||
      key === undefined || !text(servername) ||
      control === null || typeof control !== 'object' ||
      typeof control.requestJson !== 'function' ||
      typeof control.manifestJson !== 'function' ||
      typeof control.admissionEnvelopeJson !== 'function' ||
      typeof control.admitReplyJson !== 'function' ||
      typeof control.identity !== 'function' ||
      typeof control.requestProjection !== 'function' ||
      typeof control.chunks !== 'function' ||
      typeof control.recordIsDestinationCommitted !== 'function' ||
      typeof control.directCleanupConfirmed !== 'function' ||
      request === undefined ||
      !Array.isArray(sourceBodies) || !integer(maxResponseBytes) ||
      maxResponseBytes === 0) {
    fail('InvalidDirectTransferSenderConfiguration');
  }
  const projection = control.requestProjection(request);
  if (projection[1] !== 'direct') fail('InvalidDirectTransferRoute');
  const chunks = control.chunks(request);
  if (chunks.length !== sourceBodies.length) {
    fail('RemoteTransferSourceMismatch');
  }
  for (let index = 0; index < chunks.length; index++) {
    const body = sourceBodies[index];
    if (body === null || typeof body !== 'object' ||
        typeof body.consume !== 'function' || body.cid !== chunks[index]!.cid ||
        BigInt(body.bytes) !== chunks[index]!.byteLength) {
      fail('RemoteTransferSourceMismatch');
    }
  }
  const requestCid = control.identity(request);
  const base = `/v1/sites/${encodeURIComponent(projection[4])}/` +
    `generations/${projection[5]}/transfers`;
  const envelope = Buffer.from(control.admissionEnvelopeJson(request), 'utf8');
  const common = {
    origin,
    ca,
    cert,
    key,
    servername,
    signal,
    maxResponseBytes,
  };
  const admittedBody = await sendRequest({
    ...common,
    path: base,
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'content-length': String(envelope.byteLength),
      'actql-transfer-cid': requestCid,
      'actql-manifest-cid': projection[7],
    },
    write(outgoing) { outgoing.end(envelope); },
  });
  const admitted = control.admitReplyJson(admittedBody, request);
  if (control.recordIsDestinationCommitted(admitted)) {
    return Object.freeze({
      requestCid,
      state: Object.freeze([...control.recordProjection(admitted)]),
    });
  }
  if (control.directCleanupConfirmed(admitted)) {
    fail('RemoteTransferTerminalFailure');
  }
  let sourceStopped = true;
  try {
    for (let index = 0; index < chunks.length; index++) {
      sourceStopped = false;
      const chunkReply = await sendRequest({
        ...common,
        path: `${base}/${encodeURIComponent(requestCid)}/chunks/${index}`,
        method: 'PUT',
        headers: {
          'content-type': 'application/octet-stream',
          'content-length': chunks[index]!.byteLength.toString(),
        },
        async write(outgoing) {
          try {
            await sourceBodies[index]!.consume(async (frame: Uint8Array) => {
              const owned = Buffer.from(frame);
              if (!outgoing.write(owned)) await once(outgoing, 'drain');
            }, signal);
            outgoing.end();
          } finally {
            sourceStopped = true;
          }
        },
      });
      control.admitReplyJson(chunkReply, request);
    }
    const committedBody = await sendRequest({
      ...common,
      path: `${base}/${encodeURIComponent(requestCid)}/commit`,
      method: 'POST',
      headers: {'content-length': '0'},
      write(outgoing) { outgoing.end(); },
    });
    const committed = control.admitReplyJson(committedBody, request);
    return Object.freeze({
      requestCid,
      state: Object.freeze([...control.recordProjection(committed)]),
    });
  } catch (error) {
    if (sourceStopped) {
      try {
        await sendRequest({
          ...common,
          signal: undefined,
          path: `${base}/${encodeURIComponent(requestCid)}/cancel`,
          method: 'POST',
          headers: {'content-length': '0'},
          write(outgoing) { outgoing.end(); },
        });
      } catch {}
    }
    throw error;
  }
}
