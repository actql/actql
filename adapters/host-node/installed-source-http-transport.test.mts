import assert from 'node:assert/strict';
import test from 'node:test';
import {openHttpsExchangeFixture} from '../site-node/https-exchange-fixture.mjs';
import {bindInstalledSourceHttp, createInstalledSourcePhysicalFiles} from './installed-source-http-transport.mjs';

test('an adopted JSON Source POST sends its exact target and body within the borrowed bounds', async t => {
  const server = await openHttpsExchangeFixture(t, {routes: [{method: 'POST', pathname: '/query',
    handle: () => ({status: 200, body: '{"rows":[]}'})}]});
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
  const borrow = (limit: number) => prepare(server.ca, 4096, 128, limit, server.origin,
    server.origin + target, {$tag: 1}, Date.now() + 60_000, 'POST',
    ['accept', 'content-type'], ['application/json', 'application/json'], body, scope, grant);

  await assert.rejects(borrow(requestBytes - 1));
  assert.deepEqual(scopes, []);
  assert.deepEqual(server.seen(), []);

  const transport = await borrow(requestBytes);
  try {
    assert.deepEqual(server.seen(), []);
    const result = await transport.invoke();
    assert.equal(result.status, 200);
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
  assert.deepEqual(scopes, [{
    principal: scope.principal, namespaceId: scope.namespace_id, environment: scope.environment,
    operation: scope.operation, resourceOrigin: scope.resource_origin, siteKey: scope.site_key,
    siteGeneration: scope.site_generation, connectorRegistration: scope.connector_registration, grantCid: grant,
  }]);
});
