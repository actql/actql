import assert from 'node:assert/strict';
import test from 'node:test';
import {clientCreateNodeInferCleanup, clientCloseNodeInferCleanup, clientNodeInferCleanupPending}
  from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {openNominalInstalledMockSource} from './fixtures/nominal-installed-mock-source.fixture.mjs';
import {checkNodeEntryCleanupBoundary} from './fixtures/node-entry-cleanup.fixture.mjs';

async function mockLedgerFixture({retireDuringBorrow = false} = {}) {
  const prepared = {}, request = {}, native = {}, original = {}, scope = {}, ledger = {}, calls = [];
  let model;
  const control = {
    checkClientCompiledRunOwner(c, p) {
      assert.strictEqual(c, plan.compiled);
      assert.strictEqual(p, prepared);
    },
    finishCheckedClientInferOriginalReadScope(compiled, definition, graph, actual, stopped) {
      assert.strictEqual(compiled, plan.compiled);
      assert.strictEqual(definition, plan.runDefinition);
      assert.strictEqual(graph, plan.inferGraph);
      assert.strictEqual(actual, scope);
      assert.equal(stopped, true);
      return true;
    },
  };
  const plan = {compiled: {}, runDefinition: {}, inferGraph: {}};
  const selected = {localMock: true, graph: plan.inferGraph, occurrence: {}};
  const capacities = [{managedRun: native, capacity: {}, transferBytes: 31n, executionBytes: 41n},
    {managedRun: native, capacity: {}, transferBytes: 51n, executionBytes: 61n}];
  const registry = {}, values = {}, fragment = {}, ordered = {}, setup = {}, sources = [{}, {}];
  const moon = {
    clientProgramAcquisitionCount: () => 2,
    clientProgramInstalledManagedRunCheck(actual, p, r) {
      assert.strictEqual(actual, native);
      assert.strictEqual(p, prepared);
      assert.strictEqual(r, request);
      return {$tag: 1};
    },
    clientProgramOpenInstalledManagedCaptureHost(parent, p, r, actualSources) {
      assert.strictEqual(parent, native);
      assert.strictEqual(p, prepared);
      assert.strictEqual(r, request);
      actualSources.forEach((value, index) => assert.strictEqual(value, sources[index]));
      assert.equal(actualSources.length, sources.length);
      calls.push('same Plan Host');
      return {$tag: 1, _0: setup};
    },
    clientProgramInstalledManagedRunPrepareLedger(parent, p, r, actual, transfers, executions, registryValue, value, f, o) {
      calls.push('original Ledger');
      assert.strictEqual(parent, native);
      assert.strictEqual(p, prepared);
      assert.strictEqual(r, request);
      assert.equal(actual.length, capacities.length);
      actual.forEach((capacity, index) => assert.strictEqual(capacity, capacities[index].capacity));
      assert.deepEqual(transfers, [31n, 51n]);
      assert.deepEqual(executions, [41n, 61n]);
      [registry, values, fragment, ordered].forEach((original, index) =>
        assert.strictEqual([registryValue, value, f, o][index], original));
      if (retireDuringBorrow) model.closed = true;
      return {$tag: 1, _0: ledger};
    },
  };
  const source = await openNominalInstalledMockSource({
    moon,
    assertCurrent() {},
    prepareManagedModelRun(p, r, selectedModel) {
      assert.strictEqual(p, prepared);
      assert.strictEqual(r, request);
      calls.push('adopt Model');
      model = selectedModel;
      model.scope = scope;
      model.budget = {};
      model.component = {bindOriginal() {}};
      return {model, original, value: native, runtime: moon, prepared, request};
    },
  });
  const {profile} = source;
  const view = () => profile.modelPreparation(prepared, plan);
  return {prepared, request, native, plan, selected, control, capacities, ledger, calls, setup,
    captures: sources.map(value => ({capture: {source: () => value}})),
    view, model: () => model,
    adopt: () => profile.prepareManagedMockModelRun(prepared, request, control, plan, selected, () => {}),
    borrow: (sourceCapacities = capacities) => view().prepareAcquiredLedger(sourceCapacities, registry, values, fragment, ordered),
    async close() {
      if (model?.taken && !model.closed) assert.equal(await view().retire(), true);
      await source.close();
    }};
}

test('Mock Model dispatch uses the same adopted parent and one original two-Source Ledger', async () => {
  const f = await mockLedgerFixture();
  try {
    assert.strictEqual(f.adopt(), f.native);
    assert.strictEqual(f.adopt(), f.native);
    assert.strictEqual(f.borrow(), f.ledger);
    assert.strictEqual(f.model().sourceLedger, f.ledger);
    assert.throws(() => f.borrow(), /InstalledModelSourceLedgerAlreadyBorrowed/);
    assert.deepEqual(f.calls, ['adopt Model', 'original Ledger']);
  } finally {await f.close();}
});

test('Mock captured Model opens only its retained Plan after the original Scope is retained', async () => {
  const f = await mockLedgerFixture();
  try {
    f.adopt();
    const view = f.view();
    assert.throws(() => view.openCapturedHost(f.captures), /InstalledComposedInferHostUnavailable/);
    view.retain();
    assert.throws(() => view.openCapturedHost(f.captures.slice(0, 1)), /InstalledComposedInferHostUnavailable/);
    assert.strictEqual(view.openCapturedHost(f.captures), f.setup);
    assert.throws(() => view.openCapturedHost(f.captures), /InstalledComposedInferHostUnavailable/);
    assert.deepEqual(f.calls, ['adopt Model', 'same Plan Host']);
  } finally {await f.close();}
});

test('Mock Model Ledger refuses a foreign Source and retains post-callback retirement without reborrowing', async () => {
  const foreign = await mockLedgerFixture();
  try {
    foreign.adopt();
    assert.throws(() => foreign.borrow([{...foreign.capacities[0], managedRun: {}}, foreign.capacities[1]]),
      /InvalidInstalledMockModelPreparation/);
    assert.deepEqual(foreign.calls, ['adopt Model']);
  } finally {await foreign.close();}
  const f = await mockLedgerFixture({retireDuringBorrow: true});
  try {
    f.adopt();
    assert.throws(() => f.borrow(), /ForeignInstalledModelPreparation/);
    assert.strictEqual(f.model().sourceLedger, undefined);
    assert.equal(f.calls.filter(v => v === 'original Ledger').length, 1);
    assert.throws(() => f.borrow(), /InvalidInstalledMockModelPreparation/);
    assert.equal(f.calls.filter(v => v === 'original Ledger').length, 1);
  } finally {await f.close();}
});

test('same Model cleanup keeps the first nullable physical failure while retaining both original children', async () => {
  for (const primary of [undefined, null]) {
    const events = [], secondary = new Error('later continuation failure');
    const absent = () => undefined;
    const capture = {async close() {events.push('capture'); throw primary;}};
    const continuation = {async close() {events.push('continuation'); throw secondary;}};
    const ports = {evidence: absent, execution: absent, operation: absent, source: absent,
      publication_pending: () => false, capture: () => capture, continuation: () => continuation,
      original_closed: () => false,
      release_model_input() {assert.fail('failed child remains retained');}};
    const owner = clientCreateNodeInferCleanup();
    const flight = clientCloseNodeInferCleanup(owner, ports);
    assert.strictEqual(clientCloseNodeInferCleanup(owner, ports), flight);
    let caught = false;
    try {await flight;} catch (actual) {caught = true; assert.strictEqual(actual, primary);}
    assert.equal(caught, true); assert.deepEqual(events, ['capture', 'continuation']);
    assert.equal(clientNodeInferCleanupPending(owner, ports), true);
  }
});

test('fixed Node entry forwards only the original installed cleanup envelope beside its captured runtime composition', async () => {
  await checkNodeEntryCleanupBoundary({publicResult: true});
});
