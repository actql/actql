import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {userInfo} from 'node:os';
import {basename, resolve} from 'node:path';
import {test} from 'node:test';
import type {Client} from '@actql/node';
import {observePackedQueryJournal} from './packed-query-journal.mjs';

const journal = observePackedQueryJournal();
// Load the public Host after installing the SQLite observer.
const [{connect, open}, {openInstalledRemoteHttpHost}, {getSubmissionOutcome}] = await Promise.all([
  import('@actql/node'), import('@actql/local-node/http-host'), import('@actql/sdk'),
]);
const program = await readFile('values.json', 'utf8');
const principal = userInfo().username;
const tls = {key: await readFile('remote.key'), cert: await readFile('remote.crt')};

const accountConfiguration = JSON.stringify({
  account_id: 'packed-account-boundary',
  entries: [{connection: {all: true}, entry_id: 'owner', exclusions: [],
    operation: {all: true}, outcome: 'allow', principal: {any_of: [principal]},
    resource: {all: true}}],
  version: 'actql-execution-account-config/0.1',
});

const signing = generateKeyPairSync('ed25519');
const signingOnly = {reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: principal,
  publicKey: signing.publicKey.export({type: 'spki', format: 'pem'})}],
  hostKey: {keyId: 'host', privateKey: signing.privateKey.export({type: 'pkcs8', format: 'pem'})}};
const authorizationSettings = [
  ['omitted', undefined],
  ['empty', {}],
  ['signing-only', signingOnly],
  ['allow', {...signingOnly, accountConfiguration}],
] as const;

const none = {runs: 0, dispatchReservations: 0, physicalReservations: 0};
const once = {runs: 1, dispatchReservations: 1, physicalReservations: 1};
const combined = {combined: 1, legacy: []};
const legacy = {combined: 0, legacy: ['client-requests.sqlite3', 'delivery-attempts.sqlite3']};
const legacySigned = {combined: 0, legacy: ['checkpoint-journal.sqlite3', ...legacy.legacy]};
const options = {format: 'json'} as const;

function assertObservation(directory: string, work: typeof none,
    databases: ReturnType<typeof journal.databaseFiles>) {
  const observedWork = journal.counts(directory);
  const observedDatabases = journal.databaseFiles(directory);
  assert.deepEqual(observedWork, work);
  assert.deepEqual(observedDatabases, databases);
  console.log(JSON.stringify({setting: basename(directory), ...observedWork, ...observedDatabases}));
}

async function rejectMissingAccount(client: Client) {
  assert.equal(client.profile.submissionEpoch, undefined);
  assert.throws(() => client.newSubmission(), {code: 'SubmissionEpochUnavailable'});
  await assert.rejects(client.startSource(program, options), {code: 'SubmissionEpochUnavailable'});
}

async function completeOneRun(client: Client) {
  const submissionRef = client.newSubmission();
  const run = await client.startSource(program, {...options, submissionRef});
  assert.equal((await run.wait()).status, 'succeeded');
  assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
  assert.deepEqual((await client.attach(run.ref)).ref, run.ref);
  assert.deepEqual((await client.startSource(program, {...options, submissionRef})).ref, run.ref);
}

for (const [setting, authorization] of authorizationSettings) {
  test(`packed Account boundary Local: ${setting}`, async () => {
    const stateDir = resolve(`account-boundary-local-${setting}`);
    const client = await open({stateDir, durability: 'durable',
      ...(authorization === undefined ? {} : {installation: {authorization}})});
    try {
      await completeOneRun(client);
      assertObservation(stateDir, once, setting === 'allow' ? legacySigned : combined);
    } finally {await client.close();}
  });

  test(`packed Account boundary HTTPS: ${setting}`, async () => {
    const directory = resolve(`account-boundary-https-${setting}`);
    let authenticated: string | undefined = principal;
    let dispatches = 0;
    const host = await openInstalledRemoteHttpHost({directory,
      ...(authorization === undefined ? {} : {authorization}),
      authenticate: header => header === 'Bearer account-boundary' ? authenticated : undefined,
      beforeDispatch: () => {dispatches++;}});
    const server = createServer(tls, host.handler);
    let client: Client | undefined;
    try {
      await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
      const beforeConnection = journal.transactionCount(directory);
      client = await connect({mode: 'remote', durability: 'durable', token: 'account-boundary',
        endpoint: 'https://127.0.0.1:' + (server.address() as AddressInfo).port});
      if (setting !== 'allow') {
        await rejectMissingAccount(client);
        assert.equal(journal.transactionCount(directory) - beforeConnection, 0);
        const plan = await client.plan('SELECT 17 AS id', {format: 'sql'});
        assert(plan.version === 'actql-plan-view/0.1');
        assert.match(plan.compiled_plan_cid, /^sha256:[0-9a-f]{64}$/u);
      } else {
        await completeOneRun(client);
        for (const [identity, expected] of [
          [principal + '-foreign', 'ClientConnectionDenied'], [undefined, 'ClientAuthenticationDenied'],
        ] as const) {
          const original = client.newSubmission();
          const before = journal.transactionCount(directory);
          authenticated = identity;
          await assert.rejects(client.startSource(program, {...options, submissionRef: original}), error => {
            assert(error instanceof Error && 'code' in error);
            assert.equal(error.code, 'SubmissionUnknown');
            assert(error.cause instanceof Error && 'code' in error.cause);
            assert.equal(error.cause.code, expected);
            assert.equal(getSubmissionOutcome(error), undefined);
            return true;
          });
          assert.equal(journal.transactionCount(directory) - before, 0);
        }
      }
      const allowed = setting === 'allow';
      assert.equal(dispatches, allowed ? 1 : 0);
      if (allowed) {
        assertObservation(directory, once, combined);
      } else {
        journal.assertNoJournal(directory);
        assert.equal(journal.transactionCount(directory), 0);
        console.log(JSON.stringify({setting: basename(directory), ...none, ...journal.databaseFiles(directory)}));
      }
    } finally {
      try {await client?.close();}
      finally {
        server.closeAllConnections();
        try {await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));}
        finally {await host.close();}
      }
    }
  });
}

test.after(() => journal.restore());
