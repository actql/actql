import assert from 'node:assert/strict';
import {readFile, realpath, stat, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {connect} from '../../packages/node/index.mjs';
import {withPackedAdoptedHost} from '../../scripts/fixtures/packed-adopted-source-free.mjs';
import {readOpeningCases} from './client-read-opening-cases.fixture.mjs';
import {createReadScratch, prepareReadInstallation} from './fixtures/installed-read-observation.mjs';

for (const {name, run} of readOpeningCases('local')) {
  test(name, {timeout: 20000}, run);
}

test('local: the same adopted Result can be read after restoring the original Account file', {timeout: 20000}, async () => {
  const scratch = await createReadScratch('actql-result-account-restored-', 'same original adopted Account');
  const root = await realpath(scratch.path);
  await prepareReadInstallation(root, 'local', {resultName: 'main'});
  const directory = join(root, 'host');
  const accountPath = join(directory, 'source/account.json');
  const original = await readFile(accountPath, 'utf8');
  const sameSize = original.replace('"entry_id":"run-read"', '"entry_id":"run-copy"');
  assert.notEqual(sameSize, original);
  assert.equal(Buffer.byteLength(sameSize), Buffer.byteLength(original));
  const fileIdentity = async () => {
    const {dev, ino} = await stat(accountPath, {bigint: true});
    return {dev, ino};
  };
  const identity = await fileIdentity();
  let starts = 0;
  await withPackedAdoptedHost({mode: 'local', directory, realization: 'source-free-values',
    observe(name) {if (name === 'physical_start_reserved') starts++;}}, async options => {
    const client = await connect(options);
    try {
      const run = await client.startSource('SELECT 7 AS n', {format: 'sql'});
      assert.equal((await run.wait()).status, 'succeeded');
      const result = run.result('main');
      assert.deepEqual(await result.all(), [{n: 7}]);
      for (const changed of [sameSize, original + '\n']) {
        await writeFile(accountPath, changed);
        try {
          assert.deepEqual(await fileIdentity(), identity);
          await assert.rejects(result.all(), {code: 'ResultAccessDenied'});
        } finally {
          await writeFile(accountPath, original);
        }
        assert.deepEqual(await fileIdentity(), identity);
        assert.deepEqual(await result.all(), [{n: 7}]);
      }
    } finally {await client.close();}
  });
  assert.equal(starts, 1);
  scratch.passed();
  scratch.close();
});
