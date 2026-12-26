import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {basename, resolve} from 'node:path';
import type {Client} from '@actql/node';
import type {adoptNativeDuckDbQueryFixture} from './native-duckdb-query-adoption.mjs';
import type {observePackedQueryJournal} from './packed-query-journal.mjs';
import {exercisePublicAqlFormatCheck} from './public-aql-format-input.mjs';
import {exercisePublicCheckDiagnostics} from './public-check-diagnostic-cases.mjs';
import {exercisePublicSubmissionParameters} from './public-submission-parameter-cases.mjs';
import {observeTwoSourceProvider} from './public-query-input.mjs';
import {exerciseUnaliasedColumnOrigins} from './unaliased-column-origin.mjs';
import {exerciseGraphArgumentChecks, graphArgumentCheckInventory, graphArgumentNoExecution,
  requireGraphArgumentCheckReport} from './graph-argument-check.mjs';

// Use the same finite Graph construction policy for CHECK and execution fixtures.
export const packedGraphConstructionCapacity = Object.freeze({
  max_graph_construction_edges: 1000,
  max_graph_construction_input_rows: 1000,
  max_graph_construction_nodes: 1000,
});

type DuckDbAdoption = Parameters<typeof adoptNativeDuckDbQueryFixture>[0];
type AdoptionInputs = Pick<DuckDbAdoption, 'database' | 'checkedEnvironment'> &
  Required<Pick<DuckDbAdoption, 'capacity'>>;
type Transport = 'local' | 'remote';
type Cleanup = (() => Promise<unknown>)[];
type CompleteCheck = Extract<Awaited<ReturnType<Client['check']>>, {outcome: 'completed'}>;
type CaseReport = Omit<Parameters<typeof requireGraphArgumentCheckReport>[0], 'cases' | 'completedInventory'> & {
  cases: {id: string; noExecution: unknown}[]; completedInventory: string[]; cleanupErrors?: string[];
};

async function openPackedCheckClient(mode: Transport, adoption: AdoptionInputs & {directory: string;
  alias?: string; sourceRead: 'allow' | 'deny'}, cleanup: Cleanup, observePhysicalStart: () => void) {
  const setup = process.env.ACTQL_TEST_QUERY_DUCKDB_ADOPTER;
  assert(setup, 'Packed CHECK needs its same-version Native adopter');
  const {directory} = adoption;
  execFileSync(process.execPath, [setup, JSON.stringify({...adoption, schema: 'main', table: 'records',
    reverseSourceFields: false})], {timeout: 30000});
  const {connect} = await import('@actql/node');
  let client: Client;
  if (mode === 'local') {
    client = await connect({mode, owner: 'local', durability: 'durable', installation: {directory}});
  } else {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const account = await readFile(resolve(directory, 'source/account.json'));
    const host = await openInstalledRemoteHttpHost({directory, authorization: {
      principal: 'operator', connection: 'cli', realization: 'duckdb-acquired', currentAccount: () => account,
      observe(event) {if (event === 'physical_start_reserved') observePhysicalStart();},
    }, authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined});
    cleanup.push(() => host.close());
    const server = createServer({key: await readFile('remote.key'), cert: await readFile('remote.crt')}, host.handler);
    await new Promise<void>((done, reject) => {server.once('error', reject); server.listen(0, '127.0.0.1', done);});
    cleanup.push(async () => {
      server.closeAllConnections();
      await new Promise<void>((done, reject) => server.close(error => error ? reject(error) : done()));
    });
    client = await connect({mode, durability: 'durable',
      endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`, token: 'fixture-token'});
  }
  cleanup.push(() => client.close());
  return client;
}

async function observePackedChecks(adoption: AdoptionInputs, directories: readonly string[],
  journal: ReturnType<typeof observePackedQueryJournal>) {
  const duckdb = await import('@duckdb/node-api');
  const observer = observeTwoSourceProvider(duckdb, {
    original: adoption.database,
    ...Object.fromEntries(directories.map(directory => [directory, resolve(directory, basename(adoption.database))])),
  });
  const observations = new Map<string, number>();
  return {
    opened(directory: string) {observations.set(directory, journal.writeCount(directory));},
    counts() {
      const {sourceIo, sourceReads, sourceReadSessions, sourceProviderOpens} = observer.snapshot();
      const combined = {runs: 0, dispatchReservations: 0, physicalReservations: 0,
        sourceOpens: sourceProviderOpens.length, sourceIo, sourceReads, sourceReadSessions};
      for (const [directory, writes] of observations) {
        assert.equal(journal.writeCount(directory), writes, 'CHECK writes no Journal transaction');
        const row = journal.counts(directory);
        for (const key of ['runs', 'dispatchReservations', 'physicalReservations'] as const) combined[key] += row[key];
      }
      return combined;
    },
    restore: observer.restore,
  };
}

export async function exercisePackedPublicChecks(mode: Transport, directory: string, adoption: AdoptionInputs,
  journal: ReturnType<typeof observePackedQueryJournal>, checkAql: boolean) {
  const sdk = await import('@actql/sdk');
  const observer = await observePackedChecks(adoption, [directory], journal);
  const cleanup: Cleanup = [];
  let physicalStarts = 0;
  let primary: unknown;
  try {
    const client = await openPackedCheckClient(mode, {...adoption, directory, alias: 'records', sourceRead: 'allow'},
      cleanup, () => {physicalStarts++;});
    observer.opened(directory);
    const options = {kind: 'text', scope: 'bound_input', format: 'sql'} as const;
    const first = await client.check('SELECT 1 AS n', options) as CompleteCheck;
    assert.equal(first.report.verdict, 'verified');
    assert.deepEqual(await client.check('SELECT 1 AS n', options), first);
    const invalid = await client.check('SELECT missing AS n', options) as CompleteCheck;
    assert.equal(invalid.report.verdict, 'invalid');
    assert.notEqual(invalid.report.context_ref, first.report.context_ref);
    if (checkAql) {
      const beforeAqlChecks = observer.counts();
      await exercisePublicAqlFormatCheck(client, sdk);
      assert.deepEqual(observer.counts(), beforeAqlChecks, 'AQL Check does not admit a Run or acquire a Source');
    }
    const beforeDiagnostics = observer.counts();
    await exerciseUnaliasedColumnOrigins(client, sdk);
    await exercisePublicCheckDiagnostics(client, sdk.getCheckInput);
    assert.deepEqual(observer.counts(), beforeDiagnostics, 'Check diagnostics must not admit a Run or perform provider I/O');
    for (const pair of [['e\u0301', 'é'], ['\r', '\n']]) {
      const refs = [];
      for (const x of pair) {
        const result = await client.check('SELECT @x AS n', {...options,
          parameterDeclarations: {x: {type: 'string'}}, parameters: {x}}) as CompleteCheck;
        assert.equal(result.report.verdict, 'verified');
        refs.push(result.report.context_ref);
      }
      assert.notEqual(refs[0], refs[1]);
    }
    const budget = await client.check('SELECT id FROM never_configured', {...options,
      parameterDeclarations: {x: {type: 'array', items: {type: 'number'}}},
      parameters: {x: Array(9000).fill(1)}}) as CompleteCheck;
    assert.equal(budget.report.verdict, 'undetermined');
    assert.deepEqual(budget.report.reasons, []);
    assert.deepEqual(budget.report.coverage, {limits: [{code: 'analysis_budget_exhausted'}],
      unresolved: [{boundary: 'source_resolution', reason: 'unresolved_protected'}]});
    assert.deepEqual(observer.counts(), graphArgumentNoExecution);
    assert.equal(physicalStarts, 0);
    await exercisePublicSubmissionParameters(client, sdk.getSubmissionOutcome);
    const {runs, dispatchReservations, physicalReservations} = journal.counts(directory);
    assert.deepEqual({runs, dispatchReservations, physicalReservations},
      {runs: 0, dispatchReservations: 0, physicalReservations: 0});
    assert.equal(physicalStarts, 0);
    console.log(`packed public check ${mode} passed`);
  } catch (error) {primary = error;}
  finally {
    for (const close of cleanup.reverse()) {
      try {await close();} catch (error) {primary ??= error;}
    }
    observer.restore();
  }
  if (primary !== undefined) throw primary;
}

export async function exercisePackedGraphArgumentChecks(mode: Transport, adoption: AdoptionInputs,
  journal: ReturnType<typeof observePackedQueryJournal>, checkWorker?: () => void) {
  const sdk = await import('@actql/sdk');
  const names = ['denied', 'absent'] as const;
  const directories = names.map(name => resolve(`graph-check-${mode}-${name}-state`));
  const reportPath = `graph-argument-check.${mode}.json`;
  const report: CaseReport = {version: 'actql-graph-argument-check/0.1', mode,
    expectedInventory: [...graphArgumentCheckInventory], completedInventory: [], cases: [],
    noExecution: null, physicalStartObservations: mode === 'remote' ? 0 : null,
    complete: false, primaryError: null};
  const save = () => writeFile(reportPath, JSON.stringify(report, null, 2) + '\n');
  const observer = await observePackedChecks(adoption, directories, journal);
  const capacity = {...packedGraphConstructionCapacity, ...adoption.capacity};
  const clients = new Map<typeof names[number], Client>();
  const cleanup: Cleanup = [];
  let primary: unknown;
  try {
    await save();
    for (const [index, name] of names.entries()) {
      const directory = directories[index];
      const client = await openPackedCheckClient(mode, {...adoption, capacity, directory,
        ...(name === 'denied' ? {alias: 'records'} : {}), sourceRead: 'deny'}, cleanup,
      () => {report.physicalStartObservations!++;});
      clients.set(name, client);
      observer.opened(directory);
    }
    await exerciseGraphArgumentChecks({denied: clients.get('denied')!, absent: clients.get('absent')!}, sdk, async id => {
      checkWorker?.();
      assert.equal(id, graphArgumentCheckInventory[report.completedInventory.length]);
      const noExecution = observer.counts();
      assert.deepEqual(noExecution, graphArgumentNoExecution, id);
      assert.equal(report.physicalStartObservations, mode === 'remote' ? 0 : null, id);
      report.completedInventory.push(id);
      report.cases.push({id, noExecution});
      await save();
    });
    report.noExecution = observer.counts();
    report.complete = true;
    requireGraphArgumentCheckReport(report, mode);
  } catch (error) {primary = error;}
  finally {
    try {report.noExecution = observer.counts();} catch (error) {primary ??= error;}
    for (const close of cleanup.reverse()) {
      try {await close();}
      catch (error) { (report.cleanupErrors ??= []).push(String(error)); primary ??= error; }
    }
    observer.restore();
    report.complete = primary === undefined && report.complete;
    report.primaryError = primary === undefined ? null : String(primary);
    try {await save();} catch (error) {primary ??= error;}
  }
  if (primary !== undefined) throw primary;
}
