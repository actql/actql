import assert from 'node:assert/strict';
import test from 'node:test';
import {installEffectContentFamily} from './installed-content-family.mjs';

// Actual family constructor and cleanup; Common, Store and authority ports
// remain explicit. This does not prove physical funding or a generated Run.
function fixture({constructorFailure, append} = {}) {
  const active = {}, compiled = {}, graph = {}, calls = [];
  let retained;
  const options = {
    moon: {clientProgramEffectAcquisitionCount: () => 0},
    control: {
      effectFamily(_prepared, selected, _bodies, _limits, port, activate) {
        assert.equal(selected, graph);
        calls.push('provider');
        assert.notEqual(retained, undefined, 'cleanup must transfer before the provider constructor');
        assert.equal(retained.cleanupPending(), true);
        assert.equal(port.cleanup(), false);
        if (constructorFailure !== undefined) throw constructorFailure;
        assert.equal(activate(active), true);
        return {};
      },
      familyPendingPiece(value) {
        assert.equal(value, active); return {revision: 1, piece: Buffer.from('original')};
      },
      familyAcknowledgePiece() {return true;},
    },
    publications: {checkedClientSerializationGenerationLimits(value, selected) {
      assert.equal(value, compiled); assert.equal(selected, graph);
      return {maxRows: 1, maxBytes: 32};
    }},
    bodies: {}, prepared: {}, plan: {compiled, serializationGraph: graph,
      runDefinition: {wire: '{"valid_until":"2099-01-01T00:00:00.000Z"}'}},
    principalId: 'principal', ownerPrincipal: 'principal',
    storeAuthorityCid: 'store', now: () => '2026-10-27T00:00:00.000Z', authorize: () => true,
    store: {storeAuthorityCid: 'store', status: () => ({closed: false}),
      createPreparedObjectWriter() {
        return {append: append ?? (() => {}), cancel() {calls.push('writer-cancel');},
          status: () => ({reservationHeld: false, custodyPending: false, cleanupPending: false})};
      }},
    outputLimits: {},
    retainCleanup(value) {calls.push('retain'); retained = value;},
  };
  return {options, calls, retained: () => retained};
}

test('Content provider constructor failure retains its original cleanup before throwing', async () => {
  const original = new Error('original provider constructor failure');
  const f = fixture({constructorFailure: original});
  assert.throws(() => installEffectContentFamily(f.options), error => error === original);
  assert.deepEqual(f.calls, ['retain', 'provider']);
  const cleanup = f.retained();
  assert.equal(Object.isFrozen(cleanup), true);
  assert.equal(cleanup.cleanupPending(), true);
  assert.equal(await cleanup.cleanup(), true);
  assert.equal(cleanup.cleanupPending(), false);
});

test('retained Content cleanup joins the same pending append before reporting completion', async () => {
  let entered, release;
  const started = new Promise(resolve => {entered = resolve;});
  const pending = new Promise(resolve => {release = resolve;});
  const f = fixture({append() {entered(); return pending;}});
  const owner = installEffectContentFamily(f.options), cleanup = f.retained();
  assert.equal(owner.cleanup, cleanup.cleanup);
  assert.equal(owner.close, cleanup.close);
  assert.equal(owner.cleanupPending, cleanup.cleanupPending);
  const work = assert.rejects(owner.handlePause({status: 'settling', slot: 0}),
    {message: 'ContentPieceAcknowledgementRejected'});
  await started;
  let finished = false;
  const closing = cleanup.cleanup().then(value => {finished = true; return value;});
  await Promise.resolve();
  assert.equal(finished, false);
  assert.equal(cleanup.cleanupPending(), true);
  release();
  await work;
  assert.equal(await closing, true);
  assert.equal(cleanup.cleanupPending(), false);
  assert.deepEqual(f.calls, ['retain', 'provider', 'writer-cancel']);
});
