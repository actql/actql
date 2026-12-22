// Original GCS mutation response classification at the provider boundary.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import * as provider from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import {prepareGcsObjectBinding, admitGcsObjectMetadata, prepareOwnedGcsEffectMetadataPatch,
  prepareOwnedGcsObjectDelete, projectOwnedGcsObjectResponse, ownedGcsObjectResponseMatches,
  ownedGcsObjectRequestCid, restoreOwnedGcsObjectMutationRequest}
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
    const reopenedBinding = bindingOf(kind, provider);
    const restored = restoreOwnedGcsObjectMutationRequest({moon: provider, binding: reopenedBinding,
      name: 'in/e\u0301.csv', responseStatus: 200, responseHeaders: [], responseBytes: originalBody,
      responseSha256: createHash('sha256').update(originalBody).digest('hex'),
      changesBytes: Buffer.from(JSON.stringify(request.value)), body: request.body,
      requestCid: request.request_cid, maxProjectionBytes: 8192});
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
