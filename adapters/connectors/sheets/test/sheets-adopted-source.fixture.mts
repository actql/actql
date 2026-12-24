import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {dirname, isAbsolute, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {checked as checkRuntimeResult} from '../../../host-common/runtime-result.mjs';
import type {rowSourceCheckEnvironment} from '../../../host-node/installed-row-source-environment.mjs';
import type {AdoptPublishedSheetsSite} from './sheets-public-acceptance.fixture.mjs';

export function createPublishedSheetsSiteAdopter(adopter: string | undefined): AdoptPublishedSheetsSite {
  return async ({root, profilePath, profile, site, sourceConnection, principal, resources, cancellation}) => {
    assert(adopter && isAbsolute(adopter), 'Sheets Site requires the checkout adoption helper');
    const packageDirectory = dirname(fileURLToPath(import.meta.resolve('@actql/local-node')));
    const directory = join(root, 'adopted');
    const configuration = join(directory, 'source');
    const sheetsProfile = profile as Readonly<{connectorId: string; publicationPath: string; rangeCommand?: true | 'clear'}>;
    const sheetsSite = site as Readonly<{columns: readonly object[]}>;
    const publicationName = 'publication.json';
    const publication = await readFile(sheetsProfile.publicationPath, 'utf8');
    const adoptedProfile = {...profile, siteProfilePath: join(configuration, 'site.json'),
      publicationPath: join(configuration, publicationName)};
    let environment: string | undefined;
    if (!sheetsProfile.rangeCommand) {
      const at = (relative: string) => pathToFileURL(join(packageDirectory, relative));
      const [moon, base, builder, {checked}] = await Promise.all([
        import(at('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js').href),
        readFile(at('spec/local-check-environment.json'), 'utf8'),
        import(at('adapters/host-node/installed-row-source-environment.mjs').href) as
          Promise<{rowSourceCheckEnvironment: typeof rowSourceCheckEnvironment}>,
        import(at('adapters/host-common/runtime-result.mjs').href) as
          Promise<{checked: typeof checkRuntimeResult}>,
      ]);
      const declaration = checked(moon.clientProgramRowSourceRestoreDeclaration(
        sheetsProfile.connectorId, 'sheets', 'sheets/0.1',
        JSON.stringify({views: [{resource: 'rows', resource_kind: 'sheet_rows', fields: sheetsSite.columns}]}),
        JSON.parse(publication).catalogCid));
      environment = builder.rowSourceCheckEnvironment(base.trimEnd(),
        JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration))).wire;
    }
    const input = join(root, 'site-adoption.json');
    await writeFile(input, JSON.stringify({
      directory, profilePath, packageDirectory, profile: adoptedProfile, site, sourceConnection, environment,
      selectedConfiguration: {[publicationName]: publication},
      realization: 'row-source-acquired', principal, principalId: principal,
      siteFile: 'site.json', resources, results: ['answer'], cancellation,
      artifactDirectory: join(packageDirectory, '_build/local-runtime'),
    }), {flag: 'wx', mode: 0o600});
    const {stdout: account} = await promisify(execFile)(process.execPath, [adopter, input],
      {encoding: 'buffer', timeout: 20_000, maxBuffer: 1_048_576});
    return {directory, account};
  };
}
