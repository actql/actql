import assert from 'node:assert/strict';
import './installed-host-fenced-close.test.mjs';
import test from 'node:test';
import {retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';

test('initialization does not discard an unresolved primary cleanup owner',
  async () => {
    let closed = 0;
    const primary = Object.assign(new Error('PendingInitialization'),
      {cleanupPending: true});
    const failure = await retainInstalledHostInitializationFailure(primary,
      {journal: {close() { closed++; }}});
    assert.equal(failure.cleanupPending, true);
    assert.equal(closed, 0);
    await failure.cleanupHandle.retry();
    assert.equal(closed, 0);
    assert.equal(failure.cleanupPending, true);
  });

test('publication returns the Source profile before retrying the owning Journal',
  async () => {
    const primary = new Error('InitializationFailure');
    const sourceFailure = new Error('SourceCloseFailure');
    const journalFailure = new Error('JournalCloseFailure');
    let sourceReady = false, journalReady = false;
    const calls = [];
    const source = await retainInstalledHostInitializationFailure(primary, {
      sourceProfile: {close() {
        calls.push('source');
        if (!sourceReady) throw sourceFailure;
      }},
    });
    const heldJournal = {
      journal: {close() {
        calls.push('journal');
        if (!journalReady) throw journalFailure;
      }},
    };
    const failure = await retainInstalledHostInitializationFailure(source, heldJournal);
    heldJournal.journal = {close() {assert.fail('Replaced original Journal');}};
    assert.equal(failure.cause, primary);
    assert.equal(failure.primaryFailure, primary);
    assert.deepEqual(calls, ['source', 'source']);
    assert.ok(failure.cleanupErrors.some(item => item.error === sourceFailure));
    assert.equal(failure.cleanupPending, true);
    sourceReady = true;
    const pending = await failure.cleanupHandle.retry();
    assert.deepEqual(pending.owners, ['journal']);
    assert.equal(pending.errors.at(-1).error, journalFailure);
    journalReady = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(failure.cleanupPending, false);
    await failure.cleanupHandle.retry();
    assert.deepEqual(calls, ['source', 'source', 'source', 'journal', 'journal']);
  });
