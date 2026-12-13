import assert from 'node:assert/strict';
import {mkdtemp, rm} from 'node:fs/promises';
import {registerHooks} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import test from 'node:test';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';

test('installed submission capacity refuses before binding a new intent and preserves the cold original', async t => {
  // Use an exact smaller retained-intent allowance. The installed SQLite
  // connection keeps its ordinary physical limits, so it cannot produce the refusal.
  const maximum = 512n;
  const hooks = registerHooks({
    load(url, context, next) {
      const result = next(url, context);
      if (!url.endsWith('/adapters/host-node/client-values-journal-bootstrap.mjs')) return result;
      assert.ok(result.source);
      const text = typeof result.source === 'string' ? result.source : Buffer.from(result.source as Uint8Array).toString('utf8');
      const allowance = 'maxRetainedIntentBytes: BigInt(maxDatabaseBytes)';
      assert.ok(text.includes(allowance), 'the installed bootstrap supplies its retained intent allowance');
      return {...result, source: text.replace(allowance, `maxRetainedIntentBytes: ${maximum}n`)};
    },
  });
  t.after(() => hooks.deregister());
  let boundIntents = 0;
  const queries = new WeakMap<StatementSync, string>();
  const prepare = DatabaseSync.prototype.prepare;
  const run = StatementSync.prototype.run;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    queries.set(statement, sql);
    return statement;
  });
  t.mock.method(StatementSync.prototype, 'run',
    function(this: StatementSync, ...args: Parameters<StatementSync['run']>) {
      const sql = queries.get(this);
      const bindings = args[0];
      const namespace = typeof bindings === 'object' && bindings !== null && '?1' in bindings
        ? bindings['?1'] : bindings;
      if ((sql === localSqliteCombinedFormat.insertRecord || sql === localSqliteCombinedFormat.insertRecordIfAbsent) &&
          namespace === 'client_submitted_intents') {
        boundIntents++;
      }
      return Reflect.apply(run, this, args);
    });
  const {connectEmbeddedLocal} = await import('./embedded-local.mjs');
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-submission-capacity-'));
  const connect = () => connectEmbeddedLocal({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory}});
  let client = await connect();
  t.after(async () => {
    await client.close();
    await rm(directory, {recursive: true, force: true});
  });
  const snapshot = () => {
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      return database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        WHERE namespace IN ('client_submitted_intents', 'client_submitted_intent_usage',
          'client_submitted_intent_custody', 'client_submitted_intent_retirement',
          'client_submission_restarts', 'client_runs') ORDER BY namespace, record_key`).all();
    } finally {database.close();}
  };

  const text = "SELECT '" + 'x'.repeat(192) + "' AS n";
  const original = client.newSubmission({nonce: 'held-under-parent'});
  const refused = client.newSubmission({nonce: 'over-parent'});
  const submit = (submissionRef: typeof original) => client.startSource(text, {format: 'sql', submissionRef});
  const retained = await submit(original);
  assert.equal((await retained.wait()).status, 'succeeded');
  const observation = await client.lookupSubmission(original);
  assert.equal(boundIntents, 1, 'the successful intent reaches the physical statement');
  const before = snapshot();
  await assert.rejects(submit(refused), (error: {code?: string; outcome?: {reason?: string}}) =>
    error.code === 'SubmissionRefused' && error.outcome?.reason === 'admission_capacity');
  assert.equal(boundIntents, 1, 'the refused intent never reaches SQLite binding');
  assert.deepEqual(snapshot(), before);

  await client.close();
  client = await connect();
  assert.deepEqual(await client.lookupSubmission(original), observation);
  assert.equal((await client.lookupSubmission(refused)).kind, 'unresolvable');
  const repeated = await submit(original);
  assert.deepEqual(repeated.ref, retained.ref);
  assert.equal((await repeated.wait()).status, 'succeeded');
  assert.equal(boundIntents, 1, 'cold replay does not bind another intent');
  assert.deepEqual(snapshot(), before);
});
