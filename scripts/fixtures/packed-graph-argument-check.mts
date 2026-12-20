import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {basename, resolve} from 'node:path';
import type {Client} from '@actql/node';
import type {adoptNativeDuckDbQueryFixture} from './native-duckdb-query-adoption.mjs';
import type {observePackedQueryJournal} from './packed-query-journal.mjs';
import {observeTwoSourceProvider} from './public-query-input.mjs';
import {exerciseGraphArgumentChecks, graphArgumentCheckInventory, graphArgumentNoExecution,
  requireGraphArgumentCheckReport} from './graph-argument-check.mjs';

type AdoptionInputs = Pick<Parameters<typeof adoptNativeDuckDbQueryFixture>[0],
  'database' | 'checkedEnvironment' | 'capacity'>;
type CaseReport = Omit<Parameters<typeof requireGraphArgumentCheckReport>[0], 'cases' | 'completedInventory'> & {
  cases: {id: string; noExecution: unknown}[]; completedInventory: string[]; cleanupErrors?: string[];
};

export async function exercisePackedGraphArgumentChecks(mode: 'local' | 'remote', adoption: AdoptionInputs,
  journal: ReturnType<typeof observePackedQueryJournal>, checkWorker?: () => void) {
  const setup = process.env.ACTQL_TEST_QUERY_DUCKDB_ADOPTER;
  assert(setup, 'Packed Graph CHECK needs its same-version Native adopter');
  const [{connect}, sdk, {openInstalledRemoteHttpHost}, duckdb] = await Promise.all([
    import('@actql/node'), import('@actql/sdk'), import('@actql/local-node/http-host'), import('@duckdb/node-api'),
  ]);
  const names = ['denied', 'absent'] as const;
  const directories = names.map(name => resolve(`graph-check-${mode}-${name}-state`));
  const reportPath = `graph-argument-check.${mode}.json`;
  const report: CaseReport = {version: 'actql-graph-argument-check/0.1', mode,
    expectedInventory: [...graphArgumentCheckInventory], completedInventory: [], cases: [],
    noExecution: null, physicalStartObservations: mode === 'remote' ? 0 : null,
    complete: false, primaryError: null};
  const save = () => writeFile(reportPath, JSON.stringify(report, null, 2) + '\n');
  const observer = observeTwoSourceProvider(duckdb, {
    original: adoption.database,
    ...Object.fromEntries(directories.map(directory => [directory, resolve(directory, basename(adoption.database))])),
  });
  // The previous Host supplied these finite ceilings when the profile omitted them.
  const capacity = {max_graph_construction_edges: 1000, max_graph_construction_input_rows: 1000,
    max_graph_construction_nodes: 1000, ...adoption.capacity};
  const clients = new Map<typeof names[number], Client>();
  const cleanup: (() => Promise<unknown>)[] = [];
  const observations: {directory: string; writes: number}[] = [];
  const counts = () => {
    const {sourceIo, sourceReads, sourceReadSessions, sourceProviderOpens} = observer.snapshot();
    const combined = {runs: 0, dispatchReservations: 0, physicalReservations: 0,
      sourceOpens: sourceProviderOpens.length, sourceIo, sourceReads, sourceReadSessions};
    for (const {directory, writes} of observations) {
      assert.equal(journal.writeCount(directory), writes, 'Graph CHECK writes no Journal transaction');
      const row = journal.counts(directory);
      for (const key of ['runs', 'dispatchReservations', 'physicalReservations'] as const) combined[key] += row[key];
    }
    return combined;
  };
  let primary: unknown;
  try {
    await save();
    for (const [index, name] of names.entries()) {
      const directory = directories[index];
      execFileSync(process.execPath, [setup, JSON.stringify({...adoption, capacity, directory, schema: 'main', table: 'records',
        ...(name === 'denied' ? {alias: 'records'} : {}), sourceRead: 'deny', reverseSourceFields: false})],
      {timeout: 30000});
      let client: Client;
      if (mode === 'local') {
        client = await connect({mode, owner: 'local', durability: 'durable', installation: {directory}});
      } else {
        const account = await readFile(resolve(directory, 'source/account.json'));
        const host = await openInstalledRemoteHttpHost({directory, authorization: {
          principal: 'operator', connection: 'cli', realization: 'duckdb-acquired', currentAccount: () => account,
          observe(event) {if (event === 'physical_start_reserved') report.physicalStartObservations!++;},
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
      clients.set(name, client);
      observations.push({directory, writes: journal.writeCount(directory)});
    }
    await exerciseGraphArgumentChecks({denied: clients.get('denied')!, absent: clients.get('absent')!}, sdk, async id => {
      checkWorker?.();
      assert.equal(id, graphArgumentCheckInventory[report.completedInventory.length]);
      const noExecution = counts();
      assert.deepEqual(noExecution, graphArgumentNoExecution, id);
      assert.equal(report.physicalStartObservations, mode === 'remote' ? 0 : null, id);
      report.completedInventory.push(id);
      report.cases.push({id, noExecution});
      await save();
    });
    report.noExecution = counts();
    report.complete = true;
    requireGraphArgumentCheckReport(report, mode);
  } catch (error) {primary = error;}
  finally {
    try {report.noExecution = counts();} catch (error) {primary ??= error;}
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
