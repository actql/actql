import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {access, mkdir, mkdtemp, readFile, rm, stat, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {inspect} from 'node:util';
import {connectEmbeddedLocal} from './embedded-local.mjs';
import {observeConfiguredSourceJournal} from './fixtures/configured-source-journal.fixture.mjs';
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';

// Real source-checkout SDK/Host/Common/Store/SQLite and normal native module.
// The explicit Account below is a test operator's admitted configuration, not
// product Mock initialization or permission supplied by a Source service.
const accountConfiguration = JSON.stringify({version: 'actql-execution-account-config/0.1',
  account_id: 'actual-local-files-test', entries: [{entry_id: 'explicit-test-operator',
    outcome: 'allow', principal: {all: true}, connection: {all: true},
    resource: {all: true}, operation: {all: true}, exclusions: []}]});
const root = fileURLToPath(new URL('../../', import.meta.url));

test('ordinary Project Local files use one actual managed Run and preserve independent Host close/reopen', async t => {
  const directory = await mkdtemp(join(root, '_build', 'ordinary-project-files-host-'));
  const data = join(directory, 'data'); await mkdir(join(data, 'nested'), {recursive: true});
  await writeFile(join(data, 'one.txt'), 'exact one\n');
  await writeFile(join(data, 'nested/two.txt'), 'exact two\n');
  await writeFile(join(directory, 'actql.config.json'), JSON.stringify({version: 'actql-config/0.1',
    connectors: 'connectors.json'}));
  const connections = JSON.stringify({version: 'actql-connectors/0.1',
    connections: {local: {connector: 'local', root: './data', tables: {}}}});
  await writeFile(join(directory, 'connectors.json'), connections);
  const input = await stat(join(data, 'one.txt'), {bigint: true});
  const cwd = process.cwd(); let first, second, active, primary;
  const options = name => ({mode: 'local', owner: 'local', installation: {
    directory: join(directory, name), authorization: {accountConfiguration}}});
  const step = async (name, operation) => {
    active = name; const result = await operation();
    t.diagnostic(JSON.stringify({step: name, status: 'passed'})); return result;
  };
  const listing = 'SELECT path, size, modified_time, size_bytes, modified_at FROM LIST_FILES(local)';
  t.diagnostic(JSON.stringify({directory})); process.chdir(directory);
  try {
    first = await step('connect ordinary Project Local Source Host', () => connectEmbeddedLocal(options('first')));
    assert.deepEqual(await step('Source Host source-free SELECT', () => first.sql('SELECT 1 AS id').all()), [{id: 1}]);
    const rows = await step('actual Local LIST_FILES on the original managed Run', () => first.sql(listing).all());
    assert.deepEqual(rows.map(row => row.path).sort(), ['nested/two.txt', 'one.txt']);
    const one = rows.find(row => row.path === 'one.txt');
    assert.equal(String(one.size), String(input.size));
    assert.equal(one.size_bytes, Number(input.size));
    assert.equal(typeof one.modified_time, 'string');
    assert.equal(one.modified_time, one.modified_at);
    const full = await step('retain all nine listing fields in a Named Result', () =>
      first.sql('SELECT * FROM LIST_FILES(local)'));
    const fullRows = await step('read the full typed listing Result', () => full.all());
    assert.equal(fullRows.length, 2);
    const description = await step('describe the complete native listing schema', () => full.describe());
    const columns = Object.fromEntries(description.columns.map(column => [column.name, column.contract]));
    assert.equal(description.columns.length, 9);
    assert.deepEqual(columns.size, {type: 'int64', nullable: false});
    assert.deepEqual(columns.modified_time, {type: 'timestamp', nullable: false});
    for (const row of fullRows) assert.deepEqual(Object.keys(row).sort(),
      ['resource', 'version', 'name', 'path', 'media_type', 'size_bytes', 'modified_at',
        'size', 'modified_time'].sort());
    const saved = structuredClone(full.ref);
    const savedState = await full.execution.status();
    assert.equal(savedState.status, 'succeeded');
    const empty = await step('typed empty listing selection', () => first.sql(
      'SELECT * FROM LIST_FILES(local, paths => ARRAY<STRING>[])'));
    assert.deepEqual(await empty.all(), []);
    assert.deepEqual((await empty.describe()).columns, description.columns);
    // The retained exact connection acquisition participates in Host reuse.
    // Changing only original bytes must not silently return the old service.
    await writeFile(join(directory, 'connectors.json'), connections + '\n');
    await step('changed original connection cannot reuse live Host', () =>
      assert.rejects(connectEmbeddedLocal(options('first')), /InstalledHostConfigurationMismatch/u));
    second = await step('connect independent Host on the new declaration acquisition', () => connectEmbeddedLocal(options('second')));
    await step('close original Source Host', () => first.close()); first = undefined;
    assert.deepEqual((await step('other Host remains usable', () => second.sql(listing).all())).map(row => row.path).sort(),
      ['nested/two.txt', 'one.txt']);
    first = await step('reopen original Host with current connection bytes', () => connectEmbeddedLocal(options('first')));
    const restored = await step('attach the same saved listing Run after Host reopen', () => first.attach(saved.run));
    const restoredState = await restored.status();
    assert.equal(restoredState.status, 'succeeded');
    assert.equal(restoredState.run_id, savedState.run_id);
    assert.deepEqual(await step('restore all nine typed listing Result fields', () =>
      restored.result(saved.resultName).all()), fullRows);
    assert.deepEqual((await restored.result(saved.resultName).describe()).columns, description.columns);
    assert.deepEqual(await step('reopened Source Host source-free SELECT', () => first.sql('SELECT 2 AS id').all()), [{id: 2}]);
    assert.deepEqual((await step('reopened Local Source original read', () => first.sql(listing).all())).map(row => row.path).sort(),
      ['nested/two.txt', 'one.txt']);
    assert.equal(await readFile(join(data, 'one.txt'), 'utf8'), 'exact one\n');
    const after = await stat(join(data, 'one.txt'), {bigint: true});
    assert.deepEqual([after.dev, after.ino, after.size, after.mtimeNs], [input.dev, input.ino, input.size, input.mtimeNs]);
    for (const name of ['first', 'second']) {
      await assert.rejects(access(join(directory, name, 'mock-account')), {code: 'ENOENT'});
    }
  } catch (cause) {
    primary = cause; t.diagnostic(JSON.stringify({firstFailedStep: active, code: cause.code,
      message: cause.message, stack: cause.stack, cause: inspect(cause.cause, {depth: 6})}));
  } finally {
    for (const client of [first, second]) try {await client?.close();}
    catch (cause) {primary = primary === undefined ? cause : new AggregateError([primary, cause],
      'Original Local Source and Host cleanup failed');
      t.diagnostic(JSON.stringify({cleanup: cause.code, message: cause.message,
        pending: cause.cleanupHandle?.status?.(), cause: inspect(cause, {depth: 4})}));}
    process.chdir(cwd);
  }
  if (primary !== undefined) throw primary;
  for (const name of ['first', 'second']) {
    await assert.rejects(access(join(directory, name, 'publication/owner/owner.json')), {code: 'ENOENT'});
  }
});


const projectListing = 'SELECT path FROM LIST_FILES(local)';
const projectJoin = 'SELECT f.path AS path, f.size_bytes AS size_bytes FROM LIST_FILES(local) AS f ' +
  "JOIN (SELECT 'one.txt' AS path) AS selected ON f.path = selected.path " +
  '|> RESULT answer';
const sourceFile = 'one.txt';
const sourceBytes = 'saved Project source\n';
const contentCid = bytes => 'sha256:' + createHash('sha256').update(bytes).digest('hex');

async function configuredProject(t) {
  const directory = await mkdtemp(join(root, '_build', 'ordinary-project-source-journal-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  await mkdir(join(directory, 'data'));
  await writeFile(join(directory, 'data', sourceFile), sourceBytes);
  await writeFile(join(directory, 'actql.config.json'), JSON.stringify({version: 'actql-config/0.1',
    connectors: 'connectors.json'}));
  await writeFile(join(directory, 'connectors.json'), JSON.stringify({version: 'actql-connectors/0.1',
    connections: {local: {connector: 'local', root: './data', tables: {}}}}));
  return directory;
}

async function assertPublishedProjectRun(path, host, resultName, expectedBytes) {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    assert.equal(database.prepare('PRAGMA application_id').get().application_id, localSqliteCombinedFormat.applicationId);
    const count = database.prepare('SELECT COUNT(*) AS total FROM actql_records WHERE namespace = ?');
    assert.equal(count.get('client_submitted_intents').total, 1);
    assert.equal(count.get('client_runs').total, 1);
    assert.equal(database.prepare("SELECT COUNT(*) AS total FROM actql_records WHERE namespace = 'committed_result' " +
      "AND json_extract(CAST(body AS TEXT), '$[2]') = ?").get(resultName).total, 1);
    assert.ok(database.prepare("SELECT 1 FROM actql_records WHERE namespace = 'delivery_record_head' " +
      "AND revision = 1 LIMIT 1").get(), 'the Journal has a terminal delivery record');
    if (expectedBytes !== undefined) {
      const record = database.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'captured_content'").get();
      assert.ok(record);
      const [, holding, wire, phase] = JSON.parse(Buffer.from(record.body).toString('utf8'));
      assert.equal(holding, record.record_key);
      assert.equal(phase, 'sealed');
      assert.equal(JSON.parse(wire).metadata.content_cid, contentCid(expectedBytes));
      const {resultsDirectory} = localSqlitePublicationFormat.storeLocation;
      const payload = join(host, resultsDirectory, 'captured-content-' + holding.slice('sha256:'.length));
      assert.deepEqual(await readFile(payload), Buffer.from(expectedBytes));
    }
  } finally {
    database.close();
  }
}

for (const variant of [
  {name: 'JOIN', text: projectJoin, resultName: 'answer'},
  {name: 'CSV', text: projectListing + " |> SERIALIZE FORMAT CSV ORDER BY path " +
    String.raw`OPTIONS (name = 'listing.csv', header = TRUE, null_marker = r'\N', line_ending = 'CRLF', max_rows = 3, max_bytes = 256) |> RESULT file`,
    resultName: 'file', expectedBytes: 'path\r\n"one.txt"\r\n', expectedName: 'listing.csv'},
  {name: 'JSONL', text: projectListing + " |> SERIALIZE FORMAT JSONL ORDER BY path " +
    "OPTIONS (name = 'listing.jsonl', max_rows = 3, max_bytes = 256) |> RESULT file",
    resultName: 'file', expectedBytes: '{"path":"one.txt"}\n', expectedName: 'listing.jsonl'},
]) test(`ordinary Project Source ${variant.name} uses the combined Journal through cold attach`, async t => {
  const directory = await configuredProject(t), host = join(directory, 'host');
  const assertJournal = observeConfiguredSourceJournal(t);
  const diagnostics = [];
  const options = {mode: 'local', owner: 'local', installation: {
    directory: host, authorization: {accountConfiguration, observe(event, facts) {
      if (event.endsWith('_failed') && diagnostics.length < 8) diagnostics.push([event, facts]);
    }}}};
  const cwd = process.cwd();
  let client;
  process.chdir(directory);
  try {
    client = await connectEmbeddedLocal(options);
    const check = await client.check(variant.text, {kind: 'text', scope: 'bound_input', format: 'sql'});
    assert.equal(check.outcome, 'completed');
    assert.equal(check.report.verdict, 'verified', JSON.stringify(check.report.reasons));
    const submissionRef = client.newSubmission();
    const run = await client.startSource(variant.text, {format: 'sql', submissionRef});
    const state = await run.wait({signal: AbortSignal.timeout(15_000)});
    assert.equal(state.status, 'succeeded', inspect({state, diagnostics}, {depth: 7}));
    const rows = await run.result(variant.resultName).all();
    assert.equal(rows.length, 1);
    if (variant.expectedBytes === undefined) {
      assert.equal(rows[0].path, sourceFile);
      assert.equal(rows[0].size_bytes, Buffer.byteLength(sourceBytes));
    } else {
      assert.equal(rows[0].name, variant.expectedName);
      assert.equal(rows[0].row_count, 1);
      assert.equal(rows[0].size_bytes, Buffer.byteLength(variant.expectedBytes));
      assert.equal(rows[0].content.metadata.content_cid, contentCid(variant.expectedBytes));
    }
    const original = await client.lookupSubmission(submissionRef);
    assert.equal(original.kind, 'ready');
    await client.close(); client = undefined;
    client = await connectEmbeddedLocal(options);
    const saved = await client.attach(run.ref);
    const savedState = await saved.status();
    assert.equal(savedState.status, 'succeeded');
    assert.equal(savedState.run_id, state.run_id);
    assert.deepEqual(await client.lookupSubmission(submissionRef), original);
    const result = saved.result(variant.resultName), reader = result.rows(), restored = [];
    for await (const row of reader) restored.push(row);
    assert.deepEqual(restored, rows);
    const delivered = await result.deliveryAttempt(reader.attemptId);
    assert.equal(delivered.kind, 'found');
    assert.equal(delivered.record?.state, 'succeeded');
    assert.equal(await readFile(join(directory, 'data', sourceFile), 'utf8'), sourceBytes);
    await client.close(); client = undefined;
    await assertPublishedProjectRun(assertJournal(host), host, variant.resultName, variant.expectedBytes);
  } finally {
    try {await client?.close();}
    finally {process.chdir(cwd);}
  }
});


test('ordinary Project Source rejects an explicit Source profile before opening it', async t => {
  const directory = await configuredProject(t), host = join(directory, 'host');
  const database = join(directory, 'alternate.duckdb'), sourceProfilePath = join(directory, 'source-profile.json');
  await writeFile(sourceProfilePath, JSON.stringify({
    version: 'actql-installed-duckdb-source/0.1', database, schema: 'main', table: 'records',
    sourceRef: 'connector://crm/main/r#v',
    checkEnvironmentWire: (await readFile(new URL('./fixtures/query-amount-environment.json', import.meta.url), 'utf8')).trimEnd(),
    accountConfigurationWire: accountConfiguration,
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
  }));
  const cwd = process.cwd();
  process.chdir(directory);
  try {
    await assert.rejects(async () => {
      const unexpected = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {
        directory: host, sourceProfilePath, authorization: {accountConfiguration}}});
      await unexpected.close();
    }, {code: 'InstalledProjectSourceCompositionUnavailable'});
    await assert.rejects(access(database), {code: 'ENOENT'});
  } finally {
    process.chdir(cwd);
  }
});
