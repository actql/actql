import assert from 'node:assert/strict';
import test from 'node:test';
import {openHttpsExchangeFixture} from '../site-node/https-exchange-fixture.mjs';
import {bindInstalledCreateHttp, bindInstalledEffectHttpExchange} from './installed-effect-http-transport.mjs';
import {createOriginalUndiciFetch, prepareOriginalUndiciFetch,
  standardOriginalModelAcquisitionLimits} from './original-model-http-transport.mjs';

import type {TestContext} from 'node:test';

const grantCid = 'sha256:' + 'e'.repeat(64);
const secretPath = 'installed-token';
const body = '{"variables":{"subjectId":"I_7","body":"saved 😀"}}';
const names = ['x-github-api-version', 'accept', 'content-type'];
const values = ['2022-11-28', 'application/json', 'application/json'];
const responseHeaders = ['x-github-request-id'];

async function setup(t: TestContext, resolveSecret: Parameters<typeof bindInstalledEffectHttpExchange>[1]['resolveSecret']) {
  const server = await openHttpsExchangeFixture(t, {routes: [{method: 'POST', pathname: '/graphql',
    handle: () => ({status: 200, headers: {'x-github-request-id': 'fixture-original'}, body: 'retained receipt'})}]});
  const lifetime = new AbortController();
  const request = {origin: server.origin, path: '/graphql', operation: 'github:issues:comment:create',
    method: 'POST', headers: [[names[0], values[0]]] as const, responseHeaders,
    body, secretPath, maxRequestBytes: Buffer.byteLength(body), maxResponseBytes: 4096};
  const scope = {resourceOrigin: server.origin, principal: 'operator', siteKey: 'github-site'};
  const credential = {ca: server.ca, scope, maxSecretBytes: 128, resolveSecret, now: Date.now};
  const bind = (selected: Parameters<typeof bindInstalledEffectHttpExchange>[1] = credential,
    maxRequestBytes = request.maxRequestBytes) => bindInstalledEffectHttpExchange({...request, maxRequestBytes},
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
    [f.url, secretPath, f.expiresAt, 'PATCH', names, values, body],
    [f.url, secretPath, f.expiresAt, 'POST', names, ['foreign', ...values.slice(1)], body],
    [f.url, secretPath, f.expiresAt, 'POST', [...names].reverse(), [...values].reverse(), body],
    [f.url + '/wrong', secretPath, f.expiresAt, 'POST', names, values, body],
    [f.url, 'foreign-token', f.expiresAt, 'POST', names, values, body],
    [f.url, secretPath, f.expiresAt, 'POST', names, values, body + ' '],
    [f.url, secretPath, f.expiresAt, 'POST', [...names, 'authorization'], [...values, 'ignored'], body],
  ];
  for (const args of refused) {
    await assert.rejects(prepare(...args), {code: 'ForeignInstalledEffectTransport'});
  }
  await assert.rejects(prepare(f.url, secretPath, 0, 'POST', names, values, body), {code: 'InstalledEffectCredentialExpired'});
  assert.throws(() => f.bind({...f.credential, scope: {...f.scope, resourceOrigin: 'https://foreign.invalid'}}),
    {code: 'ForeignInstalledEffectTransport'});
  const oneShort = Buffer.byteLength(body) - 1;
  assert.throws(() => f.bind(f.credential, oneShort), {code: 'ForeignInstalledEffectTransport'});
  const limits = {maxBytes: 4096, maxChunkBytes: 4096, maxChunks: 256, maxHeaderBytes: 16384,
    observedHeaders: responseHeaders};
  const fetch = createOriginalUndiciFetch({endpoint: f.url,
    requestLimits: {maxBytes: oneShort, maxHeaderBytes: 16384, maxHeaders: 32},
    responseLimits: limits, physicalAcquisitionLimits: standardOriginalModelAcquisitionLimits});
  assert.throws(() => prepareOriginalUndiciFetch(fetch, f.url, {
    method: 'POST', body, redirect: 'error', signal: f.lifetime.signal, headers: [],
  }, limits), {code: 'UndiciOriginalRequestMismatch'});
  assert.deepEqual(scopes, []);
  for (const token of ['', 'a b', 'a\n', 'é', 'x'.repeat(f.credential.maxSecretBytes + 1)]) {
    const invalid = f.bind({...f.credential, resolveSecret: () => token});
    await assert.rejects(invalid.prepare(f.url, secretPath, f.expiresAt, 'POST', names, values, body),
      {code: 'RemoteCredentialSecretUnavailable'});
  }

  const transport = await prepare(f.url, secretPath, f.expiresAt, 'POST', names, values, body);
  t.after(() => transport.cleanup());
  assert.deepEqual(scopes, [{...f.scope, operation: 'github:issues:comment:create', grantCid,
    secretPath, expiresAtMilliseconds: f.expiresAt}]);
  assert.deepEqual(f.server.seen(), [], 'prepare performs no HTTP');
  assert.equal(maxResponseBytes, 4096);
  assert.equal(readQuantum, 4096);
  assert.equal(maxReads, 256);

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

test('the adopted PATCH uses only its selected credential provider', async t => {
  const path = '/v1/records/original';
  const patch = '{"Name":"updated"}';
  const server = await openHttpsExchangeFixture(t, {routes: [{
    method: 'PATCH', pathname: path, handle: () => ({status: 204, body: ''}),
  }]});
  const token = new TextEncoder().encode('fixture-token');
  let borrowed = 0;
  const lifetime = new AbortController();
  const {prepareAdoptedCreateHttp, effectHttpSizing} = bindInstalledCreateHttp(lifetime.signal, undefined);
  const request = {
    origin: server.origin, ca: server.ca, path, url: server.origin + path,
    max_secret_bytes: 128, max_response_bytes: 4096, max_request_bytes: 4096,
    principal: 'operator', connector_registration: 'fixture-rest', namespace_id: 'example',
    environment: 'test', site_key: 'fixture-site', site_generation: 1,
    operation: 'fixture:record:update', grant_cid: grantCid,
    expires_at_milliseconds: Date.now() + 60_000, verb: 'PATCH',
    headers: [{name: 'accept', value: 'application/json'}], response_headers: [],
    names: ['accept', 'content-type'], values: ['application/json', 'application/json'],
    body: patch,
    async resolve_command() {borrowed++; return token;},
  };
  const selected = bindInstalledCreateHttp(lifetime.signal, () => undefined);
  assert.equal(selected.effectHttpSizing.may_use_credential_command, false);
  assert.equal(Object.isFrozen(selected.effectHttpSizing), true);
  await assert.rejects(selected.prepareAdoptedCreateHttp(request), {code: 'RemoteCredentialSecretUnavailable'});
  assert.equal(borrowed, 0);
  assert.deepEqual(server.seen(), []);
  assert.equal(effectHttpSizing.may_use_credential_command, true);
  await assert.rejects(prepareAdoptedCreateHttp({...request, url: request.url + '/foreign'}),
    {code: 'ForeignInstalledEffectTransport'});
  assert.equal(borrowed, 0);
  const transport = await prepareAdoptedCreateHttp(request);
  t.after(() => transport.cleanup());
  assert.equal(borrowed, 1);
  assert.deepEqual(token, new Uint8Array(token.length));
  assert.deepEqual(server.seen(), []);
  assert.equal((await transport.invoke()).status, 204);
  assert.equal(await transport.cleanup(), true);
  assert.deepEqual(server.seen().map(({method, path, body, authorized}) => ({method, path, body, authorized})),
    [{method: 'PATCH', path, body: patch, authorized: true}]);
});

test('the installed Effect sends the exact conditional GCS PATCH target over HTTPS', async t => {
  const pathname = '/storage/v1/b/bucket/o/in%2Fe%CC%81%252F.csv';
  const target = pathname + '?ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2';
  const patch = '{"metadata":{"reviewed":"yes"}}';
  const server = await openHttpsExchangeFixture(t, {routes: [{method: 'PATCH', pathname,
    handle: () => ({status: 200, headers: {'x-goog-metageneration': '3'}, body: '{"metageneration":"3"}'})}]});
  const endpoint = server.origin + target;
  assert.throws(() => createOriginalUndiciFetch({
    endpoint,
    requestLimits: {maxBytes: Buffer.byteLength(patch), maxHeaderBytes: 16384, maxHeaders: 32},
    responseLimits: {maxBytes: 4096, maxChunkBytes: 4096, maxChunks: 256, maxHeaderBytes: 16384,
      observedHeaders: []},
    physicalAcquisitionLimits: standardOriginalModelAcquisitionLimits,
    certificateAuthority: server.ca,
  }), {code: 'UndiciOriginalEndpointUnavailable'});
  assert.deepEqual(server.seen(), []);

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

test('installed DELETE uses the exact conditional target with an empty body and a current credential', async t => {
  const pathname = '/storage/v1/b/bucket/o/in%2Fe%CC%81%252F.csv';
  const path = pathname + '?ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2';
  const server = await openHttpsExchangeFixture(t, {routes: [{method: 'DELETE', pathname,
    handle: () => ({status: 204})}]});
  const endpoint = server.origin + path;
  const operation = 'gcs:object:delete';
  const credentialUses: Readonly<Record<string, unknown>>[] = [];
  const scope = {resourceOrigin: server.origin, principal: 'operator', siteKey: 'gcs-site'};
  const credential = {ca: server.ca, scope, maxSecretBytes: 128,
    resolveSecret(selected: Readonly<Record<string, unknown>>) {credentialUses.push(selected); return 'fixture-token';},
    now: Date.now};
  const request = {origin: server.origin, path, operation, method: 'DELETE', headers: [], responseHeaders: [],
    secretPath, maxRequestBytes: 0, maxResponseBytes: 128};
  let current = false;
  const {prepare} = bindInstalledEffectHttpExchange(request, credential, grantCid, new AbortController().signal, () => {
    if (!current) throw Object.assign(new Error('OriginalEffectNotCurrent'), {code: 'OriginalEffectNotCurrent'});
  });
  const expiresAt = Date.now() + 60_000;
  const args = [endpoint, secretPath, expiresAt, 'DELETE', ['accept'], ['application/json'], ''] as const;
  const invokePrepare = () => prepare(...args);
  // Even untyped input to the general Model factory cannot select DELETE.
  assert.throws(() => Reflect.apply(createOriginalUndiciFetch, undefined,
    [{endpoint, method: 'DELETE', installedEffectTarget: path}]), {code: 'UndiciOriginalMethodUnavailable'});
  assert.throws(() => bindInstalledEffectHttpExchange({...request, maxRequestBytes: 1}, credential,
    grantCid, new AbortController().signal, () => {}), {code: 'ForeignInstalledEffectTransport'});
  await assert.rejects(invokePrepare(), {code: 'OriginalEffectNotCurrent'});
  current = true;
  for (const [url, secret, body] of [[server.origin + pathname, secretPath, ''],
    [endpoint, 'foreign-token', ''], [endpoint, secretPath, '{}']] as const) {
    await assert.rejects(prepare(url, secret, expiresAt, 'DELETE', ['accept'], ['application/json'], body),
      {code: 'ForeignInstalledEffectTransport'});
  }
  assert.deepEqual(credentialUses, []);
  assert.deepEqual(server.seen(), []);

  const stopped = await invokePrepare();
  t.after(() => stopped.cleanup());
  current = false;
  assert.throws(() => stopped.invoke(), {code: 'OriginalEffectNotCurrent'});
  assert.equal(await stopped.cleanup(), true);
  assert.deepEqual(server.seen(), []);

  current = true;
  const transport = await invokePrepare();
  t.after(() => transport.cleanup());
  const response = await transport.invoke();
  assert.equal(response.status, 204);
  const reader = response.body.getReader();
  assert.equal((await reader.read()).done, true);
  reader.releaseLock();
  assert.equal(await transport.cleanup(), true);
  assert.throws(() => transport.invoke(), {code: 'InstalledEffectTransportUnavailable'});
  assert.deepEqual(credentialUses, Array.from({length: 2}, () => ({...scope, operation, grantCid,
    secretPath, expiresAtMilliseconds: expiresAt})));
  assert.deepEqual(server.seen().map(({method, path, body, authorized, headers}) =>
    ({method, path, body, authorized, contentType: headers['content-type']})),
    [{method: 'DELETE', path, body: '', authorized: true, contentType: undefined}]);
});

test('the original Effect deadline fences the secret loan and the HTTPS invocation', async t => {
  const f = await setup(t, () => 'fixture-token');
  let now = f.expiresAt;
  let clockReads = 0;
  let expireDuringLoan = true;
  let loans = 0;
  const {prepare} = f.bind({...f.credential, now: () => {clockReads++; return now;}, resolveSecret() {
    loans++;
    if (expireDuringLoan) now = f.expiresAt;
    return 'fixture-token';
  }});
  const args = [f.url, secretPath, f.expiresAt, 'POST', names, values, body] as const;
  const expired = {code: 'InstalledEffectCredentialExpired'};
  await assert.rejects(prepare(f.url + '/foreign', secretPath, f.expiresAt, 'POST', names, values, body),
    {code: 'ForeignInstalledEffectTransport'});
  assert.equal(clockReads, 0);
  await assert.rejects(prepare(...args), expired);
  assert.equal(loans, 0);

  now = Number.MIN_SAFE_INTEGER;
  await assert.rejects(prepare(f.url, secretPath, Number.MAX_SAFE_INTEGER, 'POST', names, values, body), expired);
  assert.equal(loans, 0);

  now = f.expiresAt - 10_000;
  await assert.rejects(prepare(f.url, secretPath, f.expiresAt + 0.5, 'POST', names, values, body), expired);
  assert.equal(loans, 0);
  await assert.rejects(prepare(...args), expired);
  assert.equal(loans, 1);

  now = f.expiresAt - 10_000;
  expireDuringLoan = false;
  const transport = await prepare(...args);
  t.after(() => transport.cleanup());
  now = f.expiresAt;
  assert.throws(() => transport.invoke(), expired);
  assert.equal(await transport.cleanup(), true);
  assert.equal(loans, 2);
  assert.deepEqual(f.server.seen(), []);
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
