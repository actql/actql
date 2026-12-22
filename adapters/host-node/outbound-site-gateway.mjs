import {createHash, X509Certificate} from 'node:crypto';
import {createServer} from 'node:https';
import {bindDirectTransferHttps} from '../site-node/https-direct-transfer.mjs';
import {projectRemoteDispatchResponse} from './remote-site-client.mjs';

const fail = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const text = value => typeof value === 'string' && value.length > 0;
const genericResponseOperations = new Set(['dispatch', 'query', 'cancel', 'release']);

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
const retainedPollKey = (operation, identity, envelope) =>
  `${operation}:${identity}:${createHash('sha256').update(envelope).digest('hex')}`;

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

// The admitted projection is returned after the original Host Read. Its peer
// bindings are already checked; the adapter only converts TLS server inputs.
export function startAdoptedHttpsOutboundSiteGateway(material, operations) {
  return startHttpsOutboundSiteGateway({
    ...operations,
    host: material.host ?? operations.host,
    port: material.port ?? operations.port,
    key: material.key,
    cert: material.cert,
    ca: material.ca,
    siteAuthorities: new Map(material.peers.map(peer => [
      peer.fingerprint,
      {siteKey: peer.site_key, siteGeneration: peer.site_generation},
    ])),
    bearerAuthorities: new Map(),
    prepareRetainedConsumerCurrent: undefined,
  });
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
      const reply = await gateway.plan({
        dispatch: poll.dispatch, intent: poll.intent, subject: poll.subject,
        envelope: poll.envelope,
        maxChunks: poll.max_chunks, maxManifestBytes: poll.max_manifest_bytes,
        maxReferencedBytes: poll.max_referenced_bytes, signal,
        receiveOriginal: ({body}) => placedFileReply(poll.admit(body)),
      });
      return reply.originalObservation;
    },
    async reportOutput(poll, signal) {
      const reply = await gateway.output({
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
export async function startHttpsOutboundSiteGateway({
  host = '127.0.0.1',
  port = 0,
  key,
  cert,
  ca,
  siteAuthorities = new Map(),
  bearerAuthorities = new Map(),
  control,
  receiveObservation,
  retainedInput,
  receiveRetainedInput,
  prepareRetainedConsumerCurrent,
  maxRequestBytes = 65_536,
  maxPendingDispatches = 1024,
  idlePollMilliseconds = 1000,
} = {}) {
  if (!text(host) || !Number.isSafeInteger(port) || port < 0 ||
      key === undefined || cert === undefined || ca === undefined ||
      !(siteAuthorities instanceof Map) ||
      !(bearerAuthorities instanceof Map) ||
      siteAuthorities.size + bearerAuthorities.size === 0 ||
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
      typeof control.admitPollNotSeen !== 'function' ||
      typeof control.admitResponseJson !== 'function' ||
      (receiveObservation !== undefined && typeof receiveObservation !== 'function') ||
      (retainedInput !== undefined &&
        (retainedInput === null || typeof retainedInput !== 'object' ||
          ['retainedInputIntentFacts', 'retainedInputPlanEnvelope',
            'admitRetainedInputPlan', 'retainedInputPlanFacts',
            'retainedInputTransferEnvelope', 'admitRetainedInputResult']
            .some(name => typeof retainedInput[name] !== 'function') ||
          typeof receiveRetainedInput !== 'function')) ||
      (prepareRetainedConsumerCurrent !== undefined &&
        (typeof prepareRetainedConsumerCurrent !== 'function' ||
          typeof receiveRetainedInput !== 'function')) ||
      !Number.isSafeInteger(maxRequestBytes) || maxRequestBytes <= 0 ||
      !Number.isSafeInteger(maxPendingDispatches) ||
      maxPendingDispatches <= 0 ||
      !Number.isSafeInteger(idlePollMilliseconds) ||
      idlePollMilliseconds < 1 || idlePollMilliseconds > 60_000) {
    fail('InvalidOutboundSiteGatewayConfiguration');
  }
  const bindings = new Map();
  const fingerprints = new Map();
  const certificateBindings = new Set();
  for (const [fingerprint, raw] of siteAuthorities) {
    if (!text(fingerprint)) fail('InvalidOutboundSiteBinding');
    const binding = checkedBinding(raw);
    const key = bindingKey(binding.siteKey, binding.siteGeneration);
    if (bindings.has(key)) fail('DuplicateOutboundSiteBinding');
    bindings.set(key, binding);
    fingerprints.set(fingerprint, binding);
    certificateBindings.add(binding);
  }
  // A Site may instead authenticate with a bearer credential; only the
  // SHA-256 of each accepted credential is held here.
  const bearers = new Map();
  for (const [digest, raw] of bearerAuthorities) {
    if (!/^[0-9a-f]{64}$/u.test(digest)) fail('InvalidOutboundSiteBinding');
    const binding = checkedBinding(raw);
    const key = bindingKey(binding.siteKey, binding.siteGeneration);
    if (bindings.has(key)) fail('DuplicateOutboundSiteBinding');
    bindings.set(key, binding);
    bearers.set(digest, binding);
  }
  const pending = new Map();
  // Dispatch envelopes that also carry run materials, by dispatch identity.
  const materialsEnvelopes = new Map();
  const retainedCurrentLoans = new Map();
  const pollWaiters = new Map();
  const currentReads = new AbortController();
  let sequence = 0;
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
  const entryFor = (
    dispatch,
    operation,
    delivery,
    outputIntent,
    payloadRequest,
    transferRequest,
    subject,
    planLimits,
    retained,
  ) => {
    const identity = control.identity(dispatch);
    const key = retained?.envelope !== undefined
      ? retainedPollKey(operation, identity, retained.envelope)
      : `${operation}:${identity}`;
    const inputBindingBody = delivery?.inputBindingBody;
    const suppliedEnvelope = delivery?.dispatchEnvelope;
    const receiveOriginalObservation = delivery?.receiveOriginalObservation;
    const receiveOriginalOutput = delivery?.receiveOriginalOutput;
    const directDelivery = delivery?.directDelivery;
    if (receiveOriginalOutput !== undefined && typeof receiveOriginalOutput !== 'function') {
      fail('InvalidOutboundOutputReceiver');
    }
    if (receiveOriginalObservation !== undefined &&
        typeof receiveOriginalObservation !== 'function') {
      fail('InvalidOutboundObservationReceiver');
    }
    const prepareWorkCurrent = delivery?.prepareRetainedConsumerCurrent;
    const readWorkCurrent = delivery?.readRetainedConsumerCurrent;
    if (prepareWorkCurrent !== undefined &&
        (typeof prepareWorkCurrent !== 'function' ||
          receiveOriginalObservation === undefined ||
          (receiveRetainedInput !== undefined && typeof receiveRetainedInput !== 'function'))) {
      fail('InvalidOutboundRetainedInputReceiver');
    }
    const savedEnvelope = operation === 'dispatch'
      ? materialsEnvelopes.get(identity)
      : undefined;
    const outputEnvelope = delivery?.outputEnvelope ?? (operation === 'output'
      ? control.pollOutputJson(dispatch, outputIntent)
      : operation === 'plan'
        ? control.pollOutputPlanJson(dispatch, outputIntent)
        : undefined);
    const outputExpected = operation === 'output'
      ? control.outputExpectedIdentity(payloadRequest, transferRequest)
      : undefined;
    const retainedEnvelope = retained?.envelope ?? (operation === 'retained-plan'
      ? retainedInput.retainedInputPlanEnvelope(retained.intent)
      : operation === 'retained-transfer'
        ? retainedInput.retainedInputTransferEnvelope(retained.plan)
        : undefined);
    let entry = pending.get(key);
    if (suppliedEnvelope !== undefined &&
        ((entry !== undefined && entry.envelope !== suppliedEnvelope) ||
          (savedEnvelope !== undefined && savedEnvelope !== suppliedEnvelope))) {
      fail('OutboundDispatchMaterialsCollision');
    }
    if (entry !== undefined) {
      if (entry.receiveOriginalObservation !== receiveOriginalObservation ||
          entry.receiveOriginalOutput !== receiveOriginalOutput ||
          entry.directDelivery !== directDelivery ||
          entry.prepareWorkCurrent !== prepareWorkCurrent ||
          entry.readWorkCurrent !== readWorkCurrent) {
        fail('OutboundObservationReceiverCollision');
      }
      if (retainedEnvelope !== undefined && (entry.envelope !== retainedEnvelope ||
          entry.retained.returnSaved !== retained.returnSaved ||
          entry.retained.admitOriginal !== retained.admitOriginal ||
          entry.retained.receiveOriginal !== retained.receiveOriginal)) {
        fail('OutboundRetainedInputBindingCollision');
      }
      if (operation === 'dispatch' &&
          entry.inputBindingBody !== inputBindingBody) {
        fail('OutboundDispatchBindingCollision');
      }
      if (operation === 'output' &&
          (entry.envelope !== outputEnvelope ||
          entry.outputExpected[0] !== outputExpected[0] ||
          entry.outputExpected[1] !== outputExpected[1])) {
        fail('OutboundOutputBindingCollision');
      }
      if (operation === 'plan' &&
          (entry.envelope !== outputEnvelope ||
          entry.subjectCid !== control.managedOutputSubjectIdentity(subject) ||
          entry.planLimits.maxChunks !== planLimits.maxChunks ||
          entry.planLimits.maxManifestBytes !== planLimits.maxManifestBytes ||
          entry.planLimits.maxReferencedBytes !==
            planLimits.maxReferencedBytes)) {
        fail('OutboundOutputPlanBindingCollision');
      }
      if (delivery?.observeOutputOnly) entry.observationOnly = true;
      return entry;
    }
    if (admissionClosed) fail('OutboundSiteGatewayClosed');
    if (pending.size >= maxPendingDispatches) {
      fail('OutboundSiteGatewayCapacityExceeded');
    }
    const siteBinding = exactBinding(dispatch);
    if ((receiveOriginalObservation !== undefined || receiveOriginalOutput !== undefined ||
        retained?.admitOriginal !== undefined) &&
        !Array.from(fingerprints.values()).includes(siteBinding)) {
      fail('OutboundSiteBindingUnavailable');
    }
    const originalEnvelope = suppliedEnvelope ?? savedEnvelope;
    const output = operation === 'output'
      ? control.admitPollOutput(outputEnvelope)
      : operation === 'plan'
        ? control.admitPollOutputPlan(outputEnvelope)
        : undefined;
    if (receiveOriginalOutput !== undefined &&
        control.identity(control.pollOutputRequest(output)) !== identity) {
      fail('OutboundOutputDispatchMismatch');
    }
    const inputBinding = operation === 'dispatch' && originalEnvelope === undefined
      ? control.prepareInputBinding(inputBindingBody)
      : undefined;
    entry = {
      binding: siteBinding,
      dispatch,
      identity,
      inputBindingBody,
      receiveOriginalObservation,
      receiveOriginalOutput,
      directDelivery,
      prepareWorkCurrent,
      readWorkCurrent,
      observationOnly: delivery?.observeOutputOnly === true,
      oneOffer: (operation === 'dispatch' && receiveOriginalObservation !== undefined) ||
        (operation === 'output' && receiveOriginalOutput !== undefined),
      offered: false,
      output,
      outputExpected,
      payloadRequest,
      transferRequest,
      subject,
      subjectCid: operation === 'plan'
        ? control.managedOutputSubjectIdentity(subject)
        : undefined,
      planLimits,
      retained,
      key,
      operation,
      acceptanceObserved: false,
      envelope: operation === 'query'
        ? control.pollQueryJson(dispatch)
        : operation === 'cancel'
          ? control.pollCancelJson(dispatch)
        : operation === 'release'
          ? control.pollReleaseJson(dispatch)
          : operation === 'output'
            ? outputEnvelope
          : operation === 'plan'
            ? outputEnvelope
          : retainedEnvelope !== undefined
            ? retainedEnvelope
          : originalEnvelope ??
            control.pollJson(dispatch, inputBinding),
      sequence: sequence++,
      waiters: new Set(),
    };
    if (readWorkCurrent !== undefined && !retainedCurrentLoans.has(identity)) {
      if (retainedCurrentLoans.size >= maxPendingDispatches) {
        fail('OutboundSiteGatewayCapacityExceeded');
      }
      retainedCurrentLoans.set(identity, {binding: siteBinding, read: readWorkCurrent});
    }
    if (suppliedEnvelope !== undefined) materialsEnvelopes.set(identity, suppliedEnvelope);
    pending.set(key, entry);
    wakePolls(siteBinding);
    return entry;
  };
  const waitFor = (
    dispatch,
    signal,
    operation,
    delivery,
    outputIntent,
    payloadRequest,
    transferRequest,
    subject,
    planLimits,
    retained,
  ) => {
    if (signal?.aborted) return Promise.reject(signal.reason);
    const entry = entryFor(
      dispatch,
      operation,
      delivery,
      outputIntent,
      payloadRequest,
      transferRequest,
      subject,
      planLimits,
      retained,
    );
    return new Promise((resolve, reject) => {
      const waiter = {resolve, reject, signal, abort: undefined};
      if (signal !== undefined) {
        waiter.abort = () => {
          entry.waiters.delete(waiter);
          // A Cancel or Release offer keeps its cleanup custody when a waiter leaves.
          if ((entry.operation === 'dispatch' || entry.retained?.discardWithoutWaiters ||
              (entry.operation === 'query' && entry.receiveOriginalObservation !== undefined) ||
              entry.receiveOriginalOutput !== undefined) &&
              entry.waiters.size === 0 &&
              pending.get(entry.key) === entry) {
            pending.delete(entry.key);
          }
          reject(signal.reason);
        };
        signal.addEventListener('abort', waiter.abort, {once: true});
      }
      entry.waiters.add(waiter);
    });
  };
  const settle = (entry, operation, value) => {
    if (pending.get(entry.key) === entry) pending.delete(entry.key);
    for (const waiter of entry.waiters) {
      if (waiter.abort !== undefined) {
        waiter.signal.removeEventListener('abort', waiter.abort);
      }
      waiter[operation](value);
    }
    entry.waiters.clear();
  };
  const endpoint = (binding, suffix) =>
    `/v1/sites/${encodeURIComponent(binding.siteKey)}/generations/` +
    `${binding.siteGeneration}/outbound/${suffix}`;
  const queryPreemptsDispatch = entry => entry.operation === 'dispatch' &&
    (pending.has(`query:${entry.identity}`) || pending.has(`cancel:${entry.identity}`));
  // These are transport waiters, not execution or redelivery permission.
  // An explicit query or cancellation of the same exact dispatch must not
  // sit behind its unresolved send (for example, after a lost acceptance).
  // Keep FIFO ordering for unrelated work and for release/output custody.
  const nextEntry = (binding, certificateBinding) => [...pending.values()]
    .filter(entry => entry.binding === binding && !queryPreemptsDispatch(entry) &&
      !entry.observationOnly && !(entry.oneOffer && entry.offered) &&
      (entry.operation !== 'site-admission' || certificateBinding === binding))
    .sort((left, right) => left.sequence - right.sequence)[0];

  const retainedConsumerWaiter = ({binding, consumerCid}) => {
    for (const operation of ['query', 'dispatch']) {
      const entry = pending.get(`${operation}:${consumerCid}`);
      if (entry?.binding === binding && entry.prepareWorkCurrent !== undefined) return entry;
    }
  };

  const lendRetainedCurrent = async (request, response, binding) => {
    const consumerCid = request.headers['actql-dispatch-cid'];
    const queryId = request.headers['actql-retained-current-query'];
    if (typeof consumerCid !== 'string' || typeof queryId !== 'string') {
      replyJson(response, 404, {error: 'not_found'});
      return;
    }
    const scope = {binding, consumerCid, queryId};
    const loan = retainedCurrentLoans.get(consumerCid);
    const waiter = retainedConsumerWaiter(scope);
    const prepare = waiter?.prepareWorkCurrent ?? prepareRetainedConsumerCurrent;
    const borrowedWork = loan?.binding === binding ? loan : undefined;
    if (borrowedWork === undefined && prepare === undefined) {
      replyJson(response, 404, {error: 'not_found'});
      return;
    }
    const abort = new AbortController();
    const signal = AbortSignal.any([abort.signal, currentReads.signal]);
    const close = () => abort.abort();
    response.once('close', close);
    try {
      signal.throwIfAborted();
      if (borrowedWork !== undefined) {
        // Status waiters are transient. The original Work lends its current
        // reader throughout the dispatch until it starts Cancel or Release.
        const answer = await borrowedWork.read(scope, signal);
        signal.throwIfAborted();
        if (answer === undefined || retainedCurrentLoans.get(consumerCid) !== borrowedWork) {
          replyJson(response, 404, {error: 'not_found'});
          return;
        }
        replyJson(response, 200, answer);
        return;
      }
      const original = prepare(scope);
      if (original === undefined) {
        replyJson(response, 404, {error: 'not_found'});
        return;
      }
      const {envelope} = original;
      // An installed Work's current port owns admission of the producer's
      // reply. The standalone gateway can still lend its separate receiver.
      const admission = receiveRetainedInput === undefined
        ? {admitOriginal: original.admit}
        : {admitCurrent: original.admit};
      const saved = await waitFor(original.dispatch, signal,
        'retained-current', undefined, undefined, undefined, undefined, undefined, undefined,
        {envelope, ...admission, discardWithoutWaiters: true, returnSaved: true});
      signal.throwIfAborted();
      // A stopped Work must return its waiter before any report escapes.
      if (waiter !== undefined && pending.get(waiter.key) !== waiter) {
        replyJson(response, 404, {error: 'not_found'});
        return;
      }
      // Reborrow the same Coordinator selection after the producer await.
      const latest = prepare(scope);
      if (latest === undefined || latest.envelope !== envelope) {
        replyJson(response, 404, {error: 'not_found'});
        return;
      }
      // The current owner admits the same exact producer bytes before they leave
      // this authenticated request. The gateway relays the admitted original.
      latest.admit(saved);
      replyJson(response, 200, {query: envelope, reply: saved.wire});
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
    rejectUnauthorized: bearers.size === 0,
    minVersion: 'TLSv1.3',
  }, async (request, response) => {
    let observationAdmissionAttempted = false;
    try {
      const peer = request.socket.getPeerCertificate();
      const authorization = request.headers.authorization;
      const bearer = typeof authorization === 'string' &&
        authorization.startsWith('Bearer ')
        ? bearers.get(createHash('sha256')
          .update(authorization.slice('Bearer '.length)).digest('hex'))
        : undefined;
      const certificateBinding = request.socket.authorized
        ? fingerprints.get(peer.fingerprint256) : undefined;
      const binding = bearer ?? certificateBinding;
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
        if (body !== '{}' || certificateBinding !== binding) {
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
        let entry = nextEntry(binding, certificateBinding);
        if (entry === undefined && !admissionClosed) {
          await waitForPoll(binding);
          entry = nextEntry(binding, certificateBinding);
        }
        if (entry === undefined) {
          response.writeHead(204, {'cache-control': 'no-store'});
          response.end();
          return;
        }
        // A Work-owned dispatch already spent its durable initial offer.
        // A failed socket write leaves observation and reconciliation to it.
        if (entry.oneOffer) entry.offered = true;
        replyCanonical(response, entry.envelope);
        return;
      }
      const admissionCid = request.headers['actql-site-admission-request'];
      if (admissionCid !== undefined) {
        const entry = pending.get(`site-admission:${admissionCid}`);
        if (certificateBinding !== binding || entry?.binding !== binding || !entry.offered) {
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
      let matched;
      let statusReply = false;
      for (const entry of pending.values()) {
        if (entry.binding !== binding ||
            !['retained-plan', 'retained-transfer', 'retained-current'].includes(entry.operation)) {
          continue;
        }
        const saved = Object.freeze({wire: body,
          cid: `sha256:${createHash('sha256').update(body).digest('hex')}`});
        try {
          admitted = entry.retained.admitOriginal !== undefined
            ? entry.retained.admitOriginal(saved)
            : entry.operation === 'retained-plan'
            ? retainedInput.admitRetainedInputPlan(entry.retained.intent,
              saved, entry.retained.current, entry.retained.limits)
            : entry.operation === 'retained-transfer'
              ? retainedInput.admitRetainedInputResult(entry.retained.plan, saved)
              : entry.retained.admitCurrent(saved);
        } catch { continue; }
        // The common owner admits the exact report. The Host must confirm its
        // custody before we ACK or discard this transport delivery obligation.
        observationAdmissionAttempted = true;
        if (entry.retained.receiveOriginal !== undefined) {
          admitted = entry.retained.receiveOriginal(admitted);
        } else if (entry.retained.admitOriginal === undefined) {
          await receiveRetainedInput(Object.freeze({operation: entry.operation,
            dispatch: entry.dispatch, binding, saved, admitted}));
        }
        settle(entry, 'resolve', entry.retained.returnSaved ? saved : admitted);
        replyJson(response, 200, {accepted: true});
        return;
      }
      for (const entry of pending.values()) {
        if (entry.binding !== binding || entry.operation !== 'plan') {
          continue;
        }
        try {
          admitted = control.admitOutputPlan(
            body,
            entry.output,
            entry.subject,
            entry.planLimits.maxChunks,
            entry.planLimits.maxManifestBytes,
            entry.planLimits.maxReferencedBytes,
          );
          matched = entry;
          break;
        } catch {}
      }
      if (matched !== undefined) {
        let originalObservation;
        if (matched.receiveOriginalOutput !== undefined) {
          observationAdmissionAttempted = true;
          originalObservation = await matched.receiveOriginalOutput(Object.freeze({body, binding}));
        }
        settle(matched, 'resolve', Object.freeze({
          ...(originalObservation === undefined ? {} : {originalObservation}),
          plan: admitted,
          planWire: body,
          payloadRequest: control.outputPlanPayloadRequest(admitted),
          transferRequest: control.outputPlanTransferRequest(admitted),
        }));
        replyJson(response, 200, {accepted: true});
        return;
      }
      for (const entry of pending.values()) {
        if (entry.binding !== binding || entry.operation !== 'output') {
          continue;
        }
        try {
          admitted = control.admitOutputResult(
            body,
            entry.output,
            entry.payloadRequest,
            entry.transferRequest,
          );
          matched = entry;
          break;
        } catch {}
      }
      if (matched !== undefined) {
        const projection = control.outputResultProjection(
          admitted,
          matched.transferRequest,
        );
        observationAdmissionAttempted = true;
        const receiver = matched.receiveOriginalOutput ?? receiveObservation;
        if (receiver === undefined) fail('RemoteCoordinatorOutputDurableReceiverMissing');
        const receipt = await receiver(Object.freeze({body, binding}));
        if (typeof receipt?.outputAckWire !== 'string' ||
            control.admitOutputReportReply(receipt.outputAckWire, admitted) !== true) {
          fail('RemoteCoordinatorOutputAcceptanceUnconfirmed');
        }
        settle(matched, 'resolve', Object.freeze({
          ...(receipt.originalObservation === undefined ? {} : {originalObservation: receipt.originalObservation}),
          result: admitted,
          resultWire: body,
          resultCid: projection[0],
          payloadRequestCid: projection[1],
          payloadDigest: projection[2],
          transferRequestCid: projection[3],
          transferRevision: Number(projection[4]),
        }));
        replyCanonical(response, receipt.outputAckWire);
        return;
      }
      // Defer only dispatch waiters with an explicit query for that exact
      // request. Preserve registration order among queries and releases: a
      // later, unoffered query must not steal an earlier release's status.
      // If query admission rejects an acceptance reply, the deferred dispatch
      // still gets its ordinary exact-request/reply-kind admission attempt.
      const candidates = [...pending.values()];
      const responseEntries = [
        ...candidates.filter(entry => !queryPreemptsDispatch(entry)),
        ...candidates.filter(queryPreemptsDispatch),
      ];
      for (const entry of responseEntries) {
        if (entry.binding !== binding ||
            !genericResponseOperations.has(entry.operation)) {
          continue;
        }
        try {
          statusReply = entry.operation === 'query' ||
            entry.operation === 'cancel' ||
            entry.operation === 'release' || entry.acceptanceObserved;
          try {
            admitted = control.admitResponseJson(body, entry.dispatch, statusReply);
          } catch (error) {
            // A native Site reports the same dispatch again after acceptance,
            // including its later execution state. Acceptance does not change
            // that reply's typed wire kind into a query/status response.
            if (entry.operation !== 'dispatch' || !entry.acceptanceObserved) {
              throw error;
            }
            admitted = control.admitResponseJson(body, entry.dispatch, false);
            statusReply = false;
          }
          matched = entry;
          break;
        } catch {}
      }
      if (matched === undefined) {
        for (const entry of pending.values()) {
          if (entry.binding !== binding || entry.operation !== 'query') {
            continue;
          }
          try {
            control.admitPollNotSeen(body, entry.dispatch);
            matched = entry;
            break;
          } catch {}
        }
        if (matched !== undefined) {
          const error = Object.assign(
            new Error('RemoteDispatchNotSeen'),
            {code: 'RemoteDispatchNotSeen', notSeenBody: body},
          );
          settle(matched, 'reject', error);
          replyJson(response, 200, {accepted: true});
          return;
        }
      }
      if (matched === undefined) {
        if (receiveObservation !== undefined) {
          // No pending waiter is needed for a durably admitted replay or an
          // allowed evidence supplement. The existing Coordinator owns both.
          observationAdmissionAttempted = true;
          const receipt = await receiveObservation(Object.freeze({body, binding}));
          let noWaiterHint;
          try { noWaiterHint = JSON.parse(body); } catch {}
          if (typeof receipt?.outputAckWire === 'string') {
            replyCanonical(response, receipt.outputAckWire);
          } else if (noWaiterHint?.version === 'actql-remote-output-result/0.1') {
            // Output reports have a typed, report-bound acknowledgement.  A
            // legacy {accepted:true} body is never evidence that the durable
            // report was accepted, including after Coordinator recovery.
            fail('RemoteCoordinatorOutputAcceptanceUnconfirmed');
          } else {
            replyJson(response, 200, {accepted: true});
          }
          return;
        }
        replyJson(response, 404, {error: 'not_found'});
        return;
      }
      const projected = projectRemoteDispatchResponse(
        control,
        matched.dispatch,
        admitted,
        {statusReply},
      );
      let observationReceipt;
      let originalObservation;
      if (matched.receiveOriginalObservation !== undefined) {
        // The running Work borrows its actual authenticated reply here, while
        // the response and its physical ACK are still owned by the transport.
        observationAdmissionAttempted = true;
        originalObservation = await matched.receiveOriginalObservation(
          Object.freeze({response: admitted, body, binding}),
        );
      } else if (receiveObservation !== undefined) {
        // Commit admission and replay history before resolving a waiter or
        // sending ACK. A failed/unknown commit leaves the waiter pending.
        observationAdmissionAttempted = true;
        observationReceipt = await receiveObservation(Object.freeze({body, binding}));
      }
      const hasDurableOwner = matched.receiveOriginalObservation !== undefined ||
        receiveObservation !== undefined;
      const cleanupReceipt = matched.receiveOriginalObservation === undefined
        ? observationReceipt : originalObservation;
      if (matched.operation === 'dispatch' && !statusReply &&
          projected.state.every(value => value === 0)) {
        matched.acceptanceObserved = true;
        replyJson(response, 200, {accepted: true});
        return;
      }
      if (matched.operation === 'release' &&
          !(hasDurableOwner
            ? typeof cleanupReceipt?.canRetireReleaseDelivery === 'function' &&
              cleanupReceipt.canRetireReleaseDelivery() === true
            : control.responseCanRetireReleaseDelivery(admitted))) {
        // A delayed query or a release-in-progress reply cannot discard the
        // exact Release offer. A durable receiver must project its current
        // committed owner, including any later loss or quarantine. A gateway
        // without a receiver observes release in the admitted response independently
        // of the execution outcome.
        replyJson(response, 200, {accepted: true});
        return;
      }
      if (matched.operation === 'cancel' &&
          !(hasDurableOwner
            ? typeof cleanupReceipt?.canRetireCancellationDelivery === 'function' &&
              cleanupReceipt.canRetireCancellationDelivery() === true
            : control.responseCanRetireCancellationDelivery(admitted))) {
        // With a durable receiver, only its latest committed projection may
        // retire delivery; a known old released reply is not current evidence.
        // The receiver-free gateway retains its transport-only contract.
        // Ordinary status (even after an offer) cannot prove that the Site
        // saved Cancel. Admit the observation, but keep offering the exact
        // cancellation until the common owner admits terminal execution and
        // released cleanup with no retained material or quarantine obligation.
        // Unknown execution is not terminal cancellation evidence.
        replyJson(response, 200, {accepted: true});
        return;
      }
      settle(matched, 'resolve', Object.freeze({...projected, response: admitted,
        ...(matched.receiveOriginalObservation === undefined ? {} : {originalObservation})}));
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
      const key = `site-admission:${requestCid}`;
      if (admissionClosed || binding === undefined || !certificateBindings.has(binding) ||
          !text(requestCid) || !text(envelope) || typeof admit !== 'function' ||
          !Number.isInteger(timeoutMilliseconds) ||
          timeoutMilliseconds < 1 || timeoutMilliseconds > 2_147_483_647 ||
          signal?.aborted || pending.has(key) || pending.size >= maxPendingDispatches) {
        return Promise.resolve(false);
      }
      const deadline = AbortSignal.timeout(timeoutMilliseconds);
      const waiting = signal === undefined ? deadline : AbortSignal.any([signal, deadline]);
      return new Promise(resolve => {
        const entry = {
          binding, key, envelope, admit, signal: waiting, operation: 'site-admission',
          sequence: sequence++, oneOffer: true, offered: false, waiters: new Set(),
        };
        const abort = () => settle(entry, 'resolve', false);
        entry.waiters.add({signal: waiting, abort, resolve, reject: () => resolve(false)});
        waiting.addEventListener('abort', abort, {once: true});
        pending.set(key, entry);
        wakePolls(binding);
      });
    },
    dispatch({dispatch, inputBindingBody, dispatchEnvelope, receiveOriginalObservation,
      prepareRetainedConsumerCurrent, readRetainedConsumerCurrent, signal} = {}) {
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
      return waitFor(dispatch, signal, 'dispatch',
        {inputBindingBody, dispatchEnvelope, receiveOriginalObservation, prepareRetainedConsumerCurrent,
          readRetainedConsumerCurrent});
    },
    output({
      dispatch,
      intent,
      payloadRequest,
      transferRequest,
      receiveOriginal,
      directDelivery,
      envelope,
      observeOnly = false,
      signal,
    } = {}) {
      if ((directDelivery !== undefined && receiveOriginal === undefined) ||
          typeof observeOnly !== 'boolean' || (observeOnly && receiveOriginal === undefined) ||
          ((receiveOriginal !== undefined || envelope !== undefined) &&
            (receiveOriginal === undefined || !text(envelope))) ||
          dispatch === undefined || intent === undefined ||
          payloadRequest === undefined || transferRequest === undefined) {
        fail('InvalidOutboundOutput');
      }
      return waitFor(
        dispatch,
        signal,
        'output',
        {receiveOriginalOutput: receiveOriginal, directDelivery, outputEnvelope: envelope, observeOutputOnly: observeOnly},
        intent,
        payloadRequest,
        transferRequest,
      );
    },
    plan({
      dispatch,
      intent,
      subject,
      maxChunks,
      maxManifestBytes,
      maxReferencedBytes,
      receiveOriginal,
      envelope,
      signal,
    } = {}) {
      if (typeof control.pollOutputPlanJson !== 'function' ||
          typeof control.admitPollOutputPlan !== 'function' ||
          typeof control.admitOutputPlan !== 'function' ||
          typeof control.outputPlanPayloadRequest !== 'function' ||
          typeof control.outputPlanTransferRequest !== 'function' ||
          typeof control.managedOutputSubjectIdentity !== 'function' ||
          ((receiveOriginal !== undefined || envelope !== undefined) &&
            (receiveOriginal === undefined || !text(envelope))) ||
          dispatch === undefined || intent === undefined ||
          subject === undefined || !Number.isSafeInteger(maxChunks) ||
          maxChunks < 1 || !Number.isSafeInteger(maxManifestBytes) ||
          maxManifestBytes < 1 ||
          typeof maxReferencedBytes !== 'bigint' ||
          maxReferencedBytes < 0n) {
        fail('InvalidOutboundOutputPlan');
      }
      return waitFor(
        dispatch,
        signal,
        'plan',
        {receiveOriginalOutput: receiveOriginal, outputEnvelope: envelope},
        intent,
        undefined,
        undefined,
        subject,
        Object.freeze({
          maxChunks,
          maxManifestBytes,
          maxReferencedBytes,
        }),
      );
    },
    query({dispatch, receiveOriginalObservation, prepareRetainedConsumerCurrent, readRetainedConsumerCurrent, signal} = {}) {
      if (dispatch === undefined) fail('InvalidOutboundDispatch');
      return waitFor(dispatch, signal, 'query',
        {receiveOriginalObservation, prepareRetainedConsumerCurrent,
          readRetainedConsumerCurrent});
    },
    retainedPlan({dispatch, intent, current, limits, original, signal} = {}) {
      if (original !== undefined) {
        if (dispatch === undefined || !text(original?.envelope) ||
            typeof original.admit !== 'function') {
          fail('InvalidOutboundRetainedInputPlan');
        }
        return waitFor(dispatch, signal, 'retained-plan', undefined, undefined,
          undefined, undefined, undefined, undefined, {
            envelope: original.envelope, admitOriginal: original.admit, discardWithoutWaiters: true,
          });
      }
      if (retainedInput === undefined || dispatch === undefined ||
          intent === undefined || current === undefined || limits === undefined) {
        fail('InvalidOutboundRetainedInputPlan');
      }
      const facts = retainedInput.retainedInputIntentFacts(intent);
      if (JSON.parse(facts.wire).dispatch_request_cid !== control.identity(dispatch)) {
        fail('OutboundRetainedInputDispatchMismatch');
      }
      return waitFor(dispatch, signal, 'retained-plan', undefined, undefined,
        undefined, undefined, undefined, undefined, {intent, current, limits});
    },
    retainedTransfer({dispatch, plan, original, signal} = {}) {
      if (original !== undefined) {
        if (dispatch === undefined || !text(original?.envelope) ||
            typeof original.admit !== 'function' || typeof original.receive !== 'function') {
          fail('InvalidOutboundRetainedInputTransfer');
        }
        return waitFor(dispatch, signal, 'retained-transfer', undefined, undefined,
          undefined, undefined, undefined, undefined, {
            envelope: original.envelope, admitOriginal: original.admit, receiveOriginal: original.receive,
          });
      }
      if (retainedInput === undefined || dispatch === undefined || plan === undefined) {
        fail('InvalidOutboundRetainedInputTransfer');
      }
      const facts = retainedInput.retainedInputPlanFacts(plan);
      if (JSON.parse(facts.wire).dispatch_request_cid !== control.identity(dispatch)) {
        fail('OutboundRetainedInputDispatchMismatch');
      }
      return waitFor(dispatch, signal, 'retained-transfer', undefined, undefined,
        undefined, undefined, undefined, undefined, {plan});
    },
    retainedCurrent({dispatch, plan, queryId, limits, original, signal} = {}) {
      if (original !== undefined) {
        if (dispatch === undefined || !text(original?.envelope) ||
            !text(original.transferEnvelope) || typeof original.admit !== 'function') {
          fail('InvalidOutboundRetainedInputCurrent');
        }
        if (signal?.aborted) return Promise.reject(signal.reason);
        const observation = waitFor(dispatch, signal, 'retained-current', undefined, undefined,
          undefined, undefined, undefined, undefined, {
            envelope: original.envelope, admitOriginal: original.admit, discardWithoutWaiters: true,
          });
        const transfer = pending.get(retainedPollKey('retained-transfer',
          control.identity(dispatch), original.transferEnvelope));
        if (transfer !== undefined) transfer.observationOnly = true;
        return observation;
      }
      if (retainedInput === undefined || dispatch === undefined || plan === undefined ||
          limits === undefined || !text(queryId) ||
          ['prepareRetainedInputCurrentQuery', 'retainedInputCurrentEnvelope',
            'admitRetainedInputCurrentReply'].some(name => typeof retainedInput[name] !== 'function')) {
        fail('InvalidOutboundRetainedInputCurrent');
      }
      const facts = retainedInput.retainedInputPlanFacts(plan);
      if (JSON.parse(facts.wire).dispatch_request_cid !== control.identity(dispatch)) {
        fail('OutboundRetainedInputDispatchMismatch');
      }
      const query = retainedInput.prepareRetainedInputCurrentQuery(plan, queryId);
      return waitFor(dispatch, signal, 'retained-current', undefined, undefined,
        undefined, undefined, undefined, undefined, {
          envelope: retainedInput.retainedInputCurrentEnvelope(query),
          admitCurrent: saved => retainedInput.admitRetainedInputCurrentReply(query, saved, limits),
        });
    },
    release({dispatch, receiveOriginalObservation, signal} = {}) {
      if (dispatch === undefined) fail('InvalidOutboundDispatch');
      return waitFor(dispatch, signal, 'release', {receiveOriginalObservation});
    },
    cancel({dispatch, receiveOriginalObservation, signal} = {}) {
      if (dispatch === undefined) fail('InvalidOutboundDispatch');
      const waiting = waitFor(dispatch, signal, 'cancel', {receiveOriginalObservation});
      if (receiveOriginalObservation !== undefined && !signal?.aborted) {
        const identity = control.identity(dispatch);
        for (const operation of ['dispatch', 'query']) {
          const prior = pending.get(`${operation}:${identity}`);
          if (prior !== undefined) {
            settle(prior, 'reject', Object.assign(new Error('RemoteDispatchCancellationStarted'),
              {code: 'RemoteDispatchCancellationStarted'}));
          }
        }
      }
      return waiting;
    },
    returnRetainedConsumer(dispatch) {
      retainedCurrentLoans.delete(control.identity(dispatch));
    },
    // Stop offering a dispatch the Site has not accepted; its waiters are
    // rejected. The Coordinator then learns the outcome by query.
    withdraw({dispatch} = {}) {
      if (dispatch === undefined) fail('InvalidOutboundDispatch');
      const identity = control.identity(dispatch);
      materialsEnvelopes.delete(identity);
      retainedCurrentLoans.delete(identity);
      // Every operation still pending for the dispatch is withdrawn, so an
      // abandoned one is not served ahead of later work.
      const entries = [...pending.values()]
        .filter(entry => entry.identity === identity);
      for (const entry of entries) {
        settle(entry, 'reject', Object.assign(
          new Error('RemoteDispatchWithdrawn'),
          {code: 'RemoteDispatchWithdrawn'},
        ));
      }
      return entries.length > 0;
    },
    borrowDirectReturnBody(siteKey, generation, request, lend) {
      const binding = bindings.get(bindingKey(siteKey, generation));
      if (admissionClosed || binding === undefined) return {$tag: 0, _0: 404};
      let original;
      for (const entry of pending.values()) {
        if (entry.binding !== binding || entry.operation !== 'output' ||
            entry.directDelivery === undefined || !(entry.offered || entry.observationOnly)) {
          continue;
        }
        const observationOnly = entry.observationOnly;
        const loan = lend(entry.directDelivery, entry.outputExpected[1], siteKey, generation, ...request, observationOnly);
        if (loan.$tag !== 1) continue;
        if (original !== undefined) return {$tag: 0, _0: 503};
        original = {
          exact_bytes: loan._0.exact_bytes,
          receive(body) {
            if (admissionClosed || pending.get(entry.key) !== entry ||
                entry.observationOnly !== observationOnly) {
              return {status: 404, body: Buffer.from('{"error":"not_found"}')};
            }
            return loan._0.receive(body);
          },
        };
      }
      return original === undefined ? {$tag: 0, _0: 404} : {$tag: 1, _0: original};
    },
    pending() {
      return pending.size;
    },
    async close() {
      if (listenerClosed && admissionClosed) return false;
      admissionClosed = true;
      // These HTTP responses otherwise wait for the producer while the
      // physical listener waits for the same responses to finish.
      currentReads.abort();
      retainedCurrentLoans.clear();
      for (const binding of bindings.values()) wakePolls(binding);
      if (closeInFlight !== undefined) return await closeInFlight;
      const attempt = (async () => {
        if (!listenerClosed) {
          await closeSiteSocket(server);
          listenerClosed = true;
        }
        const error = Object.assign(
          new Error('OutboundSiteGatewayClosed'),
          {code: 'OutboundSiteGatewayClosed'},
        );
        for (const entry of [...pending.values()]) {
          settle(entry, 'reject', error);
        }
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
