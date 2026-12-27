import {withPackedAdoptedQueryHost} from './packed-adopted-source-free.mjs';
import {decodeRetainedFixture} from './retained-fixture-values.mjs';
import {installedDuckDbFixtureProvider, observeTwoSourceProvider,
  publicQueryResultOracles} from './public-query-input.mjs';
import type {PublicQuerySuccess} from './public-query-input.mjs';
// Fresh process, installed packages only: restore published Results, without
// submitting source or invoking a compiler to recreate missing data.
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {observePackedQueryJournal} from './packed-query-journal.mjs';
import type {Client, NodeConnectionOptions, RunReference} from '@actql/node';

import {transportWorker} from './packed-query-transport-owner.mjs';

type Transport = 'local' | 'remote';
type StartOptions = NonNullable<Parameters<Client['startSource']>[1]>;
type RetainedString = {
  ref: RunReference;
  expected: unknown;
  columns: unknown;
  directory: string;
  realization: string;
};
type StringRecord = Record<Transport, RetainedString>;
type RetainedCohort = {
  mode: Transport;
  directory: string;
  profileName: string;
  samples: {source: PublicQuerySuccess; ref: RunReference; submissionRef: NonNullable<StartOptions['submissionRef']>}[];
  expectedSampleNames: string[];
  acceptedRuns: number;
  guardSourceIo: boolean;
  retainedPlannerSource?: string;
  realization: string;
};
type ReadyLookup = Extract<Awaited<ReturnType<Client['lookupSubmission']>>, {kind: 'ready'}>;

const mode = process.env.ACTQL_TEST_QUERY_TRANSPORT;
assert.ok(mode === undefined || ['local', 'remote'].includes(mode));
const worker = mode === undefined ? undefined : transportWorker();
worker?.check();
const journal = observePackedQueryJournal();
const accepted = (directory: string) => journal.counts(directory).runs;

async function verifyRetainedResults() {
const {connect} = await import('@actql/node');
const cohortOnly = process.env.ACTQL_TEST_RETAINED_COHORT_ONLY === '1';
if (!cohortOnly) {
  const retained = JSON.parse(await readFile('retained-string-results.json', 'utf8')) as StringRecord;
  for (const transport of ['local', 'remote'] as const) {
    if (mode !== undefined && mode !== transport) continue;
    const item = retained[transport];
    await withPackedAdoptedQueryHost(transport, item.directory, item.realization, () => {},
      async options => {
        const client = await connect(options);
        try {
          const before = accepted(item.directory);
          const execution = await client.attach(item.ref);
          assert.equal((await execution.status()).status, 'succeeded');
          assert.deepEqual(await execution.result('main').all(), item.expected);
          assert.deepEqual((await execution.result('main').describe()).columns, item.columns);
          assert.equal(accepted(item.directory), before, 'restoring Results creates no Run');
        } finally { await client.close(); }
      });
    console.log(`Exact strings retained after fresh ${transport} Host process`);
  }
}

// Independent consumer regression for cohort ownership after every installation
// has closed. Attach, original-submission replay and lookup must all resolve in
// the recorded Store; reopening cannot create another Run or replace an oracle.
const cohorts = decodeRetainedFixture(await readFile('retained-cohort-results.json', 'utf8')) as unknown as RetainedCohort[];
assert.ok(cohorts.length > 0);
const canonicalRow = (value: unknown): string | undefined => Array.isArray(value)
  ? '[' + value.map(canonicalRow).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonicalRow((value as Record<string, unknown>)[key])).join(',') + '}'
    : JSON.stringify(value);
async function readRetainedCohort(cohort: RetainedCohort, options: NodeConnectionOptions) {
  const client = await connect(options);
  try {
    const before = accepted(cohort.directory);
    assert.equal(before, cohort.acceptedRuns);
    assert.deepEqual(cohort.samples.map(sample => sample.source.name), cohort.expectedSampleNames,
      'Fresh-process reader requires every selected original Result');
    for (const {source, ref, submissionRef} of cohort.samples) {
      const execution = await client.attach(ref);
      assert.equal((await execution.status()).status, 'succeeded');
      const results = publicQueryResultOracles(source);
      for (const [name, oracle] of Object.entries(results)) {
        const actual = await execution.result(name).all();
        if (oracle.unordered) {
          assert.deepEqual(actual.map(canonicalRow).sort(), oracle.rows!.map(canonicalRow).sort());
        } else assert.deepEqual(actual, oracle.rows);
        if (oracle.columns !== undefined) {
          assert.deepEqual((await execution.result(name).describe()).columns, oracle.columns);
        }
      }
      const {name, text, expected, columns, results: resultOracles, resultName, sourceRows,
        sourceReadCount, sourceReadSessionCount, ...input} = source;
      const replayed = await client.startSource(text, {...input, submissionRef});
      assert.deepEqual(replayed.ref, ref);
      assert.equal((await replayed.status()).status, 'succeeded');
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.submissionRef, submissionRef);
      assert.deepEqual((lookup as ReadyLookup).admission.ref, ref);
      assert.equal(accepted(cohort.directory), before,
        'reopened cohort attach/replay/lookup must preserve the original Run');
    }
  } finally { await client.close(); }
}
const completedRoots = [];
// Count the real installed dispatch boundary, not only newly admitted Runs.
const physicalDispatches: string[] = [];
for (const cohort of cohorts) {
  if (mode !== undefined && cohort.mode !== mode) continue;
  worker?.check();
  const beforePhysical = physicalDispatches.length;
  const provider = cohort.retainedPlannerSource === undefined ? undefined :
    observeTwoSourceProvider(installedDuckDbFixtureProvider().duckdb, {source: cohort.retainedPlannerSource});
  try {
    await withPackedAdoptedQueryHost(cohort.mode, cohort.directory, cohort.realization, event => {
      if (event === 'physical_start_reserved') physicalDispatches.push(event);
    }, options => readRetainedCohort(cohort, options), cohort.guardSourceIo);
    if (provider !== undefined) {
      const {sourceProviderOpens, sourceReadSessions} = provider.snapshot();
      assert.deepEqual(sourceProviderOpens, [], 'Cold lookup must not reopen the source database');
      assert.equal(sourceReadSessions, 0, 'Cold lookup must not read the source again');
      console.log(JSON.stringify({mode: cohort.mode, coldCases: cohort.expectedSampleNames,
        sourceOpens: sourceProviderOpens.length, sourceReadSessions}));
    }
  } finally {provider?.restore();}
  assert.equal(physicalDispatches.length, beforePhysical,
    'Restored Result attach/replay/lookup must not dispatch or advance Compute');
  completedRoots.push(cohort.directory);
}
if (mode !== undefined) await writeFile(`transport-restart.${mode}.json`,
  JSON.stringify({mode, stringComplete: !cohortOnly, completedRoots,
    physicalDispatches: physicalDispatches.length}) + '\n', {flag: 'wx'});
console.log('Retained cohort boundary Results preserve attach/replay ownership after fresh Host processes');
}

try { await verifyRetainedResults(); }
finally { journal.restore(); }
