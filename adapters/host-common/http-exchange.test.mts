import assert from 'node:assert/strict';
import test from 'node:test';
import {exchangeLimits, inspectHttpBodyBytes, ownHttpByteRequest, ownHttpRequest, ownRequestHeaders,
  ownResponseHeaderNames, requestTarget, reservedHttpHeader} from './http-exchange.mjs';

test('request target encodes ordered query pairs onto an exact path', () => {
  assert.equal(requestTarget('/repos/o/r/issues'), '/repos/o/r/issues');
  assert.equal(requestTarget('/repos/o/r/issues', [['state', 'open'],
    ['per_page', '100'], ['labels', "a b,c'(d)*!"]]),
  '/repos/o/r/issues?state=open&per_page=100&labels=a%20b%2Cc%27%28d%29%2A%21');
  assert.equal(requestTarget('/query?q=SELECT%20Id', []), '/query?q=SELECT%20Id',
    'a provider-built locator keeps its own encoded query');
  for (const [path, query] of [['', []], ['/a?b=c', [['d', 'e']]], ['/a', [['', 'x']]],
    ['/a', [['k', 1]]], ['/a', [['k']]],
    ['/a', Array.from({length: exchangeLimits.maxQueryPairs + 1},
      (_, index) => [`k${index}`, 'v'])],
    ['/a', [['k', 'v'.repeat(exchangeLimits.maxQueryBytes)]]]]) {
    assert.throws(() => requestTarget(path, query),
      /InvalidHttpRequestTarget|InvalidHttpRequestQuery/);
  }
});

test('request headers refuse absent or incomplete validation before disclosing a value', () => {
  const headers = Object.defineProperty([['authorization', '']], 0, {
    get() {assert.fail('read the provider header without admission');},
  });
  assert.throws(() => ownRequestHeaders(headers), {code: 'CredentialHttpAdmissionUnavailable'});
  assert.throws(() => ownRequestHeaders([['accept', 'application/json']], () => ''),
    {code: 'InvalidHttpRequestHeaders'});
  assert.throws(() => ownHttpRequest({method: 'GET', path: '/items', headers}),
    {code: 'CredentialHttpAdmissionUnavailable'});
  for (const name of ['authorization', 'cookie', 'host', 'content-type',
    'content-length', 'transfer-encoding', 'x-forwarded-for',
    'x-cybozu-api-token', 'x-cybozu-authorization']) {
    assert.equal(reservedHttpHeader(name), true);
  }
  assert.equal(reservedHttpHeader('accept'), false);
});

test('binary inspection snapshots only the selected bytes and rejects a disguised extent', () => {
  const body = new Uint8Array([7, 0, 255, 13, 10, 8]);
  const selected = body.subarray(1, 5);
  Object.defineProperty(selected, 'byteLength', {value: 1});
  const observed = inspectHttpBodyBytes(selected);
  assert.equal(observed.length, 4);
  const owned = observed.copy();
  body.fill(0);
  assert.deepEqual([...owned], [0, 255, 13, 10]);
  assert.equal(owned.buffer.byteLength, 4);
  const shape = {method: 'POST', path: '/upload', bodyMediaType: 'application/octet-stream'};
  assert.throws(() => ownHttpByteRequest({...shape, bodyBytes: selected, maxBodyBytes: 3}),
    {code: 'InvalidHttpRequestBody'});
  assert.throws(() => ownHttpByteRequest({...shape, bodyBytes: selected, maxBodyBytes: 4}),
    {code: 'CredentialHttpAdmissionUnavailable'});
  assert.equal(inspectHttpBodyBytes(new Uint8Array()).copy().length, 0);
});

test('binary inspection rejects shared, detached and resized data before publishing a copy', () => {
  const shared = new Uint8Array(new SharedArrayBuffer(1));
  Object.defineProperty(shared, 'buffer', {value: new ArrayBuffer(1)});
  assert.throws(() => inspectHttpBodyBytes(shared), {code: 'InvalidHttpRequestBody'});
  const detached = new Uint8Array(1);
  structuredClone(detached.buffer, {transfer: [detached.buffer]});
  assert.throws(() => inspectHttpBodyBytes(detached).copy(), {code: 'InvalidHttpRequestBody'});
  for (const size of [2, 8]) {
    const backing = new ArrayBuffer(4, {maxByteLength: 8});
    const original = inspectHttpBodyBytes(new Uint8Array(backing));
    backing.resize(size);
    assert.throws(() => original.copy(), {code: 'InvalidHttpRequestBody'});
  }
});

test('response header names are copied before installed validation and then frozen', () => {
  const original = ['link', 'etag'];
  let calls = 0;
  const owned = ownResponseHeaderNames(original, declared => {
    calls++;
    assert.notEqual(declared, original);
    original[0] = 'cookie';
    assert.deepEqual(declared, ['link', 'etag']);
    return true;
  });
  assert.equal(calls, 1);
  assert.ok(Object.isFrozen(owned));
  assert.deepEqual(owned, ['link', 'etag']);
  assert.deepEqual(ownResponseHeaderNames([], () => assert.fail('validated empty declaration')), []);
  assert.throws(() => ownResponseHeaderNames(['link']), {code: 'InvalidHttpResponseHeaderNames'});
  assert.throws(() => ownResponseHeaderNames(['link'], () => false),
    {code: 'InvalidHttpResponseHeaderNames'});
});

test('funded query construction keeps the exact encoded demand and all default refusals', () => {
  const query = [['properties', 'x'.repeat(6000)], ['after', "é/😀!'()*"]];
  const expected = '/objects?properties=' + 'x'.repeat(6000) +
    '&after=%C3%A9%2F%F0%9F%98%80%21%27%28%29%2A';
  const bound = expected.length - '/objects?'.length;
  assert.throws(() => requestTarget('/objects', query), {code:'InvalidHttpRequestQuery'});
  assert.equal(requestTarget('/objects', query, {maxQueryBytes:bound}), expected);
  assert.throws(() => requestTarget('/objects', query, {maxQueryBytes:bound-1}), {code:'InvalidHttpRequestQuery'});
  for (const maxQueryBytes of [0,-1,Infinity,2147483648,1.5]) {
    assert.throws(() => requestTarget('/objects', [], {maxQueryBytes}), {code:'InvalidHttpRequestQuery'});
  }
  assert.throws(() => requestTarget('/objects', Array.from({length:33},()=>['a','b']),
    {maxQueryBytes:10000}), {code:'InvalidHttpRequestQuery'});
  assert.throws(() => requestTarget('/query?original=x', [['a','b']],
    {maxQueryBytes:bound}), {code:'InvalidHttpRequestTarget'});
  assert.throws(() => requestTarget('/path-too-large', [], {maxQueryBytes:2}),
    {code:'InvalidHttpRequestTarget'});
});
