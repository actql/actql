import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {dirname, isAbsolute, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {checked as checkRuntimeResult} from '../../../host-common/runtime-result.mjs';
import {canonicalJson, contentCid} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {declaredSourceFixtureEnvironment} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import type {AdoptPublishedSheetsSite} from './sheets-public-acceptance.fixture.mjs';

export function createPublishedSheetsSiteAdopter(adopter: string | undefined): AdoptPublishedSheetsSite {
  return async ({root, profile, site, sourceConnection, principal, resources, cancellation,
    effectProfilePath, reviewer}) => {
    assert(adopter && isAbsolute(adopter), 'Sheets Site requires the checkout adoption helper');
    const packageDirectory = dirname(fileURLToPath(import.meta.resolve('@actql/local-node')));
    const directory = join(root, 'adopted');
    const configuration = join(directory, 'source');
    const sheetsProfile = profile as Readonly<{connectorId: string; publicationPath: string; rangeCommand?: true | 'clear'}>;
    const sheetsSite = site as Readonly<{columns: readonly {name: string; type: string; nullable: boolean}[];
      gridRange: Readonly<Record<string, number>>}>;
    const publicationName = 'publication.json';
    const publication = await readFile(sheetsProfile.publicationPath, 'utf8');
    const effect = JSON.parse(await readFile(effectProfilePath, 'utf8')) as Readonly<{accountConfigurationWire: string}>;
    const adoptedProfile = {...profile, siteProfilePath: join(configuration, 'site.json'),
      publicationPath: join(configuration, publicationName)};
    const at = (relative: string) => pathToFileURL(join(packageDirectory, relative));
    const [moon, base, {checked}] = await Promise.all([
      import(at('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js').href),
      readFile(at('spec/local-check-environment.json'), 'utf8'),
      import(at('adapters/host-common/runtime-result.mjs').href) as
        Promise<{checked: typeof checkRuntimeResult}>,
    ]);
    let declarationWire: string;
    if (sheetsProfile.rangeCommand) {
      const provider = await import(at('_build/js/release/build/connectors/sheets/host_node/host_node.js').href);
      const schema = Object.fromEntries(sheetsSite.columns.map(({name, type, nullable}) => [name, {type, nullable}]));
      const view = (resource: string, resource_kind: string, shape: object) => ({
        resource, resource_kind, schema_wire: canonicalJson(shape), schema_cid: contentCid(shape),
      });
      const views = {views: [view('rows', 'sheet_rows', schema),
        view('range_target', 'sheet_range', {target: {type: 'resource_ref', resource_kind: 'sheet_range', nullable: false}})]};
      const relation = checked(moon.clientProgramRowSourceRestoreRelationDeclaration(
        sheetsProfile.connectorId, 'sheets', 'sheets/0.1', JSON.stringify(views), undefined));
      const bounds = [2_000_000, 200_000, 32, 6_400] as const;
      const command = sheetsProfile.rangeCommand === 'clear'
        ? provider.sheetsClearCommandJson : provider.sheetsRangeCommandJson;
      const commandWire = checked(command(sheetsProfile.connectorId,
        JSON.stringify(sheetsSite.columns), JSON.stringify(sheetsSite.gridRange), ...bounds));
      declarationWire = checked(provider.sheetsRangeCatalogJson(
        moon.clientProgramRowSourceDeclarationJson(relation), commandWire, ...bounds)) as string;
    } else {
      const declaration = checked(moon.clientProgramRowSourceRestoreDeclaration(
        sheetsProfile.connectorId, 'sheets', 'sheets/0.1',
        JSON.stringify({views: [{resource: 'rows', resource_kind: 'sheet_rows', fields: sheetsSite.columns}]}),
        JSON.parse(publication).catalogCid));
      declarationWire = moon.clientProgramRowSourceDeclarationJson(declaration);
    }
    const environment = declaredSourceFixtureEnvironment(base.trimEnd(), JSON.parse(declarationWire)).wire;
    const input = join(root, 'site-adoption.json');
    await writeFile(input, JSON.stringify({
      directory, profile: adoptedProfile, site, sourceConnection, environment,
      selectedConfiguration: {[publicationName]: publication},
      realization: 'row-source-acquired', principal,
      siteFile: 'site.json', resources, results: ['answer'], cancellation,
      effect: {profile: effect, publicationFile: publicationName, reviewer,
        issuer: (site as Readonly<{credentialAuthorityId: string}>).credentialAuthorityId},
      artifactDirectory: join(packageDirectory, '_build/local-runtime'),
    }), {flag: 'wx', mode: 0o600});
    const {stdout: account} = await promisify(execFile)(process.execPath, [adopter, input],
      {encoding: 'buffer', timeout: 20_000, maxBuffer: 1_048_576});
    return {directory, account};
  };
}
