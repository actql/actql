// A fresh process has no old installation object, prepared request or Ledger
// handle. It attaches only the original Run through the public Local entry.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {observeCombinedRunJournal, registerSqliteOpenRecorder} from './sqlite-open-record.fixture.mjs';

const {ref, expectedStatus, expectedRows, expectedUnknownEffects, installation} = JSON.parse(
  await readFile(process.argv[2], 'utf8'));
const sqliteRecorder = registerSqliteOpenRecorder();
const journalOpens = observeCombinedRunJournal(installation.directory);
const {connectEmbeddedLocal} = await import('../embedded-local.mjs');
const client = await connectEmbeddedLocal({mode: 'local', owner: 'local', durability: 'durable',
  installation: {...installation, resolveEffectSecret: async () => 'synthetic-replay-secret'}});
try {
  const execution = await client.attach(ref);
  const status = await execution.status();
  assert.equal(status.status, expectedStatus);
  if (expectedStatus === 'succeeded') {
    assert.deepEqual(await execution.result('answer').all(), expectedRows);
  } else {
    assert.equal(status.result_available, false);
    if (expectedStatus === 'needs_reconciliation') {
      assert.deepEqual(status.next_action, {kind: 'reconcile', effects: expectedUnknownEffects});
      await execution.reconcile();
      assert.equal((await execution.status()).status, 'needs_reconciliation');
    } else assert.equal(expectedStatus, 'failed');
  }
} finally {
  await client.close();
  sqliteRecorder.deregister();
}
journalOpens();
console.log('INSTALLED_EFFECT_ROUTING_REPLAY_VERIFIED');
