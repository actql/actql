import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {dirname, isAbsolute, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {declaredSourceFixtureEnvironment} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import type {AdoptPublishedSheetsSite} from './sheets-public-acceptance.fixture.mjs';

export function createPublishedSheetsSiteAdopter(adopter: string | undefined): AdoptPublishedSheetsSite {
  return async ({root, profile, site, declared, sourceConnection, principal, resources, cancellation,
    effectProfilePath, reviewer}) => {
    assert(adopter && isAbsolute(adopter), 'Sheets Site requires the checkout adoption helper');
    const packageDirectory = dirname(fileURLToPath(import.meta.resolve('@actql/local-node')));
    const directory = join(root, 'adopted');
    const configuration = join(directory, 'source');
    const publicationName = 'publication.json';
    const publication = await readFile(profile.publicationPath, 'utf8');
    assert.equal(JSON.parse(publication).catalogCid, declared.catalog_cid);
    const effect = JSON.parse(await readFile(effectProfilePath, 'utf8')) as Readonly<{accountConfigurationWire: string}>;
    const adoptedProfile = {...profile, siteProfilePath: join(configuration, 'site.json'),
      publicationPath: join(configuration, publicationName)};
    const base = await readFile(join(packageDirectory, 'spec/local-check-environment.json'), 'utf8');
    const {commands = []} = JSON.parse(declared.catalog) as {commands?: readonly unknown[]};
    const environment = declaredSourceFixtureEnvironment(base, {...declared, view_bodies: declared.source_views,
      command_bodies: commands.map(canonicalJson)}).wire;
    const input = join(root, 'site-adoption.json');
    await writeFile(input, JSON.stringify({
      directory, profile: adoptedProfile, site, sourceConnection, environment,
      selectedConfiguration: {[publicationName]: publication},
      realization: 'row-source-acquired', principal,
      siteFile: 'site.json', resources, results: ['answer'], cancellation,
      effect: {profile: effect, publicationFile: publicationName, reviewer, issuer: site.credentialAuthorityId},
      artifactDirectory: join(packageDirectory, '_build/local-runtime'),
    }), {flag: 'wx', mode: 0o600});
    const {stdout: account} = await promisify(execFile)(process.execPath, [adopter, input],
      {encoding: 'buffer', timeout: 20_000, maxBuffer: 1_048_576});
    return {directory, account};
  };
}
