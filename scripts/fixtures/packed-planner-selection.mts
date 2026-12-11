// Copied unchanged into the existing pack-once consumer. Only public installed
// package entry points and the shared acceptance fixture are imported.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {observePackedQueryJournal} from './packed-query-journal.mjs';
import {installPlannerSelectionFixture, exercisePlannerSelectionPublicQuery,
  plannerSelectionPlanningFor} from './planner-selection-public-query.mjs';

assert.equal((spawnSync('moon', ['version']).error as NodeJS.ErrnoException | undefined)?.code, 'ENOENT');
const root = resolve('planner-selection-acceptance');
const reportPath = resolve('planner-selection-packed-report.json');
type Summary = {
  status: 'running' | 'passed' | 'failed';
  runtime: {client: string; httpHost: string; toolchainAvailable: boolean};
  observations: Awaited<ReturnType<typeof exercisePlannerSelectionPublicQuery>>;
  cases?: number; error?: {name: string; message: string; code?: string};
};
const summary: Summary = {status: 'running', runtime: {client: '@actql/node',
  httpHost: '@actql/local-node/http-host', toolchainAvailable: false}, observations: []};
const persist = () => writeFile(reportPath, JSON.stringify(summary, null, 2) + '\n');
await persist();
const journal = observePackedQueryJournal();
try {
  const [{connect}, {openInstalledRemoteHttpHost}] = await Promise.all([
    import('@actql/node'), import('@actql/local-node/http-host'),
  ]);
  const duckdb: Parameters<typeof installPlannerSelectionFixture>[0]['duckdb'] = createRequire(fileURLToPath(new URL(
    './node_modules/@actql/local-node/package.json', import.meta.url)))('@duckdb/node-api');
  const environment: Parameters<typeof installPlannerSelectionFixture>[0]['environment'] = JSON.parse(await readFile('two-source-fixtures/left.environment.json', 'utf8'));
  const tls = {key: await readFile('remote.key'), cert: await readFile('remote.crt')};
  const installation = await installPlannerSelectionFixture({root, duckdb, environment,
    acquisitionPlanningFor: plannerSelectionPlanningFor});
  summary.observations = await exercisePlannerSelectionPublicQuery({
    connect, openInstalledRemoteHttpHost, root, installation, duckdb, tls,
    acceptedRuns: directory => journal.counts(directory, true).runs});
  summary.status = 'passed';
  summary.cases = summary.observations.length;
  console.log('Packed planner candidate selection: 22 Local/HTTPS cases passed');
} catch (error) {
  summary.status = 'failed';
  summary.error = {name: (error as Error).name, message: (error as Error).message,
    code: (error as NodeJS.ErrnoException).code};
  throw error;
} finally {
  journal.restore();
  await persist();
}
