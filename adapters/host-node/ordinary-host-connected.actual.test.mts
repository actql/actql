import {assertStoreOwnerHeld, assertStoreOwnerAvailable} from '../store-local/fixtures/publication-owner-lock.fixture.mjs';
import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {chmod, mkdir, mkdtemp, readdir, readFile, writeFile, rename, rm, stat, symlink} from 'node:fs/promises';
import fs from 'node:fs/promises';
import {createRequire, syncBuiltinESMExports} from 'node:module';
import nodeFs, {renameSync, writeFileSync} from 'node:fs';
import {tmpdir, userInfo} from 'node:os';
import {dirname, join} from 'node:path';
import {createCipheriv, createDecipheriv, createHash, createPublicKey, Hash, verify} from 'node:crypto';
import {spawn, spawnSync} from 'node:child_process';
import {once} from 'node:events';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {submittedRequestId} from './fixtures/submitted-request-id.mjs';
import {readCombinedModelEvidenceFile} from '../../scripts/fixtures/model-custody-fixture.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {ClientError, getSubmissionAttempt, type RunReference} from '../../packages/sdk/index.mjs';
import type {ObservationRecord} from '../../packages/local-node/observation.js';
import {connectEmbeddedLocal} from './embedded-local.mjs';
import {loadExecutionAuthorizationRuntime} from './authorization.mjs';
import {localProjectFilesystem} from './local-files-native.mjs';
import {selectInstalledSerializationGraph} from './local-model-content-publication.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';
import {createHostObservationConnection} from '../host-common/observation.mjs';
import {prepareOrdinaryHostJournal} from './ordinary-host-journal.mjs';
import {observeOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import {initializeOrdinaryMockAccount} from './ordinary-mock-account.mjs';
import {createAccountConstruction} from './account-construction.mjs';
import {openHostInitializationPreparation, closeHostInitializationPreparation}
  from '../local-node/request-preparation-adapter.mjs';
import {canonicalJson, observeInstalledAccountBinding} from './local-account-config.mjs';
import {localSqliteCombinedFormat, localSqliteFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {preparePrivatePublicationHolding} from '../host-common/private-publication-holding.mjs';
import {scaffoldProject} from '../../packages/native-cli/lib/project-scaffold.mjs';
import {checkStoredResultRetentionVariants} from '../../scripts/fixtures/saved-result-retention-variants.mjs';
import {assertRetiredEffectInputCapacity, observeEffectInputRetirement} from '../../scripts/fixtures/observe-effect-input-retirement.mjs';
import {multipleTargetMockProjectFiles} from './fixtures/mock-multiple-targets.fixture.mjs';
import {isDeepStrictEqual} from 'node:util';

test('ordinary actual Host verifies combined Result bytes and commits their shared schema once', async t => {
  const directory = await mkdtemp(join(await fs.realpath(tmpdir()), 'actql-publication-metadata-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const root = join(directory, 'local');
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(root, stateDirectory, journalDatabaseFile);
  const publicationRows = (db: DatabaseSync) => db.prepare(`SELECT namespace, record_key, revision,
    CAST(body AS TEXT) AS wire FROM actql_records
    WHERE namespace IN ('publication_contract', 'public_index', 'committed_result', 'result_schema')
    ORDER BY namespace, record_key`).all();
  const payloadReservations = (db: DatabaseSync) => db.prepare(`
    SELECT capacity.reservation_key, capacity.reserved_bytes, capacity.reserved_objects,
      CAST(json_extract(CAST(payload.body AS TEXT), '$.actual_bytes') AS INTEGER) AS sealed_bytes
    FROM actql_capacity AS capacity
    LEFT JOIN actql_records AS payload ON payload.namespace = capacity.namespace
      AND payload.record_key = capacity.reservation_key
    WHERE capacity.namespace = 'publication_payload'
    ORDER BY capacity.reservation_key`).all();
  const commits: ReturnType<typeof publicationRows>[] = [];
  const schemaWrites: {key: unknown; changes: number}[] = [];
  let previous: ReturnType<typeof publicationRows> = [];
  const {exec, prepare} = DatabaseSync.prototype;
  let observing = false;
  let refuseHead: ((database: DatabaseSync) => void) | undefined;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    if (this.location('main') !== path ||
        !/^(?:INSERT INTO|UPDATE|DELETE FROM) main\.actql_records\b/u.test(sql)) return statement;
    const run = statement.run;
    t.mock.method(statement, 'run', (...args: Parameters<typeof run>) => {
      const [bindings] = args;
      const named = bindings && typeof bindings === 'object' && '?1' in bindings ? bindings : undefined;
      const namespace = named?.['?1'] ?? bindings;
      if (refuseHead && sql === localSqliteFormat.insertRecordIfAbsent && namespace === 'public_index') {
        refuseHead(this);
        return {changes: 0, lastInsertRowid: 0};
      }
      const result = run.apply(statement, args);
      if (namespace === 'result_schema') {
        schemaWrites.push({key: named?.['?2'] ?? args[1], changes: Number(result.changes)});
      }
      return result;
    });
    return statement;
  });
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    if (observing && sql === 'COMMIT' && this.location('main')?.endsWith(join('local', stateDirectory, journalDatabaseFile))) {
      const rows = publicationRows(this);
      if (!isDeepStrictEqual(rows, previous)) {
        using observer = new DatabaseSync(path, {readOnly: true});
        assert.deepEqual(publicationRows(observer), previous, 'an independent connection sees only committed publications');
        const sealed = payloadReservations(this);
        assert.equal(sealed.length, rows.filter(row => row.namespace === 'committed_result').length);
        for (const item of sealed) {
          assert.equal(item.reserved_objects, 1);
          assert.equal(typeof item.sealed_bytes, 'number');
          assert.ok(Number(item.sealed_bytes) > 0);
          assert.equal(item.reserved_bytes, item.sealed_bytes, 'the sealed payload remains funded while the publication is private');
        }
        const result = exec.call(this, sql);
        assert.deepEqual(publicationRows(observer), rows, 'the whole publication becomes visible at commit');
        assert.deepEqual(payloadReservations(observer), sealed, 'the committed Result retains the exact sealed reservation');
        commits.push(rows);
        previous = rows;
        return result;
      }
    }
    return exec.call(this, sql);
  });
  const cwd = process.cwd();
  let client;
  try {
    process.chdir(directory);
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
    observing = true;
    const source = 'SELECT 17 AS id |> RESULT answer;';
    const submissionRef = client.newSubmission({nonce: 'publication-metadata'});
    const run = await client.startSource(source, {format: 'aql', submissionRef});
    assert.equal((await run.wait()).status, 'succeeded');
    assert.equal(commits.length, 1);
    const [original] = commits;
    assert.equal(original.filter(row => row.namespace === 'public_index').length, 1);
    assert.equal(original.filter(row => row.namespace === 'committed_result').length, 1);
    const originalSchemas = original.filter(row => row.namespace === 'result_schema');
    assert.equal(originalSchemas.length, 1);
    const schemaKey = originalSchemas[0].record_key;
    const assertOriginalSchemaWrite = () => {
      assert.deepEqual(schemaWrites.filter(({changes}) => changes !== 0), [{key: schemaKey, changes: 1}],
        'only the first publication changes a schema row');
      assert.ok(schemaWrites.every(({key}) => key === schemaKey), 'publication only addresses the selected schema');
    };
    assertOriginalSchemaWrite();
    const bodies = original.filter(row => row.namespace === 'publication_contract');
    assert.ok(bodies.find(row => row.record_key === run.ref.runDefinitionCid));
    assert.ok(bodies.some(row => JSON.parse(String(row.wire)).version === 'actql-run-invocation/0.1'));
    assert.ok(bodies.some(row => JSON.parse(String(row.wire)).version === 'actql-durable-result-binding/0.1'));
    const publicEntry = bodies.map(row => JSON.parse(String(row.wire)))
      .find(body => body.version === 'actql-public-index-entry/0.1');
    assert.ok(publicEntry);
    assert.equal(publicEntry.run_definition_cid, run.ref.runDefinitionCid);
    const attemptRow = bodies.find(row => row.record_key === publicEntry.publication_attempt_cid);
    assert.ok(attemptRow);
    assert.equal(attemptRow.revision, 0);
    const attempt = JSON.parse(String(attemptRow.wire));
    assert.equal(attempt.version, 'actql-publication-attempt/0.1');
    assert.equal(attempt.run_definition_cid, run.ref.runDefinitionCid);
    const requestRow = bodies.find(row => row.record_key === attempt.publication_request_cid);
    assert.ok(requestRow);
    assert.equal(requestRow.revision, 0);
    const request = JSON.parse(String(requestRow.wire));
    assert.equal(request.version, 'actql-publication-request/0.1');
    assert.equal(request.run_definition_cid, run.ref.runDefinitionCid);

    const sibling = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await sibling.wait()).status, 'succeeded');
    assert.equal(commits.length, 2);
    const both = commits[1];
    assert.equal(both.filter(row => row.namespace === 'public_index').length, 2);
    assert.equal(both.filter(row => row.namespace === 'committed_result').length, 2);
    assert.deepEqual(both.filter(row => row.namespace === 'result_schema'), originalSchemas);
    assertOriginalSchemaWrite();
    const bothBodies = both.filter(row => row.namespace === 'publication_contract');
    assert.deepEqual(bothBodies.filter(row => bodies.some(body => body.record_key === row.record_key)), bodies);
    assert.ok(bothBodies.find(row => row.record_key === sibling.ref.runDefinitionCid));
    const artifacts = bothBodies.map(row => JSON.parse(String(row.wire)))
      .filter(body => body.version === 'actql-result-artifact/0.1');
    assert.deepEqual(artifacts.map(artifact => artifact.result_schema_cid),
      [originalSchemas[0].record_key, originalSchemas[0].record_key]);
    let retainedPayloads;
    {
      using observer = new DatabaseSync(path, {readOnly: true});
      retainedPayloads = payloadReservations(observer);
    }
    assert.equal(retainedPayloads.length, 2);
    for (const item of retainedPayloads) {
      assert.equal(item.reserved_objects, 1);
      assert.equal(typeof item.sealed_bytes, 'number');
      assert.equal(item.reserved_bytes, item.sealed_bytes);
    }

    const installed = client;
    await t.test('refusing the new head preserves the shared schema and both published Results', async () => {
      let refused = 0;
      refuseHead = database => {
        const staged = publicationRows(database);
        assert.deepEqual(staged.filter(row => row.namespace === 'result_schema'), originalSchemas);
        assert.equal(staged.filter(row => row.namespace === 'committed_result').length, 3);
        refused++;
      };
      try {
        const rejected = await installed.startSource('SELECT 23 AS id |> RESULT answer;', {format: 'aql'});
        const state = await rejected.wait({signal: AbortSignal.timeout(15000)});
        assert.equal(refused, 1);
        assert.equal(state.status, 'failed');
        assert.equal(state.result_available, false);
        assert.equal(commits.length, 2);
        assertOriginalSchemaWrite();
        using observer = new DatabaseSync(path, {readOnly: true});
        assert.deepEqual(publicationRows(observer), both);
      } finally {refuseHead = undefined;}
    });

    await client.close();
    {
      using observer = new DatabaseSync(path, {readOnly: true});
      const originalKeys = new Set(retainedPayloads.map(item => item.reservation_key));
      assert.deepEqual(payloadReservations(observer).filter(item => originalKeys.has(item.reservation_key)),
        retainedPayloads, 'closing leaves both committed originals funded');
    }
    await assert.rejects(run.result('answer').describe(), {code: 'ClientClosed'});
    client = undefined;
    for (const name of await readdir(root, {recursive: true})) {
      assert.ok(![...bothBodies, ...originalSchemas].some(row => name.includes(String(row.record_key).slice(7))),
        'publication contract bodies are retained in SQLite without individual files');
    }

    client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
    const db = new DatabaseSync(path, {readOnly: true});
    try {
      assert.deepEqual(publicationRows(db), both);
      assert.deepEqual(payloadReservations(db), retainedPayloads,
        'startup returns the refused reservation before another publication can be admitted');
    } finally {db.close();}
    const missing = {...run.ref, runDefinitionCid: 'sha256:' + 'f'.repeat(64)};
    await assert.rejects(client.attach(missing), {code: 'ClientRunAttachDenied'});
    const attached = await client.attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    await assert.rejects(client.startSource('SELECT 17 AS id |> RESULT other;',
      {format: 'aql', submissionRef, attemptId: 'cold-changed-result'}), {code: 'SubmissionConflict'});
    const repeated = await client.startSource(source, {format: 'aql', submissionRef, attemptId: 'cold-exact-intent'});
    assert.equal(getSubmissionAttempt(repeated)?.kind, 'already_satisfied');
    assert.deepEqual(repeated.ref, run.ref);
    assert.equal(commits.length, 2, 'reopening and resubmitting never acknowledge either publication again');
    using afterSubmissions = new DatabaseSync(path, {readOnly: true});
    assert.deepEqual(publicationRows(afterSubmissions), both);
    assert.deepEqual(payloadReservations(afterSubmissions), retainedPayloads);
    observing = false;
    const attachedSibling = await client.attach(sibling.ref);
    for (const [restored, id] of [[attached, 17], [attachedSibling, 19]] as const) {
      const result = restored.result('answer');
      assert.equal((await result.describe()).resultSchemaCid, originalSchemas[0].record_key);
      assert.deepEqual(await result.all(), [{id}]);
    }

    await t.test('a later delivery refuses another Result body at the original payload name', async () => {
      const bindings = bothBodies.map(row => JSON.parse(String(row.wire)))
        .filter(body => body.version === 'actql-durable-result-binding/0.1');
      const payloadFile = (runDefinitionCid: string) => {
        const binding = bindings.find(b => b.run_definition_cid === runDefinitionCid);
        assert.ok(binding);
        return join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory,
          'payload-' + binding.material_generation_cid.slice(7));
      };
      const selected = payloadFile(run.ref.runDefinitionCid);
      const other = payloadFile(sibling.ref.runDefinitionCid);
      const original = await readFile(selected);
      const replacement = await readFile(other);
      assert.equal(replacement.length, original.length);
      assert.notDeepEqual(replacement, original);
      const before = await stat(selected, {bigint: true});
      const otherBefore = await stat(other, {bigint: true});
      const read = attached.result('answer');
      await writeFile(selected, replacement);
      try {
        const after = await stat(selected, {bigint: true});
        assert.deepEqual([after.dev, after.ino, after.size], [before.dev, before.ino, before.size]);
        const reader = read.rows();
        await assert.rejects(Array.fromAsync(reader), {code: 'ClientHostFailure'});
        const observed = await read.deliveryAttempt(reader.attemptId);
        assert.equal(observed.kind, 'found');
        assert.equal(observed.hostReleaseReceipt, null);
        assert.deepEqual(await readFile(selected), replacement);
        assert.deepEqual(await attachedSibling.result('answer').all(), [{id: 19}]);
        assert.deepEqual(await readFile(other), replacement);
        assert.equal((await stat(other, {bigint: true})).ino, otherBefore.ino);
        assert.deepEqual(payloadReservations(afterSubmissions), retainedPayloads);
      } finally {await writeFile(selected, original);}
      assert.deepEqual(await read.all(), [{id: 17}]);
    });
  } finally {
    observing = false;
    try {await client?.close();}
    finally {process.chdir(cwd);}
  }
});

test('ordinary actual Host verifies combined Result bytes against the retained schema before reuse', async t => {
  const directory = await mkdtemp(join(await fs.realpath(tmpdir()), 'actql-publication-schema-reuse-'));
  let verified = false;
  t.after(() => {
    if (verified) return rm(directory, {recursive: true, force: true});
    t.diagnostic(`Result schema fixture retained at ${directory}`);
  });
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(directory, stateDirectory, journalDatabaseFile);
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory}});
  const readSchema = (cid: string) => {
    using db = new DatabaseSync(path, {readOnly: true});
    const row = db.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'result_schema' AND record_key = ?").get(cid);
    assert.ok(row?.body instanceof Uint8Array);
    return {revision: row.revision, body: row.body};
  };
  const replaceSchema = (cid: string, body: Uint8Array) => {
    using db = new DatabaseSync(path);
    assert.equal(db.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'result_schema' AND record_key = ?")
      .run(body, cid).changes, 1);
  };
  const snapshot = () => {
    using db = new DatabaseSync(path, {readOnly: true});
    return {
      results: db.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        WHERE namespace IN ('public_index', 'committed_result') ORDER BY namespace, record_key`).all(),
      reservations: db.prepare(`SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity
        WHERE namespace = 'publication_payload' ORDER BY reservation_key`).all(),
    };
  };
  let client = await open();
  try {
    const submit = async (statement: string) => {
      const run = await client.startSource(statement, {format: 'aql'});
      assert.equal((await run.wait()).status, 'succeeded');
      return run;
    };
    const first = await submit('SELECT 19 AS id |> RESULT answer;');
    const sibling = await submit('SELECT 21 AS xx |> RESULT answer;');
    const originalCid = (await first.result('answer').describe()).resultSchemaCid;
    const siblingCid = (await sibling.result('answer').describe()).resultSchemaCid;
    const original = readSchema(originalCid);
    const foreign = readSchema(siblingCid);
    assert.notEqual(siblingCid, originalCid);
    assert.equal(foreign.body.byteLength, original.body.byteLength);
    await client.close();
    const before = snapshot();
    assert.equal(before.reservations.length, 2);
    replaceSchema(originalCid, foreign.body);
    const substituted = readSchema(originalCid);
    try {
      client = await open();
      const rejected = await client.startSource('SELECT 23 AS id |> RESULT other;', {format: 'aql'});
      const state = await rejected.wait({signal: AbortSignal.timeout(15000)});
      assert.equal(state.status, 'failed');
      assert.equal(state.result_available, false);
      assert.deepEqual(snapshot().results, before.results);
      assert.deepEqual(readSchema(originalCid), substituted);
      assert.deepEqual(readSchema(siblingCid), foreign);
      assert.deepEqual(await (await client.attach(sibling.ref)).result('answer').all(), [{xx: 21}]);
      await client.close();
    } finally {
      replaceSchema(originalCid, original.body);
    }
    client = await open();
    assert.deepEqual(await (await client.attach(first.ref)).result('answer').all(), [{id: 19}]);
    assert.deepEqual(snapshot(), before);
    assert.deepEqual(readSchema(originalCid), original);
    verified = true;
  } finally {
    await client.close();
  }
});

test('ordinary actual Host verifies combined Result bytes against their original reservation before publication', async t => {
  const directory = await mkdtemp(join(await fs.realpath(tmpdir()), 'actql-publication-payload-size-'));
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(directory, stateDirectory, journalDatabaseFile);
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory}});
  function snapshot() {
    using database = new DatabaseSync(path, {readOnly: true});
    return {
      results: database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        WHERE namespace IN ('public_index', 'committed_result') ORDER BY namespace, record_key`).all(),
      reservations: database.prepare(`SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity
        WHERE namespace = 'publication_payload' ORDER BY reservation_key`).all(),
    };
  }
  const prepare = DatabaseSync.prototype.prepare;
  let armed = false, refused = 0, verified = false;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    if (sql !== localSqliteFormat.readReservation || this.location('main') !== path) return statement;
    const database = this;
    const get = statement.get;
    t.mock.method(statement, 'get', function(this: StatementSync, ...args: Parameters<StatementSync['get']>) {
      const row = Reflect.apply(get, this, args);
      const [parameters] = args;
      if (!armed || refused !== 0 || row === undefined || parameters === null ||
          typeof parameters !== 'object' || !('?1' in parameters) || parameters['?1'] !== 'publication_payload' ||
          !('?2' in parameters) || typeof parameters['?2'] !== 'string') return row;
      const staged = prepare.call(database, `SELECT 1 AS staged FROM actql_records AS payload
        WHERE payload.namespace = 'publication_payload' AND payload.record_key = ?
          AND json_extract(CAST(payload.body AS TEXT), '$.state') = 'sealed'
          AND EXISTS (SELECT 1 FROM actql_records AS staging
            WHERE staging.namespace = 'publication_result_staging' AND staging.record_key = payload.record_key)`)
        .get(parameters['?2']);
      if (staged === undefined) return row;
      const bytes = row.reserved_bytes;
      assert(typeof bytes === 'bigint' || typeof bytes === 'number');
      refused++;
      return {...row, reserved_bytes: typeof bytes === 'bigint' ? bytes + 1n : bytes + 1};
    });
    return statement;
  });
  let client: Awaited<ReturnType<typeof open>> | undefined;
  t.after(async () => {
    try {await client?.close();}
    finally {
      if (verified) await rm(directory, {recursive: true});
      else t.diagnostic(`Result reservation fixture retained at ${directory}`);
    }
  });
  client = await open();
  const sibling = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
  assert.equal((await sibling.wait()).status, 'succeeded');
  const original = snapshot();
  assert.equal(original.reservations.length, 1);
  armed = true;
  const rejected = await client.startSource('SELECT 23 AS id |> RESULT other;', {format: 'aql'});
  const failure = await rejected.wait({signal: AbortSignal.timeout(15000)});
  assert.equal(refused, 1);
  assert.equal(failure.result_available, false);
  assert.deepEqual(snapshot().results, original.results);
  assert.equal(failure.status, 'failed');
  await client.close();
  client = await open();
  const restored = await client.attach(sibling.ref);
  assert.deepEqual(await restored.result('answer').all(), [{id: 19}]);
  await assert.rejects((await client.attach(rejected.ref)).result('other').all(), {code: 'ResultUnavailable'});
  assert.deepEqual(snapshot(), original);
  verified = true;
});

test('a cold Local delivery lookup refuses an attempt from another Run', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-delivery-attempt-run-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const root = join(directory, 'local');
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(root, stateDirectory, journalDatabaseFile);
  function storedRows() {
    const db = new DatabaseSync(path, {readOnly: true, allowExtension: false});
    try {
      return db.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        WHERE namespace IN ('delivery_attempt', 'delivery_record_head', 'result_read_grant_usage',
          'client_local_read_evidence', 'publication_contract')
        ORDER BY namespace, record_key`).all();
    } finally {db.close();}
  }

  const cwd = process.cwd();
  let client;
  try {
    process.chdir(directory);
    client = await open();
    const first = await client.startSource('SELECT 17 AS id |> RESULT answer;', {format: 'aql'});
    const second = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await first.wait()).status, 'succeeded');
    assert.equal((await second.wait()).status, 'succeeded');
    const reader = first.result('answer').rows();
    assert.deepEqual(await Array.fromAsync(reader), [{id: 17}]);
    const original = await first.result('answer').deliveryAttempt(reader.attemptId);
    assert(original.kind === 'found');
    assert.equal(original.record?.state, 'succeeded');
    assert.ok(original.hostReleaseReceipt);

    await client.close();
    client = undefined;
    client = await open();
    const ownResult = (await client.attach(first.ref)).result('answer');
    const otherResult = (await client.attach(second.ref)).result('answer');
    const before = storedRows();
    assert.deepEqual(await ownResult.deliveryAttempt(reader.attemptId), original);
    await assert.rejects(otherResult.deliveryAttempt(reader.attemptId), {code: 'ClientHostFailure'});
    assert.deepEqual(await ownResult.deliveryAttempt(reader.attemptId), original);
    assert.deepEqual(storedRows(), before);
  } finally {
    try {await client?.close();}
    finally {process.chdir(cwd);}
  }
});

test('cold Local startup refuses a missing adopted journal without recreating delivery history', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-delivery-missing-journal-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const root = join(directory, 'local');
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(root, stateDirectory, journalDatabaseFile);
  const saved = join(directory, 'original.sqlite3');
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
  const cwd = process.cwd();
  let client;
  try {
    process.chdir(directory);
    client = await open();
    const run = await client.startSource('SELECT 17 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    const result = run.result('answer');
    const reader = result.rows();
    assert.deepEqual(await Array.fromAsync(reader), [{id: 17}]);
    const receipt = await result.deliveryAttempt(reader.attemptId);
    assert.equal(receipt.kind, 'found');
    assert.ok(receipt.hostReleaseReceipt);
    await client.close();
    client = undefined;

    const original = await readFile(path);
    await rename(path, saved);
    for (const attempt of [1, 2]) {
      await assert.rejects(async () => {
        const unexpected = await open();
        await unexpected.close();
      }, (error: Failure) => {
        assert.equal(error.code, 'InstalledHostInitializationFailed');
        assert.equal(error.primaryFailure?.code, 'LocalAccountJournalOriginalChanged');
        return true;
      }, `cold open ${attempt}`);
      await assert.rejects(stat(path), {code: 'ENOENT'});
      assert.deepEqual(await readFile(saved), original);
    }

    await rename(saved, path);
    client = await open();
    const restored = await client.attach(run.ref);
    assert.deepEqual(await restored.result('answer').deliveryAttempt(reader.attemptId), receipt);
  } finally {
    try {await client?.close();}
    finally {process.chdir(cwd);}
  }
});

test('ordinary actual Host verifies combined Result bytes using only the selected cold records', async t => {
  const directory = await mkdtemp(join(await fs.realpath(tmpdir()), 'actql-delivery-no-history-scan-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const root = join(directory, 'local');
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(root, stateDirectory, journalDatabaseFile);
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
  const probe = new DatabaseSync(':memory:');
  const statement = Object.getPrototypeOf(probe.prepare('SELECT 1'));
  probe.close();
  const reads: {sql: string; args: unknown[]}[] = [];
  let observing = false, writeTransactions = 0;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = exec.call(this, sql);
    // The SQLite owner uses BEGIN for Read and BEGIN IMMEDIATE for Write.
    // Both end with COMMIT, so counting COMMIT also counts receipt reads.
    if (observing && this.location() === path && sql === 'BEGIN IMMEDIATE') {
      writeTransactions++;
    }
    return result;
  });
  for (const method of ['get', 'all', 'iterate'] as const) {
    const execute = statement[method];
    t.mock.method(statement, method, function(this: {sourceSQL: string}, ...args: unknown[]) {
      if (observing && /\bactql_records\b/iu.test(this.sourceSQL)) {
        // Node's numbered placeholders are bound through an operand object on this Store.
        const first = args[0];
        const bound = first !== null && typeof first === 'object' && '?1' in first ? Object.values(first) : args;
        reads.push({sql: this.sourceSQL, args: bound});
      }
      return execute.apply(this, args);
    });
  }

  const cwd = process.cwd();
  let client;
  try {
    process.chdir(directory);
    client = await open();
    const source = 'SELECT 17 AS id |> RESULT answer;';
    const submissionRef = client.newSubmission({nonce: 'delivery-history'});
    const run = await client.startSource(source, {format: 'aql', submissionRef});
    assert.equal((await run.wait()).status, 'succeeded');
    const createDelivery = async (result: ReturnType<typeof run.result>) => {
      const reader = result.rows();
      assert.deepEqual(await Array.fromAsync(reader), [{id: 17}]);
      const saved = await result.deliveryAttempt(reader.attemptId);
      assert(saved.kind === 'found' && saved.record && saved.hostReleaseReceipt);
      return {id: reader.attemptId, saved, keys: [
        createHash('sha256').update(reader.attemptId).digest('hex'), saved.attempt.delivery_attempt_cid,
        saved.attempt.result_read_grant_cid, saved.record.delivery_record_cid,
        saved.hostReleaseReceipt.result_delivery_receipt_cid,
      ]};
    };
    const history = [];
    for (let index = 0; index < 12; index++) history.push(await createDelivery(run.result('answer')));
    await client.close();
    client = undefined;

    const deliveryNamespaces = ['delivery_attempt', 'delivery_record_head', 'result_read_grant_usage'];
    const assertNoHistory = (ignored: ReadonlySet<string>, phase: string) => {
      assert.ok(reads.length > 0, phase + ' reads the real journal');
      for (const {sql, args} of reads) {
        assert.ok(!args.some(arg => typeof arg === 'string' && ignored.has(arg)), phase + ' ignores unrelated originals');
        const deliveryRead = deliveryNamespaces.some(namespace => args[0] === namespace || sql.includes("'" + namespace + "'"));
        if (deliveryRead) assert.match(sql, /record_key = \?2/u, phase + ' addresses a single key');
      }
    };
    const allKeys = new Set(history.flatMap(delivery => delivery.keys));
    const selectedContracts: {key: string; body: Uint8Array}[] = [];
    {
      using database = new DatabaseSync(path, {readOnly: true});
      const original = database.prepare(`SELECT record_key, body FROM actql_records
        WHERE namespace = 'publication_contract' AND json_extract(CAST(body AS TEXT), '$.version') = ?`);
      for (const version of ['actql-public-index-entry/0.1', 'actql-durable-result-binding/0.1',
        'actql-result-definition/0.1']) {
        const rows = original.all(version);
        assert.equal(rows.length, 1);
        const {record_key: key, body} = rows[0];
        assert.equal(typeof key, 'string');
        assert.ok(body instanceof Uint8Array);
        selectedContracts.push({key: String(key), body});
      }
    }
    observing = true;
    client = await open();
    assertNoHistory(allKeys, 'cold open');
    reads.length = 0;
    const repeated = await client.startSource(source, {format: 'aql', submissionRef});
    assert.equal(getSubmissionAttempt(repeated)?.kind, 'already_satisfied');
    assert.deepEqual(repeated.ref, run.ref);
    assertNoHistory(allKeys, 'same Run publication');

    const result = (await client.attach(run.ref)).result('answer');
    reads.length = 0;
    const description = await result.describe();
    assertNoHistory(allKeys, 'Result description');
    assert.equal(description.ref.runDefinitionCid, run.ref.runDefinitionCid);
    assert.deepEqual(description.columns.map(column => column.name), ['id']);
    assert.deepEqual(reads.filter(({args}) => args[0] === 'delivery_attempt'), []);
    const assertSelectedDescriptionReads = () => {
      const expected = [['result_schema', description.resultSchemaCid],
        ...selectedContracts.map(({key}) => ['publication_contract', key])];
      for (const [namespace, key] of expected) {
        const selected = reads.filter(({args}) => args[0] === namespace && args[1] === key);
        assert.deepEqual(selected.map(({sql}) => sql),
          [localSqliteFormat.observeRecord, localSqliteFormat.copyExactRecord], namespace + ' ' + key);
      }
      assert.ok(reads.filter(({sql, args}) => args[0] === 'result_schema' || sql.includes("'result_schema'"))
        .every(({args}) => args[0] === 'result_schema' && args[1] === description.resultSchemaCid));
    };
    assertSelectedDescriptionReads();
    reads.length = 0;
    assert.deepEqual(await result.describe(), description);
    assertNoHistory(allKeys, 'repeated Result description');
    assertSelectedDescriptionReads();

    const [index] = selectedContracts;
    const replaceIndexBody = (body: Uint8Array) => {
      using database = new DatabaseSync(path);
      const replaced = database.prepare(`UPDATE actql_records SET body = ?
        WHERE namespace = 'publication_contract' AND record_key = ?`).run(body, index.key);
      assert.equal(replaced.changes, 1);
    };
    observing = false;
    replaceIndexBody(Buffer.from('{}'));
    try {
      reads.length = 0;
      observing = true;
      await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
      assert.ok(reads.some(({args, sql}) => args[0] === 'publication_contract' && args[1] === index.key
        && sql === localSqliteFormat.copyExactRecord), 'a later description reacquires the altered publication');
      assert.deepEqual(reads.filter(({args}) => args[0] === 'result_schema'), []);
    } finally {
      observing = false;
      replaceIndexBody(index.body);
      observing = true;
    }

    const selected = history[7]!;
    const unrelated = new Set([...allKeys].filter(key => !selected.keys.includes(key)));
    const receiptId = selected.saved.hostReleaseReceipt!.result_delivery_receipt_cid;
    const writesBeforeLookup = writeTransactions;
    for (let lookup = 0; lookup < 3; lookup++) {
      reads.length = 0;
      assert.deepEqual(await result.deliveryAttempt(selected.id), selected.saved);
      assertNoHistory(unrelated, 'existing delivery lookup');
      assert.deepEqual(new Set(reads.filter(({args}) => args[0] === 'delivery_attempt').map(({args}) => args[1])),
        new Set([selected.keys[0]]));
      assert.ok(reads.some(({args}) => args[0] === 'publication_contract' && args[1] === receiptId),
        'each lookup borrows and reads the saved receipt under its own original Read');
    }
    assert.equal(writeTransactions, writesBeforeLookup, 'observing an already-durable receipt makes no Write');

    const otherReceiptId = history[3]!.saved.hostReleaseReceipt!.result_delivery_receipt_cid;
    const receiptBody = (key: string) => {
      using database = new DatabaseSync(path, {readOnly: true});
      const row = database.prepare("SELECT body FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?").get(key);
      assert.ok(row?.body instanceof Uint8Array);
      return row.body;
    };
    const replaceReceipt = (body: Uint8Array) => {
      using database = new DatabaseSync(path);
      assert.equal(database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'publication_contract' AND record_key = ?")
        .run(body, receiptId).changes, 1);
    };
    observing = false;
    const originalReceipt = receiptBody(receiptId);
    replaceReceipt(receiptBody(otherReceiptId));
    try {
      reads.length = 0;
      observing = true;
      await assert.rejects(result.deliveryAttempt(selected.id), {code: 'ClientHostFailure'});
      assertNoHistory(unrelated, 'a selected receipt with foreign bytes');
      assert.equal(writeTransactions, writesBeforeLookup);
    } finally {
      observing = false;
      replaceReceipt(originalReceipt);
    }
    reads.length = 0;
    observing = true;
    assert.deepEqual(await result.deliveryAttempt(selected.id), selected.saved);
    assertNoHistory(unrelated, 'the restored original receipt');
    assert.equal(writeTransactions, writesBeforeLookup);
    t.diagnostic('Repeated receipt lookup: three fresh selected Reads, foreign bytes refused, 0 Write transactions');

    reads.length = 0;
    const fresh = await createDelivery(result);
    assert.ok(writeTransactions > writesBeforeLookup, 'a new delivery exercises the Write observer');
    assertNoHistory(allKeys, 'new delivery');
    assert.deepEqual(new Set(reads.filter(({args}) => args[0] === 'delivery_attempt').map(({args}) => args[1])),
      new Set([fresh.keys[0]]));

    await client.close();
    client = undefined;
    observing = false;
    const database = new DatabaseSync(path, {allowExtension: false});
    let originalSchema;
    try {
      const schemas = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'result_schema'").all();
      originalSchema = schemas[0];
      assert.deepEqual(schemas.map(row => row.record_key), [description.resultSchemaCid]);
      assert.equal(database.prepare("DELETE FROM actql_records WHERE namespace = 'result_schema' AND record_key = ?")
        .run(description.resultSchemaCid).changes, 1);
    } finally {database.close();}
    client = await open();
    const missingSchema = (await client.attach(run.ref)).result('answer');
    reads.length = 0;
    observing = true;
    await assert.rejects(missingSchema.describe(), {code: 'ClientHostFailure'});
    assertNoHistory(new Set([...allKeys, ...fresh.keys]), 'missing Result schema');
    assert.deepEqual(reads.filter(({args}) => args[0] === 'delivery_attempt'), []);
    observing = false;
    await client.close();
    client = undefined;

    assert.ok(originalSchema);
    const restore = new DatabaseSync(path, {allowExtension: false});
    try {
      assert.equal(restore.prepare("SELECT 1 FROM actql_records WHERE namespace = 'result_schema'").get(), undefined);
      restore.prepare("INSERT INTO actql_records (namespace, record_key, revision, body) VALUES ('result_schema', ?, ?, ?)")
        .run(description.resultSchemaCid, originalSchema.revision!, originalSchema.body!);
    } finally {restore.close();}
    client = await open();
    const restored = (await client.attach(run.ref)).result('answer');
    assert.deepEqual(await restored.describe(), description);
    assert.deepEqual(await restored.deliveryAttempt(selected.id), selected.saved);
  } finally {
    observing = false;
    try {await client?.close();}
    finally {process.chdir(cwd);}
  }
});

test('ordinary combined Journal retries a pending Publisher return after a lost reply and refused read', async t => {
  const directory = await fs.realpath(await mkdtemp(join(tmpdir(), 'actql-publication-confirmation-')));
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(directory, stateDirectory, journalDatabaseFile);
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory}});
  const inserts = new WeakMap<StatementSync, DatabaseSync>();
  const writes = new WeakSet<DatabaseSync>();
  const {prepare, exec} = DatabaseSync.prototype;
  const runStatement = StatementSync.prototype.run;
  const firstReadFailure = Object.assign(new Error('Original publication confirmation Read refused'), {code: 'EIO'});
  const commitFailure = Object.assign(new Error('Original publication COMMIT reply lost'), {code: 'EIO'});
  let publicationWrites = 0, lostCommitReplies = 0, lostConfirmationReads = 0;
  let client: Awaited<ReturnType<typeof open>> | undefined;
  let passed = false;
  t.after(async () => {
    try { await client?.close(); }
    catch (cause) {
      t.diagnostic(`Final close: ${cause instanceof Error ? cause.message : String(cause)}`);
    } finally {
      if (passed) await rm(directory, {recursive: true, force: true});
      else t.diagnostic(`Preserved publication root: ${directory}`);
    }
  });
  const namespace = (args: unknown[]) => {
    const first = args[0];
    return first && typeof first === 'object' && '?1' in first ? first['?1'] : first;
  };
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    if (this.location() !== path) return statement;
    if (sql === localSqliteFormat.insertRecordIfAbsent) inserts.set(statement, this);
    if (/^SELECT\b/iu.test(sql) && /\bactql_records\b/u.test(sql)) {
      for (const operation of ['get', 'all'] as const) {
        const read = statement[operation];
        t.mock.method(statement, operation, function(this: StatementSync, ...args: unknown[]) {
          if (lostCommitReplies && lostConfirmationReads === 0 && namespace(args) === 'public_index') {
            lostConfirmationReads++;
            throw firstReadFailure;
          }
          return Reflect.apply(read, this, args);
        });
      }
    }
    return statement;
  });
  t.mock.method(StatementSync.prototype, 'run', function(this: StatementSync, ...args: unknown[]) {
    const result = Reflect.apply(runStatement, this, args) as ReturnType<StatementSync['run']>;
    const database = inserts.get(this);
    if (database && namespace(args) === 'public_index' && Number(result.changes) === 1) {
      writes.add(database);
      publicationWrites++;
    }
    return result;
  });
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = exec.call(this, sql);
    if (sql === 'COMMIT' && writes.delete(this) && lostCommitReplies === 0) {
      lostCommitReplies++;
      throw commitFailure;
    }
    return result;
  });
  const originalPublication = () => {
    const database = new DatabaseSync(path, {readOnly: true});
    try {
      return {
        original: database.prepare(
          `SELECT namespace, record_key, revision, body FROM actql_records
           WHERE namespace IN ('public_index', 'committed_result') ORDER BY namespace, record_key`,
        ).all(),
        capacity: database.prepare(
          `SELECT reservation_key, reserved_bytes, reserved_objects FROM actql_capacity
           WHERE namespace = 'publication_payload' ORDER BY reservation_key`,
        ).all(),
      };
    } finally { database.close(); }
  };

  client = await open();
  const query = 'WITH n AS (SELECT 9 AS id) FROM n |> RESULT answer |> WHERE id > 0 |> RESULT sibling';
  const run = await client.startSource(query, {format: 'aql'});
  assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  assert.deepEqual({publicationWrites, lostCommitReplies, lostConfirmationReads},
    {publicationWrites: 1, lostCommitReplies: 1, lostConfirmationReads: 1});
  const committed = originalPublication();
  assert.equal(committed.original.length, 3);
  assert.equal(committed.capacity.length, 2);

  try { await client.close(); }
  catch (cause) {
    assert(cause instanceof ClientError && cause.code === 'ClientCleanupPending');
    assert.deepEqual(originalPublication(), committed);
    await client.close();
  }
  client = undefined;
  assert.deepEqual(originalPublication(), committed);

  client = await open();
  const recovered = await client.attach(run.ref);
  assert.equal((await recovered.status()).status, 'succeeded');
  for (const name of ['answer', 'sibling']) {
    assert.deepEqual(await recovered.result(name).all(), [{id: 9}], name);
  }
  assert.deepEqual(originalPublication(), committed);
  assert.equal(publicationWrites, 1);
  await client.close();
  client = undefined;
  passed = true;
});

type MockAccountOptions = Parameters<typeof initializeOrdinaryMockAccount>[0];
type MockAccount = NonNullable<Awaited<ReturnType<typeof initializeOrdinaryMockAccount>>>;
type MockAccountDocument = {entries: {entry_id: string; outcome: string}[]};
type MockData = {salesforce: {Account: {rows: {Churn_Risk__c: unknown}[]}}};
type Failure = {
  code?: unknown;
  name?: unknown;
  message?: unknown;
  cause?: Failure;
  primary?: Failure;
  primaryFailure?: Failure;
  errors?: (Failure | undefined)[];
};

function describeFailure(cause: unknown, depth = 0): Failure | undefined {
  if (typeof cause !== 'object' || cause === null || depth === 6) return undefined;
  const record = cause as Record<string, unknown>;
  return {code: record.code, name: record.name, message: record.message,
    cause: describeFailure(record.cause, depth + 1),
    primary: record.primaryFailure === cause ? undefined : describeFailure(record.primaryFailure, depth + 1),
    errors: Array.isArray(record.errors) ? record.errors.slice(0, 8).map(value => describeFailure(value, depth + 1)) : undefined};
}

// Actual Common/Host/SQLite/Store/crypto/FS, in a source checkout. This is not
// a packed public-facade qualification or a permission for a live provider.
test('ordinary actual Host SELECT all close reopen and independent instances without a preload', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-host-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const cwd = process.cwd(); let a, b;
  process.chdir(directory);
  try {
    const exec = DatabaseSync.prototype.exec;
    let publishing = false, lostPayload = false, describing = false, lostManifestUse = false;
    let writeBeforeClock: DatabaseSync | undefined;
    const manifestUse = "SELECT count(*) AS total FROM actql_records WHERE namespace = 'manifest_read_grant_use'";
    const payloadReply = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      if (publishing && !lostPayload && sql === 'COMMIT' && this.prepare(
        "SELECT 1 AS present FROM actql_records WHERE namespace = 'publication_payload' LIMIT 1",
      ).get()?.present === 1) {
        exec.call(this, sql);
        lostPayload = true;
        throw new Error('Lost payload COMMIT acknowledgement');
      }
      if (describing && !lostManifestUse && sql === 'COMMIT' && this.prepare(manifestUse).get()?.total === 1) {
        exec.call(this, sql);
        lostManifestUse = true;
        throw new Error('Lost Manifest grant use COMMIT acknowledgement');
      }
      if (writeBeforeClock && sql === 'BEGIN IMMEDIATE') {
        const peer = writeBeforeClock;
        writeBeforeClock = undefined;
        peer.prepare('INSERT INTO actql_records VALUES (?, ?, 0, ?)').run(
          'test_description_observation', 'peer', Uint8Array.of(1));
      }
      return exec.call(this, sql);
    });
    a = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: join(directory, 'a')}});
    b = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: join(directory, 'b')}});
    publishing = true;
    const saved = await a.startSource('SELECT 1 AS id\n|> RESULT answer;', {format: 'aql'});
    try {
      assert.equal((await saved.wait()).status, 'succeeded');
      assert.equal(lostPayload, true);
    } finally {
      publishing = false;
    }
    assert.deepEqual(await saved.result('answer').all(), [{id: 1}]);
    const observations = await saved.observeOwners();
    assert.deepEqual(observations.ref, saved.ref);
    assert.equal(observations.owners[0]?.kind, 'observed');
    assert.equal(observations.owners[0]?.owner, 'run');
    await assert.rejects(saved.result('answer').describe({maxNodes: 5}), {code: 'ResultDescriptionTooLarge'});
    const peer = new DatabaseSync(join(directory, 'a', 'state', 'client.sqlite3'));
    writeBeforeClock = peer;
    try {
      await assert.rejects(saved.result('answer').describe(), {code: 'ResultDescriptionUnavailable'});
      assert.equal(writeBeforeClock, undefined);
      assert.equal(peer.prepare(manifestUse).get()?.total, 0);
    } finally {
      writeBeforeClock = undefined;
      peer.close();
    }
    let described;
    describing = true;
    try {described = await saved.result('answer').describe();}
    finally {
      describing = false;
      payloadReply.mock.restore();
    }
    assert.equal(lostManifestUse, true);
    assert.equal(described.resultName, 'answer');
    assert.deepEqual(described.columns.map(column => column.name), ['id']);
    const results = join(directory, 'a', 'results');
    const payloads = (await readdir(results)).filter(name => name.startsWith('payload-'));
    assert.equal(payloads.length, 1);
    const payload = join(results, payloads[0]);
    const withheld = join(directory, 'withheld-result');
    await rename(payload, withheld);
    try {
      const result = saved.result('answer');
      const reader = result.rows();
      await assert.rejects(reader[Symbol.asyncIterator]().next(), {attemptId: reader.attemptId});
      const failed = await result.deliveryAttempt(reader.attemptId);
      assert.equal(failed.kind, 'found');
      assert.equal(failed.record?.state, 'failed');
      assert.equal(failed.record?.confirmed_byte_count, 0);
    } finally {
      await rename(withheld, payload);
    }
    assert.deepEqual(await a.sql('SELECT 2 AS id').all(), [{id: 2}]);
    await a.close(); a = undefined;
    const combined = new DatabaseSync(join(directory, 'a', 'state', 'client.sqlite3'), {readOnly: true});
    const countTerminals = "SELECT count(*) AS total FROM actql_records WHERE namespace = 'delivery_record_head' AND revision = 1";
    let priorTerminals: number;
    try {
      assert.equal(combined.prepare('PRAGMA application_id').get()?.application_id, localSqliteCombinedFormat.applicationId);
      const rows = combined.prepare('SELECT count(*) AS total FROM actql_records WHERE namespace = ?');
      assert.equal(rows.get('client_local_adoption')?.total, 1);
      assert.equal(combined.prepare(
        "SELECT 1 AS present FROM actql_records WHERE namespace = 'public_index' LIMIT 1",
      ).get()?.present, 1);
      assert.equal(combined.prepare(
        "SELECT 1 AS present FROM actql_records WHERE namespace = 'committed_result' LIMIT 1",
      ).get()?.present, 1);
      assert.equal(combined.prepare(manifestUse).get()?.total, 1);
      priorTerminals = Number(combined.prepare(countTerminals).get()?.total);
    } finally {combined.close();}
    await assert.rejects(stat(join(directory, 'a', 'results', '.actql-publication.sqlite3')), {code: 'ENOENT'});
    assert.deepEqual(await b.sql('SELECT 3 AS id').all(), [{id: 3}]);
    let reading = false, lostTerminal = false;
    t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      if (reading && sql === 'COMMIT' && !lostTerminal &&
          Number(this.prepare(countTerminals).get()?.total) > priorTerminals) {
        exec.call(this, sql);
        lostTerminal = true;
        throw new Error('Lost terminal COMMIT acknowledgement');
      }
      return exec.call(this, sql);
    });
    a = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: join(directory, 'a')}});
    const attached = await a.attach(saved.ref);
    assert.equal((await attached.status()).status, 'succeeded');
    const result = attached.result('answer');
    assert.deepEqual(await result.describe(), described);
    const reader = result.rows();
    const restored = [];
    reading = true;
    try {
      for await (const row of reader) restored.push(row);
    } finally {
      reading = false;
    }
    assert.equal(lostTerminal, true);
    assert.deepEqual(restored, [{id: 1}]);
    const attempt = await result.deliveryAttempt(reader.attemptId);
    assert.equal(attempt.kind, 'found');
    assert.equal(attempt.record?.state, 'succeeded');
    assert.deepEqual(await result.deliveryAttempt('never-issued-result'), {kind: 'not_found'});
    await assert.rejects(attached.result('absent').deliveryAttempt(reader.attemptId), {code: 'ClientHostFailure'});
    assert.deepEqual(await a.sql('SELECT 4 AS id').all(), [{id: 4}]);
  } finally {try {await a?.close();} finally {try {await b?.close();} finally {process.chdir(cwd);}}}
});

test('ordinary named Result metadata expiry is scoped to its saved Run', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-description-deadline-'));
  const initialTime = Date.now();
  t.mock.timers.enable({apis: ['Date'], now: initialTime});
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory}});
  let client: Awaited<ReturnType<typeof open>> | undefined;
  const databasePath = join(directory, 'state', 'client.sqlite3');
  const readJournal = <T,>(read: (db: DatabaseSync) => T) => {
    const database = new DatabaseSync(databasePath, {readOnly: true});
    try {return read(database);}
    finally {database.close();}
  };
  const grantUses = () => readJournal(database => Number(database.prepare(
    'SELECT count(*) AS total FROM actql_records WHERE namespace = ?',
  ).get('manifest_read_grant_use')?.total));
  try {
    client = await open();
    const first = await client.startSource('SELECT 1 AS one\n|> RESULT answer;', {format: 'aql'});
    assert.equal((await first.wait({signal: AbortSignal.timeout(5000)})).status, 'succeeded');
    const deadline = readJournal(database => {
      const row = database.prepare('SELECT body FROM actql_records WHERE namespace = ?').get('client_runs');
      assert.ok(row?.body instanceof Uint8Array);
      const saved = JSON.parse(Buffer.from(row.body).toString('utf8'));
      const policy = JSON.parse(JSON.parse(saved.local_run_policy_originals).retention_policy_wire);
      return Date.parse(policy.metadata_delete_by);
    });
    assert.ok(deadline > initialTime + 3_600_000);
    t.mock.timers.setTime(initialTime + 3_600_000);
    const second = await client.startSource('SELECT 2 AS two\n|> RESULT answer;', {format: 'aql'});
    assert.equal((await second.wait({signal: AbortSignal.timeout(5000)})).status, 'succeeded');
    await client.close();

    t.mock.timers.setTime(deadline - 1);
    client = await open();
    const older = (await client.attach(first.ref)).result('answer');
    const newer = (await client.attach(second.ref)).result('answer');
    assert.deepEqual((await older.describe()).columns.map(column => column.name), ['one']);
    const beforeRefusal = grantUses();
    t.mock.timers.setTime(deadline);
    await assert.rejects(older.describe(), {code: 'ResultDescriptionUnavailable'});
    assert.equal(grantUses(), beforeRefusal);
    assert.deepEqual((await newer.describe()).columns.map(column => column.name), ['two']);
    assert.equal(grantUses(), beforeRefusal + 1);
  } finally {
    try {await client?.close();}
    finally {
      t.mock.timers.reset();
      await rm(directory, {recursive: true, force: true});
    }
  }
});

test('ordinary actual Host reclaims only the expired named Result payload', async t => {
  const directory = await mkdtemp(join(await fs.realpath(tmpdir()), 'actql-result-retirement-'));
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(directory, stateDirectory, journalDatabaseFile);
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory}});
  const results = join(directory, 'results');
  const files = async () => (await Promise.all((await readdir(results))
    .filter(name => name.startsWith('payload-')).sort().map(async name => {
      const file = await stat(join(results, name), {bigint: true});
      return {name, inode: file.ino, bytes: file.size};
    })));
  const reservations = () => {
    using db = new DatabaseSync(path, {readOnly: true});
    return db.prepare(`SELECT reservation_key, reserved_bytes FROM actql_capacity
      WHERE namespace = 'publication_payload' ORDER BY reservation_key`).all();
  };
  const delivery = () => {
    using db = new DatabaseSync(path, {readOnly: true});
    return db.prepare(`SELECT head.record_key, head.revision, hex(head.body) AS body,
        hex(receipt.body) AS receipt FROM actql_records AS head
      LEFT JOIN actql_records AS receipt ON receipt.namespace = 'publication_contract'
        AND receipt.record_key = json_extract(CAST(head.body AS TEXT), '$.result_delivery_receipt_cid')
      WHERE head.namespace = 'delivery_record_head' ORDER BY head.record_key`).all();
  };
  t.mock.timers.enable({apis: ['Date'], now: Date.now()});
  let client: Awaited<ReturnType<typeof open>> | undefined;
  const submit = async (owner: Awaited<ReturnType<typeof open>>, first: number) => {
    const source = `SELECT id, '${'x'.repeat(2048)}' AS label FROM UNNEST(GENERATE_ARRAY(${first}, ${first + 95})) AS id ORDER BY id |> RESULT answer;`;
    const run = await owner.startSource(source, {format: 'aql'});
    assert.equal((await run.wait({signal: AbortSignal.timeout(12000)})).status, 'succeeded');
    return run;
  };
  try {
    client = await open();
    const first = await submit(client, 1);
    assert.equal((await first.result('answer').all()).length, 96);
    const due = (() => {
      using db = new DatabaseSync(path, {readOnly: true});
      const row = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
      assert.ok(row?.body instanceof Uint8Array);
      const run = JSON.parse(Buffer.from(row.body).toString('utf8'));
      return Date.parse(JSON.parse(JSON.parse(run.local_run_policy_originals).retention_policy_wire).delete_by);
    })();
    await client.close();
    const [expired] = await files();
    const [originalReservation] = reservations();
    const originalDelivery = delivery();
    assert.equal(originalDelivery.length, 1);
    assert.match(String(originalDelivery[0]?.receipt), /^[A-F0-9]+$/u);
    assert.ok(expired && originalReservation && due > Date.now() + 3_600_000);

    t.mock.timers.setTime(due - 3_600_000);
    client = await open();
    const sibling = await submit(client, 201);
    await client.close();
    const before = await files();
    const beforeReservations = reservations();
    assert.equal(before.length, 2);
    assert.equal(beforeReservations.length, 2);
    assert.ok(before.some(file => file.name === expired.name));
    assert.ok(beforeReservations.some(row => row.reservation_key === originalReservation.reservation_key));

    t.mock.timers.setTime(due);
    client = await open();
    const waitUntil = performance.now() + 4_000;
    for (;;) {
      const present = await stat(join(results, expired.name)).then(() => true, (cause: unknown) => {
        if (typeof cause === 'object' && cause !== null && 'code' in cause && cause.code === 'ENOENT') return false;
        throw cause;
      });
      if (!present) break;
      assert.ok(performance.now() < waitUntil, 'Store maintenance did not reclaim the expired payload');
      await new Promise(resolve => setTimeout(resolve, 10));
    }
    assert.deepEqual(await files(), before.filter(file => file.name !== expired.name));
    assert.deepEqual(reservations(), beforeReservations.filter(row => row.reservation_key !== originalReservation.reservation_key));
    assert.deepEqual(delivery(), originalDelivery);
    const previous = await client.attach(first.ref);
    assert.equal((await previous.status()).result_availability.answer?.reason, 'retention_expired');
    await assert.rejects(previous.result('answer').all(), {code: 'ResultUnavailable'});
    const retained = (await client.attach(sibling.ref)).result('answer');
    assert.deepEqual((await retained.all()).map(row => Number(row.id)),
      Array.from({length: 96}, (_, i) => 201 + i));
  } finally {
    try {await client?.close();}
    finally {await rm(directory, {recursive: true, force: true});}
  }
});

test('ordinary actual Host verifies combined Result bytes before delivery', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-result-bytes-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const cwd = process.cwd();
  const root = join(directory, 'host');
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
  const label = 'x'.repeat(2048);
  // GENERATE_ARRAY yields INT64, which the JSONL contract represents as text.
  const rows = Array.from({length: 96}, (_, index) => ({id: String(index + 1), label}));
  const expected = Buffer.from(rows.map(row => JSON.stringify(row) + '\n').join(''));
  const sha256 = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
  let client;
  process.chdir(directory);
  try {
    client = await open();
    const original = await client.startSource(
      `SELECT id, '${label}' AS label FROM UNNEST(GENERATE_ARRAY(1, ${rows.length})) AS id ORDER BY id |> RESULT answer;`,
      {format: 'aql'},
    );
    assert.equal((await original.wait()).status, 'succeeded');
    const results = join(root, 'results');
    const payloads = (await readdir(results)).filter(name => name.startsWith('payload-'));
    assert.equal(payloads.length, 1);
    const filename = join(results, payloads[0]);
    const payload = await readFile(filename);
    const sibling = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await sibling.wait()).status, 'succeeded');
    await client.close();
    client = undefined;
    const siblingPayloads = (await readdir(results)).filter(name => name.startsWith('payload-') && name !== payloads[0]);
    assert.equal(siblingPayloads.length, 1);
    const siblingFilename = join(results, siblingPayloads[0]);
    const damagedSibling = Buffer.from(await readFile(siblingFilename));
    const digit = damagedSibling.indexOf('19');
    assert.ok(digit >= 0);
    damagedSibling[digit] = '2'.charCodeAt(0);
    await writeFile(siblingFilename, damagedSibling);
    const payloadSha = sha256(payload);
    const outputSha = sha256(expected);
    assert.notEqual(payloadSha, outputSha, 'the fixture distinguishes storage and delivery digests');

    // The native image freezes its exports. Wrap the checkout's cached module
    // before reopen and delegate every operation to the same native image.
    const files = localProjectFilesystem() as {
      openRootFile(root: unknown, name: string): object;
      fileRootRead(file: object, offset: number, length: number): Buffer;
    };
    const addon = Object.values(createRequire(import.meta.url).cache).find(entry => entry?.exports === files);
    assert.ok(addon, 'the source checkout loads Local Files through the Node module cache');
    const descriptors = new WeakSet<object>();
    const openedResults: string[] = [];
    let bytesRead = 0, hashes = 0;
    addon.exports = Object.freeze({
      ...files,
      openRootFile(parent: unknown, name: string) {
        if (name === payloads[0] || name === siblingPayloads[0]) openedResults.push(name);
        const file = files.openRootFile(parent, name);
        if (name === payloads[0]) descriptors.add(file);
        return file;
      },
      fileRootRead(file: object, offset: number, length: number) {
        const bytes = files.fileRootRead(file, offset, length);
        if (descriptors.has(file)) bytesRead += bytes.length;
        return bytes;
      },
    });
    t.after(() => {addon.exports = files;});
    client = await open();
    assert.equal(openedResults.length, 0, 'cold open leaves published payloads untouched');
    const run = await client.attach(original.ref);
    const result = run.result('answer');
    bytesRead = 0;
    const digest = Hash.prototype.digest;
    t.mock.method(Hash.prototype, 'digest', function (this: Hash, encoding?: BufferEncoding) {
      const computed = Reflect.apply(digest, this, encoding === undefined ? [] : [encoding]) as Buffer | string;
      const hex = typeof computed === 'string' ? Buffer.from(computed, encoding).toString('hex') : computed.toString('hex');
      if (hex === payloadSha) hashes++;
      return computed;
    });
    for (const observe of [() => run.status(), () => run.wait()]) {
      const state = await observe();
      assert.equal(state.status, 'succeeded');
      assert.equal(state.result_availability.answer.state, 'available');
      assert.deepEqual({bytesRead, hashes}, {bytesRead: 0, hashes: 0});
    }
    assert.ok(!openedResults.includes(siblingPayloads[0]), 'observation leaves the unrelated payload untouched');
    openedResults.length = 0;

    // This is the Local SDK's delivery sink. Capture offered bytes even if
    // decoding subsequently fails or the reader stops consuming.
    const delivered: Buffer[] = [];
    let afterFirstWrite: (() => void) | undefined;
    const write = WritableStreamDefaultWriter.prototype.write;
    t.mock.method(WritableStreamDefaultWriter.prototype, 'write',
      async function (this: WritableStreamDefaultWriter<Uint8Array>, chunk: Uint8Array) {
        const first = delivered.length === 0;
        delivered.push(Buffer.from(chunk));
        await write.call(this, chunk);
        if (first) afterFirstWrite?.();
      });
    const readRows = async (reader: ReturnType<typeof result.rows>) => {
      const found = [];
      for await (const row of reader) found.push(row);
      return found;
    };
    const reader = result.rows();
    const found = await readRows(reader);
    assert.deepEqual(found.map(row => row.id), rows.map(row => row.id));
    assert.ok(found.every(row => row.label === label), 'the SDK yields each complete label');
    assert.deepEqual({bytesRead, hashes}, {bytesRead: payload.length * 2, hashes: 1});
    assert.deepEqual(delivered.pop(), Buffer.of(0x1e), 'transport completion marker');
    assert.ok(Buffer.concat(delivered).equals(expected), 'the offered JSONL matches the selected rows');
    const completed = await result.deliveryAttempt(reader.attemptId);
    assert.equal(completed.kind, 'found');
    assert.equal(completed.record?.state, 'succeeded');
    assert.equal(completed.record?.confirmed_byte_count, expected.length);
    assert.equal(completed.record?.delivered_sha256, outputSha);
    assert.deepEqual([...new Set(openedResults)], [payloads[0]], 'delivery opens only the requested Result payload');
    const receiptCid = completed.record?.result_delivery_receipt_cid;
    assert.ok(receiptCid);
    const originalStore = new DatabaseSync(join(root, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      const row = originalStore.prepare("SELECT body FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?")
        .get(receiptCid);
      assert.ok(row?.body instanceof Uint8Array);
      const receipt = JSON.parse(Buffer.from(row.body).toString('utf8'));
      assert.equal(receipt.delivered_byte_count, expected.length);
      assert.equal(receipt.delivered_sha256, outputSha);
    } finally {originalStore.close();}

    delivered.length = 0;
    const siblingResult = (await client.attach(sibling.ref)).result('answer');
    const damagedReader = siblingResult.rows();
    await assert.rejects(readRows(damagedReader), {attemptId: damagedReader.attemptId});
    assert.ok(openedResults.includes(siblingPayloads[0]));
    assert.equal(delivered.length, 0);
    const damagedAttempt = await siblingResult.deliveryAttempt(damagedReader.attemptId);
    assert.equal(damagedAttempt.kind, 'found');
    assert.equal(damagedAttempt.record?.state, 'failed');
    assert.equal(damagedAttempt.record?.confirmed_byte_count, 0);
    assert.equal(damagedAttempt.record?.result_delivery_receipt_cid, undefined);
    assert.deepEqual(await readFile(siblingFilename), damagedSibling);

    delivered.length = 0;
    const corrupt = Buffer.from(payload);
    const text = corrupt.lastIndexOf(label);
    assert.ok(text >= 0);
    corrupt[text] = 'y'.charCodeAt(0); // Same length and still a valid serialized row.
    await writeFile(filename, corrupt);
    try {
      const refused = result.rows();
      await assert.rejects(readRows(refused), {attemptId: refused.attemptId});
      assert.equal(delivered.length, 0);
      const attempt = await result.deliveryAttempt(refused.attemptId);
      assert.equal(attempt.kind, 'found');
      assert.equal(attempt.record?.state, 'failed');
      assert.equal(attempt.record?.confirmed_byte_count, 0);
    } finally {
      await writeFile(filename, payload);
    }

    const withheld = join(directory, 'withheld-result');
    for (const stop of ['generation change', 'cancellation'] as const) {
      delivered.length = 0;
      const controller = new AbortController();
      let stopped = false;
      afterFirstWrite = () => {
        if (stop === 'generation change') renameSync(filename, withheld);
        else controller.abort();
        stopped = true;
      };
      const interrupted = result.rows({signal: controller.signal});
      try {
        await assert.rejects(readRows(interrupted), {attemptId: interrupted.attemptId}, stop);
        assert.equal(stopped, true, stop);
        assert.equal(delivered.length, 1, stop);
        assert.ok(delivered[0].length > 0 && delivered[0].length < expected.length, stop);
        assert.ok(delivered[0].equals(expected.subarray(0, delivered[0].length)), stop);
        const attempt = await result.deliveryAttempt(interrupted.attemptId);
        assert.equal(attempt.kind, 'found');
        assert.equal(attempt.record?.state, stop === 'cancellation' ? 'cancelled' : 'failed');
        assert.equal(attempt.record?.result_delivery_receipt_cid, undefined);
      } finally {
        afterFirstWrite = undefined;
        if (stopped && stop === 'generation change') await rename(withheld, filename);
      }
    }
  } catch (cause) {
    t.diagnostic(JSON.stringify(describeFailure(cause)));
    throw cause;
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary actual Host delivers the same attempt once across concurrent readers', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-delivery-attempt-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const cwd = process.cwd(), root = join(directory, 'host');
  let client;
  process.chdir(directory);
  try {
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
    const run = await client.startSource('SELECT 1 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    const result = run.result('answer');
    const attemptId = globalThis.crypto.randomUUID();
    const uuid = t.mock.method(globalThis.crypto, 'randomUUID', () => attemptId);
    let readers;
    try {readers = [result.rows(), result.rows()];}
    finally {uuid.mock.restore();}

    const rows: unknown[][] = [[], []];
    const deliveries = await Promise.allSettled(readers.map(async (reader, index) => {
      assert.equal(reader.attemptId, attemptId);
      for await (const row of reader) rows[index].push(row);
    }));
    const winner = deliveries.findIndex(delivery => delivery.status === 'fulfilled');
    assert.notEqual(winner, -1);
    assert.deepEqual(rows[winner], [{id: 1}]);
    assert.deepEqual(rows[1 - winner], []);
    const refused = deliveries[1 - winner];
    assert.equal(refused.status, 'rejected');
    assert.equal(refused.reason.code, 'ClientHostFailure');
    const retained = await result.deliveryAttempt(attemptId);
    assert.ok(retained.kind === 'found');
    assert.equal(retained.record?.state, 'succeeded');
    assert.ok(retained.hostReleaseReceipt);
    const receiptId = retained.hostReleaseReceipt.result_delivery_receipt_cid;

    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const path = join(root, stateDirectory, journalDatabaseFile);
    const deliveryOriginals = () => {
      const database = new DatabaseSync(path, {readOnly: true});
      try {
        return database.prepare(`SELECT namespace, record_key, revision, CAST(body AS TEXT) AS wire
          FROM actql_records
          WHERE namespace IN ('delivery_attempt', 'delivery_record_head', 'result_read_grant_usage')
            OR (namespace = 'publication_contract' AND json_extract(CAST(body AS TEXT), '$.version')
              IN ('actql-delivery-attempt/0.1', 'actql-result-delivery-receipt/0.1'))
          ORDER BY namespace, record_key`).all();
      } finally {database.close();}
    };
    const saved = deliveryOriginals();
    assert.deepEqual(saved.filter(row => row.namespace === 'delivery_attempt').map(row => row.wire),
      [retained.attempt.delivery_attempt_cid]);
    assert.deepEqual(saved.filter(row => row.namespace === 'delivery_record_head').map(row => row.revision), [1]);
    const usages = saved.filter(row => row.namespace === 'result_read_grant_usage');
    assert.equal(usages.length, 1);
    const usage = JSON.parse(String(usages[0].wire));
    assert.equal(usage.use_count, 1);
    assert.deepEqual(usage.delivery_attempt_cids, [retained.attempt.delivery_attempt_cid]);
    const contracts = saved.filter(row => row.namespace === 'publication_contract');
    assert.deepEqual(contracts.map(row => row.record_key).sort(), [
      retained.attempt.delivery_attempt_cid, receiptId,
    ].sort());

    await client.close();
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
    const attached = await client.attach(run.ref);
    assert.deepEqual(await attached.result('answer').deliveryAttempt(attemptId), retained);
    assert.deepEqual(deliveryOriginals(), saved);

    const reopenedResult = attached.result('answer');
    const secondReader = reopenedResult.rows();
    assert.notEqual(secondReader.attemptId, attemptId);
    const repeated = [];
    for await (const row of secondReader) repeated.push(row);
    assert.deepEqual(repeated, rows[winner]);
    const second = await reopenedResult.deliveryAttempt(secondReader.attemptId);
    assert.equal(second.kind, 'found');
    assert.equal(second.record?.state, 'succeeded');
    assert.notEqual(second.attempt.delivery_attempt_cid, retained.attempt.delivery_attempt_cid);
    assert.ok(second.hostReleaseReceipt);
    const secondReceiptId = second.hostReleaseReceipt.result_delivery_receipt_cid;
    assert.notEqual(secondReceiptId, receiptId);
    assert.notEqual(second.hostReleaseReceipt.authorization_context_cid, retained.hostReleaseReceipt.authorization_context_cid);
    assert.equal(second.hostReleaseReceipt.delivered_sha256, retained.hostReleaseReceipt.delivered_sha256);
    assert.equal(second.hostReleaseReceipt.delivered_byte_count, retained.hostReleaseReceipt.delivered_byte_count);
    const both = deliveryOriginals();
    const originalReceipts = both.filter(row => row.record_key === receiptId);
    const otherReceipts = both.filter(row => row.record_key === secondReceiptId);
    assert.deepEqual(originalReceipts, contracts.filter(row => row.record_key === receiptId));
    assert.equal(otherReceipts.length, 1);
    const usedAttempts = both.filter(row => row.namespace === 'result_read_grant_usage')
      .flatMap(row => (JSON.parse(String(row.wire)).delivery_attempt_cids as string[]));
    assert.deepEqual(usedAttempts.sort(), [retained.attempt.delivery_attempt_cid, second.attempt.delivery_attempt_cid].sort());

    const replaceOriginalReceipt = (wire: unknown) => {
      assert(typeof wire === 'string');
      const database = new DatabaseSync(path);
      try {
        const update = database.prepare('UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ?');
        assert.equal(update.run(Buffer.from(wire), 'publication_contract', receiptId).changes, 1);
      } finally {database.close();}
    };
    await client.close();
    replaceOriginalReceipt(otherReceipts[0].wire);
    try {
      client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
      const changed = (await client.attach(run.ref)).result('answer');
      await assert.rejects(changed.deliveryAttempt(attemptId), {code: 'ClientHostFailure'});
      assert.deepEqual(await changed.deliveryAttempt(secondReader.attemptId), second);
    } finally {
      await client.close();
      replaceOriginalReceipt(originalReceipts[0].wire);
    }

    client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
    const coldResult = (await client.attach(run.ref)).result('answer');
    assert.deepEqual(await coldResult.deliveryAttempt(attemptId), retained);
    assert.deepEqual(await coldResult.deliveryAttempt(secondReader.attemptId), second);
    assert.deepEqual(deliveryOriginals(), both);
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary actual Host rejects a changed committed Result after admitting the same Store', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-original-result-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const root = join(directory, 'host');
  const cwd = process.cwd();
  let client;
  process.chdir(directory);
  try {
    let measuring = false;
    let markReads = 0;
    const readResultKeys = new Set<string>();
    const prepare = DatabaseSync.prototype.prepare;
    t.mock.method(DatabaseSync.prototype, 'prepare', function (this: DatabaseSync, sql: string) {
      const statement = prepare.call(this, sql);
      const mark = /^PRAGMA main\.data_version$/i.test(sql);
      if (mark || sql === localSqliteCombinedFormat.observeRecord || sql === localSqliteCombinedFormat.copyExactRecord) {
        statement.get = new Proxy(statement.get, {
          apply(get, receiver, parameters: unknown[]) {
            if (measuring && mark) markReads++;
            const bindings = parameters[0] as Record<string, unknown> | undefined;
            const key = bindings?.['?2'];
            if (measuring && bindings?.['?1'] === 'committed_result' && typeof key === 'string') {
              readResultKeys.add(key);
            }
            return Reflect.apply(get, receiver, parameters);
          },
        });
      }
      return statement;
    });
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
    const run = await client.startSource(
      'WITH n AS (SELECT 1 AS id) FROM n |> RESULT answer |> WHERE id > 0 |> RESULT sibling', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    const result = run.result('answer');
    const attempt = globalThis.crypto.randomUUID();
    const lookup = async () => {
      measuring = true;
      try { return await result.deliveryAttempt(attempt); }
      finally { measuring = false; }
    };
    assert.equal((await lookup()).kind, 'not_found');
    assert.equal((await lookup()).kind, 'not_found');

    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const peer = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile));
    try {
      const select = peer.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'committed_result' " +
        "AND json_extract(CAST(body AS TEXT), '$[2]') = ?");
      const sibling = select.get('sibling');
      assert.ok(typeof sibling?.record_key === 'string' && sibling.body instanceof Uint8Array);
      const siblingKey = sibling.record_key;
      const row = select.get('answer');
      assert.ok(typeof row?.record_key === 'string' && row.body instanceof Uint8Array);
      const {record_key: key, body} = row;
      const update = peer.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'committed_result' AND record_key = ?");
      const wrongCid = 'sha256:' + 'b'.repeat(64);
      const changedSibling = JSON.parse(Buffer.from(sibling.body).toString('utf8')) as unknown[];
      changedSibling[4] = wrongCid;
      assert.equal(update.run(Buffer.from(JSON.stringify(changedSibling)), siblingKey).changes, 1);
      assert.equal((await lookup()).kind, 'not_found');
      assert.equal(update.run(sibling.body, siblingKey).changes, 1);
      // Private tuple positions: program, artifact, material generation, and field order.
      for (const [index, replacement] of [[4, wrongCid], [5, wrongCid], [12, wrongCid], [21, ['other']]] as const) {
        const changed = JSON.parse(Buffer.from(body).toString('utf8')) as unknown[];
        changed[index] = replacement;
        assert.equal(update.run(Buffer.from(JSON.stringify(changed)), key).changes, 1);
        await assert.rejects(lookup(), {code: 'ClientHostFailure'});
        assert.equal(update.run(body, key).changes, 1);
        assert.equal((await lookup()).kind, 'not_found');
      }
      await checkStoredResultRetentionVariants(peer, async field => {
        await assert.rejects(lookup(), {code: 'ClientHostFailure'}, field);
      });
      assert.equal((await lookup()).kind, 'not_found');
      assert.deepEqual([...readResultKeys], [key]);
    } finally { peer.close(); }
    assert.equal(markReads, 0);
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary actual Host rejects a changed committed Result index without rebuilding it', async t => {
  const directory = await fs.realpath(await mkdtemp(join(tmpdir(), 'actql-selected-publication-index-')));
  const root = join(directory, 'host');
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const path = join(root, stateDirectory, journalDatabaseFile);
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root}});
  let passed = false;
  t.after(async () => {
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Original committed index and sibling retained at ${directory}`);
  });

  const cwd = process.cwd();
  let client;
  try {
    process.chdir(directory);
    client = await open();
    const selected = await client.startSource('SELECT 17 AS id |> RESULT answer;', {format: 'aql'});
    const sibling = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await selected.wait()).status, 'succeeded');
    assert.equal((await sibling.wait()).status, 'succeeded');
    await client.close();
    client = undefined;

    function publicationRows() {
      const database = new DatabaseSync(path, {readOnly: true});
      try {
        return database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
          WHERE namespace IN ('publication_contract', 'public_index', 'committed_result')
          ORDER BY namespace, record_key`).all();
      } finally {database.close();}
    }
    function setPublicationBody(namespace: string, key: string, bytes: Uint8Array) {
      const database = new DatabaseSync(path);
      try {
        const statement = database.prepare('UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ?');
        assert.equal(statement.run(bytes, namespace, key).changes, 1);
      } finally {database.close();}
    }
    function publicationHead(runDefinitionCid: string) {
      const database = new DatabaseSync(path, {readOnly: true});
      try {
        const row = database.prepare(`SELECT record_key, body, json_extract(CAST(body AS TEXT), '$[1][3]') AS cid
          FROM actql_records WHERE namespace = 'public_index'
          AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?`).get(runDefinitionCid);
        assert.ok(typeof row?.record_key === 'string' && row.body instanceof Uint8Array && typeof row.cid === 'string');
        return {key: row.record_key, body: row.body, cid: row.cid};
      } finally {database.close();}
    }
    const selectedHead = publicationHead(selected.ref.runDefinitionCid);
    const siblingHead = publicationHead(sibling.ref.runDefinitionCid);
    const selectedCid = selectedHead.cid;
    const siblingCid = siblingHead.cid;
    assert.notEqual(selectedCid, siblingCid);
    const original = publicationRows().find(row => row.namespace === 'publication_contract' && row.record_key === selectedCid);
    assert.ok(original?.body instanceof Uint8Array);
    const publicationPaths = async () => (await readdir(join(root, 'publication'), {recursive: true})).sort();
    const namesBefore = await publicationPaths();
    setPublicationBody('publication_contract', selectedCid, Buffer.from('{}'));
    const beforeOpen = publicationRows();

    const publicationReads: {namespace: string; key: unknown}[] = [];
    const prepare = DatabaseSync.prototype.prepare;
    t.mock.method(DatabaseSync.prototype, 'prepare', function (this: DatabaseSync, sql: string) {
      const statement = prepare.call(this, sql);
      if (this.location() === path && /^SELECT .* FROM main\.actql_records WHERE namespace = \?1/u.test(sql)) {
        const get = statement.get;
        statement.get = new Proxy(get, {
          apply(read, receiver, parameters: unknown[]) {
            const bindings = parameters[0] as Record<string, unknown> | undefined;
            const namespace = bindings?.['?1'];
            if (namespace === 'publication_contract' || namespace === 'public_index' || namespace === 'committed_result') {
              publicationReads.push({namespace, key: bindings?.['?2']});
            }
            return Reflect.apply(read, receiver, parameters);
          },
        });
      }
      return statement;
    });

    client = await open();
    assert.equal(publicationReads.length, 0, 'cold open does not read or enumerate published history');
    assert.deepEqual(publicationRows(), beforeOpen);
    const unrelated = await client.attach(sibling.ref);
    assert.deepEqual(unrelated.ref, sibling.ref);
    assert.equal((await unrelated.result('answer').describe()).resultName, 'answer');
    const contractKeys = () => publicationReads.filter(read => read.namespace === 'publication_contract').map(read => read.key);
    assert.ok(contractKeys().includes(siblingCid));
    assert.ok(!contractKeys().includes(selectedCid));
    const corrupted = publicationRows();
    const originalKeys = new Set(beforeOpen.map(row => `${row.namespace}/${row.record_key}`));
    const isOriginal = (row: (typeof corrupted)[number]) => originalKeys.has(`${row.namespace}/${row.record_key}`);
    assert.deepEqual(corrupted.filter(isOriginal), beforeOpen);
    const added = corrupted.filter(row => !isOriginal(row));
    assert.equal(added.length, 1);
    const [grantRow] = added;
    assert.ok(grantRow?.namespace === 'publication_contract' && grantRow.body instanceof Uint8Array);
    const grant = JSON.parse(Buffer.from(grantRow.body).toString('utf8'));
    assert.equal(grant.version, 'actql-manifest-read-grant/0.1');
    assert.equal(grant.run_definition_cid, sibling.ref.runDefinitionCid);

    const retained = await client.attach(selected.ref);
    assert.deepEqual(retained.ref, selected.ref);
    await assert.rejects(retained.result('answer').describe(), {code: 'ClientHostFailure'});
    assert.ok(contractKeys().includes(selectedCid));
    assert.deepEqual(publicationRows(), corrupted, 'refusal neither repairs the selected body nor writes more publication records');
    assert.deepEqual(await publicationPaths(), namesBefore);
    assert.deepEqual(await unrelated.result('answer').all(), [{id: 19}]);
    await client.close();
    client = undefined;

    setPublicationBody('publication_contract', selectedCid, original.body);
    const [headFormat, headRoot, receipt, capture, request, attempt, ...headSuffix] =
      JSON.parse(Buffer.from(selectedHead.body).toString('utf8'));
    assert.equal(attempt, JSON.parse(Buffer.from(original.body).toString('utf8')).publication_attempt_cid);
    const [, , , , , siblingAttempt] = JSON.parse(Buffer.from(siblingHead.body).toString('utf8'));
    assert.match(siblingAttempt, /^sha256:[0-9a-f]{64}$/u);
    assert.notEqual(attempt, siblingAttempt);
    const foreignAttempt = Buffer.from(JSON.stringify([headFormat, headRoot, receipt, capture, request, siblingAttempt, ...headSuffix]));
    assert.equal(foreignAttempt.byteLength, selectedHead.body.byteLength);
    setPublicationBody('public_index', selectedHead.key, foreignAttempt);
    const beforeAttemptRefusal = publicationRows();
    publicationReads.length = 0;
    client = await open();
    assert.equal(publicationReads.length, 0);
    const mismatchedAttempt = await client.attach(selected.ref);
    await assert.rejects(mismatchedAttempt.result('answer').describe(), {code: 'ClientHostFailure'});
    assert.ok(contractKeys().includes(selectedCid));
    assert.ok(!contractKeys().includes(siblingCid));
    assert.deepEqual(publicationRows(), beforeAttemptRefusal);
    assert.deepEqual(await publicationPaths(), namesBefore);
    await client.close();
    client = undefined;
    setPublicationBody('public_index', selectedHead.key, selectedHead.body);

    const committedResultKey = (index: string) => createHash('sha256')
      .update(JSON.stringify([index, 'answer'])).digest('hex');
    const selectedResultKey = committedResultKey(selectedCid);
    const siblingResultKey = committedResultKey(siblingCid);
    const savedResults = publicationRows().filter(row => row.namespace === 'committed_result');
    const selectedResult = savedResults.find(row => row.record_key === selectedResultKey);
    const siblingResult = savedResults.find(row => row.record_key === siblingResultKey);
    assert.ok(selectedResult?.body instanceof Uint8Array);
    assert.ok(siblingResult?.body instanceof Uint8Array);
    assert.notDeepEqual(selectedResult.body, siblingResult.body);

    const [version, rootTuple, ...resultFields] = JSON.parse(Buffer.from(selectedResult.body).toString('utf8'));
    assert.deepEqual(rootTuple.slice(0, 4), [selected.ref.namespaceId, selected.ref.authorityScopeCid,
      selected.ref.runDefinitionCid, selectedCid]);
    const withRoot = (replacement: readonly string[]) =>
      Buffer.from(JSON.stringify([version, replacement, ...resultFields]));
    for (const replacement of [
      siblingResult.body,
      withRoot(['foreign-namespace', ...rootTuple.slice(1)]),
      withRoot([rootTuple[0], 'sha256:' + 'f'.repeat(64), ...rootTuple.slice(2)]),
      withRoot([...rootTuple.slice(0, 2), sibling.ref.runDefinitionCid, ...rootTuple.slice(3)]),
    ]) {
      setPublicationBody('committed_result', selectedResultKey, replacement);
      const foreign = publicationRows();
      publicationReads.length = 0;
      client = await open();
      assert.equal(publicationReads.length, 0);
      const mismatched = await client.attach(selected.ref);
      await assert.rejects(mismatched.result('answer').describe(), {code: 'ClientHostFailure'});
      assert.ok(publicationReads.some(read => read.namespace === 'committed_result' && read.key === selectedResultKey));
      assert.ok(!publicationReads.some(read => read.namespace === 'committed_result' && read.key === siblingResultKey));
      assert.deepEqual(publicationRows(), foreign);
      assert.deepEqual(await publicationPaths(), namesBefore);
      await client.close();
      client = undefined;
    }

    setPublicationBody('committed_result', selectedResultKey, selectedResult.body);
    for (const [namespace, key] of [
      ['publication_contract', selectedCid],
      ['committed_result', selectedResultKey],
    ]) {
      const saved = publicationRows().find(row => row.namespace === namespace && row.record_key === key);
      assert.ok(typeof saved?.revision === 'number' && saved.body instanceof Uint8Array);
      const database = new DatabaseSync(path);
      try {
        assert.equal(database.prepare('DELETE FROM actql_records WHERE namespace = ? AND record_key = ?')
          .run(namespace, key).changes, 1);
      } finally {database.close();}

      const missing = publicationRows();
      publicationReads.length = 0;
      try {
        client = await open();
        assert.equal(publicationReads.length, 0);
        const incomplete = await client.attach(selected.ref);
        const result = incomplete.result('answer');
        for (const read of [() => result.describe(), () => result.all(),
          () => result.deliveryAttempt(globalThis.crypto.randomUUID())]) {
          publicationReads.length = 0;
          await assert.rejects(read, {code: 'ClientHostFailure'});
          assert.ok(publicationReads.some(read => read.namespace === namespace && read.key === key));
          assert.ok(!publicationReads.some(read => read.key === siblingResultKey));
        }
        assert.deepEqual(publicationRows(), missing);
        assert.deepEqual(await publicationPaths(), namesBefore);
        const unaffected = await client.attach(sibling.ref);
        assert.deepEqual(await unaffected.result('answer').all(), [{id: 19}]);
      } finally {
        try {await client?.close();} finally {
          client = undefined;
          const restore = new DatabaseSync(path);
          try {
            assert.equal(restore.prepare('INSERT INTO actql_records (namespace, record_key, revision, body) VALUES (?, ?, ?, ?)')
              .run(namespace, key, saved.revision, saved.body).changes, 1);
          } finally {restore.close();}
        }
      }
    }
    client = await open();
    const restored = await client.attach(selected.ref);
    assert.deepEqual(await restored.result('answer').all(), [{id: 17}]);
    const unaffected = await client.attach(sibling.ref);
    assert.deepEqual(await unaffected.result('answer').all(), [{id: 19}]);
    await client.close();
    client = undefined;
    passed = true;
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary combined Journal shares one byte and object limit with keyed Raw', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-raw-capacity-'));
  const journals: ReturnType<typeof prepareOrdinaryHostJournal>[] = [];
  t.after(async () => {
    for (const journal of journals) {
      assert.equal((await journal.closeValuesJournal()).pending, false);
      assert.equal((await journal.close()).pending, false);
    }
    await rm(directory, {recursive: true, force: true});
  });
  const capacityBytes = 4096, maxObjects = 3;
  async function open(name: string, {capacityBytes: bytes = capacityBytes, maxObjects: maximum = maxObjects, withKey = true, useCheckpointKey = false} = {}) {
    const root = join(directory, name);
    const journal = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
    const accountMoon = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
    journals.push(journal);
    const {openPublisher} = await journal.openCanonicalValuesInstallation({
      directory: join(root, 'publication'), capacityBytes: bytes, maxObjects: maximum,
      maxObjectBytes: bytes, maxContractNodes: 4096, maxContractDepth: 64,
    }, {profile: 'standard', moon: accountMoon, principal: 'ordinary-test', observedAt: '2026-10-13T00:00:04.000Z',
      subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
    const publisher = await openPublisher();
    if (useCheckpointKey) {
      const raw = await publisher.withCheckpointEvidenceKey(({key}) => publisher.bindPrivateEvidence(key));
      return {root, publisher, raw};
    }
    const key = withKey ? Buffer.alloc(32, 42) : undefined;
    try {return {root, publisher, raw: publisher.bindPrivateEvidence(key)};}
    finally {key?.fill(0);}
  }
  const digest = (body: string | Uint8Array) => 'sha256:' + createHash('sha256').update(body).digest('hex');
  const body = Buffer.from('original keyed Raw bytes');
  const binding = {name: 'lookup_raw_response' as const, wire: '{"original":"descriptor"}',
    semanticCid: digest('semantic'), holdingCid: digest('holding'), contentCid: digest(body), byteCount: body.length};

  const rawFirst = await open('raw-first', {useCheckpointKey: true});
  const evidenceLoan = rawFirst.publisher.bindModelEvidenceKey(undefined);
  const evidenceCapacity = () => evidenceLoan(({remaining_capacity}) => remaining_capacity());
  assert.deepEqual(await evidenceCapacity(), {bytes: BigInt(capacityBytes), objects: BigInt(maxObjects)});
  const holding = await preparePrivatePublicationHolding(rawFirst.raw, binding, body).commit();
  const rawBytes = holding.objects.reduce((total, object) => total + object.byte_count, 0);
  const remaining = capacityBytes - rawBytes;
  assert.equal(holding.objects.length, 2);
  assert.deepEqual(await evidenceCapacity(), {bytes: BigInt(remaining), objects: 1n});
  const supports = (requiredBytes: number, objectCount = 1) =>
    rawFirst.publisher.view.publicationCapacitySupports({requiredBytes, objectCount, maxObjectBytes: requiredBytes});
  assert.equal(supports(remaining), true);
  assert.equal(supports(remaining + 1), false);
  assert.equal(supports(remaining, 2), false);

  await t.test('Table Effect uses the existing Checkpoint key and the same physical Store capacity', async () => {
    const capture = {name: 'effect_capture' as const, wire: '{"original":"table capture"}',
      semanticCid: digest('table manifest'), holdingCid: digest('table physical holding')};
    const sqliteFiles = async () => (await readdir(rawFirst.root, {recursive: true}))
      .filter(name => name.endsWith('.sqlite3')).sort();
    const before = await sqliteFiles();
    const evidence = await rawFirst.raw.effectCapture();
    const retained = await preparePrivatePublicationHolding(evidence, capture).commit();
    assert.equal(retained.namespace, 'publication-private');
    assert.equal(retained.manifest_cid, capture.semanticCid);
    assert.equal(retained.objects.length, 1);
    const [object] = retained.objects;
    assert.deepEqual(await evidenceCapacity(), {bytes: BigInt(remaining - object.byte_count), objects: 0n});
    assert.deepEqual(await evidence.readPrivateEvidence(capture.name, capture.semanticCid, capture.holdingCid),
    Buffer.from(capture.wire));
    const envelope = JSON.parse(await readFile(join(rawFirst.root, 'publication', 'objects', object.cid.slice(7)), 'utf8'));
    const checkpointKey = await readFile(join(rawFirst.root, 'checkpoints', 'private-evidence.key'));
    const rawKey = Buffer.alloc(32, 42);
    function openEnvelope(key: Buffer) {
      const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
      decipher.setAAD(Buffer.from(`actql-private-publication-evidence/0.1\0effect_capture\0${capture.semanticCid}`));
      decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
      return Buffer.concat([decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]);
    }
    try {
      assert.deepEqual(openEnvelope(checkpointKey), Buffer.from(capture.wire));
      assert.throws(() => openEnvelope(rawKey));
    } finally {
      checkpointKey.fill(0);
      rawKey.fill(0);
    }
    const after = await sqliteFiles();
    assert.deepEqual(after, before);
    assert.equal(after.some(name => /(?:^|\/)(?:client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(name)),
      false);
  });

  const valuesFirst = await open('values-first');
  const usage = {bytes: BigInt(remaining + 1), objects: 1n, reservations: 1n};
  valuesFirst.publisher.database.store.write(rows => rows.insertNamespaceUsage('publication_payload', usage));
  const rejected = preparePrivatePublicationHolding(valuesFirst.raw, binding, body);
  await assert.rejects(rejected.commit(), {code: 'PublicationStoreCapacity'});
  assert.equal(await rejected.abort(), true);
  assert.deepEqual(valuesFirst.raw.usage(), {bytes: 0n, objects: 0n});

  valuesFirst.publisher.database.store.write(rows =>
    rows.replaceNamespaceUsage('publication_payload', usage, {...usage, bytes: BigInt(remaining)}));
  const exact = await preparePrivatePublicationHolding(valuesFirst.raw, binding, body).commit();
  assert.equal(exact.objects.reduce((total, object) => total + object.byte_count, 0), rawBytes);
  assert.equal(valuesFirst.publisher.view.publicationCapacitySupports({requiredBytes: 1, objectCount: 0, maxObjectBytes: 1}), false);

  const originals = ['retention_contract', 'metadata_retention_policy', 'clock_contract', 'data_policy'].map(kind => {
    const wire = JSON.stringify({fixture: kind});
    return {kind, cid: digest(kind), wire};
  });
  const {name: _lookupName, ...rawBinding} = binding;
  const modelBinding = {...rawBinding, name: 'model_raw_response' as const};
  const model = (await open('model-raw', {maxObjects: 8})).raw;
  for (const {cid, wire} of originals) await model.putSemantic(wire, cid);
  assert.equal(await model.confirmModelRawCaptureOriginals(originals, model.storeAuthorityCid), true);
  await assert.rejects(model.confirmModelRawCaptureOriginals(
    [{...originals[0], wire: '{}'}, ...originals.slice(1)], model.storeAuthorityCid), {code: 'PublicationModelRawOriginalMismatch'});
  await t.test('Model Raw keeps the legacy key, AAD, envelope and holding kind', async () => {
    const modelHolding = await preparePrivatePublicationHolding(model, modelBinding, body).commit();
    assert.equal(modelHolding.version, 'actql-local-physical-holding/0.1');
    assert.equal(modelHolding.namespace, 'publication-private');
    assert.equal(modelHolding.holding_cid, rawBinding.holdingCid);
    assert.equal(modelHolding.manifest_cid, rawBinding.semanticCid);
    assert.equal(modelHolding.objects.length, 2);

    const roles = ['model_raw_descriptor', 'model_raw_content'];
    const plaintext = [Buffer.from(rawBinding.wire), body];
    const key = Buffer.alloc(32, 42);
    try {
      for (const [index, object] of modelHolding.objects.entries()) {
        const envelope = JSON.parse(await readFile(join(directory, 'model-raw', 'publication', 'objects', object.cid.slice(7)), 'utf8'));
        assert.equal(envelope.version, 'actql-private-publication-evidence/0.1');
        const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
        decipher.setAAD(Buffer.from(`actql-private-publication-evidence/0.1\0${roles[index]}\0${rawBinding.semanticCid}`));
        decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
        assert.deepEqual(Buffer.concat([decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]), plaintext[index]);
      }
    } finally {key.fill(0);}
    assert.deepEqual((await model.confirmModelRawEvidence(rawBinding))?.bytes, body);
    await assert.rejects(model.confirmLookupRawEvidence(rawBinding), {code: 'PublicationPrivateEvidenceCorrupt'});
  });

  const withoutKey = (await open('missing-raw-key', {withKey: false})).raw;
  const unkeyed = preparePrivatePublicationHolding(withoutKey, modelBinding, body);
  await assert.rejects(unkeyed.commit(), {code: 'PublicationPrivateEvidenceKeyUnavailable'});
  assert.equal(await unkeyed.abort(), true);
  assert.deepEqual(withoutKey.usage(), {bytes: 0n, objects: 0n});

  const {createGeneratedContentFixture, generatedContentFixtureControl} =
    await import(new URL('./fixtures/generated-content.fixture.mjs', import.meta.url).href);
  const generated = await createGeneratedContentFixture(t);
  await generated.physical.prepared.release();
  const control: ReturnType<typeof runtimeCore>['contentGenerationControl'] = generatedContentFixtureControl;
  const publications = runtimeCore(moon).publicationControl;
  const graph = selectInstalledSerializationGraph({moon, control: publications, preparedProgram: generated.prepared});
  const compiled = publications.prepareCheckedClientCompiledRun(generated.prepared, 'serialization',
    {executionContextCid: digest('execution context'), hostPolicyCid: digest('host policy'),
      expiresAt: '2026-10-14T00:00:00.000Z'}, graph);
  const definition = publications.defineCheckedClientCompiledRun(compiled, {namespaceId: 'fixture',
    runId: 'combined-generated-content', createdAt: '2026-10-13T00:00:04.000Z', validUntil: '2026-10-14T00:00:00.000Z'});
  const bytes = Buffer.from('id\n');
  for (const [name, availableBytes, availableObjects] of [
    ['exact', bytes.length, 1], ['byte-over', bytes.length - 1, 1], ['object-over', bytes.length, 0],
  ] as const) {
    const {root, publisher, raw} = await open('content-' + name,
      {capacityBytes, maxObjects: 3 + availableObjects});
    const encoder = control.encoder(generated.barrier, {maxRows: 10, maxBytes: 32, maxValueNodes: 100,
      maxValueDepth: 8, maxFrames: 20});
    const input = generated.bindInput(encoder);
    const selected = publications.prepareNodeGeneratedContent(publisher.generatedContentStorage,
      compiled, definition, encoder);
    const retained = {bytes: BigInt(remaining - availableBytes), objects: 1n, reservations: 1n};
    publisher.database.store.write(rows => {
      rows.insertNamespaceUsage('publication_payload', retained);
      const total = rows.storeUsage(1n)!;
      rows.replaceStoreUsage(1n, total, {...total, reservations: 1n});
    });
    await preparePrivatePublicationHolding(raw, binding, body).commit();
    const rawOriginal = {bytes: BigInt(rawBytes), objects: 2n};
    assert.deepEqual(raw.usage(), rawOriginal);
    const results = join(root, 'results');
    const before = await readdir(results);
    try {
      const written = control.writeInput(input, 1000, () => true, undefined, {holding: selected});
      if (name !== 'exact') {
        await assert.rejects(written, {code: 'PublicationStoreCapacity'});
        assert.deepEqual(await readdir(results), before);
        assert.deepEqual(publisher.database.store.read(rows => rows.namespaceUsage('publication_payload')), retained);
      } else {
        assert.equal((await written).sizeBytes, bytes.length);
        const limits = {maxBytes: 4096, maxNodes: 100, maxDepth: 8, maxTextUnits: 4096};
        const candidate = control.candidate(encoder,
          {...generated.binding, content_store_cid: publisher.view.storeAuthorityCid}, limits);
        control.persistNodeContent(selected, candidate, () => true, limits);
        const files = (await readdir(results)).filter(file => !before.includes(file));
        assert.equal(files.length, 1);
        assert.deepEqual(await readFile(join(results, files[0])), bytes);
        assert.deepEqual(publisher.database.store.read(rows => rows.namespaceUsage('publication_payload')),
          {bytes: retained.bytes + BigInt(bytes.length), objects: 2n, reservations: 2n});
      }
      assert.deepEqual(raw.usage(), rawOriginal);
    } finally {
      control.retireNodeContent(selected);
    }
  }
});

test('ordinary combined Journal retries a pending Publisher return before retiring SQLite', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-combined-return-'));
  let currentFailure: Error | undefined;
  const journal = prepareOrdinaryHostJournal({host: {}, installation: {get root() {
    if (currentFailure !== undefined) throw currentFailure;
    return root;
  }}, generation: {}});
  const accountMoon = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
  t.after(async () => { await journal.close(); await rm(root, {recursive: true, force: true}); });
  const {openPublisher} = await journal.openCanonicalValuesInstallation({
    directory: join(root, 'publication'), capacityBytes: 1024 * 1024, maxObjects: 16,
    maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64,
  }, {profile: 'standard', moon: accountMoon, principal: 'ordinary-test', observedAt: '2026-10-13T00:00:04.000Z',
    subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
  const publisher = await openPublisher();
  const authority = publisher.authorityInScope();
  const usage = () => publisher.database.store.read(rows => rows.storeUsage(1n));
  const before = usage();
  const observed = observeOriginalLocalPublisherDatabase(publisher.view, publisher.owner);
  const journalFile = await stat(join(root, 'state', 'client.sqlite3'), {bigint: true});
  assert.deepEqual([observed.authorityCid, observed.device, observed.inode], [authority, journalFile.dev, journalFile.ino]);
  assert.throws(() => observeOriginalLocalPublisherDatabase({...publisher.view}, publisher.owner),
    {code: 'PublicationStoreOwnershipLost'});
  assert.throws(() => observeOriginalLocalPublisherDatabase(publisher.view, {...publisher.owner}),
    {code: 'PublicationStoreOwnershipLost'});
  assert.deepEqual(usage(), before);
  for (let index = 0; index <= 5000; index++) {
    assert.equal(publisher.authorityInScope(), authority);
  }
  const controller = new AbortController();
  controller.abort(new Error('Publisher operation cancelled'));
  try {
    for (const cause of [controller.signal.reason, new Error('Publisher current check failed')]) {
      currentFailure = cause;
      assert.throws(() => publisher.authorityInScope(), error => error === cause);
    }
  } finally {currentFailure = undefined;}
  assert.strictEqual(await openPublisher(), publisher);
  assert.equal(publisher.authorityInScope(), authority);
  const release = Promise.withResolvers<void>(), entered = Promise.withResolvers<void>();
  const name = 'fixture-content', bytes = Buffer.from('test result');
  const file = join(root, 'results', name);
  await writeFile(file, bytes);
  const {dev: device, ino: inode, size} = await stat(file, {bigint: true});
  const reader = publisher.preparePayloadReader(() => undefined);
  const read = reader.start({name, device, inode, bytes: size, sha256: createHash('sha256').update(bytes).digest('hex')},
    {maxFileBytes: 4096, maxReadBytes: 4096, windowBytes: 4096}, async chunk => {
      assert.deepEqual(chunk, bytes);
      entered.resolve();
      await release.promise;
    });
  const returned = Promise.allSettled([read]);
  try {
    await Promise.race([entered.promise, read.then(() => assert.fail('the reader must offer a chunk'))]);
    await assert.rejects(journal.close(), {code: 'PublicationStoreCleanupPending'});
    assert.throws(() => publisher.authorityInScope(), {code: 'HostJournalPreparationUnavailable'});
    assert.deepEqual(reader.status(), {pending: true});
  } finally {
    release.resolve();
    await returned;
    assert.equal((await journal.close()).pending, false);
  }
  assert.deepEqual(reader.status(), {pending: false});
  assert.throws(() => publisher.authorityInScope(), {code: 'HostJournalPreparationUnavailable'});
});

for (const profile of ['explicit Result key', 'Mock key', 'default key'] as const) {
  test(`ordinary combined Model evidence decrypts with its original ${profile}`, async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-combined-model-key-'));
    const journal = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
    const accountMoon = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
    const mock = profile === 'Mock key' ? await accountFixture() : undefined;
    const mockAccount = mock === undefined ? undefined : await initializeOrdinaryMockAccount(mock.options);
    const supplied = profile === 'explicit Result key' ? Buffer.alloc(32, 7) : mockAccount?.evidenceKey.key;
    t.after(async () => {
      supplied?.fill(0);
      await mock?.close();
      assert.equal((await journal.closeValuesJournal()).pending, false);
      assert.equal((await journal.close()).pending, false);
      await rm(root, {recursive: true, force: true});
    });
    const {openPublisher} = await journal.openCanonicalValuesInstallation({
      directory: join(root, 'publication'), capacityBytes: 1024 * 1024, maxObjects: 16,
      maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64,
    }, {profile: 'standard', moon: accountMoon, principal: 'ordinary-test', observedAt: '2026-10-13T00:00:04.000Z',
      subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
    const publisher = await openPublisher();
    const checkpoint = await readFile(join(root, 'checkpoints', 'private-evidence.key'));
    const original = supplied ?? checkpoint;
    try {
      const plain = Buffer.from('{"fixture":"retained Model evidence"}');
      const nonce = Buffer.alloc(12), cid = createHash('sha256').update(plain).digest('hex');
      const aad = Buffer.from(`actql-private-publication-evidence/0.1\0model_slot_capture\0sha256:${cid}`);
      const [data, tag] = await publisher.bindModelEvidenceKey(supplied)(({key}) => {
        const cipher = createCipheriv('aes-256-gcm', key, nonce);
        cipher.setAAD(aad);
        return [Buffer.concat([cipher.update(plain), cipher.final()]), cipher.getAuthTag()] as const;
      });
      const decode = (key: Uint8Array) => {
        const decipher = createDecipheriv('aes-256-gcm', key, nonce);
        decipher.setAAD(aad);
        decipher.setAuthTag(tag);
        return Buffer.concat([decipher.update(data), decipher.final()]);
      };
      assert.deepEqual(decode(original), plain);
      if (supplied !== undefined) assert.throws(() => decode(checkpoint));
      assert.equal(await publisher.withCheckpointEvidenceKey(({key}) => Buffer.from(key).equals(checkpoint)), true);
    } finally {checkpoint.fill(0);}
  });
}

test('ordinary configured Account adoption reopens its combined Journal and rejects foreign or changed originals', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-configured-account-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const newJournal = () => prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
  const accountMoon = moon as unknown as Parameters<ReturnType<typeof newJournal>['openCanonicalValuesInstallation']>[1]['moon'] & {
    clientAuthorizeNodeLocalSubmission(policy: object, account: object, realization: string): boolean;
  };
  const principal = 'configured-owner', connection = 'configured-site';
  const wire = (accountId: string, allowRead = false) => canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: accountId,
    entries: allowRead ? [{
      entry_id: 'read-result', outcome: 'allow', principal: {any_of: [principal]},
      connection: {any_of: [connection]}, resource: {any_of: ['result/answer']},
      operation: {any_of: ['read']}, exclusions: [],
    }, {
      entry_id: 'submit', outcome: 'allow', principal: {any_of: [principal]},
      connection: {any_of: [connection]}, resource: {any_of: ['source-free-values']},
      operation: {any_of: ['write']}, exclusions: [],
    }] : [],
  });
  const initial = wire('installed-account') + ' '.repeat(65536);
  const options = {directory: join(root, 'publication'), capacityBytes: 1024 * 1024,
    maxObjects: 16, maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64};
  async function open(owner: ReturnType<typeof newJournal>,
    configuration: {accountConfiguration?: string; accountConfig?: string}, siteKey = connection, observedPrincipal = principal,
    retainedSourceScope?: string) {
    const authorization = {...configuration, siteKey};
    return owner.openCanonicalValuesInstallation(options, {profile: 'configured', moon: accountMoon,
      principal: observedPrincipal, observedAt: '2026-10-13T00:00:04.000Z', currentAuthorization: authorization,
      ...(retainedSourceScope === undefined ? {} : {retainedSourceAdoption: {authorityScopeCid: retainedSourceScope}})});
  }
  const allowsSubmit = (opened: Awaited<ReturnType<typeof open>>) => {
    const policy = opened.journal.publisherInstallation(moon).policy;
    const account = observeInstalledAccountBinding(accountMoon, opened.currentAuthorization);
    assert(policy && account);
    return accountMoon.clientAuthorizeNodeLocalSubmission(policy.original, account.account, 'source-free-values');
  };
  const originalRefused = (code: string) => (cause: unknown) => {
    const failure = describeFailure(cause);
    assert.equal(failure?.code, 'InstalledHostJournalCleanupPending');
    assert.equal(failure?.cause?.code, code);
    return true;
  };
  const first = newJournal();
  let scope: string;
  try {
    assert.equal(await first.prepareCanonicalRoot(), 'fresh');
    const opened = await open(first, {accountConfiguration: initial});
    scope = opened.authorityScopeCid;
    assert.equal(opened.connection, connection);
    assert.equal(allowsSubmit(opened), false);
    assert.equal(await readFile(join(root, 'source', 'account.json'), 'utf8'), initial);
    assert((await stat(join(root, 'state', 'client.sqlite3'))).isFile());
    await assert.rejects(stat(join(root, 'requests')), {code: 'ENOENT'});
    await assert.rejects(stat(join(root, 'publication', 'delivery-attempts.sqlite3')), {code: 'ENOENT'});
    await assert.rejects(stat(join(root, 'account', 'account.json')), {code: 'ENOENT'});
  } finally {assert.equal((await first.close()).pending, false);}

  const retained = newJournal();
  try {
    assert.equal(await retained.prepareCanonicalRoot(), 'retained');
    const live = wire('installed-account', true);
    const reopened = await open(retained, {accountConfiguration: live}, connection, principal, scope);
    assert.equal(reopened.retainedStandardSourceAdopted, false);
    assert.equal(reopened.authorityScopeCid, scope);
    assert.equal(reopened.currentAuthorization.accountConfiguration, live);
    assert.equal(allowsSubmit(reopened), true);
    assert.equal(await readFile(join(root, 'source', 'account.json'), 'utf8'), initial);
  } finally {assert.equal((await retained.close()).pending, false);}

  for (const [account, site, caller] of [[wire('different-account', true), connection, principal],
    [initial, 'different-site', principal], [initial, connection, 'different-principal']] as const) {
    const foreign = newJournal();
    try {
      await assert.rejects(open(foreign, {accountConfiguration: account}, site, caller, scope), originalRefused('MoonBitHostFailure'));
    } finally {assert.equal((await foreign.close()).pending, false);}
  }
  for (const [configuration, code] of [[{}, 'LocalAccountJournalOriginalUnavailable'],
    [{accountConfig: join(root, 'missing-account.json')}, 'LocalAccountJournalOriginalUnavailable'],
    [{accountConfiguration: '{'}, 'MoonBitHostFailure'],
    [{accountConfiguration: initial.padEnd(1_000_001)}, 'LocalAccountJournalOriginalUnavailable']] as const) {
    const invalid = newJournal();
    try {
      await assert.rejects(open(invalid, configuration), {code});
    } finally {assert.equal((await invalid.close()).pending, false);}
  }
  for (const [name, code] of [['sdk-read.json', 'MoonBitHostFailure'],
    ['account.json', 'LocalAccountJournalOriginalChanged']] as const) {
    const path = join(root, 'source', name);
    const original = await readFile(path, 'utf8');
    const changed = newJournal();
    try {
      await writeFile(path, original + ' ');
      await assert.rejects(open(changed, {accountConfiguration: initial}), originalRefused(code));
    } finally {
      assert.equal((await changed.close()).pending, false);
      await writeFile(path, original);
    }
  }
});

test('ordinary configured Account adoption preserves the retained standard Source inventory and refuses foreign or concurrent owners', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-standard-source-account-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const newJournal = () => prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}});
  const accountMoon = moon as unknown as Parameters<ReturnType<typeof newJournal>['openCanonicalValuesInstallation']>[1]['moon'];
  const principal = 'source-owner', connection = 'actql-remote-host';
  const common = {moon: accountMoon, principal, observedAt: '2026-10-13T00:00:04.000Z'};
  const scope = 'sha256:' + '1'.repeat(64);
  const options = {directory: join(root, 'publication'), capacityBytes: 1024 * 1024,
    maxObjects: 16, maxObjectBytes: 4096, maxContractNodes: 4096, maxContractDepth: 64};
  const current = canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'effect-owner', entries: []});
  const configuredConnections = Array.from({length: 129}, (_, index) => `source-${index}`);
  const modelTasks = Array.from({length: 65}, (_, index) =>
    ['provider', 'sha256:' + createHash('sha256').update(`registered Task ${index}`).digest('hex')] as const);
  const standard = {...common, profile: 'standard' as const, localSource: {scope, sourceSubmission: true},
    subjects: {controlConnection: connection, configuredConnections, modelTasks,
      requestTarget: [connection, 'salesforce-acquired'] as const}};
  const configured = {...common, profile: 'configured' as const,
    currentAuthorization: {accountConfiguration: current, siteKey: connection},
    retainedSourceAdoption: {authorityScopeCid: scope}};
  const authorization = await loadExecutionAuthorizationRuntime();
  const original = newJournal();
  let saved: string;
  try {
    const opened = await original.openCanonicalValuesInstallation(options, standard);
    assert.equal(opened.authorityScopeCid, scope);
    assert.ok(opened.adoptedAuthorization.accountConfig);
    assert.equal((await stat(opened.adoptedAuthorization.accountConfig)).mode & 0o777, 0o600);
    saved = await readFile(opened.adoptedAuthorization.accountConfig, 'utf8');
    assert.equal(JSON.parse(saved).entries.length, 198);
    const account = authorization.executionAuthorizationAdmit(saved);
    const outcome = (subject: string, resource: string, operation: string) => JSON.parse(
      authorization.executionAuthorizationEvaluationJson(
        authorization.executionAuthorizationEvaluate(account, principal, subject, resource, operation))).outcome;
    for (const source of configuredConnections) assert.equal(outcome(source, 'records', 'read'), 'allow');
    for (const [provider, projectedTask] of modelTasks) assert.equal(outcome(provider, projectedTask, 'infer'), 'allow');
    assert.equal(outcome('unregistered', 'records', 'read'), 'deny');
  } finally {assert.equal((await original.close()).pending, false);}

  const retained = newJournal();
  try {
    const opened = await retained.openCanonicalValuesInstallation(options, configured);
    assert.equal(opened.retainedStandardSourceAdopted, true);
    assert.equal(opened.authorityScopeCid, scope);
    assert.equal(opened.currentAuthorization.accountConfiguration, current);
    const currentAccount = authorization.executionAuthorizationAdmit(current);
    assert.equal(JSON.parse(authorization.executionAuthorizationEvaluationJson(
      authorization.executionAuthorizationEvaluate(currentAccount, principal, configuredConnections[0]!, 'records', 'read'))).outcome, 'deny');
    assert.ok(opened.adoptedAuthorization.accountConfig);
    assert.equal(await readFile(opened.adoptedAuthorization.accountConfig, 'utf8'), saved);
    assert.notEqual(JSON.parse(saved).account_id, 'effect-owner');
    const concurrent = newJournal();
    try {
      await assert.rejects(concurrent.openCanonicalValuesInstallation(options, configured), {code: 'PublicationStoreBusy'});
    } finally {assert.equal((await concurrent.close()).pending, false);}
  } finally {assert.equal((await retained.close()).pending, false);}

  const foreign = newJournal();
  try {
    await assert.rejects(foreign.openCanonicalValuesInstallation(options, {...configured, principal: 'foreign-owner'}), cause => {
      const failure = describeFailure(cause);
      assert.equal(failure?.code, 'InstalledHostJournalCleanupPending');
      assert.equal(failure?.cause?.code, 'MoonBitHostFailure');
      return true;
    });
  } finally {assert.equal((await foreign.close()).pending, false);}

  for (const [path, duringJournalOpen] of [[join(root, 'source', 'account.json'), false],
    [join(root, 'state', 'initialization.json'), true]] as const) {
    const originalBytes = await readFile(path);
    const moved = path + '.test-original';
    await rename(path, moved);
    try {
      for (const selection of [standard, configured]) {
        const missing = newJournal();
        try {
          await assert.rejects(missing.openCanonicalValuesInstallation(options, selection), cause => {
            const failure = describeFailure(cause);
            if (duringJournalOpen) assert.equal(failure?.code, 'InstalledHostJournalCleanupPending');
            assert.equal((duringJournalOpen ? failure?.cause : failure)?.code, 'LocalFileOriginalChanged');
            return true;
          });
          await assert.rejects(stat(path), {code: 'ENOENT'});
        } finally {assert.equal((await missing.close()).pending, false);}
      }
      assert.deepEqual(await readFile(moved), originalBytes);
    } finally {
      await rename(moved, path);
    }
  }
  const restored = newJournal();
  try {
    const reopened = await restored.openCanonicalValuesInstallation(options, standard);
    assert.equal(reopened.authorityScopeCid, scope);
    assert.ok(reopened.adoptedAuthorization.accountConfig);
    assert.equal(await readFile(reopened.adoptedAuthorization.accountConfig, 'utf8'), saved);
  } finally {assert.equal((await restored.close()).pending, false);}
});

async function configuredLocal(t: TestContext, accountInHostRoot = false) {
  const root = await mkdtemp(join(tmpdir(), 'actql-configured-local-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const directory = join(root, 'state');
  if (accountInHostRoot) await mkdir(directory, {mode: 0o700});
  const accountConfig = join(accountInHostRoot ? directory : root, 'account.json');
  const siteKey = 'configured-local-site';
  const subject = {principal: {any_of: [userInfo().username]}, connection: {any_of: [siteKey]}, exclusions: []};
  const writeAccount = (read: 'allow' | 'deny', execute: 'allow' | 'deny' = 'allow', run: 'allow' | 'deny' = 'allow') =>
    writeFile(accountConfig, canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: 'configured-local', entries: [
      {...subject, entry_id: 'execute', outcome: execute, resource: {any_of: ['source-free-values']}, operation: {any_of: ['write']}},
      {...subject, entry_id: 'read-output', outcome: read, resource: {any_of: ['result/answer']}, operation: {any_of: ['read']}},
      {...subject, entry_id: 'run', outcome: run, resource: {any_of: ['run']}, operation: {any_of: ['read']}},
    ],
  }), {mode: 0o600});
  await writeAccount('allow');
  const open = (observation?: ReturnType<typeof createHostObservationConnection>) => connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {
    directory, authorization: {accountConfig, siteKey}, observation,
  }});
  return {accountConfig, directory, open, writeAccount};
}

function valuesSubmittedRows(database: DatabaseSync) {
  const statement = database.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = ?");
  return ['client_submitted_intents', 'client_runs', 'client_request_lookup_deadlines']
    .map(namespace => statement.get(namespace)?.count);
}

function valuesPhysicalClaims(database: DatabaseSync) {
  return database.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'client_runs' " +
    "AND json_extract(CAST(body AS TEXT), '$.physical_start_claimed') = 1").get()?.count;
}

test('ordinary configured Local writes a fragmented Result with the existing custody checks', async t => {
  const {directory, open} = await configuredLocal(t);
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const {prepare, exec} = DatabaseSync.prototype;
  const observed = {current: 0, scopes: 0, physicalSteps: 0};
  const exactChecks: {scope: number; namespaces: string[]}[] = [];
  let capturing: DatabaseSync | undefined, completed = false, armed = false;
  // Start on the actual ownership COMMIT and stop before the seal transaction.
  // The diagnostic query uses the original prepare, outside the counters.
  t.mock.method(DatabaseSync.prototype, 'exec', function (this: DatabaseSync, sql: string) {
    if (capturing === this && sql === 'BEGIN IMMEDIATE') {
      capturing = undefined;
      completed = true;
    }
    if (capturing === this && sql === 'BEGIN') observed.scopes++;
    const result = exec.call(this, sql);
    if (armed && capturing === undefined && !completed && sql === 'COMMIT' &&
        prepare.call(this, 'PRAGMA application_id').get()?.application_id === localSqliteCombinedFormat.applicationId &&
        prepare.call(this,
      "SELECT 1 AS owned FROM actql_records WHERE namespace = 'publication_payload' " +
      "AND json_extract(CAST(body AS TEXT), '$.state') = 'writing' " +
      "AND json_extract(CAST(body AS TEXT), '$.ownership_device') <> '' LIMIT 1").get()?.owned === 1) {
      capturing = this;
    }
    return result;
  });
  t.mock.method(DatabaseSync.prototype, 'prepare', function (this: DatabaseSync, sql: string) {
    const connection = this;
    const statement = prepare.call(connection, sql);
    for (const method of ['get', 'all', 'run'] as const) {
      Object.defineProperty(statement, method, {value: new Proxy(statement[method], {
        apply(target, receiver, parameters) {
          if (capturing === connection) {
            observed.physicalSteps++;
            if (method === 'get' && parameters[0] === 'publication_payload') {
              // Count the original rows carried by each custody check.
              assert.equal(parameters.length, 8);
              const [payload, key, revision, body, allocation, allocationKey,
                allocationRevision, allocationBody] = parameters;
              assert.equal(typeof key, 'string');
              assert.equal(allocationKey, key);
              assert.equal(typeof revision, 'bigint');
              assert.equal(typeof allocationRevision, 'bigint');
              assert.ok(body instanceof Uint8Array);
              assert.ok(allocationBody instanceof Uint8Array);
              exactChecks.push({scope: observed.scopes, namespaces: [payload, allocation]});
            }
          }
          return Reflect.apply(target, receiver, parameters);
        },
      })});
    }
    return statement;
  });
  const lstat = nodeFs.lstatSync;
  const current = t.mock.method(nodeFs, 'lstatSync', (...parameters: Parameters<typeof lstat>) => {
    if (capturing !== undefined && parameters[0] === journal) observed.current++;
    return Reflect.apply(lstat, nodeFs, parameters) as ReturnType<typeof lstat>;
  });
  syncBuiltinESMExports();
  t.after(() => { current.mock.restore(); syncBuiltinESMExports(); });
  const client = await open();
  try {
    armed = true;
    const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    assert.equal(completed, true);
    assert.deepEqual(exactChecks, [
      {scope: 1, namespaces: ['publication_payload', 'publication_payload_allocation']},
      {scope: 2, namespaces: ['publication_payload', 'publication_payload_allocation']},
    ]);
    assert.deepEqual(observed, {current: 36, scopes: 2, physicalSteps: 3});
    const results = join(directory, 'results');
    const names = (await readdir(results)).filter(name => name.startsWith('payload-'));
    assert.equal(names.length, 1);
    assert.equal(await readFile(join(results, names[0]), 'utf8'), '[{"id":19}]');
    assert.deepEqual(await run.result('answer').all(), [{id: 19}]);
  } finally {await client.close();}
});

test('ordinary configured Local submits the same Values Run only once for two concurrent invocations', async t => {
  const {directory, open} = await configuredLocal(t);
  const client = await open();
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const submissionRef = client.newSubmission({nonce: 'concurrent-original'});
  const query = 'SELECT 19 AS id |> RESULT answer;';
  let originalRef: RunReference;
  try {
    const first = client.startSource(query, {format: 'aql', submissionRef, attemptId: 'first-owner'});
    const second = client.startSource(query, {format: 'aql', submissionRef, attemptId: 'concurrent-owner'});
    const attempts = await Promise.allSettled([first, second]);
    const accepted = attempts.find(entry => entry.status === 'fulfilled' &&
      getSubmissionAttempt(entry.value)?.kind === 'recorded');
    assert(accepted?.status === 'fulfilled');
    const original = accepted.value;
    originalRef = original.ref;
    const repeated = attempts[0] === accepted ? attempts[1] : attempts[0];
    if (repeated.status === 'fulfilled') {
      assert.equal(getSubmissionAttempt(repeated.value)?.kind, 'already_satisfied');
      assert.deepEqual(repeated.value.ref, original.ref);
    } else {
      assert.equal(repeated.reason.code, 'SubmissionPreparing');
      const attempt = getSubmissionAttempt(repeated.reason);
      assert.equal(attempt?.kind, 'recorded');
      assert.deepEqual(attempt.outcome.submissionRef, submissionRef);
    }
    assert.equal((await original.wait()).status, 'succeeded');
    assert.deepEqual(await original.result('answer').all(), [{id: 19}]);
    const observed = await client.lookupSubmission(submissionRef);
    assert.equal(observed.kind, 'ready');
    assert.deepEqual(observed.admission.ref, original.ref);
    await assert.rejects(client.startSource('SELECT 20 AS id |> RESULT answer;',
      {format: 'aql', submissionRef, attemptId: 'changed-intent'}), error => {
      assert(error instanceof ClientError);
      assert.equal(error.code, 'SubmissionConflict');
      const attempt = getSubmissionAttempt(error);
      assert.equal(attempt?.kind, 'conflict');
      assert.equal(attempt.reason, 'intent');
      return true;
    });
  } finally {await client.close();}
  function readPublishedOriginal() {
    const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      assert.deepEqual(valuesSubmittedRows(database), [1, 1, 1]);
      assert.equal(valuesPhysicalClaims(database), 1);
      return database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        WHERE namespace IN ('publication_contract', 'public_index', 'committed_result',
          'publication_payload', 'publication_payload_allocation')
        ORDER BY namespace, record_key`).all();
    } finally {database.close();}
  }
  const beforeReopen = readPublishedOriginal();
  for (const namespace of ['public_index', 'committed_result', 'publication_payload', 'publication_payload_allocation']) {
    assert.equal(beforeReopen.filter(row => row.namespace === namespace).length, 1, namespace);
  }

  const reopened = await open();
  try {
    const repeated = await reopened.startSource(query, {format: 'aql', submissionRef, attemptId: 'cold-owner'});
    assert.equal(getSubmissionAttempt(repeated)?.kind, 'already_satisfied');
    assert.deepEqual(repeated.ref, originalRef);
    assert.equal((await repeated.wait()).status, 'succeeded');
    assert.deepEqual(readPublishedOriginal(), beforeReopen);
  } finally {await reopened.close();}
});

for (const fault of ['lost admission COMMIT reply', 'authority revoked after admission COMMIT'] as const) {
  test(`ordinary configured Local Values submission observes ${fault}`, async t => {
    const {accountConfig, directory, open} = await configuredLocal(t);
    const allowed = await readFile(accountConfig, 'utf8');
    const account = JSON.parse(allowed);
    const denied = canonicalJson({...account, entries: account.entries.filter(
      (entry: {entry_id: string}) => entry.entry_id !== 'execute')});
    const exec = DatabaseSync.prototype.exec;
    let submitting = false, injected = false, journalCommits = 0;
    const commits: unknown[][] = [];
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const journalPath = join(directory, stateDirectory, journalDatabaseFile);
    t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      const result = exec.call(this, sql);
      if (!submitting || sql !== 'COMMIT') return result;
      const actualPath = this.prepare("SELECT file FROM pragma_database_list WHERE name = 'main'").get()?.file;
      if (actualPath !== journalPath) return result;
      journalCommits++;
      const rows = valuesSubmittedRows(this);
      if (commits.length === 0 || rows.some((count, i) => count !== commits.at(-1)![i])) commits.push(rows);
      if (rows[1] !== 1 || injected) return result;
      injected = true;
      if (fault === 'lost admission COMMIT reply') throw new Error('lost original Values admission COMMIT reply');
      writeFileSync(accountConfig, denied);
      return result;
    });
    const client = await open();
    const submissionRef = client.newSubmission({nonce: 'first-write-original'});
    try {
      submitting = true;
      const attempt = client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql', submissionRef,
        attemptId: 'admission-boundary'});
      if (fault === 'lost admission COMMIT reply') {
        const run = await attempt.catch(error => {
          t.diagnostic(JSON.stringify({failure: describeFailure(error), injected, commits}));
          throw error;
        });
        assert.equal(getSubmissionAttempt(run)?.kind, 'recorded');
        assert.equal((await run.wait()).status, 'succeeded');
        assert.deepEqual(await run.result('answer').all(), [{id: 19}]);
        const observed = await client.lookupSubmission(submissionRef);
        assert.equal(observed.kind, 'ready');
        assert.deepEqual(observed.admission.ref, run.ref);
      } else {
        await assert.rejects(attempt, error => {
          assert(error instanceof ClientError);
          assert.equal(error.code, 'SubmissionUnknown');
          assert.equal(describeFailure(error.cause)?.code, 'ClientRequestLookupDenied');
          return true;
        });
      }
      assert.equal(injected, true);
      assert.deepEqual(commits, fault === 'lost admission COMMIT reply'
        ? [[0, 0, 0], [1, 0, 0], [1, 1, 0], [1, 1, 1]]
        : [[0, 0, 0], [1, 0, 0], [1, 1, 0]]);
      t.diagnostic(JSON.stringify({fault, journalCommits, commits}));
    } finally {
      submitting = false;
      await writeFile(accountConfig, allowed);
      await client.close();
    }
    const database = new DatabaseSync(journalPath, {readOnly: true});
    try {
      assert.deepEqual(valuesSubmittedRows(database), fault === 'lost admission COMMIT reply' ? [1, 1, 1] : [1, 1, 0]);
      assert.equal(valuesPhysicalClaims(database), fault === 'lost admission COMMIT reply' ? 1 : 0);
    } finally {database.close();}
  });
}

test('ordinary configured Local can save and reopen a Run after first startup refuses its Account', async t => {
  const {accountConfig, directory, open, writeAccount} = await configuredLocal(t);
  await mkdir(directory);
  await writeFile(accountConfig, '{}');
  await assert.rejects(open(), {code: 'MoonBitHostFailure'});
  const entriesAfterRefusal = await readdir(directory);

  await writeAccount('allow');
  const client = await open();
  let ref;
  try {
    const execution = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    await execution.wait();
    ref = structuredClone(execution.ref);
  } finally {await client.close();}

  const reopened = await open();
  try {
    const saved = await reopened.attach(ref);
    assert.deepEqual(saved.ref, ref);
    assert.deepEqual(await saved.result('answer').all(), [{id: 19}]);
  } finally {await reopened.close();}
  assert(!entriesAfterRefusal.includes('state'));
});

test('ordinary configured Local retains explanation views and denies both lookups before reading after run/read is revoked', async t => {
  const {directory, open, writeAccount} = await configuredLocal(t);
  // Count real SQLite statements, including those already prepared.
  const probe = new DatabaseSync(':memory:');
  const statement = Object.getPrototypeOf(probe.prepare('SELECT 1'));
  probe.close();
  let reads = 0;
  for (const name of ['get', 'all', 'iterate'] as const) {
    const execute = statement[name];
    t.mock.method(statement, name, function(this: {sourceSQL: string}, ...args: unknown[]) {
      if (/\bactql_records\b/i.test(this.sourceSQL)) reads++;
      return execute.apply(this, args);
    });
  }
  const first = await open();
  const submissionRef = first.newSubmission({nonce: 'explanation-restart'});
  let ref, original;
  try {
    const run = await first.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql', submissionRef});
    assert.equal((await run.wait()).status, 'succeeded');
    ref = run.ref;
    original = await run.explain();
    assert.equal(original.explanation.state, 'projected');
  } finally {await first.close();}

  const db = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  let requestId: string;
  try {
    const row = db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'client_submitted_intents'").get();
    assert.equal(typeof row?.record_key, 'string');
    requestId = row!.record_key as string;
  } finally {db.close();}

  const client = await open();
  try {
    const saved = await client.attach(ref);
    assert.deepEqual(await saved.explain(), original);
    const observations = await saved.observeOwners();
    assert.deepEqual(observations.ref, ref);
    assert.equal(observations.owners[0]?.kind, 'observed');
    const inspected = await saved.inspect();
    assert.deepEqual(inspected.run_ref, ref);
    assert.equal(inspected.run_state.status, 'succeeded');
    assert.deepEqual((await saved.explainContext()).explanation, {state: 'not_projected', reason: 'not_retained'});
    assert.equal((await client.lookupRequest(requestId)).kind, 'found');
    assert.equal((await client.lookupSubmission(submissionRef)).kind, 'ready');
    await assert.rejects(client.attach({...ref, authorityScopeCid: 'sha256:' + '0'.repeat(64)}),
      {code: 'ClientConnectionDenied'});

    reads = 0;
    await writeAccount('allow', 'allow', 'deny');
    await assert.rejects(client.attach(ref), {code: 'ClientRunAttachDenied'});
    await assert.rejects(saved.observeOwners(), {code: 'RunObservationAccessDenied'});
    await assert.rejects(saved.inspect(), {code: 'RunObservationAccessDenied'});
    await assert.rejects(client.lookupRequest(requestId), {code: 'ClientConnectionDenied'});
    await assert.rejects(client.lookupSubmission(submissionRef), {code: 'ClientConnectionDenied'});
    assert.equal(reads, 0);
    await writeAccount('allow');
    assert.equal((await client.lookupRequest(requestId)).kind, 'found');
    assert(reads > 0);
  } finally {await client.close();}
});

test('ordinary configured Local opens and reopens an Account larger than the unfunded read limit', async t => {
  const {accountConfig, directory, open} = await configuredLocal(t);
  const account = ' '.repeat(1_000_001) + await readFile(accountConfig, 'utf8');
  await writeFile(accountConfig, account);
  const first = await open();
  let ref;
  try {
    const run = await first.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    ref = run.ref;
  } finally {await first.close();}
  assert.equal(await readFile(join(directory, 'source', 'account.json'), 'utf8'), account);
  const reopened = await open();
  try {
    assert.deepEqual(await (await reopened.attach(ref)).result('answer').all(), [{id: 19}]);
  } finally {await reopened.close();}
});

test('ordinary configured Local uses only the selected Account file inside the Host root', async t => {
  const {accountConfig, directory, open} = await configuredLocal(t, true);
  const added = join(directory, 'unselected.json');
  await writeFile(added, '{}');
  await assert.rejects(open(), error => {
    const cause = error as {code?: string; primaryFailure?: {code?: string}};
    return cause.code === 'LocalAccountJournalOriginalUnavailable' ||
      cause.primaryFailure?.code === 'LocalAccountJournalOriginalUnavailable';
  });
  await rm(added);
  const original = await readFile(accountConfig);
  const client = await open();
  try {
    const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), [{id: 19}]);
  } finally {await client.close();}
  assert.deepEqual(await readFile(accountConfig), original);
});

test('ordinary configured Local resumes initial setup after the empty State directory was created', async t => {
  const {directory, open} = await configuredLocal(t);
  const state = join(directory, localSqliteCombinedFormat.storeLocation.stateDirectory);
  const interrupted = prepareOrdinaryHostJournal({host: {}, installation: {root: directory}, generation: {}});
  try {
    assert.equal(await interrupted.prepareCanonicalRoot(), 'fresh');
    await mkdir(state, {mode: 0o700});
  } finally {assert.equal((await interrupted.close()).pending, false);}
  const original = await stat(state, {bigint: true});
  const client = await open();
  let ref;
  try {
    const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    ref = structuredClone(run.ref);
  } finally {await client.close();}
  const resumed = await stat(state, {bigint: true});
  assert.deepEqual([resumed.dev, resumed.ino], [original.dev, original.ino]);
  const reopened = await open();
  try {
    assert.deepEqual(await (await reopened.attach(ref)).result('answer').all(), [{id: 19}]);
  } finally {await reopened.close();}
});

test('ordinary configured Local refuses a standard root with a matching Account id and connection', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-standard-root-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const options = {mode: 'local', owner: 'local'} as const;
  const standard = await connectEmbeddedLocal({...options, installation: {directory: root}});
  await standard.close();
  const {bootstrap, ...account} = JSON.parse(await readFile(join(root, 'source', 'account.json'), 'utf8'));
  assert.ok(bootstrap);
  const {connection: siteKey} = JSON.parse(await readFile(join(root, 'source', 'sdk-read.json'), 'utf8'));
  await assert.rejects(connectEmbeddedLocal({...options, installation: {directory: root,
    authorization: {accountConfiguration: canonicalJson(account), siteKey}}}), error => {
    const failure = describeFailure(error);
    assert.equal(failure?.code, 'InstalledHostInitializationFailed');
    assert.equal(failure?.primary?.code, 'MoonBitHostFailure');
    assert.equal((error as {cleanupHandle?: {status(): {pending: boolean}}}).cleanupHandle?.status().pending, false);
    return true;
  });
  const reopened = await connectEmbeddedLocal({...options, installation: {directory: root}});
  await reopened.close();
});

test('ordinary configured Local refuses changed Account bytes while the Host is open', async t => {
  const {open, writeAccount} = await configuredLocal(t);
  const first = await open();
  try {
    await writeAccount('deny');
    await assert.rejects(open(), {name: 'TypeError', message: 'InstalledHostConfigurationMismatch'});
  } finally {await first.close();}
});

test('ordinary configured Local lets the submitting owner cancel and look up cancellation after Account becomes invalid', async t => {
  const {accountConfig, open} = await configuredLocal(t);
  const client = await open();
  try {
    const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    const requestId = submittedRequestId(run);
    assert.equal((await run.wait()).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), [{id: 19}]);
    const {control} = await run.status();
    assert.ok(control);
    await writeFile(accountConfig, '{invalid JSON');
    const cancellation = await run.cancel({cancelId: 'owner-cancel', expectedRevision: control.revision});
    assert.equal(cancellation.kind, 'already_satisfied');
    assert.deepEqual(await run.lookupCancellation(cancellation.cancellation.cancelRef),
      {kind: 'found', cancellation: cancellation.cancellation});
    const request = await client.cancelRequest(requestId);
    assert.equal(request.kind, 'already_terminal');
    assert.deepEqual(request.ref, run.ref);
  } finally {await client.close();}
});

test('ordinary configured Local uses current permissions for saved and absent Results', async t => {
  const {directory, open, writeAccount} = await configuredLocal(t);
  const database = join(directory, 'state', 'client.sqlite3');
  const first = await open();
  let ref: RunReference, referenceWithoutAnswer: RunReference;
  try {
    const execution = await first.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    await execution.wait();
    ref = structuredClone(execution.ref);
    assert.deepEqual(await execution.result('answer').all(), [{id: 19}]);
    const sibling = await first.startSource('SELECT 21 AS id |> RESULT other;', {format: 'aql'});
    assert.equal((await sibling.wait()).status, 'succeeded');
    referenceWithoutAnswer = structuredClone(sibling.ref);
  } finally {await first.close();}
  const original = await stat(database, {bigint: true});

  await writeAccount('deny');
  const reopened = await open();
  try {
    const retained = await stat(database, {bigint: true});
    assert.deepEqual([retained.dev, retained.ino], [original.dev, original.ino]);
    const present = (await reopened.attach(ref)).result('answer');
    const absent = (await reopened.attach(referenceWithoutAnswer)).result('answer');
    const journal = new DatabaseSync(database, {readOnly: true});
    try {
      const publicationUses = journal.prepare('SELECT namespace, record_key, revision, body FROM actql_records ' +
        "WHERE namespace IN ('manifest_read_grant_use', 'delivery_attempt', 'delivery_record_head', " +
        "'result_read_grant_usage') ORDER BY namespace, record_key");
      const beforeRefusal = publicationUses.all();
      for (const result of [present, absent]) {
        await assert.rejects(result.describe(), {code: 'ResultAccessDenied'});
        await assert.rejects(result.all(), {code: 'ResultAccessDenied'});
      }
      assert.deepEqual(publicationUses.all(), beforeRefusal);
    } finally {journal.close();}
  } finally {await reopened.close();}

  await writeAccount('allow');
  const restored = await open();
  try {
    const saved = await restored.attach(ref);
    assert.deepEqual(await saved.result('answer').all(), [{id: 19}]);
    const absent = (await restored.attach(referenceWithoutAnswer)).result('answer');
    await assert.rejects(absent.describe(), {code: 'ClientHostFailure'});
    await assert.rejects(absent.all(), {code: 'ClientHostFailure'});
  } finally {await restored.close();}
});

test('ordinary configured Local refuses a submission without the installed write permission', async t => {
  const {open, writeAccount} = await configuredLocal(t);
  await writeAccount('allow', 'deny');
  const client = await open();
  try {
    await assert.rejects(client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'}), error => {
      assert(error instanceof ClientError);
      assert.equal(error.code, 'SubmissionRefused');
      const attempt = getSubmissionAttempt(error);
      assert.equal(attempt?.kind, 'refused');
      assert.equal(attempt.reason, 'authorization');
      assert.equal(attempt.guarantee, 'attempt_uncommitted_unconsumed');
      return true;
    });
  } finally {await client.close();}
});

test('ordinary configured Local rereads its admitted Account once before publication', async t => {
  const {accountConfig, open} = await configuredLocal(t);
  const {prepare, exec} = DatabaseSync.prototype;
  const openSync = nodeFs.openSync;
  let armed = false, accountReads = 0;
  let sealedAt: number | undefined, publicationReads: number | undefined, submitThroughPublication: number | undefined;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = exec.call(this, sql);
    if (!armed || sql !== 'COMMIT' || !prepare.call(this,
        "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'actql_records'").get()) return result;
    if (sealedAt === undefined && prepare.call(this,
        "SELECT 1 FROM actql_records WHERE namespace = 'publication_payload' AND " +
        "json_extract(CAST(body AS TEXT), '$.state') = 'sealed' LIMIT 1").get() !== undefined) {
      sealedAt = accountReads;
    }
    if (sealedAt !== undefined && publicationReads === undefined && prepare.call(this,
        "SELECT 1 FROM actql_records WHERE namespace = 'public_index' LIMIT 1").get() !== undefined) {
      publicationReads = accountReads - sealedAt;
      submitThroughPublication = accountReads;
    }
    return result;
  });
  const countOpens = t.mock.method(nodeFs, 'openSync', (...args: Parameters<typeof openSync>) => {
    if (armed && args[0] === accountConfig) accountReads++;
    return openSync(...args);
  });
  syncBuiltinESMExports();
  t.after(() => { countOpens.mock.restore(); syncBuiltinESMExports(); });
  const client = await open();
  try {
    armed = true;
    const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    const state = await run.wait();
    assert.equal(state.status, 'succeeded');
    t.diagnostic(`Account opens from submit through publication: ${submitThroughPublication}; after seal: ${publicationReads}`);
    assert.equal(publicationReads, 1);
    assert.deepEqual(await run.result('answer').all(), [{id: 19}]);
  } finally {
    armed = false;
    await client.close();
  }
});

for (const boundary of ['after sealing', 'after staging public rows'] as const) test(
  'ordinary configured Local refuses publication when its submitted write grant is withdrawn ' + boundary, async t => {
  const {accountConfig, directory, open} = await configuredLocal(t);
  const originalAccount = await readFile(accountConfig, 'utf8');
  const account = JSON.parse(originalAccount);
  const withoutWrite = canonicalJson({...account, entries: account.entries.filter(
    (entry: {entry_id: string}) => entry.entry_id !== 'execute')});
  const {exec, prepare} = DatabaseSync.prototype;
  let phase: 'opening' | 'publishing' | 'revoked' = 'opening';
  const revoke = () => {
    writeFileSync(accountConfig, withoutWrite);
    phase = 'revoked';
  };
  if (boundary === 'after sealing') t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = exec.call(this, sql);
    if (phase === 'publishing' && sql === 'COMMIT' && this.prepare(
      "SELECT 1 FROM actql_records WHERE namespace = 'publication_payload' AND " +
      "json_extract(CAST(body AS TEXT), '$.state') = 'sealed' LIMIT 1",
    ).get() !== undefined) {
      revoke();
    }
    return result;
  });
  else t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    const run = statement.run;
    Object.defineProperty(statement, 'run', {value: (...args: Parameters<typeof run>) => {
      const result = run.apply(statement, args);
      if (phase === 'publishing' && Number(result.changes) === 1 && sql.includes('actql_records') &&
          prepare.call(this, "SELECT 1 FROM actql_records WHERE namespace = 'public_index' LIMIT 1").get() !== undefined) {
        revoke();
      }
      return result;
    }});
    return statement;
  });
  const client = await open();
  phase = 'publishing';
  try {
    const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    const state = await run.wait();
    assert.equal(phase, 'revoked');
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.result_available, false);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      assert.equal(database.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()?.count, 0);
    } finally {database.close();}
  } finally {
    await writeFile(accountConfig, originalAccount);
    await client.close();
  }
});

async function accountFixture() {
  const root = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-account-'));
  const originals = {host: {}, installation: {root}, generation: {}, supplier() {}, moduleLifetime: import.meta};
  const journal = prepareOrdinaryHostJournal(originals);
  assert.equal(await journal.prepareCanonicalRoot(), 'fresh');
  const state = {};
  const current = () => journal.assertInitializationCurrent();
  let accountConstruction: ReturnType<typeof createAccountConstruction> | undefined;
  const parent = openHostInitializationPreparation(state, moon, originals.installation,
    current, () => accountConstruction?.pending() ?? false);
  const construction = accountConstruction = createAccountConstruction({moon, current,
    prepareRead: () => moon.clientProgramPrepareHostAccountRead(parent)});
  // The installed adapter supplies the compiler's field-indexed tuple values.
  // The declaration of the generated module models those values as arrays.
  const accountMoon = moon as unknown as MockAccountOptions['moon'];
  const options = {moon: accountMoon, root, principal: 'local-test', accountConstruction: construction,
    subject: {projectDirectory: root, backend: 'original-mock-test'},
    sources: [['salesforce', 'Account'], ['snowflake', 'usage_30d']], modelTasks: [],
    requestTarget: ['local-mock', 'installed-multi-acquired'], updateTarget: ['salesforce', 'Account'],
    explicitSelection: true, assertExclusiveCurrent: current, storeDirectory: 'source'} satisfies MockAccountOptions;
  return {root, journal, options, async adopt(binding: MockAccount) {
    const {openPublisher} = await journal.openCanonicalValuesInstallation({
      directory: join(root, 'publication'), capacityBytes: 536870912,
      maxObjectBytes: 10000000, maxObjects: 10000, maxContractNodes: 10000, maxContractDepth: 64,
    }, {profile: 'configured', moon: moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'],
      principal: options.principal, observedAt: '2026-10-13T00:00:04.000Z',
      currentAuthorization: binding.authorization,
      localSource: {scope: 'sha256:' + 'a'.repeat(64), sourceSubmission: true}}, undefined, construction);
    const store = (await openPublisher()).view;
    await binding.adoptStore(store);
    return store;
  }, async close() {
    assert.equal(await construction.close(), true);
    closeHostInitializationPreparation(state);
    assert.equal((await journal.close()).pending, false);
  }};
}

for (const noteLength of [0, 18000]) test(
  'ordinary actual Host serializes bounded CSV on its original Run and closes' +
    (noteLength === 0 ? '' : ' after multiple chunks'),
  async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-content-'));
  const cwd = process.cwd(); let client, primary;
  process.chdir(directory);
  try {
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: join(directory, 'host')}});
    const note = noteLength === 0 ? '' : `, REPEAT('é', ${noteLength}) AS note`;
    const source = `SELECT 2 AS id, CAST(NULL AS FLOAT64) AS p${note}\n` +
      "|> SERIALIZE FORMAT CSV PRESERVE ORDER OPTIONS (\n" +
      "     name = 'selected.csv', header = TRUE, null_marker = r'\\N',\n" +
      `     encoding = 'UTF-8', line_ending = 'CRLF', max_rows = 3, max_bytes = ${noteLength === 0 ? 128 : 65536}\n` +
      "   )\n|> RESULT file;";
    const execution = await client.startSource(source, {format: 'aql'});
    const state = await execution.wait();
    if (state.status !== 'succeeded') t.diagnostic(JSON.stringify({state}));
    assert.equal(state.status, 'succeeded');
    const rows = await execution.result('file').all();
    assert.equal(rows.length, 1);
    const row = rows[0];
    assert.deepEqual(Object.keys(row).sort(), ['content', 'media_type', 'name', 'row_count', 'size_bytes']);
    assert.equal(row.name, 'selected.csv');
    assert.equal(row.media_type, 'text/csv');
    assert.equal(row.row_count, 1);
    const expected = Buffer.from(noteLength === 0 ? 'id,p\r\n2,\\N\r\n'
      : 'id,p,note\r\n2,\\N,"' + 'é'.repeat(noteLength) + '"\r\n');
    assert.equal(row.size_bytes, expected.length);
    const contentHash = createHash('sha256').update(expected).digest('hex');
    assert.partialDeepStrictEqual(row.content, {$actql_ref: 'content', media_type: 'text/csv',
      metadata: {truncated: false, content_cid: 'sha256:' + contentHash,
        issuer_evidence: {issuer_kind: 'content_derivation', content_cid: 'sha256:' + contentHash}}});
    const root = join(directory, 'host');
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const stored = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const capture = stored.prepare(
        "SELECT record_key, revision, body FROM actql_records WHERE namespace = 'captured_content'",
      ).get();
      assert.ok(typeof capture?.record_key === 'string' && capture.body instanceof Uint8Array);
      assert.equal(capture.revision, 1);
      const [version, holding, wire, phase, device, inode, size] = JSON.parse(Buffer.from(capture.body).toString('utf8'));
      assert.equal(version, 'actql-native-captured-content-custody/0.1');
      assert.equal(holding, capture.record_key);
      assert.equal(phase, 'sealed');
      assert.deepEqual(JSON.parse(wire), row.content);
      const path = join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory,
        'captured-content-' + capture.record_key.slice(7));
      const original = await stat(path, {bigint: true});
      assert.deepEqual([device, inode, size], [original.dev, original.ino, original.size].map(String));
      assert.equal(original.mode & 0o777n, 0o600n);
      assert.deepEqual(await readFile(path), expected);
      assert.ok(!(await readdir(join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory)))
        .some(name => name.startsWith('captured-pending-')));
      const reservation = stored.prepare(
        "SELECT reserved_bytes, reserved_objects FROM actql_capacity WHERE namespace = 'publication_payload' AND reservation_key = ?",
      ).get('captured-content:' + capture.record_key);
      assert.equal(reservation?.reserved_bytes, expected.length);
      assert.equal(reservation?.reserved_objects, 1);
    } finally {stored.close();}
  } catch (error) {primary = error;}
  finally {
    try {await client?.close();}
    catch (error) {primary = primary === undefined ? error
      : new AggregateError([primary, error], 'Original Content execution and cleanup failed');}
    finally {process.chdir(cwd);}
  }
  if (primary !== undefined) throw primary;
});

test('ordinary actual Content reopens its saved Run and bound key without generating again', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-content-reopen-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const cwd = process.cwd(), root = join(directory, 'host');
  const checkpoints = join(root, 'checkpoints');
  const keyPath = join(checkpoints, 'private-evidence.key');
  const bindingPath = join(checkpoints, 'private-evidence-binding');
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const databasePath = join(root, stateDirectory, journalDatabaseFile);
  function publicationRecords() {
    const database = new DatabaseSync(databasePath, {readOnly: true});
    try {
      return database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        WHERE namespace IN ('captured_content', 'public_index') ORDER BY namespace, record_key`).all();
    } finally {database.close();}
  }
  let client, primary, savedKey;
  process.chdir(directory);
  try {
    const options = {mode: 'local', owner: 'local', installation: {directory: root}};
    const exec = DatabaseSync.prototype.exec;
    let publishing = false, lostPublicationReplies = 0;
    const publicationReply = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      if (publishing && sql === 'COMMIT' && lostPublicationReplies === 0 && this.prepare(
        "SELECT 1 AS present FROM actql_records WHERE namespace = 'public_index' LIMIT 1",
      ).get()?.present === 1) {
        exec.call(this, sql);
        lostPublicationReplies++;
        throw new Error('Lost generated Content publication COMMIT acknowledgement');
      }
      return exec.call(this, sql);
    });
    client = await connectEmbeddedLocal(options);
    savedKey = await readFile(keyPath);
    assert.equal(savedKey.length, 32, 'ordinary initialization selects the real key before any query');
    assert.equal((await stat(keyPath)).mode & 0o777, 0o600);
    const binding = await readFile(bindingPath, 'utf8');
    assert.match(binding, /^(?:sha256:[a-f0-9]{64}){2}Asha256:[a-f0-9]{64}$/u);
    assert.equal((await stat(bindingPath)).mode & 0o777, 0o600);
    assert.deepEqual((await readdir(checkpoints)).sort(), ['private-evidence-binding', 'private-evidence.key']);
    await client.close(); client = undefined;
    client = await connectEmbeddedLocal(options);
    assert.deepEqual(await readFile(keyPath), savedKey, 'an unused Host reopen retains the same initial generation');
    publishing = true;
    const execution = await client.startSource("SELECT 2 AS id\n" +
      "|> SERIALIZE FORMAT CSV PRESERVE ORDER OPTIONS (name = 'saved.csv', " +
      "header = TRUE, null_marker = r'\\N', max_rows = 3, max_bytes = 128)\n|> RESULT file;", {format: 'aql'});
    const before = await execution.wait(); assert.equal(before.status, 'succeeded');
    publicationReply.mock.restore();
    assert.equal(lostPublicationReplies, 1);
    const originalRecords = publicationRecords();
    assert.deepEqual(originalRecords.map(row => row.namespace), ['captured_content', 'public_index']);
    const rows = await execution.result('file').all(), ref = structuredClone(execution.ref);
    assert.deepEqual(await readFile(keyPath), savedKey);
    await client.close(); client = undefined;
    client = await connectEmbeddedLocal(options);
    const same = await client.attach(ref), after = await same.status();
    assert.equal(after.status, 'succeeded'); assert.equal(after.run_id, before.run_id);
    assert.deepEqual(await same.result('file').all(), rows);
    assert.deepEqual(publicationRecords(), originalRecords);
    assert.deepEqual(await readFile(keyPath), savedKey);
    assert.equal(await readFile(bindingPath, 'utf8'), binding);
    await client.close(); client = undefined;

    const temporaryKey = join(checkpoints, '.private-evidence-interrupted');
    await rename(keyPath, temporaryKey);
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyUnavailable'});
    await assert.rejects(stat(keyPath), {code: 'ENOENT'});
    assert.equal(await readFile(bindingPath, 'utf8'), binding);
    await rename(temporaryKey, keyPath);

    await chmod(keyPath, 0o644);
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyExposed'});
    await chmod(keyPath, 0o600);
    await rename(keyPath, temporaryKey);
    await symlink(temporaryKey, keyPath);
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyExposed'});
    await rm(keyPath);
    await rename(temporaryKey, keyPath);
    assert.deepEqual(await readFile(keyPath), savedKey);

    await rename(keyPath, temporaryKey);
    await writeFile(keyPath, Buffer.alloc(32, 7), {mode: 0o600});
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyGenerationMismatch'});
    assert.deepEqual(await readFile(keyPath), Buffer.alloc(32, 7));
    await rm(keyPath);
    await rename(temporaryKey, keyPath);

    const storeBindingCid = binding.slice(0, 71);
    const keyId = 'sha256:' + createHash('sha256').update(savedKey).digest('hex');
    const intent = JSON.stringify({purpose: 'local-private-evidence', storeBindingCid, keyId});
    const intentCid = 'sha256:' + createHash('sha256').update(intent).digest('hex');
    await writeFile(join(checkpoints, 'private-evidence-initialization.json'), intent);
    await writeFile(join(checkpoints, 'private-evidence-adopted.json'),
      JSON.stringify({intentCid, storeBindingCid, keyId}));
    await rm(bindingPath);
    await assert.rejects(async () => { client = await connectEmbeddedLocal(options); }, {code: 'PrivateEvidenceKeyUnavailable'});
    await assert.rejects(stat(bindingPath), {code: 'ENOENT'});
    assert.deepEqual(await readFile(keyPath), savedKey);
  } catch (error) {primary = error;}
  finally {
    savedKey?.fill(0);
    try {await client?.close();}
    catch (error) {primary = primary === undefined ? error
      : new AggregateError([primary, error], 'Saved Content read and cleanup failed');}
    finally {process.chdir(cwd);}
  }
  if (primary !== undefined) throw primary;
});

test('ordinary actual Content reopens the same key with or without observation', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-evidence-observation-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const cwd = process.cwd();
  const program = await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8');
  function connect(root: string, observed: boolean) {
    const observation = observed ? createHostObservationConnection({deliver() {}}) : undefined;
    return connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root, observation}});
  }
  process.chdir(directory);
  try {
    for (const observed of [false, true]) {
      const root = join(directory, observed ? 'observed' : 'ordinary');
      const files = join(root, 'checkpoints');
      const first = await connect(root, observed);
      let ref;
      try {
        const run = await first.startSource(program, {format: 'json'});
        assert.equal((await run.wait()).status, 'succeeded');
        ref = run.ref;
      } finally {await first.close();}
      const bindingPath = join(files, 'private-evidence-binding');
      const keyPath = join(files, 'private-evidence.key');
      const binding = await readFile(bindingPath);
      const key = await readFile(keyPath);
      try {
        assert.match(binding.toString('ascii'), /^(?:sha256:[a-f0-9]{64}){2}Asha256:[a-f0-9]{64}$/u);
        const reopened = await connect(root, !observed);
        try {assert.equal((await (await reopened.attach(ref)).status()).status, 'succeeded');}
        finally {await reopened.close();}
        assert.deepEqual(await readFile(bindingPath), binding);
        assert.deepEqual(await readFile(keyPath), key);
      } finally {key.fill(0);}
    }
  } finally {process.chdir(cwd);}
});

test('ordinary actual Host retains accepted cancellation after a crash before saving', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-cancel-before-save-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const installation = {directory: join(directory, 'host')};
  const options = {mode: 'local', owner: 'local', installation};
  const clientModule = new URL('./embedded-local.mjs', import.meta.url).href;
  const dispatchModule = new URL('./client-dispatch-owner.mjs', import.meta.url).href;
  const program = await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8');
  const receiptPath = join(directory, 'accepted.json');
  const child = spawnSync(process.execPath, ['--input-type=module', '-e', `
    import assert from 'node:assert/strict';
    import {writeFile} from 'node:fs/promises';
    import {registerHooks} from 'node:module';
    const ready = Promise.withResolvers();
    const pause = Symbol.for('actql.test.cancel-before-save');
    globalThis[pause] = () => {
      ready.resolve();
      return new Promise(() => {});
    };
    registerHooks({load(url, context, next) {
      const loaded = next(url, context);
      if (url !== ${JSON.stringify(dispatchModule)}) return loaded;
      const source = String(loaded.source);
      const compute = 'const published = await runPublished(setup,';
      assert.equal(source.split(compute).length, 2);
      // Pause the real dispatch after its durable physical claim, before the
      // first save. The SQLite writes and SDK control paths are unmodified.
      return {...loaded, source: source.replace(compute,
        "await globalThis[Symbol.for('actql.test.cancel-before-save')]();\\n" + compute)};
    }});
    const {connectEmbeddedLocal} = await import(${JSON.stringify(clientModule)});
    const client = await connectEmbeddedLocal(${JSON.stringify(options)});
    const run = await client.start(JSON.parse(${JSON.stringify(program)}));
    await ready.promise;
    const before = await run.status();
    assert.equal(before.status, 'running');
    const accepted = await run.cancel({cancelId: 'before-save', expectedRevision: before.control.revision});
    assert.equal(accepted.kind, 'accepted');
    await writeFile(${JSON.stringify(receiptPath)}, JSON.stringify({ref: run.ref, cancellation: accepted.cancellation}));
    process.kill(process.pid, 'SIGKILL');
  `], {cwd: directory, encoding: 'utf8', timeout: 35_000});
  if (child.error) throw child.error;
  assert.equal(child.signal, 'SIGKILL', child.stderr);
  const {ref, cancellation} = JSON.parse(await readFile(receiptPath, 'utf8'));
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const db = new DatabaseSync(join(installation.directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const run = db.prepare("SELECT json_extract(CAST(body AS TEXT), '$.physical_start_claimed') AS claimed " +
      "FROM actql_records WHERE namespace = 'client_runs'").get();
    assert.equal(run?.claimed, 1);
    assert.equal(db.prepare("SELECT count(*) AS total FROM actql_records WHERE namespace IN " +
      "('client_cancellable_save', 'publication_payload', 'publication_payload_allocation')").get()?.total, 0);
  } finally {db.close();}

  const cwd = process.cwd();
  process.chdir(directory);
  try {
    const reopened = await connectEmbeddedLocal(options);
    try {
      const run = await reopened.attach(ref);
      const status = await run.status();
      assert.equal(status.status, 'needs_reconciliation');
      assert.equal(status.result_available, false);
      assert.deepEqual(status.control, {revision: cancellation.revision, cancellation_requested: true, physical_stop: 'unknown'});
      assert.deepEqual(status.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
      assert.deepEqual(await run.lookupCancellation(cancellation.cancelRef), {kind: 'found', cancellation});
    } finally {await reopened.close();}
  } finally {process.chdir(cwd);}
});

test('ordinary actual Content reopens and reclaims interrupted writes', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-content-cut-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const source = (name: string, noteLength: number) =>
    `SELECT 2 AS id, CAST(NULL AS FLOAT64) AS p, REPEAT('é', ${noteLength}) AS note\n` +
    `|> SERIALIZE FORMAT CSV PRESERVE ORDER OPTIONS (name = '${name}.csv', ` +
    "header = TRUE, null_marker = r'\\N', encoding = 'UTF-8', line_ending = 'CRLF', " +
    'max_rows = 3, max_bytes = 65536)\n|> RESULT file;';
  const clientModule = new URL('./embedded-local.mjs', import.meta.url).href;
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const inspect = (root: string) => {
    const db = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      return {
        holdings: db.prepare("SELECT record_key, revision, CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'captured_content'").all(),
        quotas: db.prepare("SELECT reservation_key, reserved_bytes FROM actql_capacity WHERE namespace = 'publication_payload' " +
          "AND reservation_key LIKE 'captured-content:%' ORDER BY reservation_key").all(),
      };
    } finally {db.close();}
  };
  const cwd = process.cwd();
  process.chdir(directory);
  try {
    for (const cut of ['write', 'link']) {
      const root = join(directory, cut);
      const options = {mode: 'local', owner: 'local', installation: {directory: root}};
      const seed = await connectEmbeddedLocal(options);
      const saved = await (async () => {
        try {
          const run = await seed.startSource(source('saved', 3), {format: 'aql'});
          assert.equal((await run.wait()).status, 'succeeded');
          return {ref: structuredClone(run.ref), rows: await run.result('file').all()};
        } finally {await seed.close();}
      })();
      const before = inspect(root);
      const child = spawnSync(process.execPath, ['--input-type=module', '-e', `
        import fs from 'node:fs';
        import {syncBuiltinESMExports} from 'node:module';
        const stage = path => typeof path === 'string' && path.includes('/captured-pending-');
        const pending = new Set();
        const {openSync, writeSync, linkSync} = fs;
        fs.openSync = (path, ...args) => {
          const fd = openSync(path, ...args);
          if (stage(path)) pending.add(fd);
          return fd;
        };
        fs.writeSync = (fd, ...args) => {
          const n = writeSync(fd, ...args);
          if (${JSON.stringify(cut)} === 'write' && pending.has(fd)) process.kill(process.pid, 'SIGKILL');
          return n;
        };
        fs.linkSync = (source, target) => {
          linkSync(source, target);
          if (${JSON.stringify(cut)} === 'link' && stage(source)) process.kill(process.pid, 'SIGKILL');
        };
        syncBuiltinESMExports();
        const {connectEmbeddedLocal} = await import(${JSON.stringify(clientModule)});
        const client = await connectEmbeddedLocal(${JSON.stringify(options)});
        const run = await client.startSource(${JSON.stringify(source('interrupted', 18000))}, {format: 'aql'});
        await run.wait();
      `], {encoding: 'utf8', timeout: 35_000});
      if (child.error) throw child.error;
      assert.equal(child.signal, 'SIGKILL', child.stderr);
      const interrupted = inspect(root);
      const record = interrupted.holdings.find(row => row.revision === 0);
      assert.ok(record && typeof record.record_key === 'string' && typeof record.wire === 'string');
      const pending = record.record_key;
      assert.deepEqual(JSON.parse(record.wire), ['actql-native-captured-content-custody/0.1',
        pending, '', 'pending']);
      assert.equal(interrupted.quotas.length, before.quotas.length + 1);
      const results = join(root, localSqlitePublicationFormat.storeLocation.resultsDirectory);
      const stage = join(results, 'captured-pending-' + pending.slice(7));
      const final = join(results, 'captured-content-' + pending.slice(7));
      await stat(stage);
      if (cut === 'link') await stat(final);
      const reopened = await connectEmbeddedLocal(options);
      try {
        const after = inspect(root);
        assert.deepEqual(after.quotas, before.quotas);
        const retired = after.holdings.find(row => row.record_key === pending);
        assert.equal(retired?.revision, 1);
        assert.equal(JSON.parse(String(retired?.wire))[3], 'retired');
        await assert.rejects(stat(stage), {code: 'ENOENT'});
        await assert.rejects(stat(final), {code: 'ENOENT'});
        assert.deepEqual(await (await reopened.attach(saved.ref)).result('file').all(), saved.rows);
      } finally {await reopened.close();}
    }
  } finally {process.chdir(cwd);}
});

test('actual Common Mock profile creates real distinct purpose keys and respects current Deny on reopen', async () => {
  const f = await accountFixture();
  try {
    const first = await initializeOrdinaryMockAccount(f.options);
    assert.ok(first?.reviewer && 'reviewers' in first.authorization && 'hostKey' in first.authorization);
    await f.adopt(first);
    assert.equal(first.authorization.reviewers.length, 1);
    assert.notStrictEqual(first.reviewer.privateKey, first.authorization.hostKey.privateKey);
    assert.equal(first.evidenceKey.key.length, 32);
    const document: MockAccountDocument = JSON.parse(await readFile(first.configurationPath, 'utf8'));
    assert.equal(document.entries.find(entry => entry.entry_id === 'mock-update')?.outcome, 'delegate');
    for (const entry of document.entries) entry.outcome = 'deny';
    await writeFile(first.configurationPath, canonicalJson(document));
    const reopened = await initializeOrdinaryMockAccount({...f.options, explicitSelection: false});
    assert.ok(reopened?.reviewer);
    assert.equal(reopened.reviewer.resource, first.reviewer.resource);
    assert.equal(reopened.configurationPath, first.configurationPath);
    assert.equal(JSON.parse(await readFile(first.configurationPath, 'utf8')).entries[0].outcome, 'deny');
    assert.equal((await stat(join(f.root, 'mock-account', 'reviewer.pem'))).mode & 0o777, 0o600);
    first.evidenceKey.key.fill(0); reopened.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('actual Mock setup requires consent and refuses a missing adopted evidence key', async () => {
  const f = await accountFixture();
  try {
    await assert.rejects(initializeOrdinaryMockAccount({...f.options, explicitSelection: false}),
      {code: 'LocalMockInitializationConsentRequired'});
    const first = await initializeOrdinaryMockAccount(f.options);
    assert.ok(first);
    await f.adopt(first);
    const path = join(f.root, 'mock-account', 'continuation.key');
    await rename(path, path + '.test-held');
    await assert.rejects(initializeOrdinaryMockAccount(f.options), {code: 'LocalMockAdoptedStateMissing'});
    await assert.rejects(stat(path), {code: 'ENOENT'});
    first.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('actual Mock Reviewer absence preserves Account originals but cannot issue a signed approval', async () => {
  const f = await accountFixture();
  try {
    const first = await initializeOrdinaryMockAccount(f.options);
    assert.ok(first);
    const store = await f.adopt(first);
    const directory = join(f.root, 'mock-account');
    const names = ['initialization.json', 'adopted.json', 'account.json', 'host.pem', 'continuation.key'];
    const before = await Promise.all(names.map(name => readFile(join(directory, name))));
    const reviewerPath = join(directory, 'reviewer.pem');
    const reviewerBytes = await readFile(reviewerPath);
    await rename(reviewerPath, reviewerPath + '.test-held');
    const accountOnly = await initializeOrdinaryMockAccount({...f.options, explicitSelection: false});
    assert.ok(accountOnly);
    assert.equal(accountOnly.reviewer, undefined);
    assert.equal(accountOnly.configurationPath, first.configurationPath);
    assert.deepEqual(accountOnly.authorization, first.authorization);
    assert.deepEqual(accountOnly.evidenceKey.key, first.evidenceKey.key);
    await accountOnly.adoptStore(store);
    await assert.rejects(accountOnly.assertSigningCurrent(store), {code: 'CheckpointSignerUnavailable'});
    assert.throws(() => accountOnly.signingOriginal(store, 1n, 100n), {code: 'CheckpointSignerUnavailable'});
    assert.deepEqual(await Promise.all(names.map(name => readFile(join(directory, name)))), before);
    await assert.rejects(stat(reviewerPath), {code: 'ENOENT'});
    assert.deepEqual(await readFile(reviewerPath + '.test-held'), reviewerBytes);
    first.evidenceKey.key.fill(0); accountOnly.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

test('actual Mock adopted Store cannot be recreated from surviving config or keys', async () => {
  const f = await accountFixture();
  try {
    const binding = await initializeOrdinaryMockAccount(f.options);
    assert.ok(binding);
    await f.adopt(binding);
    const path = join(f.root, 'source', 'store.json');
    await rename(path, path + '.test-held');
    await assert.rejects(initializeOrdinaryMockAccount(f.options), {code: 'LocalMockAdoptedStateMissing'});
    await assert.rejects(stat(path), {code: 'ENOENT'});
    binding.evidenceKey.key.fill(0);
  } finally {await f.close();}
});

for (const configured of [false, true]) test(
  `${configured ? 'ordinary configured Local' : 'ordinary actual Host'} uses the combined observation budget without fencing the Run on lost observation commit`, async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-host-observation-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const local = configured ? await configuredLocal(t) : undefined;
  const state = local?.directory ?? join(directory, 'local');
  const cwd = process.cwd();
  const records: ObservationRecord[] = [];
  const observation = createHostObservationConnection({include: ['run', 'compute'],
    correlation: {include: ['run', 'task']}, deliver(record) {records.push(record);}});
  const prepare = DatabaseSync.prototype.prepare, exec = DatabaseSync.prototype.exec;
  let observer: DatabaseSync | undefined, lose = false, faults = 0, client;
  t.mock.method(DatabaseSync.prototype, 'prepare', function (this: DatabaseSync, sql: string) {
    if (sql === 'SELECT * FROM client_observation_format') observer = this;
    return prepare.call(this, sql);
  });
  t.mock.method(DatabaseSync.prototype, 'exec', function (this: DatabaseSync, sql: string) {
    const result = exec.call(this, sql);
    if (lose && this === observer && sql === 'COMMIT') {
      lose = false;
      faults++;
      throw new Error('lost observation commit acknowledgement');
    }
    return result;
  });
  try {
    process.chdir(directory);
    client = local === undefined
      ? await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: state, observation}})
      : await local.open(observation);
    assert.ok(observer);
    const first = await client.startSource('SELECT 17 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await first.wait()).status, 'succeeded');
    assert.deepEqual(await first.result('answer').all(), [{id: 17}]);
    const database = new DatabaseSync(join(state, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      const budget = database.prepare('SELECT records FROM client_observation_runs WHERE run_definition_cid = ?');
      assert.ok(Number(budget.get(first.ref.runDefinitionCid)?.records) > 0);
      lose = true;
      const second = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
      assert.equal(faults, 1);
      assert.ok(budget.get(second.ref.runDefinitionCid));
      assert.equal((await second.wait()).status, 'succeeded');
      assert.deepEqual(await second.result('answer').all(), [{id: 19}]);
    } finally {database.close();}
    await client.close();
    assert.deepEqual((await readdir(state, {recursive: true})).filter(name => name.endsWith('.sqlite3')).sort(),
      [join('publication', ['.actql-publication-owner', 'sqlite3'].join('.')), join('state', 'client.sqlite3')]);
    const firstRecords = records.filter(record => record.attributes['actql.run.definition_cid'] === first.ref.runDefinitionCid);
    const events = firstRecords.map(record => record.event);
    for (const event of ['definition_admitted', 'task_started', 'task_completed', 'owner_observed', 'resources_observed']) {
      assert.ok(events.includes(event), `Missing observation: ${event}`);
    }
    const task = firstRecords.find(record => record.event === 'task_started')?.attributes['actql.task.ordinal'];
    assert.equal(typeof task, 'number');
    const boundaries = firstRecords.filter(record => record.event === 'logical_boundary_unavailable');
    assert.deepEqual(boundaries.map(record => [record.attributes['actql.task.ordinal'],
      record.attributes['actql.logical_boundary.reason']]), [[task, 'not_projected'], [task, 'not_projected']]);
    assert.ok(firstRecords.some(record => record.event === 'resources_observed' &&
      record.attributes['actql.resource.scope'] === 'managed-run-ledger'));
    assert.equal(observation.status()!.cleanupPending, false);
    assert.ok(observation.status()!.budgetUnavailable > 0);
  } finally {
    try {await client?.close();} finally {process.chdir(cwd);}
  }
});

test('ordinary actual Mock Host consumes the original Quickstart two-Source JOIN', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-join-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd(); let client;
  process.chdir(project.directory);
  try {
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: '.actql'}, profile: 'mock'});
    const source = await readFile('churn-risk.aql', 'utf8');
    const query = source.slice(0, source.indexOf('|> INFER')).trimEnd() + ';';
    // The original catalogue declares int64, whose schema-directed JSON wire
    // is canonical decimal String, not Number (language signed64-values).
    assert.deepEqual(await client.sql(query).all(), [
      {id: '001Acme', notes: 'Evaluating a competitor; usage down since June.', active_users: '4', trend: 'down'},
      {id: '001Globex', notes: 'Several support tickets about the new pricing.', active_users: '12', trend: 'flat'},
    ]);
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary actual Mock Host runs original Quickstart INFER without applying its Effect', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-infer-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd(); let client, primaryFailure;
  process.chdir(project.directory);
  try {
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: '.actql'}, profile: 'mock'});
    const source = await readFile('churn-risk.aql', 'utf8');
    const query = source.slice(0, source.indexOf('|> EFFECT')).trimEnd() + ';';
    assert.deepEqual(await client.sql(query).all(), [
      {id: '001Acme', notes: 'Evaluating a competitor; usage down since June.', active_users: '4', trend: 'down',
        risk: {input_key: {id: '001Acme'}, outcome: 'ok',
          value: {level: 'high', reason: 'falling usage and a competitor evaluation'}}},
      {id: '001Globex', notes: 'Several support tickets about the new pricing.', active_users: '12', trend: 'flat',
        risk: {input_key: {id: '001Globex'}, outcome: 'ok',
          value: {level: 'high', reason: 'support tickets about pricing'}}},
    ]);
    const original: MockData = JSON.parse(await readFile('mock/data.json', 'utf8'));
    assert.deepEqual(original.salesforce.Account.rows.map(row => row.Churn_Risk__c), ['low', 'medium']);
  } catch (error) {
    primaryFailure = error;
    throw error;
  } finally {
    try {await client?.close();}
    catch (cleanupFailure) {
      if (primaryFailure !== undefined) {
        // Both failures remain failures. Do not hide the first public
        // operation behind its independently pending physical cleanup.
        t.diagnostic(JSON.stringify({primary: describeFailure(primaryFailure), cleanup: describeFailure(cleanupFailure)}));
        throw new AggregateError([primaryFailure, cleanupFailure],
          'Original INFER failed and Host cleanup remains pending', {cause: primaryFailure});
      }
      throw cleanupFailure;
    } finally {process.chdir(cwd);}
  }
});

test('ordinary actual Mock Host approves and publishes the original Quickstart Effect after reopening', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-effect-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd(); let client, primaryFailure;
  t.diagnostic(JSON.stringify({project: project.directory}));
  process.chdir(project.directory);
  try {
    const observation = createHostObservationConnection({include: ['run'], deliver() {}});
    const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: '.actql', observation, authorization: {observe(name: string, facts: unknown) {
        if (name === 'dispatch_failed') t.diagnostic(JSON.stringify({name, facts}));
      }}}, profile: 'mock'});
    client = await open();
    const before = await readFile('mock/data.json', 'utf8');
    const source = await readFile('churn-risk.aql', 'utf8');
    const execution = await client.startSource(source, {format: 'aql', stopBefore: 'commit'});
    const state = await execution.wait();
    t.diagnostic(JSON.stringify({ref: execution.ref, state}));
    assert.equal(state.status, 'waiting_checkpoint');
    const checkpoint = state.checkpoint;
    assert.ok(checkpoint && typeof checkpoint.id === 'string');
    assert.equal(await readFile('mock/data.json', 'utf8'), before);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const journalPath = join('.actql', stateDirectory, journalDatabaseFile);
    const effectLedger = (database: DatabaseSync) => database.prepare(
      'SELECT record_key, revision, body FROM actql_records WHERE namespace = ? ORDER BY record_key',
    ).all('client_effect_ledger_entries');
    const modelKey = Buffer.from(await readFile(join('.actql', 'mock-account', 'continuation.key'), 'utf8'), 'base64');
    const checkpointKey = await readFile(join('.actql', 'checkpoints', 'private-evidence.key'));
    const waitingStore = new DatabaseSync(journalPath, {readOnly: true});
    const {rows: prepared, submittedAt} = (() => {
      try {
        const budget = waitingStore.prepare('SELECT records FROM client_observation_runs WHERE run_definition_cid = ?');
        assert.ok(Number(budget.get(execution.ref.runDefinitionCid)?.records) > 0);
        const saved = waitingStore.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
        assert.ok(saved?.body instanceof Uint8Array);
        const original = JSON.parse(Buffer.from(saved.body).toString('utf8'));
        const definition = JSON.parse(original.run_definition);
        const policy = JSON.parse(JSON.parse(original.local_run_policy_originals).retention_policy_wire);
        const submittedAt = Date.parse(definition.created_at);
        assert.equal(Date.parse(policy.available_until) - submittedAt, 24 * 3_600_000);
        assert.equal(Date.parse(policy.delete_by) - submittedAt, 25 * 3_600_000);
        type Leaf = {cid: string; role: string; holding_cid: string};
        type Envelope = {nonce: string; ciphertext: string; tag: string};
        const model = waitingStore.prepare('SELECT body FROM actql_records WHERE namespace = ? LIMIT 1')
          .get('client_model_call_settlements');
        assert.ok(model?.body instanceof Uint8Array);
        const {evidence} = JSON.parse(Buffer.from(model.body).toString('utf8')) as {evidence: Leaf[]};
        const evidencePoint = waitingStore.prepare('SELECT body FROM actql_records WHERE namespace = ? AND record_key = ?');
        function decrypt(envelope: Envelope, key: Buffer, role: string, cid: string) {
          const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
          decipher.setAAD(Buffer.from(`actql-private-publication-evidence/0.1\0${role}\0${cid}`));
          decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
          return Buffer.concat([decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]);
        }
        const leaf = evidence.find(item => item.role === 'model_slot_capture');
        assert.ok(leaf);
        const encrypted = evidencePoint.get('model_evidence_custody', leaf.holding_cid);
        assert.ok(encrypted?.body instanceof Uint8Array);
        const envelope = JSON.parse(readCombinedModelEvidenceFile('.actql', leaf.holding_cid, encrypted.body).toString('utf8')) as Envelope;
        const modelWire = decrypt(envelope, modelKey, leaf.role, leaf.cid);
        assert.equal(JSON.parse(modelWire.toString('utf8')).self_cid, leaf.cid);
        assert.throws(() => decrypt(envelope, checkpointKey, leaf.role, leaf.cid));
        const captured = waitingStore.prepare('SELECT record_key, body FROM actql_records WHERE namespace = ? AND record_key GLOB ?')
          .get('model_evidence_custody', `captured-input:${execution.ref.runDefinitionCid}:*`);
        assert.ok(typeof captured?.record_key === 'string' && captured.body instanceof Uint8Array);
        const input = JSON.parse(readCombinedModelEvidenceFile('.actql', captured.record_key, captured.body).toString('utf8')) as Envelope;
        const inputCid = captured.record_key.slice(`captured-input:${execution.ref.runDefinitionCid}:`.length);
        const inputWire = decrypt(input, checkpointKey, 'captured_input', inputCid);
        assert.equal('sha256:' + createHash('sha256').update(inputWire).digest('hex'), inputCid);
        assert.throws(() => decrypt(input, modelKey, 'captured_input', inputCid));
        const rows = effectLedger(waitingStore);
        const entries = rows.map(row => ({
          key: row.record_key as string,
          revision: row.revision,
          entry: JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')) as Readonly<{
            state: string; attempt_sequence: number; self_cid: string; canonical_request_cid: string;
          }>,
        }));
        assert.equal(entries.length, 2);
        assert.equal(new Set(entries.map(({entry}) => entry.canonical_request_cid)).size, 2);
        for (const {key, revision, entry} of entries) {
          assert.equal(key.split('/')[1], checkpoint.checkpoint_cid);
          assert.equal(key.split('/')[2], entry.self_cid);
          assert.equal(revision, 0);
          assert.equal(entry.state, 'prepared');
          assert.equal(entry.attempt_sequence, 0);
        }
        return {rows, submittedAt};
      } finally {waitingStore.close(); modelKey.fill(0); checkpointKey.fill(0);}
    })();
    const waitingOwners = await execution.observeOwners({maxEntries: 1});
    const cursors = waitingOwners.owners.flatMap(owner => {
      if (owner.owner !== 'effect') return [];
      assert.equal(owner.kind, 'observed');
      assert.ok('snapshot' in owner);
      assert.deepEqual(owner.snapshot.value, {state: 'prepared'});
      assert.equal(owner.history.kind, 'page');
      assert.deepEqual(owner.history.entries.map(entry => entry.state), ['prepared']);
      assert.ok(owner.history.cursor);
      return [owner.history.cursor];
    });
    assert.equal(cursors.length, 2);
    const page = await client.checkpoints({checkpointId: checkpoint.id});
    assert.equal(page.items.length, 1);
    assert.equal(page.items[0].checkpointCid, checkpoint.checkpoint_cid);
    assert.deepEqual((await client.checkpoints()).items, page.items);
    const review = await client.reviewCheckpoint(page.items[0]);
    const body: {version: unknown; displayed_rows: {target_row_identity: string}[]; encryption_required: unknown} =
      JSON.parse(Buffer.from(review.bytes).toString('utf8'));
    assert.equal(body.version, 'actql-review-projection/0.1');
    assert.equal(body.displayed_rows.length, 2);
    assert.equal(body.encryption_required, true);
    assert.deepEqual(body.displayed_rows.map(row => row.target_row_identity).sort(), ['001Acme', '001Globex']);
    await client.close();
    client = await open();
    const resumed = await client.attach(execution.ref);
    const reopened = await resumed.status();
    assert.equal(reopened.status, 'waiting_checkpoint');
    assert.equal(reopened.checkpoint?.checkpoint_cid, checkpoint.checkpoint_cid);
    const retained = await client.checkpoints({checkpointId: checkpoint.id});
    assert.equal(retained.items.length, 1);
    assert.equal(retained.items[0].checkpointCid, checkpoint.checkpoint_cid);
    assert.deepEqual((await client.reviewCheckpoint(retained.items[0])).bytes, review.bytes);
    const approved = await client.approve(checkpoint.id);
    assert.equal(approved.results.length, 1);
    assert.equal(approved.results[0].checkpointCid, checkpoint.checkpoint_cid);
    assert.equal(approved.results[0].status, 'committed');
    assert.equal(approved.results[0].decision, 'approved');
    const completed = await resumed.wait();
    assert.equal(completed.status, 'succeeded');
    assert.ok(completed.revision > reopened.revision);
    const appliedOwners = await resumed.observeOwners({cursors});
    const effects = appliedOwners.owners.filter(owner => owner.owner === 'effect');
    assert.equal(effects.length, 2);
    for (const owner of effects) {
      assert.equal(owner.kind, 'observed');
      assert.ok('snapshot' in owner);
      assert.deepEqual(owner.snapshot, {revision: 3, value: {state: 'applied'}});
      assert.equal(owner.history.kind, 'page');
      assert.deepEqual(owner.history.entries.map(entry => [entry.revision, entry.state]),
        [[2, 'dispatching'], [3, 'applied']]);
    }
    const rows = await resumed.result('updates').all();
    assert.deepEqual(rows.map(row => row['id']).sort(), ['001Acme', '001Globex']);
    const db = new DatabaseSync(journalPath, {readOnly: true});
    try {
      const states = effectLedger(db).map(row => ({row,
        state: JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')).state}));
      assert.deepEqual(states.filter(entry => entry.state === 'prepared').map(entry => entry.row), prepared);
      assert.deepEqual(states.map(entry => entry.state).sort(),
        ['applied', 'applied', 'dispatching', 'dispatching', 'prepared', 'prepared']);
      assert.equal(db.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'public_index'").get()?.n, 1);
      const run = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").get();
      const saved = JSON.parse(Buffer.from(run!.body as Uint8Array).toString('utf8'));
      const {verified_wire} = JSON.parse(saved.checkpoint);
      const {host_attestation, verified_reviewer_id} = JSON.parse(verified_wire);
      const runtime = await loadCheckpointRuntime();
      const attestation = JSON.parse(runtime.verifiedAttestationPreimage(verified_wire));
      const hostPublicKey = createPublicKey(await readFile(join('.actql', 'mock-account', 'host.pem')));
      assert.equal(verified_reviewer_id, 'local-mock');
      assert.equal(host_attestation.host_key_id, 'local-mock-host');
      assert.equal(attestation.ok, true);
      assert.equal(verify(null, Buffer.from(attestation.preimage),
        hostPublicKey, Buffer.from(host_attestation.signature, 'base64')), true);
      const readSigningRevision = db.prepare("SELECT revision FROM actql_records WHERE namespace = 'client_local_signing' AND record_key = ?");
      const signing = readSigningRevision.get(checkpoint.checkpoint_cid);
      assert.ok(signing);
      const sent = await readFile('mock/data.json', 'utf8');
      const accounts = JSON.parse(sent).salesforce.Account.rows as readonly {id: string; Churn_Risk__c: string}[];
      assert.deepEqual(accounts.map(row => [row.id, row.Churn_Risk__c]).sort(),
        [['001Acme', 'high'], ['001Globex', 'high']]);
      assert.equal((await client.resolveCheckpoints(approved.signed)).results[0].status, 'duplicate');
      assert.deepEqual(readSigningRevision.get(checkpoint.checkpoint_cid), signing);
      assert.equal(await readFile('mock/data.json', 'utf8'), sent);
    } finally {db.close();}
    assert.deepEqual((await client.checkpoints({checkpointId: checkpoint.id})).items, []);
    await client.close();
    client = await open();
    const original = await client.attach(execution.ref);
    assert.deepEqual(await original.result('updates').all(), rows);
    await t.test('retained Effect Result is available 23.9 hours after submission', async check => {
      check.mock.timers.enable({apis: ['Date'], now: submittedAt + 23.9 * 3_600_000});
      const state = await original.status();
      assert.equal(state.status, 'succeeded');
      assert.equal(state.result_availability.updates?.state, 'available');
      assert.deepEqual(await original.result('updates').all(), rows);
    });
    await t.test('Effect Result expires after 24 hours while Run status stays succeeded', async check => {
      check.mock.timers.enable({apis: ['Date'], now: submittedAt + 24.1 * 3_600_000});
      const state = await original.status();
      assert.equal(state.status, 'succeeded');
      assert.equal(state.result_availability.updates?.state, 'unavailable');
      assert.equal(state.result_availability.updates?.reason, 'retention_expired');
      await assert.rejects(original.result('updates').all(), {code: 'ResultUnavailable'});
    });
    const historyEntries = async () => (await original.observeOwners({cursors})).owners
      .filter(owner => owner.owner === 'effect')
      .map(owner => owner.kind === 'observed' && owner.history.kind === 'page' ? owner.history.entries : owner.kind);
    const expectedHistory = effects.map(owner => {
      assert.equal(owner.kind, 'observed');
      assert.equal(owner.history.kind, 'page');
      return owner.history.entries;
    });
    assert.deepEqual(await historyEntries(), expectedHistory);
    const predecessor = prepared[0];
    assert.ok(typeof predecessor?.record_key === 'string' &&
      typeof predecessor.revision === 'number' && predecessor.body instanceof Uint8Array);
    const {record_key: predecessorKey, revision: predecessorRevision, body: predecessorBody} = predecessor;
    for (const damage of ['missing', 'corrupt'] as const) {
      await t.test(`saved Effect Owner refuses a ${damage} predecessor after reopening`, async check => {
        const location = ['client_effect_ledger_entries', predecessorKey, predecessorRevision] as const;
        const database = new DatabaseSync(journalPath);
        const update = database.prepare('UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ? AND revision = ?');
        try {
          const changed = damage === 'missing'
            ? database.prepare('DELETE FROM actql_records WHERE namespace = ? AND record_key = ? AND revision = ?').run(...location)
            : update.run(Buffer.from('{}'), ...location);
          assert.equal(changed.changes, 1);
          try {
            const view = await original.observeOwners({cursors});
            const effects = view.owners.filter(owner => owner.owner === 'effect');
            check.diagnostic(JSON.stringify({damage, effects, unmatchedCursors: view.unmatchedCursors}));
            assert.deepEqual(effects, [{owner: 'effect', kind: 'unavailable', problem: {kind: 'acquisition_failed'}}]);
            assert.deepEqual(view.unmatchedCursors, cursors.map((_, index) => ({index, kind: 'unavailable'})));
          } finally {
            if (damage === 'missing') database.prepare('INSERT INTO actql_records (namespace, record_key, revision, body) VALUES (?, ?, ?, ?)')
              .run(...location, predecessorBody);
            else update.run(predecessorBody, ...location);
          }
        } finally {database.close();}
        assert.deepEqual(await historyEntries(), expectedHistory);
      });
    }
  } catch (error) {
    t.diagnostic(JSON.stringify({originalFailure: describeFailure(error)}));
    primaryFailure = error; throw error;
  }
  finally {
    try {await client?.close();}
    catch (cleanupFailure) {
      if (primaryFailure !== undefined) {
        t.diagnostic(JSON.stringify({primary: describeFailure(primaryFailure), cleanup: describeFailure(cleanupFailure)}));
        throw new AggregateError([primaryFailure, cleanupFailure],
          'Original Effect failed and Host cleanup remains pending', {cause: primaryFailure});
      }
      throw cleanupFailure;
    } finally {process.chdir(cwd);}
  }
});

test('ordinary actual Mock Host preserves an uncertain Effect after reopening', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-effect-uncertain-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd();
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory: '.actql'}, profile: 'mock'});
  const replace = fs.rename;
  let replacements = 0;
  let client;
  process.chdir(project.directory);
  try {
    client = await open();
    const source = await readFile('churn-risk.aql', 'utf8');
    const execution = await client.startSource(source, {format: 'aql', stopBefore: 'commit'});
    const {checkpoint} = await execution.wait();
    assert.ok(checkpoint && typeof checkpoint.id === 'string');
    await client.close();
    const pathname = join(project.directory, 'mock', 'data.json');
    fs.rename = async (from, to) => {
      await replace(from, to);
      if (to === pathname && ++replacements === 1) throw new Error('Mock Effect write acknowledgment lost');
    };
    syncBuiltinESMExports();
    client = await open();
    const approved = await client.approve(checkpoint.id);
    assert.equal(approved.results[0].status, 'committed');
    const resumed = await client.attach(execution.ref);
    assert.equal((await resumed.wait({signal: AbortSignal.timeout(15000)})).status, 'needs_reconciliation');
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join('.actql', stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const stored = database.prepare('SELECT body FROM actql_records WHERE namespace = ?');
      const states = stored.all('client_effect_ledger_entries').map(({body}) =>
        JSON.parse(Buffer.from(body as Uint8Array).toString('utf8')).state).sort();
      assert.deepEqual(states, ['dispatching', 'prepared', 'prepared', 'unknown']);
      assert.equal(stored.all('public_index').length, 0);
    } finally {database.close();}
    assert.equal(replacements, 1);
    const delivered = await readFile(pathname);
    await client.close();
    client = await open();
    assert.equal((await (await client.attach(execution.ref)).status()).status, 'needs_reconciliation');
    assert.equal((await client.resolveCheckpoints(approved.signed)).results[0].status, 'duplicate');
    assert.deepEqual(await readFile(pathname), delivered);
    assert.equal(replacements, 1);
  } catch (cause) {
    t.diagnostic(JSON.stringify(describeFailure(cause)));
    throw cause;
  } finally {
    fs.rename = replace;
    syncBuiltinESMExports();
    try {await client?.close();} finally {process.chdir(cwd);}
  }
});

for (const [cut, title] of [
  ['approval', 'resumes an approval committed before the process stops'],
  ['dispatch', 'does not resend a dispatch committed before the process stops'],
  ['race', 'resumes an approval committed before restart with one send across two cold opens'],
] as const) {
  test(`ordinary actual Mock Host ${title}`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-effect-approval-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
    const data = join(project.directory, 'mock', 'data.json');
    const original = await readFile(data);
    const reference = join(directory, 'run.json');
    const options = {mode: 'local', owner: 'local', installation: {directory: join(project.directory, '.actql')}, profile: 'mock'} as const;
    const child = spawnSync(process.execPath, ['--input-type=module', '-e', `
      import assert from 'node:assert/strict';
      import {readFile, writeFile} from 'node:fs/promises';
      import {DatabaseSync} from 'node:sqlite';
      import {registerHooks} from 'node:module';

      const cut = ${JSON.stringify(cut)};
      const entrance = ${JSON.stringify(new URL('./embedded-local.mjs', import.meta.url).href)};
      const atEffect = Promise.withResolvers();
      const continueEffect = Promise.withResolvers();
      if (cut === 'race') {
        const pause = Symbol.for('actql.test.before-effect-checkpoint');
        globalThis[pause] = async () => {
          atEffect.resolve();
          await continueEffect.promise;
        };
        const runtime = new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', entrance);
        registerHooks({load(url, context, next) {
          if (url !== runtime.href) return next(url, context);
          const original = new URL(url);
          original.searchParams.set('test', 'before-effect-checkpoint');
          const target = JSON.stringify(original.href);
          return {format: 'module', shortCircuit: true, source: [
            'export * from ' + target + ';',
            'import {clientRunNodeEffectWithTarget as runWithTarget} from ' + target + ';',
            'export function clientRunNodeEffectWithTarget(run, reconcile, readTarget, execute) {',
            '  return runWithTarget(run, reconcile, readTarget, async reads => {',
            "    await globalThis[Symbol.for('actql.test.before-effect-checkpoint')]();",
            '    return execute(reads);',
            '  });',
            '}',
          ].join(' ')};
        }});
      }
      const {connectEmbeddedLocal} = await import(entrance);

      const exec = DatabaseSync.prototype.exec;
      let armed = false;
      DatabaseSync.prototype.exec = function(sql) {
        const result = exec.call(this, sql);
        if (armed && sql === 'COMMIT' &&
            this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() &&
            (cut !== 'dispatch'
              ? this.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace GLOB 'client_pending_checkpoints/*'").get().n === 0
              : this.prepare("SELECT body FROM actql_records WHERE namespace = 'client_effect_ledger_entries'")
                .all().some(({body}) => JSON.parse(Buffer.from(body)).state === 'dispatching'))) {
          process.kill(process.pid, 'SIGKILL');
        }
        return result;
      };
      const client = await connectEmbeddedLocal(${JSON.stringify(options)});
      let source = await readFile('churn-risk.aql', 'utf8');
      if (cut === 'race') source = source.replace('|> RESULT updates', "|> WHERE id = '001Acme'\\n|> RESULT updates");
      const run = await client.startSource(source, {format: 'aql', stopBefore: 'commit'});
      if (cut === 'race') {
        await atEffect.promise;
        const before = await run.status();
        assert.equal(before.status, 'running');
        assert.equal(before.checkpoint, undefined);
        continueEffect.resolve();
      }
      const waiting = await run.wait();
      assert.equal(waiting.status, 'waiting_checkpoint');
      await writeFile(${JSON.stringify(reference)}, JSON.stringify(run.ref));
      armed = true;
      await client.approve(waiting.checkpoint.id);
      if (cut === 'dispatch') await run.wait({signal: AbortSignal.timeout(15000)});
      assert.fail('the process survived the ' + cut + ' COMMIT');
    `], {cwd: project.directory, encoding: 'utf8', timeout: 40000});
    if (child.error) throw child.error;
    assert.equal(child.signal, 'SIGKILL', child.stderr + child.stdout);
    assert.deepEqual(await readFile(data), original, 'the stopped process sent nothing');

    const ref = JSON.parse(await readFile(reference, 'utf8'));
    if (cut === 'race') {
      await raceApprovedMockRecovery(project.directory, options, ref, data);
      return;
    }
    const rename = fs.rename;
    const cwd = process.cwd();
    let sends = 0;
    let restored;
    process.chdir(project.directory);
    try {
      if (cut === 'dispatch') t.mock.timers.enable({apis: ['Date'], now: Date.now() + 80_000});
      fs.rename = async (source, destination) => {
        if (destination === data) sends++;
        return rename(source, destination);
      };
      syncBuiltinESMExports();
      restored = await connectEmbeddedLocal(options);
      const run = await restored.attach(ref);
      const state = await run.wait({signal: AbortSignal.timeout(15000)});
      if (cut === 'dispatch') {
        assert.equal(state.status, 'needs_reconciliation');
        assert.equal(sends, 0);
        assert.deepEqual(await readFile(data), original);
      } else {
        assert.equal(state.status, 'succeeded');
        assert.equal(sends, 2);
        assert.deepEqual((await run.result('updates').all()).map(row => row.id).sort(), ['001Acme', '001Globex']);
      }
    } finally {
      try {await restored?.close();}
      finally {fs.rename = rename; syncBuiltinESMExports(); process.chdir(cwd);}
    }
  });
}

async function raceApprovedMockRecovery(directory: string,
  options: Parameters<typeof connectEmbeddedLocal>[0], ref: RunReference, data: string) {
  const worker = `
    import {once} from 'node:events';
    import fs from 'node:fs/promises';
    import {syncBuiltinESMExports} from 'node:module';
    import {connectEmbeddedLocal} from ${JSON.stringify(new URL('./embedded-local.mjs', import.meta.url).href)};
    const open = once(process, 'message');
    process.send({kind: 'ready'});
    await open;
    const release = once(process, 'message');
    const rename = fs.rename;
    let sends = 0;
    fs.rename = (source, destination) => {
      if (destination === ${JSON.stringify(data)}) sends++;
      return rename(source, destination);
    };
    syncBuiltinESMExports();
    let client;
    try {
      client = await connectEmbeddedLocal(${JSON.stringify(options)});
    } catch (error) {
      const code = error?.primaryFailure?.code ?? error?.code;
      if (code !== 'PublicationStoreBusy') throw error;
      process.send({kind: 'busy', sends});
      await release;
      process.disconnect();
    }
    if (client) {
      try {
        const execution = await client.attach(${JSON.stringify(ref)});
        const state = await execution.wait({signal: AbortSignal.timeout(15000)});
        const rows = await execution.result('updates').all();
        process.send({kind: 'opened', status: state.status, sends, ids: rows.map(row => row.id)});
        await release;
      } finally {
        await client.close();
        process.disconnect();
      }
    }
  `;
  const start = () => {
    const child = spawn(process.execPath, ['--input-type=module', '-e', worker],
      {cwd: directory, stdio: ['ignore', 'inherit', 'inherit', 'ipc'], timeout: 40_000});
    const closed = once(child, 'close');
    const receive = () => Promise.race([
      once(child, 'message').then(([message]) => message),
      closed.then(exit => {throw Error(`Effect startup child exited early: ${exit}`);}),
    ]);
    return {child, closed, receive};
  };
  const recover = async (count: number) => {
    const workers = Array.from({length: count}, start);
    try {
      const ready = await Promise.all(workers.map(({receive}) => receive()));
      assert.deepEqual(ready, workers.map(() => ({kind: 'ready'})));
      assert.equal(new Set(workers.map(({child}) => child.pid)).size, count);
      const receipts = workers.map(({receive}) => receive());
      for (const {child} of workers) child.send('open');
      const completed = await Promise.all(receipts);
      for (const {child} of workers) child.send('release');
      for (const {closed} of workers) assert.deepEqual(await closed, [0, null]);
      return completed;
    } catch (error) {
      for (const {child} of workers) child.kill();
      await Promise.all(workers.map(({closed}) => closed));
      throw error;
    }
  };
  const busy = {kind: 'busy', sends: 0};
  const receipt = {kind: 'opened', status: 'succeeded', sends: 1, ids: ['001Acme']};
  const outcomes = await recover(2);
  assert.deepEqual(outcomes.sort((left, right) =>
    (left as {kind: string}).kind.localeCompare((right as {kind: string}).kind)),
  [busy, receipt]);
  assert.deepEqual(await recover(1), [{...receipt, sends: 0}]);
}

test('ordinary actual Mock Host recovers a saved response after the process stops', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-effect-resume-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const data = join(project.directory, 'mock', 'data.json');
  const replay = join(directory, 'resolution.json');
  const options = {mode: 'local', owner: 'local', installation: {directory: join(project.directory, '.actql')}, profile: 'mock'} as const;
  const child = spawnSync(process.execPath, ['--input-type=module', '-e', `
    import assert from 'node:assert/strict';
    import fs, {readFile, writeFile} from 'node:fs/promises';
    import {syncBuiltinESMExports} from 'node:module';
    import {DatabaseSync} from 'node:sqlite';
    import {connectEmbeddedLocal} from ${JSON.stringify(new URL('./embedded-local.mjs', import.meta.url).href)};

    const releaseSend = Promise.withResolvers();
    const rename = fs.rename;
    fs.rename = async (source, destination) => {
      if (destination === ${JSON.stringify(data)}) await releaseSend.promise;
      return rename(source, destination);
    };
    syncBuiltinESMExports();
    const exec = DatabaseSync.prototype.exec;
    DatabaseSync.prototype.exec = function(sql) {
      const result = exec.call(this, sql);
      if (sql === 'COMMIT' && this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() &&
          this.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_effect_response_meta'").get().n === 1) {
        process.kill(process.pid, 'SIGKILL');
      }
      return result;
    };
    const client = await connectEmbeddedLocal(${JSON.stringify(options)});
    const run = await client.startSource(await readFile('churn-risk.aql', 'utf8'), {format: 'aql', stopBefore: 'commit'});
    const waiting = await run.wait();
    assert.equal(waiting.status, 'waiting_checkpoint');
    const approved = await client.approve(waiting.checkpoint.id);
    assert.equal(approved.results[0].status, 'committed');
    await writeFile(${JSON.stringify(replay)}, JSON.stringify({ref: run.ref, signed: approved.signed}));
    releaseSend.resolve();
    await run.wait({signal: AbortSignal.timeout(15000)});
    assert.fail('process reached a terminal Run instead of stopping after the response COMMIT');
  `], {cwd: project.directory, encoding: 'utf8', timeout: 40000});
  if (child.error) throw child.error;
  assert.equal(child.signal, 'SIGKILL', child.stderr + child.stdout);

  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const counts = () => {
    const database = new DatabaseSync(join(project.directory, '.actql', stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const count = database.prepare('SELECT count(*) AS total FROM actql_records WHERE namespace = ?');
      return ['client_effect_response_meta', 'client_effect_row_receipt', 'public_index']
        .map(namespace => count.get(namespace)?.total);
    } finally {database.close();}
  };
  assert.deepEqual(counts(), [1, 0, 0]);
  const {ref, signed} = JSON.parse(await readFile(replay, 'utf8'));
  const originalJournal = new DatabaseSync(join(project.directory, '.actql', stateDirectory, journalDatabaseFile));
  try {
    // Give the direct scanner the same candidate key as the approved Effect
    // recovery. The retained Checkpoint still owns the dispatch.
    originalJournal.prepare(`INSERT OR IGNORE INTO actql_records (namespace, record_key, revision, body)
      VALUES ('client_model_call_scopes', ?, 0, ?)`).run(ref.runDefinitionCid, Buffer.from('must not open direct Model scope'));
  } finally {originalJournal.close();}
  const now = Date.now;
  const rename = fs.rename;
  let sends = 0;
  let client;
  const cwd = process.cwd();
  process.chdir(project.directory);
  try {
    Date.now = () => now() + 80_000; // The stopped process's original claim had a 60-second lease.
    fs.rename = async (source, destination) => {
      if (destination === data) sends++;
      return rename(source, destination);
    };
    syncBuiltinESMExports();
    client = await connectEmbeddedLocal(options);
    assert.equal((await client.resolveCheckpoints(signed)).results[0].status, 'duplicate');
    const run = await client.attach(ref);
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    assert.equal(sends, 1);
    assert.deepEqual(counts(), [2, 2, 1]);
    assert.deepEqual((await run.result('updates').all()).map(row => row.id).sort(), ['001Acme', '001Globex']);
  } finally {
    try {await client?.close();}
    finally {Date.now = now; fs.rename = rename; syncBuiltinESMExports(); process.chdir(cwd);}
  }
});

test('ordinary actual Mock Host closes a refused publication startup and reopens', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-publication-refusal-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd();
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory: '.actql'}, profile: 'mock'});
  const receipt = '.actql/mock-account/adopted.json';
  const ownership = '.actql/publication';
  let client;
  process.chdir(project.directory);
  try {
    client = await open();
    assertStoreOwnerHeld(ownership);
    await mkdir(receipt);
    try {
      await assert.rejects(client.startSource('SELECT 1 AS id |> RESULT answer;', {format: 'aql'}),
        cause => cause instanceof ClientError && cause.code === 'SubmissionUnknown' &&
          cause.cause instanceof ClientError && cause.cause.code === 'ClientHostFailure');
      assertStoreOwnerHeld(ownership);
      await client.close();
      client = undefined;
      assertStoreOwnerAvailable(ownership);
    } finally { await fs.rmdir(receipt); }
    client = await open();
    const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), [{id: 19}]);
    assert.ok((await readFile(receipt)).length > 0);
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary actual Mock Host closes a refused Effect before dispatch', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-ordinary-mock-effect-refusal-'));
  const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
  const cwd = process.cwd();
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory: '.actql'}, profile: 'mock'});
  let client;
  process.chdir(project.directory);
  try {
    client = await open();
    const source = await readFile('churn-risk.aql', 'utf8');
    const execution = await client.startSource(source, {format: 'aql', stopBefore: 'commit'});
    const {checkpoint} = await execution.wait();
    assert.ok(checkpoint && typeof checkpoint.id === 'string');
    await client.close();
    const data = JSON.parse(await readFile('mock/data.json', 'utf8')) as MockData;
    data.salesforce.Account.rows[0].Churn_Risk__c = 'changed-after-review';
    const changed = canonicalJson(data);
    await writeFile('mock/data.json', changed);
    client = await open();
    assert.equal((await client.approve(checkpoint.id)).results[0].status, 'committed');
    const resumed = await client.attach(execution.ref);
    assert.equal((await resumed.wait({signal: AbortSignal.timeout(15000)})).status, 'failed');
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join('.actql', stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const stored = database.prepare('SELECT body FROM actql_records WHERE namespace = ?');
      assert.deepEqual(stored.all('client_effect_ledger_entries').map(({body}) =>
        JSON.parse(Buffer.from(body as Uint8Array).toString('utf8')).state), ['prepared', 'prepared']);
      assert.equal(stored.all('public_index').length, 0);
    } finally {database.close();}
    assert.equal(await readFile('mock/data.json', 'utf8'), changed);
  } catch (cause) {
    t.diagnostic(JSON.stringify(describeFailure(cause)));
    throw cause;
  } finally {try {await client?.close();} finally {process.chdir(cwd);}}
});

test('ordinary actual Mock Host releases a shared Effect input only after the last holding', async t => {
  const directory = await mkdtemp(join(process.cwd(), '_build', 'actql-shared-effect-retirement-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  for (const [file, body] of Object.entries(multipleTargetMockProjectFiles())) {
    const destination = join(directory, file);
    await mkdir(dirname(destination), {recursive: true});
    await writeFile(destination, body);
  }
  const installation = join(directory, '.actql');
  const path = join(installation, 'state', 'client.sqlite3');
  const cwd = process.cwd();
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory: installation}, profile: 'mock'});
  let client, material: string | undefined, sharedRelease: ReturnType<typeof observeEffectInputRetirement> | undefined;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
    const result = exec.call(this, sql);
    if (sql === 'COMMIT' && material !== undefined && sharedRelease === undefined &&
        this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get()) {
      const holdings = this.prepare(`SELECT revision FROM actql_records
        WHERE namespace = 'effect_source_custody' AND length(record_key) = 71 ORDER BY revision`).all();
      const revisions = holdings.map(row => row.revision);
      if (revisions.filter(revision => revision === 1).length === 1) {
        assert.deepEqual(revisions, [0, 1], 'the other holding is still pending after the first retirement');
        assert.ok(this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'effect_source_custody' AND record_key = ?")
          .get(material + '/shared'), 'the share marker still exists after the first retirement');
        sharedRelease = observeEffectInputRetirement(installation, material);
      }
    }
    return result;
  });
  process.chdir(directory);
  try {
    client = await open();
    const program = await readFile('multiple-targets.program.json', 'utf8');
    const original = await client.startSource(program, {format: 'json', stopBefore: 'commit'});
    assert.equal((await original.wait()).status, 'waiting_checkpoint');
    await client.close();
    client = undefined;

    const database = new DatabaseSync(path, {readOnly: true});
    let originalMaterial: string;
    try {
      const rows = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'effect_source_custody'").all();
      const holdings = rows.filter(({record_key}) => String(record_key).length === 71);
      assert.deepEqual(holdings.map(({revision}) => revision), [0, 0]);
      const markers = rows.filter(({record_key}) => String(record_key).endsWith('/shared'));
      assert.equal(markers.length, 1);
      originalMaterial = Buffer.from(markers[0]!.body as Uint8Array).toString('utf8');
      assert.ok(holdings.some(({record_key}) => record_key === originalMaterial));
    } finally {database.close();}
    const before = observeEffectInputRetirement(installation, originalMaterial);
    assert.equal(before.state, 'sealed');
    assert.ok(before.reservation && before.generationPresent && before.allocationPresent);
    material = originalMaterial;

    client = await open();
    const retained = await client.attach(original.ref);
    assert.equal((await retained.cancel()).kind, 'accepted');
    assert.equal((await retained.status()).status, 'cancelled');
    await client.close();
    client = undefined;
    assert.ok(sharedRelease, 'the first holding was committed separately before reclaiming the shared file');
    assert.equal(sharedRelease.state, 'sealed');
    assert.equal(sharedRelease.generationPresent, true);
    assert.equal(sharedRelease.allocationPresent, true);
    assert.deepEqual(sharedRelease.reservation, before.reservation);
    assert.deepEqual(sharedRelease.capacity, before.capacity);
    const after = observeEffectInputRetirement(installation, material, 'retired');
    assert.equal(after.state, 'reclaimed');
    assert.equal(after.generationPresent, false);
    assert.equal(after.allocationPresent, false);
    assert.equal(after.reservation, null);
    assertRetiredEffectInputCapacity(before, after);
    const retired = new DatabaseSync(path, {readOnly: true});
    try {
      assert.equal(retired.prepare("SELECT COUNT(*) AS n FROM actql_records WHERE namespace = 'effect_source_custody'")
        .get()?.n, 0, 'both holdings and the share marker are removed');
    } finally {retired.close();}
    t.diagnostic(`Shared reservation: ${before.reservation.bytes} B / ${before.reservation.objects} at release one, 0 / 0 at release two`);
  } finally {
    try {await client?.close();} finally {process.chdir(cwd);}
  }
});
