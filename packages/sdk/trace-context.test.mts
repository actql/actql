import test from 'node:test';
import assert from 'node:assert/strict';
import {connect} from './index.mjs';
import {submissionEpoch} from './submission-fixture.mjs';

type FetchInput = Parameters<typeof fetch>[0];

const parent = {traceId: 'a'.repeat(32), spanId: 'b'.repeat(16), traceFlags: 255,
  baggage: {secret: 'SECRET_SENTINEL'}, tracestate: 'SECRET_SENTINEL'};
const profile = {version: 'actql-client-host/0.1', mode: 'remote', owner: 'remote',
  durability: 'durable', scopeRef: 'scope', workspaceId: 'workspace',
  submissionEpoch, capabilities: [], limits: {maxReadWireBytes: 4096,
    maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096,
    maxRows: 10, maxBatchRows: 2, maxBatchRetainedValueBytes: 2048}};
test('SDK propagation changes only traceparent, not authority or semantic body', async t => {
  const requests: RequestInit[] = [];
  t.mock.method(globalThis, 'fetch', async (_url: FetchInput, options?: RequestInit) => {
    assert.ok(options);
    requests.push(options);
    return Response.json(profile);
  });
  const plain = await connect('actql://host.invalid/workspace', {token: 'credential'});
  const observed = await connect('actql://host.invalid/workspace', {
    token: 'credential', traceContext: () => parent});
  await plain.close(); await observed.close();
  const observedHeaders = new Headers(requests[1].headers);
  assert.equal(observedHeaders.get('traceparent'), `00-${parent.traceId}-${parent.spanId}-01`);
  assert.equal(observedHeaders.get('authorization'), new Headers(requests[0].headers).get('authorization'));
  assert.equal(requests[1].body, requests[0].body);
  assert.equal(observedHeaders.has('baggage'), false);
  assert.equal(observedHeaders.has('tracestate'), false);
  assert.equal(JSON.stringify(requests[1]).includes('SECRET_SENTINEL'), false);
});
test('invalid or failing correlation is omitted without failing connection', async t => {
  const requests: RequestInit[] = [];
  t.mock.method(globalThis, 'fetch', async (_url: FetchInput, options?: RequestInit) => {
    assert.ok(options);
    requests.push(options); return Response.json(profile);
  });
  const invalid = [
    () => { throw new Error('SECRET_SENTINEL'); },
    () => ({...parent, get spanId(): string { throw new Error('SECRET_SENTINEL'); }}),
    () => ({...parent, traceId: '0'.repeat(32)}),
    () => ({...parent, traceId: 'A'.repeat(32)}),
    () => ({...parent, spanId: '0'.repeat(16)}),
    () => ({...parent, spanId: '\r\nHeader: injection'}),
    ...[-1, 0.5, 256, NaN, Infinity, '1' as unknown as number]
      .map(traceFlags => () => ({...parent, traceFlags})),
  ];
  for (const traceContext of invalid) {
    const client = await connect('actql://host.invalid/workspace', {token: 'credential', traceContext});
    await client.close();
  }
  assert.equal(requests.length, invalid.length);
  for (const request of requests) assert.equal(new Headers(request.headers).has('traceparent'), false);
});

test('SDK snapshots correlation getters once before constructing the header', async t => {
  const reads: string[] = [];
  let headers: HeadersInit | undefined;
  t.mock.method(globalThis, 'fetch', async (_url: FetchInput, options?: RequestInit) => {
    assert.ok(options);
    headers = options.headers; return Response.json(profile);
  });
  const client = await connect('actql://host.invalid/workspace', {
    token: 'credential', traceContext: () => ({
      get traceId() { reads.push('traceId'); return parent.traceId; },
      get spanId() { reads.push('spanId'); return parent.spanId; },
      get traceFlags() { reads.push('traceFlags'); return 254; },
      get baggage() { return assert.fail('read baggage'); },
      get tracestate() { return assert.fail('read tracestate'); },
    }),
  });
  await client.close();
  assert.deepEqual(reads, ['traceId', 'spanId', 'traceFlags']);
  assert.equal(new Headers(headers).get('traceparent'), `00-${parent.traceId}-${parent.spanId}-00`);
});
