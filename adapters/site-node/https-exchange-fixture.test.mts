import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {request} from 'node:https';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import * as moon from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {invokeScopedCredentialOperation as invokeScoped} from
  '../host-common/owned-invocation-context.mjs';
import {callHttpsCredentialResource} from './https-credential-resource.mjs';
import {linkHeader, openHttpsExchangeFixture, pagedListing} from
  './https-exchange-fixture.mjs';
import {openSqliteCredentialJournal} from './sqlite-credential-journal.mjs';
import {signRemoteCredentialGrant} from './remote-credential-signature.mjs';

import type {TestContext} from 'node:test';
import type {Exchange} from './https-exchange-fixture.mjs';

const invokeScopedCredentialOperation = invokeScoped as (request: Parameters<typeof invokeScoped>[0]) =>
  ReturnType<typeof callHttpsCredentialResource>;
type Reply = Awaited<ReturnType<NonNullable<NonNullable<Parameters<typeof openHttpsExchangeFixture>[1]>['routes']>[number]['handle']>>;
const control = runtimeCore(moon).remoteCredentialControl;
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;

test('the fixture redacts both kintone credential headers from routes and retained observations',
  async t => {
    const fixture = await openHttpsExchangeFixture(t, {routes: [{
      pathname: '/credential-header', handle: exchange => ({body: {
        authorized: exchange.authorized, headers: exchange.headers,
      }}),
    }]});
    for (const name of ['x-cybozu-api-token', 'x-cybozu-authorization']) {
      const body = await new Promise<{authorized: boolean; headers: Record<string, unknown>}>((resolve, reject) => {
        const call = request(`${fixture.origin}/credential-header`, {
          ca: fixture.ca, headers: {[name]: 'private-test-credential'},
          agent: false,
        }, response => {
          const chunks: Buffer[] = [];
          response.on('data', chunk => chunks.push(chunk));
          response.once('end', () => resolve(JSON.parse(Buffer.concat(chunks) as unknown as string)));
        });
        call.once('error', reject);
        call.end();
      });
      assert.equal(body.authorized, true);
      assert.equal(body.headers[name], undefined);
      assert.equal(JSON.stringify(body).includes('private-test-credential'), false);
    }
    assert.equal(fixture.seen().length, 2);
    assert.equal(JSON.stringify(fixture.seen()).includes('private-test-credential'), false);
    for (const seen of fixture.seen()) {
      assert.equal(seen.headers['x-cybozu-api-token'], undefined);
      assert.equal(seen.headers['x-cybozu-authorization'], undefined);
    }
  });

test('the fixture holds an asynchronous reply until its explicit release', async t => {
  let entered!: () => void, release!: () => void;
  const reached = new Promise<void>(resolve => { entered = resolve; });
  const held = new Promise<void>(resolve => { release = resolve; });
  const fixture = await openHttpsExchangeFixture(t, {routes: [{
    pathname: '/held', async handle() {
      entered();
      await held;
      return {body: {released: true}};
    },
  }]});
  t.after(release);
  let answered = false;
  const reply = new Promise((resolve, reject) => {
    const call = request(`${fixture.origin}/held`, {ca: fixture.ca}, response => {
      answered = true;
      const chunks: Buffer[] = [];
      response.on('data', chunk => chunks.push(chunk));
      response.once('end', () => resolve(JSON.parse(Buffer.concat(chunks) as unknown as string)));
    });
    call.once('error', reject);
    call.end();
  });
  await reached;
  assert.equal(answered, false);
  release();
  assert.deepEqual(await reply, {released: true});
});

// A signed grant for `operation` at the fixture's origin, and the credential
// the product's resource boundary applies: the fixture sees a Bearer header
// and the test never sees its value again.
async function credential(t: Pick<TestContext, 'after'>, origin: string, operation: string) {
  const root = await mkdtemp(join(tmpdir(), 'actql-exchange-journal-'));
  const authority = generateKeyPairSync('ed25519');
  const journal = openSqliteCredentialJournal(join(root, 'journal'), {
    credentialAuthorities: new Map([['authority-a',
      new Map([['key-a', authority.publicKey]])]]),
  });
  t.after(async () => {
    journal.close();
    await rm(root, {recursive: true, force: true});
  });
  const scope = Object.freeze({
    issuerAuthority: 'authority-a', principal: 'principal-a',
    namespaceId: 'namespace-a', environment: 'production', siteKey: 'site-a',
    siteGeneration: 1, runtimeBundleCid: cid('a'),
    connectorRegistration: 'example', connectorRevision: 'example/0.1',
    resourceOrigin: origin, operation, runInvocationCid: cid('b'),
    taskAttempt: 1, dispatchRequestCid: cid('c'),
    expiresUnixMilliseconds: 2_000_000_000_000n, maxUses: 8,
  });
  const grant = control.prepare(scope);
  journal.acceptGrant(signRemoteCredentialGrant(grant, control,
    {keyId: 'key-a', privateKey: authority.privateKey}), control);
  let uses = 0;
  let resolved = 0;
  return Object.freeze({
    journal,
    resolved: () => resolved,
    authorization: () => ({grant, useId: `use-${uses++}`, scope}),
    resource: Object.freeze({control, journal,
      resolveSecret: async () => { resolved++; return 'provider-secret'; },
      now: () => 1_999_999_999_999}),
  });
}

test('the fixture answers routes, logs requests without credentials and consumes faults once',
  async t => {
    const fixture = await openHttpsExchangeFixture(t, {
      routes: [{method: 'GET', pathname: '/items',
        handle: exchange => ({body: {state: exchange.query.state}})}],
      faults: [{kind: 'lose-reply', method: 'POST', pathname: '/items'},
        {kind: 'reply', method: 'GET', pathname: '/items', reply: {
          status: 429, headers: {'retry-after': '1',
            'x-ratelimit-remaining': '0'}, body: {message: 'rate limited'}}}],
    });
    const {authorization, resource} = await credential(t, fixture.origin,
      'items:read');
    const limited = await callHttpsCredentialResource({...resource,
      ...authorization(), operations: new Map([['items:read',
        {method: 'GET', path: '/items?state=open',
          responseHeaders: ['retry-after', 'x-ratelimit-remaining']}]]),
      ca: fixture.ca, returnRejectedResponse: true});
    assert.equal(limited.statusCode, 429);
    assert.deepEqual(limited.headers, [['retry-after', '1'],
      ['x-ratelimit-remaining', '0']]);
    const answered = await callHttpsCredentialResource({...resource,
      ...authorization(), operations: new Map([['items:read',
        {method: 'GET', path: '/items?state=open'}]]), ca: fixture.ca});
    assert.equal(answered.statusCode, 200);
    assert.deepEqual(JSON.parse(answered.body.toString('utf8')), {state: 'open'});
    assert.deepEqual(answered.headers, []);
    const {authorization: write, resource: writer} = await credential(t,
      fixture.origin, 'items:create');
    await assert.rejects(callHttpsCredentialResource({...writer, ...write(),
      operations: new Map([['items:create', {method: 'POST', path: '/items',
        body: '{"body":"x"}'}]]), ca: fixture.ca}));
    // The mutation's reply was lost after the request started: unknown.
    assert.equal(writer.journal.recover().at(-1)!.outcome, 'unknown');
    const seen = fixture.seen();
    assert.equal(seen.length, 3);
    assert.deepEqual(seen.map(entry => [entry.method, entry.path,
      entry.authorized, 'authorization' in entry.headers]),
    [['GET', '/items?state=open', true, false],
      ['GET', '/items?state=open', true, false],
      ['POST', '/items', true, false]]);
    assert.equal(seen[2].body, '{"body":"x"}');
    assert.equal(fixture.remainingFaults(), 0);
  });

test('allowed request headers reach the resource; reserved ones never leave the Host',
  async t => {
    const fixture = await openHttpsExchangeFixture(t, {
      routes: [{pathname: '/echo', handle: exchange => ({body: {
        accept: exchange.headers.accept,
        version: exchange.headers['x-example-api-version'],
        agent: exchange.headers['user-agent'],
        type: exchange.headers['content-type']}})}],
    });
    const {authorization, resource} = await credential(t, fixture.origin,
      'echo:write');
    const response = await invokeScopedCredentialOperation({
      authorization: authorization(), credential: {...resource, ca: fixture.ca},
      callResource: callHttpsCredentialResource, operation: 'echo:write',
      method: 'POST', path: '/echo', query: [['q', 'a b']],
      headers: [['accept', 'application/vnd.example+json'],
        ['x-example-api-version', '2026-03-10'], ['user-agent', 'actql/0.1']],
      body: '{}', maxRequestBytes: 1024, maxResponseBytes: 4096,
    });
    assert.deepEqual(JSON.parse(response.body.toString('utf8')), {
      accept: 'application/vnd.example+json', version: '2026-03-10',
      agent: 'actql/0.1', type: 'application/json'});
    assert.equal(fixture.seen()[0].path, '/echo?q=a%20b');
    for (const reserved of [['authorization', 'Bearer forged'],
      ['content-type', 'text/plain'], ['host', 'other.example']]) {
      await assert.rejects(async () => invokeScopedCredentialOperation({
        authorization: authorization(), credential: {...resource, ca: fixture.ca},
        callResource: callHttpsCredentialResource, operation: 'echo:write',
        method: 'POST', path: '/echo', headers: [reserved], body: '{}',
        maxRequestBytes: 1024, maxResponseBytes: 4096,
      }), {code: 'ReservedHttpRequestHeader'});
    }
    assert.equal(fixture.seen().length, 1);
  });

test('a reserved response header declaration is refused before any credential use or request',
  async t => {
    const fixture = await openHttpsExchangeFixture(t, {
      routes: [{pathname: '/items', handle: () => ({status: 201, body: {}})}],
    });
    const {authorization, resource} = await credential(t, fixture.origin,
      'items:create');
    let resolved = 0;
    const counted = {...resource, ca: fixture.ca,
      resolveSecret: async () => { resolved++; return 'provider-secret'; }};
    for (const call of [
      () => invokeScopedCredentialOperation({authorization: authorization(),
        credential: counted, callResource: callHttpsCredentialResource,
        operation: 'items:create', method: 'POST', path: '/items', body: '{}',
        responseHeaders: ['set-cookie'], maxRequestBytes: 1024,
        maxResponseBytes: 4096}),
      () => callHttpsCredentialResource({...counted, ...authorization(),
        operations: new Map([['items:create', {method: 'POST', path: '/items',
          body: '{}', responseHeaders: ['set-cookie']}]])}),
    ]) {
      await assert.rejects(async () => call(),
        {code: 'InvalidHttpResponseHeaderNames'});
    }
    assert.equal(resolved, 0);
    assert.equal(fixture.seen().length, 0);
    assert.deepEqual(resource.journal.recover(), []);
  });

test('an over-long declared header refuses the exchange instead of shortening it',
  async t => {
    const fixture = await openHttpsExchangeFixture(t, {
      routes: [{pathname: '/wide', handle: () => ({
        headers: {link: `<${'x'.repeat(1100)}>; rel="next"`}, body: []})}],
    });
    const {authorization, resource} = await credential(t, fixture.origin,
      'wide:read');
    await assert.rejects(invokeScopedCredentialOperation({
      authorization: authorization(), credential: {...resource, ca: fixture.ca},
      callResource: callHttpsCredentialResource, operation: 'wide:read',
      method: 'GET', path: '/wide', responseHeaders: ['link'],
      maxResponseBytes: 4096,
    }), {code: 'HttpHeaderObservationExceeded'});
    // A response arrived but its observation was refused: the credential use
    // is recorded unknown, like every failure after the request started, and
    // the provider infers neither success nor failure from it.
    assert.equal(resource.journal.recover().at(-1)!.outcome, 'unknown');
    const undeclared = await invokeScopedCredentialOperation({
      authorization: authorization(), credential: {...resource, ca: fixture.ca},
      callResource: callHttpsCredentialResource, operation: 'wide:read',
      method: 'GET', path: '/wide', maxResponseBytes: 4096,
    });
    assert.deepEqual(undeclared.headers, []);
  });

test('paged listings link pages and the last page carries no next relation',
  async t => {
    const items = Array.from({length: 5}, (_, index) => ({number: index + 1}));
    const fixture = await openHttpsExchangeFixture(t);
    const route = pagedListing({items, origin: fixture.origin,
      pathname: '/repos/o/r/issues', maxSize: 2, query: {state: 'open'}});
    const page = (number: number, size = 2) => route.handle({query: {state: 'open',
      per_page: String(size), page: String(number)}} as unknown as Exchange);
    assert.deepEqual(page(1).body, items.slice(0, 2));
    assert.equal(page(1).headers!.link!, linkHeader({
      next: `${fixture.origin}/repos/o/r/issues?state=open&per_page=2&page=2`,
      last: `${fixture.origin}/repos/o/r/issues?state=open&per_page=2&page=3`}));
    assert.match(page(2).headers!.link!, /rel="next".*rel="prev"/s);
    assert.deepEqual(page(3).body, items.slice(4));
    assert.doesNotMatch(page(3).headers!.link!, /rel="next"/);
    assert.deepEqual(page(1, 500).body, items.slice(0, 2),
      'page size is bounded by the listing, not the caller');
    assert.equal(route.handle({query: {state: 'closed'}} as unknown as Exchange).status, 404);
    assert.equal(route.handle({query: {state: 'open', page: '0'}} as unknown as Exchange).status, 422);
  });

test('a since-filtered listing continues on page two with the same date, encoded once',
  async t => {
    const since = '2026-10-01T00:00:00Z';
    const items = Array.from({length: 3}, (_, index) => ({number: index + 1}));
    let route: ReturnType<typeof pagedListing>;
    const fixture = await openHttpsExchangeFixture(t, {routes: [{
      method: 'GET', pathname: '/repos/o/r/issues',
      handle: exchange => route.handle(exchange) as Reply}]});
    route = pagedListing({items, origin: fixture.origin,
      pathname: '/repos/o/r/issues', maxSize: 2, query: {state: 'all', since}});
    const {authorization, resource} = await credential(t, fixture.origin,
      'issues:list');
    const list = (query: readonly (readonly [string, string])[]) => invokeScopedCredentialOperation({
      authorization: authorization(), credential: {...resource, ca: fixture.ca},
      callResource: callHttpsCredentialResource, operation: 'issues:list',
      method: 'GET', path: '/repos/o/r/issues', query,
      responseHeaders: ['link'], maxResponseBytes: 4096});
    const first = await list([['state', 'all'], ['since', since],
      ['per_page', '2']]);
    assert.deepEqual(JSON.parse(first.body.toString('utf8')), items.slice(0, 2));
    // The provider states the continuation with the date percent-encoded.
    const [[name, link]] = first.headers;
    assert.equal(name, 'link');
    assert.ok(link.includes(
      '?state=all&since=2026-10-01T00%3A00%3A00Z&per_page=2&page=2>; rel="next"'));
    // The connector's decoded pairs for that link (the GitHub catalog test
    // pins the same decoding) are encoded exactly once by the exchange.
    const second = await list([['state', 'all'], ['since', since],
      ['per_page', '2'], ['page', '2']]);
    assert.deepEqual(JSON.parse(second.body.toString('utf8')), items.slice(2));
    assert.equal(second.headers.length, 1);
    assert.doesNotMatch(second.headers[0][1], /rel="next"/);
    const seen = fixture.seen();
    assert.equal(seen.length, 2);
    assert.equal(seen[1].path,
      '/repos/o/r/issues?state=all&since=2026-10-01T00%3A00%3A00Z&per_page=2&page=2');
    assert.equal(seen[1].query.since, since);
    assert.equal(seen[0].query.since, seen[1].query.since);
  });

for (const {method, operation, body, status, responseBody} of [
  {method: 'PUT', operation: 'items:replace', body: '{"name":"café"}',
    status: 200, responseBody: '{"success":false}'},
  {method: 'DELETE', operation: 'items:remove', status: 204, responseBody: ''},
]) {
  test(`scoped ${method} sends one exact request with one credential use`,
    async t => {
      const fixture = await openHttpsExchangeFixture(t, {routes: [{method,
        pathname: '/items/a%2Fb', handle: () => ({status, body: responseBody})}]});
      const setup = await credential(t, fixture.origin, operation);
      const authorization = setup.authorization();
      const invoke = () => invokeScopedCredentialOperation({authorization,
        credential: {...setup.resource, ca: fixture.ca},
        callResource: callHttpsCredentialResource, operation, method,
        path: '/items/a%2Fb', query: [['q', 'a b'], ['marker', '%/']], body,
        maxRequestBytes: 16, maxResponseBytes: 4096});
      const result = await invoke();
      assert.deepEqual(fixture.seen().map(entry => ({method: entry.method,
        path: entry.path, body: entry.body, authorized: entry.authorized})),
      [{method, path: '/items/a%2Fb?q=a%20b&marker=%25%2F',
        body: body ?? '', authorized: true}]);
      assert.equal(fixture.seen()[0].headers['content-type'],
        method === 'PUT' ? 'application/json' : undefined);
      assert.equal(fixture.seen()[0].headers['content-length'],
        method === 'PUT' ? '16' : undefined);
      assert.equal(setup.resolved(), 1);
      assert.equal(setup.journal.recover().length, 1);
      assert.equal(setup.journal.inspect(result.useCid)!.outcome, 'succeeded');
      // Transport acceptance remains only a credential-use observation. The
      // provider still receives the literal failure payload or empty 204; this
      // boundary creates no business Effect outcome or success evidence.
      assert.deepEqual(Object.keys(result).sort(),
        ['accepted', 'body', 'headers', 'statusCode', 'useCid']);
      assert.equal(result.accepted, true);
      assert.equal(result.statusCode, status);
      assert.equal(result.body.toString('utf8'), responseBody);
      await assert.rejects(invoke(), {code: 'RemoteCredentialUseAlreadyClaimed'});
      assert.equal(setup.resolved(), 1);
      assert.equal(fixture.seen().length, 1);
    });

  test(`scoped ${method} redirect and lost response stay unknown without retry`,
    async t => {
      const fixture = await openHttpsExchangeFixture(t, {
        routes: [{pathname: '/redirect', handle: () => ({status: 307,
          headers: {location: '/forwarded'}})}],
        faults: [{kind: 'lose-reply', method, pathname: '/lost'}],
      });
      const setup = await credential(t, fixture.origin, operation);
      for (const path of ['/redirect', '/lost']) {
        const authorization = setup.authorization();
        const invoke = () => invokeScopedCredentialOperation({authorization,
          credential: {...setup.resource, ca: fixture.ca},
          callResource: callHttpsCredentialResource, operation, method, path,
          body, maxRequestBytes: 16, maxResponseBytes: 4096});
        await assert.rejects(invoke(), path === '/redirect'
          ? {code: 'RemoteCredentialRedirectRejected'} : {code: 'ECONNRESET'});
        assert.equal(setup.journal.recover().at(-1)!.outcome, 'unknown');
        await assert.rejects(invoke(), {code: 'RemoteCredentialUseAlreadyClaimed'});
      }
      assert.deepEqual(fixture.seen().map(entry => [entry.method, entry.path,
        entry.body, entry.authorized]),
      [[method, '/redirect', body ?? '', true],
        [method, '/lost', body ?? '', true]]);
      assert.equal(setup.resolved(), 2);
      assert.equal(setup.journal.recover().length, 2);
      assert.equal(fixture.remainingFaults(), 0);
    });
}

test('invalid physical method/body, reserved headers and oversized PUT stop before use',
  async t => {
    const fixture = await openHttpsExchangeFixture(t);
    const setup = await credential(t, fixture.origin, 'items:write');
    const cases = [
      {method: 'HEAD', code: 'UnsupportedRemoteCredentialOperation'},
      {method: 'put', body: '{}', code: 'UnsupportedRemoteCredentialOperation'},
      {method: 'PUT'}, {method: 'PUT', body: null},
      {method: 'PUT', body: Buffer.from('{}')},
      {method: 'PUT', body: '{"name":"café"}', maxRequestBytes: 15},
      {method: 'DELETE', body: ''}, {method: 'DELETE', body: '{}'},
      {method: 'DELETE', body: null}, {method: 'GET', body: '{}'},
      {method: 'POST'}, {method: 'PATCH'},
      {method: 'PUT', body: '{}', headers: [['authorization', 'forged']],
        code: 'ReservedHttpRequestHeader'},
      {method: 'DELETE', headers: [['content-length', '0']],
        code: 'ReservedHttpRequestHeader'},
      {method: 'PUT', body: '{}', responseHeaders: ['set-cookie'],
        code: 'InvalidHttpResponseHeaderNames'},
      {method: 'DELETE', path: 'https://elsewhere.invalid/items'},
      {method: 'GET', path: '/?q=' + 'a'.repeat(2045)},
      {method: 'GET', path: '/items?cursor=%2z'},
      {method: 'PUT', body: 'a'.repeat(1_048_577), maxRequestBytes: 1_048_576},
    ];
    for (const {code = 'InvalidRemoteCredentialOperation', maxRequestBytes = 16,
      ...operation} of cases) {
      await assert.rejects(callHttpsCredentialResource({...setup.resource,
        ...setup.authorization(), ca: fixture.ca, maxRequestBytes,
        operations: new Map([['items:write', {path: '/items', ...operation}]])}),
      {code});
    }
    await assert.rejects(callHttpsCredentialResource({...setup.resource,
      ...setup.authorization(), ca: fixture.ca, operations: new Map()}),
    {code: 'UnsupportedRemoteCredentialOperation'});
    assert.equal(setup.resolved(), 0);
    assert.deepEqual(setup.journal.recover(), []);
    assert.deepEqual(fixture.seen(), []);
  });

test('new scoped methods preserve operation, grant scope and current authority gates',
  async t => {
    const fixture = await openHttpsExchangeFixture(t);
    for (const method of ['PUT', 'DELETE']) {
      const operation = `items:${method}`;
      const setup = await credential(t, fixture.origin, operation);
      const body = method === 'PUT' ? '{}' : undefined;
      const invoke = (authorization: ReturnType<typeof setup.authorization>, named = operation,
        credential: {now?: () => number; resolveSecret?: (...args: unknown[]) => Promise<string>} = {}) =>
        invokeScopedCredentialOperation({authorization,
          credential: {...setup.resource, ca: fixture.ca, ...credential},
          callResource: callHttpsCredentialResource, operation: named,
          method, path: '/items', body,
          maxRequestBytes: 16, maxResponseBytes: 4096});
      await assert.rejects(async () => invoke(setup.authorization(), 'foreign'),
        {code: 'InvalidOwnedInvocationContext'});
      const authorization = setup.authorization();
      await assert.rejects(async () => invoke({...authorization,
        scope: {...authorization.scope, operation: 'foreign'}}, 'foreign'));
      assert.equal(setup.resolved(), 0);
      assert.deepEqual(setup.journal.recover(), []);
      let now = 1_999_999_999_999;
      await assert.rejects(async () => invoke(setup.authorization(), operation, {
        now: () => now,
        resolveSecret: async scope => {
          const secret = await (setup.resource.resolveSecret as (scope: unknown) => Promise<string>)(scope);
          now = 2_000_000_000_000;
          return secret;
        },
      }));
      assert.equal(setup.resolved(), 1);
      assert.equal(setup.journal.recover().length, 1);
      assert.equal(setup.journal.recover()[0].outcome, 'failed');
    }
    assert.deepEqual(fixture.seen(), []);
  });
