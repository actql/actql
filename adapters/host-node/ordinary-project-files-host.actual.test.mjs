import assert from 'node:assert/strict';
import test from 'node:test';
import {access, mkdir, mkdtemp, readFile, rename, stat, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {inspect} from 'node:util';
import {connectEmbeddedLocal} from './embedded-local.mjs';
import {localFilesLookupExecutionPolicy, localResourceLookupExecutionPolicy, selectInstalledLocalMaterializationEnvironment}
  from './installed-host-policy.mjs';
import {LOCAL_FILES_DEFAULT_LIMITS} from '../connectors/local/host/installed-project-files.mjs';
import {assertStoreOwnerAvailable} from '../store-local/fixtures/publication-owner-lock.fixture.mjs';
import {configuration as configureModel, program as modelProgram} from '../../scripts/fixtures/installed-infer-fixture.mjs';
import {assertNoLegacyModelDatabases} from '../../scripts/fixtures/model-resource-cut.fixture.mjs';

// Real source-checkout SDK/Host/Common/Store/SQLite and normal native module.
// The explicit Account below is a test operator's admitted configuration, not
// product Mock initialization or permission supplied by a Source service.
const accountConfiguration = operation => JSON.stringify({version: 'actql-execution-account-config/0.1',
  account_id: 'actual-local-files-test', entries: [{entry_id: 'explicit-test-operator',
    outcome: 'allow', principal: {all: true}, connection: {all: true},
    resource: {all: true}, operation, exclusions: []}]});
const root = fileURLToPath(new URL('../../', import.meta.url));

test('ordinary Project Local files use one actual managed Run and preserve independent Host close/reopen', async t => {
  const directory = await mkdtemp(join(root, '_build', 'ordinary-project-files-host-'));
  const data = join(directory, 'data'); await mkdir(join(data, 'nested'), {recursive: true});
  const other = join(directory, 'other'); await mkdir(other);
  await writeFile(join(data, 'one.txt'), 'exact one\n');
  await writeFile(join(data, 'nested/two.txt'), 'exact two\n');
  await writeFile(join(other, 'right.txt'), 'right\n');
  await writeFile(join(directory, 'actql.config.json'), JSON.stringify({version: 'actql-config/0.1',
    connectors: 'connectors.json'}));
  const connections = JSON.stringify({version: 'actql-connectors/0.1',
    connections: {local: {connector: 'local', root: './data', tables: {}},
      other: {connector: 'local', root: './other', tables: {}}}});
  await writeFile(join(directory, 'connectors.json'), connections);
  const input = await stat(join(data, 'one.txt'), {bigint: true});
  const cwd = process.cwd(); let first, second, withModel, active, primary, joinedRun;
  const options = (name, operation = {any_of: ['read', 'write']}) => ({mode: 'local', owner: 'local', installation: {
    directory: join(directory, name), authorization: {accountConfiguration: accountConfiguration(operation)}}});
  const step = async (name, operation) => {
    active = name; const result = await operation();
    t.diagnostic(JSON.stringify({step: name, status: 'passed'})); return result;
  };
  const listing = 'SELECT path, size, modified_time, size_bytes, modified_at FROM LIST_FILES(local)';
  const joinListing = "SELECT a.path AS left_path, b.path AS right_path FROM LIST_FILES(local) AS a " +
    "JOIN LIST_FILES(other) AS b ON a.media_type = b.media_type WHERE a.path = 'one.txt'";
  const expectedJoinRows = [{left_path: 'one.txt', right_path: 'right.txt'}];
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
    const joined = await step('join distinct managed project Sources', () => first.sql(joinListing));
    assert.deepEqual(await joined.all(), expectedJoinRows);
    const savedJoin = structuredClone(joined.ref);
    joinedRun = savedJoin.run;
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
    const cancellation = await step('the owner cancels without an Account cancel grant', () => full.execution.cancel());
    assert.equal(cancellation.kind, 'already_satisfied');
    assert.equal(cancellation.cancellation.kind, 'already_terminal');
    const empty = await step('typed empty listing selection', () => first.sql(
      'SELECT * FROM LIST_FILES(local, paths => ARRAY<STRING>[])'));
    assert.deepEqual(await empty.all(), []);
    assert.deepEqual((await empty.describe()).columns, description.columns);
    // The retained exact connection acquisition participates in Host reuse.
    // Changing only original bytes must not silently return the old service.
    await writeFile(join(directory, 'connectors.json'), connections + '\n');
    await step('changed original connection cannot reuse live Host', () =>
      assert.rejects(connectEmbeddedLocal(options('first')), /InstalledHostConfigurationMismatch/u));
    second = await step('connect independent Host with the installed project Account', () => connectEmbeddedLocal({
      mode: 'local', owner: 'local', installation: {directory: join(directory, 'second')},
    }));
    const modelOptions = options('with-model', {all: true});
    const runtime = await import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
    const hostLookupExecutionPolicy = localResourceLookupExecutionPolicy(runtime, runtime.clientLocalResourcePolicyOriginal(),
      localFilesLookupExecutionPolicy([LOCAL_FILES_DEFAULT_LIMITS]));
    const environmentSource = await readFile(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8');
    const environment = selectInstalledLocalMaterializationEnvironment(runtime, environmentSource.trimEnd(),
      undefined, hostLookupExecutionPolicy);
    const {installation: modelInstallation} = configureModel(JSON.parse(environment));
    withModel = await step('open the same Project with an explicit Model installation', () =>
      connectEmbeddedLocal({...modelOptions, installation: {
        ...modelOptions.installation, hostLookupExecutionPolicy, modelInstallation}}));
    assert.deepEqual((await step('read the Project Source with a Model installation', () =>
      withModel.sql(listing).all())).map(row => row.path).sort(), ['nested/two.txt', 'one.txt']);
    const modelCheck = await step('check the installed Model through the same Project', () =>
      withModel.check(modelProgram, {kind: 'program', scope: 'bound_input'}));
    assert.equal(modelCheck.outcome, 'completed');
    assert.equal(modelCheck.report.verdict, 'verified', inspect(modelCheck.report, {depth: 5}));
    await step('close original Source Host', () => first.close()); first = undefined;
    await rename(join(other, 'right.txt'), join(directory, 'retired-right.txt'));
    assert.deepEqual((await step('other Host remains usable', () => second.sql(listing).all())).map(row => row.path).sort(),
      ['nested/two.txt', 'one.txt']);
    first = await step('reopen original Host with current connection bytes', () => connectEmbeddedLocal(options('first')));
    const foreignScope = {...saved.run, authorityScopeCid: `sha256:${'0'.repeat(64)}`};
    await step('refuse the saved Run with a different Scope', () =>
      assert.rejects(first.attach(foreignScope), {code: 'ClientConnectionDenied'}));
    const restored = await step('attach the same saved listing Run after Host reopen', () => first.attach(saved.run));
    const restoredState = await restored.status();
    assert.equal(restoredState.status, 'succeeded');
    assert.equal(restoredState.run_id, savedState.run_id);
    assert.deepEqual(await step('find the same terminal cancellation after Host reopen',
      () => restored.lookupCancellation(cancellation.cancellation.cancelRef)),
    {kind: 'found', cancellation: cancellation.cancellation});
    assert.deepEqual(await step('restore all nine typed listing Result fields', () =>
      restored.result(saved.resultName).all()), fullRows);
    assert.deepEqual((await restored.result(saved.resultName).describe()).columns, description.columns);
    assert.deepEqual(await step('a fresh JOIN sees the changed right Source', () =>
      first.sql(joinListing).all()), []);
    const restoredJoin = await step('attach the original two-Source JOIN after Host reopen', () =>
      first.attach(savedJoin.run));
    assert.deepEqual(restoredJoin.ref, savedJoin.run);
    assert.deepEqual(await step('read the saved JOIN with its right Source row gone', () =>
      restoredJoin.result(savedJoin.resultName).all()), expectedJoinRows);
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
    for (const client of [first, second, withModel]) try {await client?.close();}
    catch (cause) {primary = primary === undefined ? cause : new AggregateError([primary, cause],
      'Original Local Source and Host cleanup failed');
      t.diagnostic(JSON.stringify({cleanup: cause.code, message: cause.message,
        pending: cause.cleanupHandle?.status?.(), cause: inspect(cause, {depth: 4})}));}
    process.chdir(cwd);
  }
  if (primary !== undefined) throw primary;
  for (const name of ['first', 'second']) {
    const state = join(directory, name);
    const path = join(state, 'state', 'client.sqlite3');
    await access(path);
    const journal = new DatabaseSync(path, {readOnly: true});
    try {
      const acquisitions = journal.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records " +
        "WHERE namespace = 'client_source_acquisition_originals'").all();
      assert.ok(acquisitions.length > 0);
      if (name === 'first') {
        const joined = acquisitions.find(({wire}) => JSON.parse(wire).run_definition_cid === joinedRun.runDefinitionCid);
        assert.ok(joined);
        const original = JSON.parse(joined.wire);
        assert.equal(original.authority_scope_cid, joinedRun.authorityScopeCid);
        assert.deepEqual(original.acquisitions.map(entry => entry.coordinates[2]), [0, 1]);
        const bindings = original.acquisitions.map(entry => entry.installation_binding.binding_cid);
        for (const binding of bindings) assert.match(binding, /^sha256:[0-9a-f]{64}$/u);
        assert.equal(new Set(bindings).size, 2);
        assert.equal(joined.wire.includes(directory), false);
      }
    } finally {
      journal.close();
    }
    await assertNoLegacyModelDatabases(state);
    assertStoreOwnerAvailable(join(directory, name, 'publication'));
  }
});
