// Real compiled Connector Owner and actual scoped-invocation boundary. The
// physical counter port is explicit: this is not Core approval or GCS service.
import assert from 'node:assert/strict';
import test from 'node:test';
import * as moon from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import {admitGcsObjectMetadata, projectGcsObjectMetadata, prepareGcsObjectBinding,
  prepareOwnedGcsMetadataPatch, prepareOwnedGcsObjectDelete, ownedGcsObjectRequestCid,
  recheckOwnedGcsObjectRequest, sendOwnedGcsObjectRequest, ownedGcsObjectResponseMatches,
  projectOwnedGcsObjectResponse} from '../site/gcs-owned-object-request.mjs';
import {fixtureHttpControl} from '../../../host-common/fixtures/credential-http.fixture.mjs';

type BindingInput = Parameters<typeof prepareGcsObjectBinding>[1];
type PatchInput = Parameters<typeof prepareOwnedGcsMetadataPatch>[0];
type SendInput = Parameters<typeof sendOwnedGcsObjectRequest>[0];
type MetadataProjection = Readonly<{generation: string; metadata: Record<string, string>}>;
type PatchProjection = ReturnType<typeof prepareOwnedGcsMetadataPatch> & Readonly<{
  before: MetadataProjection;
  after: MetadataProjection;
  value: {metadata: Record<string, string>};
  protocol_behavior: string;
  outcome?: unknown;
}>;
type PhysicalInvocation = Readonly<{
  returnRejectedResponse: boolean;
  scope: Readonly<{operation: string}>;
  maxResponseBytes: number;
  operations: ReadonlyMap<string, Readonly<{method: string; path: string; body?: string; headers: unknown}>>;
}>;
type PhysicalPort = (invocation: PhysicalInvocation) => unknown;

const metadata = Object.freeze({maxBytes: 8192, maxNodes: 1000, maxDepth: 12, maxEntries: 16});
const marker = `sha256:${'d'.repeat(64)}`;
const scope = Object.freeze({resourceOrigin: 'https://storage.googleapis.com',
  operation: 'gcs:object:metadata:update'});
const auth = (overrides?: Partial<Record<keyof typeof scope, string>>) => ({grant: {}, useId: 'original-claim-use', scope: {...scope, ...overrides}});
const config = (overrides?: Partial<BindingInput>): BindingInput => ({kind: 'patch_metadata', bucket: 'bucket', prefix: 'in/',
  catalogCid: `sha256:${'a'.repeat(64)}`, installationCid: `sha256:${'b'.repeat(64)}`,
  contractCid: `sha256:${'c'.repeat(64)}`, permissions: ['storage.objects.update'],
  metadata, maxPathBytes: 4096, maxBodyBytes: 8192, maxIdentityBytes: 16384, ...overrides});
const read = (overrides: Record<string, unknown> = {}) => admitGcsObjectMetadata(moon, {bucket: 'bucket', prefix: 'in/',
  limits: metadata, bytes: Buffer.from(JSON.stringify({bucket: 'bucket', name: 'in/e\u0301%2F.csv',
    generation: '9007199254740993', metageneration: '2', size: '7',
    metadata: {drop: 'old', keep: 'kept', 'actql-request': 'old'}, ...overrides}))});
const value = () => ({content_type: 'text/csv', metadata: {keep: 'kept', new: '=e\u0301\r\n'}});
function request(overrides: Partial<PatchInput> = {}) {
  const binding = prepareGcsObjectBinding(moon, config());
  return {binding, request: prepareOwnedGcsMetadataPatch({moon, binding, original: read(),
    value: value(), marker, maxProjectionBytes: 8192, ...overrides}) as PatchProjection};
}
const send = (request: SendInput['request'], callResource: PhysicalPort, extra: Partial<SendInput> = {}) => sendOwnedGcsObjectRequest({request,
  authorization: auth(), credential: {control: fixtureHttpControl, journal: {physicalCounterOnly: true}}, callResource,
  maxRequestBytes: 16384, maxResponseBytes: 8192, ...extra});

test('real GCS owner exports exact metadata/Preview and independently pinned request bytes', () => {
  const {request: r} = request();
  assert.equal(r.before.generation, '9007199254740993');
  assert.deepEqual(r.before.metadata, {drop: 'old', keep: 'kept'});
  assert.deepEqual(r.after.metadata, value().metadata);
  assert.deepEqual(r.value, value());
  assert.equal(r.protocol_behavior, 'assign_original_request_marker:actql-request');
  assert.equal(r.body, `{"contentType":"text/csv","metadata":{"actql-request":"${marker}","drop":null,"keep":"kept","new":"=é\\r\\n"}}`);
  assert.equal(ownedGcsObjectRequestCid(r),
    'sha256:c59b859de44ff44255e356a9e72ef80d640b1a28590984e629d474a91f895179');
  assert.ok(Object.isFrozen(r.after.metadata));
  assert.equal((projectGcsObjectMetadata(moon, read(), metadata) as MetadataProjection).generation, '9007199254740993');
  assert.equal(r.outcome, undefined);
});

test('authored marker collisions including the identical marker refuse before physical I/O', () => {
  for (const token of ['foreign', marker]) {
    assert.throws(() => request({value: {metadata: {'actql-request': token}}}),
      {code: 'GcsReservedRequestMetadata'});
  }
  for (const change of [{metadata: null}, {metadata: {key: null}}, {content_type: null}]) {
    assert.throws(() => request({value: change}), {code: 'GcsInvalidObjectChanges'});
  }
});

test('case prefixes and distinct NFC/NFD user keys survive the real compiled boundary', () => {
  const keys = {'Actql-request': 'case', 'actql-request-extra': 'prefix',
    'e\u0301': 'NFD', 'é': 'NFC'};
  const {request: r} = request({value: {metadata: keys}});
  assert.deepEqual(r.value.metadata, keys);
  assert.deepEqual(r.after.metadata, keys);
  assert.ok(r.body.includes('"drop":null'));
  assert.ok(r.body.includes('"keep":null'));
});

test('copies and another same-data binding cannot borrow an original request', () => {
  const {request: r} = request();
  assert.throws(() => ownedGcsObjectRequestCid({...r}), {code: 'ForeignGcsObjectRequest'});
  assert.throws(() => ownedGcsObjectRequestCid(r,
    prepareGcsObjectBinding(moon, config())), {code: 'GcsForeignObjectBinding'});
  assert.throws(() => ownedGcsObjectRequestCid(r,
    prepareGcsObjectBinding(moon, config({permissions: ['different.permission']}))),
  {code: 'GcsForeignObjectBinding'});
});

test('same original generation/metageneration are rechecked without adopting another head', () => {
  const {request: r, binding} = request();
  recheckOwnedGcsObjectRequest(r, read(), binding);
  assert.throws(() => recheckOwnedGcsObjectRequest(r, read({metageneration: '3'}), binding),
    {code: 'GcsStaleObjectObservation'});
  assert.throws(() => recheckOwnedGcsObjectRequest(r, read({generation: '9007199254740994'}), binding),
    {code: 'GcsStaleObjectObservation'});
});

test('one scoped invocation retains original response backing without interpreting apply', async () => {
  const {request: r} = request();
  const body = Buffer.from('retained original response');
  const headers = [['x-goog-metageneration', '3']];
  let calls = 0;
  const result = await send(r, async invocation => {
    calls++;
    assert.equal(invocation.returnRejectedResponse, true);
    assert.equal(invocation.scope.operation, r.operation);
    assert.equal(invocation.maxResponseBytes, 8192);
    assert.deepEqual([...invocation.operations.keys()], [r.operation]);
    const physical = invocation.operations.get(r.operation)!;
    assert.equal(physical.method, 'PATCH');
    assert.equal(physical.path, r.path);
    assert.equal(physical.body, r.body);
    assert.deepEqual(physical.headers, [['accept', 'application/json']]);
    assert.ok(physical.path.endsWith('ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2'));
    return {accepted: true, useCid: 'physical-original', statusCode: 200, body, headers};
  });
  assert.equal(calls, 1);
  assert.equal(result.observation.body, body);
  assert.equal(result.headers, headers);
  assert.equal((result.observation as typeof result.observation & {outcome?: unknown}).outcome, undefined);
});

test('lost response preserves the exact original failure with no local resend', async () => {
  const {request: r} = request();
  const primary = Object.defineProperty(new Error('lost original reply'), 'cleanupPending', {value: true});
  let calls = 0;
  await assert.rejects(send(r, async () => { calls++; throw primary; }), error => error === primary);
  assert.equal(calls, 1);
  assert.equal((primary as Error & {cleanupPending: boolean}).cleanupPending, true);
});

test('foreign scope and invalid physical clamps refuse before invoking a port', async () => {
  const {request: r} = request();
  let calls = 0;
  const port = async () => { calls++; assert.fail('must refuse before physical acquisition'); };
  await assert.rejects(send(r, port, {authorization: auth({operation: 'different'})}),
    {code: 'ForeignGcsObjectAuthorization'});
  await assert.rejects(send(r, port, {authorization: auth({resourceOrigin: 'https://foreign.example'})}),
    {code: 'ForeignGcsObjectAuthorization'});
  for (const maxResponseBytes of [0, -1, 1.5, 4294967296]) {
    await assert.rejects(send(r, port, {maxResponseBytes}), {code: 'InvalidGcsObjectTransportLimits'});
  }
  assert.equal(calls, 0);
});

test('bodyless delete preserves a rejected original response without creating a receipt', async () => {
  const binding = prepareGcsObjectBinding(moon, config({kind: 'delete', permissions: ['storage.objects.delete']}));
  const r = prepareOwnedGcsObjectDelete({moon, binding, original: read(), maxProjectionBytes: 8192});
  const body = Buffer.from('precondition failed');
  const result = await send(r, async invocation => {
    assert.equal(invocation.operations.get(r.operation)!.body, undefined);
    return {accepted: false, statusCode: 412, body, useCid: 'original-rejection', headers: []};
  }, {authorization: auth({operation: 'gcs:object:delete'})});
  assert.equal(result.observation.body, body);
  assert.equal(result.observation.statusCode, 412);
  assert.equal(result.observation.accepted, false);
  assert.equal((result as typeof result & {outcome?: unknown}).outcome, undefined);
});

test('metadata direct response requires the original marker exact user values and advancing version', () => {
  const {request: r} = request();
  const body = (changes?: Record<string, unknown>) => Buffer.from(JSON.stringify({bucket: 'bucket', name: 'in/e\u0301%2F.csv',
    generation: '9007199254740993', metageneration: '3', size: '7', contentType: 'text/csv',
    metadata: {keep: 'kept', new: '=e\u0301\r\n', 'actql-request': marker}, ...changes}));
  const original = body();
  const observed = admitGcsObjectMetadata(moon, {bucket: 'bucket', prefix: 'in/', limits: metadata,
    bytes: original});
  assert.equal(ownedGcsObjectResponseMatches(r, observed), true);
  assert.deepEqual(projectOwnedGcsObjectResponse(r, {statusCode: 200, body: original}, 8192),
    {kind: 'typed-success-response', outcome: {state: 'applied', result: {}}});
  for (const bytes of [Buffer.from('{}'), Buffer.from([0xff]), body({metageneration: '2'}),
    body({generation: '9007199254740994'}), body({metadata: {keep: 'kept', new: '=e\u0301\r\n'}}),
    body({metadata: {keep: 'kept', new: '=é\r\n', 'actql-request': marker}}),
    body({metadata: {keep: 'kept', new: '=e\u0301\r\n', 'actql-request': 'foreign'}})]) {
    assert.deepEqual(projectOwnedGcsObjectResponse(r, {statusCode: 200, body: bytes}, 8192),
      {kind: 'provider-response'});
  }
  assert.deepEqual(original, body(), 'classification preserves original retained backing');
});

test('delete confirmation is an original empty 204 not a later 404 or nonempty success', () => {
  const binding = prepareGcsObjectBinding(moon, config({kind: 'delete', permissions: ['storage.objects.delete']}));
  const r = prepareOwnedGcsObjectDelete({moon, binding, original: read(), maxProjectionBytes: 8192});
  assert.equal(ownedGcsObjectResponseMatches(r, read()), false, 'metadata cannot prove a delete');
  assert.deepEqual(projectOwnedGcsObjectResponse(r, {statusCode: 204, body: Buffer.alloc(0)}, 1024),
    {kind: 'typed-success-response', outcome: {state: 'applied', result: {}}});
  for (const [statusCode, body] of [[404, Buffer.alloc(0)], [204, Buffer.from('{}')],
    [200, Buffer.alloc(0)], [202, Buffer.alloc(0)], [503, Buffer.alloc(0)]] as const) {
    assert.deepEqual(projectOwnedGcsObjectResponse(r, {statusCode, body}, 1024), {kind: 'provider-response'});
  }
  assert.equal((projectOwnedGcsObjectResponse(r, {statusCode: 412, body: Buffer.from('{}')}, 1024) as
    {outcome: {error: {code: string}}}).outcome.error.code, 'conflict');
});

test('mutation response projection refuses foreign copies malformed bytes and its exact bounds', () => {
  const {request: r} = request();
  assert.throws(() => projectOwnedGcsObjectResponse({...r}, {statusCode: 412, body: Buffer.from('{}')}, 1024),
    {code: 'ForeignGcsObjectRequest'});
  assert.throws(() => projectOwnedGcsObjectResponse(r, {statusCode: 412,
    body: new Uint8Array(new SharedArrayBuffer(1))}, 1024), {code: 'InvalidGcsObjectResponse'});
  assert.throws(() => projectOwnedGcsObjectResponse(r, {statusCode: 412, body: Buffer.alloc(8193)}, 1024),
    {code: 'GcsObjectRequestCapacityExceeded'});
  assert.throws(() => projectOwnedGcsObjectResponse(r, {statusCode: 412, body: Buffer.from('{}')}, 1),
    {code: 'GcsObjectRequestCapacityExceeded'});
  assert.throws(() => projectOwnedGcsObjectResponse(r, {statusCode: 0, body: Buffer.alloc(0)}, 1024),
    {code: 'InvalidGcsObjectResponse'});
});
