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

for (const lostCloseReply of [false, true]) {
  const name = lostCloseReply ? 'after losing the original close reply' : 'on first close';
  test(`Installed Host closes a fenced Checkpoint Journal ${name}`, async t => {
    const {readComputeEffectInstallation} = await import('../connectors/salesforce/test/read-compute-effect.fixture.mjs');
    const setup = await readComputeEffectInstallation(t);
    const id = 'fenced-approval';
    const steps = await setup.embedded(id, setup.program(), {transport: 'https'});
    assert.deepEqual(await steps('submit'), {held: true});
    const installation = join(setup.root, `embedded-${id}.json`);
    const {directory} = JSON.parse(await readFile(installation, 'utf8'));
    const ref = JSON.parse(await readFile(installation + '.ref.json', 'utf8'));
    const original = journalSnapshot(directory);
    const runs = original.filter(row => row.namespace === 'client_runs');
    assert.equal(runs.length, 1);
    const checkpoint = JSON.parse(JSON.parse(Buffer.from(runs[0].body).toString('utf8')).checkpoint);
    assert.equal(checkpoint.resolution_cid, null);
    assert.equal(checkpoint.resume_intent, null);
    const locators = original.filter(row => row.namespace === 'client_checkpoint_id_index');
    assert.equal(locators.length, 1);
    const locator = JSON.parse(Buffer.from(locators[0].body).toString('utf8'));
    assert.equal(locator.state, 'current');
    assert.equal(typeof locator.checkpoint_cid, 'string');
    assert.equal(original.filter(row => row.namespace === `client_pending_checkpoints/${ref.authorityScopeCid}`).length, 1);
    const waiting = await steps('observe-waiting');
    assert.deepEqual(waiting.ref, ref);
    assert.deepEqual(waiting.ids, [locator.checkpoint_cid]);
    assert.equal(waiting.status, 'waiting_checkpoint');
    const holdings = await holdingSnapshot(directory);
    assert.deepEqual(await steps(lostCloseReply ? 'answer-fenced-lost-close' : 'answer-fenced'),
      {sqlite: 787, physicalCloses: 1, lostCloseReply});
    assert.deepEqual(journalSnapshot(directory), original);
    assert.deepEqual(await holdingSnapshot(directory), holdings);
    assert.deepEqual(await steps('observe-waiting'), waiting);
    assert.deepEqual(journalSnapshot(directory), original);
    assert.deepEqual(await holdingSnapshot(directory), holdings);
    assert.equal(new Set(steps.processes.map(entry => entry.pid)).size, 4);
    assert.equal(setup.queries(), 1);
    assert.equal(setup.writes().length, 0);
    const observations = await steps.ownerObservations();
    assert.equal(observations.filter(event => event.name === 'effect_computation_completed').length, 1);
  });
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
