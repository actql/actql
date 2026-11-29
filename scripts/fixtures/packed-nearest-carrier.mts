// Runs only in the empty installation prepared by test-packed-public-query.
// This fixture uses public package exports, not checkout runtime paths.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {resolve, join} from 'node:path';
import {userInfo} from 'node:os';
import {DatabaseSync} from 'node:sqlite';
import {createServer} from 'node:https';
import {connect, type NodeConnectionOptions} from '@actql/node';
import {createInstalledConnectorTable} from '@actql/local-node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import * as moon from '@actql/local-node/runtime';
import * as helpers from '@actql/local-node/connector-installation';
import {installNearestCarrierFixture} from './nearest-carrier-installed-source.mjs';
import {nearestCarrierFixtureDirectory} from './nearest-carrier-source-data.mjs';
import {selectReleaseNearestCarrierCases} from '../release-nearest-carrier-query-cases.mjs';
import {selectReleaseNearestShorthandMatrix} from '../release-nearest-shorthand-query-cases.mjs';
const {successes, refusals} = process.env.ACTQL_TEST_NEAREST_SHORTHAND === '1'
  ? await selectReleaseNearestShorthandMatrix(nearestCarrierFixtureDirectory)
  : await selectReleaseNearestCarrierCases(nearestCarrierFixtureDirectory);
import {exercisePublicQueryInput} from './public-query-input.mjs';
import {createVerifiedCaseReceipts} from './cte-value-table-receipts.mjs';
import {encodeRetainedFixture} from './retained-fixture-values.mjs';
import {requireCompleteInventory, transportWorker} from './packed-query-transport-owner.mjs';

const mode = process.env.ACTQL_TEST_QUERY_TRANSPORT;
assert.ok(mode === 'local' || mode === 'remote');
const worker = transportWorker();
const directory = resolve(`nearest-state-${mode}`);
type FixtureInput = Parameters<typeof installNearestCarrierFixture>[0];
const installed = await installNearestCarrierFixture({moon: moon as unknown as FixtureInput['moon'],
  helpers: helpers as unknown as FixtureInput['helpers'],
  createInstalledConnectorTable, directory: resolve(`nearest-installation-${mode}`)});
const {connectorTable, sourceProfilePath, observations} = installed;
const inventoryKey = (kind: 'successes' | 'refusals', index: number, item: {name: string}) => JSON.stringify(['nearest-carrier', kind, index, item.name,
  createHash('sha256').update(encodeRetainedFixture(item)).digest('hex')]);
const expectedInventory = (['successes', 'refusals'] as const).flatMap(kind =>
  ({successes, refusals})[kind].map((item, index) => inventoryKey(kind, index, item)));
const completedInventory: string[] = [];
const receipts = createVerifiedCaseReceipts(mode, writeFile, {
  prefix: 'nearest-carrier', version: 'actql-nearest-carrier-acceptance/0.1',
});
const observe = () => {
  const journal = new DatabaseSync(join(directory, 'requests', 'client-requests.sqlite3'), {readOnly: true});
  try {
    const row = journal.prepare('SELECT COUNT(*) AS count FROM client_requests').get();
    assert(typeof row?.count === 'number');
    return {...observations, acceptedRuns: row.count};
  } finally { journal.close(); }
};
let primary: unknown;
let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
let server: ReturnType<typeof createServer> | undefined;
try {
  const installation = {directory, sourceProfilePath, connectorTable};
  let options: NodeConnectionOptions = {mode: 'local', owner: 'local', durability: 'durable', installation};
  if (mode === 'remote') {
    host = await openInstalledRemoteHttpHost({...installation,
      authenticate: header => header === 'Bearer fixture-token' ? userInfo().username : undefined});
    const current = createServer({key: await readFile('remote.key'), cert: await readFile('remote.crt')}, host.handler);
    server = current;
    await new Promise<void>(resolve => current.listen(0, '127.0.0.1', resolve));
    const address = current.address();
    assert(address && typeof address !== 'string');
    options = {mode: 'remote', endpoint: `https://127.0.0.1:${address.port}/`,
      token: 'fixture-token', durability: 'durable'};
  }
  await exercisePublicQueryInput(connect, options, {
    requestPrefix: `packed-nearest-carrier-${mode}`, observe, successes, refusals,
    prepareCase: () => worker.check(),
    async completedCase(item) {
      await receipts.record(item);
      const index = successes.findIndex(candidate => candidate.name === item.name);
      completedInventory.push(inventoryKey('successes', index, successes[index]));
    },
    async completedRefusal(item) {
      await receipts.recordRefusal(item);
      const index = refusals.findIndex(candidate => candidate.name === item.name);
      completedInventory.push(inventoryKey('refusals', index, refusals[index]));
    },
  });
  assert.equal(observe().acceptedRuns, successes.length);
  assert.equal(observations.sourceReadSessions, successes.reduce((n,item)=>n+item.sourceReadSessionCount,0));
  assert.equal(observations.sourceReads, successes.reduce((n,item)=>n+item.sourceReadCount,0));
  assert.equal(observations.acceptedPages, successes.reduce((n,item)=>n+item.sourceReadCount,0));
  assert.equal(observations.issuedGrants, successes.reduce((n,item)=>n+item.sourceReadCount,0));
  requireCompleteInventory(expectedInventory, completedInventory);
} catch (error) {
  primary = error;
} finally {
  if (server !== undefined) {
    const current = server;
    current.closeAllConnections();
    await new Promise<Error | undefined>(resolve => current.close(resolve));
  }
  try { await host?.close(); } catch (error) { primary ??= error; }
  if (primary === undefined && observations.closedSites !== 1) {
    primary = new Error('NearestFixtureSiteCleanupIncomplete');
  }
  // Retain actual incomplete inventories on the first error, with no retry.
  await writeFile(`transport-completion.${mode}.json`, JSON.stringify({mode,
    expectedInventory, completedInventory, expectedRetainedCohorts: 0,
    needsTail: false, complete: primary === undefined,
    actualNormal: completedInventory.filter(key => JSON.parse(key)[1] === 'successes').length,
    actualRefusal: completedInventory.filter(key => JSON.parse(key)[1] === 'refusals').length,
    observations, primaryError: (primary as {message?: unknown} | null | undefined)?.message}) + '\n');
  await writeFile(`retained-cohort-results.${mode}.json`, encodeRetainedFixture([]));
}
if (primary !== undefined) throw primary;
await receipts.complete();
