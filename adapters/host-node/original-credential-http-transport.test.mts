import assert from 'node:assert/strict';
import test from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {openHttpsExchangeFixture} from '../site-node/https-exchange-fixture.mjs';
import {bindOriginalUndiciCredentialPort, createOriginalUndiciFetch} from './original-model-http-transport.mjs';

test('the original credential transport sends the exact installed PATCH once', async t => {
  const path = '/services/data/v66.0/sobjects/Test_Record__c/001000000000001';
  const fixture = await openHttpsExchangeFixture(t, {routes: [{
    method: 'PATCH', pathname: path,
    handle: () => ({status: 200, headers: {'retry-after': '2'}, body: '{"saved":true}'}),
  }]});
  const defaults = getCACertificates('default');
  setDefaultCACertificates([...defaults, fixture.ca.toString('utf8')]);
  t.after(() => setDefaultCACertificates(defaults));
  const endpoint = fixture.origin + path;
  const limits = {
    maxBytes: 512, maxChunkBytes: 512, maxChunks: 4,
    maxHeaderBytes: 8192, observedHeaders: ['retry-after'],
  };
  const selected = createOriginalUndiciFetch({
    endpoint, method: 'PATCH', requestLimits: {maxBytes: 64, maxHeaderBytes: 4096, maxHeaders: 16},
    responseLimits: limits,
    physicalAcquisitionLimits: {
      maxPlaintextBytes: 65536, maxBorrowedBackingBytes: 131072, maxReads: 64,
    },
  });
  const expiresAt = 2000000000000;
  let resolved = 0;
  const port = bindOriginalUndiciCredentialPort(selected, limits, new AbortController(),
    async (selection, expires) => {
      assert.equal(selection, fixture.caPath);
      assert.equal(expires, expiresAt);
      resolved++;
      return ['authorization', 'Bearer loopback-only'];
    });
  const body = '{"Name":"After"}';
  const call = await port(endpoint, fixture.caPath, expiresAt, 'PATCH',
    ['content-type'], ['application/json'], body);
  assert.equal(resolved, 1);
  assert.deepEqual(fixture.seen(), []);
  try {
    const response = await call.invoke();
    assert.equal(response.status, 200);
    assert.deepEqual(response.headers.raw('Retry-After'), ['2']);
    const reader = response.body.getReader();
    const chunks: Uint8Array[] = [];
    for (;;) {
      const chunk = await reader.read();
      if (chunk.done) break;
      assert.ok(chunk.value instanceof Uint8Array);
      chunks.push(chunk.value);
    }
    reader.releaseLock();
    assert.equal(Buffer.concat(chunks).toString(), '{"saved":true}');
  } finally {
    assert.equal(await call.cleanup(), true);
  }
  assert.deepEqual(fixture.seen().map(call => [call.method, call.pathname, call.body, call.authorized]),
    [['PATCH', path, body, true]]);
});
