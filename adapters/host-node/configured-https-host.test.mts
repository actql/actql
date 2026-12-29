import assert from 'node:assert/strict';
import {channel} from 'node:diagnostics_channel';
import {once} from 'node:events';
import {createServer} from 'node:http';
import test from 'node:test';
import {bindConfiguredHttpsHost} from './configured-https-host.mjs';
import {loadInstalledNodeHostAbi} from '../../packages/local-node/shared-local-host.mjs';
import {retainInstalledHostInitializationFailure, retainInstalledRuntimeOpening} from './installed-host-cleanup.mjs';

type HostInputs = Parameters<typeof bindConfiguredHttpsHost>[0];
const {host: runtime} = await loadInstalledNodeHostAbi<HostInputs['runtime']>();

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
  let fileSiteInitializations = 0, sdkInstallations = 0;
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
      ...[owner, loadedHostComponentCid, , , , initializeFileSite]:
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
      async installRegisteredSdk(owner) {
        assert.strictEqual(owner, original);
        assert.equal(fileSiteInitializations, 1);
        sdkInstallations++;
      },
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
  assert.equal(sdkInstallations, 1);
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

test('configured HTTPS lends the authenticated account and installed ports to a checkpoint answer', async t => {
  const original = {};
  const account = Uint8Array.of(11);
  const checkpointCid = 'sha256:' + 'b'.repeat(64);
  const items = [{checkpointCid, resolutionWire: '{}', approvalEvidenceWire: ''}];
  const results = [{checkpointCid, status: 'committed', decision: 'approved',
    resolutionCid: 'sha256:' + 'c'.repeat(64)}];
  let returned = 0;
  let answered = 0;
  let calls = 0;
  const stages: Array<{stage: string; began: number; ended: number}> = [];
  const timing = channel('actql:test:checkpoint-answer-timing');
  const recordStage = (message: unknown) => { stages.push(message as typeof stages[number]); };
  timing.subscribe(recordStage);
  t.after(() => { timing.unsubscribe(recordStage); });
  const engine = async () => assert.fail('answering does not start a physical engine in the adapter');
  const ok = <T,>(value: T) => ({$tag: 1 as const, _0: value});
  const abi = {
    clientOpenInstalledConfiguredHttps: () => ok(original),
    clientInstallLocalProjectFiles: () => true,
    clientInstalledConfiguredHttpsScope: () => ok('authenticated-answer'),
    clientInitializeInstalledLocalPorts: async () => ok(true),
    clientBeginConfiguredHttpsRequestBody: async () => ok({_0: {}, _1: false}),
    clientReserveConfiguredHttpsRequestBody: () => ok(undefined),
    clientPrepareConfiguredHttpsRequestBody: () => ok(undefined),
    clientCloseConfiguredHttpsRequestBody() {returned++; return ok(undefined);},
    clientAdmitInstalledConfiguredHttpsPeer: () => ok(undefined),
    async clientInstalledConfiguredHttpsResolve(
      ...[owner, principal, current, submitted, , turn, ports, realization, beginTiming]:
        Parameters<HostInputs['abi']['clientInstalledConfiguredHttpsResolve']>
    ) {
      assert.equal(returned, 1);
      assert.strictEqual(owner, original);
      assert.equal(principal, 'operator');
      assert.strictEqual(current(principal), account);
      assert.deepEqual(submitted, items);
      assert.equal(realization, 'local-file');
      assert.strictEqual(ports.engine, engine);
      assert.equal(typeof ports.site?.abort, 'function');
      assert(ports.decide && !ports.decide.cancelled());
      const tuple = {principal, connection: 'site', resource: 'row', operation: 'read'};
      const subject = {...tuple, boundary: 'acquisition', account_id: 'account', entry_id: 'entry',
        configuration_cid: checkpointCid, subject_cid: checkpointCid, context_cid: checkpointCid};
      assert.equal(ports.decide.invoke({tuple, subject, boundary: 'acquisition', subjectArtifactCid: checkpointCid,
        decisionSubjectCid: checkpointCid, answeringAuthorities: ['reviewer'],
        requiredClaims: ['invocation_scope_approved']}), 'answer');
      ports.site?.abort();
      beginTiming('read')();
      assert.equal(stages.length, 0);
      assert.equal(await turn(), true);
      assert.deepEqual(stages.map(({stage}) => stage), ['read']);
      beginTiming('commit')();
      assert.equal(stages.length, 1);
      answered++;
      return ok(JSON.stringify({results}));
    },
    clientCloseInstalledLocalRuntime: async () => ok(undefined),
  } as unknown as HostInputs['abi'];
  const host = await bindConfiguredHttpsHost({abi, runtime,
    startup: {root: '/configured-runtime', artifact: '{}', state: '/configured-host', operatorHome: '/operator',
      configured: {}, options: {}, filesystem: {}, crypto: {}, openConfiguredHttpsJournal: () => {}},
    ingress: {authenticate: () => 'operator'},
    realization: 'local-file',
    currentAccount: id => id === 'operator' ? account : undefined,
    loadEngine: () => engine,
    decide(view, {signal}) {
      assert.equal(view.tuple.resource, 'row');
      assert.equal(signal.aborted, false);
      calls++;
      return 'answer';
    },
    async prepareModelHttp() {assert.fail('no provider should be called');},
  });
  const server = createServer(host.handler).listen(0, '127.0.0.1');
  t.after(async () => {
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
    await host.close();
  });
  await once(server, 'listening');
  const address = server.address();
  assert(address && typeof address === 'object');
  const connection = {mode: 'remote', owner: 'remote', consentRefs: [], runners: []};
  const response = await fetch(`http://127.0.0.1:${address.port}/actql/client/0.1/resolve`,
    {method: 'POST', body: JSON.stringify({connection, items}), headers: {'content-type': 'application/json'}});
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {results});
  assert.deepEqual({returned, answered, calls}, {returned: 1, answered: 1, calls: 1});
  assert.deepEqual(stages.map(({stage}) => stage), ['read', 'commit']);
  for (const span of stages) {
    assert.deepEqual(Object.keys(span), ['stage', 'began', 'ended']);
    assert.ok(Number.isFinite(span.began) && span.ended >= span.began);
  }
});
