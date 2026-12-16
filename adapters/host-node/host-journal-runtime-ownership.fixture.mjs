import assert from 'node:assert/strict';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

test('checkpoint recovery uses the same UTC instant as the physical wall clock', () => {
  for (const milliseconds of [-8.64e15, -62167219200001, -62167219200000, -1, 0,
    Date.UTC(2000, 1, 29), 253402300799999, 253402300800000, 8.64e15]) {
    const instant = new Date(milliseconds);
    let wake = () => assert.fail('The clock did not arm');
    let observed, retired;
    const clock = moon.clientNewNodeCheckpointClock({
      sample_wall: () => milliseconds,
      monotonic_ms: () => 0,
      timer(_delay, fire) { wake = fire; return () => {}; },
      retire_models(utc) { retired = utc; return 1000; },
      recover_sources() {},
    });
    moon.clientStartNodeCheckpointClock(clock);
    moon.clientScheduleNodeRunRecovery(clock, 'run', milliseconds, value => { observed = value; });
    wake();
    assert.equal(retired, instant.toISOString());
    assert.equal(observed, instant.getTime());
  }
  const invalid = moon.clientNewNodeCheckpointClock({sample_wall: () => NaN, monotonic_ms: () => 0});
  assert.throws(() => moon.clientStartNodeCheckpointClock(invalid), RangeError);
});

test('the Host operation table preserves its handlers, Debug availability, and ingress precedence', () => {
  const check = () => 'check', attach = () => 'attach', resumeRun = () => 'resume';
  const deliverResult = () => 'delivery', localDelivery = () => 'local wrapper';
  const symbol = Symbol('connection');
  const connections = {[symbol]: check};
  const local = {attach: check, deliveryAttempt: check};
  const results = {deliverResult: localDelivery};
  const bindings = {check, attach, deliverResult, resumeRun: undefined, runSample: check};
  const ordinary = moon.clientNodeHostOperationTables(connections, local, results, bindings);
  assert.equal(ordinary.host_operations[symbol], check);
  assert.equal(ordinary.host_operations.attach, attach);
  assert.equal(ordinary.host_operations.deliverResult, deliverResult);
  assert.equal(ordinary.ingress.attach, attach);
  assert.equal(ordinary.ingress.deliverResult, localDelivery);
  assert.equal(ordinary.ingress.deliveryAttempt, undefined);
  assert.equal(Object.hasOwn(ordinary.host_operations, 'resumeRun'), false);
  assert.equal(Object.hasOwn(ordinary.host_operations, 'runSample'), false);
  const debug = moon.clientNodeHostOperationTables(connections, local, results,
    {...bindings, resumeRun, runSample: undefined});
  assert.equal(debug.ingress.resumeRun, resumeRun);
  assert.equal(Object.hasOwn(debug.host_operations, 'runSample'), true);
  assert.equal(debug.host_operations.runSample, undefined);
});

test('approved recovery releases the exact page scope before propagating its original failure', () => {
  const events = [], physical = {}, cause = new Error('unavailable');
  const connection = moon.clientNodeHostRecoveryConnection('remote', 'workspace');
  assert.deepEqual(connection, {mode: 'remote', owner: 'remote', consentRefs: [], runners: [], workspaceId: 'workspace'});
  const clock = moon.clientNewNodeCheckpointClock({
    sample_wall() { events.push('sample'); return 0; },
  });
  const scope = {}, target = {run_definition_cid: 'run'};
  const work = {principalId: 'principal', connection, after: '', limit: 16};
  let activeWork;
  const fund = () => {};
  const ports = {
    observe_physical() { events.push('physical'); return physical; },
    begin_page(value) { assert.deepEqual(value, work); activeWork = value; events.push('begin'); },
    funding(value) {
      assert.equal(value, activeWork);
      events.push('funding');
      return {body: fund, run: fund, nested: fund, construction: fund, submission: fund};
    },
    current() { events.push('current'); },
    read_page(value, after, access) {
      assert.equal(value, physical);
      assert.equal(after, '');
      assert.equal(access.fund_submission, fund);
      assert.equal(access.current(), true);
      events.push('read');
      return {next: '', effects: [], targets: [], models: [], waiting_reviews: [{ready_at_ms: 0n, target}]};
    },
    dispatch_operation(ref) { assert.deepEqual(ref, {runDefinitionCid: 'run'}); return undefined; },
    close_waiting(value, utc, stopped) {
      assert.equal(value, target);
      assert.equal(utc, '1970-01-01T00:00:00.000Z');
      assert.equal(stopped, true);
      events.push('close waiting');
      throw cause;
    },
    finish_page(value) { assert.equal(value, activeWork); events.push('finish'); },
  };
  moon.clientRecoverNodeHostApprovedContinuations(clock, false, true, true, 'principal', connection, scope, ports);
  assert.deepEqual(events, []);
  assert.throws(() => moon.clientRecoverNodeHostApprovedContinuations(
    clock, true, true, true, 'principal', connection, scope, ports), error => error === cause);
  assert.deepEqual(events, ['physical', 'sample', 'begin', 'funding', 'current', 'read', 'close waiting', 'finish']);
});

test('eager publication exposes the selected Local and HTTPS operations', async () => {
  const selection = {deferred: false, remote: false, read_only: false, configured_source_only: false,
    checkpoint_signer: true};
  const ingress = {}, hostOperations = {}, port = {};
  const answerScopedCheckpoint = async () => {};
  const inspectAcquisition = async () => {};
  const lifespan = {closeRequestJournal() {}};
  const metadata = () => assert.fail('Eager publication has no deferred metadata');
  const ports = {
    initialize: async () => ({ingress, hostOperations, answerScopedCheckpoint, inspectAcquisition, lifespan}),
    current: () => assert.fail('Eager publication does not enter deferred activation'),
    probe_retirement: () => assert.fail('Eager publication does not probe deferred retirement'),
    bind_eager_local(actual, answer) {
      assert.equal(actual, ingress);
      assert.equal(answer, answerScopedCheckpoint);
      return port;
    },
    bind_deferred_local: () => assert.fail('Eager publication cannot bind deferred handlers'),
    stop_model: () => assert.fail('The returned lifespan owns shutdown'),
  };
  const local = {};
  const opened = await moon.clientOpenNodeHostPublication(local, selection, metadata, ports);
  assert.equal(opened.port, port);
  assert.equal(opened.closeRequestJournal, lifespan.closeRequestJournal);
  assert.equal(opened, local);
  await moon.clientOpenNodeHostPublication({}, {...selection, read_only: true}, metadata, {...ports,
    bind_eager_local(actual, answer) { assert.equal(actual, ingress); assert.equal(answer, undefined); return port; },
  });
  const configuredRemote = await moon.clientOpenNodeHostPublication({}, {...selection,
    remote: true, configured_source_only: true}, metadata, ports);
  assert.equal(configuredRemote.hostOperations, hostOperations);
  assert.equal(configuredRemote.inspectAcquisition, inspectAcquisition);
  const remote = await moon.clientOpenNodeHostPublication({}, {...selection, remote: true}, metadata, ports);
  assert.equal(remote.hostOperations, hostOperations);
  await assert.rejects(remote.inspectAcquisition(), {message: 'AcquisitionInspectionDenied'});
});

test('deferred Local publishes after the first authorized operation and closes the original Store', async () => {
  const events = [];
  const ingress = {}, closeRequestJournal = () => {}, host = {};
  const selection = {deferred: true, remote: false, read_only: false, configured_source_only: false, checkpoint_signer: true};
  const active = {ingress,
    answerScopedCheckpoint: async (...args) => { events.push('answer'); return args; },
    lifespan: {
      async prepareShutdown() { events.push('shutdown'); },
      closePublicationStore() { events.push('store'); return true; },
    },
  };
  const ports = {
    initialize: async () => { events.push('initialize'); return active; },
    probe_retirement: () => { events.push('probe'); return false; },
    current: () => { events.push('current'); },
    bind_eager_local: () => assert.fail('Deferred Local cannot bind eager handlers'),
    bind_deferred_local(
      start, read, answer,
    ) { events.push('bind'); return {start, read, answer}; },
    stop_model: () => { events.push('stop'); },
  };
  const metadata = () => { events.push('metadata'); return {closeRequestJournal}; };
  const opened = await moon.clientOpenNodeHostPublication(host, selection, metadata, ports);
  assert.equal(opened.port.read(), undefined);
  assert.equal(opened.closePublicationStore(), undefined);
  assert.deepEqual(events, ['probe', 'bind', 'metadata']);
  const argumentsToAnswer = [{}, {}];
  const [performed, answered] = await Promise.all([
    opened.port.start({}, async actual => { events.push('perform'); return actual; }),
    opened.port.answer(...argumentsToAnswer),
  ]);
  assert.equal(performed, ingress);
  assert.deepEqual(answered, argumentsToAnswer);
  assert.equal(opened.port.read(), ingress);
  assert.equal(opened.closeRequestJournal, closeRequestJournal);
  await opened.prepareShutdown();
  assert.equal(opened.closePublicationStore(), true);
  assert.equal(opened, host);
  assert.deepEqual(events, ['probe', 'bind', 'metadata', 'current', 'initialize', 'current',
    'perform', 'answer', 'stop', 'shutdown', 'store']);

  events.length = 0;
  const unsigned = await moon.clientOpenNodeHostPublication({}, {...selection, checkpoint_signer: false},
    metadata, {...ports, probe_retirement: () => true});
  assert.equal(unsigned.port.answer, undefined);
  assert.equal(unsigned.port.read(), ingress);
  assert.deepEqual(events, ['current', 'initialize', 'bind', 'metadata']);
});
