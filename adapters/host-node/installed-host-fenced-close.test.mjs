import assert from 'node:assert/strict';
import {readFile, readdir} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';

function journalSnapshot(directory) {
  const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    return journal.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
      WHERE namespace IN ('client_runs', 'client_submitted_intents', 'client_checkpoint_id_index',
        'client_effect_custody', 'client_effect_ledger_entries')
        OR namespace GLOB 'client_pending_checkpoints/*'
      ORDER BY namespace, record_key`).all();
  } finally { journal.close(); }
}

async function holdingSnapshot(directory) {
  return Promise.all(['physical-holdings', 'objects'].map(async name => {
    const root = join(directory, 'publication', name);
    const files = (await readdir(root)).sort();
    assert.ok(files.length > 0);
    return Promise.all(files.map(async file => [file, await readFile(join(root, file))]));
  }));
}


test('a later HTTPS fixture can start after the test that imported it has ended', async t => {
  let hold;
  await t.test('import the shared fixture', async () => {
    const fixture = await import('../connectors/salesforce/test/adopted-salesforce-update.fixture.mjs?tls-lifetime');
    hold = fixture.holdAdoptedSalesforceUpdate;
  });
  assert.equal(typeof hold, 'function');
  const {held, open, org, run, submissionRef, writes} = await hold(t, 'tls-lifetime', {
    withSource: true, initialTransport: 'https',
  });
  assert.equal(held.status, 'waiting_checkpoint');
  assert.equal(org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query?')).length, 1);
  assert.deepEqual(writes(), []);

  const traffic = org.seen.length;
  const cold = await open('https');
  try {
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    assert.deepEqual(await (await cold.client.attach(run.ref)).status(), held);
  } finally {
    await cold.close();
  }
  assert.equal(org.seen.length, traffic);
});
