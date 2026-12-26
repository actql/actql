import assert from 'node:assert/strict';
import test from 'node:test';
import {bindInstalledCreateHttp} from '../../../host-node/installed-effect-http-transport.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';

test('the adopted Kintone DELETE presents the API token and the original conditional body once', async t => {
  const path = '/k/guest/5/v1/records.json';
  const body = '{"app":"12","ids":["9007199254740993"],"revisions":["9007199254740994"]}';
  const server = await openHttpsExchangeFixture(t, {
    credential: {name: 'x-cybozu-api-token', value: 'fixture-token'},
    routes: [{method: 'POST', pathname: path, handle: request => {
      assert.equal(request.headers['x-http-method-override'], 'DELETE');
      assert.equal(request.body, body);
      return {status: 200, body: {}};
    }}],
  });
  const {prepareAdoptedCreateHttp} = bindInstalledCreateHttp(new AbortController().signal, () => 'fixture-token');
  const transport = await prepareAdoptedCreateHttp({
    origin: server.origin, ca: server.ca, path, url: server.origin + path,
    credential_environment: 'ACTQL_KINTONE_FIXTURE_TOKEN',
    authentication_name: 'x-cybozu-api-token', authentication_prefix: '',
    max_secret_bytes: 128, max_response_bytes: 4096, max_request_bytes: 4096,
    principal: 'operator', connector_registration: 'kintone', namespace_id: 'example',
    environment: 'test', site_key: 'kintone-site', site_generation: 1,
    operation: 'kintone:records:delete', grant_cid: 'sha256:' + 'e'.repeat(64),
    expires_at_milliseconds: Date.now() + 60_000, verb: 'POST',
    headers: [{name: 'accept', value: 'application/json'}, {name: 'x-http-method-override', value: 'DELETE'}],
    response_headers: [], names: ['accept', 'x-http-method-override', 'content-type'],
    values: ['application/json', 'DELETE', 'application/json'], body,
  });
  t.after(() => transport.cleanup());
  assert.deepEqual(server.seen(), []);
  assert.equal((await transport.invoke()).status, 200);
  assert.throws(() => transport.invoke(), {code: 'InstalledEffectTransportUnavailable'});
  assert.equal(await transport.cleanup(), true);
  assert.deepEqual(server.seen().map(request => request.credentialHeaderNames), [['x-cybozu-api-token']]);
});
