import {withPackedAdoptedSourceFree} from './packed-adopted-source-free.mjs';
import {decodeRetainedFixture} from './retained-fixture-values.mjs';
import {observeRetainedGraphDispatch} from './retained-graph-observer.mjs';
import {publicQueryResultOracles} from './public-query-input.mjs';
import type {PublicQuerySuccess} from './public-query-input.mjs';
// Fresh process, installed packages only: restore published Results, without
// submitting source or invoking a compiler to recreate missing data.
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {resolve} from 'node:path';
import {observePackedQueryJournal} from './packed-query-journal.mjs';
import type {Client, HostCapacityPolicy, NodeConnectionOptions, RunReference} from '@actql/node';
import type {HostInstallation} from '@actql/local-node';
import type {AddressInfo} from 'node:net';

import {transportWorker} from './packed-query-transport-owner.mjs';

type Transport = 'local' | 'remote';
type Authorization = HostInstallation['authorization'];
type StartOptions = NonNullable<Parameters<Client['startSource']>[1]>;
type RetainedString = {
  ref: RunReference;
  expected: unknown;
  columns: unknown;
  authorization?: Authorization;
};
type StringRecord = Record<Transport, RetainedString> & {
  hostCapacityPolicy: HostCapacityPolicy;
  sourceProfilePaths?: Partial<Record<Transport, string>>;
};
type RetainedCohort = {
  mode: Transport;
  directory: string;
  samples: {source: PublicQuerySuccess; ref: RunReference; submissionRef: NonNullable<StartOptions['submissionRef']>}[];
  expectedSampleNames?: string[];
  authorization?: Authorization;
  sourceProfilePath?: string;
  hostCapacityPolicy?: HostCapacityPolicy;
  adoptedSourceFree?: true;
};
type ReadyLookup = Extract<Awaited<ReturnType<Client['lookupSubmission']>>, {kind: 'ready'}>;

const mode = process.env.ACTQL_TEST_QUERY_TRANSPORT;
assert.ok(mode === undefined || ['local', 'remote'].includes(mode));
const worker = mode === undefined ? undefined : transportWorker();
worker?.check();
const journal = observePackedQueryJournal();
const accepted = (directory: string) => journal.counts(directory).runs;

async function verifyRetainedResults() {
const [{connect}, {openInstalledRemoteHttpHost}] = await Promise.all([
  import('@actql/node'), import('@actql/local-node/http-host'),
]);
const cohortOnly = process.env.ACTQL_TEST_RETAINED_COHORT_ONLY === '1';
if (!cohortOnly) {
const retained = JSON.parse(await readFile('retained-string-results.json', 'utf8')) as StringRecord;
const {hostCapacityPolicy} = retained;
assert.ok(hostCapacityPolicy !== null && typeof hostCapacityPolicy === 'object');
const sourceProfilePath = (mode: Transport) => resolve(retained.sourceProfilePaths?.[mode] ?? 'source-profile.json');
async function readRetained(mode: Transport, options: NodeConnectionOptions, directory: string) {
  const client = await connect(options);
  try {
    const before = accepted(directory);
    const item = retained[mode];
    const execution = await client.attach(item.ref);
    assert.equal((await execution.status()).status, 'succeeded');
    assert.deepEqual(await execution.result('main').all(), item.expected);
    assert.deepEqual((await execution.result('main').describe()).columns, item.columns);
    assert.equal(accepted(directory), before, 'restoring Results creates no Run');
    console.log(`Exact strings retained after fresh ${mode} Host process`);
  } finally { await client.close(); }
}
if (mode === undefined || mode === 'local') await readRetained('local', {mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory: resolve('local-state'), sourceProfilePath: sourceProfilePath('local'), hostCapacityPolicy,
    ...(retained.local.authorization === undefined ? {} : {authorization: retained.local.authorization})}}, 'local-state');
if (mode === undefined || mode === 'remote') {
const host = await openInstalledRemoteHttpHost({directory: resolve('remote-state'),
  sourceProfilePath: sourceProfilePath('remote'), hostCapacityPolicy,
  ...(retained.remote.authorization === undefined ? {} : {authorization: retained.remote.authorization}),
  authenticate: header => header === 'Bearer fixture-token'
    ? userInfo().username : undefined});
const server = createServer({key: await readFile('remote.key'),
  cert: await readFile('remote.crt')}, host.handler);
await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
try {
  await readRetained('remote', {mode: 'remote', durability: 'durable',
    endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`, token: 'fixture-token'}, 'remote-state');
} finally {
  server.closeAllConnections();
  await new Promise<Error | undefined>(resolve => server.close(resolve));
  await host.close();
}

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
    assert.ok(cohort.samples.length >= 1 && cohort.samples.length <= 2);
    if (cohort.expectedSampleNames !== undefined) {
      assert.deepEqual(cohort.samples.map(sample => sample.source.name), cohort.expectedSampleNames,
        'Fresh-process Graph reader requires every original boundary sample');
    }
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
      assert.deepEqual((lookup as ReadyLookup).admission.ref, ref);
      assert.equal(accepted(cohort.directory), before,
        'reopened cohort attach/replay/lookup must preserve the original Run');
    }
  } finally { await client.close(); }
}
const completedRoots = [];
// Count the real installed dispatch boundary, not only newly admitted Runs.
// These private hooks do not change account configuration or Run identity.
const physicalDispatches: string[] = [];
for (const cohort of cohorts) {
  if (mode !== undefined && cohort.mode !== mode) continue;
  worker?.check();
  const verifyNoPhysicalReplay = cohort.expectedSampleNames !== undefined;
  const replayAuthorization = verifyNoPhysicalReplay && !cohort.adoptedSourceFree
    ? observeRetainedGraphDispatch(cohort.authorization, physicalDispatches) : cohort.authorization;
  const beforePhysical = physicalDispatches.length;
  if (cohort.adoptedSourceFree === true) {
    await withPackedAdoptedSourceFree(cohort.mode, cohort.directory, event => {
      if (event === 'physical_start_reserved') physicalDispatches.push(event);
    }, options => readRetainedCohort(cohort, options));
  } else if (cohort.mode === 'local') {
    await readRetainedCohort(cohort, {mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: cohort.directory, sourceProfilePath: cohort.sourceProfilePath,
        hostCapacityPolicy: cohort.hostCapacityPolicy,
        ...(replayAuthorization === undefined ? {} : {authorization: replayAuthorization})}});
  } else {
    assert.equal(cohort.mode, 'remote');
    const host = await openInstalledRemoteHttpHost({directory: cohort.directory,
      sourceProfilePath: cohort.sourceProfilePath, hostCapacityPolicy: cohort.hostCapacityPolicy,
      ...(replayAuthorization === undefined ? {} : {authorization: replayAuthorization}),
      authenticate: header => header === 'Bearer fixture-token' ? userInfo().username : undefined});
    const server = createServer({key: await readFile('remote.key'),
      cert: await readFile('remote.crt')}, host.handler);
    await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
    try {
      await readRetainedCohort(cohort, {mode: 'remote', durability: 'durable',
        endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`, token: 'fixture-token'});
    } finally {
      server.closeAllConnections();
      await new Promise<Error | undefined>(resolve => server.close(resolve));
      await host.close();
    }
  }
  if (verifyNoPhysicalReplay) assert.equal(physicalDispatches.length, beforePhysical,
    'Restored Graph Result attach/replay/lookup must not dispatch or advance Compute');
  completedRoots.push(cohort.directory);
}
if (mode !== undefined) await writeFile(`transport-restart.${mode}.json`,
  JSON.stringify({mode, stringComplete: !cohortOnly, completedRoots,
    physicalDispatches: physicalDispatches.length}) + '\n', {flag: 'wx'});
console.log('Retained cohort boundary Results preserve attach/replay ownership after fresh Host processes');
}

try { await verifyRetainedResults(); }
finally { journal.restore(); }
