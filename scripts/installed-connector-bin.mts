import assert from 'node:assert/strict';
import {lstat, readdir} from 'node:fs/promises';
import {join} from 'node:path';

export async function inspectInstalledConnectorBins(modules: string,
  manifest: Readonly<{name?: unknown; bin?: unknown}> | null | undefined) {
  assert.equal(manifest?.bin, undefined, 'Unexpected Local Host bin declaration');
  const directory = join(modules, '.bin');
  const stat = await lstat(directory).catch(error => {
    if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;
  });
  if (stat) {
    assert(stat.isDirectory(), 'Installed .bin must be a real directory');
    assert.deepEqual(await readdir(directory), [], 'Unexpected installed command link');
  }
  return [];
}
