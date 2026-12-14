import assert from 'node:assert/strict';
import {lstat, mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {closePreparedLocalPublicationStoreOwnership, prepareCanonicalLocalPublicationOwnership}
  from './prepared-publication-store-ownership.mjs';

test('combined Store ownership validates the closed bounds before any filesystem acquisition', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-combined-store-bootstrap-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const directory = join(parent, 'publication');
  for (const limits of [null, true, {}, {maxWireBytes: 10},
    {maxWireBytes: 0, maxDirectoryEntries: 1}, {maxWireBytes: -1, maxDirectoryEntries: 1},
    {maxWireBytes: 1, maxDirectoryEntries: Infinity}, {maxWireBytes: 1, maxDirectoryEntries: 1, grant: true}]) {
    await assert.rejects(prepareCanonicalLocalPublicationOwnership(directory, limits, undefined),
      {code: 'InvalidPublicationStoreBootstrapBounds'});
    await assert.rejects(lstat(directory), {code: 'ENOENT'});
  }
  const owner = await prepareCanonicalLocalPublicationOwnership(directory,
    {maxWireBytes: 16384, maxDirectoryEntries: 64}, undefined);
  try {
    assert.equal((await lstat(directory)).isDirectory(), true);
  } finally {
    assert.equal((await closePreparedLocalPublicationStoreOwnership(owner)).pending, false);
  }
});
