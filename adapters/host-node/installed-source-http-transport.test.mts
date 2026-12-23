import assert from 'node:assert/strict';
import test from 'node:test';
import {openHttpsExchangeFixture} from '../site-node/https-exchange-fixture.mjs';
import {bindInstalledSourceHttp, createInstalledSourcePhysicalFiles} from './installed-source-http-transport.mjs';

test('an adopted JSON Source POST sends its exact target and body within the borrowed bounds', async t => {
  const server = await openHttpsExchangeFixture(t, {routes: [{method: 'POST', pathname: '/query',
    handle: () => ({status: 200, headers: {'x-source-remaining': '7'}, body: '{"rows":[]}'})}]});
  const files = createInstalledSourcePhysicalFiles();
  t.after(() => files.close());
  const scopes: unknown[] = [];
  const prepare = bindInstalledSourceHttp(files, (scope: unknown) => {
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
  const transport = await prepare(server.ca, 4096, 128, requestBytes, server.origin,
    server.origin + target, {$tag: 2}, Date.now() + 60_000, 'POST',
    ['accept', 'content-type', 'user-agent', 'x-api-version'],
    ['application/json', 'application/json', 'fixture', '2026-01-01'], ['x-source-remaining'], body, scope, grant);

  try {
    assert.deepEqual(server.seen(), []);
    const result = await transport.invoke();
    assert.equal(result.status, 200);
    assert.equal(result.headers.get('x-source-remaining'), '7');
    const reader = result.body.getReader();
    try {
      const chunks: Uint8Array[] = [];
      for (let part = await reader.read(); !part.done; part = await reader.read()) {
        assert.ok(part.value instanceof Uint8Array);
        chunks.push(part.value);
      }
      assert.equal(Buffer.concat(chunks).toString('utf8'), '{"rows":[]}');
    } finally {reader.releaseLock();}
  } finally {assert.equal(await transport.cleanup(), true);}
  assert.deepEqual(server.seen().map(({method, path, body, authorized}) => ({method, path, body, authorized})),
    [{method: 'POST', path: target, body, authorized: true}]);
  assert.equal(server.seen()[0]?.headers['x-api-version'], '2026-01-01');
  assert.deepEqual(scopes, [{
    principal: scope.principal, namespaceId: scope.namespace_id, environment: scope.environment,
    operation: scope.operation, resourceOrigin: scope.resource_origin, siteKey: scope.site_key,
    siteGeneration: scope.site_generation, connectorRegistration: scope.connector_registration, grantCid: grant,
  }]);
});

test('an adopted Source resolves its named environment only when no Host resolver is supplied', async t => {
  const variable = 'ACTQL_TEST_SOURCE_CREDENTIAL_ENVIRONMENT';
  const previous = process.env[variable];
  t.after(() => {
    if (previous === undefined) delete process.env[variable];
    else process.env[variable] = previous;
  });
  const server = await openHttpsExchangeFixture(t, {
    routes: [{method: 'GET', pathname: '/page', handle: () => ({status: 200, body: '{}'})}],
  });
  const files = createInstalledSourcePhysicalFiles();
  t.after(() => files.close());
  const scope = {
    principal: 'operator', namespace_id: 'workspace', environment: 'test',
    operation: 'fixture:page:read', resource_origin: server.origin,
    site_key: 'fixture-site', site_generation: 1, connector_registration: 'fixture',
  };
  const prepare = (resolveSecret?: () => string) =>
    bindInstalledSourceHttp(files, resolveSecret)(server.ca, 4096, 128, 0, server.origin,
      server.origin + '/page', {$tag: 1, _0: variable}, Date.now() + 60_000, 'GET', [], [], [], '',
      scope, 'sha256:' + 'a'.repeat(64));

  delete process.env[variable];
  await assert.rejects(prepare(), /SourceCredentialUnavailable/u);
  assert.equal(server.seen().length, 0);

  process.env[variable] = 'environment-token';
  const fromEnvironment = await prepare();
  try {
    const response = await fromEnvironment.invoke();
    assert.equal(response.status, 200);
    await response.body.cancel();
  } finally {assert.equal(await fromEnvironment.cleanup(), true);}

  // A supplied resolver is authoritative, including when it refuses a token.
  await assert.rejects(prepare(() => ''), /SourceCredentialUnavailable/u);
  assert.deepEqual(server.seen().map(request => request.authorized), [true]);
});
