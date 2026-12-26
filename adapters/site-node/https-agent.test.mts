import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {createServer} from 'node:https';
import {once} from 'node:events';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import './https-bundle-retention.test.mjs';
import {remoteSiteFixtureControl as runtime} from './fixtures/remote-site-control.fixture.mjs';
import {startHttpsRemoteSiteAgent} from './https-agent.mjs';
import {
  cancelRemoteDispatch,
  queryRemoteDispatch,
  releaseRemoteDispatch,
  sendRemoteDispatch,
} from
  './fixtures/inbound-remote-dispatch.fixture.mjs';
import {residentHost} from '../../scripts/fixtures/resident-host.mjs';
import {residentCoordinator} from '../../scripts/fixtures/resident-coordinator.mjs';
import {
  certificates,
  remoteDispatch,
  startFixture,
  terminalStatus,
} from './https-agent-harness.fixture.mjs';

const coordinatorCore = residentHost(await import(new URL(
  '../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
  import.meta.url,
).href), runtime.remoteSiteControl);

type AgentOptions = NonNullable<Parameters<typeof startHttpsRemoteSiteAgent>[0]>;
type RemoteRejection = {code?: string; status?: number};
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;

test('remote Site HTTP applies the byte bound before status and decodes only HTTP 200', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-site-reply-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const material = await certificates(root);
  let status = 202;
  let body = Buffer.from([0xff]);
  const server = createServer({
    ca: material.ca, cert: material.siteCertificate, key: material.siteKey,
    requestCert: true, rejectUnauthorized: true, minVersion: 'TLSv1.3',
  }, (request, response) => {
    request.resume();
    response.writeHead(status);
    response.end(body);
  });
  server.listen(0, '127.0.0.1');
  t.after(() => new Promise<void>((resolve, reject) =>
    server.close(error => error ? reject(error) : resolve())));
  await once(server, 'listening');
  const address = server.address();
  assert(address !== null && typeof address === 'object');
  const options = {
    origin: `https://127.0.0.1:${address.port}`,
    ca: material.ca, cert: material.coordinatorCertificate, key: material.coordinatorKey,
    control: runtime.remoteSiteControl, dispatch: remoteDispatch(), maxResponseBytes: 1,
  };
  await assert.rejects(queryRemoteDispatch(options), {code: 'RemoteSiteRejected', status: 202});
  status = 200;
  await assert.rejects(queryRemoteDispatch(options), {code: 'InvalidRemoteSiteResponse'});
  status = 409;
  body = Buffer.from([0xff, 0xff]);
  await assert.rejects(queryRemoteDispatch(options), {code: 'RemoteSiteResponseTooLarge'});
});

test('mTLS subprocess durably reconciles exact dispatch retransmission',
  async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-remote-https-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const fixture = await startFixture(root, material);
    t.after(() => fixture.close());
    const coordinatorRoot = join(root, 'coordinator');
    const receiver = residentCoordinator(coordinatorCore, coordinatorRoot, 'coordinator-a');
    const request = fixture.dispatch();
    const control = runtime.remoteSiteControl;
    const requestCid = control.identity(request);
    receiver.accept(coordinatorCore.admitDispatchJson(control.requestJson(request), requestCid));
    const currentOutput = () => {
      const {durable, record} = receiver.dispatch(requestCid);
      return coordinatorCore.recordStateCodes(record)[6] === '1'
        ? coordinatorCore.acceptedSiteOutput(durable)
        : undefined;
    };
    const options = {
      origin: fixture.origin,
      ca: material.ca,
      cert: material.coordinatorCertificate,
      key: material.coordinatorKey,
      control: {...control, admitResponseJson(body: string, dispatch: unknown, statusReply: boolean) {
        const response = control.admitResponseJson(body, dispatch, statusReply);
        if (control.identity(dispatch) === requestCid) {
          const [, siteKey, generation] = control.journalKey(dispatch);
          receiver.observe({body, binding: {siteKey, siteGeneration: Number(generation)}});
        }
        return response;
      }},
      dispatch: request,
      inputBindingBody: '{}',
    };
    const first = await sendRemoteDispatch(options);
    assert.equal(first.dispatchRequestCid, runtime.remoteSiteControl.identity(request));
    assert.equal(
      currentOutput() !== undefined,
      false,
    );
    const completed = await terminalStatus(
      options,
      queryRemoteDispatch,
    );
    assert.deepEqual(completed.state, [3, 2, 0, 1, 0]);
    assert.equal(completed.revision, 5);
    assert.equal(typeof completed.evidenceWire, 'string');
    assert.equal(typeof completed.measurementWire, 'string');
    assert.equal(
      runtime.remoteSiteControl.evidenceIdentity(completed.evidence),
      completed.evidenceCid,
    );
    assert.equal(
      runtime.remoteSiteControl.managedOutputMeasurementIdentity(
        completed.measurement,
      ),
      completed.measurementCid,
    );
    assert.equal(
      JSON.parse(completed.evidenceWire!).dispatch_request_cid,
      first.dispatchRequestCid,
    );
    assert.equal(
      currentOutput() !== undefined,
      true,
    );
    const retransmitted = await sendRemoteDispatch(options);
    assert.deepEqual(retransmitted.state, completed.state);
    assert.equal(retransmitted.revision, completed.revision);

    const released = await releaseRemoteDispatch(options);
    assert.deepEqual(released.state, [3, 2, 2, 0, 0]);
    assert.equal(released.revision, 7);
    assert.equal(
      currentOutput() !== undefined,
      false,
    );
    const releasedAgain = await releaseRemoteDispatch(options);
    assert.deepEqual(releasedAgain.state, released.state);
    assert.equal(releasedAgain.revision, released.revision);

    await assert.rejects(
      sendRemoteDispatch({
        ...options,
        dispatch: fixture.dispatch('dispatch-a', 'local/2'),
      }),
      error => (error as RemoteRejection).code === 'RemoteSiteRejected' && (error as RemoteRejection).status === 409,
    );
    await assert.rejects(
      sendRemoteDispatch({
        ...options,
        cert: material.foreignCertificate,
        key: material.foreignKey,
      }),
      error => (error as RemoteRejection).code === 'RemoteSiteRejected' && (error as RemoteRejection).status === 404,
    );
    await assert.rejects(
      sendRemoteDispatch({
        ...options,
        dispatch: fixture.dispatch(
          'dispatch-wrong-bundle',
          'local/1',
          {runtimeBundleCid: cid('a'), taskAttempt: 2},
        ),
      }),
      error => (error as RemoteRejection).code === 'RemoteSiteRejected' && (error as RemoteRejection).status === 400,
    );
    const reopened = residentCoordinator(coordinatorCore, coordinatorRoot, 'coordinator-a');
    assert.equal(reopened.dispatchWire(requestCid), receiver.dispatchWire(requestCid));
    const original = reopened.dispatch(requestCid);
    assert.deepEqual(coordinatorCore.recordStateCodes(original.record).slice(3, 8),
      ['3', '2', '2', '0', '0']);
    assert.equal(coordinatorCore.acceptedSiteOutput(original.durable)?.evidenceCid, completed.evidenceCid);
  });

test('exact retransmission bypasses new-work capacity and admission closure',
  async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-remote-retransmit-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const fixture = await startFixture(root, material, {
      delayMs: 10_000,
      maxConcurrentOperations: 1,
    });
    t.after(() => fixture.close());
    const request = fixture.dispatch('dispatch-retransmit');
    const options = {
      origin: fixture.origin,
      ca: material.ca,
      cert: material.coordinatorCertificate,
      key: material.coordinatorKey,
      control: runtime.remoteSiteControl,
      dispatch: request,
      inputBindingBody: '{}',
    };
    await sendRemoteDispatch(options);
    for (let attempt = 0; attempt < 100 && fixture.executionStarts() === 0;
      attempt++) {
      await new Promise(resolve => setTimeout(resolve, 5));
    }
    assert.equal(fixture.executionStarts(), 1);
    assert.equal(await fixture.stopAdmission(), true);

    const replayed = await sendRemoteDispatch(options);
    assert.equal(
      replayed.dispatchRequestCid,
      runtime.remoteSiteControl.identity(request),
    );
    await new Promise(resolve => setTimeout(resolve, 20));
    assert.equal(fixture.executionStarts(), 1);
    await assert.rejects(
      sendRemoteDispatch({
        ...options,
        dispatch: fixture.dispatch(
          'dispatch-new',
          'local/1',
          {taskAttempt: 2},
        ),
      }),
      error => (error as RemoteRejection).code === 'RemoteSiteRejected' && (error as RemoteRejection).status === 503,
    );

    await cancelRemoteDispatch(options);
    const terminal = await terminalStatus(options);
    assert.deepEqual(terminal.state, [5, 0, 2, 0, 0]);
  });

test('authenticated cancellation waits for physical handler exit', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-remote-cancel-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const material = await certificates(root);
  const fixture = await startFixture(root, material, {
    delayMs: 10_000,
    holdCancellationExit: true,
  });
  t.after(async () => {
    await fixture.releaseExecutionStop();
    await fixture.close();
  });
  const request = fixture.dispatch('dispatch-cancel');
  const options = {
    origin: fixture.origin,
    ca: material.ca,
    cert: material.coordinatorCertificate,
    key: material.coordinatorKey,
    control: runtime.remoteSiteControl,
    dispatch: request,
    inputBindingBody: '{}',
  };
  await sendRemoteDispatch(options);
  await fixture.waitForExecutionStarts(1);
  assert.equal(fixture.executionStarts(), 1);
  await assert.rejects(
    cancelRemoteDispatch({
      ...options,
      cert: material.foreignCertificate,
      key: material.foreignKey,
    }),
    error => (error as RemoteRejection).code === 'RemoteSiteRejected' && (error as RemoteRejection).status === 404,
  );
  assert.deepEqual((await queryRemoteDispatch(options)).state, [2, 0, 0, 0, 0]);
  const cancellation = await cancelRemoteDispatch(options);
  assert.equal(
    cancellation.dispatchRequestCid,
    runtime.remoteSiteControl.identity(request),
  );
  await fixture.waitForExecutionStopPending(1);
  assert.deepEqual((await queryRemoteDispatch(options)).state,
    [2, 0, 0, 0, 0]);
  assert.equal(await fixture.releaseExecutionStop(), true);
  const terminal = await terminalStatus(options);
  assert.deepEqual(terminal.state, [5, 0, 2, 0, 0]);
  assert.equal(terminal.evidence, undefined);
});

test('mTLS resend starts a durably accepted but unstarted dispatch once',
  async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-remote-preaccepted-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    const fixture = await startFixture(root, material, {
      preacceptDispatchId: 'dispatch-preaccepted',
    });
    t.after(() => fixture.close());
    const options = {
      origin: fixture.origin,
      ca: material.ca,
      cert: material.coordinatorCertificate,
      key: material.coordinatorKey,
      control: runtime.remoteSiteControl,
      dispatch: fixture.dispatch('dispatch-preaccepted'),
      inputBindingBody: '{}',
    };
    assert.deepEqual((await queryRemoteDispatch(options)).state,
      [0, 0, 0, 0, 0]);
    assert.equal(fixture.executionStarts(), 0);
    const first = await sendRemoteDispatch(options);
    assert.equal(first.dispatchRequestCid,
      runtime.remoteSiteControl.identity(options.dispatch));
    assert.deepEqual((await terminalStatus(options)).state,
      [3, 2, 0, 1, 0]);
    assert.equal(fixture.executionStarts(), 1);
    await sendRemoteDispatch(options);
    assert.equal(fixture.executionStarts(), 1);
  });

test('Agent close retries runtime cleanup without reopening admission',
  async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-remote-close-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    let closes = 0;
    const pending = Object.assign(new Error('cleanup pending'), {
      cleanupPending: true,
    });
    const agent = await startHttpsRemoteSiteAgent({
      key: material.siteKey,
      cert: material.siteCertificate,
      ca: material.ca,
      coordinatorAuthorities: new Map(),
      siteKey: 'site-a',
      siteGeneration: 1,
      journal: {},
      store: {} as AgentOptions['store'],
      control: {
        runtimeStartable: () => false,
        admitPollDispatch() {},
        pollDispatchRequest() {},
        pollDispatchBindingBody() {},
      } as unknown as AgentOptions['control'],
      admitDispatchJson() {},
      dispatchRuntime: {
        supports: () => false,
        start() {},
        cancel() {},
        release() {},
        async close() {
          closes++;
          if (closes === 1) throw pending;
          return true;
        },
      },
    });
    await assert.rejects(agent.close(), error => error === pending);
    assert.equal(closes, 1);
    assert.equal(await agent.close(), true);
    assert.equal(closes, 2);
    assert.equal(await agent.close(), false);
    assert.equal(closes, 2);
  });

test('concurrent Agent close calls share one runtime cleanup attempt',
  async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-remote-close-race-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const material = await certificates(root);
    let finishClose!: () => void;
    let closes = 0;
    const closeGate = new Promise<void>(resolve => { finishClose = resolve; });
    const agent = await startHttpsRemoteSiteAgent({
      key: material.siteKey,
      cert: material.siteCertificate,
      ca: material.ca,
      coordinatorAuthorities: new Map(),
      siteKey: 'site-a',
      siteGeneration: 1,
      journal: {},
      store: {} as AgentOptions['store'],
      control: {
        runtimeStartable: () => false,
        admitPollDispatch() {},
        pollDispatchRequest() {},
        pollDispatchBindingBody() {},
      } as unknown as AgentOptions['control'],
      admitDispatchJson() {},
      dispatchRuntime: {
        supports: () => false,
        start() {},
        cancel() {},
        release() {},
        async close() {
          closes++;
          await closeGate;
          return true;
        },
      },
    });
    const first = agent.close();
    const second = agent.close();
    finishClose();
    assert.deepEqual(await Promise.all([first, second]), [true, true]);
    assert.equal(closes, 1);
    assert.equal(await agent.close(), false);
  });
