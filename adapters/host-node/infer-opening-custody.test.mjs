// Adapter fault injection uses explicit Core/Store ports. The real dispatch
// supervisor must retain the actual returned Infer owner, not replay opening.
import {inferCleanupRuntime} from './fixtures/infer-cleanup-runtime.fixture.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import * as cancellationMoon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {installNodeClientDispatchOwner} from './client-dispatch-owner.mjs';
import {installNodeInferRun} from './installed-infer-run.mjs';

for (const boundary of ['preparation', 'holding-confirmation']) {
  test(`installed Model restoration retains original captured Content cleanup after ${boundary} failure`, async () => {
    // Physical ports are fault doubles. This covers the actual installed
    // composition's handoff; actual Store/Source gates have receiving fixtures.
    const preparedProgram = {}, graph = {}, definition = 'captured-definition';
    const plan = {kind: 'infer', inferGraph: graph,
      runDefinition: {identity: definition, wire: '{"run_id":"captured-run"}'}};
    const token = {available: true, snapshot: {callScopeSnapshotWire: '{"sources":[]}'}};
    const record = {inventory: {taskIndex: 0}};
    const original = Object.freeze({entries: []});
    const primary = Object.assign(new Error(`Fixture${boundary}`), {code: 'FixtureCapturedRecoveryFailure'});
    let owner, receivingAttempts = 0, childCleanups = 0, released = 0, cleanupAllowed = false;
    const receiving = {}, contentStore = {}, ledger = {};
    const control = {checkRestoredClientInferRunOwner() {}};
    const selection = {graph, restoredRun: {graph, compiled: plan.compiled, runDefinition: plan.runDefinition}};
    const restored = {
      control, compiled: plan.compiled, runDefinition: plan.runDefinition, selection,
      retain() {}, retire: async () => true, assertRuntimeCurrent() {},
      restoreRead: () => ({}), sourceLedger: () => ledger,
    };
    const modelController = {discover: () => [record], prime: async () => token,
      state: () => ({slots: []}), savedScope: () => ({}),
      capturedContent(actual, runDefinitionCid) {
        assert.equal(actual, token); assert.equal(runDefinitionCid, definition); return original;
      },
      capturedContentBinding() { return undefined; },
      release(actual) { assert.equal(actual, token); if (token.available) { token.available = false; released++; } },
    };
    const runInfer = installNodeInferRun({moon: {...inferCleanupRuntime, clientProgramInferPlanBoundary: () => ({_0: 0}),
      clientProgramTaskCount: () => 1, clientProgramAcquisitionCount: () => 0},
      core: {publicationControl: control}, selections: new Map([[preparedProgram, selection]]), modelController,
      prepareModelRecoveryPlan: () => restored,
      borrowModelContentStore: async () => contentStore,
      runContent: {async recoverKeyed({inputToken, keyedSource, store, ledger: originalLedger, retainExecution}) {
        assert.equal(inputToken, token);
        assert.equal(keyedSource, receiving);
        assert.equal(store, contentStore);
        assert.equal(originalLedger, ledger);
        receivingAttempts++;
        retainExecution({cleanupPending: () => !cleanupAllowed,
          async cleanup() { childCleanups++; return cleanupAllowed; }});
        throw primary;
      }}});
    await assert.rejects(runInfer({preparedProgram, plan, store: {}, principalId: 'fixture', existingModel: record,
      async prepareKeyedRecovery() {
        if (boundary === 'preparation') throw primary;
        return receiving;
      },
      signal: new AbortController().signal, retainExecution: value => { assert.equal(owner, undefined); owner = value; }}),
    error => error === primary);
    assert.ok(owner);
    if (boundary === 'preparation') {
      assert.equal(await owner.cleanup(), true);
      assert.equal(receivingAttempts, 0);
    } else {
      assert.equal(await owner.cleanup(), false);
      assert.equal(owner.cleanupPending(), true);
      cleanupAllowed = true;
      assert.equal(await owner.cleanup(), true);
      assert.equal(receivingAttempts, 1, 'cleanup retries the retained child, never restoration or acquisition');
      assert.equal(childCleanups, 2);
    }
    assert.equal(owner.cleanupPending(), false);
    assert.equal(released, 1);
  });
}

for (const [boundary, immediateCleanup] of [
  ...['call-entry', 'send-mask', 'quantity', 'suffix', 'preflight', 'egress'].map(name => [name, false]),
  ['quantity', true],
]) {
  test(`installed INFER transfers the original input owner before failed ${boundary} binding${immediateCleanup ? ' with immediate cleanup' : ''}`, async () => {
    const cause = {boundary, refusal: 'FixtureAdmissionRefused'};
    const active = {}, preparedProgram = {}, graph = {};
    const ref = {runDefinitionCid: 'opening-definition'};
    const plan = {kind: 'infer', inferGraph: graph, runDefinition: {wire: '{"run_id":"opening-run"}'}};
    const token = {available: true, snapshot: {binding: 'binding', rows: [],
      descriptorWire: 'descriptor', callScopeSnapshotWire: '{"sources":[]}'}};
    const record = {inventory: {taskIndex: 0}};
    const frame = Object.freeze({cancellationRequested: false, revision: 1,
      runDefinition: plan.runDefinition});
    let originalFailure;
    let started = 0, stopConfirmed = immediateCleanup, cleanupAllowed = immediateCleanup, reclaimed = false;
    let releases = 0, bindings = 0;
    const stopped = [];
    const bind = name => {
      bindings++;
      return name === boundary ? {$tag: 0, _0: cause} : {$tag: 1, _0: undefined};
    };
    const moon = {
    ...inferCleanupRuntime,
      clientProgramInferPlanBoundary: () => ({_0: 0}),
      clientProgramStartRestoredInferInput() { started++; return {$tag: 1, _0: active}; },
      clientProgramRequireInferCallEntry: () => bind('call-entry'),
      clientProgramRestrictInferSendSlots: () => bind('send-mask'),
      clientProgramBindInferQuantityCapacity: () => bind('quantity'),
      clientProgramBindInferComputeSuffix: () => bind('suffix'),
      clientProgramBindInferPhysicalPreflight: () => bind('preflight'),
      clientProgramBindInferEgress: () => bind('egress'),
      clientProgramCancelInferExecution(value) { assert.equal(value, active); },
      clientProgramAdvanceInferExecution(value) {
        assert.equal(value, active);
        return {$tag: 1, _0: stopConfirmed ? 'stopped' : 'waiting'};
      },
      clientProgramInferExecutionPollKind: value => value,
      clientProgramInferExecutionStopped: () => stopConfirmed,
      clientProgramCleanupInferExecution(value) {
        assert.equal(value, active);
        reclaimed = cleanupAllowed;
        return {$tag: 1, _0: reclaimed};
      },
    };
    const control = {runDefinitionRunId: () => 'opening-run',
      runCancellationConfirmed: runtimeCore(cancellationMoon).publicationControl.runCancellationConfirmed};
    const modelController = {discover: () => [record], prime: async () => token,
      capturedContent(actual) { assert.equal(actual, token); return undefined; },
      capturedContentBinding() { return undefined; },
      state: () => ({slots: []}), savedScope: () => ({}),
      release(actual) {
        assert.equal(actual, token);
        assert.equal(reclaimed, true, 'cannot evict before actual Core cleanup');
        if (token.available) { token.available = false; releases++; }
      },
      open() { assert.fail('binding refusal cannot authorize Model dispatch'); },
    };
    const selected = {graph, step: 0, provider() { assert.fail('provider must not run'); },
      computeSuffix: {}, physicalPreflight() { assert.fail('preflight must not execute'); },
      egressAdmission: {}, quantityCapacity: {
        limits: {tokens: 1n, costUnits: 0n, durationMs: 1n},
        perAttempt: {tokens: 1n, costUnits: 0n, durationMs: 1n}}};
    const runInfer = installNodeInferRun({moon, core: {publicationControl: control},
      selections: new Map([[preparedProgram, selected]]), modelController});
    const owner = installNodeClientDispatchOwner({moon, control,
      journal: {reservePhysicalStart: () => true,
        lookupRunDefinition(actual, _moon, _control, original) {
          assert.strictEqual(actual, ref);
          if (original !== undefined) assert.strictEqual(original, frame);
          return frame;
        }, lookupReconciliationState: () => undefined,
        markPhysicalClose: (...args) => stopped.push(args),
        markPreDispatchFailure() { assert.fail('an input owner already exists'); }},
      store: {confirmCommittedIndex: async () => undefined},
      startRun: async () => ({kind: 'reserved', ref}), hostConnection: () => true,
      planFor: () => plan, async runInfer(input) {
        try {return await runInfer(input);}
        catch (error) {originalFailure = error; throw error;}
      }, namespaceId: 'opening-namespace'});
    await owner.start({preparedProgram, principalId: 'owner', connection: {}, requestId: 'opening-request'},
      {}, {ref, runDefinition: plan.runDefinition, dispatchReserved: false, cancellationRequested: false}, {});
    await owner.operation(ref);
    assert.equal(originalFailure?.code, 'MoonBitHostFailure');
    assert.strictEqual(originalFailure?.cause, cause);
    if (immediateCleanup) {
      await owner.drain();
      assert.equal(started, 1);
      assert.equal(releases, 1);
      assert.deepEqual(stopped, [[ref, 'failed', frame]]);
      return;
    }
    const assertPending = error => {
      assert.equal(error.code, 'ClientDispatchCleanupPending');
      assert.equal(error.failures[0].primary.code, 'MoonBitHostFailure');
      assert(!Object.hasOwn(error.failures[0].primary, 'cause'));
      return true;
    };
    await assert.rejects(owner.drain(), assertPending);
    const originalBindings = bindings;
    assert.equal(token.available, true);
    assert.deepEqual(stopped, []);
    stopConfirmed = true;
    await assert.rejects(owner.drain(), assertPending);
    assert.equal(releases, 0, 'physical stop alone does not release retained input');
    cleanupAllowed = true;
    await owner.drain();
    assert.equal(releases, 1);
    assert.equal(started, 1);
    assert.equal(bindings, originalBindings, 'cleanup cannot replay a rejected binding');
    assert.deepEqual(stopped, [[ref, 'failed', frame]]);
  });
}
