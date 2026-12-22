import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import {duckDBDebugConformanceUrl} from './moonbit-fixtures.mjs';
import { DuckDBInstance } from '@duckdb/node-api';
import { authorizeLocalDatabase } from '../session.mjs';
import { runNativeQuery } from '../native-acquisition.mjs';
import {bindCooperativeDuckDBRead} from '../cooperative-source.mjs';
import {pinnedEngineContracts} from './pinned-engine-contracts.mjs';
import {issuedScalarFixtures, scalarSelectedRows} from './issued-scalar-fixture.mjs';
import {fixtureSourceAccess} from '../../../../host-node/authorization-fixture.mjs';

import type {NativeAcquisitionPort} from '../native-acquisition.mjs';
import type {PrepareQuery} from '../settled-query.mjs';
import type {FixtureOptions, Requirement, RuntimeCreate} from './issued-query-fixture.mjs';

type FixtureBridge = PrepareQuery<NativeAcquisitionPort, unknown, unknown, [rows: number], string>;
type BridgeOptions = FixtureOptions & Readonly<{cancel?: AbortController}>;
type Inspection = {fixture?: unknown; nativeQueries: number; completions: number};
type ObservationIds = readonly [issuer: string, attempt: string, readView: string];
type FixtureRuntime = Readonly<{
  issuedNativeCreate: RuntimeCreate;
  issuedNativeCreateWithPhysicalRowLimit(...args: [...string[], number]): unknown;
  cooperativeSourceFixtureRows(fixture: unknown, path: string, memory: bigint, nonce: string,
    physical: ReturnType<typeof bindCooperativeDuckDBRead>, current: () => boolean): Promise<number>;
  issuedNativeAttempt(fixture: unknown): unknown;
  issuedNativeDocument(fixture: unknown): string;
  issuedNativeSql(fixture: unknown, phase: number): string;
  issuedNativeParameter(fixture: unknown, index: number): string;
  issuedNativeMetadata(fixture: unknown, rows: number, fields: string, columns: string): boolean;
  issuedNativeBegin(fixture: unknown, fields: string): boolean;
  issuedNativeAccept(fixture: unknown, rows: number, columns: string): boolean;
  issuedNativeFinish(fixture: unknown): boolean;
  issuedNativeComplete(fixture: unknown, bytes: number): boolean;
  issuedNativeObservation(fixture: unknown): unknown;
  issuedNativeAbort(fixture: unknown): void;
  issuedNativeClose(fixture: unknown): void;
  issuedNativeBind(fixture: unknown, observation: unknown, rows: number): string;
  issuedNativeRequirement(fixture: unknown): string;
  issuedNativeIds(fixture: unknown): string;
  issuedNativeVerify(fixture: unknown): boolean;
  issuedNativeMaterialize(fixture: unknown, rows: number): string;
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
// Authored row preimages and the common wire shape, independent of the issuer.
function expectedObservation(requirement: Requirement, [issuer, attempt]: ObservationIds, selected: readonly unknown[]) {
  const requirementCid = hash(requirement);
  const requestCid = hash(requirement.request);
  const scope = hash({version: 'actql-query-scan-scope/0.1', source_ref: requirement.source_ref,
    source_contract_cid: requirement.source_contract_cid, resolved_request_cid: requestCid});
  const receivedFields = ['id'];
  const rowsCid = hash(selected);
  const actualAccess = {
    scope_cid: hash({version: 'actql-query-access-scope/0.1', requirement_cid: requirementCid,
      received_fields: receivedFields, received_rows_cid: rowsCid}),
    provider_scope_cid: null,
    received_fields: receivedFields,
    received_rows: selected.length,
    received_bytes: Buffer.byteLength(canonical(selected)),
  };
  const output = {contract_cid: requirement.output_contract_cid, rows_cid: rowsCid, row_count: selected.length};
  const records = ['source_validation', 'filter', 'select'].map(role => hash({
    version: 'actql-query-process-evidence/0.1', issuer, attempt, requirement_cid: requirementCid,
    role, snapshot: null, scan_scope_cid: scope, actual_access: actualAccess, output,
  }));
  return {version: 'actql-query-observation/0.1', requirement_cid: requirementCid,
    owner: requirement.owner, source_ref: requirement.source_ref, source_contract_cid: requirement.source_contract_cid,
    parameter_values_cid: requirement.parameter_values_cid, resolved_request_cid: requestCid,
    snapshot: null, actual_access: actualAccess,
    coverage: {scope_cid: scope, complete: true, source_validation_evidence_cid: records[0],
      filter_evidence_cid: records[1], select_evidence_cid: records[2]}, output, retention: 'process'};
}

function realBridge(moon: FixtureRuntime, configuration: readonly string[], options: BridgeOptions, inspect: Inspection): FixtureBridge {
  return verify => {
    const fixture = moon.issuedNativeCreate(...configuration, options.outputRows ?? 100, verify);
    inspect.fixture = fixture;
    const attempt = moon.issuedNativeAttempt(fixture);
    const accepted = (ok: boolean, stage: string) => { if (!ok) throw new Error(`MoonBitNativeRejected: ${stage}`); };
    let view: object | undefined;
    const owns = (current: object) => {
      if (view === undefined) view = current;
      assert.equal(view, current);
      assert.equal(moon.issuedNativeDocument(fixture), 'null');
      assert.equal(verify(attempt), false);
    };
    return {
      attempt,
      port: {
        metadataStatement: () => ({
          sql: moon.issuedNativeSql(fixture, 0),
          parameters: [0, 1].map(index => JSON.parse(moon.issuedNativeParameter(fixture, index))),
        }),
        acceptMetadata(chunk, current) {
          owns(current);
          accepted(moon.issuedNativeMetadata(fixture, chunk.rowCount, JSON.stringify(chunk.fields), JSON.stringify(chunk.columns)), 'metadata');
        },
        finishMetadata(_fields, current) { owns(current); },
        sourceStatement: () => {
          inspect.nativeQueries++;
          return {sql: moon.issuedNativeSql(fixture, 2), parameters: [JSON.parse(moon.issuedNativeParameter(fixture, 2))]};
        },
        beginReceipt(fields, current) {
          owns(current); accepted(moon.issuedNativeBegin(fixture, JSON.stringify(fields)), 'begin');
        },
        acceptChunk(chunk, current) {
          owns(current);
          accepted(moon.issuedNativeAccept(fixture, chunk.rowCount, JSON.stringify(chunk.columns)), 'result admission');
        },
        finishReceipt(current) {
          owns(current); accepted(moon.issuedNativeFinish(fixture), 'receipt');
          if (options.early) assert.equal(moon.issuedNativeComplete(fixture, 1000000), false);
          options.cancel?.abort();
          return attempt;
        },
        abort() { moon.issuedNativeAbort(fixture); },
      },
      complete() {
        inspect.completions++;
        assert.equal(verify(attempt), true);
        accepted(moon.issuedNativeComplete(fixture, options.artifactBytes ?? 1000000), 'complete');
        return moon.issuedNativeObservation(fixture);
      },
      bindInput(observation, rows) { return moon.issuedNativeBind(fixture, observation, rows); },
      abort() { moon.issuedNativeAbort(fixture); },
      close() { moon.issuedNativeClose(fixture); },
    };
  };
}

test('real native SQL and public CheckedProgram produce a shared observation of only the received rows', async t => {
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
  const directory = await mkdtemp(join(base, 'issued-native-'));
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
      const inspect: Inspection = { nativeQueries: 0, completions: 0 };
      const run = runNativeQuery(grant, realBridge(moon, configuration, {}, inspect), limits);
      const captured = await run;
      const selected = name === 'empty' ? [] : name === 'invalid-unused' ? [{id: 3}] : [{id: 3}, {id: 2}, {id: 3}];
      const expected = expectedObservation(JSON.parse(moon.issuedNativeRequirement(inspect.fixture)) as Requirement,
        JSON.parse(moon.issuedNativeIds(inspect.fixture)) as ObservationIds, selected);
      assert.equal(moon.issuedNativeDocument(inspect.fixture), canonical(expected));
      assert.equal(moon.issuedNativeVerify(inspect.fixture), true);
      if (selected.length > 1) {
        assert.equal(moon.issuedNativeMaterialize(inspect.fixture, 1), 'null');
        assert.equal(moon.issuedNativeVerify(inspect.fixture), true);
      }
      assert.equal(moon.issuedNativeMaterialize(inspect.fixture, 100), canonical(selected));
      if (selected.length) {
        assert.equal(captured.bindInput(0), 'null');
        assert.equal(moon.issuedNativeVerify(inspect.fixture), true);
      }
      assert.equal(captured.bindInput(100), hash(selected));
      assert.equal(inspect.nativeQueries, 1);
      assert.equal(inspect.completions, 1);
      captured.close();
      assert.equal(moon.issuedNativeVerify(inspect.fixture), false);
      assert.equal(moon.issuedNativeMaterialize(inspect.fixture, 100), 'null');
      const options: BridgeOptions[] = [{artifactBytes: 0}, {early: true}, {cancel: new AbortController()}];
      if (name !== 'empty') options.push({ outputRows: 0 });
      for (const option of options) {
        const failed: Inspection = { nativeQueries: 0, completions: 0 };
        await assert.rejects(runNativeQuery(grant, realBridge(moon, configuration, option, failed), limits, option.cancel?.signal));
        assert.equal(moon.issuedNativeDocument(failed.fixture), 'null');
        assert.equal(moon.issuedNativeVerify(failed.fixture), false);
      }
    }
    const physicalRead = bindCooperativeDuckDBRead(limits);
    for await (const {name, path, inputs} of issuedScalarFixtures(directory, configuration)) {
      await t.test(name, async () => {
        const grant = await authorizeLocalDatabase(path, fixtureSourceAccess);
        const inspect: Inspection = {nativeQueries: 0, completions: 0};
        const captured = await runNativeQuery(grant, realBridge(moon, inputs, {}, inspect), limits);
        try {
          const expected = expectedObservation(JSON.parse(moon.issuedNativeRequirement(inspect.fixture)) as Requirement,
            JSON.parse(moon.issuedNativeIds(inspect.fixture)) as ObservationIds, scalarSelectedRows);
          assert.equal(moon.issuedNativeDocument(inspect.fixture), canonical(expected));
          assert.equal(moon.issuedNativeMaterialize(inspect.fixture, 100), canonical(scalarSelectedRows));
          assert.equal(captured.bindInput(100), hash(scalarSelectedRows));
          assert.deepEqual({reads: inspect.nativeQueries, captures: inspect.completions}, {reads: 1, captures: 1});
        } finally { captured.close(); }
        assert.equal(moon.issuedNativeVerify(inspect.fixture), false);
        assert.equal(await moon.cooperativeSourceFixtureRows(inspect.fixture, path, BigInt(limits.memoryBytes),
          name, physicalRead, () => true), scalarSelectedRows.length);
      });
      if (name === 'text') {
        await t.test('cooperative Source enforces cumulative rows and current authority', async t => {
          const memory = BigInt(limits.memoryBytes);
          const fixture = moon.issuedNativeCreate(...inputs, limits.maxRows, () => false);
          moon.issuedNativeClose(fixture);
          const read = (nonce: string, readPhysical: typeof physicalRead, current = () => true, file = path) =>
            moon.cooperativeSourceFixtureRows(fixture, file, memory, nonce, readPhysical, current);

          const capped = moon.issuedNativeCreateWithPhysicalRowLimit(...inputs, 1);
          moon.issuedNativeClose(capped);
          const frames: (readonly [number, boolean])[] = [];
          const singleRows = bindCooperativeDuckDBRead({...limits, maxChunkRows: 1});
          const observeRows: typeof physicalRead = (file, capacity, maxRows, maxBytes, use, current) =>
            singleRows(file, capacity, maxRows, maxBytes, command => use((statement, fields, chunk) =>
              command(statement, fields, (rows, body) => {
                const accepted = chunk(rows, body);
                frames.push([rows, accepted]);
                return accepted;
              })), current);
          assert.equal(await moon.cooperativeSourceFixtureRows(capped, path, memory,
            'cooperative-row-limit', observeRows, () => true), -4);
          assert.deepEqual(frames, [[1, true], [1, true], [1, false]]);

          assert.equal(await read('cooperative-missing-file', physicalRead, () => true, `${path}.missing`), -1);
          const cancelled = new AbortController();
          cancelled.abort();
          assert.equal(await read('cooperative-cancelled', bindCooperativeDuckDBRead(limits, cancelled.signal)), -1);

          let current = true;
          let statements = 0;
          const revokeAfterMetadata: typeof physicalRead = (file, capacity, maxRows, maxBytes, use, check) =>
            physicalRead(file, capacity, maxRows, maxBytes, command => use(async (...args) => {
              statements++;
              const completed = await command(...args);
              current = false;
              return completed;
            }), check);
          assert.equal(await read('cooperative-revoked-after-metadata', revokeAfterMetadata, () => current), -2);
          assert.equal(statements, 1);

          current = true;
          const revokeWhileResolving: typeof physicalRead = (...args) => {
            queueMicrotask(() => {current = false;});
            return physicalRead(...args);
          };
          const open = t.mock.method(DuckDBInstance, 'create');
          try {
            assert.equal(await read('cooperative-revoked-during-resolution', revokeWhileResolving, () => current), -2);
            assert.equal(open.mock.callCount(), 0);
          } finally { open.mock.restore(); }

          current = true;
          const revokeBeforeCapture: typeof physicalRead = async (...args) => {
            const observed = await physicalRead(...args);
            current = false;
            return observed;
          };
          assert.equal(await read('cooperative-revoked-before-capture', revokeBeforeCapture, () => current), -2);
        });
      }
    }
  } finally { await rm(directory, { recursive: true, force: true }); }
});
