import {copyNativePreparationTools} from './native-preparation-lanes.mjs';
import {nativeResidentPortableCoreBuildArgs, prepareNativeResidentPortableCore} from './native-resident-portable-preparation.mjs';
import {runNativeQueryTests} from './native-query-coverage.mjs';
import {assertTestExecution} from './test-execution.mjs';
import {timedRemoteAsyncPhase, timedRemotePhase} from './fixtures/native-remote-phase-timing.mjs';
import {nativeDirectTransferSiteArguments} from './fixtures/native-direct-transfer-site.mjs';
import assert from 'node:assert/strict';
import {execFileSync, spawn, type ChildProcess} from 'node:child_process';
import {createHash, generateKeyPairSync, X509Certificate, type BinaryLike} from 'node:crypto';
import {existsSync} from 'node:fs';
import {mkdir, mkdtemp, readFile, readdir, rm, stat, writeFile} from 'node:fs/promises';
import {createServer, type AddressInfo} from 'node:net';
import {request as httpsRequest} from 'node:https';
import {delimiter, dirname, isAbsolute, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {remoteBundleControl} from '../adapters/host-common/remote-bundle-control.mjs';
import {remoteTransferControl} from '../adapters/host-common/remote-transfer-control.mjs';
import {createLocalRetainedStore} from '../adapters/store-local/files.mjs';
import {startHttpsDirectTransferReceiver} from
  '../adapters/site-node/https-direct-transfer.fixture.mjs';
import {openSqliteTransferJournal} from
  '../adapters/site-node/sqlite-transfer-journal.mjs';
import {signRemoteRuntimeBundle} from
  '../adapters/site-node/remote-bundle-signature.mjs';

type TransferControl = ReturnType<typeof remoteTransferControl>;
type SiteCertificates = Pick<Awaited<ReturnType<typeof issueTestCertificates>>, 'ca' | 'cert' | 'key'>;
type SiteReply = {status: number | undefined; body: string};
type ChildExit = {code: number | null; signal: NodeJS.Signals | null};

const repositoryRoot = fileURLToPath(new URL('../', import.meta.url));
const evidenceCid = (value: BinaryLike) =>
  `sha256:${createHash('sha256').update(value).digest('hex')}`;
const scratchParent = process.env.ACTQL_TEST_SCRATCH_ROOT;
if (typeof scratchParent !== 'string' || scratchParent.length === 0) {
  throw new Error('ACTQL_TEST_SCRATCH_ROOT is required');
}
await mkdir(scratchParent, {recursive: true});
const root = await mkdtemp(join(scratchParent, 'native-remote-runtime-'));
const storeRoot = join(root, 'store');
const agentRoot = join(root, 'agent');
const standardRoot = join(root, 'standard');
const valuesRoot = join(root, 'values');
const valuesHttpsRoot = join(root, 'values-https');
await mkdir(storeRoot, {recursive: true});
await mkdir(agentRoot, {recursive: true});
await mkdir(standardRoot, {recursive: true});
await mkdir(valuesRoot, {recursive: true});
await mkdir(valuesHttpsRoot, {recursive: true});

const openssl = (...args: string[]) => execFileSync('openssl', args,
  {cwd: root, stdio: 'ignore'});

async function issueTestCertificates() {
  openssl('genrsa', '-out', 'ca.key', '2048');
  openssl('req', '-x509', '-new', '-key', 'ca.key', '-out',
    'ca.crt', '-subj', '/CN=ActQL Values Test CA', '-days', '1');
  await writeFile(join(root, 'server.ext'),
    'subjectAltName=DNS:localhost,IP:127.0.0.1\n' +
      'extendedKeyUsage=serverAuth\n');
  await writeFile(join(root, 'client.ext'),
    'extendedKeyUsage=clientAuth\n');
  for (const name of ['server', 'coordinator', 'other']) {
    openssl('genrsa', '-out', `${name}.key`, '2048');
    openssl('req', '-new', '-key', `${name}.key`, '-out',
      `${name}.csr`, '-subj', `/CN=${name}`);
    openssl('x509', '-req', '-in', `${name}.csr`, '-CA', 'ca.crt',
      '-CAkey', 'ca.key', '-CAcreateserial', '-out', `${name}.crt`,
      '-days', '1', '-extfile', name === 'server'
        ? 'server.ext' : 'client.ext');
  }
  const certificate = await readFile(join(root, 'coordinator.crt'));
  return {
    ca: await readFile(join(root, 'ca.crt')),
    cert: certificate,
    key: await readFile(join(root, 'coordinator.key')),
    otherCert: await readFile(join(root, 'other.crt')),
    otherKey: await readFile(join(root, 'other.key')),
    peer: new X509Certificate(certificate).fingerprint256,
  };
}

function sendValuesSiteRequest(tls: SiteCertificates, port: number, path: string, body: string, cid: string,
  {hostname = 'localhost', loseReply = false, freshConnection = false}:
    {hostname?: string; loseReply?: boolean; freshConnection?: boolean} = {}) {
  return new Promise<SiteReply>((resolve, reject) => {
    const call = httpsRequest({
      hostname, port, path, method: 'POST',
      ca: tls.ca, cert: tls.cert, key: tls.key,
      ...(freshConnection ? {agent: false} : {}),
      headers: {
        'content-type': 'application/json',
        'content-length': Buffer.byteLength(body),
        'actql-dispatch-cid': cid,
      },
      signal: AbortSignal.timeout(10000),
    }, response => {
      if (loseReply) {
        // The first operation settles at the receiver, but the caller gets
        // no ACK body and must present the same original request again.
        response.destroy();
        resolve({status: response.statusCode, body: ''});
        return;
      }
      let text = '';
      response.setEncoding('utf8');
      response.on('data', chunk => {
        text += chunk;
        if (text.length > 262144) call.destroy(
          new Error('Site response exceeded test bound'));
      });
      response.on('end', () => resolve({status: response.statusCode, body: text}));
      response.on('error', reject);
    });
    call.on('error', reject);
    call.end(body);
  });
}

// The alternate peer is selected only with both same-cohort Native tools.
// Leave the legacy fixture selectable until its write and loss oracles agree.
async function openNativeValuesDestination(tls: SiteCertificates, peer: string,
  environment: NodeJS.ProcessEnv) {
  const executable = environment.ACTQL_TEST_NATIVE_VALUES_DIRECT_SITE_EXECUTABLE;
  const receiver = environment.ACTQL_TEST_NATIVE_VALUES_TRANSFER_RECEIVE_EXECUTABLE;
  if (executable === undefined && receiver === undefined) return undefined;
  assert(executable && receiver && isAbsolute(executable) && isAbsolute(receiver),
    'Select both absolute Native destination executables');
  assert(environment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY);
  const sqlite = environment.ACTQL_TEST_NATIVE_SQLITE_LIBRARY;
  const host = '127.0.0.1';
  const reservation = createServer();
  await new Promise<void>((resolve, reject) => {
    reservation.once('error', reject);
    reservation.listen(0, host, resolve);
  });
  const port = (reservation.address() as AddressInfo).port;
  await new Promise<void>((resolve, reject) => {
    reservation.close(error => error ? reject(error) : resolve());
  });
  const retainedRoot = join(root, 'common-direct-retained');
  const journalPath = join(root, 'common-direct-journal');
  await mkdir(retainedRoot, {mode: 0o700});
  const certificatePath = join(root, 'server.crt');
  const caPath = join(root, 'ca.crt');
  const originalCertificatePath = join(root, 'coordinator.crt');
  const arguments_ = await nativeDirectTransferSiteArguments({
    host, port, certificatePath, caPath,
    keyPath: join(root, 'server.key'), journalPath, root: retainedRoot,
    sourceAuthority: {
      certificatePath: originalCertificatePath,
      siteKey: 'native-values-site',
      siteGeneration: 1,
    },
    destinationSiteKey: 'values-store',
    destinationSiteGeneration: 1,
    sourceGrantCid: evidenceCid('values-source-grant'),
    destinationGrantCid: evidenceCid('values-destination-grant'),
    routeCapabilityCid: evidenceCid('values-route-capability'),
    maxControlBytes: 131072,
    maxObjects: 4,
    maxChunks: 4,
    maxManifestBytes: 10000,
    maxBytes: 1048576,
  }, sqlite, originalCertificatePath);
  assert.equal(new X509Certificate(tls.cert).fingerprint256, peer);
  const child = spawn(executable, [...arguments_, '--count-chunk-requests'],
    {env: environment, stdio: ['ignore', 'pipe', 'inherit']});
  let chunkRequestCount = '';
  child.stdout.setEncoding('utf8');
  child.stdout.on('data', chunk => { chunkRequestCount += chunk; });
  const exited = new Promise<ChildExit>((resolve, reject) => {
    child.once('error', reject);
    child.once('close', (code, signal) => resolve({code, signal}));
  });
  void exited.catch(() => {});
  const deadline = Date.now() + 10000;
  let ready = false;
  try {
    while (child.exitCode === null && child.signalCode === null && Date.now() < deadline) {
      const probe = await sendValuesSiteRequest(tls, port, '/v1/ready', '', 'probe',
        {hostname: host, freshConnection: true})
        .catch(() => undefined);
      if (probe?.status === 404) {
        ready = true;
        break;
      }
      await new Promise(resolve => setTimeout(resolve, 25));
    }
    assert(ready, 'Native direct destination did not accept mTLS');
  } finally {
    if (!ready) {
      child.kill('SIGTERM');
      await exited;
    }
  }
  const requestRoot = join(root, 'common-direct-original');
  const close = async (expectedChunks: number | undefined) => {
    try {
      const reply = await sendValuesSiteRequest(tls, port, '/v1/admin/shutdown', '', 'close',
        {hostname: host, freshConnection: true});
      assert.equal(reply.status, 200);
      assert.deepEqual(JSON.parse(reply.body), {closed: true});
      assert.deepEqual(await exited, {code: 0, signal: null});
      if (expectedChunks !== undefined) {
        assert.equal(chunkRequestCount.trim(), String(expectedChunks),
          'Native destination only received the original chunk PUTs');
      }
    } finally {
      if (child.exitCode === null && child.signalCode === null) child.kill('SIGTERM');
      await exited;
    }
  };
  return {
    origin: `https://${host}:${port}`,
    close,
    async retainRequest(requestBody: string, manifestBody: string, requestCid: string, manifestCid: string) {
      await mkdir(requestRoot, {mode: 0o700});
      await Promise.all([
        writeFile(join(requestRoot, 'request.json'), requestBody, {mode: 0o600, flag: 'wx'}),
        writeFile(join(requestRoot, 'manifest.json'), manifestBody, {mode: 0o600, flag: 'wx'}),
      ]);
      const observe = (mode: 'receive-output' | 'reclaim') => execFileSync(receiver, [
        '--sqlite-library', sqlite, '--journal', `${journalPath}.sqlite3`,
        '--root', retainedRoot, '--request-root', requestRoot,
        '--request-cid', requestCid, '--manifest-cid', manifestCid,
        '--use-id', 'direct-destination', '--mode', mode,
        '--max-record-bytes', '131072', '--max-chunks', '4',
        '--max-manifest-bytes', '10000', '--max-bytes', '1048576',
        '--max-objects', '4',
      ], {env: environment, encoding: 'utf8'}).trim();
      const snapshot = async () => {
        const names = (await readdir(retainedRoot)).sort();
        assert.equal(names.length, 2, 'one Native holding per original chunk');
        return await Promise.all(names.map(async name => {
          const path = join(retainedRoot, name);
          const raw = await readFile(path);
          const info = await stat(path, {bigint: true});
          return {name, inode: info.ino, modified: info.mtimeNs, raw};
        }));
      };
      return {
        snapshot,
        receive: () => observe('receive-output'),
        async reclaim() {
          assert.deepEqual(JSON.parse(observe('reclaim')), {reclaimed: true});
          assert.deepEqual(await readdir(retainedRoot), []);
        },
      };
    },
  };
}

async function testValuesHttps(tls: Awaited<ReturnType<typeof issueTestCertificates>>,
  environment: NodeJS.ProcessEnv, transferControl: TransferControl) {
  const externalDriver = process.env.ACTQL_TEST_NATIVE_VALUES_DRIVER;
  const externalDestinationDriver =
    process.env.ACTQL_TEST_NATIVE_VALUES_DESTINATION_DRIVER;
  const nativePeerSelected = environment.ACTQL_TEST_NATIVE_VALUES_DIRECT_SITE_EXECUTABLE !== undefined ||
    environment.ACTQL_TEST_NATIVE_VALUES_TRANSFER_RECEIVE_EXECUTABLE !== undefined;
  assert(!nativePeerSelected || (externalDriver === undefined && externalDestinationDriver === undefined),
    'Choose either the Native destination or the separate external driver');
  const destinationAttempts: Array<{phase: string; peer: {sourceSite: string; sourceSiteGeneration: number}; requestCid: string}> = [];
  const destinationStore = externalDriver === undefined && !nativePeerSelected ?
    await createLocalRetainedStore({
      parentDirectory: root, capacityBytes: 1048576,
      maxFrameBytes: 1048576, maxEntries: 4, maxReadersPerBody: 2,
    }) : undefined;
  const destinationJournal = destinationStore === undefined ? undefined :
    openSqliteTransferJournal(join(root, 'values-direct-journal'), {
      destinationSiteKey: 'values-store', destinationSiteGeneration: 1,
      maxChunks: 4, maxManifestBytes: 10000,
      maxReferencedBytes: 1048576n,
    });
  const destination = destinationStore === undefined ||
    destinationJournal === undefined ? undefined :
    await startHttpsDirectTransferReceiver({
      key: await readFile(join(root, 'server.key')),
      cert: await readFile(join(root, 'server.crt')),
      ca: tls.ca,
      sourceAuthorities: new Map([[tls.peer, {
        siteKey: 'native-values-site', siteGeneration: 1,
      }]]),
      destinationSiteKey: 'values-store',
      destinationSiteGeneration: 1,
      control: transferControl,
      journal: destinationJournal,
      store: destinationStore,
      authorize: ({request, peer, phase}) => {
        destinationAttempts.push({phase, peer,
          requestCid: transferControl.identity(request)});
        const projection = transferControl.requestProjection(request);
        return peer.sourceSite === 'native-values-site' &&
          peer.sourceSiteGeneration === 1 &&
          projection[10] === evidenceCid('values-source-grant') &&
          projection[11] === evidenceCid('values-destination-grant') &&
          projection[12] === evidenceCid('values-route-capability');
      },
      maxControlBytes: 131072, maxManifestBytes: 10000,
      maxChunks: 4, maxReferencedBytes: 1048576n,
      maxFrameBytes: 1048576,
    });
  if (destination !== undefined) {
    const probe = await sendValuesSiteRequest(tls, destination.port,
      '/v1/ready', '{}', 'probe');
    assert.equal(probe.status, 404);
  }
  // Build before an external driver accepts work. Compilation latency must
  // not be mistaken for an unavailable Site during its first observation.
  timedRemotePhase('values-build', () => execFileSync(moon, ['test',
    'src/native_values_integration/values_fixture_wbtest.mbt',
    '--target', 'native', '--strip', '--build-only', ...nativeTargetArguments], {
    cwd: repositoryRoot, env: nativeEnvironment(environment), stdio: 'inherit',
  }));
  const nativeDestination = await openNativeValuesDestination(tls, tls.peer, environment);
  let destinationChild: ChildProcess | undefined;
  let destinationExited: Promise<ChildExit> | undefined;
  let externalDestinationOrigin: string | undefined;
  let acceptedRunEnvironment: Record<string, string> = {};
  if (externalDestinationDriver !== undefined) {
    if (externalDriver === undefined ||
        !isAbsolute(externalDestinationDriver)) {
      throw new Error('external destination requires an absolute driver');
    }
    const destinationReady = join(root, 'destination-ready');
    destinationChild = spawn(process.execPath,
      ['--experimental-strip-types', externalDestinationDriver], {
        cwd: process.env.ACTQL_TEST_NATIVE_VALUES_DESTINATION_CWD ??
          dirname(externalDestinationDriver),
        env: {...environment,
          ACTQL_TEST_NATIVE_VALUES_DESTINATION_READY_PATH: destinationReady,
          ACTQL_TEST_NATIVE_VALUES_ACCEPTED_RUN_PATH:
            join(root, 'accepted-run.json'),
          ACTQL_TEST_NATIVE_VALUES_DESTINATION_STATE_ROOT:
            join(root, 'cloud-destination'),
          ACTQL_TEST_NATIVE_VALUES_TLS_CA: join(root, 'ca.crt'),
          ACTQL_TEST_NATIVE_VALUES_TLS_SERVER_CERT: join(root, 'server.crt'),
          ACTQL_TEST_NATIVE_VALUES_TLS_SERVER_KEY: join(root, 'server.key'),
          ACTQL_TEST_NATIVE_VALUES_TLS_CERT: join(root, 'coordinator.crt'),
          ACTQL_TEST_NATIVE_VALUES_TLS_KEY: join(root, 'coordinator.key'),
        },
        stdio: 'inherit',
      });
    destinationExited = new Promise((resolve, reject) => {
      destinationChild!.once('error', reject);
      destinationChild!.once('exit', (code, signal) =>
        resolve({code, signal}));
    });
    try {
      const deadline = Date.now() + 30000;
      while (!existsSync(destinationReady)) {
        if (destinationChild.exitCode !== null ||
            destinationChild.signalCode !== null || Date.now() >= deadline) {
          throw new Error('external destination did not become ready');
        }
        await new Promise(resolve => setTimeout(resolve, 25));
      }
      externalDestinationOrigin =
        (await readFile(destinationReady, 'utf8')).trim();
      const selected = new URL(externalDestinationOrigin);
      if (selected.protocol !== 'https:' ||
          selected.hostname !== 'localhost' ||
          selected.pathname !== '/' || selected.search || selected.hash) {
        throw new Error('invalid external destination origin');
      }
      const acceptedPath = join(root, 'accepted-run.json');
      if (existsSync(acceptedPath)) {
        const accepted = JSON.parse(await readFile(acceptedPath, 'utf8'));
        const required = ['RUN_ID', 'CREATED_AT', 'VALID_UNTIL',
          'RUN_DEFINITION_CID', 'DISPATCH_ID', 'DISPATCH_CID'];
        // A namespace-scoped driver also names its scope and coordinator
        // authority; both or neither.
        const names = accepted !== null && typeof accepted === 'object' &&
          'SCOPE_ID' in accepted ?
          [...required, 'SCOPE_ID', 'COORDINATOR_AUTHORITY'] : required;
        if (accepted === null || typeof accepted !== 'object' ||
            Array.isArray(accepted) ||
            Object.keys(accepted).sort().join('\0') !==
              names.toSorted().join('\0') ||
            names.some(name => typeof accepted[name] !== 'string' ||
              accepted[name].length === 0)) {
          throw new Error('invalid accepted native Run handoff');
        }
        acceptedRunEnvironment = Object.fromEntries(names.map(name =>
          [`ACTQL_TEST_NATIVE_VALUES_${name}`, accepted[name]]));
      }
    } catch (error) {
      if (destinationChild.exitCode === null &&
          destinationChild.signalCode === null) {
        destinationChild.kill('SIGTERM');
      }
      await destinationExited.catch(() => undefined);
      throw error;
    }
  }
  const child = spawn(moon, [
    'test', 'src/native_values_integration/values_fixture_wbtest.mbt',
    '--target', 'native', '--strip', ...nativeTargetArguments,
  ], {cwd: repositoryRoot, env: nativeEnvironment(destination === undefined &&
    nativeDestination === undefined && externalDestinationOrigin === undefined ? environment : {
    ...environment,
    ...acceptedRunEnvironment,
    ...(Object.keys(acceptedRunEnvironment).length === 0 ? {} :
      {ACTQL_TEST_NATIVE_VALUES_HTTP_REQUESTS: '16'}),
    ACTQL_TEST_NATIVE_VALUES_DIRECT_ORIGIN:
      nativeDestination?.origin ?? destination?.origin ?? externalDestinationOrigin,
    ACTQL_TEST_NATIVE_VALUES_TLS_CLIENT_CERT:
      join(root, 'coordinator.crt'),
    ACTQL_TEST_NATIVE_VALUES_TLS_CLIENT_KEY:
      join(root, 'coordinator.key'),
    ACTQL_TEST_NATIVE_VALUES_HTTP_LIBRARY:
      process.env.ACTQL_TEST_NATIVE_HTTP_LIBRARY ??
      (process.platform === 'darwin' ? '/usr/lib/libcurl.4.dylib' :
        'libcurl.so.4'),
  }), stdio: ['ignore', 'pipe', 'pipe']});
  let stdout = '';
  let stderr = '';
  child.stdout.setEncoding('utf8');
  child.stdout.on('data', chunk => { stdout += chunk; });
  child.stderr.setEncoding('utf8');
  child.stderr.on('data', chunk => { stderr += chunk; });
  const exited = new Promise<void>((resolve, reject) => {
    child.on('error', reject);
    child.on('close', (code, signal) => {
      try {
        const checked = assertTestExecution('moon', moon,
          ['test', 'src/native_values_integration/values_fixture_wbtest.mbt',
            '--target', 'native', '--strip', ...nativeTargetArguments],
          {status: code, signal, stdout, stderr});
        assert.equal(checked.counts!.passed, 1);
        resolve();
      } catch (error) { reject(error); }
    });
  });
  void exited.catch(() => {});
  let nativeExpectedChunks: number | undefined;
  try {
    const readyPath = join(valuesHttpsRoot, 'https-ready');
    const deadline = Date.now() + 60000;
    while (!existsSync(readyPath)) {
      if (child.exitCode !== null || Date.now() >= deadline) {
        throw new Error('native Values Site did not become ready');
      }
      await new Promise(resolve => setTimeout(resolve, 25));
    }
    const [portText, cid, dispatch, query, outputPlan] =
      (await readFile(readyPath, 'utf8')).trimEnd().split('\n');
    if ([portText, cid, dispatch, query, outputPlan].some(value => !value)) {
      throw new Error('incomplete native Values Site route');
    }
    const port = Number(portText);
    if (!Number.isInteger(port) || port < 1 || port > 65535) {
      throw new Error('invalid native Values Site port');
    }
    const path = '/v1/sites/native-values-site/generations/1/dispatches';
    if (externalDriver !== undefined) {
      if (!isAbsolute(externalDriver)) {
        throw new Error('native Values driver path must be absolute');
      }
      execFileSync(process.execPath, ['--experimental-strip-types',
        externalDriver], {
        cwd: repositoryRoot,
        env: {
          ...process.env,
          ACTQL_TEST_NATIVE_VALUES_READY_PATH: readyPath,
          ACTQL_TEST_NATIVE_VALUES_TLS_CA: join(root, 'ca.crt'),
          ACTQL_TEST_NATIVE_VALUES_TLS_CERT: join(root, 'coordinator.crt'),
          ACTQL_TEST_NATIVE_VALUES_TLS_KEY: join(root, 'coordinator.key'),
          ACTQL_TEST_NATIVE_VALUES_TLS_OTHER_CERT: join(root, 'other.crt'),
          ACTQL_TEST_NATIVE_VALUES_TLS_OTHER_KEY: join(root, 'other.key'),
          ...(externalDestinationOrigin === undefined ? {} : {
            ACTQL_TEST_NATIVE_VALUES_DIRECT_ORIGIN:
              externalDestinationOrigin,
          }),
        },
        stdio: 'inherit',
      });
      await exited;
      process.stdout.write('Native Values external mTLS driver passed.\n');
      return;
    }
    const foreign = await sendValuesSiteRequest({
      ...tls, cert: tls.otherCert, key: tls.otherKey,
    }, port, path, dispatch, cid);
    assert.equal(foreign.status, 404);
    const missing = await sendValuesSiteRequest(tls, port,
      `${path}/query`, query, cid);
    if (missing.status !== 404) throw new Error('missing dispatch was not 404');
    const first = await sendValuesSiteRequest(tls, port,
      path, dispatch, cid);
    if (first.status !== 200) throw new Error(`dispatch failed: ${first.body}`);
    assert.equal(JSON.parse(first.body).dispatch_request_cid, cid);
    assert.equal(JSON.parse(first.body).version,
      'actql-remote-dispatch-response/0.1');
    const duplicate = await sendValuesSiteRequest(tls, port,
      path, dispatch, cid);
    if (duplicate.status !== 200 || duplicate.body !== first.body) {
      throw new Error('exact retransmission changed the Site reply');
    }
    const observed = await sendValuesSiteRequest(tls, port,
      `${path}/query`, query, cid);
    if (observed.status !== 200) throw new Error('Site evidence query failed');
    const status = JSON.parse(observed.body);
    assert.equal(status.dispatch_request_cid, cid);
    assert.equal(status.version, 'actql-remote-dispatch-status/0.1');
    assert.ok(status.evidence && status.subject && status.measurement);
    const plan = await sendValuesSiteRequest(tls, port,
      `${path}/outputs/plan`, outputPlan, cid);
    if (plan.status !== 200) {
      throw new Error(`Site output planning failed: ${plan.body}`);
    }
    const planned = JSON.parse(plan.body);
    assert.equal(planned.version, 'actql-remote-output-plan/0.1');
    assert.equal(planned.dispatch_request_cid, cid);
    assert.equal(planned.subject_cid, status.subject.cid);
    const sent = await sendValuesSiteRequest(tls, port,
      `${path}/outputs/execute`, outputPlan, cid, {
        loseReply: nativeDestination !== undefined,
      });
    if (sent.status !== 200) {
      throw new Error(`Site direct output failed: ${sent.body}; ` +
        `destination attempts: ${JSON.stringify(destinationAttempts)}; ` +
        `store: ${JSON.stringify(destinationStore?.status())}`);
    }
    const transfer = transferControl.admitJson(
      planned.transfer_request_json, planned.physical_manifest_json,
      planned.transfer_request_cid, planned.physical_manifest_cid,
      {maxChunks: 4, maxManifestBytes: 10000,
        maxReferencedBytes: 1048576n},
    );
    if (nativeDestination !== undefined) {
      assert.equal(sent.body, '');
      const retained = await nativeDestination.retainRequest(
        planned.transfer_request_json, planned.physical_manifest_json,
        planned.transfer_request_cid, planned.physical_manifest_cid,
      );
      const originalAck = retained.receive();
      const committed = transferControl.admitReplyJson(originalAck, transfer);
      assert.equal(transferControl.recordIsDestinationCommitted(committed), true);
      const original = await retained.snapshot();
      assert.equal(Buffer.concat(original.map(value => value.raw)).toString('utf8'),
        '[{"id":1},{"id":2}]');
      const replayed = await sendValuesSiteRequest(tls, port,
        `${path}/outputs/execute`, outputPlan, cid);
      assert.equal(replayed.status, 200);
      assert.equal(replayed.body, originalAck);
      assert.equal(retained.receive(), originalAck);
      assert.deepEqual(await retained.snapshot(), original);
      await retained.reclaim();
      await exited;
      nativeExpectedChunks = original.length;
      return;
    }
    const committed = transferControl.admitReplyJson(sent.body, transfer);
    assert.equal(transferControl.recordIsDestinationCommitted(committed), true);
    assert.equal(destinationStore!.status().holdings, 2);
    const writes = destinationAttempts.filter(value =>
      value.phase === 'write').length;
    assert.ok(writes > 0);
    const replayed = await sendValuesSiteRequest(tls, port,
      `${path}/outputs/execute`, outputPlan, cid);
    assert.equal(replayed.status, 200);
    assert.equal(replayed.body, sent.body);
    assert.equal(destinationStore!.status().holdings, 2);
    assert.equal(destinationAttempts.filter(value =>
      value.phase === 'write').length, writes);
    const transferred: Buffer[][] = [];
    const claim = await destination!.consume(planned.transfer_request_cid,
      () => true, async (index, frame) => {
        (transferred[index] ??= []).push(Buffer.from(frame));
      });
    assert.equal(claim.destinationReceiptCid.startsWith('sha256:'), true);
    assert.equal(Buffer.concat(transferred.flat()).toString('utf8'),
      '[{"id":1},{"id":2}]');
    assert.equal(await destination!.release(planned.transfer_request_cid), true);
    await exited;
    process.stdout.write('Native Values mTLS dispatch and direct output passed.\n');
  } catch (error) {
    if (child.exitCode === null) child.kill('SIGTERM');
    try { await exited; } catch {}
    throw new Error(`native Values HTTPS exchange failed: ${stdout}\n${stderr}`,
      {cause: error});
  } finally {
    if (child.exitCode === null) child.kill('SIGTERM');
    if (destinationChild !== undefined) {
      if (destinationChild.exitCode === null &&
          destinationChild.signalCode === null) {
        destinationChild.kill('SIGTERM');
      }
      await destinationExited;
    }
    if (nativeDestination !== undefined) {
      await nativeDestination.close(nativeExpectedChunks);
      if (nativeExpectedChunks !== undefined) {
        process.stdout.write('Native Values mTLS and direct Native destination replay passed.\n');
      }
    }
    if (destination !== undefined) {
      try { await destination.close(); }
      catch (error) {
        if ((error as NodeJS.ErrnoException | null)?.code !== 'RemoteTransferCleanupPending') throw error;
      }
    }
    destinationJournal?.close();
    destinationStore?.close();
    if (destinationStore !== undefined) await destinationStore.cleanup();
  }
}

const portableMoon = join(process.env.MOON_HOME ?? '', 'bin', 'moon');
const nativeMoonHome = join(root, 'compiler-tool');
const moon = join(nativeMoonHome, 'bin', 'moon');
const valuesHttpsOnly = process.argv.includes('--values-https-only');
const focusedBuildArguments = valuesHttpsOnly ? ['--frozen', '-j', '2'] : [];
// Preserve stripped and default Query profiles in separate generated roots.
const nativeTargetArguments = ['--target-dir', join(root, 'native-strip-build'), ...focusedBuildArguments];
const nativeEnvironment = (environment: NodeJS.ProcessEnv) => ({...environment, MOON_HOME: nativeMoonHome,
  PATH: join(nativeMoonHome, 'bin') + delimiter + (environment.PATH ?? '')});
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
const duckdbLibraryName = process.platform === 'darwin'
  ? 'libduckdb.dylib'
  : 'libduckdb.so';
const duckdbLibrary = process.env.ACTQL_TEST_DUCKDB_LIBRARY ?? join(
  repositoryRoot,
  'adapters',
  'connectors',
  'duckdb',
  'node',
  'node_modules',
  '@duckdb',
  `node-bindings-${process.platform}-${process.arch}`,
  duckdbLibraryName,
);
if (!existsSync(duckdbLibrary)) {
  throw new Error(`native DuckDB library is required: ${duckdbLibrary}`);
}
const targetTriple = process.platform === 'darwin' && process.arch === 'arm64'
  ? 'aarch64-apple-darwin'
  : process.platform === 'linux' && process.arch === 'x64'
    ? 'x86_64-unknown-linux-gnu'
    : undefined;
if (targetTriple === undefined) {
  throw new Error(
    `unsupported native runtime test target ${process.platform}/${process.arch}`,
  );
}

let verificationSucceeded = false;
try {
  // One verified private compiler/Core installation per original invocation.
  // No Node-wide environment or installed preparation bytes are changed.
  const nativeToolMarker = JSON.stringify({pin: JSON.parse(await readFile(join(repositoryRoot, 'toolchain.json'), 'utf8')),
    platform: process.platform + '-' + process.arch});
  timedRemotePhase('compiler-copy', () => copyNativePreparationTools(process.env.MOON_HOME!, nativeMoonHome,
    nativeToolMarker));
  const portableCorePath = timedRemotePhase('portable-core', () => prepareNativeResidentPortableCore(repositoryRoot, {
    prepare: () => execFileSync(portableMoon, [...nativeResidentPortableCoreBuildArgs, ...focusedBuildArguments],
      {cwd: repositoryRoot, encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']})
  }));
  const moonModule = await import(pathToFileURL(portableCorePath).href);
  const control = remoteBundleControl(moonModule);
  const keys = generateKeyPairSync('ed25519');
  const component = Buffer.from('native-runtime');
  const manifest = control.prepare({
    issuerAuthority: 'bundle-authority-a',
    bundleName: 'native-runtime',
    revision: 'native/1',
    targetTriple,
    componentCid: `sha256:${createHash('sha256')
      .update(component).digest('hex')}`,
    componentBytes: BigInt(component.byteLength),
    connectorRegistration: 'local',
    connectorRevision: 'local/1',
    strategyRevision: 'strategy/1',
  });
  const envelope = signRemoteRuntimeBundle(manifest, control, {
    keyId: 'key-a',
    privateKey: keys.privateKey,
  });
  if (!valuesHttpsOnly) {
    // Real processes hold and hand over the Site executor slot lock.
    const slotRoot = join(root, 'executor-slot');
    await mkdir(slotRoot, {recursive: true, mode: 0o700});
    timedRemotePhase('executor', () => execFileSync(moon, [
      'test', 'src/platform_native/executor_slot', '--target', 'native', '--strip', ...nativeTargetArguments,
    ], {
      cwd: repositoryRoot,
      env: nativeEnvironment({...process.env, ACTQL_TEST_NATIVE_EXECUTOR_SLOT_ROOT: slotRoot}),
      stdio: 'inherit',
    }));
  }
  if (!valuesHttpsOnly) timedRemotePhase('runtime', () => execFileSync(moon, [
    'test', 'src/platform_native/remote_runtime/native_test',
    '--target', 'native', '--strip', ...nativeTargetArguments,
  ], {
    cwd: repositoryRoot,
    env: nativeEnvironment({
      ...process.env,
      ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
      ACTQL_TEST_NATIVE_CRYPTO_LIBRARY: cryptoLibrary,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_ROOT: storeRoot,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_TARGET: targetTriple,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY:
        keys.publicKey.export({type: 'spki', format: 'pem'}) as string,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY: envelope.body,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID: envelope.runtimeBundleCid,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE: envelope.signature,
    }),
    stdio: 'inherit',
  }));
  if (!valuesHttpsOnly) await timedRemoteAsyncPhase('query', () => runNativeQueryTests(moon, 'remote-runtime', {
    targetDirectory: join(root, 'native-query-build'),
    cwd: repositoryRoot,
    env: nativeEnvironment({
      ...process.env,
      ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
      ACTQL_TEST_NATIVE_CRYPTO_LIBRARY: cryptoLibrary,
      ACTQL_TEST_DUCKDB_LIBRARY: duckdbLibrary,
      ACTQL_TEST_NATIVE_REMOTE_STANDARD_ROOT: standardRoot,
      ACTQL_TEST_NATIVE_REMOTE_VALUES_ROOT: valuesRoot,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_TARGET: targetTriple,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY:
        keys.publicKey.export({type: 'spki', format: 'pem'}) as string,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY: envelope.body,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID: envelope.runtimeBundleCid,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE: envelope.signature,
    }),
  }));
  const valuesTls = await issueTestCertificates();
  await timedRemoteAsyncPhase('values-exchange', () => testValuesHttps(valuesTls, {
    ...process.env,
    ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
    ACTQL_TEST_NATIVE_CRYPTO_LIBRARY: cryptoLibrary,
    ACTQL_TEST_DUCKDB_LIBRARY: duckdbLibrary,
    ACTQL_TEST_NATIVE_REMOTE_VALUES_ROOT: valuesHttpsRoot,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_TARGET: targetTriple,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY:
      keys.publicKey.export({type: 'spki', format: 'pem'}) as string,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY: envelope.body,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID: envelope.runtimeBundleCid,
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE: envelope.signature,
    ACTQL_TEST_NATIVE_VALUES_HTTPS_CERT: join(root, 'server.crt'),
    ACTQL_TEST_NATIVE_VALUES_HTTPS_KEY: join(root, 'server.key'),
    ACTQL_TEST_NATIVE_VALUES_HTTPS_CA: join(root, 'ca.crt'),
    ACTQL_TEST_NATIVE_VALUES_HTTPS_PEER: valuesTls.peer,
  }, remoteTransferControl(moonModule)));
  if (!valuesHttpsOnly) timedRemotePhase('agent', () => execFileSync(moon, [
    'test', 'src/platform_native/remote_agent/native_test',
    '--target', 'native', '--strip', ...nativeTargetArguments,
  ], {
    cwd: repositoryRoot,
    env: nativeEnvironment({
      ...process.env,
      ACTQL_TEST_NATIVE_SQLITE_LIBRARY: sqliteLibrary,
      ACTQL_TEST_NATIVE_CRYPTO_LIBRARY: cryptoLibrary,
      ACTQL_TEST_NATIVE_REMOTE_AGENT_ROOT: agentRoot,
      ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_ROOT: agentRoot,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_TARGET: targetTriple,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_PUBLIC_KEY:
        keys.publicKey.export({type: 'spki', format: 'pem'}) as string,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY: envelope.body,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID: envelope.runtimeBundleCid,
      ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE: envelope.signature,
    }),
    stdio: 'inherit',
  }));
  verificationSucceeded = true;
} finally {
  if (verificationSucceeded && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') {
    await rm(root, {recursive: true, force: true});
  } else {
    console.log(`Native remote runtime scratch kept: ${root}`);
  }
}
