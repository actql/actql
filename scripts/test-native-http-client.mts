import {testNativeRemoteSiteControls} from './fixtures/native-remote-site-controls.mjs';
import {nativeDirectTransferSiteArguments} from './fixtures/native-direct-transfer-site.mjs';
import {nativeResidentPortableCoreBuildArgs, prepareNativeResidentPortableCore} from './native-resident-portable-preparation.mjs';
import {nativeHttpSourceCoverage, prepareNativeHttpCompilerScope} from './native-http-compiler-scope.mjs';
import {nativeHttpLifetimeFixture} from './native-http-lifetime-fixture.mjs';
import {nativeSchemaReplyLossFixture, selectsNativeSchemaReplyLossFixture} from './native-schema-reply-loss-fixture.mjs';
import {nativeCoreHttpArguments} from './native-core-test-selection.mjs';
import {nativeCoreSourceCompilerEnvironment} from './native-core-source-release.mjs';
import {installNativeApplicationBundle} from './native-application-bundle-fixture.mjs';
import {runNativeQueryTests} from './native-query-coverage.mjs';
import {nativeFilesystemTestRoot, nativePackageStoreRoot, nativePrivateHostFixture, nativeOriginalSigningFixture} from './native-private-host-fixture.mjs';
import assert from 'node:assert/strict';
import {execFileSync, spawn, type ChildProcess, type SpawnOptions} from 'node:child_process';
import {
  createHash,
  generateKeyPairSync,
  X509Certificate,
  type BinaryLike,
} from 'node:crypto';
import {createSocket} from 'node:dgram';
import {once} from 'node:events';
import {existsSync} from 'node:fs';
import {createServer, request as httpsRequest, type Server as HttpsServer} from 'node:https';
import type {IncomingMessage, ServerResponse} from 'node:http';
import {createServer as createNetServer, isIP, type AddressInfo} from 'node:net';
import {
  mkdtemp,
  mkdir,
  readFile,
  readdir,
  rename,
  rm,
  stat,
  writeFile,
} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {remoteBundleControl} from '../adapters/host-common/remote-bundle-control.mjs';
import {remoteCredentialControl} from '../adapters/host-common/remote-credential-control.mjs';
import {remoteSiteControl as bindRemoteSiteControl} from '../adapters/host-common/remote-site-control.mjs';
import {remoteTransferControl} from '../adapters/host-common/remote-transfer-control.mjs';
import {startNativeEffectCheckpointServer} from './fixtures/native-effect-checkpoint-server.mjs';
import {nativeEffectReviewFixture} from './fixtures/native-effect-review-fixture.mjs';
import {startNativeBearerServers} from './fixtures/native-bearer-servers.mjs';
import {startAdoptedHttpsOutboundSiteGateway} from
  '../adapters/host-node/outbound-site-gateway.mjs';
import {signRemoteRuntimeBundle} from
  '../adapters/site-node/remote-bundle-signature.mjs';
import {signRemoteCredentialGrant} from
  '../adapters/site-node/remote-credential-signature.mjs';
import {sendHttpsDirectTransfer} from
  '../adapters/site-node/https-direct-transfer.fixture.mjs';
import {canonical, hash as canonicalHash} from
  '../adapters/connectors/duckdb/node/test/typed-catalog.mjs';
import {pinnedEngineContracts} from
  '../adapters/connectors/duckdb/node/test/pinned-engine-contracts.mjs';

type RemoteSiteControl = ReturnType<typeof bindRemoteSiteControl>;
type TransferControl = ReturnType<typeof remoteTransferControl>;
type TransferChunk = {cid: string; byte_length: number};
type CapturedExit = {code: number | null; signal: NodeJS.Signals | null; stdout: string; stderr: string};
type CapturedCommand = {child: ChildProcess; stdoutSnapshot(): string; stderrSnapshot(): string; completed: Promise<CapturedExit>};
type RunningTransfer = {operation: CapturedCommand; origin: string; stopping?: Promise<void>; shutdown?: () => Promise<void>};
type TransferAuthority = {certificatePath: string; siteKey: string; siteGeneration: number};
type TransferServiceConfiguration = {
  mode: string; host: string; port: number; keyPath: string;
  certificatePath: string; caPath: string; root: string; journalPath: string;
  sourceAuthority: TransferAuthority; destinationAuthority: TransferAuthority;
  destinationSiteKey: string; destinationSiteGeneration: number;
  sourceGrantCid: string; destinationGrantCid: string; routeCapabilityCid: string;
  maxControlBytes: number; maxManifestBytes: number; maxChunks: number;
  maxBytes: number; maxFrameBytes: number; maxObjects: number;
};

const focus = process.env.ACTQL_TEST_NATIVE_HTTP_FOCUS;
const sourceCoverage = nativeHttpSourceCoverage(focus);
if (focus !== undefined &&
    !['adopted-mtls', 'http-packages', 'http-controls', 'effect-control-replay', 'remote-client-poll', 'site-cli-controls', 'core-http', 'core-source', 'http-retirement', 'http-symbol-unload',
      'http-constructor-retirement', 'resident-review-regressions',
      'resident-review-provider', 'resident-review-checkpoint',
      'resident-review-write'].includes(focus)) {
  throw new Error('unsupported native HTTP test focus');
}
const focusedRequests: IncomingMessage['url'][] = [];
const incrementalRequests: IncomingMessage['url'][] = [];
const incrementalStop = Promise.withResolvers<void>();
async function observeIncremental(request: IncomingMessage, response: ServerResponse) {
  let body = '';
  for await (const chunk of request) body += chunk;
  assert.equal(request.method, 'POST');
  assert.equal(request.headers.authorization, 'Bearer native-secret');
  assert.equal(request.headers['content-type'], 'application/json');
  assert.equal(body, '{"original":true}');
  incrementalRequests.push(request.url);
  if (request.url === '/incremental-stop') {
    response.once('close', incrementalStop.resolve);
    response.writeHead(200, {'content-type': 'application/json'});
    response.write('{"pending":');
    await writeFile(join(root, 'incremental-entered'), '', {flag: 'wx'});
  } else {
    response.writeHead(503, {'content-type': 'application/json'});
    response.end('{"unavailable":true}');
  }
}
const scratchRoot = process.env.ACTQL_TEST_SCRATCH_ROOT;
if (typeof scratchRoot !== 'string' || scratchRoot.length === 0) {
  throw new Error('ACTQL_TEST_SCRATCH_ROOT is required');
}
const nativeHttpHost = process.env.ACTQL_TEST_NATIVE_HTTP_HOST ?? '127.0.0.1';
if (isIP(nativeHttpHost) === 0) {
  throw new Error('ACTQL_TEST_NATIVE_HTTP_HOST must be an IP address');
}
const nativeSiteNamespace = process.env.ACTQL_TEST_NATIVE_SITE_NETNS;
const nativeSiteUser = process.env.ACTQL_TEST_NATIVE_SITE_USER;
if ((nativeSiteNamespace === undefined) !== (nativeSiteUser === undefined) ||
    nativeSiteNamespace === '' || nativeSiteUser === '') {
  throw new Error('native Site namespace and user must be configured together');
}
const nativeDestinationNamespace =
  process.env.ACTQL_TEST_NATIVE_DESTINATION_NETNS;
const nativeDestinationUser =
  process.env.ACTQL_TEST_NATIVE_DESTINATION_USER;
const nativeDestinationHost =
  process.env.ACTQL_TEST_NATIVE_DESTINATION_HOST ?? '127.0.0.1';
const configuredNativeTransferPort = Number.parseInt(
  process.env.ACTQL_TEST_NATIVE_TRANSFER_PORT ?? '0',
  10,
);
if ((nativeDestinationNamespace === undefined) !==
      (nativeDestinationUser === undefined) ||
    nativeDestinationNamespace === '' || nativeDestinationUser === '') {
  throw new Error(
    'native destination namespace and user must be configured together',
  );
}
if (nativeDestinationNamespace !== undefined &&
    nativeSiteNamespace === undefined) {
  throw new Error('destination namespace requires a source Site namespace');
}
if (isIP(nativeDestinationHost) === 0 ||
    !Number.isInteger(configuredNativeTransferPort) ||
    configuredNativeTransferPort < 0 || configuredNativeTransferPort > 65_535) {
  throw new Error('invalid native destination Transfer endpoint');
}
const allocatePort = async (host: string) => {
  const probe = createNetServer();
  probe.listen(0, host);
  await once(probe, 'listening');
  const address = probe.address();
  if (address === null || typeof address === 'string') {
    probe.close();
    throw new Error('native Transfer port probe has no TCP address');
  }
  const port = address.port;
  probe.close();
  await once(probe, 'close');
  return port;
};
const allocateNativeTransferPort = () => allocatePort(nativeDestinationHost);
const nativeTransferPort = configuredNativeTransferPort === 0
  ? await allocateNativeTransferPort()
  : configuredNativeTransferPort;
const applicationOutputRoute =
  process.env.ACTQL_TEST_NATIVE_APPLICATION_OUTPUT_ROUTE ?? 'direct';
if (!['direct', 'store'].includes(applicationOutputRoute)) {
  throw new Error('invalid native application output route');
}
await mkdir(scratchRoot, {recursive: true});
const root = await mkdtemp(join(scratchRoot, 'native-http-'));
const storeRoot = join(root, 'store');
const filesystemTestRoot = nativeFilesystemTestRoot(root);
const retainedTaskRoot = join(root, 'retained-task');
const nativeTestDuckDBLibrary = process.env.ACTQL_TEST_DUCKDB_LIBRARY ?? join(
  fileURLToPath(new URL('../', import.meta.url)),
  'adapters',
  'connectors',
  'duckdb',
  'node',
  'node_modules',
  '@duckdb',
  `node-bindings-${process.platform}-${process.arch}`,
  process.platform === 'darwin' ? 'libduckdb.dylib' : 'libduckdb.so',
);
// The full runner owns DuckDB prerequisites. The focused remote-client case
// only uses libcurl and SQLite; it does not build or execute a DuckDB consumer.
if (focus === undefined || focus === 'core-source' || focus.startsWith('resident-review-')) {
  assert(existsSync(nativeTestDuckDBLibrary),
    `native DuckDB test library unavailable: ${nativeTestDuckDBLibrary}`);
}
const multiBundleStoreRoot = join(root, 'multi-bundle-store');
const sqliteRoot = join(root, 'sqlite');
const standardRoot = join(root, 'standard');
const transferStandardRoot = join(root, 'transfer-standard');
const remotePublicationRoot = join(root, 'remote-publication');
await mkdir(storeRoot, {recursive: true});
await mkdir(retainedTaskRoot, {recursive: true});
await mkdir(multiBundleStoreRoot, {recursive: true});
await mkdir(sqliteRoot, {recursive: true, mode: 0o700});
await mkdir(standardRoot, {recursive: true});
await mkdir(transferStandardRoot, {recursive: true});
await mkdir(remotePublicationRoot, {recursive: true});

const physicalCid = (value: BinaryLike) => `sha256:${createHash('sha256')
  .update(value).digest('hex')}`;

const openssl = (...arguments_: string[]) => execFileSync(
  'openssl',
  arguments_,
  {cwd: root, stdio: 'ignore'},
);

const issue = (authority: string, name: string, extension?: string) => {
  openssl('genrsa', '-out', `${name}.key`, '2048');
  openssl(
    'req', '-new', '-key', `${name}.key`, '-out', `${name}.csr`,
    '-subj', `/CN=${name}`,
  );
  openssl(
    'x509', '-req', '-in', `${name}.csr`, '-CA', `${authority}.crt`,
    '-CAkey', `${authority}.key`, '-CAcreateserial', '-out', `${name}.crt`,
    '-days', '1', ...(extension === undefined ? [] : ['-extfile', extension]),
  );
};

const remoteRequestBody = JSON.stringify({
  budget_cid: `sha256:${'3'.repeat(64)}`,
  connector_registration: 'local',
  connector_revision: 'local/1',
  coordinator_authority: 'native-coordinator',
  dispatch_id: 'dispatch-native-remote',
  evidence_issuer_capability_cid: `sha256:${'b'.repeat(64)}`,
  grant_cid: `sha256:${'4'.repeat(64)}`,
  input_binding_cid:
    'sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a',
  obligations_cid: `sha256:${'2'.repeat(64)}`,
  run_definition_cid: `sha256:${'0'.repeat(64)}`,
  runtime_bundle_cid: `sha256:${'a'.repeat(64)}`,
  site_generation: 1,
  site_key: 'native-site',
  strategy_revision: 'strategy/1',
  task_attempt: 1,
  task_key: 'task-native-remote',
  version: 'actql-remote-dispatch-request/0.1',
});
const remoteRequestCid = `sha256:${createHash('sha256')
  .update(remoteRequestBody).digest('hex')}`;
const notSeenRequestBody = JSON.stringify({
  ...JSON.parse(remoteRequestBody),
  dispatch_id: 'dispatch-not-seen',
  input_binding_cid: `sha256:${'1'.repeat(64)}`,
  task_key: 'task-native-remote-dispatch-not-seen',
});
const notSeenRequestCid = `sha256:${createHash('sha256')
  .update(notSeenRequestBody).digest('hex')}`;
const staleRemoteRequestBody = JSON.stringify({
  ...JSON.parse(remoteRequestBody),
  dispatch_id: 'dispatch-stale-process',
  task_attempt: 2,
});
const staleRemoteRequestCid = `sha256:${createHash('sha256')
  .update(staleRemoteRequestBody).digest('hex')}`;
const remoteInputBindingBody = '{}';
const remoteInputBindingCid = `sha256:${createHash('sha256')
  .update(remoteInputBindingBody).digest('hex')}`;

let server: HttpsServer | undefined;
let bearerServers: Awaited<ReturnType<typeof startNativeBearerServers>> | undefined;
let effectCheckpointServer: Awaited<ReturnType<typeof startNativeEffectCheckpointServer>> | undefined;
let effectReviewServer: HttpsServer | undefined;
let applicationControlProxy: HttpsServer | undefined;
let standardGateway: Awaited<ReturnType<typeof startAdoptedHttpsOutboundSiteGateway>> | undefined;
let remoteSiteControl: RemoteSiteControl | undefined;
let outboundPolls = 0;
let placementPolicyAttempts = 0;
// Push dispatches this server received, as observed by the server (read by
// the native run-owner authorization test through /remote/received).
let remoteDispatchesReceived = 0;
let nativeTransferCid: string | undefined;
let nativeTransferChunks = 0;
let nativeTransferManifest: TransferChunk[] = [];
let nativeTransferCommitted = false;
let nativeTransferCommitReplyLost = false;
let nativeTransferInjectLostReply = true;
let nativeStoreTransferCid: string | undefined;
let nativeStoreTransferChunks = 0;
let nativeStoreTransferSealed = false;
let nativeStoreTransferManifest: TransferChunk[] = [];
let nativeStoreTransferRequest: ReturnType<TransferControl['admitAdmissionEnvelopeJson']> | undefined;
let nativeStoreCommittedRecord: ReturnType<TransferControl['commitTransition']> | undefined;
let nativeStoreAutoCommit = true;
const nativeStoreTransferBodies: Buffer[] = [];
const nativeStoreUses = new Map<string, boolean>();
const nativeStoreSealedWaiters = new Set<() => void>();
const nativeStoreCommitWaiters = new Set<() => void>();
const commitNativeStoreDestination = (control: TransferControl) => {
  let committed = control.open(nativeStoreTransferRequest);
  committed = control.commitTransition(
    control.prepareStart(committed),
    true,
  );
  committed = control.commitTransition(
    control.prepareSourceSettled(committed, true, true),
    true,
  );
  nativeStoreCommittedRecord = control.commitTransition(
    control.prepareDestinationCommit(committed),
    true,
  );
  for (const waiter of nativeStoreCommitWaiters) waiter();
  nativeStoreCommitWaiters.clear();
};
const nativeStandardTransferCompletions: Promise<unknown>[] = [];
const resetNativeStoreTransfer = () => {
  nativeStoreTransferCid = undefined;
  nativeStoreTransferChunks = 0;
  nativeStoreTransferSealed = false;
  nativeStoreTransferManifest = [];
  nativeStoreTransferRequest = undefined;
  nativeStoreCommittedRecord = undefined;
  nativeStoreTransferBodies.length = 0;
  nativeStoreUses.clear();
  nativeStoreSealedWaiters.clear();
  nativeStoreCommitWaiters.clear();
};
let nativeApplicationInputRequestBody: string | undefined;
let nativeApplicationInputManifestBody: string | undefined;
let nativeApplicationOutputRequestBody: string | undefined;
let nativeApplicationOutputManifestBody: string | undefined;
let productTransferService: RunningTransfer | undefined;
let inputStoreSender: CapturedCommand | undefined;
let stopProductTransferService: ((running: RunningTransfer | undefined, signal?: NodeJS.Signals) => Promise<void>) | undefined;
let observeStalePoll!: () => void;
const stalePollObserved = new Promise<void>(resolve => {
  observeStalePoll = resolve;
});
let releaseStalePoll!: () => void;
const stalePollReleased = new Promise<void>(resolve => {
  releaseStalePoll = resolve;
});
verification: try {
  openssl('genrsa', '-out', 'ca.key', '2048');
  openssl(
    'req', '-x509', '-new', '-key', 'ca.key', '-out', 'ca.crt',
    '-subj', '/CN=ActQL Native HTTP Test CA', '-days', '1',
  );
  openssl('genrsa', '-out', 'foreign-ca.key', '2048');
  openssl(
    'req', '-x509', '-new', '-key', 'foreign-ca.key',
    '-out', 'foreign-ca.crt', '-subj', '/CN=Foreign Test CA', '-days', '1',
  );
  await writeFile(
    join(root, 'server.ext'),
    `subjectAltName=DNS:localhost,IP:127.0.0.1,IP:${nativeHttpHost}\n` +
      'extendedKeyUsage=serverAuth\n',
  );
  await writeFile(
    join(root, 'client.ext'),
    'extendedKeyUsage=clientAuth\n',
  );
  await writeFile(
    join(root, 'destination-server.ext'),
    `subjectAltName=DNS:localhost,IP:127.0.0.1,` +
      `IP:${nativeDestinationHost}\n` +
      'extendedKeyUsage=serverAuth\n',
  );
  issue('ca', 'server', 'server.ext');
  issue('ca', 'client', 'client.ext');
  issue('ca', 'destination-client', 'client.ext');
  issue('ca', 'destination-server', 'destination-server.ext');
  issue('foreign-ca', 'foreign-client', 'client.ext');
  const adoptedMtlsRequests: IncomingMessage['url'][] = [];
  const durableUseRequests: Array<string | string[] | undefined> = [];
  server = createServer({
    key: await readFile(join(root, 'server.key')),
    cert: await readFile(join(root, 'server.crt')),
    ca: await readFile(join(root, 'ca.crt')),
    requestCert: true,
    rejectUnauthorized: true,
  }, async (request, response) => {
    if (focus === 'remote-client-poll') focusedRequests.push(request.url);
    if (focus === 'adopted-mtls') {
      adoptedMtlsRequests.push(request.url);
      let body = '';
      for await (const chunk of request) body += chunk;
      if (request.method !== 'POST' || body !== 'original') {
        response.writeHead(400).end();
      } else if (request.url === '/adopted-mtls-disconnect') {
        request.socket.destroy();
      } else {
        response.writeHead(307, {location: '/unexpected-resend'}).end('accepted');
      }
      return;
    }
    const nativeTransferBase =
      '/v1/sites/native-destination/generations/3/transfers';
    const nativeTransferRequest = request.url === nativeTransferBase ||
      request.url?.startsWith(`${nativeTransferBase}/`);
    const nativeStoreTransferBase = '/v1/transfer-store/uploads';
    const isNativeStoreTransferRequest =
      request.url?.startsWith('/v1/transfer-store/');
    if (request.url?.startsWith('/blocking-keyed-deadline/')) {
      if (request.method !== 'GET' || request.headers.authorization !== 'Bearer native-secret') {
        response.writeHead(403).end();
        return;
      }
      if (request.url.endsWith('/complete')) {
        response.writeHead(200).end('complete');
        return;
      }
      response.writeHead(200, {'content-length': '9'});
      response.write('123', () => {
        if (request.url?.endsWith('/peer')) response.socket?.destroy();
      });
      return;
    }
    if (request.url === '/disconnect') {
      request.socket.destroy();
      return;
    }
    if (request.url === '/generic-get') {
      if (request.method !== 'GET' ||
          request.headers.accept !== 'application/octet-stream') {
        response.writeHead(400).end();
        return;
      }
      response.writeHead(200, {'content-type': 'application/octet-stream'});
      response.end('chunk-b');
      return;
    }
    if (request.url === '/both') {
      // Mutual TLS was already required by this server; the bearer
      // credential is checked in addition.
      request.resume();
      const authorized = request.method === 'POST' &&
        request.headers.authorization === bearerServers?.controlAuthorization;
      response.writeHead(authorized ? 200 : 401,
        {'content-type': 'application/json'});
      response.end(JSON.stringify({both: authorized}));
      return;
    }
    if (request.url === '/credential-durable-use') durableUseRequests.push(request.headers['x-request-proof']);
    if (request.url === '/credential' || request.url === '/credential-durable-use' ||
        request.url === '/original/../credential?cursor=%2f%2B') {
      if (request.method !== 'GET' ||
          request.headers.authorization !== 'Bearer native-secret') {
        response.writeHead(403).end();
        return;
      }
      response.writeHead(200, {'content-type': 'application/json',
        ...(request.headers['x-request-proof'] === 'credential' ? {'X-Proof': 'credential'} : {})});
      response.end('{"authorized":true}');
      return;
    }
    if (request.url === '/declared-response-headers') {
      if (request.method !== 'GET' || request.headers.authorization !== 'Bearer native-secret' ||
          request.headers['x-request-proof'] !== 'bounded') {
        response.writeHead(403).end();
        return;
      }
      response.writeEarlyHints({link: '</unused>; rel=preload', 'x-interim': 'discard'});
      response.writeHead(429, ['Retry-After', '30', 'X-RateLimit-Remaining', '0',
        'ETag', 'first', 'ETag', 'second', 'X-Proof', 'first', 'X-Proof', 'second',
        'X-Undeclared', 'discard', 'Trailer', 'X-Trailing']);
      response.write('{"limited":true}');
      response.addTrailers({'X-Trailing': 'discard'});
      response.end();
      return;
    }
    if (request.url === '/oversized-response-header') {
      response.writeHead(200, {'X-Proof': 'x'.repeat(1025)}).end('{}');
      return;
    }
    if (request.url === '/incremental-complete' || request.url === '/incremental-stop') {
      await observeIncremental(request, response);
      return;
    }
    const applicationInputContract = new Map([
      [
        '/v1/native-application/input/request',
        nativeApplicationInputRequestBody,
      ],
      [
        '/v1/native-application/input/manifest',
        nativeApplicationInputManifestBody,
      ],
      [
        '/v1/native-application/output/request',
        nativeApplicationOutputRequestBody,
      ],
      [
        '/v1/native-application/output/manifest',
        nativeApplicationOutputManifestBody,
      ],
    ]).get(request.url!);
    if (applicationInputContract !== undefined) {
      if (request.method !== 'GET') {
        response.writeHead(405).end();
        return;
      }
      response.writeHead(200, {
        'content-length': Buffer.byteLength(applicationInputContract),
        'content-type': 'application/json',
      });
      response.end(applicationInputContract);
      return;
    }
    const genericPut = request.method === 'PUT' &&
      request.url === '/generic-put';
    if (!nativeTransferRequest && !isNativeStoreTransferRequest &&
        !genericPut &&
        (request.method !== 'POST' ||
        ![
          '/probe',
          '/generic-post-empty',
          '/remote/dispatch',
          '/remote/received',
          '/remote/query',
          '/remote/foreign',
          '/outbound/poll',
          '/outbound/query',
          '/outbound/stale-poll',
          '/outbound/observation',
          '/outbound/status-observation',
          '/outbound/stale-observation',
          '/standard-transfer/queue',
          '/placement-policy/choose',
          '/placement-policy/foreign',
          '/placement-policy/late',
          '/placement-policy/flaky',
        ]
          .includes(request.url!))) {
      response.writeHead(404).end();
      return;
    }
    if (request.url === '/remote/dispatch') remoteDispatchesReceived++;
    if (request.url === '/remote/received') {
      request.resume();
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(JSON.stringify({dispatch: remoteDispatchesReceived}));
      return;
    }
    const chunks = [];
    let length = 0;
    for await (const chunk of request) {
      length += chunk.length;
      if (length > 65_536) {
        request.destroy();
        return;
      }
      chunks.push(chunk);
    }
    const bodyBytes = Buffer.concat(chunks);
    const body = bodyBytes.toString('utf8');
    if (request.url?.startsWith('/placement-policy/')) {
      let envelope;
      try { envelope = JSON.parse(body); }
      catch {
        response.writeHead(400).end();
        return;
      }
      if (request.headers['content-type'] !== 'application/json' ||
          envelope?.request?.version !== 'actql-placement-policy/0.1' ||
          typeof envelope?.candidates !== 'object' ||
          envelope.request.candidate_set_cid === undefined) {
        response.writeHead(400).end();
        return;
      }
      if (request.url === '/placement-policy/flaky' &&
          ++placementPolicyAttempts === 1) {
        request.socket.destroy();
        return;
      }
      if (request.url === '/placement-policy/late') {
        await new Promise(resolve => setTimeout(resolve, 2250));
      }
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(JSON.stringify({
        ...envelope.request,
        explanation: 'mTLS policy fixture',
        policy_id: request.url === '/placement-policy/foreign'
          ? 'foreign-policy' : 'configured-policy',
        policy_revision: 'fixture-1',
        position: 0,
      }));
      return;
    }
    if (request.url === '/standard-transfer/queue') {
      if (standardGateway === undefined || remoteSiteControl === undefined) {
        response.writeHead(503).end();
        return;
      }
      let envelope;
      try { envelope = JSON.parse(body); }
      catch {
        response.writeHead(400).end();
        return;
      }
      try {
        let completion;
        if (envelope.version === 'actql-remote-poll-dispatch/0.1') {
          const operation = remoteSiteControl.admitPollDispatch(body);
          const dispatch = remoteSiteControl.pollDispatchRequest(operation);
          completion = standardGateway.dispatch({
            dispatch,
            inputBindingBody:
              remoteSiteControl.pollDispatchBindingBody(operation),
          });
        } else if (envelope.version === 'actql-remote-poll-release/0.1') {
          const dispatch = remoteSiteControl.admitJson(
            envelope.request_json,
            envelope.dispatch_request_cid,
          );
          completion = standardGateway.release({dispatch});
        } else {
          response.writeHead(400).end();
          return;
        }
        nativeStandardTransferCompletions.push(completion);
        void completion.catch(() => {});
        response.writeHead(201).end();
      } catch {
        response.writeHead(400).end();
      }
      return;
    }
    if (request.url === nativeStoreTransferBase && request.method === 'POST') {
      let envelope;
      try { envelope = JSON.parse(body); }
      catch {
        response.writeHead(400).end();
        return;
      }
      if (typeof envelope?.manifest !== 'string' ||
          typeof envelope?.request !== 'string' ||
          typeof request.headers['actql-transfer-cid'] !== 'string' ||
          typeof request.headers['actql-manifest-cid'] !== 'string') {
        response.writeHead(400).end();
        return;
      }
      let manifest;
      try { manifest = JSON.parse(envelope.manifest); }
      catch {
        response.writeHead(400).end();
        return;
      }
      if (!Array.isArray(manifest?.chunks) ||
          manifest.chunks.some((chunk: Partial<TransferChunk>) =>
            typeof chunk?.cid !== 'string' ||
            !Number.isSafeInteger(chunk?.byte_length))) {
        response.writeHead(400).end();
        return;
      }
      const requestCid = request.headers['actql-transfer-cid'];
      let admittedRequest;
      try {
        admittedRequest = transferControl.admitAdmissionEnvelopeJson(
          body,
          requestCid,
          request.headers['actql-manifest-cid'],
          {
            maxChunks: 8,
            maxManifestBytes: 4096,
            maxReferencedBytes: 1048576n,
          },
        );
      } catch {
        response.writeHead(400).end();
        return;
      }
      if (nativeStoreTransferCid !== undefined &&
          nativeStoreTransferCid !== requestCid) {
        response.writeHead(409).end();
        return;
      }
      nativeStoreTransferCid = requestCid;
      nativeStoreTransferRequest = admittedRequest;
      nativeStoreTransferManifest = manifest.chunks;
      response.writeHead(nativeStoreTransferSealed ? 200 : 201, {
        'content-type': 'application/json',
      });
      response.end(nativeStoreTransferSealed
        ? JSON.stringify({requestCid, sealed: true})
        : JSON.stringify({
            requestCid,
            sealed: false,
            nextChunk: nativeStoreTransferChunks,
          }));
      return;
    }
    if (request.url?.startsWith(`${nativeStoreTransferBase}/`)) {
      const suffix = request.url.slice(nativeStoreTransferBase.length + 1);
      const parts = suffix.split('/');
      if (decodeURIComponent(parts[0] ?? '') !== nativeStoreTransferCid) {
        response.writeHead(404).end();
        return;
      }
      if (request.method === 'POST' && parts[1] === 'completion') {
        try {
          transferControl.admitAdmissionEnvelopeJson(
            body,
            request.headers['actql-transfer-cid'] as string,
            request.headers['actql-manifest-cid'] as string,
            {
              maxChunks: 8,
              maxManifestBytes: 4096,
              maxReferencedBytes: 1048576n,
            },
          );
        } catch {
          response.writeHead(400).end();
          return;
        }
        if (nativeStoreCommittedRecord === undefined) {
          await new Promise<void>((resolve, reject) => {
            const completed = () => {
              request.off('aborted', aborted);
              resolve();
            };
            const aborted = () => {
              nativeStoreCommitWaiters.delete(completed);
              reject(new Error('Store completion request aborted'));
            };
            nativeStoreCommitWaiters.add(completed);
            request.once('aborted', aborted);
          });
        }
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(transferControl.replyJson(nativeStoreCommittedRecord));
        return;
      }
      if (request.method === 'PUT' && parts[1] === 'chunks') {
        const index = Number(parts[2]);
        const expected = nativeStoreTransferManifest[index];
        const digest = `sha256:${createHash('sha256')
          .update(bodyBytes).digest('hex')}`;
        if (nativeStoreTransferSealed || expected === undefined ||
            index !== nativeStoreTransferChunks ||
            bodyBytes.byteLength !== expected.byte_length ||
            digest !== expected.cid ||
            request.headers['content-type'] !==
            'application/octet-stream') {
          response.writeHead(400).end();
          return;
        }
        nativeStoreTransferBodies[index] = bodyBytes;
        nativeStoreTransferChunks += 1;
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify({
          requestCid: nativeStoreTransferCid,
          nextChunk: nativeStoreTransferChunks,
        }));
        return;
      }
      if (request.method === 'POST' && parts[1] === 'commit' &&
          nativeStoreTransferChunks === nativeStoreTransferManifest.length &&
          body === '') {
        nativeStoreTransferSealed = true;
        for (const waiter of nativeStoreSealedWaiters) waiter();
        nativeStoreSealedWaiters.clear();
        if (nativeStoreAutoCommit) {
          commitNativeStoreDestination(transferControl);
        }
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify({
          requestCid: nativeStoreTransferCid,
          sealed: true,
        }));
        return;
      }
      response.writeHead(409).end();
      return;
    }
    if (request.url === '/v1/transfer-store/downloads' &&
        request.method === 'POST') {
      const useId = request.headers['actql-transfer-use-id'];
      if (typeof useId !== 'string' ||
          typeof request.headers['actql-transfer-cid'] !== 'string' ||
          request.headers['actql-transfer-cid'] !== nativeStoreTransferCid) {
        response.writeHead(404).end();
        return;
      }
      if (!nativeStoreTransferSealed) {
        await new Promise<void>((resolve, reject) => {
          const sealed = () => {
            request.off('aborted', aborted);
            resolve();
          };
          const aborted = () => {
            nativeStoreSealedWaiters.delete(sealed);
            reject(new Error('Store use request aborted'));
          };
          nativeStoreSealedWaiters.add(sealed);
          request.once('aborted', aborted);
        });
      }
      if (!nativeStoreUses.has(useId)) nativeStoreUses.set(useId, false);
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(JSON.stringify({
        requestCid: nativeStoreTransferCid,
        useId,
        complete: nativeStoreUses.get(useId),
      }));
      return;
    }
    if (request.url?.startsWith('/v1/transfer-store/downloads/')) {
      const parts = request.url.split('/').filter(Boolean);
      const requestCid = decodeURIComponent(parts[3] ?? '');
      const useId = decodeURIComponent(parts[4] ?? '');
      if (requestCid !== nativeStoreTransferCid ||
          !nativeStoreUses.has(useId)) {
        response.writeHead(404).end();
        return;
      }
      if (request.method === 'GET' && parts[5] === 'chunks') {
        const chunk = nativeStoreTransferBodies[Number(parts[6])];
        if (!Buffer.isBuffer(chunk) || nativeStoreUses.get(useId)) {
          response.writeHead(409).end();
          return;
        }
        response.writeHead(200, {
          'content-type': 'application/octet-stream',
          'content-length': String(chunk.byteLength),
        });
        response.end(useId === 'native-store-cancel'
          ? Buffer.from(`altered-${Number(parts[6])}`)
          : chunk);
        return;
      }
      if (request.method === 'POST' && parts[5] === 'complete' &&
          typeof request.headers['actql-destination-receipt-cid'] ===
            'string') {
        let receipt;
        try { receipt = JSON.parse(body); }
        catch {
          response.writeHead(400).end();
          return;
        }
        if (receipt.request_cid !== nativeStoreTransferCid) {
          response.writeHead(400).end();
          return;
        }
        nativeStoreUses.set(useId, true);
        commitNativeStoreDestination(transferControl);
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify({
          requestCid: nativeStoreTransferCid,
          useId,
          complete: true,
        }));
        return;
      }
      if (request.method === 'POST' && parts[5] === 'cancel' && body === '') {
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify({
          requestCid: nativeStoreTransferCid,
          useId,
          cancelled: true,
        }));
        return;
      }
      response.writeHead(409).end();
      return;
    }
    if (request.url === nativeTransferBase + '/receipt' && request.method === 'POST') {
      const requestCid = request.headers['actql-transfer-cid'];
      const manifestCid = request.headers['actql-manifest-cid'];
      if (!nativeTransferCommitted || requestCid !== nativeTransferCid ||
          typeof requestCid !== 'string' || typeof manifestCid !== 'string') {
        response.writeHead(404).end();
        return;
      }
      try {
        const transfer = transferControl.admitAdmissionEnvelopeJson(body, requestCid, manifestCid,
          {maxChunks: 8, maxManifestBytes: 4096, maxReferencedBytes: 1048576n});
        const receipt = transferControl.prepareDestinationReceipt(transfer, 'native-destination-material');
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(transferControl.destinationReceiptJson(receipt));
      } catch {
        response.writeHead(400).end();
      }
      return;
    }
    if (request.url === nativeTransferBase && request.method === 'POST') {
      let envelope;
      try { envelope = JSON.parse(body); }
      catch {
        response.writeHead(400).end();
        return;
      }
      if (typeof envelope?.manifest !== 'string' ||
          typeof envelope?.request !== 'string' ||
          typeof request.headers['actql-transfer-cid'] !== 'string' ||
          typeof request.headers['actql-manifest-cid'] !== 'string') {
        response.writeHead(400).end();
        return;
      }
      let manifest;
      try { manifest = JSON.parse(envelope.manifest); }
      catch {
        response.writeHead(400).end();
        return;
      }
      const claimedCid = request.headers['actql-transfer-cid'];
      if (nativeTransferCid !== claimedCid) {
        nativeTransferCid = claimedCid;
        nativeTransferChunks = 0;
        nativeTransferManifest = manifest.chunks ?? [];
        nativeTransferCommitted = false;
        nativeTransferCommitReplyLost = false;
      }
      response.writeHead(201, {'content-type': 'application/json'});
      response.end(JSON.stringify({
        requestCid: nativeTransferCid,
        state: nativeTransferCommitted
          ? [3, 2, 0, 1, 0, 1, 1, 1, 1]
          : [0, 0, 0, 0, 0, 0, 0, 1, 0],
      }));
      return;
    }
    if (nativeTransferRequest && request.url !== nativeTransferBase) {
      const suffix = request.url!.slice(nativeTransferBase.length + 1);
      const parts = suffix.split('/');
      if (decodeURIComponent(parts[0] ?? '') !== nativeTransferCid) {
        response.writeHead(404).end();
        return;
      }
      if (request.method === 'PUT' && parts[1] === 'chunks') {
        const index = Number(parts[2]);
        const expected = nativeTransferManifest[index];
        const digest = `sha256:${createHash('sha256')
          .update(bodyBytes).digest('hex')}`;
        if (body === 'cancel-source' || expected === undefined ||
            index !== nativeTransferChunks ||
            BigInt(bodyBytes.byteLength) !== BigInt(expected.byte_length) ||
            digest !== expected.cid || request.headers['content-type'] !==
              'application/octet-stream') {
          response.writeHead(400).end();
          return;
        }
        nativeTransferChunks += 1;
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify({
          requestCid: nativeTransferCid,
          state: [0, 0, 0, 0, 0, 0, 0, 1, 0],
        }));
        return;
      }
      if (request.method === 'POST' && parts[1] === 'commit' &&
          nativeTransferChunks === nativeTransferManifest.length &&
          body === '') {
        nativeTransferCommitted = true;
        if (nativeTransferInjectLostReply &&
            nativeTransferManifest.length === 1 &&
            nativeTransferChunks === 1 && !nativeTransferCommitReplyLost) {
          nativeTransferCommitReplyLost = true;
          request.socket.destroy();
          return;
        }
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify({
          requestCid: nativeTransferCid,
          state: [3, 2, 0, 1, 0, 1, 1, 1, 1],
        }));
        return;
      }
      if (request.method === 'POST' && parts[1] === 'cancel' && body === '') {
        response.writeHead(200, {'content-type': 'application/json'});
        response.end(JSON.stringify({
          requestCid: nativeTransferCid,
          state: [2, 4, 0, 0, 1, 1, 1, 1, 0],
        }));
        return;
      }
      response.writeHead(409).end();
      return;
    }
    if (request.url === '/generic-put') {
      if (request.method !== 'PUT' || body !== 'chunk-a' ||
          request.headers['content-type'] !== 'application/octet-stream' ||
          request.headers['x-actql-test'] !== 'bounded-chunk') {
        response.writeHead(400).end();
        return;
      }
      response.writeHead(200, {'content-type': 'application/json'});
      response.end('{"stored":7}');
      return;
    }
    if (request.url === '/generic-post-empty') {
      if (request.method !== 'POST' || body !== '' ||
          request.headers['content-type'] !== 'application/json') {
        response.writeHead(400).end();
        return;
      }
      response.writeHead(200, {'content-type': 'application/json'});
      response.end('{"empty":true}');
      return;
    }
    if (request.url === '/probe' &&
        body !== '{"probe":true}' && body !== '{}') {
      response.writeHead(400).end();
      return;
    }
    if (request.url === '/probe') {
      response.writeHead(200, {'content-type': 'application/json'});
      response.end('{"accepted":true}');
      return;
    }
    if (request.url === '/outbound/poll') {
      if (body !== '{}') {
        response.writeHead(400).end();
        return;
      }
      outboundPolls += 1;
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(JSON.stringify(outboundPolls <= 2 ? {
        dispatch_request_cid: remoteRequestCid,
        input_binding_cid: remoteInputBindingCid,
        input_binding_json: remoteInputBindingBody,
        request_json: remoteRequestBody,
        version: 'actql-remote-poll-dispatch/0.1',
      } : {
        dispatch_request_cid: remoteRequestCid,
        request_json: remoteRequestBody,
        version: 'actql-remote-poll-query/0.1',
      }));
      return;
    }
    if (request.url === '/outbound/query') {
      if (body !== '{}') {
        response.writeHead(400).end();
        return;
      }
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(JSON.stringify({
        dispatch_request_cid: remoteRequestCid,
        request_json: remoteRequestBody,
        version: 'actql-remote-poll-query/0.1',
      }));
      return;
    }
    if (request.url === '/outbound/stale-poll') {
      if (body !== '{}') {
        response.writeHead(400).end();
        return;
      }
      observeStalePoll();
      await stalePollReleased;
      response.writeHead(200, {'content-type': 'application/json'});
      response.end(JSON.stringify({
        dispatch_request_cid: staleRemoteRequestCid,
        input_binding_cid: remoteInputBindingCid,
        input_binding_json: remoteInputBindingBody,
        request_json: staleRemoteRequestBody,
        version: 'actql-remote-poll-dispatch/0.1',
      }));
      return;
    }
    if (request.url === '/outbound/stale-observation') {
      let observation;
      try { observation = JSON.parse(body); }
      catch {
        response.writeHead(400).end();
        return;
      }
      if (observation.version !== 'actql-remote-dispatch-response/0.1' ||
          observation.dispatch_request_cid !== staleRemoteRequestCid ||
          observation.revision !== 0) {
        response.writeHead(400).end();
        return;
      }
      response.writeHead(200, {'content-type': 'application/json'});
      response.end('{"accepted":true}');
      return;
    }
    if (request.url === '/outbound/observation') {
      let observation;
      try { observation = JSON.parse(body); }
      catch {
        response.writeHead(400).end();
        return;
      }
      if (observation.version !== 'actql-remote-dispatch-response/0.1' ||
          observation.dispatch_request_cid !== remoteRequestCid ||
          observation.revision !== 0 ||
          JSON.stringify(observation.state) !== '[0,0,0,0,0]') {
        response.writeHead(400).end();
        return;
      }
      response.writeHead(200, {'content-type': 'application/json'});
      response.end('{"accepted":true}');
      return;
    }
    if (request.url === '/outbound/status-observation') {
      let observation;
      try { observation = JSON.parse(body); }
      catch {
        response.writeHead(400).end();
        return;
      }
      const status = observation.version ===
        'actql-remote-dispatch-status/0.1' &&
        observation.dispatch_request_cid === remoteRequestCid &&
        observation.revision === 0 &&
        JSON.stringify(observation.state) === '[0,0,0,0,0]' &&
        observation.evidence === null &&
        observation.subject === null &&
        observation.measurement === null;
      const notSeen = observation.version ===
        'actql-remote-dispatch-not-seen/0.1' &&
        (observation.dispatch_request_cid === remoteRequestCid ||
          observation.dispatch_request_cid === notSeenRequestCid);
      if (!status && !notSeen) {
        response.writeHead(400).end();
        return;
      }
      response.writeHead(200, {'content-type': 'application/json'});
      response.end('{"accepted":true}');
      return;
    }
    let dispatchCid;
    try {
      JSON.parse(body);
      dispatchCid = `sha256:${createHash('sha256').update(body).digest('hex')}`;
    } catch {
      response.writeHead(400).end();
      return;
    }
    if (request.url === '/remote/foreign') {
      dispatchCid = `sha256:${'f'.repeat(64)}`;
    }
    response.writeHead(200, {'content-type': 'application/json'});
    response.end(JSON.stringify({
      version: request.url === '/remote/query' ||
          request.url === '/remote/foreign'
        ? 'actql-remote-dispatch-status/0.1'
        : 'actql-remote-dispatch-response/0.1',
      dispatch_request_cid: dispatchCid,
      revision: 0,
      state: [0, 0, 0, 0, 0],
      ...(request.url === '/remote/query' ||
          request.url === '/remote/foreign'
        ? {evidence: null, subject: null, measurement: null}
        : {}),
    }));
  });
  server.listen(0, nativeHttpHost);
  await once(server, 'listening');
  const address = server.address();
  if (address === null || typeof address === 'string') {
    throw new Error('native HTTP test listener has no TCP address');
  }
  const nativeHttpOrigin = `https://${nativeHttpHost}:${address.port}`;
  if (focus === 'adopted-mtls') {
    const library = process.env.ACTQL_TEST_NATIVE_HTTP_LIBRARY;
    assert(library, 'The selected fixed Native HTTP component is required');
    openssl('x509', '-req', '-in', 'server.csr', '-CA', 'ca.crt', '-CAkey', 'ca.key',
      '-CAcreateserial', '-out', 'alternate-server.crt', '-days', '1', '-extfile', 'server.ext');
    const serverLeaf = new X509Certificate(await readFile(join(root, 'server.crt')));
    const alternateLeaf = new X509Certificate(await readFile(join(root, 'alternate-server.crt')));
    assert.notEqual(serverLeaf.fingerprint256, alternateLeaf.fingerprint256);
    assert.equal(serverLeaf.publicKey.export({type: 'spki', format: 'pem'}),
      alternateLeaf.publicKey.export({type: 'spki', format: 'pem'}));
    const child = spawn(process.execPath, ['--input-type=module', '-e',
      "import {runFocusedTests} from './scripts/test-execution.mjs'; " +
      "process.exitCode=runFocusedTests('moon',['--target','native'," +
      "'src/platform_native/http_client/http_client_wbtest.mbt'," +
      "'--filter','adopted mTLS borrows PEM and pins the leaf before one HTTP send']," +
      "{cwd:process.cwd(),timeout:180000,expectedTests:1,requireAllPassed:true});"], {
      cwd: new URL('../', import.meta.url), stdio: 'inherit',
      env: {...process.env,
        ACTQL_TEST_NATIVE_HTTP_LIBRARY: library,
        ACTQL_TEST_NATIVE_HTTP_URL: nativeHttpOrigin,
        ACTQL_TEST_ADOPTED_MTLS_ROOT: root,
        ACTQL_TEST_ADOPTED_MTLS_PIN: serverLeaf.fingerprint256,
        ACTQL_TEST_ADOPTED_MTLS_SAME_KEY_PIN: alternateLeaf.fingerprint256,
      },
    });
    const [code, signal] = await once(child, 'exit');
    assert.equal(code, 0, `adopted mTLS physical test failed: ${code ?? signal}`);
    assert.deepEqual(adoptedMtlsRequests, ['/adopted-mtls', '/adopted-mtls-disconnect']);
    console.log('Adopted mTLS sent once per request; pin and CA failures sent zero, redirect and lost reply sent no retry.');
    break verification;
  }

  let effectReviewOrigin;
  if (focus === undefined || focus === 'core-source' || focus.startsWith('resident-review-')) {
    const review = nativeEffectReviewFixture('Bearer native-secret');
    // Review upload uses its original bearer Client, not the separate mTLS
    // transport peer. Keep its same secret/CA and existing server cleanup.
    effectReviewServer = createServer({key: await readFile(join(root, 'server.key')),
      cert: await readFile(join(root, 'server.crt'))}, (request, response) => {
      if (!review.handle(request, response)) response.writeHead(404).end();
    });
    effectReviewServer.listen(0, nativeHttpHost);
    await once(effectReviewServer, 'listening');
    effectReviewOrigin = `https://${nativeHttpHost}:${(effectReviewServer.address() as AddressInfo).port}`;
  }
  bearerServers = await startNativeBearerServers({
    host: nativeHttpHost,
    key: await readFile(join(root, 'server.key')),
    cert: await readFile(join(root, 'server.crt')),
    root,
    allowLocalEffectRejection: true,
    allowCredentialReturn: true,
    allowEffectCreate: focus === undefined || focus === 'core-source' || focus === 'resident-review-write' ||
      focus === 'resident-review-regressions',
  });
  effectCheckpointServer = await startNativeEffectCheckpointServer({
    host: nativeHttpHost, key: await readFile(join(root, 'server.key')),
    cert: await readFile(join(root, 'server.crt')), ca: await readFile(join(root, 'ca.crt')),
  });
  const compilerScope = ['http-packages', 'http-controls'].includes(focus!)
    ? prepareNativeHttpCompilerScope(fileURLToPath(new URL('../', import.meta.url)), root) : undefined;
  const nativeBuildRoot = compilerScope?.targetDirectory ?? fileURLToPath(new URL('../_build', import.meta.url));
  const moon = compilerScope?.moon ?? join(
    process.env.MOON_HOME ?? '',
    'bin',
    'moon',
  );
  const library = process.env.ACTQL_TEST_NATIVE_HTTP_LIBRARY ??
    (process.platform === 'darwin'
      ? '/usr/lib/libcurl.4.dylib'
      : 'libcurl.so.4');
  const cryptoLibrary = process.env.ACTQL_TEST_NATIVE_CRYPTO_LIBRARY ??
    (process.platform === 'darwin'
      ? [
          '/opt/homebrew/opt/openssl@3/lib/libcrypto.3.dylib',
          '/usr/local/opt/openssl@3/lib/libcrypto.3.dylib',
        ].find(existsSync) ?? 'libcrypto.3.dylib'
      : 'libcrypto.so.3');
  const sqliteLibrary = process.env.ACTQL_TEST_NATIVE_SQLITE_LIBRARY ??
    (process.platform === 'darwin'
      ? '/usr/lib/libsqlite3.dylib'
      : 'libsqlite3.so.0');
  // The construction fixture needs a real non-curl handle before its missing
  // symbol and lost-unload observations. Use the same selected SQLite input;
  // this is no replacement HTTP backend or successful Library retirement.
  const nonCurlLibrary = process.env.ACTQL_TEST_NATIVE_HTTP_NON_CURL_LIBRARY ??
    sqliteLibrary;
  const targetTriple = process.platform === 'darwin' && process.arch === 'arm64'
    ? 'aarch64-apple-darwin'
    : process.platform === 'linux' && process.arch === 'x64'
      ? 'x86_64-unknown-linux-gnu'
      : undefined;
  if (targetTriple === undefined) {
    throw new Error(
      `unsupported native HTTP test target ${process.platform}/${process.arch}`,
    );
  }
  const runCheckpointControlReplay = async (environment: NodeJS.ProcessEnv) => {
    // Both replay cases borrow the existing Client/Slot cleanup fixture. Keep
    // its fresh Slot directory under this invocation's original cleanup root.
    const executorSlotRoot = await mkdtemp(join(root, 'checkpoint-executor-slot-'));
    const selectedEnvironment = {...environment,
      ...nativeHttpLifetimeFixture(executorSlotRoot),
      ACTQL_TEST_NATIVE_EXECUTOR_SLOT_ROOT: executorSlotRoot};
    const selected = ['--target', 'native', '--jobs', '1',
      'src/cmd/native_remote_resident_site/effect_checkpoint_replay_wbtest.mbt'];
    // Prepare only this exact Native test input before its finite replay timer.
    // Compilation is not protocol execution or a nonzero-test pass. The later
    // original command reuses these unchanged inputs and retains its 90s bound.
    const started = performance.now();
    console.error('Native Checkpoint control compile started');
    execFileSync(moon, ['test', ...selected, '--build-only'], {
      cwd: new URL('../', import.meta.url), env: selectedEnvironment, stdio: 'inherit',
      timeout: 600_000,
    });
    console.error(`Native Checkpoint control compile complete (${Math.round(performance.now() - started)}ms)`);
    const child = spawn(process.execPath, ['--input-type=module', '-e',
      "import {runFocusedTests} from './scripts/test-execution.mjs'; " +
      "process.exitCode=runFocusedTests('moon',JSON.parse(process.argv[1])," +
      "{cwd:process.cwd(),timeout:90000});", JSON.stringify(selected)], {
      cwd: new URL('../', import.meta.url), stdio: 'inherit', env: selectedEnvironment,
    });
    const [code, signal] = await once(child, 'exit');
    if (code !== 0) {
      throw new Error(`native Checkpoint control replay failed: ${code ?? signal}`);
    }
  };
  if (focus === 'core-http') {
    const args = nativeCoreHttpArguments(JSON.parse(process.env.ACTQL_TEST_NATIVE_CORE_HTTP_ARGS!));
    const expectedTests = Number(process.env.ACTQL_TEST_NATIVE_CORE_HTTP_COUNT);
    assert(Number.isSafeInteger(expectedTests) && expectedTests > 0,
      'Original compiler-owned HTTP case count required');
    await writeFile(join(root, 'credential.secret'), 'native-secret\n', {mode: 0o600});
    const child = spawn(process.execPath, ['--input-type=module', '-e',
      "import {runFocusedTests} from './scripts/test-execution.mjs'; " +
      "process.exitCode=runFocusedTests('moon',['--target','native',...JSON.parse(process.argv[1])]," +
      "{cwd:process.cwd(),timeout:300000,expectedTests:Number(process.argv[2])});",
      JSON.stringify(args), String(expectedTests)], {
      cwd: new URL('../', import.meta.url), stdio: 'inherit',
      env: {...process.env,
        ACTQL_TEST_NATIVE_HTTP_LIBRARY: library,
        ACTQL_TEST_NATIVE_HTTP_NON_CURL_LIBRARY: nonCurlLibrary,
        ACTQL_TEST_NATIVE_HTTP_URL: nativeHttpOrigin,
        ACTQL_TEST_NATIVE_HTTP_CA: join(root, 'ca.crt'),
        ACTQL_TEST_NATIVE_HTTP_CERT: join(root, 'client.crt'),
        ACTQL_TEST_NATIVE_HTTP_KEY: join(root, 'client.key'),
        ACTQL_TEST_NATIVE_HTTP_SECRET: join(root, 'credential.secret'),
        ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
        ACTQL_TEST_NATIVE_CREDENTIAL_JOURNAL: join(root, 'credential.sqlite'),
        ACTQL_TEST_NATIVE_HTTP_BEARER_URL: bearerServers.origin,
        ACTQL_TEST_NATIVE_HTTP_BEARER_FOREIGN_URL: bearerServers.foreignOrigin,
        ACTQL_TEST_NATIVE_HTTP_BEARER_ROOT: bearerServers.directory,
        ACTQL_TEST_NATIVE_HTTP_BAD_CERT: join(root, 'foreign-client.crt'),
        ACTQL_TEST_NATIVE_HTTP_BAD_KEY: join(root, 'foreign-client.key')},
    });
    const [code, signal] = await once(child, 'exit');
    assert.equal(code, 0, `Native Core HTTP profile failed: ${code ?? signal}`);
    break verification;
  }
  if (focus === 'effect-control-replay') {
    await runCheckpointControlReplay({
      ...process.env,
      ACTQL_TEST_NATIVE_HTTP_LIBRARY: library,
      ACTQL_TEST_NATIVE_HTTP_CA: join(root, 'ca.crt'),
      ACTQL_TEST_NATIVE_HTTP_CERT: join(root, 'client.crt'),
      ACTQL_TEST_NATIVE_HTTP_KEY: join(root, 'client.key'),
      ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
      ACTQL_TEST_NATIVE_SQLITE_ROOT: sqliteRoot,
      ACTQL_TEST_NATIVE_EFFECT_CHECKPOINT_URL: effectCheckpointServer.origin,
      ACTQL_REQUIRE_NATIVE_EFFECT_REPLAY_TESTS: '1',
    });
    break verification;
  }
  if (focus === 'site-cli-controls') {
    await testNativeRemoteSiteControls({
      moon, nativeBuildRoot, repository: new URL('../', import.meta.url), root,
      sqliteLibrary, library, nativeHttpOrigin, remoteRequestCid,
      stalePollObserved, releaseStalePoll,
    });
    console.log('Native Site CLI query and stale-generation controls passed.');
    break verification;
  }
  if (focus === 'remote-client-poll') {
    // Reuse the real HTTPS peer and authored dispatch above. The child keeps
    // this event loop free to serve mTLS while enforcing nonzero test execution.
    const child = spawn(process.execPath, ['--input-type=module', '-e',
      "import {runFocusedTests} from './scripts/test-execution.mjs'; " +
      "process.exitCode=runFocusedTests('moon',['--target','native'," +
      "'src/platform_native/remote_client/client_native_wbtest.mbt'," +
      "'--filter','native Site polls outbound and durably accepts before acknowledgement']," +
      "{cwd:process.cwd(),timeout:60000});"], {
      cwd: new URL('../', import.meta.url), stdio: 'inherit',
      env: {
        ...process.env,
        ACTQL_TEST_NATIVE_HTTP_LIBRARY: library,
        ACTQL_TEST_NATIVE_HTTP_URL: nativeHttpOrigin,
        ACTQL_TEST_NATIVE_HTTP_CA: join(root, 'ca.crt'),
        ACTQL_TEST_NATIVE_HTTP_CERT: join(root, 'client.crt'),
        ACTQL_TEST_NATIVE_HTTP_KEY: join(root, 'client.key'),
        ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
        ACTQL_TEST_NATIVE_REMOTE_JOURNAL: join(root, 'coordinator.sqlite'),
      },
    });
    const [code, signal] = await once(child, 'exit');
    assert.equal(code, 0, `focused native HTTP test failed: ${code ?? signal}`);
    assert.deepEqual(focusedRequests, [
      '/outbound/poll', '/outbound/query', '/probe', '/outbound/observation',
      '/outbound/status-observation', '/outbound/status-observation',
    ]);
    break verification;
  }
  if (focus === 'http-constructor-retirement') {
    // Original constructor/current/cleanup cases only. The selected image
    // determines its actual TLS retirement expectation; no product fallback.
    for (const selected of [
      'HTTP partial path acquisition retains original metadata through cleanup failure',
      'HTTP constructor cleanup reply loss observes the same retired metadata before acknowledgement',
      'ready HTTP Library retirement waits for its original Client and refuses new children',
    ]) {
      const child = spawn(process.execPath, ['--input-type=module', '-e',
        "import {runFocusedTests} from './scripts/test-execution.mjs'; " +
        "process.exitCode=runFocusedTests('moon',['--target','native','--jobs','1'," +
        "'src/platform_native/http_client/construction_custody_native_wbtest.mbt'," +
        "'--filter',process.argv[1]],{cwd:process.cwd(),timeout:120000});",
        selected], {
        cwd: new URL('../', import.meta.url), stdio: 'inherit',
        env: {...process.env, ACTQL_TEST_NATIVE_HTTP_LIBRARY: library},
      });
      const [code, signal] = await once(child, 'exit');
      assert.equal(code, 0,
        `focused HTTP constructor retirement failed: ${selected}: ${code ?? signal}`);
    }
    break verification;
  }
  if (focus === 'http-symbol-unload') {
    // Execute only the original missing-symbol/lost-unload case. No Common,
    // DuckDB, Resident or other package supplier is built or run.
    const child = spawn(process.execPath, ['--input-type=module', '-e',
      "import {runFocusedTests} from './scripts/test-execution.mjs'; " +
      "process.exitCode=runFocusedTests('moon',['--target','native','--jobs','1'," +
      "'src/platform_native/http_client/construction_custody_native_wbtest.mbt'," +
      "'--filter','failed HTTP symbol load retains unknown unload without repeating a consumed handle']," +
      "{cwd:process.cwd(),timeout:120000});"], {
      cwd: new URL('../', import.meta.url), stdio: 'inherit',
      env: {
        ...process.env,
        ACTQL_TEST_NATIVE_HTTP_NON_CURL_LIBRARY: nonCurlLibrary,
      },
    });
    const [code, signal] = await once(child, 'exit');
    assert.equal(code, 0,
      `focused HTTP symbol-unload test failed: ${code ?? signal}`);
    break verification;
  }
  if (focus === 'http-retirement') {
    // This exact file uses only the original HTTPS peer and selected libcurl.
    // No Common, DuckDB, Resident or other package supplier is built or run.
    await writeFile(join(root, 'credential.secret'), 'native-secret\n', {mode: 0o600, flag: 'wx'});
    const dns = createSocket('udp4');
    const dnsObservations = new Map();
    dns.on('message', query => {
      assert.equal(query.readUInt16BE(4), 1, 'The original DNS query has one question');
      // These exact names use a single uncompressed question. Hold the
      // answer until the original Client has retired, without a timeout reply.
      const cancelName = Buffer.from('0663616e63656c056d6f64656c047465737400', 'hex');
      const timeoutName = Buffer.from('0774696d656f7574056d6f64656c047465737400', 'hex');
      const matchName = (name: Buffer) => query.length >= 12 + name.length + 4 &&
        query.subarray(12, 12 + name.length).equals(name);
      const scenario = matchName(cancelName) ? 'cancel' : matchName(timeoutName) ? 'timeout' : undefined;
      assert(scenario, 'DNS peer received a foreign question');
      if (!dnsObservations.has(scenario)) {
        dnsObservations.set(scenario, writeFile(join(root, `${scenario}-dns`), '', {flag: 'wx'}));
      }
    });
    dns.bind(0, '127.0.0.1');
    await once(dns, 'listening');
    const pendingDnsConnections: (string | undefined)[] = [];
    const dnsDestination = createNetServer(socket => {
      pendingDnsConnections.push(socket.remoteAddress);
      socket.destroy();
    });
    dnsDestination.listen(0, '127.0.0.1');
    await once(dnsDestination, 'listening');
    let projectedConnections = 0;
    const providerRequests: string[] = [];
    const projectedPeer = createServer({
      key: await readFile(join(root, 'server.key')),
      cert: await readFile(join(root, 'server.crt')),
    }, async (request, response) => {
      if (request.url === '/incremental-complete') {
        await observeIncremental(request, response);
        return;
      }
      const path = request.url;
      assert(path === '/projected-anthropic' || path === '/projected-gemini',
        'Unexpected projected request');
      const anthropic = path === '/projected-anthropic';
      const credentialName = anthropic ? 'x-api-key' : 'x-goog-api-key';
      const rawNames = request.rawHeaders.filter((_, index) => index % 2 === 0).map(name => name.toLowerCase());
      assert.equal(rawNames.filter(name => name === credentialName).length, 1);
      assert.equal(request.headers[credentialName], 'native-secret');
      assert.equal(request.headers[anthropic ? 'x-goog-api-key' : 'x-api-key'], undefined);
      assert.equal(request.headers.authorization, undefined);
      assert.equal(request.headers['anthropic-version'], anthropic ? '2023-06-01' : undefined);
      assert.equal(request.headers['content-type'], 'application/json');
      assert.equal(request.method, 'POST');
      let body = '';
      for await (const chunk of request) body += chunk;
      assert.equal(body, '{"original":true}');
      providerRequests.push(path);
      response.writeHead(200, {'content-type': 'application/json'});
      response.end('{}');
    });
    projectedPeer.on('secureConnection', () => { projectedConnections++; });
    projectedPeer.listen(0, nativeHttpHost);
    await once(projectedPeer, 'listening');
    try {
      const child = spawn(process.execPath, ['--input-type=module', '-e',
        "import {runFocusedTests} from './scripts/test-execution.mjs'; " +
        "process.exitCode=runFocusedTests('moon',['--target','native','--jobs','1'," +
        "'src/platform_native/http_client/transport_retirement_native_wbtest.mbt']," +
        "{cwd:process.cwd(),timeout:120000});"], {
        cwd: new URL('../', import.meta.url), stdio: 'inherit',
        env: {
          ...process.env,
          ACTQL_TEST_NATIVE_HTTP_LIBRARY: library,
          ACTQL_TEST_NATIVE_HTTP_URL: nativeHttpOrigin,
          ACTQL_TEST_NATIVE_HTTP_PROJECTED_URL:
            `https://${nativeHttpHost}:${(projectedPeer.address() as AddressInfo).port}`,
          ACTQL_TEST_NATIVE_HTTP_CA: join(root, 'ca.crt'),
          ACTQL_TEST_NATIVE_HTTP_CERT: join(root, 'client.crt'),
          ACTQL_TEST_NATIVE_HTTP_KEY: join(root, 'client.key'),
          ACTQL_TEST_NATIVE_HTTP_SECRET: join(root, 'credential.secret'),
          ACTQL_TEST_NATIVE_HTTP_INCREMENTAL_ROOT: root,
          ACTQL_TEST_NATIVE_HTTP_DNS_PORT: String(dns.address().port),
          ACTQL_TEST_NATIVE_HTTP_TLS_PORT: String((dnsDestination.address() as AddressInfo).port),
        },
      });
      const [code, signal] = await once(child, 'exit');
      assert.equal(code, 0,
        `focused HTTP retirement tests failed: ${code ?? signal}`);
      await Promise.all(dnsObservations.values());
      assert.deepEqual(pendingDnsConnections, [], 'DNS stop reached no TCP/TLS destination');
      if (incrementalRequests.length === 0) {
        assert.equal(projectedConnections, 0);
        assert.deepEqual(providerRequests, []);
        assert.equal(dnsObservations.size, 0);
        assert.notEqual(process.env.ACTQL_TEST_NATIVE_HTTP_EXPECT_CARES, '1');
      } else {
        assert.equal(projectedConnections, 3);
        assert.deepEqual(providerRequests, ['/projected-anthropic', '/projected-gemini']);
        assert.deepEqual(incrementalRequests, ['/incremental-complete', '/incremental-stop']);
        assert.deepEqual([...dnsObservations.keys()], ['cancel', 'timeout']);
        let timeout;
        try {
          await Promise.race([incrementalStop.promise, new Promise((_, reject) => {
            timeout = setTimeout(() => reject(new Error('Original cancelled HTTPS peer did not close')), 2500);
          })]);
        } finally {
          clearTimeout(timeout);
        }
      }
    } finally {
      dns.close();
      dnsDestination.close();
      projectedPeer.close();
      await Promise.all([once(dns, 'close'), once(dnsDestination, 'close'), once(projectedPeer, 'close')]);
    }
    break verification;
  }
  const portableCorePath = prepareNativeResidentPortableCore(fileURLToPath(new URL('../', import.meta.url)), {
    prepare: () => execFileSync(moon, [
      ...nativeResidentPortableCoreBuildArgs,
      ...(focus?.startsWith('resident-review-') ? ['--jobs', '2'] : []),
    ], {cwd: new URL('../', import.meta.url), encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']}),
    preparation: focus?.startsWith('resident-review-') ? null : process.env.ACTQL_TEST_NATIVE_PORTABLE_RUNTIME_PREPARATION
  });
  const moonModule: import('./fixtures/source-program.fixture.mjs').FixtureTaskIssuer &
    Parameters<typeof remoteBundleControl>[0] & Parameters<typeof remoteCredentialControl>[0] &
    Parameters<typeof bindRemoteSiteControl>[0] & Parameters<typeof remoteTransferControl>[0] =
    await import(pathToFileURL(portableCorePath).href);
  const runtimeControl = remoteBundleControl(moonModule);
  const credentialControl = remoteCredentialControl(moonModule);
  remoteSiteControl = bindRemoteSiteControl(moonModule);
  const transferControl = remoteTransferControl(moonModule);
  const runtimeKeys = generateKeyPairSync('ed25519');
  const credentialKeys = generateKeyPairSync('ed25519');
  const credentialGrant = credentialControl.prepare({
    issuerAuthority: 'credential-authority-a',
    principal: 'principal-a',
    namespaceId: 'namespace-a',
    environment: 'test',
    siteKey: 'site-a',
    siteGeneration: 2,
    runtimeBundleCid: `sha256:${'a'.repeat(64)}`,
    connectorRegistration: 'http-source',
    connectorRevision: 'http-source/1',
    resourceOrigin: nativeHttpOrigin,
    operation: 'records:read',
    runInvocationCid: `sha256:${'b'.repeat(64)}`,
    taskAttempt: 3,
    dispatchRequestCid: `sha256:${'c'.repeat(64)}`,
    expiresUnixMilliseconds: 2000000000000n,
    maxUses: 1,
  });
  const credentialEnvelope = signRemoteCredentialGrant(
    credentialGrant,
    credentialControl,
    {keyId: 'credential-key-a', privateKey: credentialKeys.privateKey},
  );
  const credentialPublicKey = credentialKeys.publicKey.export({
    type: 'spki',
    format: 'pem',
  });
  const productCredentialGrant = credentialControl.prepare({
    issuerAuthority: 'credential-authority-a',
    principal: 'principal-a',
    namespaceId: 'namespace-a',
    environment: 'test',
    siteKey: 'site-a',
    siteGeneration: 2,
    runtimeBundleCid: `sha256:${'a'.repeat(64)}`,
    connectorRegistration: 'http-source',
    connectorRevision: 'http-source/1',
    resourceOrigin: nativeHttpOrigin,
    operation: 'records:read',
    runInvocationCid: `sha256:${'b'.repeat(64)}`,
    taskAttempt: 3,
    dispatchRequestCid: `sha256:${'c'.repeat(64)}`,
    expiresUnixMilliseconds: 2000000000000n,
    maxUses: 2,
  });
  const productCredentialEnvelope = signRemoteCredentialGrant(
    productCredentialGrant,
    credentialControl,
    {keyId: 'credential-key-a', privateKey: credentialKeys.privateKey},
  );
  const runtimeComponent = Buffer.from('native-runtime');
  const runtimeManifest = runtimeControl.prepare({
    issuerAuthority: 'bundle-authority-a',
    bundleName: 'native-runtime',
    revision: 'native/1',
    targetTriple,
    componentCid: `sha256:${createHash('sha256')
      .update(runtimeComponent).digest('hex')}`,
    componentBytes: BigInt(runtimeComponent.byteLength),
    connectorRegistration: 'local',
    connectorRevision: 'local/1',
    strategyRevision: 'strategy/1',
  });
  const runtimeEnvelope = signRemoteRuntimeBundle(
    runtimeManifest,
    runtimeControl,
    {keyId: 'key-a', privateKey: runtimeKeys.privateKey},
  );
  const siteCertificate = await readFile(join(root, 'client.crt'));
  standardGateway = await startAdoptedHttpsOutboundSiteGateway({
    host: nativeHttpHost,
    key: await readFile(join(root, 'server.key'), 'utf8'),
    cert: await readFile(join(root, 'server.crt'), 'utf8'),
    ca: await readFile(join(root, 'ca.crt'), 'utf8'),
    peers: [{fingerprint: new X509Certificate(siteCertificate).fingerprint256,
      site_key: 'native-standard-transfer-site', site_generation: 1}],
  }, {control: remoteSiteControl});
  const testEnvironment = {
    ...process.env,
    ...(compilerScope?.environment ?? {}),
    ...(focus === undefined || focus === 'http-packages' || focus === 'http-controls' || focus === 'core-source' || focus === 'resident-review-write' ||
        focus === 'resident-review-regressions'
      ? {ACTQL_TEST_NATIVE_EFFECT_CREATE_FIXTURE: '1'} : {}),
    ...(effectReviewOrigin ? {
      ACTQL_TEST_EFFECT_REVIEW_REPORT_FIXTURE_URL: effectReviewOrigin + '/fixture/effect-review-report',
      ACTQL_TEST_EFFECT_REVIEW_UPLOAD_FIXTURE_URL: effectReviewOrigin + '/fixture/effect-review',
      ACTQL_TEST_EFFECT_RESOLUTION_FIXTURE_URL: effectReviewOrigin + '/fixture/effect-resolution',
    } : {}),
    ACTQL_TEST_NATIVE_HTTP_LIBRARY: library,
    ACTQL_TEST_NATIVE_HTTP_NON_CURL_LIBRARY: nonCurlLibrary,
    ACTQL_TEST_NATIVE_CRYPTO_LIBRARY: cryptoLibrary,
    ACTQL_TEST_NATIVE_CRYPTO_MISSING_LIBRARY: join(root, 'missing-crypto-library'),
    ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_ROOT: nativePackageStoreRoot(root),
    ACTQL_TEST_NATIVE_HTTP_URL: nativeHttpOrigin,
    ACTQL_TEST_NATIVE_EFFECT_CHECKPOINT_URL: effectCheckpointServer.origin,
    ACTQL_TEST_NATIVE_HTTP_CA: join(root, 'ca.crt'),
    ACTQL_TEST_NATIVE_HTTP_CERT: join(root, 'client.crt'),
    ACTQL_TEST_NATIVE_HTTP_KEY: join(root, 'client.key'),
    ACTQL_TEST_NATIVE_POLICY_CLOCK: join(root, 'placement-policy-clock.sqlite'),
    ACTQL_TEST_NATIVE_HTTP_SECRET: join(root, 'credential.secret'),
    ACTQL_TEST_NATIVE_HTTP_INCREMENTAL_ROOT: root,
    ACTQL_TEST_NATIVE_HTTP_BEARER_URL: bearerServers.origin,
    ACTQL_TEST_NATIVE_HTTP_BEARER_FOREIGN_URL: bearerServers.foreignOrigin,
    ACTQL_TEST_NATIVE_HTTP_BEARER_ROOT: bearerServers.directory,
    ACTQL_TEST_NATIVE_HTTP_BAD_CERT: join(root, 'foreign-client.crt'),
    ACTQL_TEST_NATIVE_HTTP_BAD_KEY: join(root, 'foreign-client.key'),
    ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
    ACTQL_TEST_NATIVE_REMOTE_JOURNAL: join(root, 'coordinator.sqlite'),
    ACTQL_TEST_NATIVE_CREDENTIAL_JOURNAL: join(root, 'credential.sqlite'),
    ACTQL_TEST_NATIVE_SQLITE_ROOT: sqliteRoot,
    ACTQL_TEST_NATIVE_STORE_ROOT: storeRoot,
    ACTQL_TEST_NATIVE_RETAINED_TASK_ROOT: retainedTaskRoot,
    ACTQL_TEST_DUCKDB_LIBRARY: nativeTestDuckDBLibrary,
    // Native DuckDB tests fail instead of skipping when a variable is missing.
    ACTQL_REQUIRE_NATIVE_DUCKDB_TESTS: '1',
    ACTQL_TEST_NATIVE_MULTI_STORE_ROOT: multiBundleStoreRoot,
    ACTQL_TEST_NATIVE_REMOTE_STANDARD_ROOT: standardRoot,
    ACTQL_TEST_NATIVE_REMOTE_TRANSFER_STANDARD_ROOT: transferStandardRoot,
    ACTQL_TEST_NATIVE_REMOTE_PUBLICATION_ROOT: remotePublicationRoot,
    ACTQL_TEST_NATIVE_REMOTE_GATEWAY_ORIGIN: standardGateway.origin,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_TARGET: targetTriple,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY:
      runtimeKeys.publicKey.export({type: 'spki', format: 'pem'}) as string,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY: runtimeEnvelope.body,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID:
      runtimeEnvelope.runtimeBundleCid,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE: runtimeEnvelope.signature,
  };
  await writeFile(
    testEnvironment.ACTQL_TEST_NATIVE_HTTP_SECRET,
    'native-secret\n',
    {mode: 0o600},
  );
  await writeFile(
    join(root, 'credential-grant.json'),
    productCredentialEnvelope.body,
  );
  await writeFile(
    join(root, 'credential-grant.signature'),
    productCredentialEnvelope.signature,
  );
  await writeFile(join(root, 'credential-authority.pem'), credentialPublicKey);
  if (focus === 'core-source') {
    const args = JSON.parse(process.env.ACTQL_TEST_NATIVE_CORE_SOURCE_ARGS!);
    const expectedTests = Number(process.env.ACTQL_TEST_NATIVE_CORE_SOURCE_COUNT);
    assert(Array.isArray(args) && args.every(value => typeof value === 'string'));
    assert.deepEqual(args.filter(value => value.startsWith('src/')),
      ['src/platform_native/remote_resident_source_compute_tests']);
    assert(!args.some(value => ['--target','--filter','--index','--doc-index','-f','-i'].some(
      option => value === option || value.startsWith(option+'='))),
      'Core Source fixture requires the complete original package and Native target');
    assert(Number.isSafeInteger(expectedTests) && expectedTests > 0,
      'Original compiler-owned Source case count required');
    const child = spawn(process.execPath, ['--input-type=module', '-e',
      "import {runFocusedTests} from './scripts/test-execution.mjs'; " +
      "process.exitCode=runFocusedTests('moon',['--target','native',...JSON.parse(process.argv[1])]," +
      "{cwd:process.cwd(),timeout:3600000,expectedTests:Number(process.argv[2])});",
      JSON.stringify(args), String(expectedTests)], {
      cwd: new URL('../', import.meta.url), stdio: 'inherit',
      // Same original Source-package environment as the full Native HTTP loop.
      env: {...nativeCoreSourceCompilerEnvironment(args,
        fileURLToPath(new URL('../', import.meta.url)), root, testEnvironment),
        ACTQL_TEST_NATIVE_STORE_ROOT: nativePackageStoreRoot(root),
        ACTQL_TEST_NATIVE_SALESFORCE_HTTP_LIBRARY: library,
        ACTQL_TEST_NATIVE_SALESFORCE_HTTP_CA: join(root, 'ca.crt'),
        ACTQL_TEST_NATIVE_SALESFORCE_HTTP_SECRET: join(bearerServers.directory, 'control'),
        ACTQL_TEST_NATIVE_SALESFORCE_HTTP_URL: bearerServers.origin},
    });
    const [code, signal] = await once(child, 'close');
    assert.equal(code, 0, `Native Core Source fixture failed: ${code ?? signal}`);
    // Same physical Source-package oracles as the full HTTP loop below.
    assert.deepEqual(bearerServers.effectTargets(), {reads: 3, writes: 1});
    assert.deepEqual(bearerServers.effectCreatedValues(),
      [{Id: '001000000000001AAA', Count__c: 3}]);
    break verification;
  }
  if (focus?.startsWith('resident-review-')) {
    // Use the same peers, signed bundle and physical roots as the full CI
    // harness. Each original case runs once in its own process/Store namespace.
    const selected = [
      ['resident-review-local', 'local_client_source_wbtest.mbt',
        'Native Local original sole-view completion retains its journal through Source Result and cleanup'],
      ['resident-review-provider', 'acquisition_runtime_wbtest.mbt',
        'Effect original holders retain physical Provider review and Checkpoint without reacquisition'],
      ['resident-review-checkpoint', 'acquisition_runtime_wbtest.mbt',
        'original completion-free Source and consumer persist mapped-create review through Store loss and cleanup retry'],
      ['resident-review-write', 'acquisition_runtime_wbtest.mbt',
        'original completion-free mapped-create approval retains one physical write through response custody loss'],
    ];
    for (const [selectedFocus, file, name] of selected) {
      if (focus !== 'resident-review-regressions' && focus !== selectedFocus) continue;
      const child: ChildProcess = spawn(process.execPath, ['--input-type=module', '-e',
        "import {runFocusedTests} from './scripts/test-execution.mjs'; " +
        "process.exitCode=runFocusedTests('moon',['--target','native','--jobs','1'," +
        "'src/platform_native/remote_resident_source_compute_tests/'+process.argv[1]," +
        "'--filter',process.argv[2]],{cwd:process.cwd(),timeout:600000});", file, name], {
        cwd: new URL('../', import.meta.url), stdio: 'inherit',
        env: {...testEnvironment,
          ACTQL_TEST_NATIVE_STORE_ROOT: nativePackageStoreRoot(root),
          ACTQL_TEST_NATIVE_SALESFORCE_HTTP_LIBRARY: library,
          ACTQL_TEST_NATIVE_SALESFORCE_HTTP_CA: join(root, 'ca.crt'),
          ACTQL_TEST_NATIVE_SALESFORCE_HTTP_SECRET: join(bearerServers.directory, 'control'),
          ACTQL_TEST_NATIVE_SALESFORCE_HTTP_URL: bearerServers.origin},
      });
      const [code, signal] = await once(child, 'exit') as [number | null, NodeJS.Signals | null];
      assert.equal(code, 0, `focused Resident review failed: ${name}: ${code ?? signal}`);
    }
    break verification;
  }
  let schemaReplyLoss: ReturnType<typeof nativeSchemaReplyLossFixture> | undefined;
  const schemaFixtureRepository = fileURLToPath(new URL('../', import.meta.url));
  for (const packagePath of focus === 'http-controls' ? [] : [
    'src/platform_native/filesystem',
    'src/platform_native/sqlite',
    'src/platform_native/publication_store',
    'src/platform_native/run_publication',
    'src/platform_native/result_access',
    'src/platform_native/signature',
    'src/platform_native/runtime_bundle',
    'src/platform_native/http_client',
    'src/platform_native/remote_journal',
    'src/platform_native/remote_transfer_journal',
    'src/platform_native/remote_transfer_client',
    'src/platform_native/remote_client',
    'src/platform_native/remote_resident_source_compute_tests',
    'src/platform_native/credential_resource',
    'src/query_integration',
  ]) {
    if (packagePath === 'src/platform_native/remote_resident_source_compute_tests' && !sourceCoverage.includeSource) continue;
    if (packagePath === 'src/query_integration') {
      // The retained Preview, retained Checkpoint and original-holder review
      // each perform one Provider read. Denied/duplicate paths perform no
      // additional read; mapped-create applies its one scoped Effect.
      // The redistributed Darwin phase performs none of those Source actions;
      // Linux and complete Darwin Core keep the original independent 3/1 check.
      assert.deepEqual(bearerServers.effectTargets(), sourceCoverage.effectTargets);
      assert.deepEqual(bearerServers.effectCreatedValues(),
        sourceCoverage.includeSource ? [{Id: '001000000000001AAA', Count__c: 3}] : []);
      resetNativeStoreTransfer();
      nativeStandardTransferCompletions.length = 0;
      await runNativeQueryTests(moon, 'http-client', {
        cwd: new URL('../', import.meta.url), env: testEnvironment,
        ...(compilerScope ? {targetDirectory: compilerScope.targetDirectory} : {}),
      });
      await Promise.all(nativeStandardTransferCompletions);
      assert.equal(standardGateway.pending(), 0);
      continue;
    }
    // Package tests are independent consumers, not successive recoveries of
    // one Store. Keep retained files and capacity in their original namespace.
    const packageStoreRoot = nativePackageStoreRoot(root);
    const schemaFixtureEnvironment = selectsNativeSchemaReplyLossFixture(schemaFixtureRepository, [packagePath])
      ? (schemaReplyLoss ??= nativeSchemaReplyLossFixture(schemaFixtureRepository, root))
      : {};
    const walFixtureEnvironment: NodeJS.ProcessEnv = {};
    if (packagePath === 'src/platform_native/remote_journal') {
      // Same exec-only WAL producer as the Native core harness. In particular,
      // macOS system SQLite must not be entered between fork and exec. Keep
      // its executable in this invocation's owned namespace and pass it only
      // to the Journal test child, never to preparation or other consumers.
      const walFixture = join(root, 'unclosed-sqlite-fixture');
      execFileSync('cc', ['-std=c11', '-O2', '-Wall', '-Wextra', '-Werror',
        fileURLToPath(new URL('fixtures/native-unclosed-sqlite.c', import.meta.url)),
        '-o', walFixture,
        ...(process.platform === 'linux' ? ['-ldl'] : [])], {stdio: 'inherit'});
      walFixtureEnvironment.ACTQL_TEST_NATIVE_UNCLOSED_SQLITE_FIXTURE = walFixture;
    }
    // Only this child consumes the existing signed rejection fixture. Other
    // packages keep their original optional-HTTP environment unchanged.
    const localReviewFixtureEnvironment = packagePath ===
        'src/platform_native/remote_resident_source_compute_tests'
      ? {
        ACTQL_TEST_NATIVE_SALESFORCE_HTTP_LIBRARY: library,
        ACTQL_TEST_NATIVE_SALESFORCE_HTTP_CA: join(root, 'ca.crt'),
        ACTQL_TEST_NATIVE_SALESFORCE_HTTP_SECRET:
          join(bearerServers.directory, 'control'),
        ACTQL_TEST_NATIVE_SALESFORCE_HTTP_URL: bearerServers.origin,
      } : {};
    const credentialReturnRoot = packagePath === 'src/platform_native/credential_resource'
      ? nativePackageStoreRoot(root) : undefined;
    if (credentialReturnRoot !== undefined) {
      await mkdir(join(credentialReturnRoot, 'preparation'), {mode: 0o700});
      await mkdir(join(credentialReturnRoot, 'remote'), {mode: 0o700});
    }
    const signedCredentialFixtureEnvironment = credentialReturnRoot !== undefined
      ? {
        ACTQL_TEST_NATIVE_PREPARATION_RETURN_URL: bearerServers.origin,
        ACTQL_TEST_NATIVE_CREDENTIAL_RETURN_ROOT: credentialReturnRoot,
        ACTQL_TEST_NATIVE_CREDENTIAL_GRANT_BODY: credentialEnvelope.body,
        ACTQL_TEST_NATIVE_CREDENTIAL_GRANT_CID: credentialEnvelope.grantCid,
        ACTQL_TEST_NATIVE_CREDENTIAL_KEY_ID: credentialEnvelope.keyId,
        ACTQL_TEST_NATIVE_CREDENTIAL_SIGNATURE: credentialEnvelope.signature,
        ACTQL_TEST_NATIVE_CREDENTIAL_PUBLIC_KEY: credentialPublicKey.toString(),
      } : {};
    const options: SpawnOptions = {
      cwd: new URL('../', import.meta.url),
      env: packagePath === 'src/platform_native/filesystem'
        ? {...testEnvironment, ...nativePrivateHostFixture(root),
          ACTQL_TEST_NATIVE_STORE_ROOT: filesystemTestRoot}
        : {...testEnvironment,
          ...walFixtureEnvironment,
          ...schemaFixtureEnvironment,
          ...localReviewFixtureEnvironment,
          ...signedCredentialFixtureEnvironment,
          ...(packagePath === 'src/platform_native/signature'
            ? nativeOriginalSigningFixture(root) : {}),
          ACTQL_TEST_NATIVE_STORE_ROOT: packageStoreRoot},
      stdio: 'inherit',
    };
    // Separate the cold compiler/linker interval from the physical fixture
    // execution. Both invocations use the exact same target and environment;
    // no test filter, alternate binary or second fixture is introduced.
    const compileStarted = performance.now();
    let compiled = false;
    try {
      execFileSync(moon, ['test', packagePath, '--target', 'native', '--build-only'], options);
      compiled = true;
    } finally {
      console.error('ACTQL_NATIVE_CI_PHASE ' + JSON.stringify({package: packagePath,
        phase: 'compile', milliseconds: Math.round(performance.now() - compileStarted), succeeded: compiled}));
    }
    const executeStarted = performance.now();
    const child = spawn(moon, ['test', packagePath, '--target', 'native'], options);
    const [code, signal] = await once(child, 'exit');
    console.error('ACTQL_NATIVE_CI_PHASE ' + JSON.stringify({package: packagePath,
      phase: 'execute', milliseconds: Math.round(performance.now() - executeStarted), code, signal}));
    if (code !== 0) {
      throw new Error(`native HTTP test failed: ${code ?? signal}`);
    }
    if (packagePath === 'src/platform_native/credential_resource') {
      assert.deepEqual(durableUseRequests, [undefined, 'credential'],
        'Expected only the trusted-clock request and the original use, with no request on retry or revocation');
      console.log('native credential resource consumes one durable scoped use: 2 mTLS requests, no retry');
      bearerServers.assertCredentialReturnRequests();
      console.log('Native credential return: 2 Preparation GET and 4 Remote PATCH, no redirect follow or replay.');
    }
  }
  if (focus === 'http-packages') break verification;
  // The control replay case must use a fresh finite peer: original report
  // bytes and accepted counts belong to this case, not the earlier client test.
  await effectCheckpointServer.close();
  effectCheckpointServer = await startNativeEffectCheckpointServer({
    host: nativeHttpHost, key: await readFile(join(root, 'server.key')),
    cert: await readFile(join(root, 'server.crt')), ca: await readFile(join(root, 'ca.crt')),
  });
  await runCheckpointControlReplay({...testEnvironment,
    ACTQL_TEST_NATIVE_EFFECT_CHECKPOINT_URL: effectCheckpointServer.origin,
    ACTQL_REQUIRE_NATIVE_EFFECT_REPLAY_TESTS: '1'});
  execFileSync(moon, [
    'build', '--target', 'native', 'src/cmd/native_remote_credential',
  ], {cwd: new URL('../', import.meta.url), stdio: 'inherit'});
  const credentialExecutable = join(
    nativeBuildRoot,
    'native/debug/build/actql/actql/cmd/native_remote_credential/' +
      'native_remote_credential.exe',
  );
  const credentialHelp = execFileSync(
    credentialExecutable,
    ['--help'],
    {encoding: 'utf8'},
  );
  assert.doesNotMatch(credentialHelp, /trusted-now/u);
  if (nativeSiteNamespace !== undefined) {
    const credentialArguments = [
      '--sqlite-library', testEnvironment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,
      '--crypto-library', cryptoLibrary,
      '--http-library', testEnvironment.ACTQL_TEST_NATIVE_HTTP_LIBRARY,
      '--journal', join(root, 'credential-site.sqlite'),
      '--input-root', root,
      '--grant-body-file', 'credential-grant.json',
      '--signature-file', 'credential-grant.signature',
      '--public-key-file', 'credential-authority.pem',
      '--grant-cid', productCredentialEnvelope.grantCid,
      '--key-id', productCredentialEnvelope.keyId,
      '--issuer-authority', 'credential-authority-a',
      '--ca', testEnvironment.ACTQL_TEST_NATIVE_HTTP_CA,
      '--cert', testEnvironment.ACTQL_TEST_NATIVE_HTTP_CERT,
      '--key', testEnvironment.ACTQL_TEST_NATIVE_HTTP_KEY,
      '--secret-file', testEnvironment.ACTQL_TEST_NATIVE_HTTP_SECRET,
      '--resource-origin', testEnvironment.ACTQL_TEST_NATIVE_HTTP_URL,
      '--resource-path', '/credential',
      '--operation', 'records:read',
      '--principal', 'principal-a',
      '--namespace', 'namespace-a',
      '--environment', 'test',
      '--site-key', 'site-a',
      '--site-generation', '2',
      '--runtime-bundle-cid', `sha256:${'a'.repeat(64)}`,
      '--connector-registration', 'http-source',
      '--connector-revision', 'http-source/1',
      '--run-invocation-cid', `sha256:${'b'.repeat(64)}`,
      '--task-attempt', '3',
      '--dispatch-request-cid', `sha256:${'c'.repeat(64)}`,
    ];
    const runCredential = (operationArguments: string[], useId = 'use-a') => spawn('sudo', [
      'ip', 'netns', 'exec', nativeSiteNamespace,
      'sudo', `--user=${nativeSiteUser}`,
      credentialExecutable,
      ...credentialArguments,
      '--use-id', useId,
      ...operationArguments,
    ], {
      cwd: new URL('../', import.meta.url),
      env: process.env,
      stdio: 'inherit',
    });
    const credential = runCredential([
      'call',
    ]);
    const [code, signal] = await once(credential, 'exit');
    if (code !== 0) {
      throw new Error(
        `namespaced native credential call failed: ${code ?? signal}`,
      );
    }
    const query = runCredential(['query']);
    const [queryCode, querySignal] = await once(query, 'exit');
    if (queryCode !== 0) {
      throw new Error(
        `namespaced native credential query failed: ${
          queryCode ?? querySignal
        }`,
      );
    }
    const duplicate = runCredential([
      'call',
    ]);
    const [duplicateCode] = await once(duplicate, 'exit');
    if (duplicateCode === 0) {
      throw new Error('native credential retry repeated external I/O');
    }
    const revoke = runCredential([
      'revoke', '--confirmation', 'revoke-signed-grant',
    ]);
    const [revokeCode, revokeSignal] = await once(revoke, 'exit');
    if (revokeCode !== 0) {
      throw new Error(
        `namespaced native credential revocation failed: ${
          revokeCode ?? revokeSignal
        }`,
      );
    }
    const revoked = runCredential([
      'call',
    ], 'use-b');
    const [revokedCode] = await once(revoked, 'exit');
    if (revokedCode === 0) {
      throw new Error('revoked native credential started external I/O');
    }
  }
  await testNativeRemoteSiteControls({
    moon, nativeBuildRoot, repository: new URL('../', import.meta.url), root,
    sqliteLibrary, library, nativeHttpOrigin, remoteRequestCid,
    stalePollObserved, releaseStalePoll,
  });
  // Sign the same release build used for distribution. Its executable and
  // both copies of DuckDB must fit the existing Store allowance.
  execFileSync(moon, [
    'build', '--target', 'native', '--release',
    'src/cmd/native_remote_application_site',
  ], {cwd: new URL('../', import.meta.url), stdio: 'inherit'});
  const applicationExecutable = join(
    nativeBuildRoot,
    'native/release/build/actql/actql/cmd/native_remote_application_site/' +
      'native_remote_application_site.exe',
  );
  const repositoryRoot = new URL('../', import.meta.url).pathname;
  const runCapturedIn = (
    executable_: string,
    arguments_: string[],
    environment: NodeJS.ProcessEnv,
    namespace?: string,
    user?: string,
  ): CapturedCommand => {
    const siteEnvironment = {PATH: '/usr/bin:/bin', LANG: 'C', ...environment};
    const namespaced = namespace !== undefined;
    const command = namespaced ? 'sudo' : executable_;
    const commandArguments = namespaced
      ? [
          'ip', 'netns', 'exec', namespace,
          'sudo', `--user=${user}`, 'env',
          ...Object.entries(siteEnvironment)
            .map(([name, value]) => `${name}=${value}`),
          executable_, ...arguments_,
        ]
      : arguments_;
    const child = spawn(command, commandArguments, {
      cwd: repositoryRoot,
      env: namespaced ? process.env : siteEnvironment,
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    const stdout: Buffer[] = [];
    const stderr: Buffer[] = [];
    child.stdout.on('data', chunk => stdout.push(chunk));
    child.stderr.on('data', chunk => stderr.push(chunk));
    return Object.freeze({
      child,
      stdoutSnapshot: () => Buffer.concat(stdout).toString('utf8'),
      stderrSnapshot: () => Buffer.concat(stderr).toString('utf8'),
      completed: (async () => {
        // Both pipes can still have unread output when the process exits.
        const [code, signal] = await once(child, 'close') as [number | null, NodeJS.Signals | null];
        return Object.freeze({
          code,
          signal,
          stdout: Buffer.concat(stdout).toString('utf8'),
          stderr: Buffer.concat(stderr).toString('utf8'),
        });
      })(),
    });
  };
  const applicationVersion = await runCapturedIn(applicationExecutable, ['--version'], {}).completed;
  assert.equal(applicationVersion.code, 0, applicationVersion.stderr);
  assert.match(applicationVersion.stdout, /0\.1/);

  const runCaptured = (executable_: string, arguments_: string[], environment: NodeJS.ProcessEnv = {}) =>
    runCapturedIn(
      executable_,
      arguments_,
      environment,
      nativeSiteNamespace,
      nativeSiteUser,
    );
  const runCapturedAtDestination = (
    executable_: string,
    arguments_: string[],
    environment: NodeJS.ProcessEnv = {},
  ) => runCapturedIn(
    executable_,
    arguments_,
    environment,
    nativeDestinationNamespace ?? nativeSiteNamespace,
    nativeDestinationUser ?? nativeSiteUser,
  );
  const startProductTransferService = async (
    configuration: TransferServiceConfiguration,
    {destination = false} = {},
  ): Promise<RunningTransfer> => {
    if (configuration.mode === 'direct') {
      assert.equal(destination, true);
      const operation = runCapturedAtDestination(
        nativeDirectTransferSite,
        await nativeDirectTransferSiteArguments(
          configuration,
          testEnvironment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,
          join(root, 'destination-client.crt'),
        ),
      );
      const origin = `https://${configuration.host}:${configuration.port}`;
      const probeArguments = [
        '--silent', '--show-error', '--max-time', '1',
        '--cert', join(root, 'client.crt'),
        '--key', join(root, 'client.key'),
        '--cacert', join(root, 'ca.crt'),
        `${origin}/v1/ready`,
      ];
      const deadline = Date.now() + 10_000;
      let lastProbeError = '';
      while (Date.now() < deadline) {
        if (operation.child.exitCode !== null) {
          const outcome = await operation.completed;
          throw new Error(
            `native Direct Site exited: ${JSON.stringify(outcome)}`,
          );
        }
        const probe = await runCaptured('curl', probeArguments).completed;
        if (probe.code === 0) {
          return {
            operation,
            origin,
            stopping: undefined,
            shutdown: async () => {
              const stopped = await runCaptured('curl', [
                '--silent', '--show-error', '--fail', '--max-time', '5',
                '--request', 'POST',
                '--cert', join(root, 'destination-client.crt'),
                '--key', join(root, 'destination-client.key'),
                '--cacert', join(root, 'ca.crt'),
                `${origin}/v1/admin/shutdown`,
              ]).completed;
              assert.equal(stopped.code, 0, stopped.stderr);
            },
          };
        }
        lastProbeError = probe.stderr;
        await new Promise(resolve => setTimeout(resolve, 20));
      }
      throw new Error(
        'native Direct Site did not accept mTLS traffic: ' +
          operation.stderrSnapshot() + lastProbeError,
      );
    }
    if (configuration.mode === 'store') {
      assert.equal(destination, false);
      const sourceFingerprint = new X509Certificate(
        await readFile(configuration.sourceAuthority.certificatePath),
      ).fingerprint256;
      const destinationFingerprint = new X509Certificate(
        await readFile(configuration.destinationAuthority.certificatePath),
      ).fingerprint256;
      const operation = runCapturedIn(
        nativeTransferStoreSite,
        [
          '--host', configuration.host,
          '--port', configuration.port.toString(),
          '--cert', configuration.certificatePath,
          '--key', configuration.keyPath,
          '--ca', configuration.caPath,
          '--sqlite-library', testEnvironment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,
          '--journal', `${configuration.journalPath}.sqlite3`,
          '--clock-journal', `${configuration.journalPath}-clock.sqlite3`,
          '--root', configuration.root,
          '--source-site', configuration.sourceAuthority.siteKey,
          '--source-generation',
          configuration.sourceAuthority.siteGeneration.toString(),
          '--source-fingerprint', sourceFingerprint,
          '--destination-site', configuration.destinationAuthority.siteKey,
          '--destination-generation',
          configuration.destinationAuthority.siteGeneration.toString(),
          '--destination-fingerprint', destinationFingerprint,
          '--source-grant-cid', configuration.sourceGrantCid,
          '--destination-grant-cid', configuration.destinationGrantCid,
          '--route-capability-cid', configuration.routeCapabilityCid,
          '--admin-fingerprint', sourceFingerprint,
          '--max-request-bytes', configuration.maxControlBytes.toString(),
          '--max-response-bytes', configuration.maxFrameBytes.toString(),
          '--max-pending', '32',
          '--max-entries', configuration.maxObjects.toString(),
          '--max-chunks', configuration.maxChunks.toString(),
          '--max-manifest-bytes', configuration.maxManifestBytes.toString(),
          '--max-frame-bytes', configuration.maxFrameBytes.toString(),
          '--max-bytes', configuration.maxBytes.toString(),
          '--max-objects', configuration.maxObjects.toString(),
        ],
        {},
      );
      const origin = `https://${configuration.host}:${configuration.port}`;
      const probeArguments = [
        '--silent', '--show-error', '--max-time', '1',
        '--cert', join(root, 'client.crt'),
        '--key', join(root, 'client.key'),
        '--cacert', join(root, 'ca.crt'),
        `${origin}/v1/ready`,
      ];
      const deadline = Date.now() + 10_000;
      while (Date.now() < deadline) {
        if (operation.child.exitCode !== null) {
          const outcome = await operation.completed;
          throw new Error(
            `native Transfer Store exited: ${JSON.stringify(outcome)}`,
          );
        }
        const probe = await runCaptured('curl', probeArguments).completed;
        if (probe.code === 0) {
          return {
            operation,
            origin,
            stopping: undefined,
            shutdown: async () => {
              const stopped = await runCaptured('curl', [
                '--silent', '--show-error', '--fail', '--max-time', '5',
                '--request', 'POST',
                '--cert', join(root, 'client.crt'),
                '--key', join(root, 'client.key'),
                '--cacert', join(root, 'ca.crt'),
                `${origin}/v1/admin/shutdown`,
              ]).completed;
              assert.equal(stopped.code, 0, stopped.stderr);
            },
          };
        }
        await new Promise(resolve => setTimeout(resolve, 20));
      }
      throw new Error('native Transfer Store did not accept mTLS traffic');
    }
    throw new Error('unsupported transfer service mode');
  };
  stopProductTransferService = async (running, signal = 'SIGTERM') => {
    if (running === undefined) return;
    if (running.stopping === undefined) {
      running.stopping = (async () => {
        if (running.shutdown !== undefined && signal !== 'SIGKILL') {
          await running.shutdown();
        } else {
          running.operation.child.kill(signal);
        }
        const outcome = await running.operation.completed;
        if (signal !== 'SIGKILL' && outcome.code !== 0) {
          throw new Error(
            `product Transfer service cleanup failed: ${JSON.stringify(outcome)}`,
          );
        }
      })();
    }
    await running.stopping;
  };

  const waitForSealedStoreUpload = async (origin: string, request: unknown, envelopePath: string,
    sender?: CapturedCommand) => {
    await writeFile(envelopePath, transferControl.admissionEnvelopeJson(request), {mode: 0o600});
    const requestCid = transferControl.identity(request);
    const manifestCid = transferControl.requestProjection(request)[7];
    let lastStoreObservation;
    const deadline = Date.now() + 60_000;
    while (Date.now() < deadline) {
      if (sender !== undefined && (sender.child.exitCode !== null || sender.child.signalCode !== null)) {
        assert.fail(`Native Store sender exited before receive: ${JSON.stringify(await sender.completed)}`);
      }
      const observed = await runCapturedIn('curl', [
        '--silent', '--show-error', '--fail', '--max-time', '2',
        '--request', 'POST',
        '--cert', join(root, 'client.crt'),
        '--key', join(root, 'client.key'),
        '--cacert', join(root, 'ca.crt'),
        '--header', 'content-type: application/json',
        '--header', `actql-transfer-cid: ${requestCid}`,
        '--header', `actql-manifest-cid: ${manifestCid}`,
        '--data-binary', `@${envelopePath}`,
        `${origin}/v1/transfer-store/uploads`,
      ], {}, undefined, undefined).completed;
      lastStoreObservation = observed;
      if (observed.code === 0) {
        const reply = transferControl.admitStoreUploadReplyJson(observed.stdout, request, 'admission');
        if (transferControl.storeUploadReplyProjection(reply)[2] === '1') return;
      }
      await new Promise(resolve => setTimeout(resolve, 20));
    }
    assert.fail(`native Store upload did not seal: ${JSON.stringify(lastStoreObservation)}`);
  };

  const applicationRoot = join(root, 'remote-application');
  const applicationTransferRoot = join(root, 'remote-application-transfer');
  const applicationPublicationRoot =
    join(root, 'remote-application-publication');
  const applicationRuntimeRoot =
    join(root, 'remote-application-runtime');
  const applicationBundleInputRoot =
    join(root, 'remote-application-bundle-input');
  const applicationCoordinatorRoot =
    join(root, 'remote-application-coordinator');
  const applicationOutputTransferRoot =
    join(root, 'remote-application-output-transfer');
  const applicationOutputTransferJournal =
    join(root, 'remote-application-output-transfer.sqlite3');
  const productTransferRoot = join(root, 'product-transfer-service');
  await Promise.all([
    mkdir(applicationRoot),
    mkdir(applicationTransferRoot),
    mkdir(applicationPublicationRoot),
    mkdir(applicationRuntimeRoot),
    mkdir(applicationBundleInputRoot),
    mkdir(applicationCoordinatorRoot),
    mkdir(applicationOutputTransferRoot),
    mkdir(productTransferRoot),
  ]);

  const {applicationRuntimeEnvelope, applicationComponentCid, sizes, readReservedBytes} = await installNativeApplicationBundle({
    repositoryRoot,root,applicationExecutable,applicationRuntimeRoot,applicationBundleInputRoot,
    runtimeControl,runtimeKeys,targetTriple,runCaptured,
    publicKey:testEnvironment.ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY,
  });

  execFileSync(moon, [
    'build', '--target', 'native',
    'src/cmd/native_remote_transfer_receive',
  ], {cwd: repositoryRoot, stdio: 'inherit'});
  execFileSync(moon, [
    'build', '--target', 'native',
    'src/cmd/native_remote_application_inspect',
  ], {cwd: repositoryRoot, stdio: 'inherit'});
  execFileSync(moon, [
    'build', '--target', 'native',
    'src/cmd/native_direct_transfer_site',
  ], {cwd: repositoryRoot, stdio: 'inherit'});
  execFileSync(moon, [
    'build', '--target', 'native',
    'src/cmd/native_transfer_store_site',
  ], {cwd: repositoryRoot, stdio: 'inherit'});
  execFileSync(moon, [
    'build', '--target', 'native',
    'src/cmd/native_remote_coordinator',
  ], {cwd: repositoryRoot, stdio: 'inherit'});
  const transferReceiver = join(
    nativeBuildRoot,
    'native/debug/build/actql/actql/cmd/native_remote_transfer_receive/' +
      'native_remote_transfer_receive.exe',
  );
  const applicationInspector = join(
    nativeBuildRoot,
    'native/debug/build/actql/actql/cmd/native_remote_application_inspect/' +
      'native_remote_application_inspect.exe',
  );
  const nativeDirectTransferSite = join(
    nativeBuildRoot,
    'native/debug/build/actql/actql/cmd/native_direct_transfer_site/' +
      'native_direct_transfer_site.exe',
  );
  const nativeTransferStoreSite = join(
    nativeBuildRoot,
    'native/debug/build/actql/actql/cmd/native_transfer_store_site/' +
      'native_transfer_store_site.exe',
  );
  const nativeRemoteCoordinator = join(
    nativeBuildRoot,
    'native/debug/build/actql/actql/cmd/native_remote_coordinator/' +
      'native_remote_coordinator.exe',
  );

  const catalogs = await readFile(join(
    repositoryRoot,
    'src/query_integration/query_amount_catalog_wbtest.mbt',
  ), 'utf8');
  const catalog = catalogs
    .slice(catalogs.indexOf('fn query_amount_nullable_catalog'))
    .match(
      /query_catalog_from_wire\(\s*("(?:[^"\\]|\\.)*")\s*,\s*expected="([^"]+)"/,
    );
  assert(catalog);
  const environment = JSON.parse(JSON.parse(catalog[1]));
  Object.assign(environment.host_policy_profile.capacity, {
    max_analytic_frame_memberships: 10000,
    max_analytic_input_wire_bytes: 10000,
    max_analytic_output_wire_bytes: 10000,
    max_analytic_partition_wire_bytes: 10000,
  });
  const {
    evidence_bundle_cid: ignoredEnvironmentCid,
    ...environmentBody
  } = environment;
  void ignoredEnvironmentCid;
  environment.evidence_bundle_cid = canonicalHash(environmentBody);
  const [registry, values, fragment] = await pinnedEngineContracts(
    repositoryRoot,
  );
  const applicationFiles = new Map([
    ['program.json', await readFile(join(
      repositoryRoot,
      'adapters/connectors/duckdb/node/examples/program.json',
    ), 'utf8')],
    ['environment.json', canonical(environment)],
    ['environment.cid', environment.evidence_bundle_cid],
    ['parameters.json', '{"minimum":1}'],
    ['registry.json', registry],
    ['values.json', values],
    ['fragment.json', fragment],
    ['query.json', await readFile(join(
      repositoryRoot,
      'spec/contracts/actql-query-acquisition.json',
    ), 'utf8')],
    ['evidence.json', await readFile(join(
      repositoryRoot,
      'spec/contracts/actql-query-process-evidence.json',
    ), 'utf8')],
    ['runtime-public.pem',
      testEnvironment.ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY],
  ]);
  // The Site executes one admitted Run, and a dispatch names it by its Run
  // definition CID. Issue that Run for the same Program, environment and
  // parameters through the common Client Program owners.
  const applicationCheckEnvironment = moonModule.clientValuesHostEnvironment(
    canonical(environment), environment.evidence_bundle_cid,
    false, false, true, false, false, false, false, undefined);
  assert.ok(applicationCheckEnvironment);
  // Independent issuing-side compiler fixture, not an installed Node Host
  // preparation or a fabricated funded Request. The actual Native receiver
  // separately admits the emitted original Run/materials wire.
  const applicationPreparation = moonModule.clientValuesHostPrepare(
    applicationFiles.get('program.json')!, 'json', applicationCheckEnvironment,
    applicationFiles.get('parameters.json'), undefined);
  assert.ok(applicationPreparation.$tag === 1, 'Independent Native application compiler preparation rejected');
  const applicationProgram = applicationPreparation._0;
  const compilation = moonModule.clientValuesHostCompileTasks(applicationProgram);
  assert.ok(compilation.$tag === 1, 'Native application task compilation rejected');
  const executionContextCid = physicalCid('native-application-execution-context');
  const issued = moonModule.clientValuesHostIssueAllowedTaskRun(applicationProgram, compilation._0,
    executionContextCid, physicalCid('native-application-host-policy'), '2100-01-01T00:00:00.000Z');
  assert.ok(issued.$tag === 1, 'Native application invocation issuance rejected');
  const definition = moonModule.clientValuesHostIssueTaskRunDefinition(applicationProgram, compilation._0,
    moonModule.clientValuesHostAllowedRunAdmission(issued._0), 'native-application', 'native-application-run',
    '2026-09-30T00:00:00.000Z', '2100-01-01T00:00:00.000Z');
  assert.ok(definition.$tag === 1, 'Native application Run definition rejected');
  const applicationCompiledPlan = moonModule.clientValuesHostTaskCompiledPlanWire(compilation._0);
  const applicationRunDefinitionCid = moonModule.clientValuesHostRunDefinitionCid(definition._0);
  const applicationRunDefinitionWire = moonModule.clientValuesHostRunDefinitionWire(definition._0);
  const preparedInvocation = moonModule.clientValuesHostAllowedRunPreparedWire(issued._0);
  const {compiled_plan_cid, invocation_template_cid} = JSON.parse(preparedInvocation);
  // The Run definition CID is assembled independently from its fields.
  const expectedApplicationRun = {
    version: 'actql-run-definition/0.1',
    authorization_context_cid: executionContextCid,
    compiled_plan_cid,
    invocation_template_cid,
    input_artifact_set_cid: canonicalHash({
      version: 'actql-initial-input-artifact-set/0.1',
      captured_artifact_cids: [],
    }),
    scope_id: 'native-application', run_id: 'native-application-run',
    created_at: '2026-09-30T00:00:00.000Z',
    valid_until: '2100-01-01T00:00:00.000Z',
  };
  assert.equal(applicationRunDefinitionCid,
    canonicalHash(expectedApplicationRun));
  assert.deepEqual(JSON.parse(applicationRunDefinitionWire), {
    ...expectedApplicationRun,
    run_definition_cid: canonicalHash(expectedApplicationRun),
  });
  applicationFiles.set('run-definition.json', applicationRunDefinitionWire);
  applicationFiles.set('compiled-plan.json', applicationCompiledPlan);
  applicationFiles.set('invocation-template.json',
    moonModule.clientValuesHostTaskTemplateWire(compilation._0));
  applicationFiles.set('prepared-invocation.json', preparedInvocation);
  applicationFiles.set('run-authorization.json',
    moonModule.clientValuesHostAllowedRunAuthorizationWire(issued._0));
  await Promise.all([...applicationFiles].map(([name, body_]) =>
    writeFile(join(applicationRoot, name), body_)));

  const inspectedRun = runCaptured(applicationInspector, [
    '--application-root', applicationRoot,
  ]);
  const inspected = await inspectedRun.completed;
  assert.equal(inspected.code, 0, inspected.stderr);
  const applicationContract = JSON.parse(inspected.stdout);
  assert.equal(applicationContract.task_count, 4);
  // The issued Run is for the same checked Program the Site loads.
  assert.equal(JSON.parse(applicationCompiledPlan)
    .program_definition_cid, applicationContract.program_definition_cid);
  assert.notEqual(applicationRunDefinitionCid,
    applicationContract.program_definition_cid);

  nativeStoreTransferCid = undefined;
  nativeStoreTransferChunks = 0;
  nativeStoreTransferSealed = false;
  nativeStoreTransferManifest = [];
  nativeStoreTransferBodies.length = 0;
  nativeStoreUses.clear();
  const inputChunks = [Buffer.from('{"id":3}'), Buffer.from('{"id":2}')];
  const inputSchemaCid = `sha256:${'1'.repeat(64)}`;
  const inputViewCid = `sha256:${'2'.repeat(64)}`;
  const inputCodecCid = `sha256:${'3'.repeat(64)}`;
  // The separated network test keeps its original inbound policy. The
  // loopback profile also transfers the input into a distinct Site process,
  // whose committed Journal is later reopened by the Application Site.
  const inputRoute = nativeSiteNamespace === undefined &&
    applicationOutputRoute === 'direct' ? 'direct' : 'store';
  const inputCredential = inputRoute === 'direct' ? 'application-input-client' : 'client';
  if (inputRoute === 'direct') issue('ca', inputCredential, 'client.ext');
  const inputSourceSite = 'native-application-source';
  const applicationSite = 'native-standard-transfer-site';
  const sourceGrantCid = physicalCid('native-application-input-source-grant');
  const destinationGrantCid =
    physicalCid('native-application-input-destination-grant');
  const routeCapabilityCid =
    physicalCid(`native-application-input-${inputRoute}-route`);
  const applicationTransferJournalStem = join(root, 'remote-application-transfer');
  const applicationTransferJournal = `${applicationTransferJournalStem}.sqlite3`;
  const inputTransferDeclaration: Parameters<TransferControl['prepare']>[0] = {
    coordinatorAuthority: 'native-application-coordinator',
    transferAttemptId: 'native-application-input-transfer',
    route: inputRoute,
    sourceSite: inputSourceSite,
    sourceSiteGeneration: 1,
    destinationSite: applicationSite,
    destinationSiteGeneration: 1,
    sourceMaterialGeneration: 'native-application-input-material',
    physicalManifest: {
      version: 'actql-managed-physical-manifest/0.1',
      schemaContractCid: inputSchemaCid,
      viewContractCid: inputViewCid,
      codecContractCid: inputCodecCid,
      rowCount: 2,
      chunks: inputChunks.map(bytes => ({
        cid: physicalCid(bytes),
        byteLength: BigInt(bytes.byteLength),
        rowCount: 1,
      })),
    },
    limits: {
      maxChunks: 8,
      maxManifestBytes: 4096,
      maxReferencedBytes: 1048576n,
    },
    capacityBytes: 1048576n,
    expiresAtMilliseconds: 4102444800000n,
    sourceGrantCid,
    destinationGrantCid,
    routeCapabilityCid,
  };
  const inputTransfer = transferControl.prepare(inputTransferDeclaration);
  const inputRequestBody = transferControl.requestJson(inputTransfer);
  const inputManifestBody = transferControl.manifestJson(inputTransfer);
  const inputRequestCid = transferControl.identity(inputTransfer);
  const inputManifestCid = transferControl.requestProjection(inputTransfer)[7];
  let inputReads = 0;
  let storeInput: {origin: string; finish: () => Promise<void>} | undefined;
  let observedDirectReceiptCid: string | undefined;
  if (inputRoute === 'direct') {
    const receiverConfiguration: TransferServiceConfiguration = {
      mode: inputRoute,
      host: nativeDestinationHost,
      port: await allocateNativeTransferPort(),
      keyPath: join(root, 'destination-server.key'),
      certificatePath: join(root, 'destination-server.crt'),
      caPath: join(root, 'ca.crt'),
      root: applicationTransferRoot,
      journalPath: applicationTransferJournalStem,
      sourceAuthority: {
        certificatePath: join(root, `${inputCredential}.crt`),
        siteKey: inputSourceSite,
        siteGeneration: 1,
      },
      destinationAuthority: {
        certificatePath: join(root, 'destination-client.crt'),
        siteKey: applicationSite,
        siteGeneration: 1,
      },
      destinationSiteKey: applicationSite,
      destinationSiteGeneration: 1,
      sourceGrantCid,
      destinationGrantCid,
      routeCapabilityCid,
      maxControlBytes: 131072,
      maxManifestBytes: 4096,
      maxChunks: 8,
      maxBytes: 1048576,
      maxFrameBytes: 4096,
      maxObjects: 32,
    };
    const receiptPath = `/v1/sites/${encodeURIComponent(applicationSite)}/generations/1/transfers/receipt`;
    const envelope = join(applicationRoot, 'receipt-request.json');
    await writeFile(envelope, transferControl.admissionEnvelopeJson(inputTransfer));
    const observeReceipt = async (receiver: RunningTransfer, credential: string, expectedStatus: number) => {
      const reply = await runCaptured('curl', [
        '--silent', '--show-error', '--max-time', '5',
        '--cert', join(root, `${credential}.crt`),
        '--key', join(root, `${credential}.key`),
        '--cacert', join(root, 'ca.crt'),
        '--header', 'content-type: application/json',
        '--header', `actql-transfer-cid: ${transferControl.identity(inputTransfer)}`,
        '--header', `actql-manifest-cid: ${transferControl.requestProjection(inputTransfer)[7]}`,
        '--data-binary', `@${envelope}`, '--write-out', '\n%{http_code}',
        receiver.origin + receiptPath,
      ]).completed;
      assert.equal(reply.code, 0, reply.stderr);
      assert.equal(reply.stdout.slice(-4), `\n${expectedStatus}`);
      return reply.stdout.slice(0, -4);
    };
    const receiver = await startProductTransferService(receiverConfiguration, {destination: true});
    let savedReceipt: string;
    try {
      await observeReceipt(receiver, inputCredential, 404);
      const sent = await sendHttpsDirectTransfer({
        origin: receiver.origin,
        ca: await readFile(join(root, 'ca.crt')),
        cert: await readFile(join(root, `${inputCredential}.crt`)),
        key: await readFile(join(root, `${inputCredential}.key`)),
        control: transferControl,
        request: inputTransfer,
        sourceBodies: inputChunks.map(bytes => Object.freeze({
          cid: physicalCid(bytes),
          bytes: bytes.byteLength,
          async consume(emit: (frame: Buffer) => void | Promise<void>) {
            inputReads++;
            await emit(bytes);
          },
        })),
      });
      assert.equal(sent.requestCid, transferControl.identity(inputTransfer));
      assert.deepEqual(sent.state, [3, 2, 0, 1, 0, 1, 1, 1, 1]);
      await observeReceipt(receiver, 'destination-client', 404);
      savedReceipt = await observeReceipt(receiver, inputCredential, 200);
      const receipt = JSON.parse(savedReceipt);
      assert.equal(receipt.request_cid, sent.requestCid);
      assert.equal(receipt.destination_site_key, applicationSite);
      assert.equal(receipt.destination_site_generation, 1);
      observedDirectReceiptCid = physicalCid(Buffer.from(savedReceipt, 'utf8'));
    } finally {
      await stopProductTransferService(receiver);
    }
    const restarted = await startProductTransferService({
      ...receiverConfiguration, port: await allocateNativeTransferPort(),
    }, {destination: true});
    try {
      assert.equal(await observeReceipt(restarted, inputCredential, 200), savedReceipt);
    } finally {
      await stopProductTransferService(restarted);
    }
  } else {
    const original = join(applicationRoot, 'store-input');
    const storeRoot = join(productTransferRoot, 'input-store');
    await Promise.all([mkdir(original, {mode: 0o700}), mkdir(storeRoot)]);
    await Promise.all([
      writeFile(join(original, 'request.json'), inputRequestBody, {mode: 0o600}),
      writeFile(join(original, 'manifest.json'), inputManifestBody, {mode: 0o600}),
      ...inputChunks.map((bytes, index) =>
        writeFile(join(original, `chunk-${index}`), bytes, {mode: 0o600})),
    ]);
    const certificatePath = join(root, `${inputCredential}.crt`);
    const journalPath = join(productTransferRoot, 'input-store-journal');
    const storeConfiguration: TransferServiceConfiguration = {
      mode: 'store',
      host: nativeHttpHost,
      port: nativeTransferPort,
      keyPath: join(root, 'server.key'),
      certificatePath: join(root, 'server.crt'),
      caPath: join(root, 'ca.crt'),
      root: storeRoot,
      journalPath,
      sourceAuthority: {certificatePath, siteKey: inputSourceSite, siteGeneration: 1},
      destinationAuthority: {certificatePath, siteKey: applicationSite, siteGeneration: 1},
      destinationSiteKey: applicationSite,
      destinationSiteGeneration: 1,
      sourceGrantCid,
      destinationGrantCid,
      routeCapabilityCid,
      maxControlBytes: 131072,
      maxManifestBytes: 4096,
      maxChunks: 8,
      maxBytes: 1048576,
      maxFrameBytes: 4096,
      maxObjects: 32,
    };
    const store = await startProductTransferService(storeConfiguration);
    productTransferService = store;
    const readStoreRecords = () => {
      const database = new DatabaseSync(`${journalPath}.sqlite3`, {readOnly: true});
      try {
        return database.prepare(
          'SELECT namespace, record_key, revision, body FROM actql_records ORDER BY namespace, record_key',
        ).all();
      } finally {
        database.close();
      }
    };
    const storeRequest = async (origin: string, path: string, options: readonly string[]) => {
      const reply = await runCaptured('curl', [
        '--silent', '--show-error', '--max-time', '5',
        '--cert', certificatePath,
        '--key', join(root, `${inputCredential}.key`),
        '--cacert', join(root, 'ca.crt'),
        ...options, '--write-out', '\n%{http_code}', origin + path,
      ]).completed;
      assert.equal(reply.code, 0, reply.stderr);
      return {body: reply.stdout.slice(0, -4), status: Number(reply.stdout.slice(-3))};
    };
    const storeAdmission = (origin: string, route: 'uploads' | 'downloads',
      request: ReturnType<TransferControl['prepare']>, use?: string) =>
      storeRequest(origin, `/v1/transfer-store/${route}`, [
        '--header', 'content-type: application/json',
        '--header', `actql-transfer-cid: ${transferControl.identity(request)}`,
        '--header', `actql-manifest-cid: ${transferControl.requestProjection(request)[7]}`,
        ...(use === undefined ? [] : ['--header', `actql-transfer-use-id: ${use}`]),
        '--data-binary', transferControl.admissionEnvelopeJson(request),
      ]);
    const refusePriorGeneration = async (origin: string, route: 'uploads' | 'downloads',
      request: ReturnType<TransferControl['prepare']>, use?: string) => {
      const before = readStoreRecords();
      assert.deepEqual(await storeAdmission(origin, route, request, use),
        {body: '{"error":"not_found"}', status: 404});
      assert.deepEqual(readStoreRecords(), before);
    };
    assert.deepEqual(readStoreRecords(), []);
    await refusePriorGeneration(store.origin, 'uploads', transferControl.prepare({
      ...inputTransferDeclaration, sourceSiteGeneration: 0,
    }));
    const sendArguments = [
      '--mode', 'send-store',
      '--sqlite-library', testEnvironment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,
      '--http-library', library,
      '--origin', store.origin,
      '--ca', join(root, 'ca.crt'),
      '--cert', join(root, `${inputCredential}.crt`),
      '--key', join(root, `${inputCredential}.key`),
      '--journal', join(original, 'send.sqlite3'),
      '--request-root', original,
      '--root', original,
      '--request-cid', inputRequestCid,
      '--manifest-cid', inputManifestCid,
      '--use-id', 'native-application-input-use',
      '--max-record-bytes', '131072',
      '--max-chunks', '8',
      '--max-manifest-bytes', '4096',
      '--max-bytes', '1048576',
    ];
    const checkSend = async (sending: CapturedCommand, expectedReads: number) => {
      const sent = await sending.completed;
      assert.equal(sent.code, 0, sent.stderr);
      assert.deepEqual(JSON.parse(sent.stdout), {
        request_cid: inputRequestCid,
        read_chunks: expectedReads,
      });
    };
    const sender = runCaptured(transferReceiver, sendArguments);
    inputStoreSender = sender;
    void sender.completed.catch(() => {});
    await waitForSealedStoreUpload(store.origin, inputTransfer, join(original, 'envelope.json'), sender);
    const limitedRoot = join(productTransferRoot, 'input-capacity-refusal');
    const limitedJournal = join(productTransferRoot, 'input-capacity-refusal.sqlite3');
    await mkdir(limitedRoot, {mode: 0o700});
    const beforeLimit = readStoreRecords();
    const limited = await runCaptured(transferReceiver, [
      '--mode', 'receive',
      '--sqlite-library', testEnvironment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,
      '--journal', limitedJournal, '--root', limitedRoot,
      '--request-root', original, '--request-file', 'request.json', '--manifest-file', 'manifest.json',
      '--http-library', library, '--origin', store.origin,
      '--ca', join(root, 'ca.crt'), '--cert', certificatePath, '--key', join(root, `${inputCredential}.key`),
      '--request-cid', inputRequestCid, '--manifest-cid', inputManifestCid,
      '--use-id', 'capacity-refused', '--max-chunks', '8', '--max-manifest-bytes', '4096',
      '--max-bytes', '1048576', '--max-objects', '1',
    ]).completed;
    assert.notEqual(limited.code, 0);
    assert.match(limited.stderr, /Store Transfer receive failed/u);
    assert.deepEqual(readStoreRecords(), beforeLimit);
    assert.deepEqual(await readdir(limitedRoot), []);
    const limitedDatabase = new DatabaseSync(limitedJournal, {readOnly: true});
    try {
      assert.deepEqual(limitedDatabase.prepare(
        "SELECT reserved_bytes, reserved_objects FROM actql_capacity WHERE namespace = 'remote_transfer_destination'",
      ).all(), []);
    } finally {
      limitedDatabase.close();
    }
    const cancelledUse = 'cancelled-after-receive';
    assert.equal((await storeAdmission(store.origin, 'downloads', inputTransfer, cancelledUse)).status, 200);
    const usePath = `/v1/transfer-store/downloads/${inputRequestCid}/${cancelledUse}`;
    assert.deepEqual(await storeRequest(store.origin, usePath + '/chunks/0', []),
      {status: 200, body: inputChunks[0].toString('utf8')});
    const cancelled = await storeRequest(store.origin, usePath + '/cancel', ['--request', 'POST']);
    assert.equal(cancelled.status, 200);
    assert.deepEqual(JSON.parse(cancelled.body),
      {requestCid: inputRequestCid, useId: cancelledUse, cancelled: true});
    const originalUse = readStoreRecords().find(row => row.namespace === 'remote_transfer_store_use');
    assert.ok(originalUse?.body instanceof Uint8Array);
    const savedUse = JSON.parse(Buffer.from(originalUse.body).toString('utf8'));
    assert.equal(savedUse.use_id, cancelledUse);
    assert.equal(savedUse.reader_stopped, true);
    const snapshot = async () => {
      const locations = (await readdir(storeRoot)).sort().map(name => join(storeRoot, name));
      return await Promise.all(locations.map(async location => {
        const [bytes, identity] = await Promise.all([readFile(location), stat(location, {bigint: true})]);
        return {location, bytes, inode: identity.ino, modified: identity.mtimeNs};
      }));
    };
    const material = await snapshot();
    assert.deepEqual(material.map(chunk => chunk.bytes), inputChunks);
    assert.equal(sender.child.exitCode, null, 'The Store sender is waiting for the destination receipt');
    assert.equal(sender.child.signalCode, null);
    const stopInputStore = stopProductTransferService;
    storeInput = {
      origin: store.origin,
      async finish() {
        await checkSend(sender, inputChunks.length);
        inputStoreSender = undefined;
        inputReads = inputChunks.length;
        await stopInputStore(store);
        productTransferService = undefined;
        assert.ok(readStoreRecords().some(row => row.namespace === 'remote_transfer_store_use'),
          'the previous destination holds a durable use of the same sealed request');
        const next = await startProductTransferService({
          ...storeConfiguration,
          port: await allocatePort(storeConfiguration.host),
          destinationAuthority: {...storeConfiguration.destinationAuthority, siteGeneration: 2},
          destinationSiteGeneration: 2,
        });
        productTransferService = next;
        try {
          await refusePriorGeneration(next.origin, 'downloads', inputTransfer, 'stale-destination-generation');
        } finally {
          await stopInputStore(next);
          productTransferService = undefined;
        }
        // With the original Store closed, a successful replay can only use
        // the sender's own durable acknowledgement.
        await checkSend(runCaptured(transferReceiver, sendArguments), 0);
        assert.deepEqual(await snapshot(), material);
      },
    };
  }
  nativeApplicationInputRequestBody = inputRequestBody;
  nativeApplicationInputManifestBody = inputManifestBody;
  const inputUseId = inputRoute === 'direct' ? 'direct-destination' :
    'native-application-input-use';
  if (inputRoute === 'direct') {
    await Promise.all([
      writeFile(join(applicationRoot, 'transfer-request.json'),
        nativeApplicationInputRequestBody),
      writeFile(join(applicationRoot, 'transfer-manifest.json'),
        nativeApplicationInputManifestBody),
    ]);
  }
  const receiveArguments = [
    '--sqlite-library', testEnvironment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,
    '--journal', applicationTransferJournal,
    '--root', applicationTransferRoot,
    ...(storeInput === undefined ? [
      '--request-root', applicationRoot,
      '--request-file', 'transfer-request.json',
      '--manifest-file', 'transfer-manifest.json',
    ] : [
      '--http-library', library,
      '--origin', storeInput.origin,
      '--ca', join(root, 'ca.crt'),
      '--cert', join(root, 'client.crt'),
      '--key', join(root, 'client.key'),
      '--request-url',
      `${nativeHttpOrigin}/v1/native-application/input/request`,
      '--manifest-url',
      `${nativeHttpOrigin}/v1/native-application/input/manifest`,
    ]),
    '--request-cid', transferControl.identity(inputTransfer),
    '--manifest-cid', transferControl.requestProjection(inputTransfer)[7],
    '--use-id', inputUseId,
    '--max-chunks', '8',
    '--max-manifest-bytes', '4096',
    '--max-bytes', '1048576',
  ];
  const receivedRun = runCaptured(transferReceiver, receiveArguments);
  const received = await receivedRun.completed;
  assert.equal(received.code, 0, received.stderr);
  await storeInput?.finish();
  assert.equal(inputReads, inputChunks.length);
  const inputBindingBody = received.stdout.trim();
  if (observedDirectReceiptCid !== undefined) {
    assert.equal(JSON.parse(inputBindingBody).destination_receipt_cid, observedDirectReceiptCid);
  }
  const inputBinding = remoteSiteControl.prepareInputBinding(inputBindingBody);

  const operationCapabilityCid =
    physicalCid('native-application-operation-capability');
  const issuerCapabilityCid =
    physicalCid('native-application-issuer-capability');
  const applicationMaxBytes = 268435456n;
  const budget = remoteSiteControl.prepareBudget({
    retainedBytes: applicationMaxBytes,
    executionBytes: applicationMaxBytes,
  });
  const dispatch = remoteSiteControl.prepare({
    coordinatorAuthority: 'native-application-coordinator',
    runDefinitionCid: applicationRunDefinitionCid,
    taskKey: 'application-task',
    taskAttempt: 1,
    dispatchId: 'native-application-dispatch',
    siteKey: applicationSite,
    siteGeneration: 1,
    runtimeBundleCid: applicationRuntimeEnvelope.runtimeBundleCid,
    connectorRegistration: 'local',
    connectorRevision: 'local/1',
    strategyRevision: 'strategy/1',
    inputBindingCid: remoteSiteControl.inputBindingIdentity(inputBinding),
    obligationsCid: physicalCid('native-application-obligations'),
    budgetCid: remoteSiteControl.budgetIdentity(budget),
    evidenceIssuerCapabilityCid: issuerCapabilityCid,
    grantCid: operationCapabilityCid,
  });
  let applicationOutputReceiveArguments: string[] | undefined;
  nativeTransferInjectLostReply = false;
  const publicationAuthorityCid =
    physicalCid('native-application-publication-store');
  const resultDefinitionCid =
    physicalCid('native-application-result-definition');
  const orderingEvidenceCid =
    physicalCid('native-application-ordering-evidence');
  if (applicationOutputRoute === 'store') {
    nativeStoreAutoCommit = false;
    resetNativeStoreTransfer();
  }
  const transferServiceRoot = join(
    productTransferRoot,
    applicationOutputRoute,
  );
  await mkdir(transferServiceRoot, {recursive: true});
  const transferServiceConfiguration = {
    mode: applicationOutputRoute,
    host: applicationOutputRoute === 'direct'
      ? nativeDestinationHost
      : nativeHttpHost,
    port: nativeTransferPort,
    keyPath: join(
      root,
      applicationOutputRoute === 'direct'
        ? 'destination-server.key'
        : 'server.key',
    ),
    certificatePath: join(
      root,
      applicationOutputRoute === 'direct'
        ? 'destination-server.crt'
        : 'server.crt',
    ),
    caPath: join(root, 'ca.crt'),
    root: transferServiceRoot,
    journalPath: join(productTransferRoot, `${applicationOutputRoute}-journal`),
    sourceAuthority: {
      certificatePath: join(root, 'client.crt'),
      siteKey: 'native-standard-transfer-site',
      siteGeneration: 1,
    },
    destinationAuthority: {
      certificatePath: join(root, 'destination-client.crt'),
      siteKey: 'native-destination',
      siteGeneration: 3,
    },
    destinationSiteKey: 'native-destination',
    destinationSiteGeneration: 3,
    sourceGrantCid: physicalCid('native-application-output-source-grant'),
    destinationGrantCid:
      physicalCid('native-application-output-destination-grant'),
    routeCapabilityCid:
      physicalCid('native-application-output-direct-route'),
    maxControlBytes: 131072,
    maxManifestBytes: 4096,
    maxChunks: 8,
    maxBytes: 1048576,
    maxFrameBytes: 4096,
    maxObjects: 32,
  };
  productTransferService = await startProductTransferService(
    transferServiceConfiguration,
    {destination: applicationOutputRoute === 'direct'},
  );
  let transferServiceOrigin = productTransferService.origin;
  const outputIntent = remoteSiteControl.prepareOutputIntent(dispatch, {
    storeAuthorityCid: publicationAuthorityCid,
    publicationAttemptCid:
      physicalCid('native-application-publication-attempt'),
    resultDefinitionCid,
    orderingEvidenceCid,
    coordinatorAuthority: 'native-application-coordinator',
    transferAttemptId: 'native-application-output-transfer',
    transferRoute: applicationOutputRoute,
    destinationSite: 'native-destination',
    destinationSiteGeneration: 3,
    transferMaxBytes: 1048576n,
    transferExpiresAtMilliseconds: 4102444800000n,
    sourceGrantCid: physicalCid('native-application-output-source-grant'),
    destinationGrantCid:
      physicalCid('native-application-output-destination-grant'),
    routeCapabilityCid:
      physicalCid('native-application-output-direct-route'),
    transferOrigin: transferServiceOrigin,
  });
  const coordinatorPort = await allocatePort(nativeHttpHost);
  const coordinatorOrigin = `https://${nativeHttpHost}:${coordinatorPort}`;
  const dispatchFile = 'dispatch.json';
  const inputBindingFile = 'input-binding.json';
  const outputEnvelopeFile = 'output-envelope.json';
  await Promise.all([
    writeFile(
      join(applicationCoordinatorRoot, dispatchFile),
      remoteSiteControl.requestJson(dispatch),
      {mode: 0o600},
    ),
    writeFile(
      join(applicationCoordinatorRoot, inputBindingFile),
      inputBindingBody,
      {mode: 0o600},
    ),
    writeFile(
      join(applicationCoordinatorRoot, outputEnvelopeFile),
      remoteSiteControl.pollOutputJson(dispatch, outputIntent),
      {mode: 0o600},
    ),
  ]);
  const siteFingerprint = new X509Certificate(
    await readFile(join(root, 'client.crt')),
  ).fingerprint256;
  const coordinatorAdminFingerprint = new X509Certificate(
    await readFile(join(root, 'destination-client.crt')),
  ).fingerprint256;
  const coordinatorArguments = [
      '--sqlite-library', testEnvironment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,
      '--journal', join(applicationCoordinatorRoot, 'dispatch.sqlite3'),
      '--output-journal', join(applicationCoordinatorRoot, 'output.sqlite3'),
      '--contract-root', applicationCoordinatorRoot,
      '--dispatch-file', dispatchFile,
      '--dispatch-cid', remoteSiteControl.identity(dispatch),
      '--input-binding-file', inputBindingFile,
      '--output-envelope-file', outputEnvelopeFile,
      '--authority', 'native-application-coordinator',
      '--site-fingerprint', siteFingerprint,
      '--admin-fingerprint', coordinatorAdminFingerprint,
      '--host', nativeHttpHost,
      '--port', coordinatorPort.toString(),
      '--cert', join(root, 'server.crt'),
      '--key', join(root, 'server.key'),
      '--ca', join(root, 'ca.crt'),
      '--max-chunks', '8',
      '--max-manifest-bytes', '4096',
      '--max-referenced-bytes', '1048576',
  ];
  let coordinatorRun = runCapturedIn(
    nativeRemoteCoordinator,
    coordinatorArguments,
    {},
    undefined,
    undefined,
  );
  const coordinatorDeadline = Date.now() + 10_000;
  while (Date.now() < coordinatorDeadline) {
    if (coordinatorRun.child.exitCode !== null) {
      assert.fail(JSON.stringify(await coordinatorRun.completed));
    }
    const ready = await runCapturedIn('curl', [
      '--silent', '--show-error', '--max-time', '1',
      '--request', 'POST',
      '--cert', join(root, 'destination-client.crt'),
      '--key', join(root, 'destination-client.key'),
      '--cacert', join(root, 'ca.crt'),
      '--header', 'content-type: application/json',
      '--data', '{}',
      `${coordinatorOrigin}/v1/coordinator/output-plan`,
    ], {}, undefined, undefined).completed;
    if (ready.code === 0) break;
    await new Promise(resolve => setTimeout(resolve, 20));
  }
  let terminalStatusDropped = false;
  let interruptedCoordinatorExit: CapturedExit | undefined;
  const applicationProxyFailures: {path: string | undefined; bodyBytes: number; code?: string; message: string}[] = [];
  const applicationProxyEvents: {path: string | undefined; bodyBytes: number; terminalStatus: boolean;
    dropped?: boolean; status?: number}[] = [];
  let applicationControlRequests = 0;
  applicationControlProxy = createServer({
    key: await readFile(join(root, 'server.key')),
    cert: await readFile(join(root, 'server.crt')),
    ca: await readFile(join(root, 'ca.crt')),
    requestCert: true,
    rejectUnauthorized: true,
  }, async (incoming, outgoing) => {
    applicationControlRequests += 1;
    const chunks = [];
    for await (const chunk of incoming) chunks.push(chunk);
    const body = Buffer.concat(chunks);
    const proxyEvent: typeof applicationProxyEvents[number] = {
      path: incoming.url,
      bodyBytes: body.length,
      terminalStatus: body.includes('"evidence":{'),
    };
    applicationProxyEvents.push(proxyEvent);
    if (applicationProxyEvents.length > 32) applicationProxyEvents.shift();
    if (!terminalStatusDropped &&
        incoming.url!.endsWith('/outbound/observations') &&
        body.includes('actql-remote-dispatch-status/0.1') &&
        body.includes('"evidence":{')) {
      terminalStatusDropped = true;
      proxyEvent.dropped = true;
      incoming.socket.destroy();
      const interrupted = coordinatorRun;
      interrupted.child.kill('SIGKILL');
      interruptedCoordinatorExit = await interrupted.completed;
      coordinatorRun = runCapturedIn(
        nativeRemoteCoordinator,
        coordinatorArguments,
        {},
        undefined,
        undefined,
      );
      return;
    }
    const upstream = httpsRequest(`${coordinatorOrigin}${incoming.url}`, {
      method: incoming.method,
      agent: false,
      cert: await readFile(join(root, 'client.crt')),
      key: await readFile(join(root, 'client.key')),
      ca: await readFile(join(root, 'ca.crt')),
      headers: {'content-type': 'application/json'},
    }, response => {
      proxyEvent.status = response.statusCode;
      outgoing.writeHead(response.statusCode!, {
        'content-type': response.headers['content-type'] ??
          'application/json',
      });
      response.pipe(outgoing);
    });
    upstream.on('error', error => {
      applicationProxyFailures.push({
        path: incoming.url,
        bodyBytes: body.length,
        code: (error as NodeJS.ErrnoException).code,
        message: error.message,
      });
      outgoing.destroy(error);
    });
    upstream.end(body);
  });
  applicationControlProxy.listen(0, nativeHttpHost);
  await once(applicationControlProxy, 'listening');
  const proxyPort = (applicationControlProxy.address() as AddressInfo).port;
  const applicationControlOrigin =
    `https://${nativeHttpHost}:${proxyPort}`;
  const applicationArguments = [
    '--sqlite-library', testEnvironment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,
    '--crypto-library', cryptoLibrary,
    '--http-library', library,
    '--application-root', applicationRoot,
    '--transfer-root', applicationTransferRoot,
    '--publication-root', applicationPublicationRoot,
    '--publication-authority-cid', publicationAuthorityCid,
    '--runtime-root', applicationRuntimeRoot,
    '--transfer-journal', applicationTransferJournal,
    '--dispatch-journal', join(root, 'remote-application-dispatch.sqlite3'),
    '--database-path', join(root, 'remote-application.duckdb'),
    '--site-key', 'native-standard-transfer-site',
    '--site-generation', '1',
    '--target-triple', targetTriple,
    '--component-cid', applicationComponentCid,
    '--process-hold-id', 'runtime-process:native-application',
    '--bundle-issuer', 'bundle-authority-a',
    '--bundle-key-id', 'key-a',
    '--bundle-public-key-root', applicationRoot,
    '--bundle-public-key-file', 'runtime-public.pem',
    '--ca', join(root, 'ca.crt'),
    '--cert', join(root, 'client.crt'),
    '--key', join(root, 'client.key'),
    '--poll-url', applicationControlOrigin +
      '/v1/sites/native-standard-transfer-site/generations/1/outbound/poll',
    '--observation-url', applicationControlOrigin +
      '/v1/sites/native-standard-transfer-site/generations/1/' +
      'outbound/observations',
    '--operation-capability-cid', operationCapabilityCid,
    '--issuer-capability-cid', issuerCapabilityCid,
    '--input-schema-cid', inputSchemaCid,
    '--input-view-cid', inputViewCid,
    '--input-codec-cid', inputCodecCid,
    '--task-key', 'application-task',
    '--expected-task', '1',
    '--max-polls', '32',
    '--max-rows', '100',
    '--output-chunk-bytes', '4096',
  ];
  const componentCidIndex = applicationArguments.indexOf('--component-cid');
  assert.notEqual(componentCidIndex, -1);
  const mismatchedApplicationArguments = [...applicationArguments];
  mismatchedApplicationArguments[componentCidIndex + 1] =
    `sha256:${'0'.repeat(64)}`;
  const mismatchedApplication = await runCaptured(
    applicationExecutable,
    mismatchedApplicationArguments,
  ).completed;
  assert.notEqual(mismatchedApplication.code, 0);
  const applicationBundleName = `runtime-bundle-${createHash('sha256')
    .update(applicationRuntimeEnvelope.runtimeBundleCid).digest('hex')}`;
  const installedBundlePath = join(applicationRuntimeRoot,
    applicationBundleName);
  const preservedBundlePath = join(applicationRuntimeRoot,
    `${applicationBundleName}.preserved`);
  const requestsBeforeSubstitution = applicationControlRequests;
  await rename(installedBundlePath, preservedBundlePath);
  try {
    const missingComponent = await runCaptured(
      applicationExecutable, applicationArguments,
    ).completed;
    assert.notEqual(missingComponent.code, 0);
    await writeFile(installedBundlePath, 'substituted bundle');
    const substitutedComponent = await runCaptured(
      applicationExecutable, applicationArguments,
    ).completed;
    assert.notEqual(substitutedComponent.code, 0);
    assert.equal(applicationControlRequests, requestsBeforeSubstitution);
  } finally {
    await rm(installedBundlePath, {force: true});
    await rename(preservedBundlePath, installedBundlePath);
  }
  // The signed original fits, but its separate materialized DuckDB copy
  // exceeds this explicit Store limit. The Site must refuse before polling.
  const belowMaterializedCapacity = sizes.materializedBytes - 1;
  const beforeMaterialization = await readReservedBytes();
  assert.equal(beforeMaterialization, sizes.bundleBytes);
  const capacityRefusal = await runCaptured(applicationExecutable, [
    ...applicationArguments, '--max-bytes', String(belowMaterializedCapacity),
  ]).completed;
  assert.notEqual(capacityRefusal.code, 0);
  assert.match(capacityRefusal.stderr, /signed DuckDB component materialization failed/);
  assert.equal(applicationControlRequests, requestsBeforeSubstitution);
  assert.equal(await readReservedBytes(), beforeMaterialization);
  console.log('Native application rejects a DuckDB copy one byte over the explicit Store limit');
  const applicationStartedAt = Date.now();
  const applicationRun = runCaptured(
    applicationExecutable,
    applicationArguments,
  );
  const destinationCompletion = applicationOutputRoute === 'store'
    ? (async () => {
        const planDeadline = Date.now() + 60_000;
        let planBody;
        let lastPlanObservation;
        while (Date.now() < planDeadline) {
          const result = await runCapturedIn('curl', [
            '--silent', '--show-error', '--fail', '--max-time', '2',
            '--request', 'POST',
            '--cert', join(root, 'destination-client.crt'),
            '--key', join(root, 'destination-client.key'),
            '--cacert', join(root, 'ca.crt'),
            '--header', 'content-type: application/json',
            '--data', '{}',
            `${coordinatorOrigin}/v1/coordinator/output-plan`,
          ], {}, undefined, undefined).completed;
          lastPlanObservation = result;
          if (result.code === 0) {
            planBody = result.stdout;
            console.log(JSON.stringify({
              kind: 'native-output-plan-ready',
              elapsedMilliseconds: Date.now() - applicationStartedAt,
            }));
            break;
          }
          if (applicationRun.child.exitCode !== null) {
            assert.fail(JSON.stringify({
              applicationExit: await applicationRun.completed,
              lastPlanObservation,
            }));
          }
          if (coordinatorRun.child.exitCode !== null) {
            assert.fail(JSON.stringify({
              coordinatorExit: await coordinatorRun.completed,
              lastPlanObservation,
            }));
          }
          await new Promise(resolve => setTimeout(resolve, 100));
        }
        assert.notEqual(
          planBody,
          undefined,
          `native output plan unavailable: ${JSON.stringify(
            {
              lastPlanObservation,
              applicationProcess: process.platform === 'linux'
                ? await runCapturedIn('ps', [
                    '-p', String(applicationRun.child.pid),
                    '-o', 'pid,stat,etime,time,comm',
                  ], {}, undefined, undefined).completed
                : undefined,
              applicationStdout: applicationRun.stdoutSnapshot(),
              applicationStderr: applicationRun.stderrSnapshot(),
              coordinatorStdout: coordinatorRun.stdoutSnapshot(),
              coordinatorStderr: coordinatorRun.stderrSnapshot(),
              terminalStatusDropped,
              applicationControlRequests,
              applicationProxyEvents,
              applicationProxyFailures,
            },
          )}`,
        );
        const plan = JSON.parse(planBody!);
        const transferRequest = transferControl.admitJson(
          plan.transfer_request_json,
          plan.physical_manifest_json,
          plan.transfer_request_cid,
          plan.physical_manifest_cid,
          {
            maxChunks: 8,
            maxManifestBytes: 4096,
            maxReferencedBytes: 1048576n,
          },
        );
        nativeApplicationOutputRequestBody =
          transferControl.requestJson(transferRequest);
        nativeApplicationOutputManifestBody =
          transferControl.manifestJson(transferRequest);
        const envelopePath = join(
          productTransferRoot,
          'store-restart-admission.json',
        );
        await waitForSealedStoreUpload(transferServiceOrigin, transferRequest, envelopePath);
        await stopProductTransferService(productTransferService, 'SIGKILL');
        const restartedConfiguration = {
          ...transferServiceConfiguration,
          port: Number(new URL(transferServiceOrigin).port),
        };
        productTransferService = await startProductTransferService(
          restartedConfiguration,
        );
        transferServiceOrigin = productTransferService.origin;
        applicationOutputReceiveArguments = [
          '--sqlite-library', testEnvironment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,
          '--http-library', library,
          '--journal', applicationOutputTransferJournal,
          '--root', applicationOutputTransferRoot,
          '--origin', transferServiceOrigin,
          '--ca', join(root, 'ca.crt'),
          '--cert', join(root, 'destination-client.crt'),
          '--key', join(root, 'destination-client.key'),
          '--request-url',
          `${nativeHttpOrigin}/v1/native-application/output/request`,
          '--manifest-url',
          `${nativeHttpOrigin}/v1/native-application/output/manifest`,
          '--request-cid', transferControl.identity(transferRequest),
          '--manifest-cid', transferControl.requestProjection(transferRequest)[7],
          '--use-id', 'native-application-output-use',
          '--max-chunks', '8',
          '--max-manifest-bytes', '4096',
          '--max-bytes', '1048576',
        ];
        const receivedOutput = runCapturedAtDestination(transferReceiver, [
          ...(applicationOutputReceiveArguments as string[] | undefined)!,
          '--mode', 'receive-output',
        ]);
        const outcome = await receivedOutput.completed;
        assert.equal(outcome.code, 0, outcome.stderr);
        const record = transferControl.admitReplyJson(
          outcome.stdout.trim(),
          transferRequest,
        );
        assert.equal(
          transferControl.recordIsDestinationCommitted(record),
          true,
        );
      })()
    : Promise.resolve();
  const applicationExit = await applicationRun.completed;
  if (applicationExit.code !== 0) {
    if (coordinatorRun.child.exitCode === null &&
        coordinatorRun.child.signalCode === null) {
      coordinatorRun.child.kill('SIGTERM');
    }
    const coordinatorFailure = await coordinatorRun.completed;
    assert.fail(JSON.stringify({
      applicationExit, coordinatorFailure, terminalStatusDropped,
      applicationProxyFailures,
      interruptedCoordinatorExit,
    }));
  }
  await destinationCompletion;
  const coordinatorExit = await coordinatorRun.completed;
  assert.equal((interruptedCoordinatorExit as CapturedExit | undefined)?.signal, 'SIGKILL');
  assert.equal(
    applicationExit.code,
    0,
    JSON.stringify({applicationExit, coordinatorExit}),
  );
  const reservedBytes = await readReservedBytes();
  assert.equal(reservedBytes, sizes.materializedBytes);
  const capacityBytes = 536870912;
  assert(reservedBytes <= capacityBytes);
  console.log('Native application bundle default Store capacity', JSON.stringify({
    ...sizes, reservedBytes, capacityBytes, remainingBytes: capacityBytes - reservedBytes,
  }));
  assert.equal(
    coordinatorExit.code,
    0,
    JSON.stringify({applicationExit, coordinatorExit}),
  );
  assert.equal(terminalStatusDropped, true);
  const applicationEvents = applicationExit.stdout.trim().split('\n')
    .filter(Boolean).map(line => JSON.parse(line));
  assert.deepEqual(
    applicationEvents.map(event => event.kind),
    ['query', 'output-plan', 'output', 'released', 'idle'],
  );
  const coordinatorEvents = coordinatorExit.stdout.trim().split('\n')
    .filter(Boolean).map(line => JSON.parse(line));
  assert.equal(coordinatorEvents.at(-1).kind, 'complete');
  assert.equal(
    coordinatorEvents.at(-1).dispatch_request_cid,
    remoteSiteControl.identity(dispatch),
  );
  assert.ok(coordinatorEvents.at(-1).control_bytes < 3_145_728);
  const reconciled = await runCapturedIn(
    nativeRemoteCoordinator,
    [...coordinatorArguments, '--mode', 'reconcile'],
    {},
    undefined,
    undefined,
  ).completed;
  assert.equal(reconciled.code, 0, reconciled.stderr);
  assert.deepEqual(JSON.parse(reconciled.stdout), {
    kind: 'reconciled',
    dispatch_request_cid: remoteSiteControl.identity(dispatch),
  });

  const reclaimedRun = runCaptured(transferReceiver, [
    ...receiveArguments,
    '--mode', 'reclaim',
  ]);
  const reclaimed = await reclaimedRun.completed;
  assert.equal(reclaimed.code, 0, reclaimed.stderr);
  assert.deepEqual(JSON.parse(reclaimed.stdout), {reclaimed: true});
  assert.deepEqual(await readdir(applicationTransferRoot), []);
  if (inputRoute === 'direct') {
    const repeated = await runCaptured(transferReceiver, [
      ...receiveArguments, '--mode', 'reclaim',
    ]).completed;
    assert.equal(repeated.code, 0, repeated.stderr);
    assert.deepEqual(JSON.parse(repeated.stdout), {reclaimed: true});
    assert.deepEqual(await readdir(applicationTransferRoot), []);
  }
  assert.equal(inputReads, inputChunks.length);
  if (applicationOutputRoute === 'store') {
    assert.notEqual(applicationOutputReceiveArguments, undefined);
    const reclaimedOutputRun = runCapturedAtDestination(transferReceiver, [
      ...(applicationOutputReceiveArguments as string[] | undefined)!,
      '--mode', 'reclaim',
    ]);
    const reclaimedOutput = await reclaimedOutputRun.completed;
    assert.equal(reclaimedOutput.code, 0, reclaimedOutput.stderr);
    assert.deepEqual(JSON.parse(reclaimedOutput.stdout), {reclaimed: true});
    assert.deepEqual(await readdir(applicationOutputTransferRoot), []);
  }
  await stopProductTransferService(productTransferService);
  productTransferService = undefined;
} finally {
  if (inputStoreSender !== undefined) {
    if (inputStoreSender.child.exitCode === null && inputStoreSender.child.signalCode === null) {
      inputStoreSender.child.kill('SIGTERM');
    }
    await inputStoreSender.completed.catch(() => undefined);
  }
  if (effectReviewServer !== undefined) {
    effectReviewServer.close();
    await once(effectReviewServer, 'close');
  }
  await effectCheckpointServer?.close();
  releaseStalePoll?.();
  if (applicationControlProxy !== undefined) {
    applicationControlProxy.close();
    await once(applicationControlProxy, 'close');
  }
  if (productTransferService !== undefined &&
      stopProductTransferService !== undefined) {
    try { await stopProductTransferService(productTransferService); }
    catch (error) { console.error(error); }
  }
  if (standardGateway !== undefined) {
    await standardGateway.close();
  }
  if (bearerServers !== undefined) {
    await bearerServers.close();
  }
  if (server !== undefined) {
    server.close();
    await once(server, 'close');
  }
  if (process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
    await rm(root, {recursive: true, force: true});
  }
}
