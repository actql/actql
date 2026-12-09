import assert from 'node:assert/strict';
import test from 'node:test';
import {installNodeClientRequestLookup} from './client-request-lookup.mjs';

const authorityScopeCid = `sha256:${'a'.repeat(64)}`;
const ref = {namespaceId: 'namespace-a', authorityScopeCid,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`};
const control = await import(process.env.ACTQL_TEST_COMMON_RUNTIME ?? new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href);
const request = {principalId: 'principal-a', requestId: 'saved-request',
  connection: {mode: 'local', owner: 'local'}};

type Installation = Parameters<typeof installNodeClientRequestLookup<typeof control, typeof request.connection>>[0];

test('request lookup uses the authorized scope and projects retained Run',
  async () => {
    const selected = {namespaceId: 'namespace-a', authorityScopeCid};
    const observed: unknown[] = [];
    const lookup = installNodeClientRequestLookup({control,
      authorizedScope: async () => selected,
      journal: {lookup(key) {
        observed.push(key);
        return {ref, durability: 'durable',
          lookupExpiresAt: '2099-01-01T00:00:00.000Z'};
      }},
    });
    assert.deepEqual(await lookup(request), {kind: 'found',
      requestId: 'saved-request', ref, durability: 'durable',
      lookupExpiresAt: '2099-01-01T00:00:00.000Z'});
    assert.deepEqual(observed, [{namespaceId: 'namespace-a',
      authorityScopeCid, requestId: 'saved-request'}]);
  });

test('request lookup separates absent, unavailable, and denied', async () => {
  const selected = {namespaceId: 'namespace-a', authorityScopeCid};
  const install = (journal: Installation['journal'], authorizedScope: Installation['authorizedScope'] = () => selected) =>
    installNodeClientRequestLookup({journal, control, authorizedScope});
  assert.deepEqual(await install({lookup: () => undefined})(request),
    {kind: 'not_found'});
  assert.deepEqual(await install({lookup() { throw new Error('store down'); }})
    (request), {kind: 'unknown', reason: 'request_store_unavailable'});
  await assert.rejects(install({lookup() {
    assert.fail('denied lookup reached the journal');
  }}, () => undefined)(request), /ClientRequestLookupDenied/u);
});


test('request lookup refuses invalid input before authorization and invalid scope before Journal', async () => {
  let authorizations = 0, reads = 0;
  let scope = {namespaceId: 'namespace-a', authorityScopeCid};
  const lookup = installNodeClientRequestLookup({control, authorizedScope() {
    authorizations++;
    return scope;
  }, journal: {lookup() {reads++; return undefined;}}});
  for (const requestId of ['', 'nul\u0000', 'del\u007f', '😀'.repeat(129)]) {
    await assert.rejects(lookup({...request, requestId}), /InvalidClientRequestLookup/u);
  }
  assert.equal(authorizations, 0);
  assert.equal(reads, 0);
  assert.deepEqual(await lookup({...request, requestId: '😀'.repeat(128)}), {kind: 'not_found'});
  assert.equal(authorizations, 1);
  assert.equal(reads, 1);
  for (const invalid of [{namespaceId: 'control\u001f', authorityScopeCid},
    {namespaceId: 'namespace-a', authorityScopeCid: authorityScopeCid.toUpperCase()}]) {
    scope = invalid;
    await assert.rejects(lookup(request), {code: 'ClientRequestLookupDenied'});
  }
  assert.equal(authorizations, 3);
  assert.equal(reads, 1);
});
