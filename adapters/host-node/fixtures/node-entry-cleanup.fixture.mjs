import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';

// Replace only the existing Strategy boundary and observe what the Node entry forwards.
export async function checkNodeEntryCleanupBoundary({publicResult}) {
  const setup = {}, holder = {}, owner = {}, contributions = [], installed = {};
  const signal = new AbortController().signal;
  let loads = 0, installs = 0, handoffs = 0, effectChecks = 0;
  const cleanup = Object.freeze({preparationHolder: holder, retainPreflightCleanup(actual) {
    assert.strictEqual(actual, owner);
    handoffs++;
  }});
  const poison = {preparationHolder: {}, retainPreflightCleanup() {
    assert.fail('Program options cannot replace installed custody');
  }};
  const moon = {
    strategyRemoteManagedOutputEvidenceKind: () => 'fixture metadata',
    strategyHostHasEffects(actual) {
      assert.strictEqual(actual, setup);
      effectChecks++;
      return false;
    },
    strategyHostConfigureManagedIdentity(actual, publishCheckedResults) {
      assert.strictEqual(actual, setup);
      assert.equal(publishCheckedResults, publicResult);
      return true;
    },
    strategyHostRequireActivation(actual) {assert.strictEqual(actual, setup);},
  };
  const mode = publicResult ? 'public' : 'internal';
  const key = `actql.test.node-entry-original-cleanup.${mode}`;
  const target = new URL(`../entry.mjs?nominal-node-entry=${mode}`, import.meta.url).href;
  const strategy = 'data:text/javascript,' + encodeURIComponent(
    `export const runInstalledStrategy = facts => globalThis[Symbol.for(${JSON.stringify(key)})](facts);`);
  const hooks = registerHooks({resolve(specifier, context, next) {
    if (context.parentURL === target && specifier === '../host-common/strategy.mjs') {
      return {url: strategy, shortCircuit: true};
    }
    return next(specifier, context);
  }});
  globalThis[Symbol.for(key)] = facts => {
    assert.strictEqual(facts.setup, setup);
    assert.strictEqual(facts.control.signal, signal);
    assert.strictEqual(facts.runtime.contributions, contributions);
    assert.strictEqual(facts.cleanup.preparationHolder, holder);
    assert.strictEqual(facts.cleanup.retainPreflightCleanup, cleanup.retainPreflightCleanup);
    facts.cleanup.retainPreflightCleanup(owner);
    return installed;
  };
  try {
    const {createNodeHostEntry} = await import(target);
    const entry = createNodeHostEntry(async () => {loads++; return moon;},
      (runtime, actual, _check, _config, actualSignal) => {
        assert.strictEqual(runtime, moon);
        assert.strictEqual(actual, setup);
        assert.strictEqual(actualSignal, signal);
        installs++;
        return contributions;
      });
    const run = publicResult ? entry.runCapturedStrategy : entry.runCapturedInternalStrategy;
    assert.equal(loads, 0);
    assert.strictEqual(await run(setup, {cleanup: poison}, signal, undefined, cleanup), installed);
    assert.strictEqual(await run(setup, {cleanup: poison}, signal, undefined, cleanup), installed);
    assert.deepEqual([loads, installs, handoffs], [1, 2, 2]);
    assert.equal(effectChecks, publicResult ? 2 : 0);
  } finally {
    hooks.deregister();
    delete globalThis[Symbol.for(key)];
  }
}
