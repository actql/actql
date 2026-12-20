import assert from 'node:assert/strict';
import {once} from 'node:events';
import {createServer} from 'node:http';
import test from 'node:test';
import {bindConfiguredHttpsHost} from './configured-https-host.mjs';

type HostInputs = Parameters<typeof bindConfiguredHttpsHost>[0];
const runtime: HostInputs['runtime'] = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);

test('configured HTTPS drains the request and awaits one close before retrying the same Host', async t => {
  const original = {};
  const closeOwners: unknown[] = [];
  const component = "sha256:" + "c".repeat(64);
  const observed: string[] = [];
  const authEntered = Promise.withResolvers<void>();
  const authFinished = Promise.withResolvers<void>();
  const closeEntered = Promise.withResolvers<void>();
  const closeFinished = Promise.withResolvers<void>();
  let confirm = false;
  const abi = {
    clientOpenInstalledConfiguredHttps: () => ({$tag: 1, _0: original}),
    clientAcceptsInstalledConfiguredHttpsPeer() {assert.fail('failed authentication cannot reach authorization');},
    clientBindInstalledHostComponent(owner: unknown, cid: string) {
      assert.strictEqual(owner, original);
      observed.push(cid);
    },
    clientInstalledConfiguredHttpsScope() {
      assert.deepEqual(observed, [component]);
      return {$tag: 1, _0: 'configured-test-scope'};
    },
    clientInitializeInstalledSiteMaterial: async () => ({$tag: 1, _0: false}),
    clientInstallLocalModelHttp(owner: unknown) {
      assert.strictEqual(owner, original);
      return true;
    },
    async clientCloseInstalledLocalRuntime(owner: unknown) {
      assert.strictEqual(owner, original);
      closeOwners.push(owner);
      closeEntered.resolve();
      await closeFinished.promise;
      return confirm ? {$tag: 1, _0: undefined} : {$tag: 0, _0: 'ClientCleanupPending'};
    },
  } as unknown as HostInputs['abi'];
  const host = await bindConfiguredHttpsHost({abi, runtime,
    startup: {root: '/configured-runtime', artifact: '{}', state: '/configured-host', operatorHome: '/operator',
      configured: {}, options: {}, filesystem: {}, crypto: {}, openConfiguredHttpsJournal: () => {},
      componentCid: component},
    ingress: {
      async authenticate() {
        authEntered.resolve();
        await authFinished.promise;
        return undefined;
      },
    },
    currentAccount() {assert.fail('failed authentication cannot observe an Account');},
    realization: 'configured-source',
    duckdb() {assert.fail('shutdown cannot start acquisition');},
    async prepareModelHttp() {assert.fail('shutdown cannot prepare Model transport');},
  });
  const server = createServer(host.handler).listen(0, '127.0.0.1');
  t.after(() => {
    authFinished.resolve();
    closeFinished.resolve();
    server.closeAllConnections();
    return new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
  });
  await once(server, 'listening');
  const address = server.address();
  assert(address && typeof address === 'object');
  const url = `http://127.0.0.1:${address.port}/actql/client/0.1/connect`;
  const send = () => fetch(url, {method: 'POST', body: '{}', headers: {'content-type': 'application/json'}});
  const handling = send();
  await authEntered.promise;
  const first = host.close();
  const second = host.close();
  const failed = Promise.all([assert.rejects(first, {code: 'ClientCleanupPending'}),
    assert.rejects(second, {code: 'ClientCleanupPending'})]);
  assert.deepEqual(closeOwners, []);
  const late = await send();
  assert.equal(late.status, 503);
  assert.deepEqual(await late.json(), {code: 'ClientHostClosing'});
  authFinished.resolve();
  const unauthenticated = await handling;
  assert.equal(unauthenticated.status, 403);
  assert.deepEqual(await unauthenticated.json(), {code: 'ClientAuthenticationDenied'});
  await closeEntered.promise;
  closeFinished.resolve();
  await failed;
  assert.deepEqual(closeOwners, [original]);
  confirm = true;
  assert.deepEqual(await host.close(), {pending: false});
  assert.deepEqual(closeOwners, [original, original]);
});
