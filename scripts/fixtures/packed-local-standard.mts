// A fresh external consumer process, with neither source-tree resolution nor
// a substitute Host. Expected rows and columns are independent literals.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, readFile, readdir, rename, stat, writeFile} from 'node:fs/promises';
import {createRequire, registerHooks} from 'node:module';
import {resolve} from 'node:path';
import type {EmbeddedLocalOptions} from '@actql/node';
import type {Client, RunReference, SubmissionReference} from '@actql/sdk';

const require = createRequire(import.meta.url);
const local = createRequire(require.resolve('@actql/local-node'));
for (const resolver of [require, local]) {
  for (const name of ['@duckdb/node-api', '@duckdb/node-bindings']) {
    assert(resolver.resolve(name).startsWith(resolve('node_modules') + '/'), name);
  }
}
const physicalLoads: string[] = [];
const hook = registerHooks({resolve(specifier, context, next) {
  if (specifier.includes('@duckdb/') ||
      /duckdb\/node\/(?:host|session|physical-values|physical-appender|bounded-vector)\.mjs$/u.test(specifier)) {
    physicalLoads.push(specifier);
  }
  if (specifier === '@duckdb/node-api') throw Object.assign(
    Error("Cannot find package '@duckdb/node-api' in the incomplete test installation"),
    {code: 'ERR_MODULE_NOT_FOUND'},
  );
  return next(specifier, context);
}});
let networkCalls = 0;
globalThis.fetch = () => { networkCalls++; throw new Error('UnexpectedNetworkOnLocalRun'); };
const {connect, open} = await import('@actql/node');
const {openLocalHost, publishSource} = await import('@actql/local-node');
const {getSubmissionAttempt, getSubmissionOutcome} = await import('@actql/sdk');
const mode = process.argv[2];
const document = await readFile('values.json', 'utf8');
const options: EmbeddedLocalOptions = {mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory: resolve('state')}};
const host = await openLocalHost(options);
let client: Client | undefined;
let sibling: Client | undefined;
let submissionRef: SubmissionReference;
let ref: RunReference;
try {
  client = await host.connect();
  sibling = await host.connect();
  submissionRef = mode === 'restart'
    ? JSON.parse(await readFile('submission.json', 'utf8'))
    : client.newSubmission({nonce: 'standard-local'});
  if (mode !== 'restart') await writeFile('submission.json', JSON.stringify(submissionRef));
  const execution = mode === 'restart'
    ? await client.attach(JSON.parse(await readFile('run.json', 'utf8')) as RunReference)
    : await client.startSource(document, {format: 'json', submissionRef});
  ref = execution.ref;
  assert.equal(execution.profile.durability, 'durable');
  assert.equal((await execution.wait()).status, 'succeeded');
  const result = execution.result('answer');
  assert.deepEqual((await result.describe()).columns,
    [{name: 'id', contract: {type: 'number', nullable: false}}]);
  const reader = result.rows();
  assert.deepEqual(await Array.fromAsync(reader), [{id: 1}, {id: 2}]);
  assert.equal(reader.state(), 'complete');
  const complete = await result.deliveryAttempt(reader.attemptId);
  assert.equal(complete.kind, 'found');
  assert.ok(complete.record);
  assert.equal(complete.record.state, 'succeeded');
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.submissionRef, submissionRef);
  assert.deepEqual(lookup.admission.ref, execution.ref);
  if (mode !== 'restart') await writeFile('run.json', JSON.stringify(execution.ref));
  const prefix = result.rows();
  for await (const row of prefix) {
    assert.deepEqual(row, {id: 1});
    break;
  }
  assert.equal(prefix.state(), 'prefix');
  const cancelled = await result.deliveryAttempt(prefix.attemptId);
  assert.equal(cancelled.kind, 'found');
  assert.ok(cancelled.record);
  assert.equal(cancelled.record.state, 'cancelled');
  assert.equal((await execution.status()).status, 'succeeded');
  const paused = result.batches({maxBatchRows: 1});
  const iterator = paused[Symbol.asyncIterator]();
  assert.deepEqual((await iterator.next()).value, [{id: 1}]);
  await client.close();
  assert.deepEqual(await iterator.next(), {done: true, value: undefined});
  assert.equal(paused.rowsYielded(), 1);
  assert.deepEqual(await (await sibling.attach(execution.ref)).result('answer').all(),
    [{id: 1}, {id: 2}]);
} finally {
  try { await client?.close(); await sibling?.close(); }
  finally { await host.close(); }
}
const reopened = await connect(options);
try {
  const found = await reopened.lookupSubmission(submissionRef);
  assert.equal(found.kind, 'ready');
  assert.deepEqual(found.submissionRef, submissionRef);
  assert.deepEqual(found.admission.ref, ref);
  assert.deepEqual(await (await reopened.attach(found.admission.ref)).result('answer').all(),
    [{id: 1}, {id: 2}]);
  const repeated = await reopened.startSource(document, {format: 'json', submissionRef});
  assert.deepEqual(repeated.ref, ref);
  // A different input may not replace the original Submission or its Result.
  const changed = document.replace('"id": 2', '"id": 3');
  assert.notEqual(changed, document);
  const attemptRef = {operation: 'submit', attemptId: 'standard-local-changed-intent'};
  const input = {format: 'json', text: changed};
  const intent = JSON.stringify({intent: {input, kind: 'aql', parameters: null},
    version: 'actql-submitted-intent/0.1'});
  const intentCid = `sha256:${createHash('sha256').update(intent).digest('hex')}`;
  await assert.rejects(reopened.startSource(changed, {format: 'json', submissionRef,
    attemptId: attemptRef.attemptId}), (error: unknown) => {
    assert(error instanceof Error);
    assert.equal('code' in error && error.code, 'SubmissionConflict');
    assert.equal(error.cause, undefined);
    assert.deepEqual(getSubmissionAttempt(error), {kind: 'conflict', reason: 'intent',
      attemptRef, submissionRef, intentCid});
    assert.equal(getSubmissionOutcome(error), undefined);
    return true;
  });
  assert.deepEqual(await reopened.lookupSubmission(submissionRef), found);
} finally { await reopened.close(); }
assert.equal(networkCalls, 0, 'Local Values and retained Results must not use the network');
assert.deepEqual(physicalLoads, [], 'unselected DuckDB must not be resolved or loaded');

// The explicit loader owes a dependency error when the same missing driver
// is selected. The adopted Values work above never crossed that boundary.
try {
  const duckdbRuntime = new URL('./adapters/connectors/duckdb/node/native-runtime.mjs',
    import.meta.resolve('@actql/local-node'));
  const {loadDuckDBCooperativeRuntime}: typeof import('../../adapters/connectors/duckdb/node/native-runtime.mjs') =
    await import(duckdbRuntime.href);
  await assert.rejects(loadDuckDBCooperativeRuntime(), (issue: unknown) => {
    assert(issue instanceof Error);
    assert.equal('code' in issue && issue.code, 'DuckDBDependencyUnavailable');
    assert.match(issue.message, /reinstall the standard Node package/u);
    assert(issue.cause instanceof Error);
    assert.equal('code' in issue.cause && issue.cause.code, 'ERR_MODULE_NOT_FOUND');
    return true;
  });
  assert.deepEqual(physicalLoads, ['@duckdb/node-api']);
  assert.equal(networkCalls, 0, 'missing DuckDB must not use the network');
} finally {hook.deregister();}
console.log('Packed standard Local: adopted Values, Result, close, attach and explicit missing-driver refusal passed');

if (mode === 'initial') {
  const consumerRoot = process.cwd();
  const data = {small: 'id,name\n1,A\n2,B\n3,C\n', other: 'id,name\n4,D\n5,E\n'};
  const expected = {small: [{id: '1', name: 'A'}, {id: '2', name: 'B'}, {id: '3', name: 'C'}],
    other: [{id: '4', name: 'D'}, {id: '5', name: 'E'}]};
  for (const selection of [['small'], ['small', 'other']] as const) {
    const directory = resolve(consumerRoot, 'csv-project-' + selection.length);
    const originalIssueProject = selection.length === 1;
    const files = selection.map(resource => ({
      path: resource + '.csv', bytes: Buffer.from(data[resource]), media_type: 'text/csv',
    }));
    if (!originalIssueProject) {
      files.push(
        {path: 'txt', bytes: Buffer.from([0, 0xff, 1]), media_type: 'application/octet-stream'},
        {path: 'constructor', bytes: Buffer.from([1, 0xff, 0]), media_type: 'application/octet-stream'},
        {path: 'README.md', bytes: Buffer.from('original bytes\n'), media_type: 'text/markdown'},
      );
    }
    await mkdir(resolve(directory, 'data'), {recursive: true});
    await writeFile(resolve(directory, 'actql.config.json'), JSON.stringify({
      version: 'actql-config/0.1', connectors: './connectors.json',
      ...(originalIssueProject ? {model_tasks: './model-tasks.json'} : {}),
      state_dir: './.actql',
    }) + '\n', {flag: 'wx'});
    if (originalIssueProject) {
      await writeFile(resolve(directory, 'model-tasks.json'), JSON.stringify({
        version: 'actql-model-tasks/0.1', tasks: {}, providers: {},
      }) + '\n', {flag: 'wx'});
    }
    await writeFile(resolve(directory, 'connectors.json'), JSON.stringify({
      version: 'actql-connectors/0.1', connections: {local: {connector: 'local', root: './data',
        ...(originalIssueProject ? {} : {version: 'content'}),
        tables: Object.fromEntries(selection.map(resource => [resource, {
          path: resource + '.csv', key: ['id'], columns: {id: 'int64', name: 'string'},
        }]))}},
    }) + '\n', {flag: 'wx'});
    for (const {path, bytes} of files) {
      await writeFile(resolve(directory, 'data', path), bytes, {flag: 'wx'});
    }
    const stateDirectory = resolve(directory, '.actql');
    await assert.rejects(stat(stateDirectory), {code: 'ENOENT'});
    await publishSource({directory: stateDirectory, projectDirectory: directory});
    process.chdir(directory);
    try {
      const project = await connect({mode: 'local', installation: {directory: '.actql'}});
      try {
        for (const resource of selection) {
          const program = 'SELECT id, name FROM local.' + resource + ' ORDER BY id';
          const outcome = await project.check(program, {format: 'sql', kind: 'text', scope: 'bound_input'});
          assert.equal(outcome.outcome, 'completed');
          assert.equal(outcome.report.verdict, 'verified', JSON.stringify({resource, outcome}));
          const result = await project.sql(program);
          assert.deepEqual(await result.all(), expected[resource]);
          assert.deepEqual((await result.describe()).columns, [
            {name: 'id', contract: {type: 'int64', nullable: false}},
            {name: 'name', contract: {type: 'string', nullable: false}},
          ]);
        }
        const columns = originalIssueProject ? 'path' : 'path, media_type, size_bytes, version';
        const listing = await project.aql('FROM LIST_FILES(local) |> SELECT ' + columns + ' |> ORDER BY path');
        const expectedListing = files.map(({path, bytes, media_type}) => originalIssueProject ? {path} : {
          path, media_type, size_bytes: bytes.length, version: 'sha256:' + createHash('sha256').update(bytes).digest('hex'),
        });
        assert.deepEqual(await listing.all(), expectedListing.sort((a, b) => a.path < b.path ? -1 : a.path > b.path ? 1 : 0));
        if (!originalIssueProject) {
          const path = 'README.md';
          const file = files.find(file => file.path === path)!;
          const content = await project.sql('SELECT c.path, c.version, c.media_type, c.content ' +
            "FROM LIST_FILES(local, glob => 'README.md') AS f " +
            'JOIN local.contents AS c ON f.resource = c.resource AND f.version = c.version');
          const rows = await content.all();
          assert.equal(rows.length, 1);
          assert.deepEqual([rows[0].path, rows[0].version, rows[0].media_type],
            [path, 'sha256:' + createHash('sha256').update(file.bytes).digest('hex'), file.media_type]);
          const reference = rows[0].content as {$actql_ref: string; metadata: {content_cid: string; size_bytes: number; media_type: string}};
          assert.equal(reference.$actql_ref, 'content');
          assert.deepEqual([reference.metadata.content_cid, reference.metadata.size_bytes, reference.metadata.media_type],
            [rows[0].version, file.bytes.length, file.media_type]);
        }
        if (originalIssueProject) {
          const csv = resolve('data', 'small.csv');
          const writeGeneration = async (contents: string) => {
            const replacement = resolve('small.csv.next');
            await writeFile(replacement, contents, {flag: 'wx'});
            await rename(replacement, csv);
          };
          for (const count of [255, 256, 257]) {
            const rows = Array.from({length: count}, (_, offset) =>
              ({id: String(offset + 1), name: 'A'}));
            const wire = 'id,name\n' + rows.map(row => row.id + ',' + row.name + '\n').join('');
            await writeGeneration(wire);
            const sql = 'SELECT id, name FROM local.small ORDER BY id';
            const result = await project.sql(sql);
            assert.deepEqual(await result.all(), rows);
            if (count === 257) {
              const replacement = wire.replace('1,A\n', '1,B\n');
              assert.equal(replacement.length, wire.length);
              await writeGeneration(replacement);
              assert.deepEqual(await (await project.sql(sql)).all(), [{id: '1', name: 'B'}, ...rows.slice(1)]);
              assert.deepEqual(await result.all(), rows);
            }
          }
          await writeGeneration(data.small);
          // The physical reader visits all regular files, including filtered
          // ones. Isolate its former cumulative file bound from execution
          // limits on the materialized result of an unfiltered listing.
          const bulk = resolve('data', 'bulk');
          await mkdir(bulk);
          for (let index = 1; index <= 1_000; index++) {
            await writeFile(resolve(bulk, String(index) + '.txt'), '', {flag: 'wx'});
            if (index >= 998) {
              const result = await project.aql("FROM LIST_FILES(local, glob => '*.csv') |> SELECT path");
              assert.deepEqual(await result.all(), [{path: 'small.csv'}]);
            }
          }
        }
      } finally { await project.close(); }
      for (const {path, bytes} of files) {
        assert.deepEqual(await readFile(resolve('data', path)), bytes);
      }
    } finally { process.chdir(consumerRoot); }
  }
  assert.equal(networkCalls, 0);
  console.log('Packed Local CSV: fresh one- and two-table Projects checked and returned exact typed rows and first close');
}

if (mode === 'initial') {
  const consumerRoot = process.cwd();
  process.chdir(resolve(consumerRoot, 'source-mock'));
  try {
    const project = await connect({mode: 'local', profile: 'mock', installation: {directory: '.actql'}});
    try {
      const data = resolve('mock', 'data.json');
      const original = JSON.parse(await readFile(data, 'utf8'));
      const publish = async () => {
        const next = data + '.next';
        await writeFile(next, JSON.stringify(original), {flag: 'wx'});
        await rename(next, data);
      };
      for (const count of [99, 100, 101]) {
        const rows = Array.from({length: count}, (_, index) =>
          ({account_id: 'account-' + index, active_users: index, trend: 'down'}));
        original.snowflake.usage_30d.rows = rows;
        await publish();
        const sql = 'SELECT account_id, trend FROM snowflake.usage_30d';
        const result = await project.sql(sql);
        const expected = rows.map(({account_id, trend}) => ({account_id, trend}));
        const byId = (a: {account_id: string}, b: {account_id: string}) => a.account_id.localeCompare(b.account_id);
        assert.deepEqual((await result.all() as typeof expected).sort(byId), expected.sort(byId));
        if (count === 101) {
          rows[0].trend = 'flat';
          await publish();
          const latest = await project.sql(sql);
          const updated = rows.map(({account_id, trend}) => ({account_id, trend}));
          assert.deepEqual((await latest.all() as typeof updated).sort(byId), updated.sort(byId));
          assert.deepEqual((await result.all() as typeof expected).sort(byId), expected);
        }
      }
    } finally { await project.close(); }
  } finally { process.chdir(consumerRoot); }
}
