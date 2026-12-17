import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdir, mkdtemp, rm } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import { DuckDBInstance } from '@duckdb/node-api';
import { authorizeLocalDatabase } from '../session.mjs';
import { runNativeAcquisition, type NativeAcquisitionPort } from '../native-acquisition.mjs';
import { runBroadAcquisition, type BroadAcquisitionPort } from '../broad-acquisition.mjs';
import { matchesSourceAcquisition, releaseSourceAcquisition, type SourceAccounting, type SourceChunk, type SourceParameters } from '../source-acquisition.mjs';
import {fixtureSourceAccess} from '../../../../host-node/authorization-fixture.mjs';

type FixtureCommands = Readonly<{
  metadata: string; metadataParameters: SourceParameters;
  native: string; nativeParameters: SourceParameters;
}>;
type PendingFailure = Readonly<{
  code: string; cleanupPending: boolean;
  cleanupHandle: Readonly<{status(): {pending: boolean}; retry(): Promise<{pending: boolean}>}>;
}>;

const root = fileURLToPath(new URL('../../../../..', import.meta.url));
const limits = Object.freeze({ maxRows: 100, maxCells: 1000, maxTransportBytes: 100000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 10,
  memoryBytes: 128 * 1024 * 1024, threads: 1 });

// This is a lifecycle test double, not the product MoonBit value verifier or
// an evidence issuer. Actual SQL comes from the MoonBit checked-query compiler.
function receiver(commands: FixtureCommands, options: {rejectRows?: boolean; abort?: AbortController; fields?: string[]} = {}) {
  const events: string[] = [];
  const received: SourceChunk[] = [];
  let view: object | undefined;
  const owns = (current: object) => { if (view) assert.equal(current, view); else view = current; };
  const port: NativeAcquisitionPort = {
    metadataStatement: () => ({
      sql: commands.metadata,
      parameters: commands.metadataParameters,
    }),
    acceptMetadata(chunk, current) {
      owns(current); events.push('metadata');
      assert.deepEqual(chunk.columns, [['BASE TABLE']]);
    },
    finishMetadata(fields, current) {
      owns(current); assert.deepEqual(fields.map(f => f.name), ['table_type']);
      events.push('metadata-finished');
    },
    sourceStatement: () => {
      events.push('native-command');
      return {sql: commands.native, parameters: commands.nativeParameters};
    },
    beginReceipt(fields, current) {
      owns(current); events.push('receipt-begin');
      assert.deepEqual(fields.map(f => f.name), options.fields ?? ['id']);
    },
    acceptChunk(chunk, current) {
      owns(current); events.push('receipt-chunk');
      if (options.rejectRows) throw new Error('receiver rejection');
      received.push(chunk);
    },
    finishReceipt(current) {
      owns(current); events.push('receipt-finished');
      options.abort?.abort();
      return Object.freeze({ received });
    },
    abort(_error, current) { owns(current); events.push('abort'); },
  };
  return { port, events, received };
}

test('generated native acquisition checks metadata and receives only selected rows on one read view', async () => {
  const { stdout } = await promisify(execFile)('moon', ['test', '--target', 'js',
    'src/query_integration/duckdb_native_transport_fixture_wbtest.mbt'], { cwd: root, maxBuffer: 2000000 });
  assert.match(stdout, /Total tests: 1, passed: 1, failed: 0/);
  const lines = stdout.split('\n').filter(line => line.startsWith('ACTQL_DUCKDB_NATIVE_FIXTURE '));
  assert.equal(lines.length, 1);
  const commands = JSON.parse(lines[0].slice('ACTQL_DUCKDB_NATIVE_FIXTURE '.length)) as FixtureCommands;
  const base = join(root, '_build/duckdb-fixtures');
  await mkdir(base, { recursive: true });
  const directory = await mkdtemp(join(base, 'native-read-'));
  try {
    const path = join(directory, 'source.duckdb');
    const instance = await DuckDBInstance.create(path);
    const connection = await instance.connect();
    try {
      await connection.run('CREATE TABLE records (id DOUBLE, amount DOUBLE)');
      await connection.run('INSERT INTO records VALUES (3, 30), (1, NULL), (2, 20)');
    } finally { connection.closeSync(); instance.closeSync(); }
    const grant = await authorizeLocalDatabase(path, fixtureSourceAccess);
    const good = receiver(commands);
    const accountingEvents: (string | boolean)[] = [];
    let charged = 0;
    const accounting: NonNullable<SourceAccounting> = {
      started() { accountingEvents.push('started'); },
      chargeTransfer(bytes) { charged += bytes; accountingEvents.push('charge'); },
      settled(confirmed) { accountingEvents.push(confirmed); },
    };
    const result = await runNativeAcquisition(grant, good.port, limits, undefined, accounting);
    const phases = result.value.diagnostics;
    assert(Object.isFrozen(phases));
    for (const milliseconds of Object.values(phases)) {
      assert(Number.isFinite(milliseconds) && milliseconds >= 0);
    }
    assert.equal(phases.nativeResultMilliseconds, result.value.native.milliseconds);
    assert(phases.bodyMilliseconds >= phases.metadataMilliseconds
      + phases.nativeResultMilliseconds);
    assert.equal(charged, result.usage.transportBytes);
    assert.equal(accountingEvents[0], 'started');
    assert.equal(accountingEvents.at(-1), true);
    assert(charged > result.value.native.transport.transportBytes); // Metadata is also charged.
    assert.equal(matchesSourceAcquisition(result, grant, good.port, result.value.readView), true);
    assert.equal(matchesSourceAcquisition({ ...result }, grant, good.port, result.value.readView), false);
    assert.equal(matchesSourceAcquisition(result, await authorizeLocalDatabase(path, fixtureSourceAccess), good.port, result.value.readView), false);
    assert.equal(matchesSourceAcquisition(result, grant, { ...good.port }, result.value.readView), false);
    assert.equal(matchesSourceAcquisition(result, grant, good.port, Object.freeze({})), false);
    assert.deepEqual(good.received[0].columns,
      [['4008000000000000', '4000000000000000']]);
    assert(good.events.indexOf('metadata-finished') < good.events.indexOf('native-command'));
    assert.equal(result.value.native.transport.rows, 2);
    assert.equal(result.value.native.transport.cells, 2);
    // Metadata is counted separately in the session, not hidden in a row receipt.
    assert.equal(result.usage.rows, 3);
    assert.equal(result.usage.statements, 2);
    const broad = receiver(commands, {fields: ['amount', 'id']});
    const broadPort: BroadAcquisitionPort = {
      ...broad.port,
      scanSql: () => 'SELECT amount, id FROM main.records',
    };
    const beforeBroad = charged;
    const broadResult = await runBroadAcquisition(grant, broadPort, limits, undefined, accounting);
    assert.equal(charged - beforeBroad, broadResult.usage.transportBytes);
    assert.equal(broadResult.usage.statements, 2);
    assert.equal(accountingEvents.at(-1), true);
    // Rejection by the shared physical ledger occurs before a chunk reaches
    // the receiver. No receipt provenance is published after that failure.
    const denied = receiver(commands);
    const settlements: boolean[] = [];
    await assert.rejects(runNativeAcquisition(grant, denied.port, limits, undefined, {
      started() {},
      chargeTransfer() { throw new Error('physical ledger exhausted'); },
      settled(confirmed) { settlements.push(confirmed); },
    }), /physical ledger exhausted/);
    assert.deepEqual(denied.events, ['abort']);
    assert.deepEqual(settlements, [true]);
    // A caller deadline does not release the original read session's reserved
    // capacity while its receiver callback is still in flight.
    const pending = receiver(commands);
    const pendingAbort = new AbortController();
    let enter!: () => void;
    let release!: () => void;
    const entered = new Promise<void>(resolve => { enter = resolve; });
    const held = new Promise<void>(resolve => { release = resolve; });
    const pendingSettlements: boolean[] = [];
    const pendingPort: NativeAcquisitionPort = {
      ...pending.port,
      async acceptMetadata(chunk, view) {
        pending.port.acceptMetadata(chunk, view);
        enter();
        await held;
      },
    };
    const operation = runNativeAcquisition(grant, pendingPort,
      { ...limits, cancelWaitMs: 0 }, pendingAbort.signal, {
        started() {}, chargeTransfer() {},
        settled(confirmed) { pendingSettlements.push(confirmed); },
      });
    await entered;
    pendingAbort.abort();
    let pendingFailure!: PendingFailure;
    try {
      await assert.rejects(operation, error => {
        pendingFailure = error as PendingFailure;
        return (error as PendingFailure).code === 'Cancelled' && (error as PendingFailure).cleanupPending === true;
      });
      assert.deepEqual(pendingSettlements, [false]);
      assert.equal(pendingFailure.cleanupHandle.status().pending, true);
      assert(!pending.events.includes('native-command'));
    } finally { release(); }
    assert.equal((await pendingFailure.cleanupHandle.retry()).pending, false);
    assert.deepEqual(pendingSettlements, [false, true]);
    await assert.rejects(runNativeAcquisition(grant, good.port, limits), { code: 'AttemptAlreadyStarted' });
    const bad = receiver(commands, {rejectRows: true});
    await assert.rejects(runNativeAcquisition(grant, bad.port, limits), /receiver rejection/);
    assert(bad.events.includes('native-command'));
    assert.equal(bad.events.at(-1), 'abort');
    const controller = new AbortController();
    const cancelled = receiver(commands, {abort: controller});
    await assert.rejects(runNativeAcquisition(grant, cancelled.port, limits, controller.signal), { code: 'Cancelled' });
    assert(cancelled.events.includes('receipt-finished'));
    const exhausted = receiver(commands);
    await assert.rejects(runNativeAcquisition(grant, exhausted.port, { ...limits, maxRows: 2 }), { code: 'Rows' });
    assert.equal(exhausted.events.at(-1), 'abort');
    // A new attempt/read view can retry after all prior native resources close.
    const retry = await runNativeAcquisition(grant, receiver(commands).port, limits);
    assert.notEqual(retry.value.readView, result.value.readView);
    assert.equal(matchesSourceAcquisition(result, grant, good.port, retry.value.readView), false);
    // Failed/cancelled sibling attempts do not consume successful provenance.
    assert.equal(matchesSourceAcquisition(result, grant, good.port, result.value.readView), true);
    releaseSourceAcquisition(result);
    assert.equal(matchesSourceAcquisition(result, grant, good.port, result.value.readView), false);
    releaseSourceAcquisition(result);
    const emptyPath = join(directory, 'empty.duckdb');
    const emptyDB = await DuckDBInstance.create(emptyPath);
    const emptyConnection = await emptyDB.connect();
    try { await emptyConnection.run('CREATE TABLE records (id DOUBLE, amount DOUBLE)'); }
    finally { emptyConnection.closeSync(); emptyDB.closeSync(); }
    const empty = receiver(commands);
    const emptyResult = await runNativeAcquisition(await authorizeLocalDatabase(emptyPath, fixtureSourceAccess), empty.port, limits);
    assert.equal(emptyResult.value.native.transport.rows, 0);
    assert(Number.isFinite(emptyResult.value.diagnostics.nativeResultMilliseconds));
    assert.deepEqual(empty.received, []);
    assert(empty.events.includes('receipt-begin'));
  } finally { await rm(directory, { recursive: true, force: true }); }
});
