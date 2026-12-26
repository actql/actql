import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import os from 'node:os';
import type {Client, RunReference, RunState} from '@actql/sdk';
import type {EmbeddedLocalOptions} from '@actql/node';

type Installation = NonNullable<EmbeddedLocalOptions['installation']>;
type ReplayInput = Readonly<{
  ref: RunReference;
  expectedStatus: RunState['status'];
  expectedRows?: readonly unknown[];
  directory: string;
  alternatePrincipal?: string;
  observeReadOnly?: true;
  expectedRefusal?: string;
}>;
type ConnectLocal = (options: EmbeddedLocalOptions & Readonly<{owner: 'local'; installation: Installation}>) =>
  Promise<Pick<Client, 'attach' | 'close' | 'newSubmission'>>;

// Runs in a fresh process through the same public Local entry as initial use.
// It has no saved internal Owner handles and reconstructs only from Host files.
export async function replaySavedAppend(connectLocal: ConnectLocal, configPath: string) {
  const {ref, expectedStatus, expectedRows, directory, alternatePrincipal, observeReadOnly, expectedRefusal} =
    JSON.parse(await readFile(configPath, 'utf8')) as ReplayInput;
  if (alternatePrincipal !== undefined) {
    const original = os.userInfo;
    // Only this fresh fixture process observes a different OS identity.
    Object.defineProperty(os, 'userInfo', {value: () => ({...original(), username: alternatePrincipal})});
    syncBuiltinESMExports();
  }
  let resolvedSecrets = 0;
  const resolve = async () => { resolvedSecrets++; return 'fixture-only-secret'; };
  const open = () => connectLocal({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, resolveSourceSecret: resolve, resolveEffectSecret: resolve}});
  if (expectedRefusal !== undefined) {
    await assert.rejects(async () => {
      const client = await open();
      try { await client.attach(ref); }
      finally { await client.close(); }
    }, (error: unknown) => {
      assert.ok(error instanceof Error);
      const observed = error as Error & {code?: unknown; cleanupHandle?: {status(): {pending: unknown}}};
      assert.equal(observed.code, expectedRefusal);
      assert.equal(observed.cleanupHandle?.status().pending, false);
      return true;
    });
    assert.equal(resolvedSecrets, 0);
    console.log('SHEETS_REPLAY_REFUSED');
    return;
  }
  const client = await open();
  try {
    if (observeReadOnly) {
      assert.throws(() => client.newSubmission({nonce: 'local-replay'}), {code: 'SubmissionEpochUnavailable'});
    }
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    assert.equal((await execution.status()).status, expectedStatus);
    if (expectedStatus === 'succeeded') {
      assert.deepEqual(await execution.result('answer').all(),
        expectedRows ?? [{text: '=literal e\u0301\r\n', number: 0, flag: false}]);
    } else {
      assert.equal((await execution.status()).result_available, false);
      if (observeReadOnly) {
        await assert.rejects(execution.reconcile(), {code: 'LocalSourceOriginalUnavailable'});
      } else {
        const reconciled = await execution.reconcile();
        assert.equal(reconciled.status, 'needs_reconciliation');
        assert.equal(reconciled.result_available, false);
      }
      assert.equal((await execution.status()).status, 'needs_reconciliation');
    }
    if (observeReadOnly) assert.equal(resolvedSecrets, 0);
    console.log('SHEETS_REPLAY_VERIFIED');
  } finally { await client.close(); }
}
