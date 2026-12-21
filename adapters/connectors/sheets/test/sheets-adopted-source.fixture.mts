import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {writeFile} from 'node:fs/promises';
import {dirname, isAbsolute, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import type {AdoptPublishedSheetsSite} from './sheets-public-acceptance.fixture.mjs';

export function createPublishedSheetsSiteAdopter(adopter: string | undefined): AdoptPublishedSheetsSite {
  return async ({root, profilePath, profile, site, sourceConnection, principal, resources, cancellation}) => {
    assert(adopter && isAbsolute(adopter), 'Sheets Site requires the checkout adoption helper');
    const packageDirectory = dirname(fileURLToPath(import.meta.resolve('@actql/local-node')));
    const directory = join(root, 'adopted');
    const input = join(root, 'site-adoption.json');
    await writeFile(input, JSON.stringify({
      directory, profilePath, packageDirectory, profile, site, sourceConnection,
      realization: 'row-source-acquired', principal, principalId: principal,
      siteFile: 'site.json', resources, results: ['answer'], cancellation,
      artifactDirectory: join(packageDirectory, '_build/local-runtime'),
    }), {flag: 'wx', mode: 0o600});
    const {stdout: account} = await promisify(execFile)(process.execPath, [adopter, input],
      {encoding: 'buffer', timeout: 20_000, maxBuffer: 1_048_576});
    return {directory, account};
  };
}
