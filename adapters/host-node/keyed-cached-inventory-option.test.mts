import assert from 'node:assert/strict';
import test from 'node:test';
import {runtimeCore} from '../host-common/runtime-core.mjs';

// Actual runtimeCore consumer with explicit Core ports. The selected compiled
// export returns a raw Array for Some and undefined for None.
function fixture({cached, currentFailure}: {cached?: () => unknown; currentFailure?: object} = {}) {
  const original = {}, lookup = {}, retention = {}, issued = {}, invocation = {};
  const parent = {}, prepared = {}, request = {}, plan = {}, host = {};
  const body = {}, calls: string[] = [];
  const core = runtimeCore({
    strategyRemoteManagedOutputEvidenceKind: () => 'component metadata',
    strategyPublicationSeal: () => ({$tag: 1, _0: retention}),
    strategyPublicationContractName: () => 'result_retention_policy',
    strategyPublicationContractIdentityField: () => 'policy_cid',
    strategyPublicationContractIdentity: () => 'retention',
    strategyPublicationContractJson: () => '{}',
    clientProgramPrepareInstalledEffectKeyedSourceUnit(...args: unknown[]) {
      assert.deepEqual(args.slice(0, 7), [parent, prepared, request, plan, host, lookup, retention]);
      calls.push('current-original');
      return currentFailure ? {$tag: 0, _0: currentFailure} : {$tag: 1, _0: issued};
    },
    clientProgramEffectKeyedCachedDependencyBodies(...args: unknown[]) {
      assert.deepEqual(args, [original, lookup, retention]); calls.push('borrow');
      return cached === undefined ? [body] : cached();
    },
    clientProgramEffectDependencyBodyKind(value: unknown) {assert.strictEqual(value, body); calls.push('project'); return 'source_contract';},
    clientProgramEffectDependencyBodyCid(value: unknown) {assert.strictEqual(value, body); return 'source';},
    clientProgramEffectDependencyBodyJson(value: unknown) {assert.strictEqual(value, body); return '{"same":true}';},
    clientProgramEffectKeyedSourceUnitMetadataBodies(value: unknown) {assert.strictEqual(value, issued); return [];},
    clientProgramEffectKeyedSourceUnitInvocation(value: unknown) {assert.strictEqual(value, issued); return invocation;},
  }).publicationControl;
  const limits = {maxWireBytes: 4096, maxNodes: 1024, maxDepth: 64};
  const view = core.seal('result_retention_policy', '{}', limits);
  return {calls, invocation, run: () => core.prepareInstalledEffectKeyedSourceUnit(
    parent, prepared, request, plan, host, original, lookup, view, limits, true)};
}

test('keyed Source borrows the raw Some inventory after original Core current checks', () => {
  const f = fixture(), value = f.run();
  assert.deepEqual(f.calls, ['current-original', 'borrow', 'project']);
  assert.strictEqual(value.invocation, f.invocation);
  assert.deepEqual(value.bodies, [{kind: 'source_contract', cid: 'source', wire: '{"same":true}'}]);
  assert.equal(Object.isFrozen(value.bodies), true);
  assert.equal(value.catalogDeferred, true);
});

test('keyed Source distinguishes an empty Some inventory from None', () => {
  const f = fixture({cached: () => []});
  assert.deepEqual(f.run().bodies, []);
  assert.deepEqual(f.calls, ['current-original', 'borrow']);
});

test('keyed Source rejects None and values outside the compiled Array shape', () => {
  for (const cached of [undefined, null, {$tag: 0}, {$tag: 1, _0: []}, {buf: [], len: 0}]) {
    const f = fixture({cached: () => cached});
    assert.throws(f.run, /OriginalEffectKeyedInventoryUnavailable/);
    assert.deepEqual(f.calls, ['current-original', 'borrow']);
  }
});

test('keyed Source preserves original Core refusal before borrowing or projecting inventory', () => {
  const currentFailure = {}, f = fixture({currentFailure});
  assert.throws(f.run, error => error instanceof Error && error.cause === currentFailure);
  assert.deepEqual(f.calls, ['current-original']);
});
