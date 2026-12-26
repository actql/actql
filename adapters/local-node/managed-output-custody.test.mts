import assert from 'node:assert/strict';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js';
import {checked, type SynchronousResultCheck} from '../host-common/runtime-result.mjs';
import {beginManagedFailureProgress, settleFailedManagedOperations} from
  '../host-common/managed-failure.mjs';
import type {ManagedFailure} from '../host-common/managed-failure.mjs';

for (const boundary of ['blocked', 'unsigned-blocked', 'stalled', 'reblocked', 'error']) {
  test(`original failure retry retains ${boundary} cleanup without a release ACK`, async () => {
    let attempts = 0, cursor = 0n, blocked = true;
    const primary = new Error('OriginalRetentionRefusal');
    const cleanupError = new Error('OriginalCleanupRefusal');
    const operations = {
      close() {},
      settle() { return {$tag: 1, _0: undefined}; },
      cleanup_refresh() {
        attempts++;
        if (boundary === 'error' && !blocked) throw cleanupError;
        if (!blocked && boundary !== 'stalled') cursor += 64n;
        return false;
      },
      cleanup_local_continuation() {
        if (blocked) return boundary === 'unsigned-blocked' ? (1n << 64n) - 1n : -1n;
        return cursor;
      },
      advance() { assert.fail('cleanup cannot restart Compute'); },
    };
    const failure = settleFailedManagedOperations(
      operations, checked as SynchronousResultCheck, primary, beginManagedFailureProgress(moon, true, false),
    ) as ManagedFailure;
    const handle = failure.cleanupHandle;
    if (boundary !== 'blocked' && boundary !== 'unsigned-blocked') blocked = false;
    if (boundary === 'reblocked') setTimeout(() => { blocked = true; }, 0);
    const before = attempts;
    const result = await handle.retry();
    assert.equal(result.pending, true);
    assert.equal(handle.status().pending, true);
    assert.ok(attempts - before <= 2, 'a stalled, revoked or error-bearing witness is not polled');
    assert.equal(failure.primaryFailure, primary);
    assert.equal(failure.cleanupHandle, handle);
    if (boundary === 'error') assert.ok(result.errors.includes(cleanupError));
  });
}
