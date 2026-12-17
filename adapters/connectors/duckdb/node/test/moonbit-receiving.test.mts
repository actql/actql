import test from 'node:test';
import assert from 'node:assert/strict';
import { promisify } from 'node:util';
import { execFile } from 'node:child_process';
import { mkdir, mkdtemp, rm, readFile } from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { join } from 'node:path';
import { createHash } from 'node:crypto';
import { DuckDBInstance } from '@duckdb/node-api';
import { authorizeLocalDatabase } from '../session.mjs';
import { runNativeAcquisition, type NativeAcquisitionPort } from '../native-acquisition.mjs';
import { runBroadAcquisition, type BroadAcquisitionPort } from '../broad-acquisition.mjs';
import { matchesSourceAcquisition, releaseSourceAcquisition, type SourceChunk, type SourceParameters } from '../source-acquisition.mjs';
import {pinnedEngineContracts} from './pinned-engine-contracts.mjs';
import {fixtureSourceAccess} from '../../../../host-node/authorization-fixture.mjs';

import type {PhysicalScalar} from '../physical-values.mjs';

type ConformanceRuntime = Readonly<{
  create(): unknown;
  createGuarded(valueBytes: number, outputRows: number, nodes: number): unknown;
  sql(state: unknown, kind: number): string;
  parameter(state: unknown, kind: number, index: number): string;
  metadata(state: unknown, rows: number, fields: string, columns: string): boolean;
  begin(state: unknown, fields: string): unknown;
  accept(state: unknown, port: unknown, rows: number, columns: string): boolean;
  finish(state: unknown, port: unknown): boolean;
  cancel(state: unknown): void;
  ready(state: unknown): boolean;
  receiptIdentities(state: unknown): string;
  broadCreate(nodes: number): unknown;
  broadSql(state: unknown, metadata: boolean): string;
  broadParameter(state: unknown, index: number): string;
  broadMetadata(state: unknown, rows: number, fields: string, columns: string): boolean;
  broadBegin(state: unknown, fields: string): boolean;
  broadAccept(state: unknown, rows: number, columns: string): boolean;
  broadFinish(state: unknown): boolean;
  broadCancel(state: unknown): void;
  broadIdentity(state: unknown): string;
  broadResidual(state: unknown, ...args: [...string[], number]): string;
}>;

const root = fileURLToPath(new URL('../../../../..', import.meta.url));
const limits = { maxRows: 100, maxCells: 1000, maxTransportBytes: 100000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 10,
  memoryBytes: 128 * 1024 * 1024, threads: 1 };

function portFor(moon: ConformanceRuntime, state = moon.create()) {
  let receipt: unknown;
  const events: string[] = [];
  let readView: object | undefined;
  let metadataRows = 0;
  let metadataColumns: SourceChunk['columns'] = [[]];
  const owns = (view: object) => { if (readView) assert.equal(view, readView); else readView = view; };
  const requireAccepted = (accepted: boolean, phase: string) => {
    if (!accepted) throw new Error(`MoonBit rejected ${phase}`);
  };
  const port: NativeAcquisitionPort = {
    metadataStatement: () => ({
      sql: moon.sql(state, 0),
      parameters: [0, 1].map(index => JSON.parse(moon.parameter(state, 0, index)) as SourceParameters[number]),
    }),
    acceptMetadata(chunk, view) {
      owns(view); metadataRows += chunk.rowCount;
      metadataColumns = chunk.columns;
    },
    finishMetadata(fields, view) {
      owns(view);
      requireAccepted(moon.metadata(state, metadataRows, JSON.stringify(fields), JSON.stringify(metadataColumns)), 'metadata');
    },
    sourceStatement: () => {
      events.push('native');
      return {sql: moon.sql(state, 2), parameters: [JSON.parse(moon.parameter(state, 1, 0)) as SourceParameters[number]]};
    },
    beginReceipt(fields, view) {
      owns(view); receipt = moon.begin(state, JSON.stringify(fields));
    },
    acceptChunk(chunk, view) {
      owns(view); events.push('result-chunk');
      requireAccepted(moon.accept(state, receipt, chunk.rowCount, JSON.stringify(chunk.columns)), 'result chunk');
    },
    finishReceipt(view) {
      owns(view); requireAccepted(moon.finish(state, receipt), 'finish result');
    },
    abort(_error, view) { owns(view); moon.cancel(state); events.push('abort'); },
  };
  return { state, port, events };
}

function broadPortFor(moon: ConformanceRuntime, nodes = 9): {state: unknown; port: BroadAcquisitionPort} {
  const state = moon.broadCreate(nodes);
  let readView: object | undefined;
  let metadataRows = 0;
  const metadataColumns: PhysicalScalar[][] = [[]];
  const owns = (view: object) => { if (readView) assert.equal(view, readView); else readView = view; };
  const accepted = (value: boolean) => { if (!value) throw new Error('MoonBit rejected broad receipt'); };
  return { state, port: {
    metadataStatement: () => ({
      sql: moon.broadSql(state, true),
      parameters: [0, 1].map(index => JSON.parse(moon.broadParameter(state, index)) as SourceParameters[number]),
    }),
    acceptMetadata(chunk, view) {
      owns(view); metadataRows += chunk.rowCount;
      metadataColumns[0].push(...chunk.columns[0]);
    },
    finishMetadata(fields, view) {
      owns(view); accepted(moon.broadMetadata(state, metadataRows, JSON.stringify(fields), JSON.stringify(metadataColumns)));
    },
    scanSql: () => moon.broadSql(state, false),
    beginReceipt(fields, view) { owns(view); accepted(moon.broadBegin(state, JSON.stringify(fields))); },
    acceptChunk(chunk, view) {
      owns(view); assert.equal(moon.broadIdentity(state), 'null');
      accepted(moon.broadAccept(state, chunk.rowCount, JSON.stringify(chunk.columns)));
    },
    finishReceipt(view) { owns(view); accepted(moon.broadFinish(state)); return state; },
    abort(_error, view) { owns(view); moon.broadCancel(state); },
  } };
}

test('real Node callbacks admit every received value and preserve the selected row identity', async () => {
  await promisify(execFile)('moon', ['build', '--target', 'js', 'src/connectors/duckdb/conformance'], { cwd: root });
  const moon: ConformanceRuntime = await import(pathToFileURL(join(root, '_build/js/debug/build/connectors/duckdb/conformance/conformance.js')).href);
  // Reuse the engine's adopted fixed contract fixture, not an unadmitted newer
  // registry or expected values derived from execution output.
  const residualContracts = await pinnedEngineContracts(root);
  const base = join(root, '_build/duckdb-fixtures');
  await mkdir(base, { recursive: true });
  const directory = await mkdtemp(join(base, 'moon-receiving-'));
  try {
    const cases = [
      ['valid', 'CREATE TABLE records(id DOUBLE, amount DOUBLE)', 'INSERT INTO records VALUES (3,30),(1,NULL),(2,20)', true, '[{"id":3},{"id":2}]'],
      ['empty', 'CREATE TABLE records(id DOUBLE, amount DOUBLE)', undefined, true, '[]'],
      ['unused-invalid', 'CREATE TABLE records(id DOUBLE, amount DOUBLE)', "INSERT INTO records VALUES (3,30),(1,'Infinity'::DOUBLE)", false, '[{"id":3}]'],
      ['null-id', 'CREATE TABLE records(id DOUBLE, amount DOUBLE)', 'INSERT INTO records VALUES (NULL,30)', false, '[]'],
      ['selected-invalid', 'CREATE TABLE records(id DOUBLE, amount DOUBLE)', "INSERT INTO records VALUES ('Infinity'::DOUBLE,30)", false, null],
      ['view', 'CREATE VIEW records AS SELECT 3::DOUBLE AS id, 30::DOUBLE AS amount', undefined, false, null],
    ] as const;
    for (const [name, schema, insert, broadSucceeds, nativePreimage] of cases) {
      const path = join(directory, `${name}.duckdb`);
      const db = await DuckDBInstance.create(path);
      const connection = await db.connect();
      try { await connection.run(schema); if (insert) await connection.run(insert); }
      finally { connection.closeSync(); db.closeSync(); }
      const broad = broadPortFor(moon);
      const broadGrant = await authorizeLocalDatabase(path, fixtureSourceAccess);
      const broadRun = runBroadAcquisition(broadGrant, broad.port, limits);
      assert.equal(matchesSourceAcquisition(broadRun, broadGrant, broad.port, undefined), false);
      if (broadSucceeds) {
        const result = await broadRun;
        assert.equal(matchesSourceAcquisition(result, broadGrant, broad.port, result.value.readView), true);
        assert.equal(result.value.accepted === broad.state, true);
        const preimage = name === 'empty' ? '[]' : '[{"amount":30,"id":3},{"amount":null,"id":1},{"amount":20,"id":2}]';
        assert.equal(moon.broadIdentity(broad.state), `sha256:${createHash('sha256').update(preimage).digest('hex')}`);
        const outputPreimage = name === 'empty' ? '[]' : '[{"id":3},{"id":2}]';
        const outputCid = `sha256:${createHash('sha256').update(outputPreimage).digest('hex')}`;
        if (name !== 'empty') assert.equal(moon.broadResidual(broad.state, ...residualContracts, 1), 'null');
        // A failed residual cannot publish output or consume the retained input.
        for (let retry = 0; retry < 2; retry++) {
          assert.equal(moon.broadResidual(broad.state, ...residualContracts, 100), outputCid);
        }
        assert.equal(matchesSourceAcquisition(result, broadGrant, broad.port, result.value.readView), true);
        releaseSourceAcquisition(result);
        assert.equal(matchesSourceAcquisition(result, broadGrant, broad.port, result.value.readView), false);
      } else {
        await assert.rejects(broadRun, /MoonBit rejected broad/);
        assert.equal(moon.broadIdentity(broad.state), 'null');
      }
      await assert.rejects(runBroadAcquisition(await authorizeLocalDatabase(path, fixtureSourceAccess), broad.port, limits), /AttemptAlreadyStarted/);
      const received = portFor(moon);
      const run = runNativeAcquisition(await authorizeLocalDatabase(path, fixtureSourceAccess), received.port, limits);
      if (nativePreimage !== null) {
        await run;
        assert.equal(moon.ready(received.state), true, name);
        assert(received.events.includes('native'));
        const count = (JSON.parse(nativePreimage) as unknown[]).length;
        assert.deepEqual(JSON.parse(moon.receiptIdentities(received.state)), [[
          'sha256:' + createHash('sha256').update(nativePreimage).digest('hex'),
          Buffer.byteLength(nativePreimage),
          count * 2 + 1,
          count,
        ]]);
      } else {
        await assert.rejects(run, /MoonBit rejected/, name);
        assert.equal(moon.ready(received.state), false, name);
        assert.equal(received.events.includes('native'), name !== 'view');
        assert.equal(received.events.at(-1), 'abort');
        assert.equal(moon.receiptIdentities(received.state), 'null');
      }
    }
    const validGrant = await authorizeLocalDatabase(join(directory, 'valid.duckdb'), fixtureSourceAccess);
    const exhausted = broadPortFor(moon, 8);
    await assert.rejects(runBroadAcquisition(validGrant, exhausted.port, limits), /MoonBit rejected broad/);
    assert.equal(moon.broadIdentity(exhausted.state), 'null');
    for (const [valueBytes, outputRows, nodes] of [
      [7, 100, 1000], // A returned record needs eight bytes.
      [10000, 1, 1000], // Two returned rows exceed the logical output ceiling.
      [10000, 100, 3], // Two records with one scalar each require four nodes.
    ] as const) {
      const received = portFor(moon, moon.createGuarded(valueBytes, outputRows, nodes));
      await assert.rejects(runNativeAcquisition(validGrant, received.port, limits), /MoonBit rejected finish/);
      assert(received.events.includes('native'));
      assert.equal(received.events.at(-1), 'abort');
      assert.equal(moon.ready(received.state), false);
    }
  } finally { await rm(directory, { recursive: true, force: true }); }
});
