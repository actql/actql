// Actual TLS/Undici witness for the original preallocated native input. It is
// not a Model/Resource admission test, live Provider or complete numeric profile.
import assert from 'node:assert/strict';
import test from 'node:test';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createServer} from 'node:https';
import {syncBuiltinESMExports} from 'node:module';
import tls from 'node:tls';
import {createOriginalUndiciFetch, prepareOriginalUndiciFetch} from
  '@actql/local-node/_internal/model-http-transport';

const execute = promisify(execFile);

async function witness() {
  assert.equal(process.versions.node, '22.22.0');
  const expected = Buffer.alloc(8192);
  for (let index = 0; index < expected.length; index++) expected[index] = index % 251;
  const keyPath = process.env.ACTQL_TEST_ORIGINAL_TLS_KEY;
  const certPath = process.env.ACTQL_TEST_ORIGINAL_TLS_CERT;
  assert.ok(keyPath && certPath);
  const key = await readFile(keyPath);
  const cert = await readFile(certPath);
  let requests = 0, secureConnections = 0, requestBytes = 0;
  let resolveWritten!: () => void;
  const written = new Promise<void>(resolve => { resolveWritten = resolve; });
  const serverSockets = new Set<tls.TLSSocket>();
  const server = createServer({key, cert}, async (request, response) => {
    requests++;
    assert.equal(request.method, 'POST');
    assert.equal(request.url, '/chat/completions');
    for await (const bytes of request) requestBytes += bytes.length;
    response.writeHead(200, {'content-type': 'application/octet-stream',
      'content-length': expected.length, connection: 'close'});
    response.flushHeaders();
    // Separate peer writes ensure the same native input is refilled, not a
    // one-record test that could hide aliases to its reusable backing.
    for (let offset = 0; offset < expected.length; offset += 1024) {
      await new Promise(resolve => setTimeout(resolve, 2));
      response.write(expected.subarray(offset, offset + 1024));
    }
    response.end();
    resolveWritten();
  });
  server.on('secureConnection', socket => {
    secureConnections++;
    serverSockets.add(socket);
    socket.once('close', () => serverSockets.delete(socket));
  });
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject); server.listen(0, '127.0.0.1', resolve);
  });
  const address = server.address();
  assert.ok(address && typeof address !== 'string');
  const endpoint = `https://127.0.0.1:${address.port}/chat/completions`;
  const limits = {maxBytes: 8192, maxChunkBytes: 8192, maxChunks: 32,
    maxHeaderBytes: 16384, observedHeaders: ['content-type']};
  const slow = Buffer.allocUnsafeSlow, connect = tls.connect;
  const allocations: {bytes: Buffer; preparation: boolean}[] = [];
  let clientSocket: tls.TLSSocket | undefined;
  let closes = 0, preparing = false;
  let call: ReturnType<typeof prepareOriginalUndiciFetch>;
  Buffer.allocUnsafeSlow = function(length: number) {
    const bytes = Reflect.apply(slow, Buffer, [length]) as ReturnType<typeof slow>;
    if (new Error().stack?.includes('/adapters/host-node/original-model-http-transport.mjs:')) {
      allocations.push({bytes, preparation: preparing});
    }
    return bytes;
  };
  tls.connect = function(...args: unknown[]) {
    assert.equal(clientSocket, undefined, 'the same Call must not reconnect');
    clientSocket = Reflect.apply(connect, tls, args) as tls.TLSSocket;
    clientSocket.once('close', () => { closes++; });
    return clientSocket;
  } as typeof connect;
  syncBuiltinESMExports();
  try {
    const fetch = createOriginalUndiciFetch({endpoint,
      requestLimits: {maxBytes: 4096, maxHeaderBytes: 4096, maxHeaders: 16},
      responseLimits: limits,
      physicalAcquisitionLimits: {maxPlaintextBytes: 65536,
        maxBorrowedBackingBytes: 131072, maxReads: 64}});
    preparing = true;
    call = prepareOriginalUndiciFetch(fetch, endpoint, {method: 'POST', body: '{}',
      redirect: 'error', headers: [], signal: new AbortController().signal}, limits);
    preparing = false;
    assert.equal(requests, 0);
    assert.equal(clientSocket, undefined);
    const prepared = allocations.filter(value => value.preparation);
    assert.equal(prepared.length, 1);
    const input = prepared[0].bytes;
    assert.equal(input.byteOffset, 0);
    assert.equal(input.buffer.byteLength, 8192);
    assert.ok(call);
    const response = await call.invoke();
    assert.equal(response.status, 200);
    // Let TLS refill the input repeatedly before exposing any body borrower.
    await written;
    const reader = response.body.getReader();
    const received: Uint8Array[] = [];
    for (;;) {
      const next = await reader.read();
      if (next.done) break;
      assert.ok(next.value instanceof Uint8Array);
      assert.notEqual(next.value.buffer, input.buffer);
      received.push(next.value);
    }
    reader.releaseLock();
    assert.deepEqual(Buffer.concat(received), expected);
    const copies = allocations.filter(value => !value.preparation);
    assert.ok(copies.length >= 2, 'observe multiple copies from the same TLS input');
    for (const {bytes} of copies) {
      assert.equal(bytes.byteOffset, 0);
      assert.equal(bytes.buffer.byteLength, bytes.byteLength);
      assert.notEqual(bytes.buffer, input.buffer);
    }
    assert.equal(await call.cleanup(), true);
    assert.equal(closes, 1);
    assert.equal(requests, 1);
    assert.equal(secureConnections, 1);
    assert.equal(requestBytes, 2);
    // This diagnostic alone retains the native input beyond the real ACK.
    // Mutating it cannot alter any escaped body bytes or imply physical GC.
    input.fill(90);
    assert.deepEqual(Buffer.concat(received), expected);
    return {scenario: 'original-native-input-real-tls', passed: 1,
      requests, secureConnections, closes, requestBytes,
      inputBackingBytes: input.buffer.byteLength, acceptedBodyBytes: expected.length,
      observedCopies: copies.length, normalNumericProfile: null, publicE2E: 0};
  } finally {
    preparing = false;
    try {
      if (call !== undefined) assert.equal(await call.cleanup(), true);
    } finally {
      Buffer.allocUnsafeSlow = slow; tls.connect = connect; syncBuiltinESMExports();
      for (const socket of serverSockets) socket.destroy();
      await new Promise(resolve => server.close(resolve));
    }
  }
}

async function registeredCredentialWitness() {
  const keyPath = process.env.ACTQL_TEST_ORIGINAL_TLS_KEY;
  const certPath = process.env.ACTQL_TEST_ORIGINAL_TLS_CERT;
  assert.ok(keyPath && certPath);
  const key = await readFile(keyPath);
  const cert = await readFile(certPath);
  const requests: {path: string | undefined; credential: string | string[] | undefined; authorization: string | undefined}[] = [];
  const server = createServer({key, cert}, async (request, response) => {
    for await (const _chunk of request) {}
    requests.push({path: request.url, credential: request.headers['x-api-key'],
      authorization: request.headers.authorization});
    response.writeHead(200, {'content-type': 'application/json', connection: 'close'});
    response.end('{}');
  });
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject); server.listen(0, '127.0.0.1', resolve);
  });
  const responseLimits = {maxBytes: 16, maxChunkBytes: 16, maxChunks: 2,
    maxHeaderBytes: 1024, observedHeaders: ['content-type']};
  const factory = {requestLimits: {maxBytes: 32, maxHeaderBytes: 1024, maxHeaders: 8}, responseLimits,
    physicalAcquisitionLimits: {maxPlaintextBytes: 1024, maxBorrowedBackingBytes: 2048, maxReads: 64}};
  try {
    for (const [path, header, prefix] of [
      ['/named-key', 'x-api-key', ''],
      ['/bearer-key', 'authorization', 'Bearer '],
    ]) {
      const address = server.address();
      assert.ok(address && typeof address !== 'string');
      const endpoint = 'https://127.0.0.1:' + address.port + path;
      const registeredCredential = {endpoint, reference: 'ACTQL_TEST_REGISTERED_MODEL_KEY',
        header, prefix, placeholder: 'unbound-test-marker', maxBytes: 'fixture-key'.length};
      assert.throws(() => createOriginalUndiciFetch({...factory, endpoint: endpoint + '/foreign', registeredCredential}),
        {code: 'RegisteredSdkCredentialUnavailable'});
      const priorRequests = requests.length;
      for (const invalid of [{header: 'host'}, {prefix: 'Bearer\t'}, {placeholder: 'two tokens'}, {maxBytes: 4097}]) {
        assert.throws(() => createOriginalUndiciFetch({...factory, endpoint,
          registeredCredential: {...registeredCredential, ...invalid}}),
        {code: 'RegisteredSdkCredentialUnavailable'});
      }
      assert.equal(requests.length, priorRequests);
      const fetch = createOriginalUndiciFetch({...factory, endpoint, registeredCredential});
      registeredCredential.reference = 'ACTQL_TEST_FOREIGN_MODEL_KEY';
      const init = {method: 'POST', body: '{}', redirect: 'error', signal: new AbortController().signal,
        headers: [[header, prefix + 'unbound-test-marker']]};
      assert.throws(() => prepareOriginalUndiciFetch(fetch, endpoint,
        {...init, headers: [...init.headers, ...init.headers]}, responseLimits),
      {code: 'UndiciOriginalRequestMismatch'});
      const call = prepareOriginalUndiciFetch(fetch, endpoint, init, responseLimits);
      assert.ok(call?.bindCredential);
      const bindBeforeAdmission = call.bindCredential;
      const requestCount = requests.length;
      try {
        assert.throws(() => call.invoke(), {code: 'ModelProjectCredentialPreparationUnavailable'});
        assert.throws(() => bindBeforeAdmission.call(call), {code: 'ModelProjectCredentialUnavailable'});
        assert.equal(requests.length, requestCount);
      } finally {
        assert.equal(await call.cleanup(), true);
      }
      for (const key of ['fixture key', 'fixture雪', 'key\n', 'fixture-key!']) {
        const refused = prepareOriginalUndiciFetch(fetch, endpoint, init, responseLimits);
        assert.ok(refused?.bindCredential);
        try {
          process.env.ACTQL_TEST_REGISTERED_MODEL_KEY = key;
          assert.throws(() => refused.bindCredential!(), {code: 'ModelProjectCredentialUnavailable'});
          assert.throws(() => refused.invoke(), {code: 'ModelProjectCredentialPreparationUnavailable'});
          assert.equal(requests.length, requestCount);
        } finally {
          delete process.env.ACTQL_TEST_REGISTERED_MODEL_KEY;
          assert.equal(await refused.cleanup(), true);
        }
      }
      const admitted = prepareOriginalUndiciFetch(fetch, endpoint, init, responseLimits);
      assert.ok(admitted?.bindCredential);
      const bindCredential = admitted.bindCredential;
      try {
        process.env.ACTQL_TEST_REGISTERED_MODEL_KEY = 'fixture-key';
        bindCredential.call(admitted);
        assert.throws(() => bindCredential.call(admitted), {code: 'ModelProjectCredentialPreparationUnavailable'});
        assert.equal(requests.length, requestCount);
        const response = await admitted.invoke();
        assert.equal(response.status, 200);
        const reader = response.body.getReader();
        for (;;) {
          const next = await reader.read();
          if (next.done) break;
        }
        reader.releaseLock();
        assert.equal(requests.length, requestCount + 1);
      } finally {
        delete process.env.ACTQL_TEST_REGISTERED_MODEL_KEY;
        assert.equal(await admitted.cleanup(), true);
      }
    }
    assert.deepEqual(requests, [
      {path: '/named-key', credential: 'fixture-key', authorization: undefined},
      {path: '/bearer-key', credential: undefined, authorization: 'Bearer fixture-key'},
    ]);
    return {scenario: 'registered-credential-real-tls', requests: requests.length};
  } finally {
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
  }
}

async function runTlsWitness(t: test.TestContext, mode: '1' | 'registered', verify: (report: Record<string, unknown>) => void) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-native-input-tls-'));
  const key = join(directory, 'key.pem'), cert = join(directory, 'cert.pem');
  let passed = false;
  t.after(async () => {
    if (passed) await rm(directory, {recursive: true, force: true});
    else t.diagnostic(`Preserved original TLS witness failure: ${directory}`);
  });
  // Ephemeral loopback-only credentials with the original certificate checks.
  await execute('/usr/bin/openssl', ['req', '-x509', '-newkey', 'rsa:2048',
    '-nodes', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=IP:127.0.0.1', '-keyout', key, '-out', cert],
  {timeout: 10000, maxBuffer: 1048576});
  const env: NodeJS.ProcessEnv = {...process.env, NODE_EXTRA_CA_CERTS: cert, ACTQL_TEST_ORIGINAL_TLS_CHILD: mode,
    ACTQL_TEST_ORIGINAL_TLS_KEY: key, ACTQL_TEST_ORIGINAL_TLS_CERT: cert};
  delete env.ACTQL_TEST_REGISTERED_MODEL_KEY;
  const result = await execute(process.execPath, [fileURLToPath(import.meta.url)],
    {timeout: 15000, maxBuffer: 1048576, env});
  const report = JSON.parse(result.stdout.trim());
  verify(report);
  t.diagnostic(JSON.stringify(report));
  passed = true;
}

switch (process.env.ACTQL_TEST_ORIGINAL_TLS_CHILD) {
case '1':
  console.log(JSON.stringify(await witness()));
  break;
case 'registered':
  console.log(JSON.stringify(await registeredCredentialWitness()));
  break;
default:
  test('original native input survives actual TLS reuse and same connection cleanup', t => runTlsWitness(t, '1', report => {
    assert.equal(report.scenario, 'original-native-input-real-tls');
    assert.equal(report.passed, 1);
    assert.equal(report.requests, 1);
    assert.equal(report.secureConnections, 1);
    assert.equal(report.closes, 1);
    assert.equal(report.publicE2E, 0);
  }));
  test('registered credential replaces only the declared header on one actual TLS request', t =>
    runTlsWitness(t, 'registered', report => {
      assert.deepEqual(report, {scenario: 'registered-credential-real-tls', requests: 2});
    }));
}
