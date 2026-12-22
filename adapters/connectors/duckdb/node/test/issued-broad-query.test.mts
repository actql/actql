import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import {duckDBDebugConformanceUrl} from './moonbit-fixtures.mjs';
import { DuckDBInstance } from '@duckdb/node-api';
import { authorizeLocalDatabase } from '../session.mjs';
import { runBroadQuery } from '../broad-acquisition.mjs';
import {pinnedEngineContracts} from './pinned-engine-contracts.mjs';
import {issuedScalarFixtures, scalarSelectedRows} from './issued-scalar-fixture.mjs';
import {fixtureSourceAccess} from '../../../../host-node/authorization-fixture.mjs';

import type {BroadAcquisitionPort} from '../broad-acquisition.mjs';
import type {PrepareQuery} from '../settled-query.mjs';
import type {FixtureOptions, Requirement, RuntimeCreate} from './issued-query-fixture.mjs';

type FixtureBridge = PrepareQuery<BroadAcquisitionPort, unknown, unknown, [rows: number], string>;
type BridgeOptions = FixtureOptions & Readonly<{cancel?: AbortController}>;
type Inspection = {fixture?: unknown; chunks: number; completions: number};
type ObservationIds = readonly [issuer: string, attempt: string];
type FixtureRuntime = Readonly<{
  issuedBroadCreate: RuntimeCreate;
  issuedBroadAttempt(fixture: unknown): unknown;
  issuedBroadDocument(fixture: unknown): string;
  issuedBroadSql(fixture: unknown, metadata: boolean): string;
  issuedBroadParameter(fixture: unknown, index: number): string;
  issuedBroadMetadata(fixture: unknown, rows: number, fields: string, columns: string): boolean;
  issuedBroadBegin(fixture: unknown, fields: string): boolean;
  issuedBroadAccept(fixture: unknown, rows: number, columns: string): boolean;
  issuedBroadFinish(fixture: unknown): boolean;
  issuedBroadComplete(fixture: unknown, bytes: number): boolean;
  issuedBroadObservation(fixture: unknown): unknown;
  issuedBroadAbort(fixture: unknown): void;
  issuedBroadClose(fixture: unknown): void;
  issuedBroadBind(fixture: unknown, observation: unknown, rows: number): string;
  issuedBroadRequirement(fixture: unknown): string;
  issuedBroadIds(fixture: unknown): string;
}>;

const root = fileURLToPath(new URL('../../../../..', import.meta.url));
const limits = { maxRows: 100, maxCells: 1000, maxTransportBytes: 100000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 10,
  memoryBytes: 128 * 1024 * 1024, threads: 1 };
const canonical = (value: unknown): string => Array.isArray(value) ? `[${value.map(canonical).join(',')}]`
  : value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key => `${JSON.stringify(key)}:${canonical((value as Record<string, unknown>)[key])}`).join(',')}}`
    : JSON.stringify(value);
const hash = (value: unknown) => `sha256:${createHash('sha256').update(canonical(value)).digest('hex')}`;

// Independent composition from the static requirement and fixed expected rows.
// No product observation/record or returned database value is an oracle input.
function expectedObservation(requirement: Requirement, [issuer, attempt]: ObservationIds, scan: readonly unknown[], selected: readonly unknown[]) {
  const requirementCid = hash(requirement);
  const requestCid = hash(requirement.request);
  const scope = hash({ version: 'actql-query-scan-scope/0.1', source_ref: requirement.source_ref,
    source_contract_cid: requirement.source_contract_cid, resolved_request_cid: requestCid });
  const access = {
    scope_cid: hash({ version: 'actql-query-access-scope/0.1', requirement_cid: requirementCid,
      received_fields: ['amount', 'id'], received_rows_cid: hash(scan) }),
    provider_scope_cid: null, received_rows: scan.length, received_fields: ['amount', 'id'],
    received_bytes: Buffer.byteLength(canonical(scan)),
  };
  const output = { contract_cid: requirement.output_contract_cid, rows_cid: hash(selected), row_count: selected.length };
  const records = ['source_validation', 'filter', 'select'].map(role => hash({
    version: 'actql-query-process-evidence/0.1', issuer, attempt, requirement_cid: requirementCid,
    role, snapshot: null, scan_scope_cid: scope, actual_access: access, output,
  }));
  return { version: 'actql-query-observation/0.1', requirement_cid: requirementCid,
    owner: requirement.owner, source_ref: requirement.source_ref, source_contract_cid: requirement.source_contract_cid,
    parameter_values_cid: requirement.parameter_values_cid, resolved_request_cid: requestCid,
    snapshot: null, actual_access: access,
    coverage: { scope_cid: scope, complete: true, source_validation_evidence_cid: records[0],
      filter_evidence_cid: records[1], select_evidence_cid: records[2] }, output, retention: 'process' };
}

function realBridge(moon: FixtureRuntime, configuration: readonly string[], options: BridgeOptions, inspect: Inspection): FixtureBridge {
  return verify => {
    const fixture = moon.issuedBroadCreate(...configuration, options.outputRows ?? 100, verify);
    inspect.fixture = fixture;
    const attempt = moon.issuedBroadAttempt(fixture);
    const accepted = (ok: boolean, stage: string) => { if (!ok) throw new Error(`MoonBitBroadRejected: ${stage}`); };
    let view: object | undefined;
    const owns = (current: object) => {
      if (view === undefined) view = current;
      assert.equal(view, current);
      assert.equal(moon.issuedBroadDocument(fixture), 'null');
      assert.equal(verify(attempt), false);
    };
    return {
      attempt,
      port: {
        metadataStatement: () => ({
          sql: moon.issuedBroadSql(fixture, true),
          parameters: [0, 1].map(index => JSON.parse(moon.issuedBroadParameter(fixture, index))),
        }),
        acceptMetadata(chunk, current) {
          owns(current);
          accepted(moon.issuedBroadMetadata(fixture, chunk.rowCount, JSON.stringify(chunk.fields), JSON.stringify(chunk.columns)), 'metadata');
        },
        finishMetadata(_fields, current) { owns(current); },
        scanSql: () => moon.issuedBroadSql(fixture, false),
        beginReceipt(fields, current) { owns(current); accepted(moon.issuedBroadBegin(fixture, JSON.stringify(fields)), 'begin'); },
        acceptChunk(chunk, current) {
          owns(current); inspect.chunks++;
          accepted(moon.issuedBroadAccept(fixture, chunk.rowCount, JSON.stringify(chunk.columns)), 'admission');
        },
        finishReceipt(current) {
          owns(current); accepted(moon.issuedBroadFinish(fixture), 'receipt');
          if (options.early) assert.equal(moon.issuedBroadComplete(fixture, 1000000), false);
          options.cancel?.abort();
          return attempt;
        },
        abort() { moon.issuedBroadAbort(fixture); },
      },
      complete() {
        inspect.completions++;
        assert.equal(verify(attempt), true);
        accepted(moon.issuedBroadComplete(fixture, options.artifactBytes ?? 1000000), 'complete');
        return moon.issuedBroadObservation(fixture);
      },
      bindInput(observation, rows) {
        const cid = moon.issuedBroadBind(fixture, observation, rows);
        accepted(cid !== 'null', 'consumer');
        return cid;
      },
      abort() { moon.issuedBroadAbort(fixture); },
      close() { moon.issuedBroadClose(fixture); },
    };
  };
}

test('real DuckDB and public CheckedProgram complete owned broad evidence capture and consumer in one process', async t => {
  const moon: FixtureRuntime = await import(await duckDBDebugConformanceUrl());
  const catalogs = await readFile(join(root, 'src/query_integration/query_amount_catalog_wbtest.mbt'), 'utf8');
  const catalog = catalogs.slice(catalogs.indexOf('fn query_amount_nullable_catalog'))
    .match(/query_catalog_from_wire\(\s*("(?:[^"\\]|\\.)*")\s*,\s*expected="([^"]+)"/);
  assert(catalog);
  const contracts = await pinnedEngineContracts(root);
  const configuration: string[] = [JSON.parse(catalog[1]) as string, catalog[2], ...contracts,
    await readFile(join(root, 'spec/contracts/actql-query-acquisition.json'), 'utf8'),
    await readFile(join(root, 'spec/contracts/actql-query-process-evidence.json'), 'utf8')];
  const base = join(root, '_build/duckdb-fixtures');
  await mkdir(base, { recursive: true });
  const directory = await mkdtemp(join(base, 'issued-broad-'));
  try {
    for (const name of ['valid', 'empty', 'invalid-unused']) {
      const path = join(directory, `${name}.duckdb`);
      const db = await DuckDBInstance.create(path);
      const connection = await db.connect();
      try {
        await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
        if (name !== 'empty') await connection.run(name === 'invalid-unused'
          ? "INSERT INTO records VALUES (3,30),(1,'Infinity'::DOUBLE)"
          : 'INSERT INTO records VALUES (3,30),(1,NULL),(2,20),(3,30)');
      } finally { connection.closeSync(); db.closeSync(); }
      const grant = await authorizeLocalDatabase(path, fixtureSourceAccess);
      const inspect: Inspection = { chunks: 0, completions: 0 };
      const run = runBroadQuery(grant, realBridge(moon, configuration, {}, inspect), limits);
      if (name === 'invalid-unused') {
        await assert.rejects(run, /MoonBitBroadRejected: admission/);
        assert.equal(inspect.completions, 0);
        assert.equal(moon.issuedBroadDocument(inspect.fixture), 'null');
        continue;
      }
      const captured = await run;
      const scan = name === 'empty' ? [] : [{ amount: 30, id: 3 }, { amount: null, id: 1 }, { amount: 20, id: 2 }, { amount: 30, id: 3 }];
      const selected = name === 'empty' ? [] : [{ id: 3 }, { id: 2 }, { id: 3 }];
      const expected = expectedObservation(JSON.parse(moon.issuedBroadRequirement(inspect.fixture)) as Requirement,
        JSON.parse(moon.issuedBroadIds(inspect.fixture)) as ObservationIds, scan, selected);
      assert.equal(moon.issuedBroadDocument(inspect.fixture), canonical(expected));
      if (name !== 'empty') assert.throws(() => captured.bindInput(1), /consumer/);
      // Source changes cannot affect the already captured consumer input.
      const changed = await DuckDBInstance.create(path);
      const write = await changed.connect();
      try { await write.run('INSERT INTO records VALUES (9,90)'); }
      finally { write.closeSync(); changed.closeSync(); }
      assert.equal(captured.bindInput(100), hash(selected));
      assert.equal(captured.bindInput(100), hash(selected));
      assert.equal(inspect.completions, 1);
      captured.close();
      assert.throws(() => captured.bindInput(100), error => (error as {code?: string}).code === 'IssuerClosed');
      for (const options of [{ outputRows: 0 }, { artifactBytes: 0 }, { early: true }, { cancel: new AbortController() }]) {
        const failed: Inspection = { chunks: 0, completions: 0 };
        await assert.rejects(runBroadQuery(grant, realBridge(moon, configuration, options, failed), limits, options.cancel?.signal));
        assert.equal(moon.issuedBroadDocument(failed.fixture), 'null');
      }
    }
    for await (const {name, path, inputs, scan} of issuedScalarFixtures(directory, configuration)) {
      await t.test(name, async () => {
        const grant = await authorizeLocalDatabase(path, fixtureSourceAccess);
        const inspect: Inspection = {chunks: 0, completions: 0};
        const run = runBroadQuery(grant, realBridge(moon, inputs, {}, inspect), limits);
        if (scan === undefined) {
          await assert.rejects(run, /MoonBitBroadRejected: admission/);
          assert.equal(inspect.completions, 0);
          assert.equal(moon.issuedBroadDocument(inspect.fixture), 'null');
          return;
        }
        const captured = await run;
        try {
          const expected = expectedObservation(JSON.parse(moon.issuedBroadRequirement(inspect.fixture)) as Requirement,
            JSON.parse(moon.issuedBroadIds(inspect.fixture)) as ObservationIds, scan, scalarSelectedRows);
          assert.equal(moon.issuedBroadDocument(inspect.fixture), canonical(expected));
          assert.equal(captured.bindInput(100), hash(scalarSelectedRows));
          assert.equal(inspect.completions, 1);
        } finally { captured.close(); }
        assert.throws(() => captured.bindInput(100), error => (error as {code?: string}).code === 'IssuerClosed');
      });
    }
  } finally { await rm(directory, { recursive: true, force: true }); }
});
