// Read-only independent comparison against the original authored fixture.
// This never runs a Client, changes a receipt or derives expected values from
// product output. Package/source identity remains the existing producer fence.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {resolve, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {selectReleaseNearestCarrierCases} from '../../scripts/release-nearest-carrier-query-cases.mjs';
import {nearestCarrierFixtureDirectory} from '../../scripts/fixtures/nearest-carrier-source-data.mjs';
const {successes, refusals} = await selectReleaseNearestCarrierCases(nearestCarrierFixtureDirectory);
import type {PackedQueryAuditReport, PackedQueryAuditReceipt}
  from '../../scripts/fixtures/packed-query-audit-input.mjs';
import type {FixtureRefusal, PublicQuerySuccess} from '../../scripts/fixtures/public-query-input.mjs';
import {encodeRetainedFixture} from '../../scripts/fixtures/retained-fixture-values.mjs';

const inventory = (['successes', 'refusals'] as const).flatMap(kind =>
  ({successes, refusals})[kind].map((item, index) => JSON.stringify([
    'nearest-carrier', kind, index, item.name,
    createHash('sha256').update(encodeRetainedFixture(item)).digest('hex')])));
export function auditNearestCarrierTransport(mode: string, report: PackedQueryAuditReport, receipt: PackedQueryAuditReceipt,
  fixtures: {successes: readonly (PublicQuerySuccess & {
    results: {answer: {rows: readonly unknown[]; columns: NonNullable<PublicQuerySuccess['columns']>; unordered: boolean}};
    sourceReadCount: number; sourceReadSessionCount: number;
  })[];
    refusals: readonly FixtureRefusal[]} = {successes, refusals}) {
  const {successes, refusals} = fixtures;
  const inventory = (['successes', 'refusals'] as const).flatMap(kind => fixtures[kind].map((item,index) => JSON.stringify(['nearest-carrier', kind, index, item.name, createHash('sha256').update(encodeRetainedFixture(item)).digest('hex')])));
  assert.ok(['local', 'remote'].includes(mode));
  assert.equal(report.mode, mode); assert.equal(report.complete, true);
  assert.deepEqual(report.expectedInventory, inventory);
  assert.deepEqual(report.completedInventory, inventory);
  assert.equal(report.actualNormal, successes.length); assert.equal(report.actualRefusal, refusals.length);
  assert.equal(receipt.version, 'actql-nearest-carrier-acceptance/0.1');
  assert.equal(receipt.mode, mode); assert.equal(receipt.complete, true);
  assert.deepEqual(receipt.cases.map(item => item.name), successes.map(item => item.name));
  assert.deepEqual(receipt.refusals.map(item => item.name), refusals.map(item => item.name));
  let actualRows = 0;
  for (const [index, actual] of receipt.cases.entries()) {
    const fixture = successes[index];
    assert.equal(actual.mode, mode);
    assert.ok(actual.ref && typeof actual.ref === 'object' && Object.keys(actual.ref).length > 0);
    // `unordered` is fixture comparison policy, not Result data. These
    // authored ORDER BY cases require exact row order and full schema.
    assert.equal(fixture.results.answer.unordered, false);
    assert.deepEqual(actual.results, {answer: {rows: fixture.results.answer.rows,
      columns: fixture.results.answer.columns}});
    actualRows += actual.results.answer.rows.length;
    assert.equal(actual.beforeRead.acceptedRuns - actual.beforeSubmit.acceptedRuns, 1);
    for (const key of ['sourceIo', 'sourceReads', 'sourceReadSessions'] as const) {
      assert.equal(actual.beforeRead[key] - actual.beforeSubmit[key], fixture.sourceReadSessionCount);
    }
    assert.deepEqual(actual.afterReplay, actual.beforeRead,
      'attach/resend/lookup/reread retain the original Run and acquisition');
  }
  assert.equal(actualRows, successes.reduce((n,item)=>n+item.results.answer.rows.length,0));
  for (const [index, actual] of receipt.refusals.entries()) {
    assert.equal(actual.mode, mode);
    assert.equal(actual.outcome.kind, 'not_accepted');
    assert.equal(actual.outcome.problem.code, refusals[index].expectedCode);
    assert.deepEqual(actual.outcome.submissionRef, actual.submissionRef);
    assert.deepEqual(actual.afterRefusal, actual.beforeSubmit);
  }
  const expectedObservations = {sourceIo: successes.reduce((n,item)=>n+item.sourceReadCount,0), sourceReads: successes.reduce((n,item)=>n+item.sourceReadCount,0), sourceReadSessions: successes.reduce((n,item)=>n+item.sourceReadSessionCount,0),
    acceptedPages: successes.reduce((n,item)=>n+item.sourceReadCount,0), issuedGrants: successes.reduce((n,item)=>n+item.sourceReadCount,0), closedSites: 1};
  for (const [key, expected] of Object.entries(expectedObservations)) {
    assert.equal(report.observations[key], expected, key);
  }
  return {mode, complete: true, actualNormal: successes.length, actualRefusal: refusals.length,
    actualNamedResults: successes.length, actualRows,
    inventorySha256: createHash('sha256').update(JSON.stringify(inventory)).digest('hex')};
}

if (process.argv[1] !== undefined && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [directory, ...extra] = process.argv.slice(2);
  assert.equal(extra.length, 0); assert.ok(directory);
  const read = async <T,>(name: string): Promise<T> =>
    JSON.parse(await readFile(join(resolve(directory), name), 'utf8')) as T;
  const audits = [];
  for (const mode of ['local', 'remote']) {
    audits.push(auditNearestCarrierTransport(mode,
      await read(`transport-completion.${mode}.json`),
      await read(`nearest-carrier-receipts.${mode}.json`)));
  }
  console.log(JSON.stringify({complete: true, audits, actualNamedResults: 20, actualRows: 40}));
}
