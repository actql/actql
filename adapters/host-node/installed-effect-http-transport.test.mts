import assert from 'node:assert/strict';
import test from 'node:test';
import {openHttpsExchangeFixture} from '../site-node/https-exchange-fixture.mjs';
import {bindInstalledEffectHttpExchange} from './installed-effect-http-transport.mjs';
import {originalModelHttpEndpoint} from './original-model-http-transport.mjs';

import type {TestContext} from 'node:test';

const grantCid = 'sha256:' + 'e'.repeat(64);
const secretPath = 'installed-token';
const body = '{"variables":{"subjectId":"I_7","body":"saved"}}';
const names = ['x-github-api-version', 'accept', 'content-type'];
const values = ['2022-11-28', 'application/json', 'application/json'];

async function setup(t: TestContext, resolveSecret: Parameters<typeof bindInstalledEffectHttpExchange>[1]['resolveSecret']) {
  const server = await openHttpsExchangeFixture(t, {routes: [{method: 'POST', pathname: '/graphql',
    handle: () => ({status: 200, headers: {'x-github-request-id': 'fixture-original'}, body: 'retained receipt'})}]});
  const lifetime = new AbortController();
  const request = {origin: server.origin, path: '/graphql', operation: 'github:issues:comment:create',
    method: 'POST', headers: [[names[0], values[0]]] as const, responseHeaders: ['x-github-request-id'],
    body, secretPath, maxRequestBytes: 4096, maxResponseBytes: 4096};
  const scope = {resourceOrigin: server.origin, principal: 'operator', siteKey: 'github-site'};
  const credential = {ca: server.ca, scope, maxSecretBytes: 128, resolveSecret, now: Date.now};
  const bind = (selected: Parameters<typeof bindInstalledEffectHttpExchange>[1] = credential) => bindInstalledEffectHttpExchange(request,
    selected, grantCid, lifetime.signal, () => lifetime.signal.throwIfAborted());
  const expiresAt = Date.now() + 60_000;
  const url = server.origin + request.path;
  return {server, lifetime, credential, scope, bind, url, expiresAt};
}

test('the Native prepare callback borrows the enrolled resolver and starts exactly one bounded HTTPS request', async t => {
  const scopes: Readonly<Record<string, unknown>>[] = [];
  const f = await setup(t, scope => {scopes.push(scope); return 'fixture-token';});
  const {prepare, maxResponseBytes, readQuantum, maxReads} = f.bind();

  const refused: Parameters<typeof prepare>[] = [
    [f.url + '/wrong', secretPath, f.expiresAt, 'POST', names, values, body],
    [f.url, 'foreign-token', f.expiresAt, 'POST', names, values, body],
    [f.url, secretPath, f.expiresAt, 'POST', names, values, body + ' '],
    [f.url, secretPath, f.expiresAt, 'POST', [...names, 'authorization'], [...values, 'ignored'], body],
  ];
  for (const args of refused) {
    await assert.rejects(prepare(...args), {code: 'ForeignInstalledEffectTransport'});
  }
  await assert.rejects(prepare(f.url, secretPath, 0, 'POST', names, values, body), {code: 'InstalledEffectCredentialExpired'});
  assert.deepEqual(scopes, []);

  const transport = await prepare(f.url, secretPath, f.expiresAt, 'POST', names, values, body);
  t.after(() => transport.cleanup());
  assert.deepEqual(scopes, [{...f.scope, operation: 'github:issues:comment:create', grantCid,
    secretPath, expiresAtMilliseconds: f.expiresAt}]);
  assert.deepEqual(f.server.seen(), [], 'prepare performs no HTTP');
  assert.equal(maxResponseBytes, 4096);
  assert.equal(readQuantum, 4096);
  assert.ok(maxReads >= 1);

  const response = await transport.invoke();
  assert.equal(response.status, 200);
  assert.deepEqual(response.headers.raw('x-github-request-id'), ['fixture-original']);
  const reader = response.body.getReader();
  const parts: Uint8Array[] = [];
  let part = await reader.read();
  while (!part.done) {
    assert.ok(part.value instanceof Uint8Array);
    parts.push(part.value);
    part = await reader.read();
  }
  reader.releaseLock();
  assert.equal(Buffer.concat(parts).toString('utf8'), 'retained receipt');
  assert.equal(await transport.cleanup(), true);
  assert.throws(() => transport.invoke(), {code: 'InstalledEffectTransportUnavailable'});
  assert.deepEqual(f.server.seen().map(({authorized, body, path}) => ({authorized, body, path})),
    [{authorized: true, body, path: '/graphql'}]);
});

test('the installed Effect sends the exact conditional GCS PATCH target over HTTPS', async t => {
  const pathname = '/storage/v1/b/bucket/o/in%2Fe%CC%81%252F.csv';
  const target = pathname + '?ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2';
  const patch = '{"metadata":{"reviewed":"yes"}}';
  const server = await openHttpsExchangeFixture(t, {routes: [{method: 'PATCH', pathname,
    handle: () => ({status: 200, headers: {'x-goog-metageneration': '3'}, body: '{"metageneration":"3"}'})}]});
  const endpoint = server.origin + target;
  assert.throws(() => originalModelHttpEndpoint(endpoint, 'ModelEndpointRefused'), {code: 'ModelEndpointRefused'});

  const operation = 'gcs:object:metadata:update';
  const credentialUses: Readonly<Record<string, unknown>>[] = [];
  const scope = {resourceOrigin: server.origin, principal: 'operator', siteKey: 'gcs-site'};
  const {prepare} = bindInstalledEffectHttpExchange({origin: server.origin, path: target, operation,
    method: 'PATCH', headers: [], responseHeaders: ['x-goog-metageneration'], body: patch, secretPath,
    maxRequestBytes: 4096, maxResponseBytes: 4096}, {ca: server.ca, scope, maxSecretBytes: 128,
    resolveSecret(selected) {credentialUses.push(selected); return 'fixture-token';}, now: Date.now},
  grantCid, new AbortController().signal, () => {});
  const expiresAt = Date.now() + 60_000;
  const headerNames = ['accept', 'content-type'];
  const headerValues = ['application/json', 'application/json'];
  for (const changed of [pathname, target.replace('Match=2', 'Match=9'),
    pathname + '?ifMetagenerationMatch=2&ifGenerationMatch=9007199254740993']) {
    await assert.rejects(prepare(server.origin + changed, secretPath, expiresAt, 'PATCH', headerNames, headerValues, patch),
      {code: 'ForeignInstalledEffectTransport'});
  }
  assert.deepEqual(credentialUses, []);
  assert.deepEqual(server.seen(), []);

  const transport = await prepare(endpoint, secretPath, expiresAt, 'PATCH', headerNames, headerValues, patch);
  t.after(() => transport.cleanup());
  assert.deepEqual(credentialUses, [{...scope, operation, grantCid, secretPath, expiresAtMilliseconds: expiresAt}]);
  assert.deepEqual(server.seen(), []);

  const response = await transport.invoke();
  assert.equal(response.status, 200);
  assert.deepEqual(response.headers.raw('x-goog-metageneration'), ['3']);
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  for (let part = await reader.read(); !part.done; part = await reader.read()) {
    assert.ok(part.value instanceof Uint8Array);
    chunks.push(part.value);
  }
  reader.releaseLock();
  assert.equal(Buffer.concat(chunks).toString('utf8'), '{"metageneration":"3"}');
  assert.equal(await transport.cleanup(), true);
  assert.throws(() => transport.invoke(), {code: 'InstalledEffectTransportUnavailable'});
  assert.deepEqual(server.seen().map(({method, path, body, authorized}) => ({method, path, body, authorized})),
    [{method: 'PATCH', path: target, body: patch, authorized: true}]);
});

test('TLS failures and aborts leave the selected original transport joinable', async t => {
  let interrupted: AbortSignal | undefined;
  let finishSecret: (token: string) => void = () => assert.fail('resolver did not enter');
  const f = await setup(t, () => 'fixture-token');
  const wrongTrust = f.bind({...f.credential, ca: undefined});
  const transport = await wrongTrust.prepare(f.url, secretPath, f.expiresAt, 'POST', names, values, body);
  t.after(() => transport.cleanup());
  await assert.rejects(transport.invoke(), {code: 'UNABLE_TO_VERIFY_LEAF_SIGNATURE'});
  assert.equal(await transport.cleanup(), true);

  const ready = await f.bind().prepare(f.url, secretPath, f.expiresAt, 'POST', names, values, body);
  t.after(() => ready.cleanup());
  const delayed = f.bind({...f.credential, resolveSecret(_scope, signal) {
    interrupted = signal;
    return new Promise<string>(resolve => {finishSecret = resolve;});
  }});
  const pending = delayed.prepare(f.url, secretPath, f.expiresAt, 'POST', names, values, body);
  assert.ok(interrupted);
  f.lifetime.abort();
  assert.equal(interrupted.aborted, true);
  assert.throws(() => ready.invoke(), {name: 'AbortError'});
  assert.equal(await ready.cleanup(), true);
  finishSecret('unspent-token');
  await assert.rejects(pending, {name: 'AbortError'});
  assert.deepEqual(f.server.seen(), []);
});
