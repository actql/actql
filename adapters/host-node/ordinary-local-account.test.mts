import assert from 'node:assert/strict';
import {mkdtemp, readFile, rename, rm, stat, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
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
