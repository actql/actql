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

test('initialization keeps its primary error and retries independent closes',
  async () => {
    const primary = new Error('InitializationFailure');
    const journalFailure = new Error('JournalCloseFailure');
    const storeFailure = new Error('StoreCloseFailure');
    let retry = false;
    const calls = [];
    const failure = await retainInstalledHostInitializationFailure(primary, {
      journal: {close() {
        calls.push('journal');
        if (!retry) throw journalFailure;
      }},
      store: {async close() {
        calls.push('store');
        if (!retry) throw storeFailure;
      }},
    });
    assert.equal(failure.cause, primary);
    assert.equal(failure.primaryFailure, primary);
    assert.deepEqual(calls, ['journal', 'store']);
    assert.deepEqual(failure.cleanupErrors.map(item => item.error),
      [journalFailure, storeFailure]);
    assert.equal(failure.cleanupPending, true);
    retry = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(failure.cleanupPending, false);
    await failure.cleanupHandle.retry();
    assert.deepEqual(calls, ['journal', 'store', 'journal', 'store']);
  });

test('Source profile and Journal initialization cleanup retain independent owners',
  async () => {
    const primary = new Error('SourceInstallationFailed');
    let retry = false;
    const calls = [];
    const failure = await retainInstalledHostInitializationFailure(primary, {
      sourceProfile: {close() {
        calls.push('source');
        if (!retry) throw new Error('SourceCloseFailed');
      }},
      journal: {close() {
        calls.push('journal');
        if (!retry) throw new Error('JournalCloseFailed');
      }},
    });
    assert.equal(failure.primaryFailure, primary);
    assert.deepEqual(calls, ['source', 'journal']);
    assert.deepEqual(failure.cleanupHandle.status().owners,
      ['source-profile', 'journal']);
    retry = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.deepEqual(calls, ['source', 'journal', 'source', 'journal']);
  });
