// Real Checkpoint authorization owners, including a callback that outlives its
// timeout. The Site composition cases below isolate cleanup from apply setup.
import assert from 'node:assert/strict';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {installedEffectAuthorizationFixture} from './fixtures/installed-effect-authorization.fixture.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;
const tuple = {connection: 'reference', resource: 'records'};
async function fixture(t, decide) {
  const installed = await installedEffectAuthorizationFixture(moon, {decide});
  t.after(() => installed.close());
  return installed.open('commit-cleanup');
}

for (const reason of ['timeout', 'abort']) {
  test(`Effect authorization retains its real commit callback after ${reason}`, async t => {
    let settle, started, decisionSignal, calls = 0;
    const pending = new Promise(resolve => { settle = resolve; });
    const entered = new Promise(resolve => { started = resolve; });
    const gate = await fixture(t, (_view, {signal}) => {
      calls++; decisionSignal = signal; started(); return pending;
    });
    t.after(async () => { settle({decision: 'unavailable'}); await new Promise(setImmediate); gate.close(); });
    const abort = new AbortController();
    if (reason === 'timeout') t.mock.timers.enable({apis: ['setTimeout']});
    const operation = gate.authorize('effect_commit', {...tuple, operation: 'effect'},
      {subjectCid: cid('2'), signal: abort.signal});
    await entered;
    if (reason === 'timeout') t.mock.timers.tick(30_000);
    else abort.abort();
    const decision = await operation;
    assert.equal(decision.action, 'failure');
    assert.equal(decision.reason, reason === 'timeout' ? 'timeout' : 'unavailable');
    assert.equal(decisionSignal.aborted, true);
    assert.equal(gate.close(), false, 'abort is not physical callback completion');
    assert.equal(gate.cleanupPending(), true);
    assert.equal(gate.cleanup(), false);
    await assert.rejects(gate.authorize('effect_commit', {...tuple, operation: 'effect'},
      {subjectCid: cid('2')}), {code: 'AuthorizationDecisionScopeClosed'});
    settle({decision: 'unavailable'});
    await new Promise(setImmediate);
    assert.equal(gate.cleanup(), true);
    assert.equal(gate.cleanupPending(), false);
    assert.equal(gate.close(), true);
    assert.equal(calls, 1, 'cleanup never opens another decision');
  });
}

for (const boundary of ['acquisition', 'effect_commit']) {
  test(`Effect authorization keeps the unfinished ${boundary} scope after its sibling closes`, async t => {
    let settle, started;
    const pending = new Promise(resolve => { settle = resolve; });
    const entered = new Promise(resolve => { started = resolve; });
    const gate = await fixture(t, view => {
      if (view.boundary !== boundary) return {decision: 'permit',
        subject: view.subject, authority: 'reviewer'};
      started(); return pending;
    });
    t.after(async () => { settle({decision: 'unavailable'}); await new Promise(setImmediate); gate.close(); });
    const other = boundary === 'acquisition' ? 'effect_commit' : 'acquisition';
    assert.equal((await gate.authorize(other, {...tuple,
      operation: other === 'acquisition' ? 'read' : 'effect'}, {subjectCid: cid('2')})).action,
    'dispatch');
    const operation = gate.authorize(boundary, {...tuple,
      operation: boundary === 'acquisition' ? 'read' : 'effect'}, {subjectCid: cid('2')});
    await entered;
    assert.equal(gate.close(), false);
    await assert.rejects(operation, {code: 'AuthorizationDecisionScopeClosed'});
    assert.equal(gate.cleanup(), false);
    settle({decision: 'unavailable'});
    await new Promise(setImmediate);
    assert.equal(gate.cleanup(), true);
    assert.equal(gate.cleanupPending(), false);
  });
}
