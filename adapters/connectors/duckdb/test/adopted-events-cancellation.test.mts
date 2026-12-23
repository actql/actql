import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {basename, join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import type {RunReference} from '../../../../packages/sdk/index.mjs';
import {canonicalText} from '../../../../scripts/check-canonical-json.mjs';
import {adoptNativeDuckDbSources} from '../../../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {controlScratch, openCombinedControl} from '../../../host-node/fixtures/combined-control-host.mjs';

const packageDirectory = fileURLToPath(new URL('../../../../packages/local-node/', import.meta.url));

for (const mode of ['local', 'remote'] as const) {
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
    const fixture = await openCombinedControl(t, mode, {scratch, accountFile, realization: 'duckdb-acquired',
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
}


for (const mode of ['local', 'remote'] as const) {
  test(`${mode}: refusing cancellation and lookup preserves the active Source and its Result`, async t => {
    const scratch = await controlScratch(t);
    const directory = join(scratch.path, 'host');
    const database = join(scratch.path, 'observed.duckdb');
    const require = createRequire(join(packageDirectory, 'package.json'));
    const {DuckDBInstance}: typeof import('@duckdb/node-api') = require('@duckdb/node-api');
    const original = await DuckDBInstance.create(database, {storage_compatibility_version: 'v1.0.0'});
    try {
      const connection = await original.connect();
      try {
        await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
        await connection.run('INSERT INTO records VALUES (1, 10), (2, 20), (3, 30)');
      } finally {connection.closeSync();}
    } finally {original.closeSync();}
    const accountFile = await adoptNativeDuckDbSources({directory, configuredHttps: mode === 'remote',
      sources: [{database, schema: 'main', table: 'records', alias: 'control.records'}],
      resultNames: ['main']}, packageDirectory);
    const account = await readFile(accountFile);
    const restricted = JSON.parse(account.toString('utf8'));
    restricted.entries = restricted.entries.filter((entry: {entry_id: string}) => entry.entry_id !== 'read-run');
    const withoutStatus = Buffer.from(canonicalText(restricted));
    let currentAccount = account;
    const started = Promise.withResolvers<RunReference>();
    const fixture = await openCombinedControl(t, mode, {scratch, accountFile, realization: 'duckdb-acquired',
      currentAccount: principal => principal === 'operator' ? currentAccount : undefined,
      observe(name, detail) {if (name === 'physical_start_reserved') started.resolve(detail.ref);}});
    const sourceOpened = Promise.withResolvers<void>(), returnSource = Promise.withResolvers<void>();
    const physicalDatabase = join(directory, basename(database));
    const create = DuckDBInstance.create;
    let opens = 0;
    t.mock.method(DuckDBInstance, 'create', async (...args: Parameters<typeof create>) => {
      const instance = await create.apply(DuckDBInstance, args);
      if (args[0] === physicalDatabase) {
        opens++;
        sourceOpened.resolve();
        await returnSource.promise;
      }
      return instance;
    });

    const signal = AbortSignal.timeout(15_000);
    const submission = fixture.client.startSource(
      'FROM control.records |> SELECT id |> ORDER BY id |> RESULT main',
      {format: 'aql-text', signal});
    try {
      await Promise.race([sourceOpened.promise, submission.then(() => {
        assert.fail('The Run settled before the physical Source returned');
      })]);
      const ref = await started.promise;
      const run = await fixture.client.attach(ref, {signal});
      const live = await run.status({signal});
      assert.equal(live.status, 'running');
      assert.ok(live.control);
      const cancelRef = {...ref, cancelId: 'refused-source-cancel', expectedRevision: live.control.revision};
      const attemptRef = {operation: 'cancel', attemptId: 'refused-source-attempt'};
      const [cancellation] = await Promise.allSettled([
        run.cancel({...cancelRef, attemptId: attemptRef.attemptId, signal}),
      ]);
      const [lookup] = await Promise.allSettled([run.lookupCancellation(cancelRef, {signal})]);
      if (mode === 'remote') {
        currentAccount = withoutStatus;
        await assert.rejects(run.status({signal}), {code: 'ClientConnectionDenied'});
        currentAccount = account;
      }
      assert.deepEqual((await run.status({signal})).control, live.control);
      returnSource.resolve();
      assert.deepEqual((await submission).ref, ref);
      const done = await run.wait({signal});
      assert.equal(done.status, 'succeeded', JSON.stringify(done));
      assert.equal(done.control?.physical_stop, 'confirmed');
      assert.deepEqual(await run.result('main').all({signal}), [{id: 1}, {id: 2}, {id: 3}]);
      assert.equal(opens, 1);
      assert.deepEqual(cancellation, {status: 'fulfilled', value: {kind: 'refused',
        reason: 'authorization', guarantee: 'attempt_uncommitted_unconsumed', cancelRef, attemptRef}});
      assert.ok(lookup?.status === 'rejected');
      assert.equal(lookup.reason.code, 'ClientCancellationDenied');
      fixture.passed();
    } finally {
      returnSource.resolve();
      await submission.catch(() => {});
    }
  });
}
