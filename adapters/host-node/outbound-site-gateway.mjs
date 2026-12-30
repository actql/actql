import {createHash, X509Certificate} from 'node:crypto';
import {createServer} from 'node:https';
import {bindDirectTransferHttps} from '../site-node/https-direct-transfer.mjs';
import {projectRemoteDispatchResponse} from './remote-site-client.mjs';

const fail = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const text = value => typeof value === 'string' && value.length > 0;

async function readBoundedBytes(request, maxBytes) {
  const announced = request.headers['content-length'];
  if (announced !== undefined &&
      (!/^(0|[1-9][0-9]*)$/.test(announced) ||
      Number(announced) > maxBytes)) {
    fail('RemoteControlBodyTooLarge');
  }
  const chunks = [];
  let length = 0;
  for await (const chunk of request) {
    length += chunk.byteLength;
    if (length > maxBytes) fail('RemoteControlBodyTooLarge');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, length);
}

async function readBounded(request, maxBytes) {
  return (await readBoundedBytes(request, maxBytes)).toString('utf8');
}

function replyJson(response, status, body) {
  const bytes = Buffer.from(JSON.stringify(body), 'utf8');
  response.writeHead(status, {
    'content-type': 'application/json',
    'content-length': String(bytes.byteLength),
    'cache-control': 'no-store',
  });
  response.end(bytes);
}

function replyCanonical(response, body) {
  const bytes = Buffer.from(body, 'utf8');
  response.writeHead(200, {
    'content-type': 'application/json',
    'content-length': String(bytes.byteLength),
    'cache-control': 'no-store',
  });
  response.end(bytes);
}

const bindingKey = (siteKey, siteGeneration) =>
  `${siteKey.length}:${siteKey}:${siteGeneration}`;
function checkedBinding(value) {
  if (value === null || typeof value !== 'object' || !text(value.siteKey) ||
      !Number.isSafeInteger(value.siteGeneration) ||
      value.siteGeneration < 0) {
    fail('InvalidOutboundSiteBinding');
  }
  return Object.freeze({
    siteKey: value.siteKey,
    siteGeneration: value.siteGeneration,
  });
}

// Certificate parsing stays at the physical TLS boundary. The shared Host
// associates this fingerprint with the already adopted Site Journal binding.
export function outboundSiteCertificateFingerprint(certificate) {
  try {
    return new X509Certificate(certificate).fingerprint256;
  } catch {
    return '';
  }
}

async function listenSiteSocket(server, host, port) {
  server.on('clientError', (_error, socket) => socket.destroy());
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(port, host, () => {
      server.off('error', reject);
      resolve();
    });
  });
  const address = server.address();
  if (address === null || typeof address === 'string') {
    server.close();
    fail('OutboundSiteGatewayAddressUnavailable');
  }
  return address.port;
}

function closeSiteSocket(server) {
  return new Promise((resolve, reject) => server.close(error => {
    if (error) reject(error);
    else resolve();
  }));
}

function siteHeader(request, name) {
  const value = request.headers[name];
  return typeof value === 'string' ? value : '';
}

async function listenAdoptedDirectReturn(material, borrowBody) {
  const {output} = material;
  const location = new URL(output.origin);
  if (location.protocol !== 'https:' || location.username || location.password ||
      location.pathname !== '/' || location.search || location.hash) {
    fail('InvalidOutboundSiteBinding');
  }
  const peer = material.peers.find(candidate => candidate.site_key === output.source_site_key &&
    candidate.site_generation === output.source_site_generation);
  if (peer === undefined) fail('InvalidOutboundSiteBinding');
  const hostname = location.hostname.startsWith('[')
    ? location.hostname.slice(1, -1) : location.hostname;
  let closed = false;
  let closing;
  const server = createServer({
    key: material.key, cert: material.cert, ca: material.ca,
    requestCert: true, rejectUnauthorized: true, minVersion: 'TLSv1.3',
  }, async (request, response) => {
    try {
      const certificate = request.socket.getPeerCertificate();
      if (!request.socket.authorized || certificate.fingerprint256 !== peer.fingerprint) {
        replyJson(response, 404, {error: 'not_found'});
        return;
      }
      const loan = borrowBody(peer, request.method ?? '', request.url ?? '',
        siteHeader(request, 'actql-transfer-cid'), siteHeader(request, 'actql-manifest-cid'),
        siteHeader(request, 'actql-transfer-observe-material') === '1');
      if (loan.$tag === 0) {
        replyJson(response, loan._0, {error: 'not_found'});
        return;
      }
      const {exact_bytes, receive} = loan._0;
      if (!Number.isSafeInteger(exact_bytes) || exact_bytes < 0 || exact_bytes > 2147483647) {
        fail('RemoteControlBodyTooLarge');
      }
      const body = await readBoundedBytes(request, exact_bytes);
      const reply = receive(body);
      response.writeHead(reply.status, {
        'content-type': 'application/json',
        'content-length': String(reply.body.byteLength),
        'cache-control': 'no-store',
      });
      response.end(reply.body);
    } catch (error) {
      if (response.headersSent || response.destroyed) response.destroy(error);
      else if (error?.code === 'RemoteControlBodyTooLarge') {
        replyJson(response, 409, {error: 'transfer_rejected'});
      } else {
        replyJson(response, 503, {error: 'transfer_unavailable'});
      }
    }
  });
  server.once('close', () => { closed = true; });
  await listenSiteSocket(server, hostname, Number(location.port || '443'));
  return Object.freeze({
    async close() {
      if (closed) return true;
      closing ??= closeSiteSocket(server);
      try {
        await closing;
        return closed;
      } finally {
        closing = undefined;
      }
    },
  });
}

// The common Host lends the admitted credentials and keeps the close port.
// The physical factory retains its own partial acquisition on refusal.
export async function initializeAdoptedPlacedFileSite(abi, original, operations, physical, openBundleJournal) {
  let gateway;
  let owner;
  let directReturn;
  let transportOpen = false;
  let constructionFailure;
  const construct = async material => {
    const transportOperations = typeof operations === 'function' ? await operations() : operations;
    gateway = await startAdoptedHttpsOutboundSiteGateway(material, transportOperations);
    owner = physical;
    const input = material.input;
    const exchangeInput = input === undefined ? undefined : bindDirectTransferHttps({
      origin: input.origin, key: input.key, cert: input.cert, ca: input.ca,
      peerFingerprint: input.peer_fingerprint,
    });
    const ports = await owner.prepare(gateway, material.output);
    if (material.output.route === 'direct') {
      directReturn = await listenAdoptedDirectReturn(material, (peer, ...request) =>
        gateway.borrowDirectReturnBody(peer.site_key, peer.site_generation, request,
          (...facts) => abi.clientBorrowPlacedDirectBody(...facts)));
    }
    const transport = bindPlacedFileGatewayDelivery(gateway, (...facts) =>
      abi.clientInstalledFileRetainedConsumerCurrentQuery(...facts));
    const admissionGateway = gateway;
    transportOpen = true;
    return {
      transport: {...transport, sealStoredOutput: ports.sealStoredOutput,
        isOpen: () => transportOpen,
        observeSiteAdmission(siteKey, siteGeneration, requestCid, envelope, timeoutMilliseconds, admit) {
          return admissionGateway.observeSiteAdmission({
            siteKey, siteGeneration, requestCid, envelope, timeoutMilliseconds, admit,
          });
        }}, exchangeInput};
  };
  const result = await abi.clientInitializeInstalledFileSite(original,
    outboundSiteCertificateFingerprint,
    material => construct(material).catch(cause => {
      constructionFailure = {cause};
      throw cause;
    }),
    async () => {
      transportOpen = false;
      if (owner !== undefined) {
        if (await owner.close() !== true) return false;
        owner = undefined;
      }
      if (directReturn !== undefined) {
        if (await directReturn.close() !== true) return false;
        directReturn = undefined;
      }
      if (gateway !== undefined) {
        if (await gateway.close() !== true) return false;
        gateway = undefined;
      }
      return true;
    }, openBundleJournal);
  if (constructionFailure !== undefined) throw constructionFailure.cause;
  return placedFileReply(result);
}

// Convert the installed Work's ABI replies at the physical boundary.
const placedFileReply = reply => {
  if (reply.$tag === 0) throw reply._0;
  return reply._0;
};

// Both placed Work and Coordinator observations borrow the same physical
// exchange. The output owner supplies the exact poll and report readers.
export function exchangeGatewayOutput(gateway, {
  kind, dispatch, signal, intent, subject, maxChunks, maxManifestBytes,
  maxReferencedBytes, payloadRequest, transferRequest, receiveOriginal,
  directDelivery, envelope, observeOnly = false,
}) {
  if (signal?.aborted) return Promise.reject(signal.reason);
  return gateway.exchange({dispatch, signal}, control => {
    const plan = kind === 'plan';
    if (dispatch === undefined || intent === undefined ||
        ((receiveOriginal !== undefined || envelope !== undefined) &&
          (receiveOriginal === undefined || !text(envelope))) ||
        (plan ? typeof control.pollOutputPlanJson !== 'function' ||
          typeof control.admitPollOutputPlan !== 'function' ||
          typeof control.admitOutputPlan !== 'function' ||
          typeof control.outputPlanPayloadRequest !== 'function' ||
          typeof control.outputPlanTransferRequest !== 'function' ||
          typeof control.managedOutputSubjectIdentity !== 'function' ||
          subject === undefined || !Number.isSafeInteger(maxChunks) || maxChunks < 1 ||
          !Number.isSafeInteger(maxManifestBytes) || maxManifestBytes < 1 ||
          typeof maxReferencedBytes !== 'bigint' || maxReferencedBytes < 0n :
          kind !== 'output' || typeof observeOnly !== 'boolean' ||
            ((directDelivery !== undefined || observeOnly) && receiveOriginal === undefined) ||
            payloadRequest === undefined || transferRequest === undefined)) {
      fail(plan ? 'InvalidOutboundOutputPlan' : 'InvalidOutboundOutput');
    }
    const wire = envelope ?? (plan ? control.pollOutputPlanJson(dispatch, intent)
      : control.pollOutputJson(dispatch, intent));
    let output;
    const prepare = () => {
      output = plan ? control.admitPollOutputPlan(wire) : control.admitPollOutput(wire);
      if (receiveOriginal !== undefined &&
          control.identity(control.pollOutputRequest(output)) !== control.identity(dispatch)) {
        fail('OutboundOutputDispatchMismatch');
      }
      return wire;
    };
    if (plan) {
      return {kind, prepare, receiveOriginalOutput: receiveOriginal,
        envelope: wire, subject: control.managedOutputSubjectIdentity(subject),
        limits: {maxChunks, maxManifestBytes, maxReferencedBytes},
        admit(body) {
          const plan = control.admitOutputPlan(body, output, subject, maxChunks, maxManifestBytes, maxReferencedBytes);
          return async (observation, receiver) => {
            const originalObservation = await receiver?.(observation);
            return {answer: Object.freeze({
              ...(originalObservation === undefined ? {} : {originalObservation}), plan, planWire: body,
              payloadRequest: control.outputPlanPayloadRequest(plan),
              transferRequest: control.outputPlanTransferRequest(plan),
            })};
          };
        },
      };
    }
    const [payload, transfer] = control.outputExpectedIdentity(payloadRequest, transferRequest);
    return {kind, prepare, receiveOriginalOutput: receiveOriginal,
      directDelivery, envelope: wire, observeOnly, subject: payload, transfer,
      admit(body) {
        const result = control.admitOutputResult(body, output, payloadRequest, transferRequest);
        return async (observation, receiver) => {
          const projection = control.outputResultProjection(result, transferRequest);
          if (receiver === undefined) fail('RemoteCoordinatorOutputDurableReceiverMissing');
          const receipt = await receiver(observation);
          if (typeof receipt?.outputAckWire !== 'string' ||
              control.admitOutputReportReply(receipt.outputAckWire, result) !== true) {
            fail('RemoteCoordinatorOutputAcceptanceUnconfirmed');
          }
          return {ack: receipt.outputAckWire, answer: Object.freeze({
            ...(receipt.originalObservation === undefined ? {} : {originalObservation: receipt.originalObservation}),
            result, resultWire: body, resultCid: projection[0], payloadRequestCid: projection[1],
            payloadDigest: projection[2], transferRequestCid: projection[3], transferRevision: Number(projection[4]),
          })};
        };
      },
    };
  });
}

export function bindPlacedFileGatewayDelivery(gateway, borrowCurrent) {
  const observations = (receive, current) => ({
    receiveOriginalObservation: ({binding, response}) =>
      placedFileReply(receive(binding.siteKey, binding.siteGeneration, response)),
    readRetainedConsumerCurrent: async ({binding, consumerCid, queryId}, signal) =>
      placedFileReply(await borrowCurrent(current, consumerCid,
        binding.siteKey, binding.siteGeneration, queryId, signal)),
  });
  return Object.freeze({
    async planOutput(poll, signal) {
      const reply = await exchangeGatewayOutput(gateway, {kind: 'plan',
        dispatch: poll.dispatch, intent: poll.intent, subject: poll.subject,
        envelope: poll.envelope,
        maxChunks: poll.max_chunks, maxManifestBytes: poll.max_manifest_bytes,
        maxReferencedBytes: poll.max_referenced_bytes, signal,
        receiveOriginal: ({body}) => placedFileReply(poll.admit(body)),
      });
      return reply.originalObservation;
    },
    async reportOutput(poll, signal) {
      const reply = await exchangeGatewayOutput(gateway, {kind: 'output',
        dispatch: poll.dispatch, intent: poll.intent, payloadRequest: poll.payload_request,
        transferRequest: poll.transfer_request, envelope: poll.envelope,
        observeOnly: poll.observe_only, directDelivery: poll.direct ? poll.delivery : undefined,
        signal, receiveOriginal: ({body}) => {
          const originalObservation = placedFileReply(poll.admit(body));
          return {outputAckWire: originalObservation.wire, originalObservation};
        },
      });
      return reply.originalObservation;
    },
    async send(dispatchEnvelope, receive, current, signal) {
      const reply = await gateway.dispatch({dispatchEnvelope, signal,
        ...observations(receive, current)});
      return reply.originalObservation;
    },
    async observe(dispatch, receive, current, signal) {
      const reply = await gateway.query({dispatch, signal, ...observations(receive, current)});
      return reply.originalObservation;
    },
    prepareCleanup(dispatch, release, receive, confirmed) {
      const offer = release ? gateway.release : gateway.cancel;
      const receiveOriginalObservation = ({binding, response}) => {
        const original = placedFileReply(receive(binding.siteKey, binding.siteGeneration, response));
        const check = () => confirmed(original);
        return release ? {canRetireReleaseDelivery: check} : {canRetireCancellationDelivery: check};
      };
      return async (signal, alreadyRetired = false) => {
        gateway.returnRetainedConsumer(dispatch);
        if (alreadyRetired) return true;
        await offer({dispatch, signal, receiveOriginalObservation});
        return true;
      };
    },
  });
}

// An installed durable receiver returns an owner-backed synchronous
// canRetireCancellationDelivery() projection for Cancel. Missing confirmation
// retains the waiter. Without a receiver this is only a transport gateway.
export async function startAdoptedHttpsOutboundSiteGateway(material, {
  host = '127.0.0.1',
  port = 0,
  control,
  receiveObservation,
  maxRequestBytes = 65_536,
  maxPendingDispatches = 1024,
  idlePollMilliseconds = 1000,
} = {}) {
  // The original Host Read supplies the mTLS material and peer bindings.
  // A physical listen override cannot replace its adopted address.
  const {key, cert, ca, peers} = material;
  host = material.host ?? host;
  port = material.port ?? port;
  if (!text(host) || !Number.isSafeInteger(port) || port < 0 ||
      key === undefined || cert === undefined || ca === undefined ||
      !Array.isArray(peers) || peers.length === 0 ||
      control === null || typeof control !== 'object' ||
      typeof control.identity !== 'function' ||
      typeof control.journalKey !== 'function' ||
      typeof control.prepareInputBinding !== 'function' ||
      typeof control.pollJson !== 'function' ||
      typeof control.pollOutputJson !== 'function' ||
      typeof control.pollQueryJson !== 'function' ||
      typeof control.pollCancelJson !== 'function' ||
      typeof control.pollReleaseJson !== 'function' ||
      typeof control.admitPollOutput !== 'function' ||
      typeof control.admitOutputResult !== 'function' ||
      typeof control.outputResultProjection !== 'function' ||
      typeof control.outputExpectedIdentity !== 'function' ||
      typeof control.gatewayRetainedReceipts !== 'function' ||
      typeof control.gatewayQueue !== 'function' ||
      typeof control.gatewayOffer !== 'function' ||
      typeof control.gatewayPoll !== 'function' ||
      typeof control.gatewayReply !== 'function' ||
      typeof control.gatewayDelivery !== 'function' ||
      typeof control.gatewayReplayAck !== 'function' ||
      (receiveObservation !== undefined && typeof receiveObservation !== 'function') ||
      !Number.isSafeInteger(maxRequestBytes) || maxRequestBytes <= 0 ||
      !Number.isSafeInteger(maxPendingDispatches) ||
      maxPendingDispatches <= 0 ||
      !Number.isSafeInteger(idlePollMilliseconds) ||
      idlePollMilliseconds < 1 || idlePollMilliseconds > 60_000) {
    fail('InvalidOutboundSiteGatewayConfiguration');
  }
  const bindings = new Map();
  const fingerprints = new Map();
  for (const {fingerprint, site_key: siteKey, site_generation: siteGeneration} of peers) {
    if (!text(fingerprint)) fail('InvalidOutboundSiteBinding');
    const binding = checkedBinding({siteKey, siteGeneration});
    const key = bindingKey(siteKey, siteGeneration);
    if (bindings.has(key) || fingerprints.has(fingerprint)) fail('DuplicateOutboundSiteBinding');
    bindings.set(key, binding);
    fingerprints.set(fingerprint, binding);
  }
  const queue = control.gatewayQueue(maxPendingDispatches, undefined, receiveObservation);
  const borrowReceipt = control.gatewayRetainedReceipts();
  const pollWaiters = new Map();
  const currentReads = new AbortController();
  let admissionClosed = false;
  let listenerClosed = false;
  let closeInFlight;

  const exactBinding = dispatch => {
    const parts = control.journalKey(dispatch);
    const key = bindingKey(parts[1], Number(parts[2]));
    const binding = bindings.get(key);
    if (binding === undefined) fail('OutboundSiteBindingUnavailable');
    return binding;
  };
  const wakePolls = binding => {
    const key = bindingKey(binding.siteKey, binding.siteGeneration);
    const waiters = pollWaiters.get(key);
    if (waiters === undefined) return;
    pollWaiters.delete(key);
    for (const finish of waiters) finish();
  };
  const waitForPoll = binding => new Promise(resolve => {
    const key = bindingKey(binding.siteKey, binding.siteGeneration);
    let waiters = pollWaiters.get(key);
    if (waiters === undefined) {
      waiters = new Set();
      pollWaiters.set(key, waiters);
    }
    let timer;
    const finish = () => {
      clearTimeout(timer);
      waiters.delete(finish);
      if (waiters.size === 0 && pollWaiters.get(key) === waiters) {
        pollWaiters.delete(key);
      }
      resolve();
    };
    waiters.add(finish);
    timer = setTimeout(finish, idlePollMilliseconds);
  });
  // Only physical callbacks live here. Common holds each offer until its
  // original waiter, receiver or cleanup owner returns the same handle.
  const settle = (entry, operation, value) => {
    control.gatewayDetach(queue, entry, false);
    for (const waiter of entry.waiters) {
      if (waiter.abort !== undefined) waiter.signal.removeEventListener('abort', waiter.abort);
      waiter[operation](value);
    }
    entry.waiters.clear();
  };
  const rejectWith = code => entry => settle(entry, 'reject', Object.assign(new Error(code), {code}));
  const waitFor = (operation, dispatch, signal, {
    inputBindingBody, dispatchEnvelope, receiveOriginalObservation, readRetainedConsumerCurrent,
    receiveOriginalOutput, directDelivery, observeOnly, envelope, subject, transfer, limits, admission, admit, prepare,
  } = {}) => {
    if (signal?.aborted) return Promise.reject(signal.reason);
    if (receiveOriginalOutput !== undefined && typeof receiveOriginalOutput !== 'function') {
      fail('InvalidOutboundOutputReceiver');
    }
    if (receiveOriginalObservation !== undefined && typeof receiveOriginalObservation !== 'function') {
      fail('InvalidOutboundObservationReceiver');
    }
    if (readRetainedConsumerCurrent !== undefined &&
        (typeof readRetainedConsumerCurrent !== 'function' || receiveOriginalObservation === undefined)) {
      fail('InvalidOutboundRetainedInputReceiver');
    }
    const binding = exactBinding(dispatch);
    const work = {dispatch, directDelivery, admit, waiters: new Set()};
    let entry;
    const refusal = control.gatewayOffer(queue, operation, dispatch, binding, work,
      receiveOriginalObservation ?? receiveOriginalOutput,
      directDelivery, readRetainedConsumerCurrent, admission, inputBindingBody ?? '',
      dispatchEnvelope ?? envelope ?? '', subject ?? '',
      transfer ?? '', limits?.maxChunks ?? 0,
      limits?.maxManifestBytes ?? 0, limits?.maxReferencedBytes ?? 0n, observeOnly === true,
      () => {
        if (prepare !== undefined) return prepare();
        switch (operation) {
          case 'query': return control.pollQueryJson(dispatch);
          case 'cancel': return control.pollCancelJson(dispatch);
          case 'release': return control.pollReleaseJson(dispatch);
          default: return control.pollJson(dispatch, control.prepareInputBinding(inputBindingBody));
        }
      }, accepted => { entry = accepted; }, rejectWith('RemoteDispatchCancellationStarted'));
    if (refusal) fail(refusal);
    if (entry === work) wakePolls(binding);
    return new Promise((resolve, reject) => {
      const waiter = {resolve, reject, signal, abort: undefined};
      if (signal !== undefined) {
        waiter.abort = () => {
          entry.waiters.delete(waiter);
          if (entry.waiters.size === 0) control.gatewayDetach(queue, entry, true);
          reject(signal.reason);
        };
        signal.addEventListener('abort', waiter.abort, {once: true});
      }
      entry.waiters.add(waiter);
    });
  };
  const endpoint = (binding, suffix) =>
    `/v1/sites/${encodeURIComponent(binding.siteKey)}/generations/` +
    `${binding.siteGeneration}/outbound/${suffix}`;
  const pollEnvelope = binding => control.gatewayPoll(queue, binding);
  const lendRetainedCurrent = async (request, response, binding) => {
    const consumerCid = request.headers['actql-dispatch-cid'];
    const queryId = request.headers['actql-retained-current-query'];
    if (typeof consumerCid !== 'string' || typeof queryId !== 'string') {
      replyJson(response, 404, {error: 'not_found'});
      return;
    }
    let loan;
    control.gatewayCurrent(queue, binding, consumerCid, (read, current) => { loan = {read, current}; });
    if (loan == null) {
      replyJson(response, 404, {error: 'not_found'});
      return;
    }
    const abort = new AbortController();
    const signal = AbortSignal.any([abort.signal, currentReads.signal]);
    const close = () => abort.abort();
    response.once('close', close);
    try {
      signal.throwIfAborted();
      // A status waiter may leave during the Read. Only the original Work
      // can lend it, and returning that Work also retires an in-flight answer.
      const answer = await loan.read({binding, consumerCid, queryId}, signal);
      signal.throwIfAborted();
      if (answer === undefined || !loan.current()) {
        replyJson(response, 404, {error: 'not_found'});
        return;
      }
      replyJson(response, 200, answer);
    } catch {
      if (!abort.signal.aborted) replyJson(response, 503, {error: 'current_unavailable'});
    } finally {
      response.removeListener('close', close);
    }
  };

  const server = createServer({
    key,
    cert,
    ca,
    requestCert: true,
    rejectUnauthorized: true,
    minVersion: 'TLSv1.3',
  }, async (request, response) => {
    let observationAdmissionAttempted = false;
    try {
      const binding = request.socket.authorized
        ? fingerprints.get(request.socket.getPeerCertificate().fingerprint256) : undefined;
      if (binding === undefined) {
        replyJson(response, 404, {error: 'not_found'});
        return;
      }
      const poll = endpoint(binding, 'poll');
      const observation = endpoint(binding, 'observations');
      const retainedCurrent = endpoint(binding, 'retained-consumer-current');
      if (request.method !== 'POST' ||
          (request.url !== poll && request.url !== observation && request.url !== retainedCurrent) ||
          request.headers['content-type'] !== 'application/json') {
        replyJson(response, 404, {error: 'not_found'});
        return;
      }
      const body = await readBounded(request, maxRequestBytes);
      if (request.url === retainedCurrent) {
        if (body !== '{}') {
          replyJson(response, 404, {error: 'not_found'});
          return;
        }
        await lendRetainedCurrent(request, response, binding);
        return;
      }
      if (request.url === poll) {
        if (body !== '{}') {
          replyJson(response, 400, {error: 'invalid_request'});
          return;
        }
        let envelope = pollEnvelope(binding);
        if (envelope === undefined && !admissionClosed) {
          await waitForPoll(binding);
          envelope = pollEnvelope(binding);
        }
        if (envelope === undefined) {
          response.writeHead(204, {'cache-control': 'no-store'});
          response.end();
          return;
        }
        replyCanonical(response, envelope);
        return;
      }
      const admissionCid = request.headers['actql-site-admission-request'];
      if (admissionCid !== undefined) {
        const entry = typeof admissionCid === 'string'
          ? control.gatewayGetAdmission(queue, binding, admissionCid, undefined) : undefined;
        if (entry == null) {
          replyJson(response, 404, {error: 'not_found'});
          return;
        }
        let accepted = false;
        try {
          accepted = !entry.signal.aborted && entry.admit(body) === true;
        } catch {}
        settle(entry, 'resolve', accepted);
        replyJson(response, 200, {accepted: true});
        return;
      }
      let admitted;
      let saved;
      const next = control.gatewayReply(queue, binding, body, entry => {
        try {
          admitted = entry.admit(body, () => saved ??= Object.freeze({wire: body,
            cid: `sha256:${createHash('sha256').update(body).digest('hex')}`}),
            cid => borrowReceipt(bindingKey(binding.siteKey, binding.siteGeneration), cid));
          return true;
        } catch { return false; }
      });
      const matched = next.work;
      if (next.action === 'report') {
        // The selected Work must confirm custody before the HTTP ACK. A
        // failed write returns the loan but keeps the same report pending.
        observationAdmissionAttempted = true;
        const {answer, ack} = await admitted(Object.freeze({body, binding}), next.receiver);
        settle(matched, 'resolve', answer);
        if (ack === undefined) replyJson(response, 200, {accepted: true});
        else replyCanonical(response, ack);
        return;
      }
      if (next.action === 'not_seen') {
        const error = Object.assign(new Error('RemoteDispatchNotSeen'),
          {code: 'RemoteDispatchNotSeen', notSeenBody: body});
        settle(matched, 'reject', error);
        replyJson(response, 200, {accepted: true});
        return;
      }
      if (next.action === 'unmatched') {
        replyJson(response, 404, {error: 'not_found'});
        return;
      }
      if (next.action === 'replay') {
        observationAdmissionAttempted = true;
        const receipt = await next.receiver(Object.freeze({body, binding}));
        const ack = receipt?.outputAckWire;
        switch (control.gatewayReplayAck(body, ack)) {
          case 'output': return replyCanonical(response, ack);
          case 'confirm': return replyJson(response, 200, {accepted: true});
          default: fail('RemoteCoordinatorOutputAcceptanceUnconfirmed');
        }
      }
      admitted = next.response;
      const projected = projectRemoteDispatchResponse(
        control,
        matched.dispatch,
        admitted,
        {statusReply: next.statusReply},
      );
      let cleanupReceipt;
      if (next.receiver !== undefined) {
        observationAdmissionAttempted = true;
        cleanupReceipt = await next.receiver(Object.freeze({
          body, binding, ...(next.original ? {response: admitted} : {}),
        }));
      }
      const delivery = control.gatewayDelivery(queue, matched, next.operation, admitted, next.receiver !== undefined,
        method => typeof cleanupReceipt?.[method] === 'function' && cleanupReceipt[method]() === true);
      if (delivery === 'complete') {
        settle(matched, 'resolve', Object.freeze({...projected, response: admitted,
          ...(next.original ? {originalObservation: cleanupReceipt} : {})}));
      }
      replyJson(response, 200, {accepted: true});
    } catch (error) {
      if (!response.headersSent) {
        if (error?.code === 'RemoteDispatchIntentMissing') {
          replyJson(response, 404, {error: 'not_found'});
        } else if (error?.code === 'RemoteCoordinatorObservationRejected' ||
            error?.code === 'RemoteCoordinatorObservationScopeMismatch') {
          replyJson(response, 409, {error: error.code, issue: error.issueCode});
        } else if (observationAdmissionAttempted) {
          replyJson(response, 503, {error: 'OutboundObservationRetry'});
        } else {
          replyJson(response, 400, {error: 'invalid_request'});
        }
      } else {
        response.destroy(error);
      }
    }
  });
  server.once('close', () => { listenerClosed = true; });
  const listeningPort = await listenSiteSocket(server, host, port);
  return Object.freeze({
    origin: `https://${host}:${listeningPort}`,
    port: listeningPort,
    observeSiteAdmission({siteKey, siteGeneration, requestCid, envelope, admit,
      timeoutMilliseconds, signal} = {}) {
      const binding = bindings.get(bindingKey(siteKey, siteGeneration));
      if (admissionClosed || binding === undefined ||
          !text(requestCid) || !text(envelope) || typeof admit !== 'function' ||
          !Number.isInteger(timeoutMilliseconds) ||
          timeoutMilliseconds < 1 || timeoutMilliseconds > 2_147_483_647 ||
          signal?.aborted) {
        return Promise.resolve(false);
      }
      const deadline = AbortSignal.timeout(timeoutMilliseconds);
      const waiting = signal === undefined ? deadline : AbortSignal.any([signal, deadline]);
      return new Promise(resolve => {
        const entry = {admit, signal: waiting, waiters: new Set()};
        if (!control.gatewayAdmission(queue, binding, entry, requestCid, envelope, undefined)) {
          resolve(false);
          return;
        }
        const abort = () => settle(entry, 'resolve', false);
        entry.waiters.add({signal: waiting, abort, resolve, reject: () => resolve(false)});
        waiting.addEventListener('abort', abort, {once: true});
        wakePolls(binding);
      });
    },
    dispatch({dispatch, inputBindingBody, dispatchEnvelope, receiveOriginalObservation,
      readRetainedConsumerCurrent, signal} = {}) {
      if (signal?.aborted) return Promise.reject(signal.reason);
      if (dispatchEnvelope !== undefined) {
        if (typeof dispatchEnvelope !== 'string') fail('InvalidOutboundDispatch');
        const original = control.admitPollDispatch(dispatchEnvelope);
        const originalRequest = control.pollDispatchRequest(original);
        const originalBinding = control.pollDispatchBindingBody(original);
        const identity = control.identity(originalRequest);
        if ((dispatch !== undefined && control.identity(dispatch) !== identity) ||
            (inputBindingBody !== undefined && inputBindingBody !== originalBinding)) {
          fail('InvalidOutboundDispatch');
        }
        dispatch = originalRequest;
        inputBindingBody = originalBinding;
      }
      if (dispatch === undefined || typeof inputBindingBody !== 'string') {
        fail('InvalidOutboundDispatch');
      }
      return waitFor('dispatch', dispatch, signal,
        {inputBindingBody, dispatchEnvelope, receiveOriginalObservation, readRetainedConsumerCurrent});
    },
    exchange({dispatch, signal}, bind) {
      const work = bind(control);
      return waitFor(work.kind, dispatch, signal, work);
    },
    query({dispatch, receiveOriginalObservation, readRetainedConsumerCurrent, signal} = {}) {
      if (dispatch === undefined) fail('InvalidOutboundDispatch');
      return waitFor('query', dispatch, signal,
        {receiveOriginalObservation, readRetainedConsumerCurrent});
    },
    release({dispatch, receiveOriginalObservation, signal} = {}) {
      if (dispatch === undefined) fail('InvalidOutboundDispatch');
      return waitFor('release', dispatch, signal, {receiveOriginalObservation});
    },
    cancel({dispatch, receiveOriginalObservation, signal} = {}) {
      if (dispatch === undefined) fail('InvalidOutboundDispatch');
      return waitFor('cancel', dispatch, signal, {receiveOriginalObservation});
    },
    returnRetainedConsumer(dispatch) {
      control.gatewayReturn(queue, dispatch);
    },
    withdraw({dispatch} = {}) {
      if (dispatch === undefined) fail('InvalidOutboundDispatch');
      return control.gatewayWithdraw(queue, dispatch, rejectWith('RemoteDispatchWithdrawn'));
    },
    borrowDirectReturnBody(siteKey, generation, request, lend) {
      const binding = bindings.get(bindingKey(siteKey, generation));
      if (binding === undefined) return {$tag: 0, _0: 404};
      let original;
      const status = control.gatewayDirect(queue, binding, (entry, transfer, observationOnly, current) => {
        const loan = lend(entry.directDelivery, transfer, siteKey, generation, ...request, observationOnly);
        if (loan.$tag !== 1) return false;
        original = {
          exact_bytes: loan._0.exact_bytes,
          receive(body) {
            if (!current()) return {status: 404, body: Buffer.from('{"error":"not_found"}')};
            return loan._0.receive(body);
          },
        };
        return true;
      });
      return status === 200 ? {$tag: 1, _0: original} : {$tag: 0, _0: status};
    },
    pending() {
      return control.gatewaySize(queue);
    },
    async close() {
      if (listenerClosed && admissionClosed) return false;
      admissionClosed = true;
      // These HTTP responses otherwise wait for the producer while the
      // physical listener waits for the same responses to finish.
      currentReads.abort();
      control.gatewayClose(queue);
      for (const binding of bindings.values()) wakePolls(binding);
      if (closeInFlight !== undefined) return await closeInFlight;
      const attempt = (async () => {
        if (!listenerClosed) {
          await closeSiteSocket(server);
          listenerClosed = true;
        }
        control.gatewayDrain(queue, rejectWith('OutboundSiteGatewayClosed'));
        return true;
      })();
      closeInFlight = attempt;
      try {
        return await attempt;
      } finally {
        if (closeInFlight === attempt) closeInFlight = undefined;
      }
    },
  });
}
