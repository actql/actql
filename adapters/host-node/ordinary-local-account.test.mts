import assert from 'node:assert/strict';
import {mkdtemp, readFile, rename, rm, stat, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {connectEmbeddedLocal} from './embedded-local.mjs';
import {prepareOrdinaryHostJournal} from './ordinary-host-journal.mjs';

type AccountDocument = {
  bootstrap: {profile_id: string};
  entries: {entry_id: string; outcome: string; resource: {any_of?: string[]; all?: boolean}}[];
};
const fixtureOptions = {mode: 'local', owner: 'local'} as const;
const durableAccountFiles = ['source/account.json', 'state/account.json', 'state/initialization.json'];

async function fixture(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-standard-account-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  return {directory, originals: () =>
    Promise.all(durableAccountFiles.map(name => readFile(join(directory, name))))};
}

for (const diagnostics of [false, true]) {
  test(`standard Local retains its original Account and observes a live Result denial${diagnostics ? ' with diagnostics' : ''}`, async t => {
    const {directory, originals} = await fixture(t);
    const liveAccount = join(directory, 'account', 'account.json');
    const notices: string[] = [];
    const open = () => connectEmbeddedLocal({...fixtureOptions, installation: {directory,
      ...(diagnostics ? {authorization: {observe: (name: string) => {notices.push(name);}}} : {})}});
    let client = await open();
    try {
      const run = await client.startSource('SELECT 7 AS id |> RESULT answer;', {format: 'aql'});
      assert.equal((await run.wait({signal: AbortSignal.timeout(10_000)})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), [{id: 7}]);
      const original = await originals();
      const allowed = await readFile(liveAccount, 'utf8');
      assert.equal((await stat(liveAccount)).mode & 0o777, 0o600);
      const account = JSON.parse(allowed) as AccountDocument;
      assert.equal(account.bootstrap.profile_id, 'actql-local-standard');
      const resultRead = account.entries.find(entry => entry.entry_id === 'local-result-read');
      assert.ok(resultRead);
      resultRead.outcome = 'deny';
      resultRead.resource = {any_of: ['result/answer']};
      const denied = JSON.stringify(account);
      const beforeDenial = notices.length;
      await writeFile(liveAccount, denied);
      await assert.rejects(run.result('answer').all(), {code: 'ResultAccessDenied'});
      assert.equal(notices.length, beforeDenial);
      assert.deepEqual(await originals(), original);
      await client.close();

      client = await open();
      const reopened = await client.attach(run.ref);
      assert.deepEqual(reopened.ref, run.ref);
      await assert.rejects(reopened.result('answer').all(), {code: 'ResultAccessDenied'});
      assert.equal(await readFile(liveAccount, 'utf8'), denied);
      assert.deepEqual(await originals(), original);
      await writeFile(liveAccount, allowed);
      assert.deepEqual(await reopened.result('answer').all(), [{id: 7}]);
      await assert.rejects(stat(join(directory, 'reviewer.pem')), {code: 'ENOENT'});
    } finally {await client.close();}
  });
}

test('standard Local rejects an invalid Account subject before publishing an Account', async t => {
  const {directory} = await fixture(t);
  const journal = prepareOrdinaryHostJournal({host: {}, installation: {root: directory}, generation: {}});
  try {
    await assert.rejects(journal.openCanonicalValuesInstallation({
      directory: join(directory, 'publication'), capacityBytes: 65536, maxObjects: 8,
      maxObjectBytes: 4096, maxContractNodes: 100, maxContractDepth: 10,
    }, {profile: 'standard', principal: 'ordinary-test', observedAt: '2026-10-13T00:00:04.000Z',
      moon: moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'],
      subjects: {controlConnection: 'actql-remote-host', configuredConnections: [''], modelTasks: []}}),
    {code: 'MoonBitHostFailure'});
  } finally {assert.equal((await journal.close()).pending, false);}
  for (const path of ['source/account.json', 'account/account.json', 'state/client.sqlite3']) {
    await assert.rejects(stat(join(directory, path)), {code: 'ENOENT'});
  }
});

test('invalid explicit Account configuration does not create a default Account', async t => {
  const {directory} = await fixture(t);
  await assert.rejects(connectEmbeddedLocal({...fixtureOptions, installation: {directory,
    authorization: {accountConfiguration: '{invalid explicit Account'}}}),
  SyntaxError);
  for (const path of ['source/account.json', 'account/account.json', 'state/client.sqlite3']) {
    await assert.rejects(stat(join(directory, path)), {code: 'ENOENT'});
  }
});

test('standard Local does not recreate a missing original Account after adoption', async t => {
  const {directory, originals} = await fixture(t);
  const open = () => connectEmbeddedLocal({...fixtureOptions, installation: {directory}});
  const first = await open();
  await first.close();
  const original = await originals();
  const account = join(directory, 'account', 'account.json');
  const parked = account + '.test-original';
  const live = await readFile(account);
  await rename(account, parked);
  await assert.rejects(open(), error => {
    const failure = error as {code?: string; primaryFailure?: {code?: string}};
    return failure.code === 'InstalledHostInitializationFailed' &&
      failure.primaryFailure?.code === 'LocalAccountJournalOriginalUnavailable';
  });
  await assert.rejects(stat(account), {code: 'ENOENT'});
  assert.deepEqual(await readFile(parked), live);
  assert.deepEqual(await originals(), original);
  await rename(parked, account);
  const restored = await open();
  await restored.close();
  assert.deepEqual(await originals(), original);
});
