import assert from 'node:assert/strict';
import {once} from 'node:events';
import {createServer} from 'node:http';
import test from 'node:test';
import {bindConfiguredHttpsHost} from './configured-https-host.mjs';
import {retainInstalledHostInitializationFailure, retainInstalledRuntimeOpening} from './installed-host-cleanup.mjs';

type HostInputs = Parameters<typeof bindConfiguredHttpsHost>[0];
const runtime: HostInputs['runtime'] = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);

test('a partial Runtime opening returns the same owner until close acknowledges', async () => {
  const original = {};
  const refused = {reason: 'opening refused'};
  const pending = {reason: 'return pending'};
  const returned: object[] = [];
  let confirmed = false;
  const opening = retainInstalledRuntimeOpening({$tag: 0, _0: {
    $tag: 1, _0: original, _1: {code: 'LocalHostOpeningUnavailable', cause: refused}, _2: pending,
  }}, async owner => {
    returned.push(owner);
    return confirmed ? {$tag: 1, _0: undefined} : {$tag: 0, _0: pending};
  }, (code, cause) => Object.assign(new Error(code, {cause}), {code}));
  type InitializationFailure = Awaited<ReturnType<
    typeof import('./installed-host-cleanup.mjs').retainInstalledHostInitializationFailure>>;
  const failure = await opening.then(
    () => assert.fail('An unreturned Runtime cannot complete opening'),
    (error: unknown) => error as InitializationFailure);
  assert.equal(failure.code, 'InstalledHostInitializationFailed');
  assert.deepEqual(failure.primaryFailure, Object.assign(new Error('LocalHostOpeningUnavailable', {cause: refused}),
    {code: 'LocalHostOpeningUnavailable'}));
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.deepEqual(returned, [original]);
  confirmed = true;
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.deepEqual(returned, [original, original]);
});

test('configured HTTPS drains the request and awaits one close before retrying the same Host', async t => {
  const original = {};
  const closeOwners: unknown[] = [];
  const component = "sha256:" + "c".repeat(64);
  const authEntered = Promise.withResolvers<void>();
  const authFinished = Promise.withResolvers<void>();
  const closeEntered = Promise.withResolvers<void>();
  const closeFinished = Promise.withResolvers<void>();
  let confirm = false;
  let fileSiteInitializations = 0;
  const openBundleJournal = () => assert.fail('no File Site was selected');
  const abi = {
    clientOpenInstalledConfiguredHttps: () => ({$tag: 1, _0: original}),
    clientInstallLocalProjectFiles(owner: unknown) {
      assert.strictEqual(owner, original);
      return true;
    },
    clientAdmitInstalledConfiguredHttpsPeer() {assert.fail('failed authentication cannot reach authorization');},
    clientInstalledConfiguredHttpsScope: () => ({$tag: 1, _0: 'configured-test-scope'}),
    async clientInitializeInstalledLocalPorts(
      ...[owner, loadedHostComponentCid, , , , , , , , initializeFileSite]:
        Parameters<HostInputs['abi']['clientInitializeInstalledLocalPorts']>
    ) {
      assert.strictEqual(owner, original);
      assert.equal(loadedHostComponentCid, component);
      assert.equal(await initializeFileSite(), true);
      return {$tag: 1, _0: false};
    },
    async clientInitializeInstalledFileSite(
      ...args: Parameters<HostInputs['abi']['clientInitializeInstalledFileSite']>
    ) {
      const [owner, , , , openJournal] = args;
      assert.strictEqual(owner, original);
      assert.strictEqual(openJournal, openBundleJournal);
      fileSiteInitializations++;
      return {$tag: 1, _0: false};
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
      fileSite: {componentCid: component, openBundleJournal}},
    ingress: {
      async authenticate() {
        authEntered.resolve();
        await authFinished.promise;
        return undefined;
      },
    },
    currentAccount() {assert.fail('failed authentication cannot observe an Account');},
    realization: 'configured-source',
    loadEngine() {assert.fail('shutdown cannot load a physical engine');},
    async prepareModelHttp() {assert.fail('shutdown cannot prepare Model transport');},
  });
  assert.equal(fileSiteInitializations, 1);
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

test('nested initialization exposes the primary failure and retains both cleanup owners', async () => {
  const primary = new Error('SourceInitializationFailed');
  let returned = false;
  const calls: string[] = [];
  const inner = await retainInstalledHostInitializationFailure(primary, {
    sourceProfile: {close() {
      calls.push('source');
      if (!returned) throw new Error('SourceClosePending');
    }},
  });
  const outer = await retainInstalledHostInitializationFailure(inner, {
    journal: {close() {calls.push('journal');}},
  });
  assert.equal(outer.cause, primary);
  assert.equal(outer.primaryFailure, primary);
  assert.equal(outer.cleanupPending, true);
  assert.deepEqual(calls, ['source', 'source']);
  returned = true;
  assert.equal((await outer.cleanupHandle.retry()).pending, false);
  assert.deepEqual(calls, ['source', 'source', 'source', 'journal']);
});
