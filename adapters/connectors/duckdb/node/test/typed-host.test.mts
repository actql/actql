import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdir, mkdtemp, readFile, rm } from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { join } from 'node:path';
import { DuckDBInstance } from '@duckdb/node-api';
import { authorizeLocalDatabase } from '../session.mjs';
import { runNativeHostQuery, runBroadHostQuery } from '../host.mjs';
import { bindCooperativeDuckDBRead } from '../cooperative-source.mjs';
import { canonical, hash, typedCatalog } from './typed-catalog.mjs';
import {pinnedEngineContracts} from './pinned-engine-contracts.mjs';
import {fixtureSourceAccess} from '../../../../host-node/authorization-fixture.mjs';

type ScalarCase = readonly [
  name: string, sqlType: string, contract: Parameters<typeof typedCatalog>[1],
  sql: string, wire: string | number | boolean, badSql: string | null,
];
type SourceFixture = Readonly<{
  issuedNativeCreate(...args: [...string[], number, () => boolean]): unknown;
  issuedNativeCreateWithPhysicalRowLimit(...args: [...string[], number]): unknown;
  issuedBroadCreate(...args: [...string[], number, () => boolean]): unknown;
  issuedNativeConfiguration(fixture: unknown): unknown;
  issuedBroadConfiguration(fixture: unknown): unknown;
  issuedNativeClose(fixture: unknown): void;
  issuedBroadClose(fixture: unknown): void;
  issuedNativeRequirement(fixture: unknown): string;
  issuedBroadRequirement(fixture: unknown): string;
  issuedNativeConsumeOutput(fixture: unknown, output: unknown, rows: number): string;
  cooperativeSourceFixtureRows(fixture: unknown, path: string, memory: bigint, nonce: string,
    physical: ReturnType<typeof bindCooperativeDuckDBRead>, current: () => boolean): Promise<number>;
  issuedBroadConsumer(fixture: unknown): unknown;
  issuedBroadConsumeInput(fixture: unknown, bound: unknown, rows: number): string;
}>;
type NativeOutputCapture = Extract<Awaited<ReturnType<typeof runNativeHostQuery>>, {output(): object}>;
type QueryObservation = Readonly<{
  output: Readonly<{rows_cid: string; row_count: number}>;
  coverage: Readonly<{scope_cid: string}>;
  actual_access: Readonly<{scope_cid: string}>;
}>;

const root = fileURLToPath(new URL('../../../../..', import.meta.url));
const limits = { maxRows: 100, maxCells: 1000, maxTransportBytes: 100000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 10,
  memoryBytes: 128 * 1024 * 1024, threads: 1 };
// Every expected logical value is authored here, never decoded from product output.
const cases: readonly ScalarCase[] = [
  ['text', 'VARCHAR', { type: 'string' }, "'日本語'", '日本語', null],
  ['text-decomposed', 'VARCHAR', { type: 'string' },
    "concat('e', chr(769))", 'e\u0301', null],
  ['text-crlf', 'VARCHAR', { type: 'string' },
    'concat(chr(13), chr(10))', '\r\n', null],
  ['boolean', 'BOOLEAN', { type: 'boolean' }, 'TRUE', true, null],
  ['integer', 'BIGINT', { type: 'number' }, '9007199254740992', 9007199254740992, '9007199254740993'],
  ['number', 'DOUBLE', { type: 'number' }, '-1.5', -1.5, "'Infinity'::DOUBLE"],
  ['decimal', 'DECIMAL(38,2)', { type: 'decimal', precision: 38, scale: 2 },
    "'999999999999999999999999999999999999.99'::DECIMAL(38,2)",
    '999999999999999999999999999999999999.99', null],
  ['date', 'DATE', { type: 'date' }, "DATE '2000-02-29'", '2000-02-29', "DATE 'infinity'"],
  ['timestamp', 'TIMESTAMPTZ', { type: 'timestamp' },
    "TIMESTAMPTZ '1969-12-31 23:59:59.999+00'", '1969-12-31T23:59:59.999Z',
    "TIMESTAMPTZ '1969-12-31 23:59:59.999001+00'"],
];

test('standard native and broad Hosts record selected and broad physical receipts for scalar families', async t => {
  const exec = promisify(execFile);
  await exec('moon', ['build', '--target', 'js', '--release', 'src/connectors/duckdb/host_node'], { cwd: root });
  await exec('moon', ['build', '--target', 'js', '--release', 'src/connectors/duckdb/conformance'], { cwd: root });
  const moon: SourceFixture = await import(pathToFileURL(join(root, '_build/js/release/build/connectors/duckdb/conformance/conformance.js')).href);
  const source = await readFile(join(root, 'src/query_integration/query_amount_catalog_wbtest.mbt'), 'utf8');
  const match = source.split('fn query_amount_nullable_catalog')[1]
    .match(/query_catalog_from_wire\(\s*("(?:[^"\\]|\\.)*")/);
  const seed = JSON.parse(JSON.parse(match![1])) as Parameters<typeof typedCatalog>[0];
  const contracts = await pinnedEngineContracts(root);
  const shared = await Promise.all(['actql-query-acquisition.json', 'actql-query-process-evidence.json']
    .map(name => readFile(join(root, 'spec/contracts', name), 'utf8')));
  const base = join(root, '_build/duckdb-fixtures');
  await mkdir(base, { recursive: true });
  const directory = await mkdtemp(join(base, 'typed-host-'));
  try {
    for (const [name, sqlType, type, sql, wire, badSql] of cases) {
      const environment = typedCatalog(seed, { ...type, nullable: true });
      const setupArgs = [canonical(environment), environment.evidence_bundle_cid, ...contracts, ...shared];
      for (const invalid of badSql === null ? [false] : [false, true]) {
        const path = join(directory, `${name}-${invalid}.duckdb`);
        const db = await DuckDBInstance.create(path);
        const connection = await db.connect();
        try {
          await connection.run(`CREATE TABLE records(id DOUBLE, amount ${sqlType})`);
          await connection.run(`INSERT INTO records VALUES (3,${sql}),(1,${invalid ? badSql : 'NULL'}),(3,${sql})`);
        } finally { connection.closeSync(); db.closeSync(); }
        const grant = await authorizeLocalDatabase(path, fixtureSourceAccess);
        for (const native of [true, false]) {
          const fixture = native ? moon.issuedNativeCreate(...setupArgs, 100, () => false)
            : moon.issuedBroadCreate(...setupArgs, 100, () => false);
          const configuration = native ? moon.issuedNativeConfiguration(fixture) : moon.issuedBroadConfiguration(fixture);
          if (native) moon.issuedNativeClose(fixture); else moon.issuedBroadClose(fixture);
          if (native) {
            const physical = bindCooperativeDuckDBRead(limits);
            const received = await moon.cooperativeSourceFixtureRows(fixture, path, BigInt(limits.memoryBytes),
              `cooperative-${name}-${invalid}`, physical, () => true);
            assert.equal(received, 2, `cooperative read/${name}/${invalid}`);
            if (name === 'text' && !invalid) {
              const capped = moon.issuedNativeCreateWithPhysicalRowLimit(...setupArgs, 1);
              moon.issuedNativeClose(capped);
              const frames: (readonly [number, boolean])[] = [];
              const singleRowChunks = bindCooperativeDuckDBRead({...limits, maxChunkRows: 1});
              const observeReceipt: typeof physical = (file, memory, maxChunkRows, maxChunkBytes, read, requireCurrent) =>
                singleRowChunks(file, memory, maxChunkRows, maxChunkBytes, command => read((statement, fields, chunk) =>
                  command(statement, fields, (count, wire) => {
                    const accepted = chunk(count, wire);
                    frames.push([count, accepted]);
                    return accepted;
                  })), requireCurrent);
              const limited = await moon.cooperativeSourceFixtureRows(capped, path, BigInt(limits.memoryBytes),
                'cooperative-cumulative-row-limit', observeReceipt, () => true);
              assert.equal(limited, -4);
              assert.deepEqual(frames, [[1, true], [1, true], [1, false]]);

              const failed = await moon.cooperativeSourceFixtureRows(fixture, `${path}.missing`,
                BigInt(limits.memoryBytes), 'cooperative-missing-file', physical, () => true);
              assert.equal(failed, -1);
              const cancelled = new AbortController();
              cancelled.abort();
              const result = await moon.cooperativeSourceFixtureRows(fixture, path, BigInt(limits.memoryBytes),
                'cooperative-cancelled', bindCooperativeDuckDBRead(limits, cancelled.signal), () => true);
              assert.equal(result, -1);
              let current = true;
              let statements = 0;
              const revokeAfterMetadata: typeof physical = (file, memory, maxChunkRows, maxChunkBytes, read, requireCurrent) =>
                physical(file, memory, maxChunkRows, maxChunkBytes, command => read(async (...args) => {
                  statements++;
                  const completed = await command(...args);
                  current = false;
                  return completed;
                }), requireCurrent);
              const revoked = await moon.cooperativeSourceFixtureRows(fixture, path, BigInt(limits.memoryBytes),
                'cooperative-revoked-after-metadata', revokeAfterMetadata, () => current);
              assert.deepEqual({revoked, statements}, {revoked: -2, statements: 1});

              current = true;
              const revokeWhileResolving: typeof physical = (...args) => {
                queueMicrotask(() => {current = false;});
                return physical(...args);
              };
              const open = t.mock.method(DuckDBInstance, 'create');
              try {
                const revokedBeforeOpen = await moon.cooperativeSourceFixtureRows(fixture, path, BigInt(limits.memoryBytes),
                  'cooperative-revoked-during-resolution', revokeWhileResolving, () => current);
                assert.equal(revokedBeforeOpen, -2);
                assert.equal(open.mock.callCount(), 0);
              } finally {
                open.mock.restore();
              }

              current = true;
              const revokeBeforeCapture: typeof physical = async (...args) => {
                const result = await physical(...args);
                current = false;
                return result;
              };
              assert.equal(await moon.cooperativeSourceFixtureRows(fixture, path, BigInt(limits.memoryBytes),
                'cooperative-revoked-before-capture', revokeBeforeCapture, () => current), -2);
            }
          }
          const execute = native ? runNativeHostQuery : runBroadHostQuery;
          if (invalid && !native) {
            await assert.rejects(execute(grant, configuration, limits), { code: 'MoonBitHostFailure' }, `${name}/${native}`);
            continue;
          }
          const capture = await execute(grant, configuration, limits);
          try {
            const observation = JSON.parse(capture.document()) as QueryObservation;
            const selected = [{ id: 3 }, { id: 3 }];
            const scan = [{ amount: wire, id: 3 }, { amount: null, id: 1 }, { amount: wire, id: 3 }];
            assert.equal(observation.output.rows_cid, hash(selected), name);
            assert.equal(observation.output.row_count, 2);
            const requirement = JSON.parse(native ? moon.issuedNativeRequirement(fixture) : moon.issuedBroadRequirement(fixture)) as
              Readonly<{source_ref: string; source_contract_cid: string; request: unknown}>;
            const scope = hash({ version: 'actql-query-scan-scope/0.1',
              source_ref: requirement.source_ref, source_contract_cid: requirement.source_contract_cid,
              resolved_request_cid: hash(requirement.request) });
            assert.equal(observation.coverage.scope_cid, scope, name);
            const received = native ? selected : scan;
            const fields = native ? ['id'] : ['amount', 'id'];
            assert.deepEqual(observation.actual_access, {
              scope_cid: hash({version: 'actql-query-access-scope/0.1',
                requirement_cid: hash(requirement), received_fields: fields, received_rows_cid: hash(received)}),
              provider_scope_cid: null, received_fields: fields,
              received_rows: received.length, received_bytes: Buffer.byteLength(canonical(received)),
            }, name);
            if (native) {
              assert.equal(moon.issuedNativeConsumeOutput(fixture, (capture as NativeOutputCapture).output(), 100), hash(selected));
            } else {
              assert.equal(moon.issuedBroadConsumeInput(fixture, (capture as Awaited<ReturnType<typeof runBroadHostQuery>>).bindInput(moon.issuedBroadConsumer(fixture), 0), 100), hash(selected));
            }
          } finally { capture.close(); }
        }
      }
    }
  } finally { await rm(directory, { recursive: true, force: true }); }
});
