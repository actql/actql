import assert from 'node:assert/strict';

const resourceKeys = [
  'heldBytes', 'reservedTransferBytes',
  'reservedRetentionBytes', 'reservedExecutionBytes',
];

function assertReclaimed(usage) {
  for (const key of resourceKeys) assert.equal(usage[key], 0n, key);
}

function assertHostFailure(action) {
  assert.throws(action, error => error?.code === 'MoonBitHostFailure');
}

// The pack harness supplies the linked external runtime, its generated
// installer, and the shared projections for ledger counters and replies.
// No private scheduler, output constructor, or settlement callback is supplied.
export async function verifyExternalComputeFixture({
  moon,
  installStrategyContributions,
  ledgerUsageSnapshot,
  checked,
}) {
  const nextTask = setup => checked(moon.strategyHostNext(setup));
  const usage = setup => ledgerUsageSnapshot(moon.strategyHostUsage(setup));
  const scenarios = new Set();
  const results = [];
  const prepare = () => {
    const scenario = checked(moon.prepareScenario());
    scenarios.add(scenario);
    const setup = moon.subsetHost(scenario);
    assert.deepEqual(moon.strategyHostModules(setup), ['external_numeric']);
    return {scenario, setup};
  };
  const entries = setup => {
    const installed = installStrategyContributions(moon, setup, checked, {});
    assert.equal(installed.length, 1);
    assert.equal(installed[0].registration,
      moon.strategyModule_external_numeric_Registration(setup));
    return installed;
  };
  const close = ({scenario, setup}) => {
    moon.closeScenario(scenario);
    scenarios.delete(scenario);
    assertReclaimed(usage(setup));
  };

  try {
    // The expected indexes are observations. Only the configured MoonBit
    // Host selects tasks and admits their original completion tickets.
    for (const scope of ['installed-adapter', 'typed-dispatch']) {
      const owned = prepare();
      const {setup} = owned;
      const [adapter] = entries(setup);
      const outputs = [];
      for (const expected of [1, 2, 3]) {
        const task = nextTask(setup);
        assert.ok(task != null);
        assert.equal(moon.strategyHostTask(task), expected);
        assert.equal(moon.strategyHostRegistration(task), adapter.registration);
        if (scope === 'installed-adapter') {
          const {diagnostic} = await adapter.run(task);
          assert.equal(diagnostic.realization, 'external-numeric');
        } else {
          checked(moon.strategyModule_external_numeric_Dispatch(setup, task, () => true));
        }
        assert.equal(moon.strategyHostTaskCompleted(setup, expected), true);
        const output = moon.strategyHostOutput(setup, expected);
        assert.equal(moon.outputAvailable(output), true);
        outputs.push(output);
      }
      assert.equal(moon.strategyHostFinished(setup), true);
      assert.ok(nextTask(setup) == null);
      assert.equal(moon.outputRows(outputs[2]), 1);
      const rows = [{id: moon.outputValue(outputs[2])}];
      assert.deepEqual(rows, [{id: 3}]);
      close(owned);
      for (const output of outputs) assert.equal(moon.outputAvailable(output), false);
      results.push({case: scope, computeTasks: outputs.length, rows, reclaimed: true});
    }

    // The real generated selector must reject an unknown or repeated name
    // before any module factory can obtain a registration.
    for (const keys of [['uninstalled'], ['external_numeric', 'external_numeric']]) {
      const owned = prepare();
      assert.throws(() => installStrategyContributions(
        {strategyHostModules: () => keys}, owned.setup, checked, {},
      ), /Configured module has no unique Node implementation/);
      assert.equal(moon.strategyHostTaskCompleted(owned.setup, 1), false);
      close(owned);
      results.push({case: 'invalid-module-selection', keys, refused: true, reclaimed: true});
    }

    // A real task prepared by A must not enter B's exact typed channel. Refusal
    // must leave A's unconsumed task usable once and reject its later replay.
    {
      const a = prepare();
      const b = prepare();
      assert.notEqual(
        moon.strategyModule_external_numeric_Registration(a.setup),
        moon.strategyModule_external_numeric_Registration(b.setup),
      );
      const task = nextTask(a.setup);
      assert.ok(task != null);
      assert.equal(moon.strategyHostTask(task), 1);
      assertHostFailure(() => checked(
        moon.strategyModule_external_numeric_Dispatch(b.setup, task, () => true),
      ));
      assert.equal(moon.strategyHostTaskCompleted(a.setup, 1), false);
      assert.equal(moon.strategyHostTaskCompleted(b.setup, 1), false);
      checked(moon.strategyModule_external_numeric_Dispatch(
        a.setup, task, () => true,
      ));
      assert.equal(moon.strategyHostTaskCompleted(a.setup, 1), true);
      assert.equal(moon.strategyHostTaskCompleted(b.setup, 1), false);
      const output = moon.strategyHostOutput(a.setup, 1);
      assert.equal(moon.outputAvailable(output), true);
      const beforeReplay = usage(a.setup);
      assertHostFailure(() => checked(
        moon.strategyModule_external_numeric_Dispatch(a.setup, task, () => true),
      ));
      assert.deepEqual(usage(a.setup), beforeReplay);
      close(a);
      close(b);
      assert.equal(moon.outputAvailable(output), false);
      results.push({case: 'foreign-host-and-replay', refused: true,
        ownTaskSucceeded: true, reclaimed: true});
    }

    // A denied completion permit reaches the existing common completion owner.
    // Synchronous evaluation can settle, but it cannot publish a task output.
    {
      const owned = prepare();
      const task = nextTask(owned.setup);
      assert.ok(task != null);
      let permitChecks = 0;
      assertHostFailure(() => checked(
        moon.strategyModule_external_numeric_Dispatch(owned.setup, task, () => {
          permitChecks++;
          return false;
        }),
      ));
      assert.equal(permitChecks, 1);
      assert.equal(moon.strategyHostTaskCompleted(owned.setup, 1), false);
      assert.ok(moon.strategyHostOutput(owned.setup, 1) == null);
      const deniedUsage = usage(owned.setup);
      assert.equal(deniedUsage.reservedTransferBytes, 0n);
      assert.equal(deniedUsage.reservedRetentionBytes, 0n);
      assert.equal(deniedUsage.reservedExecutionBytes, 0n);
      close(owned);
      results.push({case: 'denied-completion', refused: true, reclaimed: true});
    }

    // Stop with a real outstanding ticket. Even a late adapter invocation
    // cannot regain authority to execute it or publish an output.
    {
      const owned = prepare();
      const [adapter] = entries(owned.setup);
      const task = nextTask(owned.setup);
      assert.ok(task != null);
      moon.strategyHostStop(owned.setup);
      let permitChecks = 0;
      await assert.rejects(adapter.run(task, undefined, {
        isAvailable() { permitChecks++; return true; },
      }), {code: 'MoonBitHostFailure'});
      assert.equal(permitChecks, 0);
      assert.equal(moon.strategyHostTaskCompleted(owned.setup, 1), false);
      assert.ok(moon.strategyHostOutput(owned.setup, 1) == null);
      close(owned);
      results.push({case: 'cancel-before-dispatch', permitChecks, reclaimed: true});
    }

    return Object.freeze(results);
  } finally {
    for (const scenario of scenarios) moon.closeScenario(scenario);
  }
}
