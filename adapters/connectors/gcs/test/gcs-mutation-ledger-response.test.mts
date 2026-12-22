// Original GCS mutation responses at the provider and credential boundaries.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import type {IncomingMessage} from 'node:http';
import https, {type RequestOptions} from 'node:https';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import * as provider from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import {fixtureCommonRuntime} from '../../../host-common/fixtures/credential-http.fixture.mjs';
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {signRemoteCredentialGrant} from '../../../site-node/remote-credential-signature.mjs';
import {openSqliteCredentialJournal} from '../../../site-node/sqlite-credential-journal.mjs';
import {prepareGcsObjectBinding, admitGcsObjectMetadata, prepareOwnedGcsEffectMetadataPatch,
  prepareOwnedGcsObjectDelete, projectOwnedGcsObjectResponse, ownedGcsObjectResponseMatches,
  ownedGcsObjectRequestCid, restoreOwnedGcsObjectMutationRequest, sendOwnedGcsObjectRequest}
  from '../site/gcs-owned-object-request.mjs';

type MutationKind = 'patch_metadata' | 'delete';
const token = (digit: string) => `sha256:${digit.repeat(64)}`;
const metadata = {maxBytes: 8192, maxNodes: 1000, maxDepth: 12, maxEntries: 16};
const originalBody = Buffer.from(JSON.stringify({bucket: 'bucket', name: 'in/e\u0301.csv',
  generation: '9007199254740993', metageneration: '2', size: '7',
  metadata: {old: 'remove', 'actql-request': 'foreign-old-marker'}}));
const answer = (changes?: Record<string, unknown>) => Buffer.from(JSON.stringify({bucket: 'bucket', name: 'in/e\u0301.csv',
  generation: '9007199254740993', metageneration: '3', size: '7', contentType: 'text/csv',
  metadata: {'e\u0301': '=exact\r\n', 'actql-request': token('d')}, ...changes}));

function bindingOf(kind: MutationKind, moon: Parameters<typeof prepareGcsObjectBinding>[0]) {
  return prepareGcsObjectBinding(moon, {kind, bucket: 'bucket', prefix: 'in/',
    catalogCid: token('a'), installationCid: token('b'), contractCid: token('c'),
    permissions: [kind === 'patch_metadata' ? 'storage.objects.update' : 'storage.objects.delete'],
    metadata, maxPathBytes: 4096, maxBodyBytes: 8192, maxIdentityBytes: 16384});
}

function requestOf(kind: MutationKind, moon: typeof provider = provider) {
  const binding = bindingOf(kind, moon);
  const original = admitGcsObjectMetadata(moon, {bytes: originalBody, bucket: 'bucket',
    prefix: 'in/', name: 'in/e\u0301.csv', limits: metadata});
  const objectRuntime = moon as unknown as Parameters<typeof prepareOwnedGcsEffectMetadataPatch>[0]['moon'];
  const request = kind === 'patch_metadata'
    ? prepareOwnedGcsEffectMetadataPatch({moon: objectRuntime, binding, original,
      value: {content_type: 'text/csv', metadata: {$json: {'e\u0301': '=exact\r\n'}}},
      marker: token('d'), maxProjectionBytes: 8192})
    : prepareOwnedGcsObjectDelete({moon: objectRuntime, binding, original, maxProjectionBytes: 8192});
  return {binding, original, request};
}

function restoreRequest(kind: MutationKind, request: ReturnType<typeof requestOf>['request']) {
  const binding = bindingOf(kind, provider);
  const restored = restoreOwnedGcsObjectMutationRequest({moon: provider, binding,
    name: 'in/e\u0301.csv', responseStatus: 200, responseHeaders: [], responseBytes: originalBody,
    responseSha256: createHash('sha256').update(originalBody).digest('hex'),
    changesBytes: Buffer.from(JSON.stringify(request.value)), body: request.body,
    requestCid: request.request_cid, maxProjectionBytes: 8192});
  return {binding, request: restored};
}

async function openMutationExchange(t: TestContext,
  request: ReturnType<typeof requestOf>['request'], body: Buffer, status: number, lost: boolean) {
  let applied = 0;
  const fixture = await openHttpsExchangeFixture(t, {
    routes: [{method: request.method, handle() {
      applied++;
      return {status, body: body.toString('utf8')};
    }}],
    faults: lost ? [{method: request.method, kind: 'apply-then-lose-reply'}] : [],
  });
  const originalRequest = https.request;
  const endpoint = new URL(fixture.origin);
  // Route only the socket. The original GCS request, grant and credential
  // journal still select and authorize storage.googleapis.com.
  const redirect = t.mock.method(https, 'request', (options: RequestOptions,
    response: (message: IncomingMessage) => void) => {
    assert.equal(options.hostname, 'storage.googleapis.com');
    return originalRequest({...options, hostname: endpoint.hostname, port: endpoint.port,
      ca: fixture.ca, agent: false}, response);
  });
  syncBuiltinESMExports();
  t.after(() => { redirect.mock.restore(); syncBuiltinESMExports(); });

  const scratch = await createOwnedScratch({parent: new URL('../../../../_build/', import.meta.url).pathname,
    prefix: 'gcs-mutation-reply-', label: 'GCS mutation credential journal'});
  const authority = generateKeyPairSync('ed25519');
  const root = join(scratch.path, 'credential');
  const credentialAuthorities = new Map([['authority', new Map([['test-key', authority.publicKey]])]]);
  const openJournal = () => openSqliteCredentialJournal(root, {credentialAuthorities});
  let journal = openJournal();
  t.after(() => { journal.close(); scratch.passed(); });
  const control = runtimeCore(fixtureCommonRuntime).remoteCredentialControl;
  const scope = Object.freeze({issuerAuthority: 'authority', principal: 'operator',
    namespaceId: 'fixture', environment: 'test', siteKey: 'gcs', siteGeneration: 1,
    runtimeBundleCid: token('a'), connectorRegistration: 'gcs', connectorRevision: 'gcs/0.1',
    resourceOrigin: request.origin, operation: request.operation, runInvocationCid: token('b'),
    taskAttempt: 1, dispatchRequestCid: request.request_cid, expiresUnixMilliseconds: 2_000_000_000_000n,
    maxUses: 1});
  const grant = control.prepare(scope);
  journal.acceptGrant(signRemoteCredentialGrant(grant, control,
    {keyId: 'test-key', privateKey: authority.privateKey}), control);
  const authorization = Object.freeze({scope, grant, useId: 'original-mutation'});
  let credentials = 0;
  const send = (original = request) => sendOwnedGcsObjectRequest({request: original, authorization, maxRequestBytes: 4096,
    maxResponseBytes: 8192, callResource: callHttpsCredentialResource,
    credential: {control, journal, now: () => 1_999_999_999_999,
      resolveSecret() { credentials++; return 'fixture-provider-credential'; }}});
  return {send, fixture, applied: () => applied, credentials: () => credentials,
    recover: () => journal.recover(), reopen() { journal.close(); journal = openJournal(); }};
}

test('original PATCH response requires marker version and full logical replacement without another read', () => {
  const {binding, request} = requestOf('patch_metadata');
  assert.deepEqual(projectOwnedGcsObjectResponse(request, {statusCode: 200, body: answer()}, 1024),
    {kind: 'typed-success-response', outcome: {state: 'applied', result: {}}});
  for (const changes of [{metageneration: '2'}, {generation: '9007199254740994'},
    {metadata: {'e\u0301': '=exact\r\n'}},
    {metadata: {'e\u0301': '=exact\r\n', 'actql-request': 'another-request'}},
    {metadata: {'e\u0301': '=exact\r\n', old: 'remove', 'actql-request': token('d')}}]) {
    assert.deepEqual(projectOwnedGcsObjectResponse(request, {statusCode: 200, body: answer(changes)}, 1024),
      {kind: 'provider-response'});
  }
  const observed = admitGcsObjectMetadata(provider, {bytes: answer(), bucket: 'bucket',
    prefix: 'in/', name: 'in/e\u0301.csv', limits: metadata});
  assert.equal(ownedGcsObjectResponseMatches(request, observed, binding), true);
  assert.throws(() => projectOwnedGcsObjectResponse({...request}, {statusCode: 200, body: answer()}, 1024),
    {code: 'ForeignGcsObjectRequest'});
  assert.throws(() => ownedGcsObjectResponseMatches(request, observed, requestOf('patch_metadata').binding),
    {code: 'GcsForeignObjectBinding'});
  assert.throws(() => projectOwnedGcsObjectResponse(request, {statusCode: 200, body: new Uint8Array(new SharedArrayBuffer(16))}, 1024),
    {code: 'InvalidGcsObjectResponse'});
});

test('original DELETE classifies only direct empty 204 and conditional 412 without treating absence as apply', () => {
  const {request, original} = requestOf('delete');
  assert.deepEqual(projectOwnedGcsObjectResponse(request, {statusCode: 204, body: Buffer.alloc(0)}, 1024),
    {kind: 'typed-success-response', outcome: {state: 'applied', result: {}}});
  assert.equal(ownedGcsObjectResponseMatches(request, original), false);
  for (const [statusCode, body] of [[204, Buffer.from('{}')], [200, Buffer.alloc(0)], [404, Buffer.alloc(0)]] as const) {
    assert.deepEqual(projectOwnedGcsObjectResponse(request, {statusCode, body}, 1024), {kind: 'provider-response'});
  }
  assert.deepEqual(projectOwnedGcsObjectResponse(request, {statusCode: 412, body: Buffer.from('{}')}, 1024),
    {kind: 'typed-failure-response', outcome: {state: 'failed', error: {
      code: 'conflict', message: 'The original GCS mutation precondition failed'}}});
});

for (const kind of ['delete', 'patch_metadata'] as const) {
  test(`GCS ${kind} projects the exact saved response after rebinding its original request`, () => {
    const {binding, request} = requestOf(kind);
    const {binding: reopenedBinding, request: restored} = restoreRequest(kind, request);
    assert.equal(ownedGcsObjectRequestCid(restored, reopenedBinding), request.request_cid);
    assert.throws(() => ownedGcsObjectRequestCid(restored, binding), {code: 'GcsForeignObjectBinding'});
    assert.deepEqual(restored, request);

    const response = kind === 'delete'
      ? {statusCode: 204, body: Buffer.alloc(0)}
      : {statusCode: 200, body: answer()};
    const saved = Buffer.from(response.body);
    const expected = {kind: 'typed-success-response', outcome: {state: 'applied', result: {}}};
    assert.deepEqual(projectOwnedGcsObjectResponse(request, response, 1024), expected);
    assert.deepEqual(projectOwnedGcsObjectResponse(restored, response, 1024), expected);
    assert.deepEqual(response.body, saved);
  });

  for (const lost of [false, true]) {
    test(`GCS ${kind} ${lost ? 'lost' : 'received'} physical reply cannot reuse the original credential after reopen`, async t => {
      const {request} = requestOf(kind);
      const status = kind === 'delete' ? 204 : 200;
      const body = kind === 'delete' ? Buffer.alloc(0) : answer();
      const exchange = await openMutationExchange(t, request, body, status, lost);
      let received: Awaited<ReturnType<typeof exchange.send>> | undefined;
      if (lost) {
        await assert.rejects(exchange.send(), {code: 'ECONNRESET'});
      } else {
        received = await exchange.send();
        assert.equal(received.observation.statusCode, status);
        assert.deepEqual(received.observation.body, body);
      }
      const first = exchange.recover();
      assert.equal(first.length, 1);
      assert.equal(first[0].outcome, lost ? 'unknown' : 'succeeded');
      exchange.reopen();
      assert.deepEqual(exchange.recover(), first);
      const {binding, request: restored} = restoreRequest(kind, request);
      assert.equal(ownedGcsObjectRequestCid(restored, binding), request.request_cid);
      await assert.rejects(exchange.send(restored), {code: 'RemoteCredentialUseAlreadyClaimed'});
      if (received !== undefined) {
        assert.deepEqual(projectOwnedGcsObjectResponse(restored, received.observation, 1024),
          {kind: 'typed-success-response', outcome: {state: 'applied', result: {}}});
      }
      assert.deepEqual(exchange.recover(), first);
      assert.deepEqual(exchange.fixture.seen().map(({method, path, body, authorized}) =>
        ({method, path, body, authorized})), [
        {method: request.method, path: request.path, body: request.body, authorized: true},
      ]);
      assert.equal(exchange.applied(), 1);
      assert.equal(exchange.credentials(), 1);
      assert.equal(exchange.fixture.remainingFaults(), 0);
    });
  }
}

test('missing mutation response ABI refuses without classifying or replacing the original request', () => {
  const {request, original} = requestOf('patch_metadata', {...provider,
    gcsObjectResponseProjection: undefined, gcsObjectResponseMatches: undefined} as unknown as typeof provider);
  assert.throws(() => projectOwnedGcsObjectResponse(request, {statusCode: 200, body: answer()}, 1024),
    {code: 'GcsObjectResponseUnavailable'});
  assert.throws(() => ownedGcsObjectResponseMatches(request, original),
    {code: 'GcsObjectResponseUnavailable'});
  assert.equal(request.method, 'PATCH');
  assert.match(request.request_cid, /^sha256:[0-9a-f]{64}$/u);
});
