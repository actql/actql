import assert from 'node:assert/strict';
import test from 'node:test';
import {retainInstalledRuntimeOpening} from './installed-host-cleanup.mjs';

type OpeningFailure = Awaited<ReturnType<
  typeof import('./installed-host-cleanup.mjs').retainInstalledHostInitializationFailure>>;

const openFailure = (code: string, cause: unknown) => Object.assign(new Error(code, {cause}), {code});

test('a refused Site opening without a Runtime leaves no loan to return', async () => {
  const refusal = {code: 'LocalHostOpeningUnavailable', cause: new Error('Account refused')};
  let returns = 0;
  const opened = retainInstalledRuntimeOpening({$tag: 0, _0: {$tag: 0, _0: refusal}}, async () => {
    returns++;
    return {$tag: 1, _0: undefined};
  }, openFailure);
  await assert.rejects(opened, (failure: Error & {code: string}) => {
    assert.equal(failure.code, refusal.code);
    assert.equal(failure.cause, refusal.cause);
    assert.equal('cleanupHandle' in failure, false);
    return true;
  });
  assert.equal(returns, 0);
});

test('failed Site opening joins concurrent retries on the original Runtime return',
  {timeout: 5000}, async () => {
    const original = {};
    const refusal = {code: 'LocalHostOpeningUnavailable', cause: new Error('Site opening failed')};
    const pending = new Error('Runtime return pending');
    const returned: object[] = [];
    const entered = Promise.withResolvers<void>();
    const acknowledge = Promise.withResolvers<void>();
    const partial = {_0: original, _1: refusal, _2: pending, $tag: 1 as const};
    const opened = retainInstalledRuntimeOpening({$tag: 0, _0: partial}, async owner => {
      returned.push(owner);
      if (returned.length === 1) return {$tag: 0, _0: pending};
      entered.resolve();
      await acknowledge.promise;
      return {$tag: 1, _0: undefined};
    }, openFailure);
    const failure = await opened.then(
      () => assert.fail('Failed opening cannot return a usable Site'),
      (error: unknown) => error as OpeningFailure);
    assert.equal(failure.code, 'InstalledHostInitializationFailed');
    const primary = failure.primaryFailure;
    assert(primary instanceof Error);
    assert.equal(primary.cause, refusal.cause);
    assert.equal(failure.cause, primary);
    assert.equal(failure.cleanupPending, true);
    assert.equal(returned.length, 1);
    assert.equal(returned[0], original);

    partial._0 = {};
    const {retry, status} = failure.cleanupHandle;
    const first = retry();
    await entered.promise;
    try {
      assert.equal(retry(), first);
      assert.equal(status().pending, true);
      assert.equal(returned.length, 2);
      assert.equal(returned[1], original);
    } finally {
      acknowledge.resolve();
    }
    assert.equal((await first).pending, false);
    assert.equal(failure.primaryFailure, primary);
    assert.equal(failure.cleanupPending, false);
    assert.equal((await retry()).pending, false);
    assert.equal(returned.length, 2);
  });
