import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {lstat, mkdir, readFile, readdir, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {basename, join, resolve} from 'node:path';
import {test} from 'node:test';
import type {Client} from '@actql/node';
import {observePackedQueryJournal} from './packed-query-journal.mjs';

const journal = observePackedQueryJournal();
// Load the public Host after installing the SQLite observer.
const [{connect, open}, {openInstalledRemoteHttpHost}, {getSubmissionInput, getSubmissionOutcome}, {publishSource, publishEffect}] = await Promise.all([
  import('@actql/node'), import('@actql/local-node/http-host'), import('@actql/sdk'), import('@actql/local-node'),
]);
const program = await readFile('values.json', 'utf8');
const staticSql = 'SELECT 17 AS id';
const staticOptions = {format: 'sql'} as const;
const principal = 'operator';
const tls = {key: await readFile('remote.key'), cert: await readFile('remote.crt')};

const signing = generateKeyPairSync('ed25519');
const signingOnly = {reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: principal,
  publicKey: signing.publicKey.export({type: 'spki', format: 'pem'})}],
  hostKey: {keyId: 'host', privateKey: signing.privateKey.export({type: 'pkcs8', format: 'pem'})}};
const authorizationSettings = [
  ['omitted', undefined],
  ['empty', {}],
  ['signing-only', signingOnly],
  ['allow', undefined],
] as const;

const none = {runs: 0, dispatchReservations: 0, physicalReservations: 0};
const once = {runs: 1, dispatchReservations: 1, physicalReservations: 1};
const options = {format: 'json'} as const;

function assertAcceptedRun(directory: string, legacy: readonly string[]) {
  const observedWork = journal.counts(directory);
  const observedDatabases = journal.databaseFiles(directory);
  assert.deepEqual(observedWork, once);
  assert.deepEqual(observedDatabases.legacy, legacy);
  console.log(JSON.stringify({setting: basename(directory), ...observedWork, ...observedDatabases}));
}

async function rejectMissingAccount(client: Client) {
  assert.equal(client.profile.submissionEpoch, undefined);
  assert.throws(() => client.newSubmission(), {code: 'SubmissionEpochUnavailable'});
  await assert.rejects(client.run(program, options), {code: 'SubmissionEpochUnavailable'});
}

async function completeOneRun(client: Client) {
  const submissionRef = client.newSubmission();
  const run = await client.run(program, {...options, submissionRef});
  assert.equal((await run.wait()).status, 'succeeded');
  assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
  assert.deepEqual((await client.attach(run.ref)).ref, run.ref);
  assert.deepEqual((await client.run(program, {...options, submissionRef})).ref, run.ref);
}

for (const [setting, authorization] of authorizationSettings) {
  test(`packed Account boundary Local: ${setting}`, async () => {
    const stateDir = resolve(`account-boundary-local-${setting}`);
    if (authorization !== undefined) {
      const before = journal.transactionCount(stateDir);
      // Invalid JavaScript input must be refused before the adopted Journal is entered.
      await assert.rejects(Reflect.apply(open, undefined, [{stateDir, installation: {authorization}}]),
        {code: 'ClientExecutionProfileUnsupported'});
      assert.equal(journal.transactionCount(stateDir), before);
    }
    const client = await open({stateDir, durability: 'durable'});
    try {
      await completeOneRun(client);
      assertAcceptedRun(stateDir, []);
    } finally {await client.close();}
  });

  test(`packed Account boundary HTTPS: ${setting}`, async () => {
    const directory = resolve(`account-boundary-https-${setting}`);
    let authenticated: string | undefined = principal;
    const selectedAccount = await readFile(join(directory, 'source', 'account.json'));
    let activeAccount: Uint8Array | undefined = selectedAccount;
    let dispatches = 0;
    const authenticate = (header: string | undefined) =>
      header === 'Bearer account-boundary' ? authenticated : undefined;
    const authority = {principal, connection: 'cli', realization: 'source-free-values',
      currentAccount: (identity: string) => identity === principal ? activeAccount : undefined};
    if (setting !== 'allow') {
      const missing = resolve(`account-boundary-unadopted-${setting}`);
      await mkdir(missing);
      const legacy = {directory: missing, authenticate,
        ...(authorization === undefined ? {} : {authorization})};
      await assert.rejects(Reflect.apply(openInstalledRemoteHttpHost, undefined, [legacy]),
        {name: 'TypeError', message: 'InvalidInstalledRemoteHost'});
      await assert.rejects(openInstalledRemoteHttpHost({directory: missing, authenticate,
        authorization: {...authority, currentAccount: () => undefined}}),
      {name: 'TypeError', message: 'InvalidRemoteHostAuthorization'});
      journal.assertNoJournal(missing);
      assert.equal(journal.transactionCount(missing), 0);
      assert.deepEqual(journal.databaseFiles(missing), {combined: 0, legacy: []});
    }
    const host = await openInstalledRemoteHttpHost({directory, authenticate,
      authorization: {...authority, observe: event => {
        if (event === 'physical_start_reserved') dispatches++;
      }}});
    const server = createServer(tls, host.handler);
    let client: Client | undefined;
    try {
      await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
      if (setting !== 'allow') activeAccount = undefined;
      const beforeConnectionTransactions = journal.transactionCount(directory);
      const beforeConnection = journal.writeCount(directory);
      client = await connect({mode: 'remote', durability: 'durable', token: 'account-boundary',
        endpoint: 'https://127.0.0.1:' + (server.address() as AddressInfo).port});
      if (setting !== 'allow') {
        // Discovery observes the mounted installation once. The refused
        // submission itself creates no transaction and cannot issue an epoch.
        const afterDiscovery = journal.transactionCount(directory);
        assert.equal(afterDiscovery - beforeConnectionTransactions, 1);
        await rejectMissingAccount(client);
        assert.equal(journal.transactionCount(directory), afterDiscovery);
        assert.equal(journal.writeCount(directory), beforeConnection);
        await assert.rejects(client.explain(staticSql, staticOptions),
          {code: 'RunObservationAccessDenied', status: 403});
      } else {
        const beforeExplainWrites = journal.writeCount(directory);
        const plan = (await client.explain(staticSql, staticOptions)).plan;
        assert(plan.version === 'actql-plan-view/0.1');
        assert.match(plan.compiled_plan_cid, /^sha256:[0-9a-f]{64}$/u);
        assert.deepEqual(journal.counts(directory), none);
        assert.equal(journal.writeCount(directory), beforeExplainWrites);
        assert.equal(dispatches, 0);
        await completeOneRun(client);
        for (const [identity, account, expected] of [
          [principal, undefined, 'ClientRunStartDenied'],
          [principal + '-foreign', selectedAccount, 'ClientConnectionDenied'],
          [undefined, selectedAccount, 'ClientAuthenticationDenied'],
        ] as const) {
          const original = client.newSubmission();
          const before = journal.transactionCount(directory);
          const beforeWrites = journal.writeCount(directory);
          authenticated = identity;
          activeAccount = account;
          await assert.rejects(client.run(program, {...options, submissionRef: original}), error => {
            assert(error instanceof Error && 'code' in error);
            if (expected === 'ClientRunStartDenied') {
              assert.equal(error.code, expected);
              assert.equal('status' in error && error.status, 403);
              assert.ok(getSubmissionInput(error));
            } else {
              assert.equal(error.code, 'SubmissionUnknown');
              assert(error.cause instanceof Error && 'code' in error.cause);
              assert.equal(error.cause.code, expected);
            }
            assert.equal(getSubmissionOutcome(error), undefined);
            return true;
          });
          // The current Account check for an authenticated principal borrows
          // an adopted Read. Rejected peers never enter that Read.
          if (account !== undefined) assert.equal(journal.transactionCount(directory), before);
          assert.equal(journal.writeCount(directory), beforeWrites);
        }
      }
      const allowed = setting === 'allow';
      assert.equal(dispatches, allowed ? 1 : 0);
      if (allowed) {
        assertAcceptedRun(directory, []);
      } else {
        assert.deepEqual(journal.counts(directory), none);
        assert.equal(journal.writeCount(directory), beforeConnection);
        const observedDatabases = journal.databaseFiles(directory);
        assert.deepEqual(observedDatabases, {combined: 1, legacy: []});
        console.log(JSON.stringify({setting: basename(directory), ...none, ...observedDatabases}));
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

test('packed Host and connector publication refuse a retired root without changing it', async () => {
  const directory = resolve('retired-host-root');
  await mkdir(directory, {mode: 0o700});
  await mkdir(join(directory, 'requests'), {mode: 0o700});
  const oldJournal = join(directory, 'requests', 'client-requests.sqlite3');
  const original = Buffer.from('retained Request Journal');
  await writeFile(oldJournal, original, {flag: 'wx'});
  const originalStat = await lstat(oldJournal, {bigint: true});
  const account = await readFile(resolve('account-boundary-https-allow', 'source', 'account.json'));
  let dispatches = 0;
  const operations = [
    ['Local', async () => (await open({stateDir: directory})).close()],
    ['HTTPS', async () => (await openInstalledRemoteHttpHost({directory,
      authorization: {principal, connection: 'cli', realization: 'source-free-values',
        currentAccount: () => account, observe: event => {
          if (event === 'physical_start_reserved') dispatches++;
        }}, authenticate: () => principal})).close()],
    ['publishSource', () => publishSource({directory})],
    ['publishEffect', () => publishEffect({directory})],
  ] as const;
  for (const [entry, operation] of operations) {
    await assert.rejects(operation, error => {
      assert(error instanceof Error && 'code' in error, entry);
      const failure = error as Error & {code: unknown; primaryFailure?: {code: unknown}; cleanupPending?: boolean};
      assert.equal(failure.primaryFailure?.code ?? failure.code, 'LegacyHostRootFormat', entry);
      assert.notEqual(failure.cleanupPending, true, entry);
      return true;
    });
    journal.assertNoJournal(directory);
    assert.equal(journal.transactionCount(directory), 0, entry);
    assert.equal(dispatches, 0, entry);
    assert.deepEqual(await readdir(directory), ['requests'], entry);
    assert.deepEqual(await readdir(join(directory, 'requests')), ['client-requests.sqlite3'], entry);
    const current = await lstat(oldJournal, {bigint: true});
    assert.deepEqual([current.ino, current.mode], [originalStat.ino, originalStat.mode], entry);
    assert.deepEqual(await readFile(oldJournal), original, entry);
  }
});

test.after(() => journal.restore());
