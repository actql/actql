import assert from 'node:assert/strict';
import {mkdir, mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test, {type TestContext} from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import * as moon from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {openSqliteCoordinatorDispatchJournal} from
  './sqlite-coordinator-journal.mjs';
import {createRemoteSiteCoordinator} from './remote-site-coordinator.mjs';
import {ExecutionAuthorizationError} from
  '../host-common/authorization-gate.mjs';
import {
  FIXTURE_CONTEXT,
  accountEntry,
  allowAllAuthorization,
  fixtureAuthorization,
  sqliteDeferral,
} from './authorization-fixture.mjs';

type CoordinatorOptions = NonNullable<Parameters<typeof createRemoteSiteCoordinator>[0]>;
type Coordinator = ReturnType<typeof createRemoteSiteCoordinator>;
type CoordinatorRequest = Parameters<Coordinator['dispatch']>[0];
type Gate = Awaited<ReturnType<typeof fixtureAuthorization>>;
type AuthorizationMethods = Pick<Gate, 'authorize' | 'resume'>;
type Decision = Awaited<ReturnType<Gate['authorize']>>;
type AuthorizationFailure = Error & {code: string; authorization: Decision};
type AccountEntries = Parameters<typeof fixtureAuthorization>[0];
type GateDecide = NonNullable<NonNullable<Parameters<typeof fixtureAuthorization>[1]>['decide']>;
type Decide = (view: Parameters<GateDecide>[0]) => ReturnType<GateDecide>;
type Output = Awaited<ReturnType<NonNullable<CoordinatorOptions['output']>>>;
type StoreOutput = Awaited<ReturnType<NonNullable<CoordinatorOptions['receiveStoreOutput']>>>;

const authorization = await allowAllAuthorization();

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const runtime = runtimeCore(moon);
const control = runtime.remoteSiteControl;
const transferControl = runtime.remoteTransferControl;
const scratch = fileURLToPath(new URL('../../../actql-test-runs/', import.meta.url));
const request = (dispatchId: string, {connectorRegistration = 'local', inputBindingCid = cid('1')} = {}) =>
  control.prepare({
  coordinatorAuthority: 'coordinator-a',
  runDefinitionCid: cid('0'),
  taskKey: 'task-a',
  taskAttempt: 1,
  dispatchId,
  siteKey: 'site-a',
  siteGeneration: 1,
  runtimeBundleCid: cid('a'),
  connectorRegistration,
  connectorRevision: 'local/1',
  strategyRevision: 'strategy/1',
  inputBindingCid,
  obligationsCid: cid('2'),
  budgetCid: cid('3'),
  evidenceIssuerCapabilityCid: cid('b'),
  grantCid: cid('4'),
});

const recoveryContext = () => ({coordinatorAuthority: 'coordinator-a',
  siteKey: 'site-a', siteGeneration: 1, authorizationCurrent: true,
  cancellationRequested: false});
const accepted = () => ({revision: 0, state: [0, 0, 0, 0, 0]});
const deliveryRequest = (id: string) => {
  const dispatch = request(id, {inputBindingCid: control.inputBindingIdentity(
    control.prepareInputBinding('{}'))});
  return {dispatch, inputBindingBody: '{}', dispatchEnvelope:
    control.pollJson(dispatch, control.prepareInputBinding('{}'))};
};

test('R2 recreates Coordinator and redelivers only the saved envelope after Accepted query', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-redelivery-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const value = deliveryRequest('r2-reconstruct');
  let store = openSqliteCoordinatorDispatchJournal(root, {coordinatorAuthority: 'coordinator-a'});
  let sends = 0;
  const configuration = (): CoordinatorOptions => ({authorization, control, store,
    journal: control.createCoordinatorJournal('coordinator-a'),
    currentDispatchContext: recoveryContext,
    query: async () => accepted(),
    send: async sent => {
      assert.equal(sent.dispatchEnvelope, value.dispatchEnvelope);
      assert.equal(store.deliveryEnvelope(sent.dispatch, control), value.dispatchEnvelope);
      sends++;
      if (sends === 1) throw Object.assign(new Error('ACK_LOST'), {code: 'ACK_LOST'});
      return accepted();
    }});
  let coordinator = createRemoteSiteCoordinator(configuration());
  await assert.rejects(coordinator.dispatch(value), {code: 'ACK_LOST'});
  store.close();
  store = openSqliteCoordinatorDispatchJournal(root, {coordinatorAuthority: 'coordinator-a'});
  t.after(() => store.close());
  coordinator = createRemoteSiteCoordinator(configuration());
  const result = await coordinator.recoverDispatch({dispatch: value.dispatch});
  assert.equal(result.action, 'redelivered');
  assert.equal(sends, 2);
  const state = store.inspectState(value.dispatch, control);
  // An exact Accepted ACK/replay grants no new revision or start permission.
  const repeated = await coordinator.dispatch({dispatch: value.dispatch});
  assert.deepEqual(repeated.state, [0, 0, 0, 0, 0]);
  assert.deepEqual(store.inspectState(value.dispatch, control), state);
  assert.equal(sends, 3);
});

for (const applied of [false, true]) {
  test(`R2 failed/unknown first material save sends nothing (COMMIT applied=${applied})`, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'coordinator-save-no-send-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const store = openSqliteCoordinatorDispatchJournal(root, {coordinatorAuthority: 'coordinator-a'});
    t.after(() => store.close());
    let sends = 0;
    const coordinator = createRemoteSiteCoordinator({authorization, control, store,
      journal: control.createCoordinatorJournal('coordinator-a'),
      currentDispatchContext: recoveryContext, send: async () => { sends++; return accepted(); }});
    const exec = DatabaseSync.prototype.exec;
    DatabaseSync.prototype.exec = function(sql) {
      if (sql === 'COMMIT') {
        if (applied) exec.call(this, sql);
        throw new Error('MATERIAL_SAVE_RESPONSE_LOST');
      }
      return exec.call(this, sql);
    };
    try {
      await assert.rejects(coordinator.dispatch(deliveryRequest(`r2-save-${applied}`)),
        {code: 'CoordinatorJournalCommitOutcomeUnknown'});
      assert.equal(sends, 0);
    } finally { DatabaseSync.prototype.exec = exec; }
  });
}

test('R2 uses typed not-seen only; timeout and started history never authorize a send', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-not-seen-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const store = openSqliteCoordinatorDispatchJournal(root, {coordinatorAuthority: 'coordinator-a'});
  t.after(() => store.close());
  const value = deliveryRequest('r2-not-seen');
  let sends = 0;
  let mode = 'timeout';
  const coordinator = createRemoteSiteCoordinator({authorization, control, store,
    journal: control.createCoordinatorJournal('coordinator-a'), currentDispatchContext: recoveryContext,
    send: async () => { sends++; throw Object.assign(new Error('ACK_LOST'), {code: 'ACK_LOST'}); },
    query: async () => {
      if (mode === 'timeout') throw Object.assign(new Error('TIMEOUT'), {code: 'TIMEOUT'});
      if (mode === 'not-seen') throw Object.assign(new Error('RemoteDispatchNotSeen'),
        {code: 'RemoteDispatchNotSeen', notSeenBody: control.pollNotSeenJson(value.dispatch)});
      return mode === 'running' ? {revision: 2, state: [2, 0, 0, 0, 0]} : accepted();
    }});
  await assert.rejects(coordinator.dispatch(value), {code: 'ACK_LOST'});
  await assert.rejects(coordinator.recoverDispatch(value), {code: 'TIMEOUT'});
  assert.equal(sends, 1);
  mode = 'not-seen';
  await assert.rejects(coordinator.recoverDispatch(value), {code: 'ACK_LOST'});
  assert.equal(sends, 2);
  mode = 'running';
  assert.equal((await coordinator.recoverDispatch(value)).action, 'reconciled');
  const running = store.inspectState(value.dispatch, control);
  mode = 'accepted';
  // This observation was not received earlier, so it is stale, not a replay.
  await assert.rejects(coordinator.recoverDispatch(value));
  assert.deepEqual(store.inspectState(value.dispatch, control), running);
  assert.equal(sends, 2);
  mode = 'not-seen';
  await assert.rejects(coordinator.recoverDispatch(value), {code: 'RemoteDispatchRedeliveryDenied'});
  assert.equal(sends, 2);
});

for (const change of ['expiry', 'cancel', 'generation', 'authorization']) {
  test(`R2 rechecks current ${change} after the query await`, async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'coordinator-current-context-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const store = openSqliteCoordinatorDispatchJournal(root, {coordinatorAuthority: 'coordinator-a'});
    t.after(() => store.close());
    const context = recoveryContext();
    let sends = 0;
    const coordinator = createRemoteSiteCoordinator({authorization, control, store,
      journal: control.createCoordinatorJournal('coordinator-a'), currentDispatchContext: () => context,
      send: async () => { sends++; return accepted(); }, query: async () => {
        if (change === 'cancel') context.cancellationRequested = true;
        else if (change === 'generation') context.siteGeneration++;
        else context.authorizationCurrent = false;
        return accepted();
      }});
    const value = deliveryRequest(`r2-current-${change}`);
    await coordinator.dispatch(value);
    await assert.rejects(coordinator.recoverDispatch(value));
    assert.equal(sends, 1);
  });
}

test('R2 legacy materials missing refuses redelivery, not normal query or release', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-legacy-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const store = openSqliteCoordinatorDispatchJournal(root, {coordinatorAuthority: 'coordinator-a'});
  t.after(() => store.close());
  const value = deliveryRequest('r2-legacy');
  store.accept(control.prepareCoordinatorIntent(control.createCoordinatorJournal('coordinator-a'), value.dispatch),
    value.dispatch, control);
  let sends = 0;
  const coordinator = createRemoteSiteCoordinator({authorization, control, store,
    journal: control.createCoordinatorJournal('coordinator-a'), currentDispatchContext: recoveryContext,
    send: async () => { sends++; return accepted(); }, query: async () => accepted(),
    release: async () => ({revision: 3, state: [4, 0, 2, 0, 0]})});
  await assert.rejects(coordinator.recoverDispatch(value), {code: 'RemoteDispatchDeliveryMaterialsMissing'});
  await coordinator.query(value);
  await coordinator.release(value);
  assert.equal(store.inspectState(value.dispatch, control)![5], 2);
  assert.equal(sends, 0);
});

test('R2 original Run association and current admission refuse before material persistence', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-original-run-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const store = openSqliteCoordinatorDispatchJournal(root, {coordinatorAuthority: 'coordinator-a'});
  t.after(() => store.close());
  let sends = 0;
  let valid = false;
  const value = deliveryRequest('r2-original-run');
  const failure = Object.assign(new Error('OriginalRunBindingDenied'), {code: 'OriginalRunBindingDenied'});
  const coordinator = createRemoteSiteCoordinator({authorization, control, store,
    journal: control.createCoordinatorJournal('coordinator-a'),
    currentDispatchContext: (dispatch, body) => {
      assert.equal(control.identity(dispatch), control.identity(value.dispatch));
      assert.equal(body, value.dispatchEnvelope);
      if (!valid) throw failure;
      return {...recoveryContext(), authorizationCurrent: false};
    }, send: async () => { sends++; return accepted(); }});
  await assert.rejects(coordinator.dispatch(value), error => error === failure);
  assert.equal(store.contains(value.dispatch, control), false);
  valid = true;
  await assert.rejects(coordinator.dispatch(value), {code: 'RemoteDispatchRedeliveryDenied'});
  assert.equal(store.contains(value.dispatch, control), false);
  assert.equal(sends, 0);
});

type OutputOverrides = Partial<Parameters<typeof control.prepareOutputIntent>[1]> &
  {sourceSite?: string; sourceSiteGeneration?: number; materialGeneration?: string};

function outputFixture(dispatch: unknown, route: 'direct' | 'store' = 'direct', overrides: OutputOverrides = {}) {
  const {
    sourceSite = 'site-a',
    sourceSiteGeneration = 1,
    materialGeneration = cid('e'),
    ...configurationOverrides
  } = overrides;
  const configuration = {
    storeAuthorityCid: cid('5'),
    publicationAttemptCid: cid('6'),
    resultDefinitionCid: cid('7'),
    orderingEvidenceCid: cid('8'),
    coordinatorAuthority: 'coordinator-a',
    transferAttemptId: 'transfer-coordinator-output',
    transferRoute: route,
    destinationSite: 'site-b',
    destinationSiteGeneration: 2,
    transferMaxBytes: 1024n,
    transferExpiresAtMilliseconds: 2_000_000_000_000n,
    sourceGrantCid: cid('9'),
    destinationGrantCid: cid('c'),
    routeCapabilityCid: cid('d'),
    transferOrigin: 'https://transfer.example.invalid/output',
    ...configurationOverrides,
  };
  const intent = control.prepareOutputIntent(dispatch, configuration);
  const manifest = {
    version: 'actql-managed-physical-manifest/0.1',
    schemaContractCid: cid('1'),
    viewContractCid: cid('2'),
    codecContractCid: cid('3'),
    rowCount: 2,
    chunks: [{cid: cid('a'), byteLength: 12n, rowCount: 2}],
  };
  const payloadRequest = control.preparePublicationPayload({
    storeAuthorityCid: configuration.storeAuthorityCid,
    publicationAttemptCid: configuration.publicationAttemptCid,
    materialGenerationCid: materialGeneration,
    resultDefinitionCid: configuration.resultDefinitionCid,
    logicalRelationCid: manifest.viewContractCid,
    resultSchemaCid: manifest.schemaContractCid,
    orderingEvidenceCid: configuration.orderingEvidenceCid,
    durableCodecCid: manifest.codecContractCid,
    maxBytes: 12n,
    rowCount: 2n,
  });
  const transferRequest = transferControl.prepare({
    coordinatorAuthority: 'coordinator-a',
    transferAttemptId: configuration.transferAttemptId,
    route,
    sourceSite,
    sourceSiteGeneration,
    destinationSite: configuration.destinationSite,
    destinationSiteGeneration: configuration.destinationSiteGeneration,
    sourceMaterialGeneration: materialGeneration,
    physicalManifest: manifest,
    limits: {
      maxChunks: 4,
      maxManifestBytes: 4096,
      maxReferencedBytes: 12n,
    },
    capacityBytes: configuration.transferMaxBytes,
    expiresAtMilliseconds: configuration.transferExpiresAtMilliseconds,
    sourceGrantCid: configuration.sourceGrantCid,
    destinationGrantCid: configuration.destinationGrantCid,
    routeCapabilityCid: configuration.routeCapabilityCid,
  });
  let transferRecord = transferControl.open(transferRequest);
  transferRecord = transferControl.commitTransition(
    transferControl.prepareStart(transferRecord),
    true,
  );
  transferRecord = transferControl.commitTransition(
    transferControl.prepareSourceSettled(
      transferRecord,
      true,
      route === 'store',
    ),
    true,
  );
  transferRecord = transferControl.commitTransition(
    transferControl.prepareDestinationCommit(transferRecord),
    true,
  );
  const output = control.admitPollOutput(
    control.pollOutputJson(dispatch, intent),
  );
  const result = control.prepareOutputResult(
    output,
    payloadRequest,
    cid('f'),
    transferRecord,
  );
  return Object.freeze({
    intent,
    payloadRequest,
    transferRequest,
    transferRecord,
    result,
  });
}

test('Coordinator makes exact intent durable before transport starts',
  async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-coordinator-client-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const store = openSqliteCoordinatorDispatchJournal(root, {
      coordinatorAuthority: 'coordinator-a',
    });
    t.after(() => store.close());
    const dispatch = request('dispatch-a');
    const calls: string[] = [];
    const coordinator = createRemoteSiteCoordinator({
      authorization,
      control,
      journal: control.createCoordinatorJournal('coordinator-a'),
      store,
      send: async options => {
        assert.equal(store.contains(options.dispatch, control), true);
        calls.push('send');
        throw Object.assign(new Error('ResponseLost'), {code: 'ResponseLost'});
      },
      query: async () => {
        calls.push('query');
        return Object.freeze({revision: 0, state: [0, 0, 0, 0, 0]});
      },
      cancel: async () => {
        calls.push('cancel');
        return Object.freeze({revision: 0, state: [0, 0, 0, 0, 0]});
      },
    });
    await assert.rejects(
      coordinator.dispatch({dispatch}),
      {code: 'ResponseLost'},
    );
    assert.equal(store.contains(dispatch, control), true);
    assert.deepEqual(store.inspectState(dispatch, control), [
      1, 1, -1, -1, -1, -1, false, false, '', '', '',
    ]);
    await assert.rejects(
      coordinator.dispatch({dispatch: request('dispatch-b')}),
      {code: 'MoonBitHostFailure'},
    );
    assert.deepEqual(calls, ['send']);
    await coordinator.query({dispatch});
    await coordinator.cancel({dispatch});
    assert.deepEqual(calls, ['send', 'query', 'cancel']);
    assert.deepEqual(store.inspectState(dispatch, control), [
      2, 2, 0, 0, 0, 0, false, false, '', '', '',
    ]);
    assert.equal(
      coordinator.completionEvidenceAvailable({dispatch}),
      false,
    );
    store.close();
    const reopenedStore = openSqliteCoordinatorDispatchJournal(root, {
      coordinatorAuthority: 'coordinator-a',
    });
    t.after(() => reopenedStore.close());
    const reopened = createRemoteSiteCoordinator({
      authorization,
      control,
      journal: control.createCoordinatorJournal('coordinator-a'),
      store: reopenedStore,
      send: (async () => {}) as unknown as NonNullable<CoordinatorOptions['send']>,
      query: (async () => {}) as unknown as NonNullable<CoordinatorOptions['query']>,
      cancel: (async () => {}) as unknown as NonNullable<CoordinatorOptions['cancel']>,
    });
    assert.equal(reopened.recovered.length, 1);
    assert.deepEqual(reopenedStore.inspectState(dispatch, control), [
      2, 2, 0, 0, 0, 0, false, false, '', '', '',
    ]);
    assert.equal(
      reopened.completionEvidenceAvailable({dispatch}),
      false,
    );
  });

test('Coordinator never queries an intent absent from its durable journal',
  async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-coordinator-missing-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const store = openSqliteCoordinatorDispatchJournal(root, {
      coordinatorAuthority: 'coordinator-a',
    });
    t.after(() => store.close());
    let called = false;
    const coordinator = createRemoteSiteCoordinator({
      authorization,
      control,
      journal: control.createCoordinatorJournal('coordinator-a'),
      store,
      send: (async () => {}) as unknown as NonNullable<CoordinatorOptions['send']>,
      query: (async () => { called = true; }) as unknown as NonNullable<CoordinatorOptions['query']>,
      cancel: (async () => { called = true; }) as unknown as NonNullable<CoordinatorOptions['cancel']>,
    });
    await assert.rejects(
      async () => coordinator.query({dispatch: request('dispatch-a')}),
      {code: 'RemoteDispatchIntentMissing'},
    );
    assert.equal(called, false);
  });

test('Site status cannot replace evidence or rewrite one Site revision',
  async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-coordinator-status-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const store = openSqliteCoordinatorDispatchJournal(root, {
      coordinatorAuthority: 'coordinator-a',
    });
    t.after(() => store.close());
    const dispatch = request('dispatch-status');
    const coordinator = createRemoteSiteCoordinator({
      authorization,
      control,
      journal: control.createCoordinatorJournal('coordinator-a'),
      store,
      send: async () => Object.freeze({
        revision: 7,
        state: [3, 2, 0, 1, 0],
      }),
      query: async () => Object.freeze({
        revision: 7,
        state: [5, 0, 2, 0, 0],
      }),
      cancel: (async () => {}) as unknown as NonNullable<CoordinatorOptions['cancel']>,
    });
    await coordinator.dispatch({dispatch});
    assert.equal(
      coordinator.completionEvidenceAvailable({dispatch}),
      false,
    );
    assert.deepEqual(store.inspectState(dispatch, control), [
      1, 2, 7, 3, 2, 0, true, false, '', '', '',
    ]);
    await assert.rejects(
      coordinator.query({dispatch}),
      {code: 'MoonBitHostFailure'},
    );
    assert.deepEqual(store.inspectState(dispatch, control), [
      1, 2, 7, 3, 2, 0, true, false, '', '', '',
    ]);
  });

test('Coordinator retries one durable unknown output after restart', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-output-unknown-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const dispatch = request('dispatch-output-unknown');
  const fixture = outputFixture(dispatch);
  const firstStore = openSqliteCoordinatorDispatchJournal(root, {
    coordinatorAuthority: 'coordinator-a',
  });
  const first = createRemoteSiteCoordinator({
    authorization,
    control,
    transferControl,
    journal: control.createCoordinatorJournal('coordinator-a'),
    store: firstStore,
    send: async () => Object.freeze({
      revision: 0,
      state: [0, 0, 0, 0, 0],
    }),
    output: async () => {
      throw Object.assign(new Error('OutputResponseLost'), {
        code: 'OutputResponseLost',
      });
    },
  });
  await first.dispatch({dispatch});
  await assert.rejects(
    first.output({dispatch, ...fixture}),
    {code: 'OutputResponseLost'},
  );
  firstStore.close();

  const reopenedStore = openSqliteCoordinatorDispatchJournal(root, {
    coordinatorAuthority: 'coordinator-a',
  });
  t.after(() => reopenedStore.close());
  let retries = 0;
  const reopened = createRemoteSiteCoordinator({
    authorization,
    control,
    transferControl,
    journal: control.createCoordinatorJournal('coordinator-a'),
    store: reopenedStore,
    output: async () => {
      retries++;
      return Object.freeze({result: fixture.result});
    },
  });
  assert.equal(reopened.recoveredOutputs.length, 1);
  assert.deepEqual(
    control.coordinatorOutputRecordStatus(
      reopened.recoveredOutputs[0].record,
    ),
    ['1', '1', ''],
  );
  const completed = await reopened.output({dispatch, ...fixture});
  assert.equal(completed.resultCid, control.outputResultIdentity(fixture.result));
  assert.equal(retries, 1);
  const replayed = await reopened.output({dispatch, ...fixture});
  assert.deepEqual(replayed, completed);
  assert.equal(retries, 1);
});

test('output planning failure creates no durable output operation', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-output-plan-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const dispatch = request('dispatch-output-plan-failure');
  const fixture = outputFixture(dispatch);
  const store = openSqliteCoordinatorDispatchJournal(root, {
    coordinatorAuthority: 'coordinator-a',
  });
  t.after(() => store.close());
  let physicalOutputStarted = false;
  const coordinator = createRemoteSiteCoordinator({
    authorization,
    control,
    transferControl,
    journal: control.createCoordinatorJournal('coordinator-a'),
    store,
    send: async () => Object.freeze({
      revision: 0,
      state: [0, 0, 0, 0, 0],
    }),
    plan: async () => {
      throw Object.assign(new Error('OutputPlanRejected'), {
        code: 'OutputPlanRejected',
      });
    },
    output: (async () => {
      physicalOutputStarted = true;
    }) as unknown as NonNullable<CoordinatorOptions['output']>,
  });
  await coordinator.dispatch({dispatch});
  await assert.rejects(
    coordinator.output({
      dispatch,
      intent: fixture.intent,
      subject: Object.freeze({}),
      maxChunks: 4,
      maxManifestBytes: 4096,
      maxReferencedBytes: 12n,
    }),
    {code: 'OutputPlanRejected'},
  );
  assert.equal(physicalOutputStarted, false);
  assert.equal(store.hasOutputOperations(), false);
});

test('Store output waits for exact destination commit', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-store-output-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const dispatch = request('dispatch-store-output');
  const fixture = outputFixture(dispatch, 'store');
  const store = openSqliteCoordinatorDispatchJournal(root, {
    coordinatorAuthority: 'coordinator-a',
  });
  t.after(() => store.close());
  const calls: string[] = [];
  const coordinator = createRemoteSiteCoordinator({
    authorization,
    control,
    transferControl,
    journal: control.createCoordinatorJournal('coordinator-a'),
    store,
    send: async () => Object.freeze({
      revision: 0,
      state: [0, 0, 0, 0, 0],
    }),
    output: async ({transferRequest}) => {
      calls.push('source');
      assert.equal(
        transferControl.identity(transferRequest),
        transferControl.identity(fixture.transferRequest),
      );
      return Object.freeze({result: fixture.result});
    },
    receiveStoreOutput: async ({transferRequest}) => {
      calls.push('destination');
      assert.equal(
        transferControl.identity(transferRequest),
        transferControl.identity(fixture.transferRequest),
      );
      return Object.freeze({
        record: fixture.transferRecord,
      });
    },
  });
  await coordinator.dispatch({dispatch});
  const completed = await coordinator.output({dispatch, ...fixture});
  assert.equal(completed.transferRequestCid,
    transferControl.identity(fixture.transferRequest));
  assert.deepEqual(calls.sort(), ['destination', 'source']);
});

test('Store output requires the exact committed destination record',
  async t => {
    type Fixture = ReturnType<typeof outputFixture>;
    const cases: readonly [string, (fixture: Fixture, foreign: Fixture) => unknown, string][] = [
      ['undefined', () => undefined, 'InvalidRemoteCoordinatorStoreOutputResult'],
      ['null', () => null, 'InvalidRemoteCoordinatorStoreOutputResult'],
      ['missing record', () => Object.freeze({}),
        'InvalidRemoteCoordinatorStoreOutputResult'],
      ['uncommitted', fixture => Object.freeze({
        record: transferControl.open(fixture.transferRequest),
      }), 'InvalidRemoteCoordinatorStoreOutputResult'],
      ['foreign request', (_fixture, foreign) => Object.freeze({
        record: foreign.transferRecord,
      }), 'RemoteCoordinatorStoreOutputCollision'],
    ];
    for (const [name, destination, code] of cases) {
      await t.test(name, async subtest => {
        await mkdir(scratch, {recursive: true});
        const root = await mkdtemp(join(scratch, 'coordinator-store-exact-'));
        subtest.after(() => rm(root, {recursive: true, force: true}));
        const dispatch = request(`dispatch-store-${name.replaceAll(' ', '-')}`);
        const fixture = outputFixture(dispatch, 'store');
        const foreign = outputFixture(dispatch, 'store', {
          transferAttemptId: 'transfer-foreign-output',
          destinationSite: 'site-c',
          destinationSiteGeneration: 3,
          materialGeneration: cid('0'),
        });
        const store = openSqliteCoordinatorDispatchJournal(root, {
          coordinatorAuthority: 'coordinator-a',
        });
        subtest.after(() => store.close());
        const journal = control.createCoordinatorJournal('coordinator-a');
        const coordinator = createRemoteSiteCoordinator({
          authorization,
          control,
          transferControl,
          journal,
          store,
          send: async () => Object.freeze({
            revision: 0,
            state: [0, 0, 0, 0, 0],
          }),
          output: async () => Object.freeze({result: fixture.result}),
          receiveStoreOutput: async () => destination(fixture, foreign) as StoreOutput,
        });
        await coordinator.dispatch({dispatch});
        await assert.rejects(
          coordinator.output({dispatch, ...fixture}),
          {code},
        );
        const recoveryJournal = control.createCoordinatorJournal(
          'coordinator-a',
        );
        store.recoverJournal(recoveryJournal, control);
        const recovered = store.recoverOutputs(
          recoveryJournal,
          control,
          transferControl,
        );
        assert.equal(recovered.length, 1);
        assert.notEqual(
          store.inspectOutput(recovered[0].record, control)!.progress,
          2,
        );
      });
    }
  });

test('output owner retains a continuing sibling and prevents duplicate I/O',
  async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'coordinator-output-owner-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const dispatch = request('dispatch-output-owner');
    const fixture = outputFixture(dispatch, 'store');
    const store = openSqliteCoordinatorDispatchJournal(root, {
      coordinatorAuthority: 'coordinator-a',
    });
    t.after(() => store.close());
    let sourceCalls = 0;
    let destinationCalls = 0;
    let settleDestination!: (value: StoreOutput) => void;
    const destinationPending = new Promise<StoreOutput>(resolve => {
      settleDestination = resolve;
    });
    const coordinator = createRemoteSiteCoordinator({
      authorization,
      control,
      transferControl,
      journal: control.createCoordinatorJournal('coordinator-a'),
      store,
      send: async () => Object.freeze({
        revision: 0,
        state: [0, 0, 0, 0, 0],
      }),
      output: async () => {
        sourceCalls++;
        if (sourceCalls === 1) {
          throw Object.assign(new Error('SourceOutputFailed'), {
            code: 'SourceOutputFailed',
          });
        }
        return Object.freeze({result: fixture.result});
      },
      receiveStoreOutput: async () => {
        destinationCalls++;
        if (destinationCalls === 1) return await destinationPending;
        return Object.freeze({record: fixture.transferRecord});
      },
    });
    await coordinator.dispatch({dispatch});
    const failure = await coordinator.output({dispatch, ...fixture}).then(
      () => assert.fail('output should fail'),
      error => error,
    );
    assert.equal(failure.code, 'SourceOutputFailed');
    assert.equal(failure.cleanupPending, true);
    assert.equal(failure.cleanupHandle.status().pending, true);
    const joined = await coordinator.output({dispatch, ...fixture}).then(
      () => assert.fail('joined output should fail'),
      error => error,
    );
    assert.equal(joined, failure);
    assert.equal(sourceCalls, 1);
    assert.equal(destinationCalls, 1);
    settleDestination(Object.freeze({record: fixture.transferRecord}));
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(failure.cleanupHandle.status().pending, false);
    const completed = await coordinator.output({dispatch, ...fixture});
    assert.equal(completed.resultCid, control.outputResultIdentity(fixture.result));
    assert.equal(sourceCalls, 2);
    assert.equal(destinationCalls, 2);
  });

test('destination failure retains a synchronously started source', async t => {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-source-owner-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const dispatch = request('dispatch-source-owner');
  const fixture = outputFixture(dispatch, 'store');
  const store = openSqliteCoordinatorDispatchJournal(root, {
    coordinatorAuthority: 'coordinator-a',
  });
  t.after(() => store.close());
  let sourceCalls = 0;
  let destinationCalls = 0;
  let sourceSignal: AbortSignal | undefined;
  let settleSource!: (value: Output) => void;
  const sourcePending = new Promise<Output>(resolve => { settleSource = resolve; });
  const coordinator = createRemoteSiteCoordinator({
    authorization,
    control,
    transferControl,
    journal: control.createCoordinatorJournal('coordinator-a'),
    store,
    send: async () => Object.freeze({
      revision: 0,
      state: [0, 0, 0, 0, 0],
    }),
    output: ({signal}) => {
      sourceCalls++;
      sourceSignal = signal;
      return sourcePending;
    },
    receiveStoreOutput: () => {
      destinationCalls++;
      throw Object.assign(new Error('DestinationOutputFailed'), {
        code: 'DestinationOutputFailed',
      });
    },
  });
  await coordinator.dispatch({dispatch});
  const failure = await coordinator.output({dispatch, ...fixture}).then(
    () => assert.fail('output should fail'),
    error => error,
  );
  assert.equal(failure.code, 'DestinationOutputFailed');
  assert.equal(failure.cleanupPending, true);
  assert.equal(sourceSignal!.aborted, true);
  await coordinator.output({dispatch, ...fixture}).catch(() => {});
  assert.equal(sourceCalls, 1);
  assert.equal(destinationCalls, 1);
  settleSource(Object.freeze({result: fixture.result}));
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(failure.cleanupHandle.status().pending, false);
});

test('output cleanup owner retries child cleanup without new physical I/O',
  async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'coordinator-output-cleanup-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const dispatch = request('dispatch-output-cleanup');
    const fixture = outputFixture(dispatch, 'store');
    const store = openSqliteCoordinatorDispatchJournal(root, {
      coordinatorAuthority: 'coordinator-a',
    });
    t.after(() => store.close());
    let sourceCalls = 0;
    let retries = 0;
    let cleanupPending = true;
    const childCleanup = Object.freeze({
      status: () => Object.freeze({pending: cleanupPending}),
      async retry() {
        retries++;
        if (retries <= 2) throw new Error('StopStillPending');
        cleanupPending = false;
        return this.status();
      },
    });
    const coordinator = createRemoteSiteCoordinator({
      authorization,
      control,
      transferControl,
      journal: control.createCoordinatorJournal('coordinator-a'),
      store,
      send: async () => Object.freeze({
        revision: 0,
        state: [0, 0, 0, 0, 0],
      }),
      output: async () => {
        sourceCalls++;
        throw Object.assign(new Error('SourceStopUnconfirmed'), {
          code: 'SourceStopUnconfirmed',
          cleanupPending: true,
          cleanupHandle: childCleanup,
        });
      },
      receiveStoreOutput: async () => Object.freeze({
        record: fixture.transferRecord,
      }),
    });
    await coordinator.dispatch({dispatch});
    const failure = await coordinator.output({dispatch, ...fixture}).then(
      () => assert.fail('output should fail'),
      error => error,
    );
    assert.equal(failure.cleanupHandle.status().pending, true);
    assert.equal((await failure.cleanupHandle.retry()).pending, true);
    assert.equal((await failure.cleanupHandle.retry()).pending, true);
    assert.equal(sourceCalls, 1);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(retries, 3);
  });

// Remote dispatch boundary: the Run owner's gate decides before the durable
// intent and before any send. The Site keeps its own mTLS/authority checks.
async function dispatchUnderAuthorization(t: TestContext, gate: Gate, dispatchId: string, signal?: AbortSignal) {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-authorization-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const store = openSqliteCoordinatorDispatchJournal(root, {
    coordinatorAuthority: 'coordinator-a',
  });
  t.after(() => store.close());
  let sends = 0;
  const coordinator = createRemoteSiteCoordinator({
    authorization: gate,
    control,
    journal: control.createCoordinatorJournal('coordinator-a'),
    store,
    send: async () => {
      sends++;
      return Object.freeze({revision: 0, state: [0, 0, 0, 0, 0]});
    },
  });
  const dispatch = request(dispatchId);
  let error: AuthorizationFailure | undefined;
  try { await coordinator.dispatch({dispatch, signal}); }
  catch (reason) { error = reason as AuthorizationFailure; }
  return {sends, error, recorded: store.contains(dispatch, control)};
}

const remoteEntries = (outcome: Parameters<typeof accountEntry>[1]) => [accountEntry('remote-site-a', outcome, {
  connection: 'site-a', operation: 'write',
})];
const remotePermit: Decide = view => ({decision: 'permit', subject: view.subject,
  authority: 'reviewer'});

test('remote dispatch: allow and permit send; refusals record and send nothing',
  async t => {
    let hostCalls = 0;
    const counting = (decide: Decide | undefined): Decide | undefined => decide === undefined ? undefined
      : view => { hostCalls++; return decide(view); };
    const allow = await fixtureAuthorization(remoteEntries('allow'), {
      decide: counting(remotePermit), answeringAuthorities: ['reviewer'],
    });
    const allowed = await dispatchUnderAuthorization(t, allow, 'auth-allow');
    assert.equal(allowed.error, undefined);
    assert.equal(allowed.sends, 1);
    assert.equal(allowed.recorded, true);
    assert.equal(hostCalls, 0);
    assert.equal(allow.counters().checkpointsPersisted, 0);
    const [decision] = [await allow.authorize('activation', {
      connection: 'site-a', resource: 'local', operation: 'write',
    }, {subjectCid: cid('0')})];
    assert.equal(decision.action, 'dispatch');

    const cases: readonly [string, AccountEntries, Decide | undefined, string | undefined, number][] = [
      ['permit', remoteEntries('delegate'), remotePermit, undefined, 1],
      ['explicit deny', remoteEntries('deny'), undefined,
        'ExecutionAuthorizationDenied', 0],
      ['no-match deny', [accountEntry('other-site', 'allow', {
        connection: 'site-b',
      })], undefined, 'ExecutionAuthorizationDenied', 0],
      ['reject', remoteEntries('delegate'), view => ({decision: 'reject',
        subject: view.subject, authority: 'reviewer'}),
      'ExecutionAuthorizationDenied', 0],
      ['throw', remoteEntries('delegate'), () => {
        throw new Error('DecisionServiceDown');
      }, 'ExecutionAuthorizationDecisionFailed', 0],
      ['timeout', remoteEntries('delegate'), () => new Promise(() => {}),
        'ExecutionAuthorizationDecisionFailed', 0],
      ['malformed', remoteEntries('delegate'), () => 'permit',
        'ExecutionAuthorizationDecisionFailed', 0],
      ['defer without journal', remoteEntries('delegate'), view => ({
        decision: 'defer', subject: view.subject,
      }), 'ExecutionAuthorizationDeferralUnsupported', 0],
    ];
    for (const [label, entries, decide, code, sends] of cases) {
      const before: number = hostCalls;
      const gate = await fixtureAuthorization(entries, {
        decide: counting(decide), answeringAuthorities: ['reviewer'],
        decisionTimeoutMs: 20,
      });
      const result = await dispatchUnderAuthorization(t, gate,
        `auth-${label.replaceAll(' ', '-')}`);
      assert.equal(result.error?.code, code, label);
      assert.equal(result.sends, sends, label);
      assert.equal(result.recorded, sends === 1, label);
      assert.equal(hostCalls - before, decide === undefined ? 0 : 1, label);
    }
  });

test('deferred remote dispatch persists its Checkpoint before waiting',
  async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-remote-deferral-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const deferral = await sqliteDeferral(root);
    t.after(() => deferral.journal.close());
    const gate = await fixtureAuthorization(remoteEntries('delegate'), {
      decide: view => ({decision: 'defer', subject: view.subject}),
      answeringAuthorities: ['reviewer'],
      deferral,
    });
    const waiting = await dispatchUnderAuthorization(t, gate, 'auth-defer');
    assert.equal(waiting.error?.code, 'ExecutionAuthorizationWaiting');
    assert.equal(waiting.sends, 0);
    assert.equal(waiting.recorded, false);
    const checkpoint = waiting.error!.authorization.checkpoint!;
    assert.equal(deferral.journal.getRunState(checkpoint.runId!)!.status,
      'waiting_checkpoint');
    assert.equal(gate.counters().checkpointsPersisted, 1);
    // The Checkpoint requires the dispatch's sealed subject artifact itself;
    // the Site/registration decision subject is bound next to it.
    const persisted = deferral.journal.inspect(checkpoint.checkpointCid)!;
    assert.match(waiting.error!.authorization.subjectCid!,
      /^sha256:[0-9a-f]{64}$/);
    assert.equal(persisted.requiredArtifact.cid,
      waiting.error!.authorization.subjectCid);
    assert.equal(persisted.decisionSubjectCid, checkpoint.decisionSubjectCid);
    assert.notEqual(persisted.decisionSubjectCid, persisted.requiredArtifact.cid);
  });

test('a remote retry under a changed context is decided again', async t => {
  const answers = ['permit', 'reject'];
  let calls = 0;
  const gate = await fixtureAuthorization(remoteEntries('delegate'), {
    decide: view => ({decision: answers[calls++], subject: view.subject,
      authority: 'reviewer'}),
    answeringAuthorities: ['reviewer'],
  });
  const first = await dispatchUnderAuthorization(t, gate, 'auth-retry-a');
  assert.equal(first.sends, 1);
  // Same Run, Site and registration: the exact permit is reused.
  const second = await dispatchUnderAuthorization(t, gate, 'auth-retry-b');
  assert.equal(second.sends, 1);
  assert.equal(calls, 1);
  const changed = gate.withContext({
    principal: FIXTURE_CONTEXT.principal,
    contextCid: cid('9'),
  });
  const retried = await dispatchUnderAuthorization(t, changed, 'auth-retry-c');
  assert.equal(calls, 2);
  assert.equal(retried.error?.code, 'ExecutionAuthorizationDenied');
  assert.equal(retried.sends, 0);
  assert.equal(retried.recorded, false);
});

test('remote output egress is authorized before durable output and I/O',
  async t => {
    await mkdir(scratch, {recursive: true});
    const root = await mkdtemp(join(scratch, 'coordinator-output-authorization-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const dispatch = request('dispatch-output-authorization');
    const fixture = outputFixture(dispatch);
    const store = openSqliteCoordinatorDispatchJournal(root, {
      coordinatorAuthority: 'coordinator-a',
    });
    t.after(() => store.close());
    // Dispatch to site-a is allowed; egress to site-b is not configured.
    const gate = await fixtureAuthorization(remoteEntries('allow'));
    let outputs = 0;
    const coordinator = createRemoteSiteCoordinator({
      authorization: gate,
      control,
      transferControl,
      journal: control.createCoordinatorJournal('coordinator-a'),
      store,
      send: async () => Object.freeze({revision: 0, state: [0, 0, 0, 0, 0]}),
      output: async () => {
        outputs++;
        return Object.freeze({result: fixture.result});
      },
    });
    await coordinator.dispatch({dispatch});
    await assert.rejects(
      coordinator.output({dispatch, ...fixture}),
      error => (error as AuthorizationFailure).code === 'ExecutionAuthorizationDenied' &&
        (error as AuthorizationFailure).authorization.boundary === 'transfer' &&
        (error as AuthorizationFailure).authorization.tuple.connection === 'site-b',
    );
    assert.equal(outputs, 0);

    // Canonical account configuration orders entries by entry_id.
    const egress = await fixtureAuthorization([
      accountEntry('egress-site-b', 'allow', {
        connection: 'site-b', operation: 'write',
      }),
      ...remoteEntries('allow'),
    ]);
    const permitted = createRemoteSiteCoordinator({
      authorization: egress,
      control,
      transferControl,
      journal: control.createCoordinatorJournal('coordinator-a'),
      store,
      output: async () => {
        outputs++;
        return Object.freeze({result: fixture.result});
      },
    });
    // The refused egress left no durable output operation to recover.
    assert.equal(permitted.recoveredOutputs.length, 0);
    const completed = await permitted.output({dispatch, ...fixture});
    assert.equal(completed.resultCid,
      control.outputResultIdentity(fixture.result));
    assert.equal(outputs, 1);
    assert.equal(egress.counters().hostDecisionCalls, 0);
  });

// Resumed remote dispatch: the Coordinator admits a resumed dispatch only
// through the gate's resume admission, entered synchronously after every
// await and before the durable intent and the send. Counts are the product
// send calls.
type ResumeOptions = {now?: () => number; send?: CoordinatorOptions['send']; entries?: AccountEntries};
async function resumedCoordinator(t: TestContext, {now, send,
  entries = remoteEntries('delegate')}: ResumeOptions = {}) {
  await mkdir(scratch, {recursive: true});
  const root = await mkdtemp(join(scratch, 'coordinator-resume-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const journalRoot = await mkdtemp(join(tmpdir(), 'actql-remote-resume-'));
  t.after(() => rm(journalRoot, {recursive: true, force: true}));
  const clock = {ms: Date.parse('2026-09-25T10:00:00.000Z')};
  const deferral = await sqliteDeferral(journalRoot, {now: () => clock.ms});
  t.after(() => deferral.journal.close());
  const gate = await fixtureAuthorization(entries, {
    decide: view => ({decision: 'defer', subject: view.subject}),
    answeringAuthorities: ['reviewer'],
    deferral,
  });
  const store = openSqliteCoordinatorDispatchJournal(root, {
    coordinatorAuthority: 'coordinator-a',
  });
  t.after(() => store.close());
  const sends: string[] = [];
  const state: {authorization: AuthorizationMethods} = {authorization: gate};
  // The authorization seam lets a test act between the gate's resume
  // decision and the Coordinator's send (an async delay or lease handoff).
  const authorization: AuthorizationMethods = Object.freeze({
    authorize: (...args: Parameters<Gate['authorize']>) => state.authorization.authorize(...args),
    resume: (...args: Parameters<Gate['resume']>) => state.authorization.resume(...args),
  });
  const coordinator = createRemoteSiteCoordinator({
    authorization,
    control,
    journal: control.createCoordinatorJournal('coordinator-a'),
    store,
    send: async value => {
      sends.push(control.identity(value.dispatch));
      if (send !== undefined) return send(value);
      return Object.freeze({revision: 0, state: [0, 0, 0, 0, 0]});
    },
  });
  const first = request('resume-waiting');
  let waiting: AuthorizationFailure | undefined;
  try { await coordinator.dispatch({dispatch: first}); }
  catch (error) { waiting = error as AuthorizationFailure; }
  assert.equal(waiting?.code, 'ExecutionAuthorizationWaiting');
  const checkpoint = waiting!.authorization.checkpoint!;
  const dispatch = async (dispatchId: string, resumption: unknown, options?: Parameters<typeof request>[1]) => {
    const before = sends.length;
    const value = request(dispatchId, options);
    let error: AuthorizationFailure | undefined;
    try { await coordinator.dispatch({dispatch: value, resumption: resumption as CoordinatorRequest['resumption']}); }
    catch (reason) { error = reason as AuthorizationFailure; }
    return {error, sends: sends.length - before,
      recorded: store.contains(value, control)};
  };
  return {
    clock, deferral, gate, state, checkpoint, dispatch, sends, store,
    claim: (claimant: string, leaseMs = 60_000) => deferral.journal.claimResume(
      checkpoint.runId!, {claimant, leaseMs, binding: deferral.binding}),
  };
}

type ResumeDispatch = Awaited<ReturnType<Awaited<ReturnType<typeof resumedCoordinator>>['dispatch']>>;
const refusedResume = (result: ResumeDispatch, detail: string, label: string) => {
  assert.equal(result.error?.code, 'ExecutionAuthorizationDecisionFailed',
    label);
  assert.equal(result.error!.authorization.detail, detail, label);
  assert.equal(result.sends, 0, label);
  assert.equal(result.recorded, false, label);
};

test('a resumed remote dispatch sends only for the live, valid claim',
  async t => {
    const x = await resumedCoordinator(t);
    await x.deferral.answer(x.checkpoint.checkpointCid, 'approved');
    // No real claim.
    refusedResume(await x.dispatch('resume-a', {claim: {action: 'claimed',
      checkpointCid: x.checkpoint.checkpointCid,
      claim: {runId: x.checkpoint.runId}}}), 'ResumeNotClaimed', 'never');
    // Expired lease, then a superseded generation.
    const first = x.claim('coordinator-a', 1000);
    x.clock.ms += 1000;
    refusedResume(await x.dispatch('resume-a', {claim: first}),
      'ResumeClaimStale', 'expired');
    const second = x.claim('coordinator-b');
    refusedResume(await x.dispatch('resume-a', {claim: first}),
      'ResumeClaimStale', 'superseded');
    // Mismatched intent.
    refusedResume(await x.dispatch('resume-a', {claim: {...second,
      checkpointCid: `sha256:${'e'.repeat(64)}`}}), 'ResumeIntentMismatch',
    'mismatch');
    // The live claim sends exactly once.
    const sent = await x.dispatch('resume-a', {claim: second});
    assert.equal(sent.error, undefined);
    assert.equal(sent.sends, 1);
    assert.equal(sent.recorded, true);
    // The same claim generation cannot start a second protected dispatch.
    refusedResume(await x.dispatch('resume-b', {claim: second}),
      'ResumeAdmissionConsumed', 'reused');
    assert.equal(x.sends.length, 1);
  });

test('a handoff or expiry immediately before the send sends nothing',
  async t => {
    const x = await resumedCoordinator(t);
    await x.deferral.answer(x.checkpoint.checkpointCid, 'approved',
      {approvalExpiresAt: '2026-09-25T12:00:00.000Z'});
    const between = (act: () => void): AuthorizationMethods => ({
      authorize: (...args) => x.gate.authorize(...args),
      async resume(...args) {
        const decision = await x.gate.resume(...args);
        assert.equal(decision.action, 'dispatch');
        // An async delay after the gate's admission, before the send.
        await new Promise(resolve => setImmediate(resolve));
        act();
        return decision;
      },
    });
    // The lease lapses and a new claimant takes over.
    const first = x.claim('coordinator-a', 1000);
    let handed: ReturnType<typeof x.claim> | undefined;
    x.state.authorization = between(() => {
      x.clock.ms += 1000;
      handed = x.claim('coordinator-b', 1000);
    });
    refusedResume(await x.dispatch('handoff', {claim: first}),
      'ResumeClaimStale', 'handoff');
    assert.equal(handed!.action, 'claimed');
    // The lease lapses with no new claimant.
    x.state.authorization = between(() => { x.clock.ms += 1000; });
    refusedResume(await x.dispatch('handoff', {claim: handed}),
      'ResumeClaimStale', 'lapsed');
    // The approval's own permission lapses (the lease is still live).
    const third = x.claim('coordinator-c', 86_400_000);
    x.clock.ms = Date.parse('2026-09-25T12:00:00.000Z') - 1;
    x.state.authorization = between(() => { x.clock.ms += 1; });
    refusedResume(await x.dispatch('handoff', {claim: third}),
      'ApprovalExpired', 'permission');
    x.state.authorization = x.gate;
    refusedResume(await x.dispatch('handoff', {claim: third}),
      'ApprovalExpired', 'after');
    assert.equal(x.sends.length, 0);
    // Historical Resolution and the resuming Run are unchanged.
    assert.equal(x.deferral.journal.resolutionOf(x.checkpoint.checkpointCid)!
      .decision, 'approved');
    assert.equal(x.deferral.journal.getRunState(x.checkpoint.runId!)!.status,
      'resuming');
  });

test('a new claimant reconciles an unknown resumed dispatch, never restarts it',
  async t => {
    let fail = true;
    const x = await resumedCoordinator(t, {send: () => {
      if (fail) throw new Error('ConnectionReset');
      return Object.freeze({revision: 0, state: [0, 0, 0, 0, 0]});
    }});
    await x.deferral.answer(x.checkpoint.checkpointCid, 'approved');
    const first = x.claim('coordinator-a', 1000);
    const unknown = await x.dispatch('resume-unknown', {claim: first});
    assert.equal(unknown.error?.message, 'ConnectionReset');
    assert.equal(unknown.sends, 1);
    assert.equal(unknown.recorded, true);
    fail = false;
    x.clock.ms += 1000;
    // A new claimant is no permission for a new physical attempt of the
    // same task: the resume admission refuses a fresh start after an entered
    // earlier generation, and admits reconciliation only of that exact
    // durable dispatch identity. Another identity is refused before any send.
    const second = x.claim('coordinator-b', 1000);
    const restarted = await x.dispatch('resume-restart', {claim: second});
    refusedResume(restarted, 'ReconciliationIdentityMismatch', 'restart');
    assert.equal(restarted.error instanceof ExecutionAuthorizationError, true);
    // The recorded attempt is reconciled under its own durable identity
    // (the Site deduplicates that identity), by the next live claimant only.
    x.clock.ms += 1000;
    const third = x.claim('coordinator-c');
    const reconciled = await x.dispatch('resume-unknown', {claim: third});
    assert.equal(reconciled.error, undefined);
    assert.equal(reconciled.sends, 1);
    assert.deepEqual(new Set(x.sends).size, 1);
  });

test('an entered resumed dispatch whose lease lapsed is reconciled, not restarted',
  async t => {
    const x = await resumedCoordinator(t);
    await x.deferral.answer(x.checkpoint.checkpointCid, 'approved');
    // Generation 1 enters and sends; its owner then stops before completing
    // the intent and its lease lapses.
    const first = x.claim('coordinator-a', 1000);
    const sent = await x.dispatch('resume-first', {claim: first});
    assert.equal(sent.error, undefined);
    assert.equal(sent.sends, 1);
    x.clock.ms += 1000;
    // Generation 2 claims: a fresh protected start of another dispatch is
    // refused before the durable intent and any send.
    const second = x.claim('coordinator-b', 60_000);
    assert.equal((second as Extract<typeof second, {claim: unknown}>).claim.generation, 2);
    assert.throws(() => x.deferral.journal.enterResumedDispatch((second as Extract<typeof second, {claim: unknown}>).claim,
      {dispatchIdentity: x.sends[0]}), {code: 'PriorAdmissionUnresolved'});
    const fresh = await x.dispatch('resume-second', {claim: second});
    refusedResume(fresh, 'ReconciliationIdentityMismatch', 'fresh');
    // The only path is physical reconciliation of the same durable identity,
    // which the Site deduplicates: no second distinct dispatch is sent.
    const reconciled = await x.dispatch('resume-first', {claim: second});
    assert.equal(reconciled.error, undefined);
    assert.equal(reconciled.sends, 1);
    assert.deepEqual(x.sends, [x.sends[0], x.sends[0]]);
    assert.equal(new Set(x.sends).size, 1);
    // The reconciliation admission is itself single-use per generation.
    const again = await x.dispatch('resume-first', {claim: second});
    assert.equal(again.error?.authorization?.detail, 'ResumeAdmissionConsumed');
    assert.equal(again.sends, 0);
    assert.equal(x.sends.length, 2);
  });

// D-R5: an account allow on resume means no approval is needed for that
// tuple, never that the continuation is anyone's to resume. The same
// ownership admission (live claim, committed approval still valid,
// unchanged configuration, single start per claim generation) applies.
// The configuration defers `local` and allows `other` on the same Site, so
// both are decided under one real configuration CID.
const mixedEntries = () => [
  accountEntry('remote-local', 'delegate', {connection: 'site-a',
    resource: 'local', operation: 'write'}),
  accountEntry('remote-other', 'allow', {connection: 'site-a',
    resource: 'other', operation: 'write'}),
];
const allowed = {connectorRegistration: 'other'};

test('an allowed resumed dispatch sends only for the live, valid claim',
  async t => {
    const x = await resumedCoordinator(t, {entries: mixedEntries()});
    await x.deferral.answer(x.checkpoint.checkpointCid, 'approved');
    // A fabricated claim, never taken from the journal.
    refusedResume(await x.dispatch('allow-a', {claim: {action: 'claimed',
      checkpointCid: x.checkpoint.checkpointCid,
      claim: {runId: x.checkpoint.runId}}}, allowed), 'ResumeNotClaimed',
    'fabricated');
    refusedResume(await x.dispatch('allow-a', {claim: {action: 'claimed',
      claim: {intentId: 'forged', claimant: 'coordinator-a',
        generation: 1}}}, allowed), 'ResumeIntentNotFound', 'forged');
    // Expired lease, then a superseded generation.
    const first = x.claim('coordinator-a', 1000);
    x.clock.ms += 1000;
    refusedResume(await x.dispatch('allow-a', {claim: first}, allowed),
      'ResumeClaimStale', 'expired');
    const second = x.claim('coordinator-b');
    refusedResume(await x.dispatch('allow-a', {claim: first}, allowed),
      'ResumeClaimStale', 'superseded');
    // The live claim sends exactly once, as an account allow.
    const sent = await x.dispatch('allow-a', {claim: second}, allowed);
    assert.equal(sent.error, undefined);
    assert.equal(sent.sends, 1);
    assert.equal(sent.recorded, true);
    assert.equal(x.gate.counters().hostDecisionCalls, 1);
    // The same claim generation cannot start a second protected dispatch.
    refusedResume(await x.dispatch('allow-b', {claim: second}, allowed),
      'ResumeAdmissionConsumed', 'second enter');
    // A later claimant cannot restart it as a new dispatch either.
    x.clock.ms += 60_000;
    const third = x.claim('coordinator-c');
    refusedResume(await x.dispatch('allow-c', {claim: third}, allowed),
      'ReconciliationIdentityMismatch', 'restart');
    assert.equal(x.sends.length, 1);
  });

test('an allowed resume refuses a handoff before the send and a lapsed approval',
  async t => {
    const x = await resumedCoordinator(t, {entries: mixedEntries()});
    await x.deferral.answer(x.checkpoint.checkpointCid, 'approved',
      {approvalExpiresAt: '2026-09-25T12:00:00.000Z'});
    const between = (act: () => void): AuthorizationMethods => ({
      authorize: (...args) => x.gate.authorize(...args),
      async resume(...args) {
        const decision = await x.gate.resume(...args);
        assert.equal(decision.action, 'dispatch');
        assert.equal(decision.basis, 'account_allow');
        await new Promise(resolve => setImmediate(resolve));
        act();
        return decision;
      },
    });
    const first = x.claim('coordinator-a', 1000);
    let handed: ReturnType<typeof x.claim> | undefined;
    x.state.authorization = between(() => {
      x.clock.ms += 1000;
      handed = x.claim('coordinator-b', 86_400_000);
    });
    refusedResume(await x.dispatch('allow-handoff', {claim: first}, allowed),
      'ResumeClaimStale', 'handoff');
    assert.equal(handed!.action, 'claimed');
    // The approval's own permission lapses while the lease is live.
    x.clock.ms = Date.parse('2026-09-25T12:00:00.000Z') - 1;
    x.state.authorization = between(() => { x.clock.ms += 1; });
    refusedResume(await x.dispatch('allow-handoff', {claim: handed}, allowed),
      'ApprovalExpired', 'approval');
    assert.equal(x.sends.length, 0);
  });

test('a configuration change while waiting refuses the resume, even to allow',
  async t => {
    const x = await resumedCoordinator(t);
    await x.deferral.answer(x.checkpoint.checkpointCid, 'approved');
    const live = x.claim('coordinator-a');
    // The tuple is now allowed by a different configuration (another real
    // configuration CID): the continuation is not resumed under it.
    const changed = await fixtureAuthorization(remoteEntries('allow'),
      {deferral: x.deferral});
    assert.notEqual(changed.configurationCid, x.gate.configurationCid);
    x.state.authorization = changed;
    refusedResume(await x.dispatch('changed', live),
      'ResumeConfigurationChanged', 'allow');
    // The same under a changed delegate configuration.
    x.state.authorization = await fixtureAuthorization([
      ...remoteEntries('delegate'),
      accountEntry('unrelated', 'deny', {connection: 'site-z'})],
    {deferral: x.deferral, answeringAuthorities: ['reviewer'],
      decide: view => ({decision: 'defer', subject: view.subject})});
    refusedResume(await x.dispatch('changed', live),
      'ResumeConfigurationChanged', 'delegate');
    // The unchanged configuration still resumes once with the live claim.
    x.state.authorization = x.gate;
    const sent = await x.dispatch('changed', live);
    assert.equal(sent.error, undefined);
    assert.equal(sent.sends, 1);
    assert.equal(x.sends.length, 1);
  });

test('a resumed dispatch without its admission sends nothing', async t => {
  const x = await resumedCoordinator(t, {entries: mixedEntries()});
  await x.deferral.answer(x.checkpoint.checkpointCid, 'approved');
  const live = x.claim('coordinator-a');
  // An authorization that returns a resumed dispatch with no admission (as
  // an allow did before D-R5) is refused before the durable intent.
  x.state.authorization = {
    authorize: (...args) => x.gate.authorize(...args),
    async resume(...args) {
      const {admission, ...decision} = await x.gate.resume(...args);
      assert.equal(typeof admission!.enter, 'function');
      return Object.freeze(decision);
    },
  };
  refusedResume(await x.dispatch('no-admission', live, allowed),
    'ResumeAdmissionUnavailable', 'allow');
  assert.equal(x.sends.length, 0);
});
