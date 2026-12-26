import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, realpath, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {adoptNativeLocalForTest} from '../../scripts/fixtures/native-local-adoption.mjs';
import {open} from '../../packages/node/index.mjs';

test('public status preserves the same original on cold rereads and refuses a changed Run at the same revision', async t => {
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-combined-state-revision-')));
  const directory = join(root, 'installation');
  const path = join(directory, 'state/client.sqlite3');
  let host;
  t.after(async () => {
    try { await host?.close(); } finally { await rm(root, {recursive: true, force: true}); }
  });
  const artifact = fileURLToPath(new URL('../../packages/local-node/_build/local-runtime/artifact.json', import.meta.url));
  await adoptNativeLocalForTest({runtime: dirname(artifact), directory, cwd: root});
  const exec = DatabaseSync.prototype.exec;
  let readOnly = false, reads = 0, writes = 0;
  t.mock.method(DatabaseSync.prototype, 'exec', function(sql) {
    if (readOnly && this.location('main') === path) {
      if (sql === 'BEGIN') reads++;
      if (sql === 'BEGIN IMMEDIATE') writes++;
    }
    return exec.call(this, sql);
  });
  host = await open({stateDir: directory});
  const submitted = await host.startSource('SELECT 19 AS id', {format: 'sql'});
  assert.equal((await submitted.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
  await host.close();
  host = await open({stateDir: directory});
  const retained = await host.attach(submitted.ref);
  const retainedState = ({updated_at, result_availability, ...state}) => ({
    ...state,
    result_availability: Object.fromEntries(Object.entries(result_availability).map(
      ([name, {observed_at, ...availability}]) => [name, availability])),
  });
  const original = retainedState(await retained.status());
  const db = new DatabaseSync(path);
  try {
    const read = db.prepare("SELECT record_key AS key, revision, body FROM actql_records WHERE namespace = 'client_runs'");
    const records = read.all();
    assert.equal(records.length, 1);
    const [record] = records;
    const document = JSON.parse(Buffer.from(record.body).toString('utf8'));
    const definition = JSON.parse(document.run_definition);
    const previousId = definition.run_id;
    const foreignId = (previousId.startsWith('x') ? 'y' : 'x') + previousId.slice(1);
    const replacement = Buffer.from(JSON.stringify({...document,
      run_definition: document.run_definition.replace(JSON.stringify(previousId), JSON.stringify(foreignId))}));
    assert.notEqual(JSON.parse(JSON.parse(replacement.toString('utf8')).run_definition).run_id, previousId);
    assert.equal(replacement.length, record.body.byteLength);
    const replace = db.prepare("UPDATE actql_records SET body=? WHERE namespace='client_runs' AND record_key=?");
    readOnly = true;
    try {
      for (let i = 0; i < 3; i++) assert.deepEqual(retainedState(await retained.status()), original);
      assert.deepEqual(read.all(), records);
      assert.equal(replace.run(replacement, record.key).changes, 1);
      await assert.rejects(retained.status(), {code: 'RunStateObservationUnavailable'});
      assert.equal(read.get().revision, record.revision);
      assert.deepEqual(Buffer.from(read.get().body), replacement);
      assert.equal(replace.run(record.body, record.key).changes, 1);
      assert.deepEqual(retainedState(await retained.status()), original);
      assert(reads >= 3);
      assert.equal(writes, 0);
    } finally {
      readOnly = false;
      replace.run(record.body, record.key);
    }
  } finally {db.close();}
});
