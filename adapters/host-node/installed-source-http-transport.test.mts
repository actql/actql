import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync, verify} from 'node:crypto';
import {once} from 'node:events';
import {mkdtemp, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {gzipSync} from 'node:zlib';
import {fixtureCertificates, openHttpsExchangeFixture, pagedListing} from '../site-node/https-exchange-fixture.mjs';
import {bindInstalledSourceHttp, createInstalledSourcePhysicalFiles,
  decodeInstalledSourceGzip, runInstalledSourceCredentialCommand} from './installed-source-http-transport.mjs';
import type {OriginalResponse} from './original-model-http-transport.mjs';

async function readSourceBody(response: OriginalResponse) {
  const reader = response.body.getReader();
  try {
    const chunks: Uint8Array[] = [];
    for (let part = await reader.read(); !part.done; part = await reader.read()) {
      assert.ok(part.value instanceof Uint8Array);
      chunks.push(part.value);
    }
    return Buffer.concat(chunks);
  } finally {reader.releaseLock();}
}

test('the Source gzip port bounds all members and validates their framing', () => {
  const plain = Buffer.alloc(4096, 'a');
  const body = Buffer.concat([gzipSync(plain.subarray(0, 2048)), gzipSync(plain.subarray(2048))]);
  assert.deepEqual(decodeInstalledSourceGzip(body, 4096), {kind: 'decoded', body: plain});
  assert.deepEqual(decodeInstalledSourceGzip(Buffer.concat([body, Buffer.alloc(2)]), 4096), {kind: 'decoded', body: plain});
  assert.deepEqual(decodeInstalledSourceGzip(body, 4095), {kind: 'limit'});
  assert.deepEqual(decodeInstalledSourceGzip(Buffer.concat([body, Buffer.from('x')]), 4096), {kind: 'invalid'});
  assert.deepEqual(decodeInstalledSourceGzip(body.subarray(0, body.length - 1), 4096), {kind: 'invalid'});
  const corrupt = Buffer.from(body);
  corrupt[corrupt.length - 8] ^= 1;
  assert.deepEqual(decodeInstalledSourceGzip(corrupt, 4096), {kind: 'invalid'});
});

test('an adopted JSON Source POST sends its exact target and body within the borrowed bounds', async t => {
  const server = await openHttpsExchangeFixture(t, {routes: [{method: 'POST', pathname: '/query',
    handle: () => ({status: 200, headers: {'x-source-remaining': '7'}, body: '{"rows":[]}'})}]});
  const files = createInstalledSourcePhysicalFiles();
  t.after(() => files.close());
  const scopes: unknown[] = [];
  const physical = bindInstalledSourceHttp(files, (scope: unknown) => {
    scopes.push(scope);
    return 'fixture-token';
  });
  const scope = {
    principal: 'operator', namespace_id: 'workspace', environment: 'test',
    operation: 'fixture:query:read', resource_origin: server.origin,
    site_key: 'fixture-site', site_generation: 1, connector_registration: 'fixture',
  };
  const grant = 'sha256:' + 'a'.repeat(64);
  const target = '/query?cursor=first%2Bpage';
  const body = '{"filter":"e\u0301"}';
  const requestBytes = Buffer.byteLength(body);
  const expires = Date.now() + 60_000;
  const credential = await physical.resolve({$tag: 2}, 128, expires, scope, grant);
  assert.equal(credential.kind, 'acquired');
  const transport = await physical.prepare(server.ca, 4096, 4096, requestBytes, server.origin,
    server.origin + target, credential.bytes, {name: 'authorization', prefix: 'Bearer '}, expires, 30000, 'POST',
    ['accept', 'user-agent', 'x-api-version', 'content-type'],
    ['application/json', 'fixture', '2026-01-01', 'application/json'], ['x-source-remaining'], body);

  try {
    assert.deepEqual(server.seen(), []);
    const result = await transport.invoke();
    assert.equal(result.status, 200);
    assert.equal(result.headers.get('x-source-remaining'), '7');
    assert.equal((await readSourceBody(result)).toString('utf8'), '{"rows":[]}');
  } finally {assert.equal(await transport.cleanup(), true); credential.bytes.fill(0);}
  assert.deepEqual(server.seen().map(({method, path, body, authorized}) => ({method, path, body, authorized})),
    [{method: 'POST', path: target, body, authorized: true}]);
  assert.equal(server.seen()[0]?.headers['x-api-version'], '2026-01-01');
  assert.equal(server.seen()[0]?.headers['content-type'], 'application/json');
  assert.deepEqual(scopes, [{
    principal: scope.principal, namespaceId: scope.namespace_id, environment: scope.environment,
    operation: scope.operation, resourceOrigin: scope.resource_origin, siteKey: scope.site_key,
    siteGeneration: scope.site_generation, connectorRegistration: scope.connector_registration, grantCid: grant,
  }]);
});

test('the installed Source returns exact response bytes and joins an oversized response without another request', async t => {
  const allowed = Buffer.from(Array.from({length: 64}, (_, index) => 255 - index));
  const oversized = Buffer.concat([allowed, Buffer.from([0])]);
  const server = await openHttpsExchangeFixture(t, {routes: [
    {method: 'GET', pathname: '/exact', handle: () => ({rawBody: allowed})},
    {method: 'GET', pathname: '/excess', handle: () => ({rawBody: oversized})},
  ]});
  const files = createInstalledSourcePhysicalFiles();
  t.after(() => files.close());
  const physical = bindInstalledSourceHttp(files, () => 'fixture-token');
  const scope = {
    principal: 'operator', namespace_id: 'workspace', environment: 'test',
    operation: 'fixture:query:read', resource_origin: server.origin,
    site_key: 'fixture-site', site_generation: 1, connector_registration: 'fixture',
  };
  for (const path of ['/exact', '/excess']) {
    const expires = Date.now() + 60_000;
    const credential = await physical.resolve({$tag: 2}, 128, expires, scope, 'sha256:' + 'a'.repeat(64));
    assert.equal(credential.kind, 'acquired');
    const transport = await physical.prepare(server.ca, allowed.length, allowed.length, 0, server.origin,
      server.origin + path, credential.bytes, {name: 'authorization', prefix: 'Bearer '},
      expires, 30000, 'GET', [], [], [], '');
    const read = async () => {
      const response = await transport.invoke();
      assert.equal(response.status, 200);
      return readSourceBody(response);
    };
    try {
      if (path === '/exact') assert.deepEqual(await read(), allowed);
      else await assert.rejects(read, {code: 'UND_ERR_RES_EXCEEDED_MAX_SIZE'});
    } finally {
      assert.equal(await transport.cleanup(), true);
      credential.bytes.fill(0);
    }
  }
  assert.deepEqual(server.seen().map(({path, authorized}) => ({path, authorized})), [
    {path: '/exact', authorized: true}, {path: '/excess', authorized: true},
  ]);
});

test('the installed Source retains the original status and exactly encoded continuation without retrying', async t => {
  const since = '2026-10-01T00:00:00Z';
  const pathname = '/records';
  const items = [{id: 1}, {id: 2}, {id: 3}];
  let route: ReturnType<typeof pagedListing>;
  const server = await openHttpsExchangeFixture(t, {
    routes: [{method: 'GET', pathname, handle: exchange => route.handle(exchange)}],
    faults: [
      {kind: 'reply', pathname, reply: {status: 429, headers: {'retry-after': '1'}, body: {limited: true}}},
      {kind: 'reply', pathname: '/moved', reply: {status: 302, headers: {location: '/records'}}},
      {kind: 'lose-reply', pathname: '/lost'},
    ],
  });
  route = pagedListing({items, origin: server.origin, pathname, maxSize: 2, query: {since}});
  const files = createInstalledSourcePhysicalFiles();
  t.after(() => files.close());
  const physical = bindInstalledSourceHttp(files, () => 'fixture-token');
  const scope = {principal: 'operator', namespace_id: 'workspace', environment: 'test',
    operation: 'fixture:query:read', resource_origin: server.origin,
    site_key: 'fixture-site', site_generation: 1, connector_registration: 'fixture'};
  const get = async (target: string) => {
    const expires = Date.now() + 60_000;
    const credential = await physical.resolve({$tag: 2}, 128, expires, scope, 'sha256:' + 'a'.repeat(64));
    assert.equal(credential.kind, 'acquired');
    try {
      const transport = await physical.prepare(server.ca, 4096, 4096, 0, server.origin, server.origin + target,
        credential.bytes, {name: 'authorization', prefix: 'Bearer '}, expires, 30000, 'GET', [], [],
        ['link', 'retry-after'], '');
      try {
        const response = await transport.invoke();
        return {status: response.status, link: response.headers.get('link'),
          retry: response.headers.get('retry-after'), body: (await readSourceBody(response)).toString('utf8')};
      } finally {assert.equal(await transport.cleanup(), true);}
    } finally {credential.bytes.fill(0);}
  };
  const target = '/records?since=2026-10-01T00%3A00%3A00Z&per_page=2';
  const limited = await get(target);
  assert.equal(limited.status, 429);
  assert.equal(limited.retry, '1');
  assert.deepEqual(JSON.parse(limited.body), {limited: true});
  assert.equal(server.seen().length, 1);
  const first = await get(target);
  assert.equal(first.status, 200);
  assert.deepEqual(JSON.parse(first.body), items.slice(0, 2));
  const next = '/records?since=2026-10-01T00%3A00%3A00Z&per_page=2&page=2';
  assert.ok(first.link?.includes('<' + server.origin + next + '>; rel="next"'));
  const second = await get(next);
  assert.deepEqual(JSON.parse(second.body), items.slice(2));
  assert.doesNotMatch(second.link ?? '', /rel="next"/u);
  assert.equal((await get('/moved')).status, 302);
  await assert.rejects(get('/lost'));
  assert.deepEqual(server.seen().map(exchange => exchange.path), [target, target, next, '/moved', '/lost']);
  assert.ok(server.seen().every(exchange => exchange.authorized));
  assert.equal(JSON.stringify(server.seen()).includes('fixture-token'), false);
  assert.equal(server.remainingFaults(), 0);
});

test('expiry during the original Source resolver prevents acquisition and physical send', async t => {
  const files = createInstalledSourcePhysicalFiles();
  t.after(() => files.close());
  const server = await openHttpsExchangeFixture(t);
  const expires = Date.now() + 60_000;
  let calls = 0;
  const physical = bindInstalledSourceHttp(files, async () => {
    calls++;
    await Promise.resolve();
    t.mock.method(Date, 'now', () => expires);
    return 'fixture-token';
  });
  const scope = {principal: 'operator', namespace_id: 'workspace', environment: 'test',
    operation: 'fixture:query:read', resource_origin: server.origin,
    site_key: 'fixture-site', site_generation: 1, connector_registration: 'fixture'};
  const result = await physical.resolve({$tag: 2}, 128, expires, scope, 'sha256:' + 'a'.repeat(64));
  assert.equal(result.kind, 'refused');
  assert.match(result.issue.message, /SourceCredentialExpired/u);
  assert.equal(await result.close(), true);
  assert.equal(calls, 1);
  assert.deepEqual(server.seen(), []);
});

test('an adopted Source resolves its named environment only when no Host resolver is supplied', async t => {
  const variable = 'ACTQL_TEST_SOURCE_CREDENTIAL_ENVIRONMENT';
  const previous = process.env[variable];
  t.after(() => {
    if (previous === undefined) delete process.env[variable];
    else process.env[variable] = previous;
  });
  const root = await mkdtemp(join(tmpdir(), 'actql-source-token-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const {ca, cert, key} = await fixtureCertificates(root);
  const authorized: boolean[] = [];
  const server = createServer({cert, key}, (request, response) => {
    const expected = request.method === 'GET' && request.url === '/page'
      && request.headers['x-cybozu-api-token'] === 'environment-token'
      && request.headers.authorization === undefined;
    authorized.push(expected);
    response.writeHead(expected ? 200 : 403).end('{}');
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise<void>((resolve, reject) => {
    server.close(error => error ? reject(error) : resolve());
  }));
  const origin = `https://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const files = createInstalledSourcePhysicalFiles();
  t.after(() => files.close());
  const scope = {
    principal: 'operator', namespace_id: 'workspace', environment: 'test',
    operation: 'fixture:page:read', resource_origin: origin,
    site_key: 'fixture-site', site_generation: 1, connector_registration: 'fixture',
  };
  const expires = Date.now() + 60_000;
  const grant = 'sha256:' + 'a'.repeat(64);
  const physical = bindInstalledSourceHttp(files);
  const environment = {$tag: 1, _0: variable} as const;
  const send = async (bytes: Uint8Array) => {
    const connection = await physical.prepare(ca, 4096, 4096, 0, origin, origin + '/page', bytes,
      {name: 'x-cybozu-api-token', prefix: ''}, expires, 30000, 'GET', [], [], [], '');
    try {
      const response = await connection.invoke();
      assert.equal(response.status, 200);
      await response.body.cancel();
    } finally {assert.equal(await connection.cleanup(), true);}
  };

  delete process.env[variable];
  assert.equal((await physical.resolve(environment, 128, expires, scope, grant)).kind, 'refused');
  assert.deepEqual(authorized, []);

  process.env[variable] = 'environment-token';
  const fromEnvironment = await physical.resolve(environment, 128, expires, scope, grant);
  assert.equal(fromEnvironment.kind, 'acquired');
  await send(fromEnvironment.bytes);
  process.env[variable] = 'replacement-token';
  await send(fromEnvironment.bytes);
  fromEnvironment.bytes.fill(0);

  const declaredResolver = bindInstalledSourceHttp(files, () => '');
  assert.equal((await declaredResolver.resolve(environment, 128, expires, scope, grant)).kind, 'refused');

  const file = join(root, 'source-token');
  const material = {$tag: 0, _0: file} as const;
  await writeFile(file, 'environment-token\n', {mode: 0o600});
  const fromFile = await physical.resolve(material, 128, expires, scope, grant);
  assert.equal(fromFile.kind, 'acquired');
  await send(fromFile.bytes);
  await writeFile(file, 'replacement-token\n');
  await send(fromFile.bytes);
  fromFile.bytes.fill(0);
  assert.deepEqual(authorized, [true, true, true, true]);
});

test('the Source physical port signs only with the selected RSA material', async t => {
  const {privateKey, publicKey} = generateKeyPairSync('rsa', {modulusLength: 2048});
  const passphrase = 'test-only-secret';
  const key = privateKey.export({format: 'pem', type: 'pkcs8', cipher: 'aes-256-cbc', passphrase});
  const unsigned = Buffer.from('eyJhbGciOiJSUzI1NiJ9.eyJleGFtcGxlIjp0cnVlfQ');
  const server = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', verify(value) {
      const input = 'Bearer ' + unsigned.toString('ascii') + '.';
      return value.startsWith(input)
        && verify('RSA-SHA256', unsigned, publicKey, Buffer.from(value.slice(input.length), 'base64url'));
    }},
    routes: [{method: 'GET', pathname: '/page', handle: () => ({body: '{}'})}],
  });
  const files = createInstalledSourcePhysicalFiles();
  t.after(() => files.close());
  const scope = {principal: 'operator', namespace_id: 'workspace', environment: 'test',
    operation: 'fixture:page:read', resource_origin: server.origin,
    site_key: 'fixture-site', site_generation: 1, connector_registration: 'fixture'};
  const grant = 'sha256:' + 'a'.repeat(64);
  const expires = Date.now() + 60_000;
  const resolved: string[] = [];
  let issuedExpiry = 0;
  const selected = {
    privateKeyEnvironment: 'TEST_PRIVATE_KEY',
    passphraseEnvironment: 'TEST_PASSPHRASE',
    issue(fingerprint: Uint8Array, now: number, deadline: number, limit: number,
      sign: (bytes: Uint8Array) => Uint8Array) {
      assert.deepEqual(Buffer.from(fingerprint), createHash('sha256').update(
        publicKey.export({format: 'der', type: 'spki'})).digest());
      assert.equal(deadline, expires);
      assert.equal(limit, 4096);
      issuedExpiry = now + 30_000;
      const signature = Buffer.from(sign(unsigned)).toString('base64url');
      return {kind: 'acquired' as const, bytes: Buffer.concat([unsigned, Buffer.from('.' + signature)]), expiresAt: issuedExpiry};
    },
  };
  const physical = bindInstalledSourceHttp(files, ({materialEnvironment}: {materialEnvironment: string}) => {
    resolved.push(materialEnvironment);
    return materialEnvironment === 'TEST_PRIVATE_KEY' ? key.toString() : passphrase;
  });
  const selection = {$tag: 2} as const;
  const denied = await bindInstalledSourceHttp(files, () => '\u0000').resolve(selection, 4096, expires,
    scope, grant, selected);
  assert.equal(denied.kind, 'refused');
  assert.equal(await denied.close(), true);
  assert.deepEqual(server.seen(), []);
  const credential = await physical.resolve(selection, 4096, expires, scope, grant, selected);
  assert.equal(credential.kind, 'acquired');
  assert.equal(credential.expiresAt, issuedExpiry);
  const prepare = (deadline: number) => physical.prepare(server.ca, 4096, 4096, 0, server.origin,
    server.origin + '/page', credential.bytes, {name: 'authorization', prefix: 'Bearer '}, deadline,
    30000, 'GET', [], [], [], '');
  try {
    await assert.rejects(prepare(Date.now() - 1), TypeError);
    assert.deepEqual(server.seen(), []);
    for (let page = 0; page < 2; page++) {
      const transport = await prepare(issuedExpiry);
      try {
        const response = await transport.invoke();
        assert.equal(response.status, 200);
        await response.body.cancel();
      } finally {assert.equal(await transport.cleanup(), true);}
    }
  } finally {credential.bytes.fill(0);}
  assert.deepEqual(server.seen().map(({authorized}) => authorized), [true, true]);
  assert.deepEqual(resolved, ['TEST_PRIVATE_KEY', 'TEST_PASSPHRASE']);
});

test('an installed Source credential command returns only bounded stdout', async () => {
  const executable = process.execPath;
  const script = 'process.stderr.write("diagnostic"); process.stdout.write(process.argv[1] + process.env.CREDENTIAL_TEST);';
  const arguments_ = ['-e', script, 'one two;'];
  const names = ['CREDENTIAL_TEST'];
  const values = ['three'];
  assert.deepEqual(await runInstalledSourceCredentialCommand(
    executable, arguments_, names, values, 13, 2000), Buffer.from('one two;three'));
  assert.equal(await runInstalledSourceCredentialCommand(
    executable, arguments_, names, values, 12, 2000), undefined);
  assert.equal(await runInstalledSourceCredentialCommand(
    executable, ['-e', 'process.exitCode = 1; process.stdout.write("discard");'],
    [], [], 256, 2000), undefined);
});
