import {effectHttpOriginal, modelHttpCredentialEnvironmentValid, originalHttpDeadline, registeredSdkCredentialWirePositionValid,
  registeredSdkRequestHeaderCountValid} from '@actql/client-wire';
import {Client, buildConnector} from 'undici';
import type {Dispatcher} from 'undici';
import {lookup as platformLookup} from 'node:dns';
import {createRequire} from 'node:module';
import type {LookupFunction, Socket} from 'node:net';
import {dirname, join} from 'node:path';
import {types} from 'node:util';
import {fixedInferResponseLimits} from '../host-common/model-response-reader.mjs';

type CredentialWire = typeof import('../../packages/client-wire/client-host.generated.js');
const requireInstalledWire = createRequire(import.meta.url);
const {registeredSdkCredentialHeaderPosition, registeredSdkCredentialReplacement} = requireInstalledWire(
  join(dirname(requireInstalledWire.resolve('@actql/client-wire')), 'client-host.generated.js'),
) as Pick<CredentialWire, 'registeredSdkCredentialHeaderPosition' | 'registeredSdkCredentialReplacement'>;

export {registeredSdkRequestHeaderCountValid};

type RequestLimits = Readonly<{maxBytes: number; maxHeaderBytes: number; maxHeaders: number}>;
type ResponseLimits = Parameters<typeof fixedInferResponseLimits>[0];
type PhysicalAcquisitionLimits = Readonly<{
  maxPlaintextBytes: number; maxBorrowedBackingBytes: number; maxReads: number;
}>;
type PhysicalTransportTimeouts = Readonly<{
  connectMs: number; headersMs: number; bodyMs: number; callMs?: number;
}>;
type FixedResponseLimits = ReturnType<typeof fixedInferResponseLimits>;
type CredentialBinding = Readonly<{reference: string; header: string; prefix: string; marker: string;
  maxBytes: number; missing: string; unavailable: string}>;
type OriginalHttpMethod = 'GET' | 'POST' | 'PUT' | 'PATCH';
type OriginalFetchOptions = Readonly<{
  endpoint: string; requestLimits: RequestLimits; responseLimits: ResponseLimits;
  physicalAcquisitionLimits: unknown; transportTimeouts?: unknown; registeredCredential?: unknown;
  certificateAuthority?: Buffer;
}>;
interface OriginalTransportSelection {
  origin: string; path: string; method: OriginalHttpMethod | 'DELETE';
  limits: FixedResponseLimits; acquisition: PhysicalAcquisitionLimits;
  timeouts?: PhysicalTransportTimeouts;
  credential?: CredentialBinding;
  certificateAuthority?: Buffer;
}
type CheckedEffectBody = Readonly<{body: string; maximum: number}>;
interface OriginalInstallation extends OriginalTransportSelection {
  endpoint: string;
  maxBytes: number; maxHeaderBytes: number; maxHeaders: number;
  checkedEffectBody?: string;
}
type OriginalSourceDeadline = Readonly<{expiresAt: number; keyed: boolean}>;

interface OriginalTransportRequest {
  body: string | undefined;
  signal: AbortSignal;
  controller: AbortController | undefined;
  headers: string[];
  sourceDeadline?: OriginalSourceDeadline;
  credential?: Readonly<{index: number; headerBytes: number; maxHeaderBytes: number}>;
}
interface Acquisition {
  reads: number; backingBytes: number; backings: WeakSet<object> | undefined; refused: boolean;
}
interface OriginalRequest {
  method?: unknown; body?: unknown; redirect?: unknown; signal?: unknown; headers?: unknown;
}
interface OriginalReader {
  read(): Promise<IteratorResult<unknown>>;
  cancel(): Promise<void>;
  releaseLock(): void;
}
export interface OriginalResponse {
  status: number; headers: {get(name: string): string | null; raw(name: string): readonly string[]};
  body: {getReader(): OriginalReader; cancel(): Promise<void>};
}
interface PhysicalTransport {
  invoke(): Promise<OriginalResponse>;
  cleanup(): Promise<boolean>;
  callTimeoutMs?: number;
  finishResponse?(): void;
  bindCredential?(): void;
}
// The pinned connector returns its original Socket although its public
// declaration describes only callback delivery. This private unchecked view
// adds no Socket creation, ownership, validation or close acknowledgement.
type OriginalConnector = (options: buildConnector.Options,
  callback: (error: Error | null, connected?: Socket) => void) => Socket;
interface NativeReadOptions {
  buffer: Buffer | undefined;
  callback: ((this: Socket, length: number, buffer: Buffer) => boolean) | undefined;
}

// Original physical installation data only. This membership neither admits a
// Run/Entry nor issues currentness, capacity, completion or send permission.
// The actual per-call Client/duty is retained in the existing SDK transport.
const installations = new WeakMap<object, Readonly<OriginalInstallation>>();
const issue = (code: string) => Object.assign(new TypeError(code), {code});
const positive = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) > 0 && (value as number) <= 2_147_483_647;
// Bound the candidates handed to Node net. The OS resolver and Node's result
// construction precede this check and remain part of the physical Host quote.
const maxOriginalLookupCandidates = 16;
const lookupOriginalAddress = platformLookup;
const acquisitionSnapshots = new WeakSet<object>();

// Private DATA membership only, never a capacity loan or currentness receipt.
// Reuse our own snapshot across material admission/assembler preparation.
export function fixedOriginalAcquisitionLimits(value: unknown): Readonly<PhysicalAcquisitionLimits> {
  if (acquisitionSnapshots.has(value as object)) return value as Readonly<PhysicalAcquisitionLimits>;
  const names = ['maxBorrowedBackingBytes', 'maxPlaintextBytes', 'maxReads'];
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    throw issue('UndiciOriginalAcquisitionLimitsUnavailable');
  }
  const keys = Reflect.ownKeys(value);
  if (keys.length !== names.length || keys.some(key => typeof key !== 'string') ||
      keys.slice().sort().some((key, index) => key !== names[index])) {
    throw issue('UndiciOriginalAcquisitionLimitsUnavailable');
  }
  const entries: [string, number][] = names.map(name => {
    const descriptor = Object.getOwnPropertyDescriptor(value, name);
    if (descriptor === undefined || !descriptor.enumerable || !('value' in descriptor) ||
        !positive(descriptor.value)) throw issue('UndiciOriginalAcquisitionLimitsUnavailable');
    return [name, descriptor.value];
  });
  const snapshot = Object.freeze(Object.fromEntries(entries)) as Readonly<PhysicalAcquisitionLimits>;
  acquisitionSnapshots.add(snapshot);
  return snapshot;
}

export const standardOriginalModelAcquisitionLimits = fixedOriginalAcquisitionLimits({
  maxPlaintextBytes: 131072, maxBorrowedBackingBytes: 262144, maxReads: 256,
});

// Optional explicit physical phase/idle settings and total request/read clock.
// Immutable Host DATA, never quantity observation or a dispatch grant.
export function fixedOriginalTransportTimeouts(value: unknown): Readonly<PhysicalTransportTimeouts> | undefined {
  if (value === undefined) return undefined;
  if (value === null || typeof value !== 'object' || Array.isArray(value) || types.isProxy(value)) {
    throw issue('UndiciOriginalTimeoutsUnavailable');
  }
  const names = ['bodyMs', 'connectMs', 'headersMs'];
  const keys = Reflect.ownKeys(value);
  if (keys.some(key => typeof key !== 'string' || ![...names, 'callMs'].includes(key)) ||
      names.some(name => !keys.includes(name))) throw issue('UndiciOriginalTimeoutsUnavailable');
  const fields: [PropertyKey, number][] = keys.sort().map(name => {
    const field = Object.getOwnPropertyDescriptor(value, name);
    if (!field?.enumerable || !Object.hasOwn(field, 'value') || !positive(field.value)) {
      throw issue('UndiciOriginalTimeoutsUnavailable');
    }
    return [name, field.value];
  });
  return Object.freeze(Object.fromEntries(fields)) as Readonly<PhysicalTransportTimeouts>;
}

function bindAcquisitionRead(socket: Socket, limits: PhysicalAcquisitionLimits, acquisition: Acquisition, inputExtent: number) {
  const read = socket.read;
  const descriptor = Object.getOwnPropertyDescriptor(socket, 'read');
  let plaintext = 0;
  // Undici 7.30 Parser.readMore/resume calls this same socket.read before
  // Parser.execute allocates/copies llhttp scratch or exposes body aliases.
  // Node/TLS emission and Readable queue/concat precede this observation:
  // these checks cannot fund or bound that first allocator. Ordinary adoption
  // still requires its original Host coverage and same-Ledger phase envelope.
  const boundedRead = function (...args: [number?]) {
    // Node can still consume an already queued buffer after destroy(). Stop
    // another parser read, but retain the SAME queue/socket/close duty until
    // actual cleanup; this flag is never a physical retirement observation.
    if (acquisition.refused || socket.destroyed) return null;
    // Count every original read invocation, including null/empty probes.
    // Refuse before another read; this still does not bound native emission.
    if (acquisition.reads >= limits.maxReads) {
      acquisition.refused = true;
      socket.destroy(issue('UndiciOriginalAcquisitionReadsExceeded'));
      return null;
    }
    // Undici's un-sized read otherwise lets Node fromList concatenate the
    // entire queued payload BEFORE the acquisition checks below. Select from
    // this same original queue before that allocation, using this Call's
    // already fixed native input extent, not a new capacity or packet bound.
    // read(0) drives an empty producer without accepting a synchronous _read
    // burst as one unbounded chunk; an already queued short response uses its
    // actual length and does not wait for an extent or EOF. Explicit reads
    // retain their existing Node meaning. Emission/native backing still needs
    // the original Host coverage and the whole-phase numerical envelope.
    if (args.length === 0 || args[0] === undefined) {
      const available = socket.readableLength;
      if (!Number.isSafeInteger(available) || available < 0) {
        acquisition.refused = true;
        socket.destroy(issue('UndiciOriginalAcquisitionShapeRefused'));
        return null;
      }
      args[0] = Math.min(available, inputExtent);
    }
    acquisition.reads++;
    const chunk: unknown = Reflect.apply(read, socket, args);
    if (chunk === null) return chunk;
    let code;
    if (!Buffer.isBuffer(chunk)) code = 'UndiciOriginalAcquisitionShapeRefused';
    else if (chunk.byteLength > limits.maxPlaintextBytes - plaintext) {
      code = 'UndiciOriginalAcquisitionPlaintextExceeded';
    } else if (!acquisition.backings!.has(chunk.buffer) &&
        chunk.buffer.byteLength > limits.maxBorrowedBackingBytes - acquisition.backingBytes) {
      code = 'UndiciOriginalAcquisitionBackingExceeded';
    }
    if (code !== undefined) {
      acquisition.refused = true;
      socket.destroy(issue(code));
      return null; // Never forward the refused chunk into the HTTP parser.
    }
    plaintext += (chunk as Buffer).byteLength;
    // A conservative lifetime union, not an observed simultaneous peak. No
    // refund at EOF/cancel/Promise completion; aliases may outlive the read.
    // Weak membership adds no strong buffer alias; its controls need funding.
    if (!acquisition.backings!.has((chunk as Buffer).buffer)) {
      acquisition.backings!.add((chunk as Buffer).buffer);
      acquisition.backingBytes += (chunk as Buffer).buffer.byteLength;
    }
    return chunk;
  };
  Object.defineProperty(socket, 'read', {value: boundedRead, configurable: true, writable: true});
  return () => {
    if (socket.read === boundedRead) {
      if (descriptor === undefined) delete (socket as Partial<Socket>).read;
      else Object.defineProperty(socket, 'read', descriptor);
    }
    acquisition.backings = undefined;
  };
}

// Keep validation-only bindings out of the long-lived Call context shared by
// invoke/connect/cleanup. The comparison remains synchronous and exact; this
// neither releases physical duties nor changes the original capacity grant.
function sameResponseLimits(limits: FixedResponseLimits, original: FixedResponseLimits) {
  if (limits.maxBytes !== original.maxBytes ||
      limits.maxChunkBytes !== original.maxChunkBytes ||
      limits.maxChunks !== original.maxChunks ||
      limits.maxHeaderBytes !== original.maxHeaderBytes ||
      limits.observedHeaders.length !== original.observedHeaders.length) return false;
  for (let index = 0; index < limits.observedHeaders.length; index++) {
    if (limits.observedHeaders[index] !== original.observedHeaders[index]) return false;
  }
  return true;
}

// Private selected Host factory, not an arbitrary Run-provided dispatcher.
// All descriptor/control/module and future Client/native holdings must already
// be funded by the original installation/Call before physical preparation.

// The verified registered adapter supplies a single credential reference
// and wire position. Snapshot only DATA. The environment is read by the
// prepared credential port during the original authorized continuation.
function snapshotRegisteredCredential(value: unknown, endpoint: string, protocol: string) {
  const names = ['endpoint', 'reference', 'header', 'prefix', 'placeholder', 'maxBytes'];
  if (value === null || typeof value !== 'object' || types.isProxy(value) ||
      Object.getPrototypeOf(value) !== Object.prototype || Reflect.ownKeys(value).length !== names.length) {
    throw issue('RegisteredSdkCredentialUnavailable');
  }
  const fields: Record<string, unknown> = {};
  for (const name of names) {
    const field = Object.getOwnPropertyDescriptor(value, name);
    if (!field?.enumerable || !Object.hasOwn(field, 'value')) throw issue('RegisteredSdkCredentialUnavailable');
    fields[name] = field.value;
  }
  const {reference, header, prefix, placeholder, maxBytes} = fields;
  if (fields.endpoint !== endpoint || protocol !== 'https:' ||
      typeof reference !== 'string' || !modelHttpCredentialEnvironmentValid(reference) ||
      typeof header !== 'string' || typeof prefix !== 'string' || typeof placeholder !== 'string' ||
      typeof maxBytes !== 'number' || !registeredSdkCredentialWirePositionValid(header, prefix, placeholder, maxBytes)) {
    throw issue('RegisteredSdkCredentialUnavailable');
  }
  return Object.freeze({reference, header, prefix, marker: prefix + placeholder, maxBytes,
    missing: 'ModelProjectCredentialUnavailable', unavailable: 'ModelProjectCredentialPreparationUnavailable'});
}

export function createOriginalUndiciFetch(options: OriginalFetchOptions & {method?: OriginalHttpMethod}) {
  return selectOriginalUndiciFetch(options);
}

function selectOriginalUndiciFetch({endpoint, requestLimits, responseLimits, physicalAcquisitionLimits,
  transportTimeouts, registeredCredential, certificateAuthority, method = 'POST'}:
  OriginalFetchOptions & {method?: OriginalHttpMethod | 'DELETE'},
  installedEffectTarget?: Readonly<{origin: string; path: string; checkedEffect?: CheckedEffectBody}>) {
  const installedDelete = method === 'DELETE' && installedEffectTarget !== undefined && registeredCredential === undefined;
  if (method !== 'GET' && method !== 'POST' && method !== 'PUT' && method !== 'PATCH' && !installedDelete) {
    throw issue('UndiciOriginalMethodUnavailable');
  }
  const acquisition = fixedOriginalAcquisitionLimits(physicalAcquisitionLimits);
  const timeouts = fixedOriginalTransportTimeouts(transportTimeouts);
  const endpointIssue = 'UndiciOriginalEndpointUnavailable';
  // Native admits the exact origin-form target as part of the one-use HTTP
  // grant. Parse the origin alone so literal key segments reach the peer.
  const url = installedEffectTarget === undefined
    ? checkedOriginalHttpEndpoint(endpoint, endpointIssue, true)
    : checkedOriginalHttpEndpoint(installedEffectTarget.origin + '/', endpointIssue, false);
  if (installedEffectTarget !== undefined &&
      (url.origin !== installedEffectTarget.origin || endpoint !== url.origin + installedEffectTarget.path)) {
    throw issue(endpointIssue);
  }
  if (certificateAuthority !== undefined &&
      (url.protocol !== 'https:' || !Buffer.isBuffer(certificateAuthority) || certificateAuthority.length === 0)) {
    throw issue('UndiciOriginalTlsAuthorityUnavailable');
  }
  const credential = registeredCredential === undefined ? undefined :
    snapshotRegisteredCredential(registeredCredential, endpoint, url.protocol);
  const {maxBytes, maxHeaderBytes, maxHeaders} = requestLimits ?? {};
  const checkedEffect = installedEffectTarget?.checkedEffect;
  if (![maxBytes, maxHeaderBytes].every(positive) ||
      typeof maxHeaders !== 'number' || !registeredSdkRequestHeaderCountValid(maxHeaders) ||
      (checkedEffect !== undefined && (maxBytes !== Math.max(1, checkedEffect.maximum) ||
        registeredCredential !== undefined))) {
    throw issue('UndiciOriginalRequestLimitsUnavailable');
  }
  const limits = fixedInferResponseLimits(responseLimits);
  // Direct use is deliberately unavailable. SDK preparation fixes each Call's
  // exact original request before its existing one-shot gate. No pool/queue or
  // deferred Client creation is hidden inside a fetch after that gate.
  const fetch = Object.freeze(function originalUndiciFetch() {
    throw issue('UndiciOriginalRequestNotPrepared');
  });
  const original: OriginalInstallation = {endpoint, origin: url.origin,
    path: installedEffectTarget?.path ?? url.pathname, method, maxBytes, maxHeaderBytes, maxHeaders, limits, acquisition};
  if (checkedEffect !== undefined) original.checkedEffectBody = checkedEffect.body;
  if (timeouts !== undefined) original.timeouts = timeouts;
  if (credential !== undefined) original.credential = credential;
  if (certificateAuthority !== undefined) original.certificateAuthority = certificateAuthority;
  installations.set(fetch, Object.freeze(original));
  return fetch;
}

// Normalize neither the installed path nor its authority. The connector and
// SDK must hand the exact selected endpoint to the same physical transport.
function checkedOriginalHttpEndpoint(endpoint: string, code: string, allowHttp: boolean): URL {
  let url: URL;
  try { url = new URL(endpoint); } catch { throw issue(code); }
  if (typeof endpoint !== 'string' || url.href !== endpoint ||
      (url.protocol !== 'https:' && !(allowHttp && url.protocol === 'http:')) ||
      url.username || url.password || url.hash || url.search) throw issue(code);
  return url;
}

// Undefined means the existing generic/native fetch path, not a fallback for
// malformed selected Undici configuration. No caller-controlled hooks run at
// transport start. This thin adapter reuses the original SDK/Model lifetime.
export function prepareOriginalUndiciFetch(fetch: unknown, input: unknown, init: OriginalRequest, responseLimits: ResponseLimits, controller?: AbortController,
  sourceDeadline?: OriginalSourceDeadline): Readonly<PhysicalTransport> | undefined {
  const original = installations.get(fetch as object);
  if (original === undefined) return undefined;
  if (original.timeouts?.callMs !== undefined &&
      (!(controller instanceof AbortController) || controller.signal !== init?.signal)) {
    throw issue('UndiciOriginalDeadlineControllerUnavailable');
  }
  const limits = fixedInferResponseLimits(responseLimits);
  const requestBody = init?.body;
  const bodyless = original.method === 'GET' || original.method === 'DELETE';
  const exactBody = bodyless ? requestBody === undefined :
    typeof requestBody === 'string' && (original.checkedEffectBody === undefined
      ? Buffer.byteLength(requestBody) <= original.maxBytes
      : requestBody === original.checkedEffectBody);
  if (input !== original.endpoint || init?.method !== original.method || !exactBody ||
      init.redirect !== 'error' || !(init.signal instanceof AbortSignal) ||
      !Array.isArray(init.headers) || init.headers.length > original.maxHeaders ||
      !sameResponseLimits(limits, original.limits)) {
    throw issue('UndiciOriginalRequestMismatch');
  }
  const credential = original.credential;
  let headerBytes = 0;
  const headers: string[] = [];
  let credentialIndex = -1;
  for (const pair of init.headers as unknown[]) {
    if (!Array.isArray(pair) || pair.length !== 2 || pair.some(value => typeof value !== 'string')) {
      throw issue('UndiciOriginalRequestMismatch');
    }
    headerBytes += Buffer.byteLength(pair[0]) + Buffer.byteLength(pair[1]);
    if (headerBytes > original.maxHeaderBytes) throw issue('UndiciOriginalRequestMismatch');
    if (credential !== undefined) {
      credentialIndex = registeredSdkCredentialHeaderPosition(credentialIndex, headers.length + 1,
        credential.header, credential.marker, pair[0], pair[1]);
      if (credentialIndex < -1) throw issue('UndiciOriginalRequestMismatch');
    }
    headers.push(pair[0], pair[1]);
  }
  if (credential !== undefined && credentialIndex === -1) {
    throw issue('UndiciOriginalRequestMismatch');
  }
  return prepareOriginalUndiciTransport(original, {
    body: requestBody as string | undefined, signal: init.signal, controller, headers, sourceDeadline,
    ...(credentialIndex === -1 ? {} : {credential: {
      index: credentialIndex, headerBytes, maxHeaderBytes: original.maxHeaderBytes,
    }}),
  });
}

function prepareOriginalUndiciTransport(original: OriginalTransportSelection, input: OriginalTransportRequest) {
  const {credential, limits} = original;
  const {body: requestBody, signal, controller} = input;
  const keyedTimeout = input.sourceDeadline?.keyed
    ? Object.freeze(issue('OriginalKeyedSourceDeadline')) : undefined;
  const rejectRead = keyedTimeout === undefined ? undefined : (error: unknown): never => {
    if (signal.reason === keyedTimeout &&
        (error === keyedTimeout || (error as {code?: string} | null)?.code === 'UND_ERR_ABORTED')) throw keyedTimeout;
    throw error;
  };
  const credentialHeader = input.credential;
  let headers: string[] | undefined = input.headers;
  // These are acquisition/backpressure controls, NOT hard socket/TLS/chunk or
  // whole-heap bounds. Parser/native/header/backing overlap remains in C's sum.
  // Client.destroy() can acknowledge before an in-progress connector returns.
  // Keep the actual returned socket's close observation separately, including
  // DNS/TLS/connect failure. A request rejection is not its retirement ACK.
  // This original Client never reconnects or reuses another Call's session.
  // Do not register unused resumption tickets in Undici's session cache. Its
  // empty cache/registry, listener and TLS/native lifetimes still need funding.
  let connecting = false;
  let socket: Socket | undefined;
  let socketClosed: Promise<boolean> | undefined;
  let connectorFinished: Promise<boolean> | undefined;
  let lookupFinished: Promise<void> | undefined;
  let stopping = false;
  let retireAcquisition: (() => void) | undefined;
  // The selected Node listener writes into one dedicated buffer fixed during
  // this original preparation, never a new backing chosen after acquisition.
  // Its extent and all controls must be covered by the existing Model envelope
  // BEFORE entering this function. This selection does not issue that loan.
  let nativeInput: Buffer | undefined = Buffer.allocUnsafeSlow(Math.min(limits.maxChunkBytes,
    original.acquisition.maxBorrowedBackingBytes));
  const inputExtent = nativeInput.byteLength;
  const acquisition: Acquisition = {reads: 0, backingBytes: inputExtent,
    backings: new WeakSet([nativeInput.buffer]), refused: false};
  let emittedBytes = 0, socketPush: Socket['push'] | undefined;
  const onread: NativeReadOptions = {
    buffer: nativeInput,
    callback(length, buffer) {
      if (acquisition.refused || socket?.destroyed) return false;
      let code;
      if (this !== socket || buffer !== nativeInput ||
          !Number.isSafeInteger(length) || length <= 0 || length > inputExtent) {
        code = 'UndiciOriginalAcquisitionShapeRefused';
      } else if (acquisition.reads >= original.acquisition.maxReads) {
        code = 'UndiciOriginalAcquisitionReadsExceeded';
      } else if (length > original.acquisition.maxPlaintextBytes - emittedBytes) {
        code = 'UndiciOriginalAcquisitionPlaintextExceeded';
      } else if (length > original.acquisition.maxBorrowedBackingBytes - acquisition.backingBytes) {
        code = 'UndiciOriginalAcquisitionBackingExceeded';
      }
      if (code !== undefined) {
        acquisition.refused = true;
        socket?.destroy(issue(code));
        return false;
      }
      // Reserve from these fixed declaration bounds before allocating a copy.
      // They are not capacity receipts. Native reuse must never overwrite an
      // escaped parser/body view, so only an exact dedicated copy is queued.
      emittedBytes += length;
      // Native deliveries and parser probes share one finite original read
      // ceiling; neither stage can create an unbounded set of controls.
      acquisition.reads++;
      try {
        const copy = Buffer.allocUnsafeSlow(length);
        acquisition.backings!.add(copy.buffer);
        acquisition.backingBytes += copy.buffer.byteLength;
        nativeInput!.copy(copy, 0, 0, length);
        return Reflect.apply(socketPush!, socket, [copy]);
      } catch (error) {
        acquisition.refused = true;
        socket!.destroy(error as Error);
        return false;
      }
    },
  };
  // No buffer generator, ambient dispatcher or independent stream owner.
  // Node CustomBufferJSListener reuses this exact input backing for TCP/TLS;
  // SSL/BIO/handshake native and queued/copy controls remain explicit holdings.
  // A custom connector does not inherit Client.connectTimeout. Bind the
  // selected connect setting directly to this SAME connector's existing timer.
  const lookup: LookupFunction = (hostname, options, callback) => {
    if (stopping || signal.aborted || lookupFinished !== undefined) {
      callback(issue('UndiciOriginalLookupUnavailable'), '');
      return;
    }
    // Keep the same OS resolver, hostname, options and callback shape used by
    // Node net. Socket destroy cannot cancel an admitted getaddrinfo request.
    let finish!: () => void;
    lookupFinished = new Promise(resolve => { finish = resolve; });
    try {
      lookupOriginalAddress(hostname, options, (error, addresses, family) => {
        try {
          if (stopping || signal.aborted || socket?.destroyed) return;
          if (error === null && Array.isArray(addresses) && addresses.length > maxOriginalLookupCandidates) {
            callback(issue('UndiciOriginalLookupCandidatesExceeded'), []);
            return;
          }
          callback(error, addresses, family);
        } finally { finish(); }
      });
    } catch (error) {
      finish();
      throw error;
    }
  };
  const connector = buildConnector({
    allowH2: false, maxCachedSessions: 0, onread, lookup,
    ...(original.timeouts === undefined ? {} : {timeout: original.timeouts.connectMs}),
    ...(original.certificateAuthority === undefined ? {} : {ca: original.certificateAuthority}),
  } as buildConnector.BuildOptions) as unknown as OriginalConnector;
  const connect = (options: buildConnector.Options, callback: (error: Error | null, socket?: Socket | null) => void) => {
    if (connecting) { callback(issue('UndiciOriginalReconnectRefused')); return; }
    connecting = true;
    let finish: (value: boolean) => void;
    connectorFinished = new Promise(resolve => { finish = resolve; });
    socket = connector(options, (error, connected) => {
      try {
        if (connected !== undefined && retireAcquisition === undefined) {
          try { retireAcquisition = bindAcquisitionRead(connected, original.acquisition, acquisition, inputExtent); }
          catch (refusal) {
            connected.destroy(refusal as Error);
            callback(refusal as Error, null);
            return;
          }
        }
        callback(error, connected);
      } finally { finish!(true); }
    });
    socketClosed = socket.closed ? Promise.resolve(true)
      : new Promise(resolve => socket!.once('close', () => resolve(true)));
    socketPush = socket.push;
    return socket;
  };
  let client: Client | undefined = original.timeouts === undefined
    ? new Client(original.origin, {allowH2: false, pipelining: 0, connect,
      maxHeaderSize: limits.maxHeaderBytes, maxResponseSize: limits.maxBytes} as Client.Options)
    : new Client(original.origin, {allowH2: false, pipelining: 0, connect,
      maxHeaderSize: limits.maxHeaderBytes, maxResponseSize: limits.maxBytes,
      headersTimeout: original.timeouts.headersMs, bodyTimeout: original.timeouts.bodyMs} as Client.Options);
  let request: object | undefined = Object.freeze({path: original.path, method: original.method,
    headers: credentialHeader === undefined ? Object.freeze(headers) : headers, body: requestBody, signal,
    highWaterMark: limits.maxChunkBytes, idempotent: false});
  if (credentialHeader === undefined) headers = undefined;
  const method = client.request;
  let pending: Promise<void> | undefined;
  let body: Dispatcher.ResponseData['body'] | undefined;
  let bodyClosed: Promise<boolean> | undefined;
  let destroying: Promise<boolean> | undefined;
  let retired = false;
  const bindCredential = credentialHeader === undefined ? undefined : () => {
    if (retired || destroying !== undefined || pending !== undefined || headers === undefined || signal.aborted) {
      throw issue(credential!.unavailable);
    }
    // The SDK has already supplied the exact placeholder in its selected
    // header. The suspended SDK never sees the value read for this Call.
    const key = process.env[credential!.reference];
    const value = typeof key !== 'string' ? undefined : registeredSdkCredentialReplacement(key,
      credential!.maxBytes, credential!.marker, credential!.prefix, credentialHeader.headerBytes,
      credentialHeader.maxHeaderBytes);
    if (value === undefined) throw issue(credential!.missing);
    headers[credentialHeader.index] = value;
    Object.freeze(headers);
    headers = undefined;
  };
  const invoke = () => {
    if (retired || destroying !== undefined) throw issue('UndiciOriginalTransportRetired');
    if (headers !== undefined) throw issue(credential!.unavailable);
    // The existing SDK start bit/Core gate owns one-shot admission. The fixed
    // original Client method/options are the actual first physical operation.
    const response = (Reflect.apply(method, client, [request]) as Promise<Dispatcher.ResponseData>).then(response => {
      const responseBody = response.body;
      body = responseBody;
      // Register settlement immediately, including errors before getReader.
      // Error/destroy flags are not the later actual stream close event.
      responseBody.on('error', () => {});
      if (responseBody.closed) {
        bodyClosed = Promise.resolve(true);
        body = undefined;
      } else {
        bodyClosed = new Promise(resolve => responseBody.once('close', () => {
          // Only this same body's actual close retires our unused alias.
          // Its abort/handler/trailers need not remain pinned by a delayed
          // Socket close. Escaped stream/raw borrowers keep their own roots;
          // Client/connector/Socket/bodyClosed still form the original IO AND.
          if (body === responseBody) body = undefined;
          resolve(true);
        }));
      }
      // Escaped unread/reader views retain this SAME close observation after
      // the transport drops its own references. Do not make their cancellation
      // consult a mutable cell that physical cleanup can retire first.
      return originalResponseView(response, responseBody, bodyClosed!, rejectRead);
    }, rejectRead);
    // Cleanup needs settlement of this SAME request, not another retained
    // fulfilled response/header view. Callers keep the original value/error;
    // the handled child carries Unit on either outcome, never an I/O ACK.
    const settled = () => {};
    pending = response.then(settled, settled);
    return response;
  };
  const cleanup = () => {
    if (retired) return Promise.resolve(true);
    if (destroying !== undefined) return destroying;
    // destroyed/closed flags alone are not the Client's close acknowledgement.
    // Also stop the same pending connector socket. Undici's Client destroy
    // path alone cannot acknowledge that physical lifetime before HTTP setup.
    // Supplying the error also settles buildConnector's original callback and
    // timeout path; a bare socket.destroy() need not emit that error callback.
    // The original response can be refused before getReader (for example an
    // observed-header limit). Drive that SAME unread body before awaiting its
    // close. A destroy request is not its ACK: retain all original references
    // until the existing Client/connector/Socket/body observations below agree.
    stopping = true;
    body?.destroy();
    socket?.destroy(issue('UndiciOriginalTransportRetired'));
    destroying = client!.destroy().then(async () => {
      if (pending !== undefined) await pending;
      if (connectorFinished !== undefined && await connectorFinished !== true) return false;
      if (socketClosed !== undefined && await socketClosed !== true) return false;
      // Missing DNS means this Call used an address literal or never reached
      // its connector. Otherwise join the original return, even after EOF,
      // deadline, or cancellation has already settled the request.
      if (lookupFinished !== undefined) await lookupFinished;
      if (bodyClosed !== undefined && await bodyClosed !== true) return false;
      retireAcquisition?.();
      retireAcquisition = undefined;
      acquisition.refused = true;
      acquisition.backings = undefined;
      // Drop the remaining aliases only after physical closure. Escaped body/raw
      // borrowers can still retain the Socket's input buffer: Model/SDK/Store
      // holding settlement, not this IO ACK, decides their byte retirement.
      client = undefined;
      socketPush = undefined;
      onread.buffer = undefined;
      onread.callback = undefined;
      nativeInput = undefined;
      retired = true;
      socket = undefined;
      socketClosed = undefined;
      connectorFinished = undefined;
      lookupFinished = undefined;
      body = undefined;
      bodyClosed = undefined;
      pending = undefined;
      request = headers = undefined;
      return true;
    }, () => false).finally(() => { destroying = undefined; });
    return destroying;
  };
  const physical = bindCredential === undefined ? Object.freeze({invoke, cleanup})
    : Object.freeze({invoke, cleanup, bindCredential});
  return original.timeouts?.callMs === undefined ? physical
    : withOriginalCallDeadline(physical, controller!, original.timeouts.callMs, input.sourceDeadline, keyedTimeout);
}

// The common Host has already selected and funded the TLS authority and
// assembled the request. Preparing this one Call does not start its transport.
export async function prepareInstalledModelHttp(
  ca: Uint8Array | undefined, connectMs: number | undefined, operationMs: number, _maxRequestBytes: number,
  maxResponseBytes: number, maxChunkBytes: number, maxChunks: number, maxHeaderBytes: number,
  observedHeaders: string[], method: string, endpoint: string, names: string[], values: string[], body: string,
) {
  if (method !== 'POST' || names.length !== values.length) throw issue('UndiciOriginalRequestMismatch');
  const url = checkedOriginalHttpEndpoint(endpoint, 'UndiciOriginalEndpointUnavailable', true);
  if (url.protocol !== 'https:' || !ca?.byteLength || connectMs === undefined) {
    throw issue('UndiciOriginalTlsAuthorityUnavailable');
  }
  const limits = fixedInferResponseLimits({
    maxBytes: maxResponseBytes, maxChunkBytes, maxChunks, maxHeaderBytes, observedHeaders,
  });
  const timeouts = fixedOriginalTransportTimeouts({
    connectMs, headersMs: operationMs, bodyMs: operationMs, callMs: operationMs,
  })!;
  const controller = new AbortController();
  const headers: string[] = [];
  for (let index = 0; index < names.length; index++) {
    headers.push(names[index], values[index]);
  }
  return prepareOriginalUndiciTransport({
    origin: url.origin, path: url.pathname, method, limits,
    acquisition: standardOriginalModelAcquisitionLimits, timeouts,
    certificateAuthority: Buffer.from(ca.buffer, ca.byteOffset, ca.byteLength),
  }, {body, signal: controller.signal, controller, headers});
}

type CredentialPortOptions = Omit<OriginalFetchOptions, 'registeredCredential'> &
  {method: OriginalHttpMethod | 'DELETE'; origin: string; path: string};
type EffectCredentialPortOptions = Omit<CredentialPortOptions, 'origin' | 'path' | 'endpoint' | 'method'>;
type BorrowHeader<Selection> = (selection: Selection, expiresAtMs: number) => Promise<readonly [string, string]>;

// The installed physical connector supplies its own credential resolution.
// MoonBit checks original use authority after this port returns the transport.
export function bindOriginalUndiciCredentialPort<Selection = string>(options: CredentialPortOptions, controller: AbortController,
  borrowHeader: BorrowHeader<Selection>, keyedSourceDeadline?: boolean) {
  return bindCredentialPort(options, controller, borrowHeader, keyedSourceDeadline);
}

// Only this binder may lend a body already matched against the common Effect original.
export function bindOriginalUndiciEffectRequest(...original: Parameters<typeof effectHttpOriginal>) {
  const binding = effectHttpOriginal(...original);
  if (binding === undefined) return undefined;
  const [origin, , path, , , , body, maximum] = original;
  return {
    credentialReference: binding.credentialReference,
    prepareRequest(...request: Parameters<typeof binding.prepareRequest>) {
      const [url, reference, verb, names, values, wireBody, expiresAt, now, preparePhysical, refuse] = request;
      const admitted = binding.prepareRequest(url, reference, verb, names, values,
        wireBody, expiresAt, now, preparePhysical, refuse);
      const ownedNames = [...names], ownedValues = [...values];
      return {
        ...admitted,
        prepareTransport(options: EffectCredentialPortOptions, controller: AbortController, borrowHeader: BorrowHeader<string>) {
          const selected = {...options, endpoint: url, origin, path, method: admitted.verb};
          const prepare = bindCredentialPort(selected, controller, borrowHeader, undefined, {body, maximum});
          return prepare(url, reference, expiresAt, verb, ownedNames, ownedValues, wireBody);
        },
      };
    },
  };
}

function bindCredentialPort<Selection>(options: CredentialPortOptions, controller: AbortController,
  borrowHeader: BorrowHeader<Selection>, keyedSourceDeadline?: boolean, checkedEffect?: CheckedEffectBody) {
  const {responseLimits, origin, path} = options;
  const fetch = selectOriginalUndiciFetch(options, {
    origin, path, ...(checkedEffect === undefined ? {} : {checkedEffect}),
  });
  return async (url: string, selection: Selection, expiresAtMs: number, method: string,
    names: string[], values: string[], body: string) => {
    if (method === 'DELETE' && body !== '') throw issue('UndiciOriginalRequestMismatch');
    const headers = names.map((name, index) => [name, values[index]]);
    headers.push([...(await borrowHeader(selection, expiresAtMs))]);
    const transport = prepareOriginalUndiciFetch(fetch, url,
      {method, body: method === 'GET' || method === 'DELETE' ? undefined : body,
        redirect: 'error', signal: controller.signal, headers},
      responseLimits, controller, keyedSourceDeadline === undefined ? undefined
        : {expiresAt: expiresAtMs, keyed: keyedSourceDeadline});
    if (transport === undefined) throw issue('UndiciOriginalRequestNotPrepared');
    return transport;
  };
}

// Only the explicitly configured physical Call allocates these controls. The
// normal factory adds their Common quote to its original per-Task Model demand
// before Plan/Scope admission. This wraps the SAME transport and controller;
// it is not another lifetime owner, RunCancel, retry or physical cleanup ACK.
function withOriginalCallDeadline(physical: Readonly<PhysicalTransport>, controller: AbortController, ms: number,
  sourceDeadline?: OriginalSourceDeadline, keyedTimeout?: Error): Readonly<PhysicalTransport> {
  const reason = Object.freeze({code: 'UndiciOriginalCallTimeout'});
  let timer: NodeJS.Timeout | undefined;
  let finished = false;
  const finishResponse = () => {
    finished = true;
    if (timer !== undefined) clearTimeout(timer);
    timer = undefined;
  };
  const expire = (cause: Error | typeof reason) => {
    timer = undefined;
    if (!finished) {
      finished = true;
      // Abort the original physical request/read only. The SDK's Run-cancel
      // function also sets stopped; using it here would falsify cancellation.
      controller.abort(cause);
    }
  };
  const port: PhysicalTransport = {
    callTimeoutMs: ms,
    invoke() {
      let dueAt: number | undefined;
      let cause: Error | typeof reason = reason;
      if (sourceDeadline !== undefined) {
        const startedAt = Date.now();
        const deadline = originalHttpDeadline(startedAt, sourceDeadline.expiresAt, ms, sourceDeadline.keyed);
        if (deadline.remaining <= 0) return Promise.reject(new TypeError('SourceCredentialExpired'));
        dueAt = startedAt + deadline.remaining;
        if (deadline.keyed) cause = keyedTimeout ?? reason;
      }
      // The existing Entry gate still leads to the same physical invoke.
      const response = physical.invoke();
      const delay = dueAt === undefined ? ms : Math.max(0, dueAt - Date.now());
      try { timer = setTimeout(expire, delay, cause); }
      catch (error) {
        finishResponse();
        controller.abort(reason);
        throw error;
      }
      return response;
    },
    cleanup() {finishResponse(); return physical.cleanup();},
    finishResponse,
  };
  if (physical.bindCredential !== undefined) port.bindCredential = physical.bindCredential;
  return Object.freeze(port);
}

function originalHeadersView(originalHeaders: Dispatcher.ResponseData['headers']) {
  // Actual parsed HTTP headers, not SDK defaults or a JSON response parser.
  // Borrow the SAME header map, not the entire response/statusText/trailers/
  // context graph. Duplicate arrays and escaped header views stay borrowed.
  return Object.freeze({get(name: string) {
    const value = originalHeaders[name.toLowerCase()];
    return value === undefined ? null : Array.isArray(value) ? value.join(', ') : value;
  }, raw(name: string) {
    const value = originalHeaders[name.toLowerCase()];
    return value === undefined ? [] : Array.isArray(value) ? value : [value];
  }});
}

function originalResponseView(response: Dispatcher.ResponseData, body: Dispatcher.ResponseData['body'], closed: Promise<boolean>,
  rejectRead?: (error: unknown) => never): Readonly<OriginalResponse> {
  // Do not copy the body through Response()/BodyReadable.body/toWeb/text/json.
  const headers = originalHeadersView(response.headers);
  let iterator: AsyncIterator<unknown> | undefined;
  let reader: Readonly<OriginalReader> | undefined;
  let reading: Promise<IteratorResult<unknown>> | undefined;
  const cancel = async () => {
    body.destroy();
    if (await closed !== true) throw issue('UndiciOriginalBodyCleanupPending');
  };
  const stream = Object.freeze({getReader() {
    if (reader !== undefined) throw issue('UndiciOriginalBodyLocked');
    iterator ??= body[Symbol.asyncIterator]();
    const originalReader: Readonly<OriginalReader> = Object.freeze({read() {
      if (reader !== originalReader) throw issue('UndiciOriginalReaderReleased');
      if (reading !== undefined) throw issue('UndiciOriginalReadPending');
      const pull = iterator!.next() as Promise<IteratorResult<unknown>>;
      reading = (rejectRead === undefined ? pull : pull.catch(rejectRead)).finally(() => { reading = undefined; });
      return reading;
    }, cancel, releaseLock() {
      if (reader !== originalReader) throw issue('UndiciOriginalReaderReleased');
      if (reading !== undefined) throw issue('UndiciOriginalReadPending');
      reader = undefined;
    }});
    reader = originalReader;
    return reader;
  }, cancel});
  return Object.freeze({status: response.statusCode, headers, body: stream});
}
