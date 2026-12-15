import assert from 'node:assert/strict';
import test from 'node:test';
import {
  clientNodeKeepModelSelection,
  clientNodePrepareRecoveredModel,
  clientNodeReuseModelSelection,
} from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

// Exercise the actual preparation owner through explicit physical ports.
// These cases issue no operational Ledger, Source read, Model send, or cleanup ACK.
function fixture({plural = false, failAt, cause} = {}) {
  const prepared = {}, request = {}, compiled = {}, definition = {}, scope = {}, calls = [];
  const graphs = [{}, {}], occurrences = [{}, {}], bounds = [{}, {}];
  const restored = {compiled, runDefinition: definition, graph: plural ? Object.freeze(graphs) : graphs[0]};
  const selection = {graph: restored.graph, restoredRun: restored, occurrence: occurrences[0]};
  if (plural) selection.components = Object.freeze(graphs.map((graph, index) =>
    Object.freeze({graph, occurrence: occurrences[index]})));
  const plan = {compiled, runDefinition: definition, inferGraph: restored.graph};
  const earlyMockInferPlans = new WeakMap();
  const control = {checkRestoredClientInferRunOwner(value, owner) {
    assert.strictEqual(value, restored); assert.strictEqual(owner, prepared); calls.push('same restored original');
  }};
  const moon = {
    clientProgramAcquisitionCount(value) {assert.strictEqual(value, prepared); return 1;},
    clientProgramPreparedComposedInferBounds(occurrence, graph) {
      const index = occurrences.indexOf(occurrence); assert.ok(index >= 0);
      assert.strictEqual(graph, graphs[index]); calls.push('original bounds'); return {$tag: 1, _0: bounds[index]};
    },
    clientProgramComposedInferRetainedLimits(value) {
      assert.ok(bounds.includes(value));
      if (failAt === 'bounds') throw cause;
      return [11n, 12n, 13n, 14n, 15n, 16n, 17n, 18n, 19n];
    },
  };
  let originalModel;
  const view = Object.freeze({control, compiled, runDefinition: definition, selection,
    assertRuntimeCurrent() {calls.push('same current');}});
  const preparation = {
    modelPublicationCapacity() {assert.fail('No publication borrow during recovery selection');},
    prepareManagedModelRecoveryPlan(runtime, owner, identity, actualPlan, selected, model) {
      assert.strictEqual(runtime, moon); assert.strictEqual(owner, prepared); assert.strictEqual(identity, request);
      assert.strictEqual(actualPlan, plan); assert.strictEqual(selected, selection);
      assert.strictEqual(earlyMockInferPlans.get(prepared).model, model, 'Retain before the first Scope issuer');
      assert.strictEqual(model.compiled, compiled); assert.strictEqual(model.runDefinition, definition);
      originalModel = model;
      if (plural) {
        assert.deepEqual(model.budget, {maxReservations: 34, maxHoldings: 36, maxDelegations: 38});
        model.components.forEach((member, index) => {
          assert.strictEqual(member.group, model); assert.strictEqual(member.graph, graphs[index]);
          assert.strictEqual(member.selection, selection.components[index]);
        });
      }
      else assert.equal(model.budget.readRetainedBytes, 13n);
      calls.push('same Request Scope'); model.scope = scope;
      if (failAt === 'scope') throw cause;
      return view;
    },
  };
  function open(owner = prepared, actualPlan = plan, actualSelection = selection) {
    return clientNodePrepareRecoveredModel(owner, actualPlan, actualSelection,
      owner === prepared ? selection : undefined, owner === prepared ? restored : undefined,
      owner === prepared ? request : undefined, true,
      () => control.checkRestoredClientInferRunOwner(restored, owner),
      () => earlyMockInferPlans.get(owner), state => earlyMockInferPlans.set(owner, state),
      (group, release) => {
        const model = {prepared: owner, control, compiled: actualPlan.compiled,
          runDefinition: actualPlan.runDefinition, graph: actualSelection.graph,
          occurrence: actualSelection.occurrence, selection: actualSelection, scope: undefined, read: undefined,
          releaseAliases() {release(model, this);}};
        if (group) {
          model.components = Object.freeze(actualSelection.components.map(component => ({
            ...component, selection: component, group: model, scope: undefined, read: undefined})));
        }
        return model;
      },
      () => moon.clientProgramAcquisitionCount(owner),
      (count, model) => {
        assert.equal(count, 1);
        const projected = moon.clientProgramPreparedComposedInferBounds(model.occurrence, model.graph);
        const limits = moon.clientProgramComposedInferRetainedLimits(projected._0);
        model.budget = {readRetainedBytes: limits[2],
          maxReservations: Number(limits[6]), maxHoldings: Number(limits[7]), maxDelegations: Number(limits[8])};
      },
      model => preparation.prepareManagedModelRecoveryPlan(moon, owner, request, actualPlan, actualSelection, model),
      value => value.assertRuntimeCurrent());
  }
  return {prepared, plan, selection, view, calls, scope,
    model: () => originalModel ?? earlyMockInferPlans.get(prepared)?.model, open};
}

test('restored Model selection keeps the original Request and complete ordered graph inventory without another preparation', () => {
  for (const plural of [false, true]) {
    const f = fixture({plural});
    assert.strictEqual(f.open(), f.view); assert.strictEqual(f.open(), f.view);
    assert.equal(f.calls.filter(value => value === 'same Request Scope').length, 1);
    assert.equal(f.calls.filter(value => value === 'same restored original').length, 2);
    assert.equal(f.calls.filter(value => value === 'original bounds').length, plural ? 2 : 1);
    assert.throws(() => f.open({}, f.plan), /ForeignInstalledModelRecovery/u);
    assert.throws(() => f.open(f.prepared, {...f.plan, compiled: {}}), /ForeignInstalledModelRecovery/u);
    assert.throws(() => f.model().releaseAliases(), /InstalledModelCleanupPending/u);
  }
});

test('failed restored Scope retains its same partial parent and undefined primary without another issuer', () => {
  for (const cause of [undefined, new Error('OriginalScopeIssue')]) {
    const f = fixture({failAt: 'scope', cause});
    for (let attempt = 0; attempt < 2; attempt++) {
      let rejected = false;
      try {f.open();} catch (error) {rejected = true; assert.strictEqual(error, cause);}
      assert.equal(rejected, true);
    }
    assert.strictEqual(f.model().scope, f.scope);
    assert.equal(f.calls.filter(value => value === 'same Request Scope').length, 1);
    assert.equal(f.calls.filter(value => value === 'same restored original').length, 2);
    assert.throws(() => f.model().releaseAliases(), /InstalledModelCleanupPending/u);
    assert.notEqual(f.model().closed, true);
  }
});

test('failed restored budget projection is retained before Scope entry and cannot be selected again', () => {
  const cause = new Error('OriginalBoundsIssue'), f = fixture({failAt: 'bounds', cause});
  for (let attempt = 0; attempt < 2; attempt++) assert.throws(f.open, error => error === cause);
  assert.ok(f.model()); assert.equal(f.calls.filter(value => value === 'same Request Scope').length, 0);
  assert.equal(f.calls.filter(value => value === 'original bounds').length, 1);
});

test('single Model selection retains its exact checked Source coordinates before capture', () => {
  const occurrence = {}, coordinates = Object.freeze([Object.freeze([4, 6, 0])]);
  const original = Object.freeze({occurrence, sourceCoordinates: coordinates});
  let retained;
  assert.equal(clientNodeReuseModelSelection(retained, occurrence, true, coordinates), false);
  assert.strictEqual(clientNodeKeepModelSelection(original, true, value => {retained = value;}), original);
  assert.strictEqual(retained.sourceCoordinates, coordinates);
  assert.equal(clientNodeReuseModelSelection(retained, occurrence, true, coordinates), true);
  assert.throws(() => clientNodeReuseModelSelection(retained, occurrence, true,
    Object.freeze([Object.freeze([4, 6, 0])])), {code: 'ForeignInstalledModelSourceCoordinates'});
  assert.strictEqual(retained, original);
});
