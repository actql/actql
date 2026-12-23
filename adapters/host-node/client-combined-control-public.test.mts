import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {access, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {basename, join} from 'node:path';
import {tmpdir} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {promisify} from 'node:util';
import {fileURLToPath} from 'node:url';
import type {Client, Execution, RunReference} from '../../packages/sdk/index.mjs';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import {checkRetainedValues, checkRetainedValuesFailure, retainedStructValuesFixture, retainedTextValuesProgram,
  retainedValuesProgram, retainedValuesResultNames}
  from './fixtures/retained-values-program.mjs';
import {prepareSourceNodeClient} from './fixtures/source-node-client.mjs';
import {adoptNativeDuckDbQueryFixture, adoptNativeDuckDbSources} from '../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

const connection = {mode: 'remote', owner: 'remote', runners: [], consentRefs: []};
const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
const packageDirectory = fileURLToPath(new URL('../../packages/local-node/', import.meta.url));
const {connect: connectLocal} = await prepareSourceNodeClient();
const {connect, ClientError} = await import('../../packages/sdk/index.mjs');
const {openInstalledRemoteHttpHost} = await import('../../packages/local-node/http-host.mjs');
const sitePrincipal = 'operator';
const siteConnection = 'cli';
const execFileAsync = promisify(execFile);

function controlScratch(t: TestContext) {
  return createOwnedScratch({parent: tmpdir(), prefix: 'combined-public-control-', label: t.name});
}

async function installed(t: TestContext, mode: 'local' | 'remote', original?: {
  scratch: Awaited<ReturnType<typeof controlScratch>>; accountFile: string; realization: string;
  observe?: Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['observe'];
}) {
  const scratch = original?.scratch ?? await controlScratch(t);
  const directory = join(scratch.path, 'host');
  const accountFile = original?.accountFile ?? await adoptValuesHost(directory,
    {resultNames: ['answer'], cancellation: true});
  if (mode === 'local') {
    const observe = original?.observe;
    const client = await connectLocal({mode, owner: mode, installation: {
      directory, ...(observe === undefined ? {} : {authorization: {observe}}),
    }});
    t.after(() => client.close());
    return {client, directory, passed: () => scratch.passed()};
  }
  const certificates = await fixtureCertificates(scratch.path);
  const trust = getCACertificates('default');
  setDefaultCACertificates([...trust, certificates.ca.toString('utf8')]);
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  let client: Client | undefined;
  t.after(async () => {
    try {
      await client?.close();
    } finally {
      if (server) {
        server.closeAllConnections();
        await new Promise<void>(resolve => server!.close(() => resolve()));
      }
      try {await host?.close();} finally {setDefaultCACertificates(trust);}
    }
  });
  const account = await readFile(accountFile);
  host = await openInstalledRemoteHttpHost({directory,
    authorization: {principal: sitePrincipal, connection: siteConnection,
      realization: original?.realization ?? 'source-free-values',
      currentAccount: principal => principal === sitePrincipal ? account : undefined,
      observe: original?.observe},
    authenticate: header => {
      if (header === 'Bearer combined-control') return sitePrincipal;
      if (header === 'Bearer another-control-principal') return 'another-control-principal';
      return undefined;
    }});
  server = createServer({key: certificates.key, cert: certificates.cert}, host.handler);
  await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  assert.ok(address !== null && typeof address === 'object');
  const endpoint = `https://127.0.0.1:${address.port}/`;
  client = await connect({mode, endpoint, token: 'combined-control'});
  return {client, directory, endpoint, passed: () => scratch.passed()};
}

async function requireCombined(directory: string) {
  await access(join(directory, 'state/client.sqlite3'));
  await assert.rejects(access(join(directory, 'requests/client-requests.sqlite3')), {code: 'ENOENT'});
}

async function stoppedRun(run: Execution) {
  const signal = AbortSignal.timeout(10_000);
  assert.equal((await run.wait({signal})).status, 'succeeded');
  for (;;) {
    const state = await run.status({signal});
    if (state.control?.physical_stop === 'confirmed') return state;
    await delay(10, undefined, {signal});
  }
}

const orderedText = 'x'.repeat(1024) + '😀';
const textExportRows = [{id: 1, s: 'a'.repeat(1024) + '😀'}, {id: 2, s: null}];
const textOrderRows = [{id: 1, s: `${orderedText}b`}, {id: 2, s: `${orderedText}a`}];
const snapshotRows = [{id: 1, note: `${'é'.repeat(257)}e\u0301\r\n😀`}, {id: 2, note: null}];
const scalarRows = [{id: 3}, {id: 1}, {id: 2}];
for (const {name, input, rows, maxNestedValueBytes} of [
  {name: 'recursive Result schema', ...retainedStructValuesFixture(), maxNestedValueBytes: 4096},
  {name: 'scalar Values', input: JSON.parse(retainedValuesProgram(scalarRows, 'true')), rows: scalarRows},
  {name: 'Unicode and NULL',
    input: retainedTextValuesProgram(textExportRows, {id: 'retained-row-file-progress'}), rows: textExportRows},
  {name: 'ordered Unicode',
    input: retainedTextValuesProgram(textOrderRows, {id: 'retained-result-order-progress', orderBy: {s: 'asc'}}),
    rows: [...textOrderRows].reverse()},
  {name: 'Captured Run with decomposed Unicode and CRLF',
    input: retainedTextValuesProgram(snapshotRows, {
      id: 'retained-captured-run-progress', field: 'note', orderBy: {id: 'desc'},
    }), rows: [...snapshotRows].reverse()},
  {name: 'publication validation',
    input: retainedTextValuesProgram(snapshotRows, {
      id: 'retained-publication-validation-progress', field: 'note', orderBy: {id: 'desc'},
    }), rows: [...snapshotRows].reverse()},
]) {
  test(`adopted Local ${name} preserves three Named Results across independent Host opens`, async t => {
    const scratch = await controlScratch(t);
    const directory = join(scratch.path, 'host');
    await adoptValuesHost(directory, {resultNames: [...retainedValuesResultNames].sort(), maxNestedValueBytes});
    await requireCombined(directory);
    await checkRetainedValues(() => connectLocal({mode: 'local', owner: 'local', installation: {directory}}), input, rows);
    scratch.passed();
  });
}

test('adopted Local preserves the failed scalar filter Run without publishing or retrying a task', async t => {
  const scratch = await controlScratch(t);
  const directory = join(scratch.path, 'host');
  await adoptValuesHost(directory, {resultNames: [...retainedValuesResultNames].sort()});
  await requireCombined(directory);
  const input = JSON.parse(retainedValuesProgram(scalarRows, '1 / (id - id) > 0'));
  await checkRetainedValuesFailure(
    () => connectLocal({mode: 'local', owner: 'local', installation: {directory}}), input);
  scratch.passed();
});

for (const sourceFreeMaxWork of [102, 103]) {
  test(`adopted Local preserves the scalar chain outcome at work limit ${sourceFreeMaxWork}`, async t => {
    const scratch = await controlScratch(t);
    const directory = join(scratch.path, 'host');
    await adoptValuesHost(directory, {resultNames: [...retainedValuesResultNames].sort()});
    await requireCombined(directory);
    const input = JSON.parse(retainedValuesProgram(scalarRows, 'true'));
    const open = () => connectLocal({mode: 'local', owner: 'local', installation: {directory, sourceFreeMaxWork}});
    if (sourceFreeMaxWork === 102) {
      await checkRetainedValuesFailure(open, input, 'sequence.input_limit');
    } else {
      await checkRetainedValues(open, input, scalarRows);
    }
    scratch.passed();
  });
}

const digits = Array.from({length: 10}, (_, value) => `SELECT ${value} AS n`).join(' UNION ALL ');
const crossJoin = 'FROM d a CROSS JOIN d b CROSS JOIN d c CROSS JOIN d e CROSS JOIN d f';
const joinedId = 'a.n+10*b.n+100*c.n+1000*e.n+10000*f.n';
const inputs = `${crossJoin} WHERE ${joinedId}<99999`;
const cancellationCases = [
  {operation: 'join', format: 'sql',
    source: `WITH d AS (${digits}) SELECT ${joinedId} AS id ${inputs}`},
  {operation: 'aggregate', format: 'sql',
    source: `WITH d AS (${digits}) SELECT COUNT(*) AS n ${inputs}`},
] as const;

for (const mode of ['local', 'remote'] as const) {
  for (const {operation, format, source} of cancellationCases) {
    test(`${mode}: cancellation stops Local ${operation} without publishing a Result`, async t => {
      const scratch = await controlScratch(t);
      const accountFile = await adoptValuesHost(join(scratch.path, 'host'), {
        configuredHttps: mode === 'remote', cancellation: true, resultNames: ['main'],
      });
      const started = Promise.withResolvers<RunReference>();
      const fixture = await installed(t, mode, {
        scratch, accountFile, realization: 'source-free-values',
        observe(name, detail) {if (name === 'physical_start_reserved') started.resolve(detail.ref);},
      });
      const signal = AbortSignal.timeout(15_000);
      const submissionRef = fixture.client.newSubmission({nonce: `local-compute-cancel-${operation}`});
      const submission = fixture.client.startSource(source, {format, submissionRef, signal});
      const ref = await Promise.race([started.promise,
        submission.then(() => assert.fail('Run settled before its physical start was observed'))]);
      const run = await fixture.client.attach(ref, {signal});
      const pending = await run.status({signal});
      assert.equal(pending.status, 'running', JSON.stringify(pending));
      assert.equal(pending.control?.physical_stop, 'unknown');
      assert.equal(pending.result_available, false);
      assert.equal((await run.cancel({signal})).kind, 'accepted');
      assert.deepEqual((await submission).ref, ref);
      const done = await run.wait({signal});
      assert.equal(done.status, 'cancelled');
      assert.equal(done.control?.physical_stop, 'confirmed');
      assert.equal(done.result_available, false);

      const replay = await fixture.client.startSource(source, {format, submissionRef, signal});
      assert.deepEqual(replay.ref, ref);
      assert.equal((await replay.status({signal})).status, 'cancelled');
      await assert.rejects(replay.result('main').all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
      fixture.passed();
    });
  }

  test(`${mode}: cancellation stops Local Events without publishing a Result`, async t => {
    const scratch = await controlScratch(t);
    const directory = join(scratch.path, 'host');
    const database = join(scratch.path, 'events.duckdb');
    const require = createRequire(join(packageDirectory, 'package.json'));
    const {DuckDBInstance}: typeof import('@duckdb/node-api') = require('@duckdb/node-api');
    const original = await DuckDBInstance.create(database, {storage_compatibility_version: 'v1.0.0'});
    try {
      const connection = await original.connect();
      try {
        await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
        await connection.run('INSERT INTO records VALUES (1, 10), (2, 20)');
      } finally {connection.closeSync();}
    } finally {original.closeSync();}
    const accountFile = await adoptNativeDuckDbSources({directory, configuredHttps: mode === 'remote',
      sources: [{database, schema: 'main', table: 'records', alias: 'control.records'}],
      resultNames: ['main'], cancellation: true}, packageDirectory);
    const starts: RunReference[] = [];
    const fixture = await installed(t, mode, {scratch, accountFile, realization: 'duckdb-acquired',
      observe(name, detail) {if (name === 'physical_start_reserved') starts.push(detail.ref);}});
    const source = 'WITH source_rows AS (SELECT id, 0 AS occurred_ms FROM control.records) ' +
      'FROM source_rows |> to_events(id: id, time: occurred_ms) |> events() ' +
      '|> SELECT id, occurred_ms |> ORDER BY id |> RESULT main';
    const controlSignal = AbortSignal.timeout(15_000);
    const control = await fixture.client.startSource(source, {format: 'aql-text', signal: controlSignal});
    assert.equal((await control.wait({signal: controlSignal})).status, 'succeeded');
    assert.deepEqual(await control.result('main').all({signal: controlSignal}),
      [{id: 1, occurred_ms: 0}, {id: 2, occurred_ms: 0}]);
    assert.deepEqual(starts, [control.ref]);

    // Hold the actual Source open's return to the Events plan. Cancellation
    // can commit while the physical instance is owned, but its stop is pending.
    const sourceOpened = Promise.withResolvers<void>(), returnSource = Promise.withResolvers<void>();
    const physicalDatabase = join(directory, basename(database));
    const create = DuckDBInstance.create;
    let opens = 0, closes = 0;
    t.mock.method(DuckDBInstance, 'create', async (...args: Parameters<typeof create>) => {
      const instance = await create.apply(DuckDBInstance, args);
      if (args[0] === physicalDatabase) {
        opens++;
        const close = instance.closeSync;
        t.mock.method(instance, 'closeSync', () => {close.call(instance); closes++;});
        sourceOpened.resolve();
        await returnSource.promise;
      }
      return instance;
    });
    const signal = AbortSignal.timeout(15_000);
    const submissionRef = fixture.client.newSubmission({nonce: 'local-compute-cancel-Events'});
    const options = {format: 'aql-text', submissionRef, signal} as const;
    const submission = fixture.client.startSource(source, options);
    try {
      await Promise.race([sourceOpened.promise, submission.then(() => {
        assert.fail('The Events Run settled before the physical Source returned');
      })]);
      assert.equal(opens, 1);
      assert.equal(starts.length, 2);
      const ref = starts[1]!;
      assert.notDeepEqual(ref, control.ref);
      const run = await fixture.client.attach(ref, {signal});
      const pending = await run.status({signal});
      assert.equal(pending.status, 'running');
      assert.equal(pending.control?.physical_stop, 'unknown');
      assert.equal(pending.result_available, false);
      assert.equal((await run.cancel({signal})).kind, 'accepted');
      assert.equal((await run.status({signal})).control?.physical_stop, 'unknown');
      assert.equal(closes, 0);

      returnSource.resolve();
      assert.deepEqual((await submission).ref, ref);
      const done = await run.wait({signal});
      assert.equal(done.status, 'cancelled');
      assert.equal(done.control?.physical_stop, 'confirmed');
      assert.equal(done.result_available, false);
      assert.equal(closes, 1);

      const replay = await fixture.client.startSource(source, options);
      assert.deepEqual(replay.ref, ref);
      assert.equal((await replay.status({signal})).status, 'cancelled');
      await assert.rejects(replay.result('main').all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.deepEqual(starts, [control.ref, ref]);
      assert.equal(opens, 1);
      assert.equal(closes, 1);
      fixture.passed();
    } finally {
      returnSource.resolve();
      await submission.catch(() => {});
    }
  });

  test(`${mode}: the original Result description outlives payload availability`, async t => {
    const wallClock = Date.now;
    let offset = 0;
    t.mock.method(Date, 'now', () => wallClock() + offset);
    const fixture = await installed(t, mode);
    const run = await fixture.client.start(program);
    await stoppedRun(run);
    const result = run.result('answer');
    const original = await result.describe();
    assert.equal(original.resultName, 'answer');
    assert.deepEqual(original.ref, run.ref);
    const reader = result.rows();
    const rows = [];
    for await (const row of reader) rows.push(row);
    assert.deepEqual(rows, [{id: 1}, {id: 2}]);
    const delivery = await result.deliveryAttempt(reader.attemptId);
    assert.equal(delivery.kind, 'found');
    assert.equal(delivery.attempt.attempt_id, reader.attemptId);
    assert.equal(delivery.attempt.run_definition_cid, run.ref.runDefinitionCid);
    assert.deepEqual(await result.deliveryAttempt('unopened-delivery-attempt'), {kind: 'not_found'});

    const hour = 60 * 60 * 1000;
    // Both transports use a finite adopted profile. Advance beyond either
    // payload window, then beyond the separately retained metadata.
    offset = 25 * hour;
    assert.deepEqual(await result.describe(), original);
    await assert.rejects(result.all(), {code: 'ResultUnavailable', rowsYielded: 0});
    offset = 8 * 24 * hour;
    await assert.rejects(result.describe(), {code: 'ResultDescriptionUnavailable'});
    fixture.passed();
  });

  test(`${mode}: combined wait holds the same revision until its deadline`, async t => {
    const fixture = await installed(t, mode);
    const run = await fixture.client.start(program);
    const state = await stoppedRun(run);
    await requireCombined(fixture.directory);
    await assert.rejects(run.wait({since: state.revision, signal: AbortSignal.timeout(250)}), {code: 'WaitTimeout'});
    const controller = new AbortController();
    const interrupted = assert.rejects(run.wait({since: state.revision, signal: controller.signal}),
      {code: 'WaitAborted'});
    controller.abort();
    await interrupted;
    assert.equal((await run.status()).revision, state.revision);
    fixture.passed();
  });

  test(`${mode}: combined status samples the current Result without publishing a revision`, async t => {
    const fixture = await installed(t, mode);
    const run = await fixture.client.start(program);
    const settled = await stoppedRun(run);
    await requireCombined(fixture.directory);
    for (let read = 0; read < 2; read++) {
      await delay(5);
      const before = Date.now();
      const status = await run.status();
      const after = Date.now();
      const observed = Date.parse(status.result_availability.answer!.observed_at);
      assert.ok(before <= observed && observed <= after, JSON.stringify({before, observed, after}));
      assert.equal(status.updated_at, status.result_availability.answer!.observed_at);
      assert.equal(status.revision, settled.revision);
    }
    fixture.passed();
  });

  test(`${mode}: combined cancellation lookup distinguishes a different revision of the same operation`, async t => {
    const fixture = await installed(t, mode);
    const run = await fixture.client.start(program);
    await run.wait({signal: AbortSignal.timeout(10_000)});
    await requireCombined(fixture.directory);
    const {control} = await run.status();
    assert.ok(control);
    const cancelRef = {...run.ref, cancelId: 'cancel-original', expectedRevision: control.revision};
    const accepted = await run.cancel(cancelRef);
    assert.ok(accepted.kind === 'already_satisfied' || accepted.kind === 'accepted');
    assert.equal(accepted.cancellation.kind, 'already_terminal');
    assert.deepEqual(await run.lookupCancellation(cancelRef), {kind: 'found', cancellation: accepted.cancellation});
    await assert.rejects(run.lookupCancellation({...cancelRef, expectedRevision: control.revision + 1}),
      {code: 'ClientCancellationIntentConflict'});
    fixture.passed();
  });
}

test('HTTPS combined wait observes the original source-free Run after a cold Host restart', async t => {
  const scratch = await controlScratch(t);
  const accountFile = await adoptValuesHost(join(scratch.path, 'host'),
    {resultNames: ['answer'], cancellation: true});
  const {caPath} = await fixtureCertificates(scratch.path);
  const {stdout} = await execFileAsync(process.execPath, ['--input-type=module', '--eval', `
    import assert from 'node:assert/strict';
    import {readFile} from 'node:fs/promises';
    import {createServer} from 'node:https';
    import {join} from 'node:path';
    import {connect} from ${JSON.stringify(new URL('../../packages/sdk/index.mjs', import.meta.url).href)};
    import {openInstalledRemoteHttpHost} from ${JSON.stringify(new URL('../../packages/local-node/http-host.mjs', import.meta.url).href)};
    const [root, accountFile, program] = process.argv.slice(1);
    const account = await readFile(accountFile);
    const host = await openInstalledRemoteHttpHost({directory: join(root, 'host'),
      authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
        currentAccount: principal => principal === 'operator' ? account : undefined},
      authenticate: header => header === 'Bearer combined-control' ? 'operator' : undefined});
    const server = createServer({key: await readFile(join(root, 'resource.key')),
      cert: await readFile(join(root, 'resource.crt'))}, host.handler);
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    try {
      const client = await connect({mode: 'remote', token: 'combined-control',
        endpoint: 'https://127.0.0.1:' + server.address().port + '/'});
      try {
        const run = await client.start(JSON.parse(program));
        assert.equal((await run.wait({signal: AbortSignal.timeout(10_000)})).status, 'succeeded');
        console.log(JSON.stringify(run.ref));
      } finally {await client.close();}
    } finally {
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
      await host.close();
    }
  `, scratch.path, accountFile, JSON.stringify(program)], {
    env: {...process.env, NODE_EXTRA_CA_CERTS: caPath}, timeout: 30_000,
  });

  const original: RunReference = JSON.parse(stdout.trim());
  const fixture = await installed(t, 'remote', {scratch, accountFile, realization: 'source-free-values'});
  await requireCombined(fixture.directory);
  const run = await fixture.client.attach(original);
  assert.deepEqual(run.ref, original);
  const state = await stoppedRun(run);
  await assert.rejects(run.wait({since: state.revision, signal: AbortSignal.timeout(250)}), {code: 'WaitTimeout'});
  assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
  const journal = new DatabaseSync(join(fixture.directory, 'state/client.sqlite3'), {readOnly: true});
  try {
    // A separate connection detects any committed change to the Journal.
    const dataVersion = journal.prepare('PRAGMA data_version');
    const before = dataVersion.get();
    const operationRef = {run_ref: original, operation_id: 'unobserved-original-command',
      command_cid: `sha256:${'e'.repeat(64)}`, accepted_from_revision: 1};
    assert.deepEqual(await run.lookupControlOperation(operationRef),
      {state: 'unknown', reason: 'control_operation_unobserved'});
    const foreignScope = {...original, authorityScopeCid: `sha256:${'f'.repeat(64)}`};
    for (const [token, target] of [['another-control-principal', original], ['combined-control', foreignScope]] as const) {
      const response = await fetch(new URL('actql/client/0.1/lookup-control-operation', fixture.endpoint), {
        method: 'POST', headers: {authorization: `Bearer ${token}`, 'content-type': 'application/json'},
        body: JSON.stringify({connection, ref: target, operationRef: {...operationRef, run_ref: target},
          maxWireBytes: 65536, maxNodes: 1000, maxDepth: 32}),
      });
      assert.equal(response.status, 403);
      assert.equal((await response.json()).code, 'ClientConnectionDenied');
      assert.deepEqual(dataVersion.get(), before);
    }
  } finally {
    journal.close();
  }
  fixture.passed();
});

test('HTTPS combined status refuses an unregistered Run with the public access code', async t => {
  const fixture = await installed(t, 'remote');
  const run = await fixture.client.start(program);
  await run.wait({signal: AbortSignal.timeout(10_000)});
  await requireCombined(fixture.directory);
  const response = await fetch(new URL('actql/client/0.1/status', fixture.endpoint), {
    method: 'POST', headers: {authorization: 'Bearer combined-control', 'content-type': 'application/json'},
    body: JSON.stringify({connection, ref: {...run.ref, runDefinitionCid: `sha256:${'0'.repeat(64)}`}}),
  });
  assert.equal(response.status, 403);
  assert.deepEqual(await response.json(), {code: 'RunStateAccessDenied'});
  fixture.passed();
});

for (const operation of ['run.cancel()', 'client.cancelRequest()'] as const) {
test(`combined ${operation} COMMIT refused before SQLite still allows cleanup of the same Run`, {timeout: 20_000}, async t => {
  const scratch = await controlScratch(t);
  const directory = join(scratch.path, 'host');
  const database = join(scratch.path, 'records.duckdb');
  const require = createRequire(join(packageDirectory, 'package.json'));
  const {DuckDBInstance}: typeof import('@duckdb/node-api') = require('@duckdb/node-api');
  const original = await DuckDBInstance.create(database, {storage_compatibility_version: 'v1.0.0'});
  try {
    const connection = await original.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
      await connection.run('INSERT INTO records VALUES (1, 10), (2, 20)');
    } finally { connection.closeSync(); }
  } finally { original.closeSync(); }
  const accountFile = await adoptNativeDuckDbQueryFixture({directory, database, schema: 'main',
    table: 'records', alias: 'control.records',
    reverseSourceFields: false, resultNames: ['answer'], cancellation: true}, packageDirectory);
  // Hold the admitted Run at its physical Source open. Releasing this open
  // still runs the real query and publishes its original Named Result.
  const sourceEntered = Promise.withResolvers<void>(), continueSource = Promise.withResolvers<void>();
  const physicalDatabase = join(directory, basename(database));
  const create = DuckDBInstance.create;
  let started: RunReference | undefined;
  DuckDBInstance.create = async function(path, options) {
    if (started && path === physicalDatabase) {
      sourceEntered.resolve();
      await continueSource.promise;
    }
    return create.call(this, path, options);
  };
  t.after(() => { DuckDBInstance.create = create; });
  const exec = DatabaseSync.prototype.exec;
  let faults = 0, armed = false;
  DatabaseSync.prototype.exec = function(this: DatabaseSync, sql: string) {
    // The named Request uses a Host-issued cancellation ID. Arm only the
    // exact cancellation call below, against this fixture's original Journal.
    if (armed && faults === 0 && sql === 'COMMIT' &&
        this.location('main') === join(directory, 'state/client.sqlite3') &&
        this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_cancellations'").get()) {
      faults++;
      throw new Error('TEST_CANCELLATION_COMMIT_REFUSED');
    }
    return exec.call(this, sql);
  };
  t.after(() => {DatabaseSync.prototype.exec = exec;});
  const fixture = await installed(t, 'remote', {scratch, accountFile, realization: 'duckdb-acquired',
    observe: (name, details) => {
      if (name === 'physical_start_reserved') started = details.ref;
    }});
  const signal = AbortSignal.timeout(12_000);
  const requestId = 'uncommitted-cancellation';
  const submissionRef = fixture.client.newSubmission({nonce: requestId});
  const identity = operation === 'run.cancel()' ? {submissionRef} : {requestId};
  const submit = fixture.client.startSource('FROM control.records |> SELECT id |> ORDER BY id |> RESULT answer',
    {format: 'aql-text', ...identity, signal});
  void submit.catch(() => {});
  try {
    await Promise.race([sourceEntered.promise, submit.then(() => sourceEntered.promise),
      delay(12_000, undefined, {signal: t.signal}).then(() => {
        assert.fail('The original Source did not reach its physical open');
      })]);
    await requireCombined(fixture.directory);
    assert.ok(started);
    if (operation === 'run.cancel()') {
      const saved = await fixture.client.lookupSubmission(submissionRef, {signal});
      assert.equal(saved.kind, 'ready');
      assert.deepEqual(saved.admission.ref, started);
    }
    const run = await fixture.client.attach(started, {signal});
    const pending = await run.status({signal});
    assert.equal(pending.status, 'running');
    const result = run.result('answer');
    await assert.rejects(result.all({signal}), {code: 'ResultUnavailable'});
    await assert.rejects(result.deliveryAttempt('unopened-delivery-attempt', {signal}), {code: 'ResultUnavailable'});
    assert.ok(pending.control);
    const cancelRef = {...run.ref, cancelId: 'cancel-uncommitted', expectedRevision: pending.control.revision};
    armed = true;
    if (operation === 'run.cancel()') {
      await assert.rejects(run.cancel({...cancelRef, signal}), {code: 'CancellationUnknown', cancelRef});
    } else {
      await assert.rejects(fixture.client.cancelRequest(requestId, {signal}), error => {
        assert.ok(error instanceof ClientError && error.cause instanceof ClientError);
        assert.equal(error.code, 'CancellationUnknown');
        assert.equal(error.requestId, requestId);
        assert.equal(error.cause.code, 'ClientRequestCancellationUnavailable');
        assert.equal(error.cause.status, 503);
        return true;
      });
    }
    assert.equal(faults, 1);
    armed = false;
    if (operation === 'run.cancel()') {
      assert.deepEqual(await run.lookupCancellation(cancelRef, {signal}), {kind: 'unknown', cancelRef});
    }
    assert.deepEqual((await run.status({signal})).control, pending.control);
    t.diagnostic('Observed the original Run after one refused cancellation COMMIT');
    continueSource.resolve();
    assert.deepEqual((await submit).ref, run.ref);
    const completed = await run.wait({signal});
    assert.equal(completed.status, 'succeeded');
    assert.deepEqual(completed.control, {revision: pending.control.revision + 1,
      cancellation_requested: false, physical_stop: 'confirmed'});
    assert.deepEqual((await run.status({signal})).control, completed.control);
    assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
    await fixture.client.close();
    fixture.passed();
  } finally {armed = false; continueSource.resolve();}
});
}

test('combined wait polls a new process revision while holding only the original authorization', async () => {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-combined-wait-',
    label: 'combined wait observes a revision from another process'});
  const path = join(scratch.path, 'state.json');
  const makeState = (revision: number) => ({version: 'actql-run-state/0.1', run_id: 'original',
    status: 'needs_reconciliation', revision, updated_at: '2026-10-16T00:00:00.000Z',
    result_available: false, result_availability: {},
    next_action: {kind: 'reconcile_run', reason: 'execution_unknown'},
    control: {revision: 99, cancellation_requested: true, physical_stop: 'unknown'}});
  await writeFile(path, JSON.stringify(makeState(7)));
  let authorizations = 0, observations = 0;
  let observedEqual!: () => void;
  const equal = new Promise<void>(resolve => {observedEqual = resolve;});
  const controller = new AbortController();
  const waiting = moon.clientNodeWaitRun({
    since: 7, until: null, signal: AbortSignal.any([controller.signal, AbortSignal.timeout(5000)]),
  }, async () => {authorizations++; return true;}, async () => {}, async () => {},
  async () => {
    const state = JSON.parse(await readFile(path, 'utf8'));
    observations++;
    if (state.revision === 7) observedEqual();
    return state;
  });
  try {
    await Promise.race([equal, waiting.then(outcome => {
      assert.fail(`wait returned before the external revision changed: ${JSON.stringify(outcome)}`);
    })]);
    await execFileAsync(process.execPath, ['-e',
      'const fs = require("node:fs"); fs.writeFileSync(process.argv[1] + ".next", process.argv[2]); fs.renameSync(process.argv[1] + ".next", process.argv[1]);',
      path, JSON.stringify(makeState(8))]);
    assert.deepEqual(await waiting, {state: makeState(8)});
    assert.equal(authorizations, 1);
    assert.ok(observations >= 2);
    scratch.passed();
  } finally {controller.abort(); await waiting;}
});

test('combined wait observes the authorized failed Run after a rejected execution notification', async () => {
  const request = {since: null, until: null};
  const state = {version: 'actql-run-state/0.1', run_id: 'original',
    status: 'failed', revision: 3, updated_at: '2026-10-16T00:00:00.000Z',
    result_available: false, result_availability: {}, next_action: {kind: 'none'},
    control: {revision: 3, cancellation_requested: false, physical_stop: 'confirmed'}} as const;
  const actions: string[] = [];
  const authorize = (allowed: boolean) => async () => {actions.push('authorize'); return allowed;};
  const notification = async () => {actions.push('notification'); throw new Error('ExecutionFailed');};
  const cleanup = async () => {actions.push('cleanup');};
  const observe = async () => {actions.push('observe'); return state;};
  const result = await moon.clientNodeWaitRun(request, authorize(true), notification, cleanup, observe);
  assert.deepEqual(result, {state});
  assert.deepEqual(actions.splice(0), ['authorize', 'notification', 'cleanup', 'observe']);

  const invalid = new Error('MissingEntry');
  const unresolved = await moon.clientNodeWaitRun(request, authorize(true),
    async () => {throw invalid;}, cleanup, async () => ({...state, status: 'needs_reconciliation'}));
  assert.deepEqual(unresolved, {failure: invalid});
  assert.deepEqual(actions.splice(0), ['authorize', 'cleanup']);

  const problem = new Error('CredentialCleanupFailed');
  const refused = await moon.clientNodeWaitRun(request, authorize(true), notification, async () => {
    actions.push('cleanup');
    throw problem;
  }, observe);
  assert.deepEqual(refused, {failure: problem});
  assert.deepEqual(actions.splice(0), ['authorize', 'notification', 'cleanup']);

  const denied = await moon.clientNodeWaitRun(request, authorize(false), notification, cleanup, observe);
  assert.equal('failure' in denied && (denied.failure as {code: string}).code, 'RunStateAccessDenied');
  assert.deepEqual(actions, ['authorize']);
});
