import assert from 'node:assert/strict';
import {AsyncLocalStorage} from 'node:async_hooks';
import {execFile} from 'node:child_process';
import fs from 'node:fs';
import {access, readFile, writeFile} from 'node:fs/promises';
import {createRequire, syncBuiltinESMExports} from 'node:module';
import {basename, join, relative} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import test from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {isDeepStrictEqual, promisify} from 'node:util';
import {fileURLToPath} from 'node:url';
import type {Execution, ResultDescription, RunReference} from '../../packages/sdk/index.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {nativeLocalAdoptionRuntimeForTest} from '../../scripts/fixtures/native-local-adoption.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import {checkRetainedValues, checkRetainedValuesFailure, retainedStructValuesFixture, retainedTextValuesProgram,
  retainedValuesProgram, retainedValuesResultNames}
  from './fixtures/retained-values-program.mjs';
import {connectLocal, controlScratch, openCombinedControl} from './fixtures/combined-control-host.mjs';
import {adoptNativeDuckDbQueryFixture} from '../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {adoptNativeFileQuery} from '../../scripts/fixtures/native-file-query-adoption.mjs';

const connection = {mode: 'remote', owner: 'remote', runners: [], consentRefs: []};
const program = JSON.parse(await readFile(new URL('../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
const packageDirectory = fileURLToPath(new URL('../../packages/local-node/', import.meta.url));
const {ClientError, connect} = await import('../../packages/sdk/index.mjs');
const execFileAsync = promisify(execFile);

test('adopted Local File cancellation retains the stopped original Run across processes', async t => {
  const scratch = await controlScratch(t);
  const directory = join(scratch.path, 'host');
  await adoptNativeFileQuery({directory, configuredHttps: false, profile: 'file-cancellation', cancellation: true,
    runtimeDirectory: join(packageDirectory, '_build/local-runtime')},
    fileURLToPath(new URL('../../', import.meta.url)));
  const scheduled = Promise.withResolvers<void>(), release = Promise.withResolvers<void>();
  const submitting = new AsyncLocalStorage<boolean>();
  const timers: typeof import('node:timers/promises') = createRequire(import.meta.url)('node:timers/promises');
  const immediate = timers.setImmediate;
  const starts: RunReference[] = [];
  let held = false;
  const mock = t.mock.method(timers, 'setImmediate', async <T,>(value?: T, options?: Parameters<typeof immediate>[1]) => {
    if (!held && starts.length === 1 && submitting.getStore()) {
      held = true;
      scheduled.resolve();
      await release.promise;
    }
    return immediate(value, options);
  });
  syncBuiltinESMExports();
  t.after(() => {mock.mock.restore(); syncBuiltinESMExports();});
  const fixture = await openCombinedControl(t, 'local', {
    scratch, accountFile: join(directory, 'state/account.json'), realization: 'declared-file',
    observe(name, detail) {if (name === 'physical_start_reserved') starts.push(detail.ref);},
  });
  const signal = AbortSignal.timeout(15_000);
  const submissionRef = fixture.client.newSubmission({nonce: 'local-file-compute-cancel'});
  const source = 'SELECT COUNT(*) AS n FROM records';
  const submit = submitting.run(true, () => fixture.client.run(source, {format: 'sql', submissionRef, signal}));
  try {
    await Promise.race([scheduled.promise, submit.then(() => {
      assert.fail('The File Run settled before its scheduled Compute turn');
    })]);
    const run = await fixture.client.attach(starts[0]!, {signal});
    assert.equal((await run.status({signal})).status, 'running');
    assert.equal((await run.cancel({signal})).kind, 'accepted');
    assert.equal((await run.status({signal})).control?.physical_stop, 'unknown');
    release.resolve();
    assert.deepEqual((await submit).ref, run.ref);
    const terminal = await run.wait({signal});
    assert.equal(terminal.status, 'cancelled');
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.equal(terminal.result_available, false);
    assert.deepEqual(starts, [run.ref]);
    await fixture.client.close();
    const {stdout} = await execFileAsync(process.execPath, ['--input-type=module', '--eval', `
      import assert from 'node:assert/strict';
      import {connect} from ${JSON.stringify(new URL('../../packages/node/index.mjs', import.meta.url).href)};
      const [directory, original] = process.argv.slice(1);
      const client = await connect({mode: 'local', owner: 'local', installation: {directory}});
      try {
        const run = await client.attach(JSON.parse(original));
        const state = await run.status();
        await assert.rejects(run.result('main').all(), {code: 'ResultUnavailable', rowsYielded: 0});
        console.log(JSON.stringify({ref: run.ref, status: state.status, stop: state.control?.physical_stop,
          published: state.result_available}));
      } finally {await client.close();}
    `, directory, JSON.stringify(run.ref)], {signal});
    assert.deepEqual(JSON.parse(stdout), {ref: run.ref, status: 'cancelled', stop: 'confirmed', published: false});
    fixture.passed();
  } finally {
    release.resolve();
    await submit.catch(() => {});
  }
});

async function requireCombined(directory: string) {
  await access(join(directory, 'state/client.sqlite3'));
  await assert.rejects(access(join(directory, 'requests/client-requests.sqlite3')), {code: 'ENOENT'});
}

for (const [input, sql] of [['Values', 'SELECT 19 AS id'], ['File', 'SELECT id FROM vectors ORDER BY id']] as const) {
  test(`adopted Local ${input} rolls back publication when the Account changes after staging`, async t => {
    const scratch = await controlScratch(t);
    const directory = join(scratch.path, 'host');
    if (input === 'File') {
      await adoptNativeFileQuery({directory, configuredHttps: false, profile: 'file-vector',
        runtimeDirectory: join(packageDirectory, '_build/local-runtime')}, fileURLToPath(new URL('../../', import.meta.url)));
    } else {
      await adoptValuesHost(directory, {resultNames: ['main']});
    }
    await requireCombined(directory);
    const accountFile = join(directory, 'source/account.json');
    const account = JSON.parse(await readFile(accountFile, 'utf8'));
    const publish = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'publish');
    assert.equal(publish.outcome, 'allow');
    publish.outcome = 'deny';
    const starts: RunReference[] = [];
    const client = await connectLocal({mode: 'local', owner: 'local', installation: {directory,
      authorization: {observe(name, detail) {if (name === 'physical_start_reserved') starts.push(detail.ref);}}}});
    const path = join(directory, 'state/client.sqlite3');
    const write = StatementSync.prototype.run;
    const execute = DatabaseSync.prototype.exec;
    let staged = 0;
    let boundary: string | undefined;
    const stage = t.mock.method(StatementSync.prototype, 'run', function(this: StatementSync,
      ...args: Parameters<StatementSync['run']>) {
      const result = Reflect.apply(write, this, args);
      const first = args[0];
      const namespace = typeof first === 'object' && first !== null && '?1' in first ? first['?1'] : first;
      if (namespace === 'public_index' && Number(result.changes) === 1) {
        staged++;
        fs.writeFileSync(accountFile, JSON.stringify(account));
      }
      return result;
    });
    const finish = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, command: string) {
      const result = Reflect.apply(execute, this, [command]);
      if (staged && this.location('main') === path && (command === 'COMMIT' || command === 'ROLLBACK')) {
        boundary ??= command;
      }
      return result;
    });
    try {
      await assert.rejects(client.run(sql, {format: 'sql', signal: AbortSignal.timeout(15_000)}),
        {code: 'SubmissionUnknown'});
      assert.equal(starts.length, 1);
      assert.equal(staged, 1);
      assert.equal(boundary, 'ROLLBACK');
      const journal = new DatabaseSync(path, {readOnly: true});
      try {
        assert.equal(journal.prepare(`SELECT count(*) AS n FROM actql_records
          WHERE namespace IN ('public_index', 'committed_result', 'delivery_attempt')`).get()?.n, 0);
      } finally { journal.close(); }
    } finally {
      finish.mock.restore();
      stage.mock.restore();
      await client.close();
    }
    scratch.passed();
  });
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

for (const mode of ['local', 'remote'] as const) {
  test(`${mode}: adopted Vector File Source rejects a wrong dimension before publication`, async t => {
    const scratch = await controlScratch(t);
    const directory = join(scratch.path, 'host');
    await adoptNativeFileQuery({directory, configuredHttps: mode === 'remote', profile: 'file-vector',
      runtimeDirectory: join(packageDirectory, '_build/local-runtime')},
    fileURLToPath(new URL('../../', import.meta.url)));
    const path = join(directory, 'query-source.json');
    const original = await readFile(path, 'utf8');
    const malformed = original.replace('"left_vector":[1,0]', '"left_vector":[1,0,5]');
    assert.notEqual(malformed, original);
    await writeFile(path, malformed);
    const fixture = await openCombinedControl(t, mode, {scratch, accountFile: join(directory, 'source/account.json'),
      realization: 'https-source-query'});
    const originalPath = fs.realpathSync(path);
    const {openSync, readSync, closeSync} = fs;
    type Reader = {bytes: number; returned: boolean};
    const readers: Reader[] = [];
    const active = new Map<number, Reader>();
    const opened = t.mock.method(fs, 'openSync', (...args: Parameters<typeof openSync>) => {
      const fd = openSync(...args);
      if (args[0] === originalPath) {
        const reader = {bytes: 0, returned: false};
        readers.push(reader);
        active.set(fd, reader);
      }
      return fd;
    });
    const read = t.mock.method(fs, 'readSync', (fd: number, ...args: unknown[]) => {
      const count = Reflect.apply(readSync, fs, [fd, ...args]) as number;
      const reader = active.get(fd);
      if (reader !== undefined) reader.bytes += count;
      return count;
    });
    const closed = t.mock.method(fs, 'closeSync', (fd: number) => {
      closeSync(fd);
      const reader = active.get(fd);
      if (reader !== undefined) {
        reader.returned = true;
        active.delete(fd);
      }
    });
    syncBuiltinESMExports();
    t.after(() => {
      opened.mock.restore();
      read.mock.restore();
      closed.mock.restore();
      syncBuiltinESMExports();
    });

    const signal = AbortSignal.timeout(15_000);
    const query = 'SELECT id, left_vector, right_vector FROM vectors ORDER BY id';
    const run = await fixture.client.run(query, {format: 'sql', signal});
    const state = await run.wait({until: 'terminal', signal});
    assert.equal(state.status, 'failed');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    const refusedReader = {bytes: Buffer.byteLength(malformed), returned: true};
    assert.deepEqual(readers, [refusedReader]);
    assert.equal(active.size, 0);
    await assert.rejects(run.result('main').all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
    const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      const published = journal.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'");
      assert.equal(published.get()?.count, 0);
      await writeFile(path, original);
      const retained = await fixture.client.attach(run.ref, {signal});
      const again = await retained.status({signal});
      assert.deepEqual(retained.ref, run.ref);
      assert.equal(again.run_id, state.run_id);
      assert.equal(again.revision, state.revision);
      assert.deepEqual(again.control, state.control);
      assert.equal(again.status, 'failed');
      await assert.rejects(retained.result('main').all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
      assert.equal(published.get()?.count, 0);
      assert.deepEqual(readers, [refusedReader]);
      assert.equal(active.size, 0);

      const next = await fixture.client.run(query, {format: 'sql', signal});
      assert.notDeepEqual(next.ref, run.ref);
      assert.equal((await stoppedRun(next)).result_available, true);
      const rows = await next.result('main').all({signal});
      assert.deepEqual(rows.map(row => row.id), [1, 2, 3]);
      assert.equal(rows[2].right_vector, null);
      assert.equal(published.get()?.count, 1);
      const successfulReader = {bytes: Buffer.byteLength(original), returned: true};
      assert.deepEqual(readers, [refusedReader, successfulReader]);
      assert.equal(active.size, 0);
      await fixture.client.close();
      assert.deepEqual(readers, [refusedReader, successfulReader]);
    } finally {
      journal.close();
    }
    fixture.passed();
  });
}

test('adopted Local records a failed Vectors Run after its partial Result writer returns', async t => {
  const scratch = await controlScratch(t);
  const directory = join(scratch.path, 'host');
  await adoptValuesHost(directory, {resultNames: [...retainedValuesResultNames].sort()});
  const input = JSON.parse(retainedValuesProgram([], 'id >= 1'));
  const fields = ['id', 'embedding'];
  input.stages[0].steps = [
    {values: {schema: {id: {type: 'number', nullable: false},
      embedding: {type: 'vector', dimensions: 2, nullable: false}},
    rows: [3, 1, 2].map(id => ({id, embedding: [0, 2]}))}, as: 'seed'},
    {from: 'seed', to_vectors: {id: 'id', vector: 'embedding'}, as: 'carrier'},
    {from: 'carrier', normalize_vectors: true, as: 'computed'},
    {from: 'computed', vectors: true, as: 'rows'},
    {from: 'rows', filter: 'id >= 1', as: 'kept'},
    {from: 'kept', sort: [{id: 'desc'}], as: 'ordered'},
    {from: 'ordered', select: fields, as: 'selected'},
  ];
  for (const stage of input.stages) {
    stage.results.out.fields = fields;
    if (stage.inputs.r) stage.steps[0].select = fields;
  }

  const store = fs.realpathSync(join(directory, 'results'));
  const {openSync, closeSync, writeSync, unlinkSync} = fs;
  const writers = new Map<number, string>();
  let retained: string | undefined;
  let written = 0, refused = 0, removed = 0;
  let allowReturn = false;
  const refusal = () => Object.assign(new Error('Test Result writer refusal'), {code: 'EIO'});
  t.mock.method(fs, 'openSync', (...args: Parameters<typeof openSync>) => {
    const [path] = args;
    const fd = openSync(...args);
    if (typeof path === 'string' && /^alloc-[0-9a-f]{64}-1[\\/]payload$/u.test(relative(store, path))) {
      writers.set(fd, path);
    }
    return fd;
  });
  t.mock.method(fs, 'closeSync', (fd: number) => {
    closeSync(fd);
    writers.delete(fd);
  });
  t.mock.method(fs, 'writeSync', (fd: number, ...args: unknown[]) => {
    const path = writers.get(fd);
    const length = args[2];
    if (path !== undefined && refused === 0 && typeof length === 'number' && length > 0) {
      if (path === retained) {
        refused++;
        throw refusal();
      }
      if (retained === undefined && length > 1) {
        args[2] = Math.floor(length / 2);
        written = Reflect.apply(writeSync, fs, [fd, ...args]);
        if (written > 0) retained = path;
        return written;
      }
    }
    return Reflect.apply(writeSync, fs, [fd, ...args]);
  });
  t.mock.method(fs, 'unlinkSync', (path: Parameters<typeof unlinkSync>[0]) => {
    if (path === retained && !allowReturn) throw refusal();
    unlinkSync(path);
    if (path === retained) removed++;
  });
  syncBuiltinESMExports();
  t.after(() => { t.mock.restoreAll(); syncBuiltinESMExports(); });
  const starts: RunReference[] = [];
  const client = await connectLocal({mode: 'local', owner: 'local', installation: {directory,
    authorization: {observe(name, detail) {
      if (name === 'physical_start_reserved') starts.push(detail.ref);
    }}}});
  const submissionRef = client.newSubmission({nonce: 'retained-vectors-append'});
  try {
    const signal = AbortSignal.timeout(15_000);
    await assert.rejects(client.run(input, {submissionRef, signal}), {code: 'SubmissionUnknown'});
    assert.equal(refused, 1);
    assert.ok(written > 0);
    assert.ok(retained);
    const before = fs.statSync(retained, {bigint: true});
    await assert.rejects(client.close(), {code: 'ClientCleanupPending'});
    assert.equal(fs.statSync(retained, {bigint: true}).ino, before.ino);
    assert.equal(removed, 0);
    allowReturn = true;
    await client.close();
    assert.equal(removed, 1);
    await assert.rejects(access(retained), {code: 'ENOENT'});
    assert.equal(starts.length, 1);
  } finally {
    allowReturn = true;
    try { await client.close(); }
    finally { t.mock.restoreAll(); syncBuiltinESMExports(); }
  }

  const {stdout} = await execFileAsync(process.execPath, ['--input-type=module', '--eval', `
    import assert from 'node:assert/strict';
    import {connectLocal} from ${JSON.stringify(new URL('./fixtures/combined-control-host.mjs', import.meta.url).href)};
    const [directory, original, submission, names, producerSteps] = process.argv.slice(1);
    let starts = 0;
    const client = await connectLocal({mode: 'local', owner: 'local', installation: {directory,
      authorization: {observe(name) {if (name === 'physical_start_reserved') starts++;}}}});
    try {
      const signal = AbortSignal.timeout(10_000);
      const ref = JSON.parse(original);
      const lookup = await client.lookupSubmission(JSON.parse(submission), {signal});
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.admission.ref, ref);
      const run = await client.attach(ref, {signal});
      const status = await run.status({signal});
      assert.equal(status.status, 'failed');
      assert.equal(status.control.physical_stop, 'confirmed');
      assert.equal(status.result_available, false);
      const explanation = await run.explain({signal});
      assert.deepEqual(explanation.run_ref, ref);
      const steps = explanation.plan_view.logical_map.steps;
      const attempts = explanation.execution_attempts;
      const tasks = attempts.map(({task}) => task);
      assert.equal(new Set(tasks).size, tasks.length);
      assert.ok(attempts.every(({attempt, logical_step_ids}) => attempt === 1 && logical_step_ids.length > 0));
      const attemptedSteps = attempts.flatMap(({logical_step_ids}) => logical_step_ids);
      const attempted = new Set(attemptedSteps);
      assert.equal(attempted.size, attemptedSteps.length);
      assert.deepEqual(attemptedSteps, steps.filter(({step_id}) => attempted.has(step_id)).map(({step_id}) => step_id));
      const producer = steps.filter(({key}) => key.stage_ordinal === 0);
      assert.equal(producer.length, Number(producerSteps));
      assert.ok(producer.every(({step_id}) => attempted.has(step_id)));
      for (const name of JSON.parse(names)) {
        await assert.rejects(run.result(name).all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
      }
      assert.equal(starts, 0);
    } finally { await client.close(); }
    console.log(process.pid);
  `, directory, JSON.stringify(starts[0]), JSON.stringify(submissionRef), JSON.stringify(retainedValuesResultNames),
  String(input.stages[0].steps.length)],
  {timeout: 40_000});
  assert.match(stdout.trim(), /^\d+$/u);
  assert.notEqual(Number(stdout.trim()), process.pid);
  scratch.passed();
});

// The VALUES output port scans both generated IDs, compares them, scans the
// field name, and seals the port. VALUES then charges the field, six
// transitions per scalar row, and the output. The following operations spend
// their own limits, including their respective handoffs.
const valuesOutputPreparation = 3 * ('values_0'.length + 1) + ('id'.length + 1) + 1;
const exactScalarOperationWork = valuesOutputPreparation + 1 + scalarRows.length * 6 + 1;
for (const sourceFreeMaxWork of [exactScalarOperationWork - 1, exactScalarOperationWork]) {
  const input = JSON.parse(retainedValuesProgram(scalarRows, 'true'));
  const checkWorkLimit = (open: Parameters<typeof checkRetainedValues>[0]) => sourceFreeMaxWork < exactScalarOperationWork
    ? checkRetainedValuesFailure(open, input, 'sequence.input_limit')
    : checkRetainedValues(open, input, scalarRows);
  test(`adopted Local preserves the scalar chain outcome at work limit ${sourceFreeMaxWork}`, async t => {
    const scratch = await controlScratch(t);
    const directory = join(scratch.path, 'host');
    await adoptValuesHost(directory, {resultNames: [...retainedValuesResultNames].sort(), sourceFreeMaxWork});
    await requireCombined(directory);
    await checkWorkLimit(() => connectLocal({mode: 'local', owner: 'local', installation: {directory}}));
    scratch.passed();
  });
  test(`adopted HTTPS preserves the scalar chain outcome at work limit ${sourceFreeMaxWork}`, async t => {
    const scratch = await controlScratch(t);
    const directory = join(scratch.path, 'host');
    const environment = JSON.parse(await readFile(join(packageDirectory, '_build/local-runtime/data/environment.json'),
      'utf8'));
    const hostCapacityPolicy = {...environment.host_policy_profile.capacity, max_nested_value_bytes: 4096};
    const accountFile = await adoptValuesHost(directory, {
      configuredHttps: true, resultNames: [...retainedValuesResultNames].sort(), sourceFreeMaxWork,
      maxNestedValueBytes: hostCapacityPolicy.max_nested_value_bytes,
    });
    await requireCombined(directory);
    const starts: RunReference[] = [];
    const fixture = await openCombinedControl(t, 'remote', {
      scratch, accountFile, realization: 'source-free-values', hostCapacityPolicy,
      observe(name, detail) {if (name === 'physical_start_reserved') starts.push(detail.ref);},
    });
    const {endpoint} = fixture;
    assert.ok(endpoint);
    await checkWorkLimit(() => connect({mode: 'remote', endpoint, token: 'combined-control'}));
    assert.equal(starts.length, 1);
    fixture.passed();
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
      const fixture = await openCombinedControl(t, mode, {
        scratch, accountFile, realization: 'source-free-values',
        observe(name, detail) {if (name === 'physical_start_reserved') started.resolve(detail.ref);},
      });
      const signal = AbortSignal.timeout(15_000);
      const submissionRef = fixture.client.newSubmission({nonce: `local-compute-cancel-${operation}`});
      const submission = fixture.client.run(source, {format, submissionRef, signal});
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

      const replay = await fixture.client.run(source, {format, submissionRef, signal});
      assert.deepEqual(replay.ref, ref);
      assert.equal((await replay.status({signal})).status, 'cancelled');
      await assert.rejects(replay.result('main').all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
      fixture.passed();
    });
  }

  test(`${mode}: delegated reads require an immediate answer on the original observation`, async t => {
    const wallClock = Date.now;
    let observedAt: number | undefined;
    t.mock.method(Date, 'now', () => observedAt ?? wallClock());
    const scratch = await controlScratch(t);
    const accountFile = await adoptValuesHost(join(scratch.path, 'host'), {
      configuredHttps: mode === 'remote', resultNames: ['answer'],
      readAnsweringAuthorities: ['reader'], delegateResult: true,
    });
    const adoptedAccount = await readFile(accountFile);
    const original = JSON.parse(adoptedAccount.toString('utf8')) as {
      entries: Array<{entry_id: string; outcome: string}>;
    };
    const runRead = original.entries.find(entry => entry.entry_id === 'run-read');
    assert.ok(runRead);
    const resultRead = original.entries.find(entry => entry.entry_id === 'result-main-read');
    assert.ok(resultRead);
    assert.equal(resultRead.outcome, 'delegate');
    const withdrawnAccount = Buffer.from(JSON.stringify({...original,
      entries: original.entries.map(entry => entry === resultRead ? {...entry, outcome: 'deny'} : entry),
    }));
    let account = adoptedAccount;
    const setRead = (outcome: 'allow' | 'delegate' | 'deny') => {
      runRead.outcome = outcome;
      account = Buffer.from(JSON.stringify(original));
    };
    let decision = 'permit';
    let whileAnswering: ((signal: AbortSignal) => void | Promise<void>) | undefined;
    const calls: string[] = [];
    let ref: RunReference | undefined;
    const fixture = await openCombinedControl(t, mode, {
      scratch, accountFile, realization: 'source-free-values',
      currentAccount: principal => principal === 'operator' ? account : undefined,
      async decide(view, {signal}) {
        assert.equal(signal.aborted, false);
        assert.equal(view.boundary, 'transfer');
        assert.deepEqual(view.answeringAuthorities, ['reader']);
        assert.deepEqual(view.requiredClaims, []);
        assert.equal(view.subjectArtifactCid, ref?.runDefinitionCid);
        assert.equal(view.subject.context_cid, ref?.authorityScopeCid);
        assert.equal(view.tuple.operation, 'read');
        calls.push(view.tuple.resource);
        await Promise.resolve();
        await whileAnswering?.(signal);
        if (decision === 'unavailable') throw new Error('private answering failure');
        if (decision === 'change') setRead('deny');
        return {decision: decision === 'change' ? 'permit' : decision, authority: 'reader',
          subject: view.subject, claims: []};
      },
    });
    const run = await fixture.client.run(program);
    ref = run.ref;
    const state = await stoppedRun(run);
    assert.deepEqual(calls, []);
    const result = run.result('answer');
    const iterate = StatementSync.prototype.iterate;
    let publicationReads = 0;
    const observe = t.mock.method(StatementSync.prototype, 'iterate', function(this: StatementSync,
      ...args: Parameters<StatementSync['iterate']>) {
      if (args.includes('public_index')) publicationReads++;
      return Reflect.apply(iterate, this, args);
    });
    const journal = new DatabaseSync(join(fixture.directory, 'state/client.sqlite3'), {readOnly: true});
    let description: ResultDescription | undefined;
    try {
      const version = journal.prepare('PRAGMA data_version');
      const before = version.get();
      for (const answer of ['reject', 'unavailable']) {
        decision = answer;
        await assert.rejects(result.describe(), {code: 'ResultAccessDenied'});
        assert.equal(publicationReads, 0);
        assert.deepEqual(version.get(), before);
      }
      decision = 'defer';
      await assert.rejects(result.all(), {code: 'ResultAccessDenied', rowsYielded: 0});
      decision = 'permit';
      whileAnswering = async () => {
        if (mode === 'local') await writeFile(accountFile, withdrawnAccount);
        else account = withdrawnAccount;
      };
      try {
        await assert.rejects(result.describe(), {code: 'ResultAccessDenied'});
        assert.equal(publicationReads, 0);
        assert.deepEqual(version.get(), before);
      } finally {
        whileAnswering = undefined;
        if (mode === 'local') await writeFile(accountFile, adoptedAccount);
        else account = adoptedAccount;
      }
      const controller = new AbortController();
      const readEntered = Promise.withResolvers<AbortSignal>();
      const returnAnswer = Promise.withResolvers<void>();
      const previousCalls = calls.length;
      whileAnswering = signal => {
        readEntered.resolve(signal);
        return returnAnswer.promise;
      };
      const interrupted = result.describe({signal: controller.signal});
      const refused = assert.rejects(interrupted);
      void refused.catch(() => {});
      try {
        const active = await Promise.race([readEntered.promise, interrupted.then(() => {
          assert.fail('A pending delegated description must not disclose metadata');
        })]);
        const stopped = delay(10_000, undefined, {signal: active});
        controller.abort();
        await assert.rejects(stopped, {name: 'AbortError'});
        returnAnswer.resolve();
        await refused;
        assert.equal(active.aborted, true);
        assert.equal(publicationReads, 0);
        assert.deepEqual(version.get(), before);
        assert.deepEqual(calls.splice(previousCalls), ['result/answer']);
        const after = await run.status();
        assert.equal(after.run_id, state.run_id);
        assert.equal(after.revision, state.revision);
        assert.deepEqual(after.control, state.control);
      } finally {
        controller.abort();
        returnAnswer.resolve();
        whileAnswering = undefined;
        await refused.catch(() => {});
      }

      const callerRef = {...ref};
      const attached = await fixture.client.attach(callerRef);
      const options = {maxWireBytes: 65536};
      whileAnswering = () => {
        callerRef.namespaceId = 'foreign';
        callerRef.runDefinitionCid = `sha256:${'f'.repeat(64)}`;
        options.maxWireBytes = 1;
      };
      description = await attached.result('answer').describe(options);
      whileAnswering = undefined;
      assert.equal(options.maxWireBytes, 1);
      assert.equal(callerRef.namespaceId, 'foreign');
      assert.deepEqual(description.ref, ref);
      assert.equal(description.resultName, 'answer');
      assert.ok(publicationReads > 0, 'the authorized description reads the original publication');
      await assert.rejects(attached.result('answer').describe(options), {code: 'ResultDescriptionTooLarge'});

      const uses = journal.prepare(`SELECT record_key, revision, body FROM actql_records
        WHERE namespace = 'manifest_read_grant_use' ORDER BY record_key`);
      const attempts = journal.prepare(`SELECT record_key, revision, body FROM actql_records
        WHERE namespace = 'delivery_attempt' ORDER BY record_key`);
      const databasePath = join(fixture.directory, 'state/client.sqlite3');
      const readsBeforeDescription = publicationReads;
      const delegateCalls = calls.length;
      const beforeUses = uses.all();
      const beforeAttempts = attempts.all();
      const exec = DatabaseSync.prototype.exec;
      let changedDuringCommit = false;
      const changeAccount = t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
        if (!changedDuringCommit && sql === 'BEGIN IMMEDIATE' && publicationReads > readsBeforeDescription &&
            this.location('main') === databasePath) {
          changedDuringCommit = true;
          if (mode === 'local') fs.writeFileSync(accountFile, withdrawnAccount);
          else account = withdrawnAccount;
        }
        return Reflect.apply(exec, this, [sql]);
      });
      try {
        // The trusted Store uses the admission from this request. The next
        // request reads the withdrawn Account before opening the publication.
        assert.deepEqual(await result.describe(), description);
        assert.equal(changedDuringCommit, true);
        assert.deepEqual(calls.splice(delegateCalls), ['result/answer']);
        const acceptedUses = uses.all();
        assert.equal(acceptedUses.length, beforeUses.length + 1);
        const originalKeys = new Set(beforeUses.map(row => row.record_key));
        assert.deepEqual(acceptedUses.filter(row => originalKeys.has(row.record_key)), beforeUses);
        assert.deepEqual(attempts.all(), beforeAttempts);
        const acceptedVersion = version.get();
        const acceptedReads = publicationReads;
        await assert.rejects(result.describe(), {code: 'ResultAccessDenied'});
        assert.equal(publicationReads, acceptedReads);
        assert.deepEqual(version.get(), acceptedVersion);
        assert.deepEqual(uses.all(), acceptedUses);
        assert.deepEqual(attempts.all(), beforeAttempts);
        assert.equal(calls.length, delegateCalls);
      } finally {
        changeAccount.mock.restore();
        if (mode === 'local') await writeFile(accountFile, adoptedAccount);
        else account = adoptedAccount;
      }
      const unchanged = await run.status();
      assert.equal(unchanged.run_id, state.run_id);
      assert.equal(unchanged.revision, state.revision);
      assert.deepEqual(unchanged.control, state.control);
    } finally {
      journal.close();
      observe.mock.restore();
    }
    assert.deepEqual(await result.all(), [{id: 1}, {id: 2}]);
    assert.deepEqual(await result.deliveryAttempt('unopened-delivery-attempt'), {kind: 'not_found'});
    assert.deepEqual(calls.splice(0), Array(8).fill('result/answer'));
    if (mode === 'remote') {
      setRead('delegate');
      const attached = await fixture.client.attach(ref);
      assert.deepEqual(attached.ref, ref);
      await assert.rejects(attached.wait({since: state.revision, signal: AbortSignal.timeout(250)}),
        {code: 'WaitTimeout'});
      assert.deepEqual(calls.splice(0), ['run', 'run']);
      decision = 'change';
      await assert.rejects(attached.status(), {code: 'ClientConnectionDenied'});
      decision = 'permit';
      await assert.rejects(attached.status(), {code: 'ClientConnectionDenied'});
      assert.deepEqual(calls.splice(0), ['run']);
      setRead('delegate');
    }
    assert.equal((await run.status()).revision, state.revision);
    assert.deepEqual(calls.splice(0), mode === 'remote' ? ['run'] : []);

    assert.ok(description);
    const entered = Promise.withResolvers<void>();
    const release = Promise.withResolvers<void>();
    observedAt = wallClock() + 1_000;
    whileAnswering = () => {
      entered.resolve();
      return release.promise;
    };
    const saved = new DatabaseSync(join(fixture.directory, 'state/client.sqlite3'), {readOnly: true});
    const uses = saved.prepare(`SELECT count(*) AS count FROM actql_records WHERE namespace = 'manifest_read_grant_use'`);
    const attempts = saved.prepare(`SELECT record_key, revision FROM actql_records WHERE namespace = 'delivery_attempt' ORDER BY record_key`);
    const clocks = saved.prepare(`SELECT record_key, revision FROM actql_records
      WHERE namespace = 'trusted_clock' AND CAST(body AS TEXT) = ?`);
    const used = Number(uses.get()?.count);
    const existingAttempts = attempts.all();
    const signal = AbortSignal.timeout(20_000);
    const earlier = result.describe({signal});
    try {
      await Promise.race([entered.promise, earlier.then(() => {
        assert.fail('The first description returned before its delegated answer');
      })]);
      assert.equal(Number(uses.get()?.count), used);
      whileAnswering = undefined;
      observedAt += 1;
      assert.deepEqual(await result.describe({signal}), description);
      const confirmed = clocks.all(new Date(observedAt).toISOString());
      assert.equal(confirmed.length, 1, 'the later description advances the original publication clock');
      assert.equal(Number(uses.get()?.count), used + 1);
      release.resolve();
      assert.deepEqual(await earlier, description);
      assert.deepEqual(clocks.all(new Date(observedAt).toISOString()), confirmed);
      assert.equal(Number(uses.get()?.count), used + 2);
      assert.deepEqual(attempts.all(), existingAttempts);
      assert.deepEqual(calls, ['result/answer', 'result/answer']);
    } finally {
      release.resolve();
      await earlier.catch(() => {});
      saved.close();
    }
    fixture.passed();
  });

  test(`${mode}: the original Result description outlives payload availability`, async t => {
    const wallClock = Date.now;
    let observedAt: number | undefined;
    t.mock.method(Date, 'now', () => observedAt ?? wallClock());
    const fixture = await openCombinedControl(t, mode);
    const run = await fixture.client.run(program);
    await stoppedRun(run);
    const result = run.result('answer');
    const databasePath = join(fixture.directory, 'state/client.sqlite3');
    const journal = new DatabaseSync(databasePath, {readOnly: true});
    try {
      const readEffects = journal.prepare(`SELECT namespace, record_key, revision, body
        FROM actql_records WHERE namespace IN ('manifest_read_grant_use', 'delivery_attempt', 'trusted_clock')
        ORDER BY namespace, record_key`);
      const before = readEffects.all();
      for (const limits of [{maxWireBytes: 1}, {maxNodes: 1}, {maxDepth: 1}]) {
        await assert.rejects(result.describe(limits), {code: 'ResultDescriptionTooLarge'});
        assert.deepEqual(readEffects.all(), before);
      }
    } finally {
      journal.close();
    }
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

    const saved = new DatabaseSync(databasePath, {readOnly: true});
    try {
      const [retention, unexpected] = saved.prepare(`SELECT policy.body
        FROM actql_records manifest JOIN actql_records policy ON policy.namespace = 'publication_contract'
          AND policy.record_key = json_extract(CAST(manifest.body AS TEXT), '$.results.answer.effective_retention_policy_cid')
        WHERE manifest.namespace = 'publication_contract'
          AND json_extract(CAST(manifest.body AS TEXT), '$.version') = 'actql-result-manifest/0.1'
          AND json_extract(CAST(manifest.body AS TEXT), '$.run_definition_cid') = ?
          AND json_extract(CAST(manifest.body AS TEXT), '$.results.answer.result_artifact_cid') = ?`)
        .all(run.ref.runDefinitionCid, original.resultArtifactCid);
      assert.ok(retention?.body instanceof Uint8Array);
      assert.equal(unexpected, undefined);
      const policy = JSON.parse(Buffer.from(retention.body).toString('utf8'));
      const payloadExpiry = Date.parse(policy.available_until);
      const metadataDeleteBy = Date.parse(policy.metadata_delete_by);
      assert.ok(Number.isFinite(payloadExpiry) && payloadExpiry + 1 < metadataDeleteBy - 1);
      const at = payloadExpiry + 1;
      observedAt = at;
      const state = await run.status();
      const afterGrant = at + 3_600_001;
      assert.ok(afterGrant < metadataDeleteBy);
      const readEffects = saved.prepare(`SELECT namespace, record_key, revision, body
        FROM actql_records WHERE namespace IN ('manifest_read_grant_use', 'delivery_attempt', 'trusted_clock')
        ORDER BY namespace, record_key`);
      const readVersion = saved.prepare('PRAGMA data_version');
      const iterate = StatementSync.prototype.iterate;
      const clockRefusal = mode === 'local' ? 'InvalidResultAccessClock' : 'ClientHostFailure';
      for (const {namespace, acceptedAt, afterRead, code} of [
        {namespace: 'public_index', acceptedAt: at, afterRead: at - 1, code: clockRefusal},
        {namespace: 'committed_result', acceptedAt: at, afterRead: afterGrant, code: 'ResultAccessDenied'},
        {namespace: 'committed_result', acceptedAt: metadataDeleteBy - 1,
          afterRead: metadataDeleteBy, code: 'ResultDescriptionUnavailable'},
        {namespace: 'public_index', acceptedAt: at, afterRead: at + 1, code: undefined},
      ]) {
        observedAt = acceptedAt;
        const effects = readEffects.all();
        const before = readVersion.get();
        let crossed = false;
        const fault = t.mock.method(StatementSync.prototype, 'iterate', function(this: StatementSync,
          ...args: Parameters<StatementSync['iterate']>) {
          const rows = Reflect.apply(iterate, this, args);
          if (!crossed && args.includes(namespace)) {
            const next = rows.next.bind(rows);
            rows.next = (...input: Parameters<typeof rows.next>) => {
              const item = next(...input);
              if (!item.done) {
                crossed = true;
                observedAt = afterRead;
              }
              return item;
            };
          }
          return rows;
        });
        try {
          if (code === undefined) {
            assert.deepEqual(await result.describe(), original);
            const rows = readEffects.all();
            const uses = (records: typeof rows) => records.filter(row => row.namespace === 'manifest_read_grant_use');
            assert.equal(uses(rows).length, uses(effects).length + 1);
            const accepted = rows.find(row => row.namespace === 'trusted_clock' && row.record_key === policy.clock_contract_cid);
            assert.ok(accepted?.body instanceof Uint8Array);
            assert.equal(Buffer.from(accepted.body).toString('utf8'), new Date(acceptedAt).toISOString());
          } else {
            await assert.rejects(result.describe(), {code});
            assert.deepEqual(readEffects.all(), effects);
            assert.deepEqual(readVersion.get(), before);
          }
          assert.equal(crossed, true);
        } finally {
          fault.mock.restore();
        }
      }

      const execute = StatementSync.prototype.run;
      for (const {acceptedAt, afterUse, code} of [
        {acceptedAt: at, afterUse: at - 1, code: clockRefusal},
        {acceptedAt: at, afterUse: afterGrant, code: 'ResultAccessDenied'},
        {acceptedAt: metadataDeleteBy - 1, afterUse: metadataDeleteBy, code: 'ResultDescriptionUnavailable'},
      ]) {
        observedAt = acceptedAt;
        const effects = readEffects.all();
        const before = readVersion.get();
        let stagedUse = false;
        const staged = t.mock.method(StatementSync.prototype, 'run', function(this: StatementSync,
          ...args: Parameters<StatementSync['run']>) {
          const written = Reflect.apply(execute, this, args);
          const first = args[0];
          const namespace = typeof first === 'object' && first !== null && '?1' in first ? first['?1'] : first;
          if (namespace === 'manifest_read_grant_use') {
            stagedUse = true;
            observedAt = afterUse;
          }
          return written;
        });
        try {
          await assert.rejects(result.describe(), {code});
          assert.equal(stagedUse, true);
          assert.deepEqual(readEffects.all(), effects);
          assert.deepEqual(readVersion.get(), before);
        } finally {
          staged.mock.restore();
        }
      }

      observedAt = at;
      assert.deepEqual(await result.describe(), original);
      await assert.rejects(result.all(), {code: 'ResultUnavailable', rowsYielded: 0});
      observedAt = metadataDeleteBy - 1;
      assert.deepEqual(await result.describe(), original);
      const dataVersion = saved.prepare('PRAGMA data_version');
      const clock = saved.prepare(`SELECT record_key, revision, body FROM actql_records
        WHERE namespace = 'trusted_clock' AND CAST(body AS TEXT) = ?`);
      const canonicalTime = new Date(observedAt).toISOString();
      const [confirmedClock, extraClock] = clock.all(canonicalTime);
      assert.ok(confirmedClock?.body instanceof Uint8Array);
      assert.equal(typeof confirmedClock.record_key, 'string');
      assert.equal(extraClock, undefined);

      const beforeRefusals = dataVersion.get();
      observedAt = metadataDeleteBy - 2;
      await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
      assert.deepEqual(dataVersion.get(), beforeRefusals);
      observedAt = Date.UTC(10_000, 0, 1);
      await assert.rejects(result.describe(), {
        code: mode === 'local' ? 'InvalidResultAccessClock' : 'ResultDescriptionUnavailable',
      });
      assert.deepEqual(dataVersion.get(), beforeRefusals);

      observedAt = metadataDeleteBy - 1;
      const edit = new DatabaseSync(databasePath);
      try {
        const replaceClock = edit.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'trusted_clock' AND record_key = ?");
        const malformed = Buffer.from(confirmedClock.body);
        malformed[0] = 0xff;
        assert.equal(replaceClock.run(malformed, confirmedClock.record_key).changes, 1);
        try {
          const beforeMalformed = dataVersion.get();
          await assert.rejects(result.describe(), {code: 'ClientHostFailure'});
          assert.deepEqual(dataVersion.get(), beforeMalformed);
        } finally {
          assert.equal(replaceClock.run(confirmedClock.body, confirmedClock.record_key).changes, 1);
        }
      } finally {
        edit.close();
      }
      assert.deepEqual(await result.describe(), original);
      assert.deepEqual(clock.all(canonicalTime), [confirmedClock]);

      const before = dataVersion.get();
      observedAt = metadataDeleteBy;
      await assert.rejects(result.describe(), {code: 'ResultDescriptionUnavailable'});
      assert.deepEqual(dataVersion.get(), before);
      observedAt = metadataDeleteBy - 1;
      const observed = await run.status();
      assert.equal(observed.run_id, state.run_id);
      assert.equal(observed.revision, state.revision);
      assert.deepEqual(observed.control, state.control);
    } finally {
      saved.close();
    }
    fixture.passed();
  });

  test(`${mode}: Result description recovers the same publication after a Store read failure`, async t => {
    const scratch = await controlScratch(t);
    const accountFile = await adoptValuesHost(join(scratch.path, 'host'), {
      configuredHttps: mode === 'remote', resultNames: ['answer', 'unpublished'],
      readAnsweringAuthorities: ['reader'], delegateResult: true,
    });
    let rejectReadOf: RunReference | undefined;
    let refused = 0;
    const fixture = await openCombinedControl(t, mode, {
      scratch, accountFile, realization: 'source-free-values',
      decide(view) {
        if (rejectReadOf !== undefined) {
          assert.equal(view.subjectArtifactCid, rejectReadOf.runDefinitionCid);
          assert.equal(view.subject.context_cid, rejectReadOf.authorityScopeCid);
          assert.equal(view.tuple.resource, 'result/answer');
          assert.equal(view.tuple.operation, 'read');
          refused++;
        }
        return {decision: rejectReadOf === undefined ? 'permit' : 'reject', authority: 'reader',
          subject: view.subject, claims: []};
      },
    });
    const run = await fixture.client.run(program);
    const state = await stoppedRun(run);
    const result = run.result('answer');
    const description = await result.describe();
    const path = join(fixture.directory, 'state/client.sqlite3');
    const journal = new DatabaseSync(path, {readOnly: true});
    t.after(() => journal.close());
    const publication = journal.prepare(`SELECT record_key, revision, body FROM actql_records
      WHERE namespace = 'public_index'`);
    const usage = journal.prepare(`SELECT record_key, revision, body FROM actql_records
      WHERE namespace = 'manifest_read_grant_use' ORDER BY record_key`);
    const [original, unexpected] = publication.all();
    assert.ok(original);
    assert.equal(unexpected, undefined);
    const {record_key: publicationKey} = original;
    assert.equal(typeof publicationKey, 'string');
    const attempts = journal.prepare("SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'delivery_attempt'");
    const iterate = StatementSync.prototype.iterate;
    const before = usage.all();
    let unavailableReads = 0;
    const observation = t.mock.method(StatementSync.prototype, 'iterate', function(this: StatementSync,
      ...args: Parameters<StatementSync['iterate']>) {
      if (args.includes('public_index') && args.includes(publicationKey)) {
        unavailableReads++;
        throw new Error('TEST_PUBLICATION_INDEX_READ_UNAVAILABLE');
      }
      return Reflect.apply(iterate, this, args);
    });
    try {
      await assert.rejects(result.describe(), {code: 'ResultDescriptionUnavailable'});
      assert.equal(unavailableReads, 1);
      assert.deepEqual(usage.all(), before);
      assert.deepEqual(publication.all(), [original]);
    } finally {
      observation.mock.restore();
    }

    assert.ok(original.body instanceof Uint8Array);
    const originalBody = Buffer.from(original.body);
    const malformed = Buffer.from(originalBody);
    malformed[0] = 0x21;
    const foreign = Buffer.from(originalBody.toString('utf8').replace(
      run.ref.runDefinitionCid, `sha256:${'f'.repeat(64)}`));
    assert.equal(foreign.length, originalBody.length);
    assert.notDeepEqual(foreign, originalBody);
    const edit = new DatabaseSync(path);
    try {
      const update = edit.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'public_index' AND record_key = ?");
      const version = journal.prepare('PRAGMA data_version');
      assert.equal(typeof original.revision, 'number');
      const remove = edit.prepare("DELETE FROM actql_records WHERE namespace = 'public_index' AND record_key = ?");
      const restore = edit.prepare(`INSERT INTO actql_records(namespace, record_key, revision, body)
        VALUES ('public_index', ?, ?, ?)`);
      const mark = edit.prepare(`INSERT INTO actql_records(namespace, record_key, revision, body)
        VALUES ('metadata_deletion_fences', ?, ?, ?)`);
      const clear = edit.prepare("DELETE FROM actql_records WHERE namespace = 'metadata_deletion_fences' AND record_key = ?");
      assert.equal(remove.run(publicationKey).changes, 1);
      try {
        assert.deepEqual(publication.all(), []);
        const withoutIndex = version.get();
        await assert.rejects(result.describe(), {code: 'ResultDescriptionUnavailable'});
        assert.deepEqual(version.get(), withoutIndex);
        assert.deepEqual(publication.all(), []);

        // Exercise the reader against both persisted reclamation generations.
        for (const {revision, retired, runCid, code} of [
          {revision: 0, retired: 0, runCid: run.ref.runDefinitionCid, code: 'ResultDescriptionUnavailable'},
          {revision: 1, retired: 1, runCid: `sha256:${'f'.repeat(64)}`, code: 'ResultDescriptionUnavailable'},
          {revision: 1, retired: 1, runCid: run.ref.runDefinitionCid, code: 'ResultAccessDenied'},
        ]) {
          const marker = Buffer.from(JSON.stringify({metadata_key: publicationKey, retired, run_cid: runCid}));
          assert.equal(mark.run(publicationKey, revision, marker).changes, 1);
          try {
            const withMarker = version.get();
            await assert.rejects(result.describe(), {code});
            assert.deepEqual(version.get(), withMarker);
            assert.deepEqual(publication.all(), []);
            assert.deepEqual(usage.all(), before);
          } finally {
            assert.equal(clear.run(publicationKey).changes, 1);
          }
        }
      } finally {
        assert.equal(restore.run(publicationKey, original.revision, originalBody).changes, 1);
      }
      for (const body of [malformed, foreign]) {
        assert.equal(update.run(body, publicationKey).changes, 1);
        try {
          const before = version.get();
          await assert.rejects(result.describe(), {code: 'ResultDescriptionUnavailable'});
          assert.deepEqual(version.get(), before);
        } finally {
          assert.equal(update.run(originalBody, publicationKey).changes, 1);
        }
      }
    } finally {
      edit.close();
    }

    await assert.rejects(run.result('unpublished').describe(), {code: 'ResultAccessDenied'});
    assert.deepEqual(usage.all(), before);
    assert.deepEqual(await result.describe(), description);
    assert.equal(usage.all().length, before.length + 1);
    assert.deepEqual(publication.all(), [original]);
    assert.equal(attempts.get()?.count, 0);
    assert.equal((await run.status()).revision, state.revision);

    const failedProgram = structuredClone(program);
    failedProgram.stages[0].steps.push({filter: '1 / (id - id) > 0', as: 'empty'});
    failedProgram.stages[0].results.rows.from = 'empty';
    const failed = await fixture.client.run(failedProgram);
    const stopped = await failed.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
    assert.equal(stopped.status, 'failed');
    assert.equal(stopped.control?.physical_stop, 'confirmed');
    assert.notDeepEqual(failed.ref, run.ref);
    const version = journal.prepare('PRAGMA data_version');
    const beforeDenial = version.get();
    const priorUses = usage.all();
    const failedResult = failed.result('answer');
    await assert.rejects(failedResult.describe(), {code: 'ResultAccessDenied'});
    assert.deepEqual(version.get(), beforeDenial);
    assert.deepEqual(publication.all(), [original]);
    assert.deepEqual(usage.all(), priorUses);
    assert.equal(attempts.get()?.count, 0);
    const after = await failed.status();
    assert.equal(after.run_id, stopped.run_id);
    assert.deepEqual(after.control, stopped.control);
    assert.equal(after.result_available, false);
    await assert.rejects(failedResult.all(), {code: 'ResultUnavailable', rowsYielded: 0});

    rejectReadOf = failed.ref;
    const deniedVersion = version.get();
    let protectedReads = 0;
    const deniedObservation = t.mock.method(StatementSync.prototype, 'iterate', function(this: StatementSync,
      ...args: Parameters<StatementSync['iterate']>) {
      if (args.includes('public_index') || args.includes('metadata_deletion_fences')) protectedReads++;
      return Reflect.apply(iterate, this, args);
    });
    try {
      await assert.rejects(failedResult.describe(), {code: 'ResultAccessDenied'});
      await assert.rejects(failedResult.all(), {code: 'ResultAccessDenied', rowsYielded: 0});
      assert.ok(refused > 0);
      assert.equal(protectedReads, 0);
      assert.deepEqual(version.get(), deniedVersion);
      assert.deepEqual(usage.all(), priorUses);
      assert.equal(attempts.get()?.count, 0);
    } finally {
      deniedObservation.mock.restore();
      rejectReadOf = undefined;
    }
    assert.deepEqual(await result.all(), [{id: 1}, {id: 2}]);
    fixture.passed();
  });

  test(`${mode}: reopening a Host recovers the original Result after a description COMMIT fault`, async t => {
    const scratch = await controlScratch(t);
    const directory = join(scratch.path, 'host');
    const accountFile = await adoptValuesHost(directory, {resultNames: ['answer']});
    const path = join(directory, 'state/client.sqlite3');
    let reference: RunReference;
    let revision: number;
    let description: ResultDescription;
    let original: unknown[];
    let previousUses: unknown[];
    for (const outcome of ['refused', 'reply lost', 'reopened'] as const) {
      await t.test(outcome, async phase => {
        const {client} = await openCombinedControl(phase, mode, {
          scratch, accountFile, realization: 'source-free-values',
        });
        const run = outcome === 'refused' ? await client.run(program) : await client.attach(reference);
        if (outcome === 'refused') {
          reference = run.ref;
          revision = (await stoppedRun(run)).revision;
        }
        const result = run.result('answer');
        const journal = new DatabaseSync(path, {readOnly: true});
        phase.after(() => journal.close());
        const publications = journal.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'public_index'");
        const uses = journal.prepare(`SELECT record_key, revision, body FROM actql_records
          WHERE namespace = 'manifest_read_grant_use' ORDER BY record_key`);
        if (outcome === 'refused') {
          original = publications.all();
          assert.equal(original.length, 1);
          previousUses = uses.all();
          assert.equal(previousUses.length, 0);
        }
        assert.deepEqual(run.ref, reference);
        assert.equal((await run.status()).revision, revision);
        assert.deepEqual(publications.all(), original);
        assert.deepEqual(uses.all(), previousUses);

        const observed = await result.describe();
        if (outcome === 'refused') description = observed;
        else assert.deepEqual(observed, description);
        const before = uses.all();
        assert.equal(before.length, previousUses.length + 1);
        if (outcome !== 'reopened') {
          const exec = DatabaseSync.prototype.exec;
          let faulted = false;
          const fault = phase.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
            if (!faulted && sql === 'COMMIT' && this.location('main') === path &&
                this.prepare(uses.sourceSQL).all().length === before.length + 1) {
              faulted = true;
              if (outcome === 'reply lost') Reflect.apply(exec, this, [sql]);
              throw new Error('TEST_DESCRIPTION_COMMIT_UNCONFIRMED');
            }
            return Reflect.apply(exec, this, [sql]);
          });
          try {
            await assert.rejects(result.describe(), {code: 'ResultDescriptionUnavailable'});
            assert.equal(faulted, true);
          } finally {
            fault.mock.restore();
          }
        }
        previousUses = uses.all();
        if (outcome === 'reply lost') {
          assert.equal(previousUses.length, before.length + 1);
          for (const row of before) assert.ok(previousUses.some(saved => isDeepStrictEqual(saved, row)));
        } else {
          assert.deepEqual(previousUses, before);
        }
        assert.deepEqual(publications.all(), original);
        const attempts = journal.prepare("SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'delivery_attempt'");
        assert.equal(attempts.get()?.count, 0);
      });
    }
    scratch.passed();
  });

  test(`${mode}: combined wait holds the same revision until its deadline`, async t => {
    const fixture = await openCombinedControl(t, mode);
    const run = await fixture.client.run(program);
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
    const fixture = await openCombinedControl(t, mode);
    const run = await fixture.client.run(program);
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
    const fixture = await openCombinedControl(t, mode);
    const run = await fixture.client.run(program);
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
        const run = await client.run(JSON.parse(program));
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
  const fixture = await openCombinedControl(t, 'remote', {scratch, accountFile, realization: 'source-free-values'});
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
  const fixture = await openCombinedControl(t, 'remote');
  const run = await fixture.client.run(program);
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
  const fixture = await openCombinedControl(t, 'remote', {scratch, accountFile, realization: 'duckdb-acquired',
    observe: (name, details) => {
      if (name === 'physical_start_reserved') started = details.ref;
    }});
  const journal = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
  t.after(() => journal.close());
  const readOriginalRows = () => journal.prepare(`
    SELECT namespace, record_key, revision, CAST(body AS TEXT) AS body
    FROM actql_records WHERE namespace IN ('client_runs', 'client_cancellations')
    ORDER BY namespace, record_key`).all();
  const signal = AbortSignal.timeout(12_000);
  const requestId = 'uncommitted-cancellation';
  const submissionRef = fixture.client.newSubmission({nonce: requestId});
  const identity = operation === 'run.cancel()' ? {submissionRef} : {requestId};
  const submit = fixture.client.run('FROM control.records |> SELECT id |> ORDER BY id |> RESULT answer',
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
    const pendingRows = readOriginalRows();
    assert.equal(pendingRows.length, 1);
    const original = pendingRows[0]!;
    assert.equal(original.namespace, 'client_runs');
    assert.equal(original.revision, pending.control.revision);
    assert.ok(typeof original.body === 'string');
    const enteredSource = JSON.parse(JSON.parse(original.body).source_progress);
    assert.deepEqual(enteredSource, [[0, 0, null, 'started_unconfirmed', String(original.revision)]]);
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
    assert.deepEqual(readOriginalRows(), pendingRows);
    t.diagnostic('Observed the original Run after one refused cancellation COMMIT');
    continueSource.resolve();
    assert.deepEqual((await submit).ref, run.ref);
    const completed = await run.wait({signal});
    assert.equal(completed.status, 'succeeded');
    const completedRows = readOriginalRows();
    assert.equal(completedRows.length, 1);
    const saved = completedRows[0]!;
    assert.equal(saved.namespace, 'client_runs');
    assert.equal(saved.record_key, original.record_key);
    assert.ok(typeof saved.body === 'string');
    const receivedSource = JSON.parse(JSON.parse(saved.body).source_progress);
    const receiptRevision = pending.control.revision + 1;
    assert.deepEqual(receivedSource, [[0, 0, null, 'received', String(receiptRevision)]]);
    assert.equal(saved.revision, receiptRevision + 1);
    assert.deepEqual(completed.control, {revision: saved.revision,
      cancellation_requested: false, physical_stop: 'confirmed'});
    assert.deepEqual((await run.status({signal})).control, completed.control);
    assert.deepEqual(readOriginalRows(), completedRows);
    assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
    await fixture.client.close();
    fixture.passed();
  } finally {armed = false; continueSource.resolve();}
});
}

function verifyReadCharges(directory: string, reads: number, payloads: number) {
  const db = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
  try {
    const measured = db.prepare("SELECT count(*) AS n, sum(length(body)) AS bytes FROM actql_records WHERE namespace='client_local_read_evidence'").get()!;
    assert.equal(measured.n, reads);
    assert(Number(measured.bytes) > 0);
    const charge = db.prepare("SELECT sum(reserved_bytes) AS bytes, sum(reserved_objects) AS objects FROM actql_capacity WHERE namespace='client_local_read_evidence'").get()!;
    assert.equal(charge.bytes, measured.bytes);
    assert.equal(charge.objects, 0);
    assert.equal(db.prepare("SELECT sum(reserved_objects) AS n FROM actql_capacity WHERE namespace='publication_payload'").get()!.n, payloads);
  } finally {db.close();}
}

for (const mode of ['local', 'remote'] as const) {
  test(`${mode}: reading past eight deliveries leaves room for another Run`, async t => {
    const fixture = await openCombinedControl(t, mode);
    const {client, directory, endpoint} = fixture;
    const run = await client.run(program);
    const state = await run.wait();
    assert.equal(state.status, 'succeeded');
    const rows = [{id: 1}, {id: 2}];
    const result = run.result('answer');
    const prefix = result.rows();
    for await (const row of prefix) {
      assert.deepEqual(row, rows[0]);
      break;
    }
    assert.equal(prefix.state(), 'prefix');
    const attempt = await result.deliveryAttempt(prefix.attemptId);
    assert.equal(attempt.kind, 'found');
    assert.deepEqual(await result.deliveryAttempt(prefix.attemptId), attempt);
    for (let index = 0; index < 8; index++) assert.deepEqual(await result.all(), rows);
    verifyReadCharges(directory, 9, 1);
    await client.close();
    const {stdout} = await execFileAsync(process.execPath, ['--input-type=module', '--eval', `
      import assert from 'node:assert/strict';
      import {connect} from ${JSON.stringify(new URL('../../packages/sdk/index.mjs', import.meta.url).href)};
      import {connectLocal} from ${JSON.stringify(new URL('./fixtures/combined-control-host.mjs', import.meta.url).href)};
      const [directory, endpoint, original, program] = process.argv.slice(1);
      const client = endpoint
        ? await connect({mode: 'remote', endpoint, token: 'combined-control'})
        : await connectLocal({mode: 'local', owner: 'local', installation: {directory}});
      try {
        const ref = JSON.parse(original);
        const run = await client.attach(ref);
        assert.deepEqual(run.ref, ref);
        const rows = await run.result('answer').all();
        const next = await client.run(JSON.parse(program));
        assert.notDeepEqual(next.ref, ref);
        assert.equal((await next.wait()).status, 'succeeded');
        assert.deepEqual(await next.result('answer').all(), rows);
        console.log(JSON.stringify({pid: process.pid, runId: (await run.status()).run_id, rows}));
      } finally {await client.close();}
    `, directory, endpoint ?? '', JSON.stringify(run.ref), JSON.stringify(program)], {
      timeout: 30_000, env: endpoint ? {...process.env, NODE_EXTRA_CA_CERTS: join(directory, '../ca.crt')} : process.env,
    });
    const cold = JSON.parse(stdout);
    assert.notEqual(cold.pid, process.pid);
    assert.equal(cold.runId, state.run_id);
    assert.deepEqual(cold.rows, rows);
    verifyReadCharges(directory, 11, 2);
    fixture.passed();
  });
}

test('Native CLI: reading past eight deliveries leaves room for another Run', async t => {
  const scratch = await controlScratch(t);
  const directory = join(scratch.path, 'host');
  const cwd = join(directory, 'source');
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli);
  await adoptValuesHost(directory, {resultNames: ['answer']});
  const runtime = await nativeLocalAdoptionRuntimeForTest();
  const native = (...args: string[]) => execFileAsync(cli,
    ['--mode', 'local', '--config-root', cwd, '--config-file', 'config.json', ...args],
    {cwd, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}, timeout: 30_000});
  await writeFile(join(cwd, 'values.json'), JSON.stringify(program), {flag: 'wx'});
  async function submit(nonce: string) {
    const original = await native('new-submission', '--request-id', nonce);
    const file = nonce + '.json';
    await writeFile(join(cwd, file), original.stdout, {flag: 'wx'});
    const run = native('run', '--program-file', 'values.json', '--format', 'aql-json', '--json',
      '--submission-ref-file', file, '--request-id', nonce, '--operation-attempt-id', nonce);
    const state = JSON.parse((await run).stdout);
    assert.equal(state.status, 'succeeded');
    const lookup = JSON.parse((await native('lookup-submission', '--submission-ref-file', file)).stdout);
    assert.equal(lookup.phase, 'ready');
    assert.deepEqual(lookup.submissionRef, JSON.parse(original.stdout));
    await writeFile(join(cwd, nonce + '-ref.json'), JSON.stringify(lookup.ref), {flag: 'wx'});
    return {pid: run.child.pid, id: lookup.ref.runDefinitionCid, file, ref: nonce + '-ref.json'};
  }
  const first = await submit('read-evidence-original');
  const args = ['--submission-ref-file', first.file, '--ref-file', first.ref,
    '--result-name', 'answer', '--purpose', 'inspection'];
  const lookup = async () => JSON.parse((await native('delivery-attempt', ...args, '--attempt-id', 'read-0')).stdout);
  for (let index = 0; index < 10; index++) {
    const read = native('read', ...args, '--format', 'jsonl', '--attempt-id', 'read-' + index,
      '--max-output-bytes', '65536');
    assert.notEqual(read.child.pid, first.pid);
    assert.deepEqual((await read).stdout.trim().split('\n').map(line => JSON.parse(line)), [{id: 1}, {id: 2}]);
  }
  const delivery = await lookup();
  assert.equal(delivery.record.state, 'succeeded');
  assert.equal(delivery.attempt.run_definition_cid, first.id);
  assert.deepEqual(await lookup(), delivery);
  verifyReadCharges(directory, 10, 1);
  const next = await submit('read-evidence-next');
  assert.notEqual(next.id, first.id);
  verifyReadCharges(directory, 10, 2);
  scratch.passed();
});
