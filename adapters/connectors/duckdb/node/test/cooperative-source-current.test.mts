import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdir, mkdtemp, rm} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DuckDBInstance} from '@duckdb/node-api';
import {bindCooperativeDuckDBRead} from '../cooperative-source.mjs';
import {duckDBDebugConformanceUrl} from './moonbit-fixtures.mjs';
import {issuedScalarConfiguration, issuedScalarFixtures, scalarSelectedRows} from './issued-scalar-fixture.mjs';

type FixtureRuntime = Readonly<{
  issuedNativeCreate(...args: [...string[], number, (attempt: unknown) => boolean]): unknown;
  issuedNativeCreateWithPhysicalRowLimit(...args: [...string[], number]): unknown;
  cooperativeSourceFixtureRows(fixture: unknown, path: string, memory: bigint, nonce: string,
    physical: ReturnType<typeof bindCooperativeDuckDBRead>, current: () => boolean): Promise<number>;
  issuedNativeClose(fixture: unknown): void;
}>;

const root = fileURLToPath(new URL('../../../../..', import.meta.url));
const limits = { maxRows: 100, maxCells: 1000, maxTransportBytes: 100000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 10,
  memoryBytes: 128 * 1024 * 1024, threads: 1 };

test('cooperative Source acquires the selected scalar rows under current authority', async t => {
  const moon: FixtureRuntime = await import(await duckDBDebugConformanceUrl());
  const configuration = await issuedScalarConfiguration(root);
  const base = join(root, '_build/duckdb-fixtures');
  await mkdir(base, {recursive: true});
  const directory = await mkdtemp(join(base, 'cooperative-source-'));
  try {
    const physicalRead = bindCooperativeDuckDBRead(limits);
    for await (const {name, path, inputs} of issuedScalarFixtures(directory, configuration)) {
      await t.test(name, async () => {
        const fixture = moon.issuedNativeCreate(...inputs, limits.maxRows, () => false);
        moon.issuedNativeClose(fixture);
        assert.equal(await moon.cooperativeSourceFixtureRows(fixture, path, BigInt(limits.memoryBytes),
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
  } finally {
    await rm(directory, {recursive: true, force: true});
  }
});
