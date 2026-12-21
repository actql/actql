import {readFile, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {canonicalJson} from '../../adapters/host-node/local-account-config.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';

export async function adoptHttpsSiteForTest({directory, profile, site, environment, realization,
  sourceConnection, resources, results, resultBytes, cancellation = false, siteFile = 'installed-site.json', principal = 'operator',
  artifactDirectory = fileURLToPath(new URL('./_build/local-runtime', import.meta.resolve('@actql/local-node')))}: {
  directory: string; profile: object; site: object; environment: string; realization: string;
  sourceConnection: string; resources: readonly string[]; results: readonly string[]; resultBytes?: number; cancellation?: boolean;
  siteFile?: string;
  principal?: string;
  artifactDirectory?: string;
}) {
  const artifact = JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8'));
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory, artifact, directory, resultBytes});
  const read = async (name: string) => JSON.parse(await readFile(join(source, name), 'utf8'));
  const write = (name: string, document: object) => writeFile(join(source, name), canonicalJson(document));
  const config = await read('config.json');
  config.native.local.principal = principal;
  config.native.check_environment.evidence_bundle_cid = JSON.parse(environment).evidence_bundle_cid;
  config.native.local.source_file = 'source-installation.json';
  config.native.local.installation_files.push(config.native.local.source_file, siteFile);
  config.native.local.installation_files.sort();
  const permission = residentSourceFixturePermission;
  const account = await read('account.json');
  account.entries = [permission('publish', 'run', ['publish', 'submit']), permission('run-read', 'run', 'read'),
    ...(cancellation ? [permission('cancel', 'run', 'cancel')] : []), permission('source-write', realization, 'write'),
    ...results.map((name, index) => permission(`result-${index}-read`, `result/${name}`, 'read')),
    ...resources.map((resource, index) => ({
      ...permission(`vendor-${index}-read`, resource, 'read'), connection: {any_of: [sourceConnection]},
    }))].map(entry => ({...entry, principal: {any_of: [principal]}}))
    .toSorted((left, right) => left.entry_id.localeCompare(right.entry_id));
  const retained = await read('read-installation.json');
  retained.native.result_read.principal = principal;
  retained.native.result_read.result_names = [...results].sort();
  // Read only the effective policy bound to this committed Source Run.
  delete retained.native.result_read.data_policy_cids;
  retained.native.result_read.accepted_run_policy = true;
  await Promise.all([
    write('config.json', config), write('account.json', account),
    write('read-installation.json', retained), write(siteFile, site),
    // The provider wire can contain byte-exact values such as GCS object prefixes.
    writeFile(join(source, 'source-installation.json'), JSON.stringify({version: 'actql-config/0.1',
      native: {source: {kind: 'https_site', profile_wire: JSON.stringify(profile), site_file: siteFile}}})),
    writeFile(join(source, 'environment.json'), environment),
  ]);
  await adoptNativeLocalForTest({runtime: artifactDirectory, directory, configurationDirectory: source});
  return readFile(join(source, 'account.json'));
}

type Source = typeof import('../../adapters/host-node/installed-source.mjs');
type InstalledSource = Awaited<ReturnType<Source['loadInstalledSource']>>;

// Borrow the package's own declaration and physical runtime for Native adoption.
export async function withHttpsSiteSourceFixture<T>({profilePath, packageDirectory, principalId = 'operator',
  resolveSecret}: {profilePath: string; packageDirectory: string; principalId?: string; resolveSecret?: unknown},
  use: (source: NonNullable<InstalledSource>) => T | Promise<T>): Promise<T> {
  const {createInstalledLoaderParent} = await import('../../adapters/host-node/fixtures/installed-loader-parent.fixture.mjs');
  type Ports = Parameters<typeof createInstalledLoaderParent>[0];
  const at = (path: string) => pathToFileURL(join(packageDirectory, path));
  const runtimeUrl = at('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const [moon, preparation, servicePorts, sourceModule]: [
    Ports['moon'] & Parameters<Source['loadInstalledSource']>[1]['moon'],
    NonNullable<Ports['preparation']>, NonNullable<Ports['servicePorts']>, Source,
  ] = await Promise.all([
    import(runtimeUrl.href),
    import(at('adapters/local-node/request-preparation-adapter.mjs').href),
    import(at('adapters/host-node/installed-host-services.mjs').href),
    import(at('adapters/host-node/installed-source.mjs').href),
  ]);
  const root = dirname(profilePath);
  const baseEnvironmentWire = await readFile(at('spec/local-check-environment.json'), 'utf8');
  const parent = createInstalledLoaderParent({root, principalId, moon, preparation, servicePorts});
  try {
    parent.open();
    const source = await parent.load(sourceModule.loadInstalledSource, profilePath,
      {root, principalId, moon, runtimeUrl, baseEnvironmentWire, resolveSecret});
    if (source === undefined) throw new Error('Packed Source declaration unavailable');
    return await use(source);
  } finally { await parent.close(); }
}

// The packed consumer runs its fixture setup in the checkout process. Only
// the adopted directory and Account wire cross into the installed consumer.
if (process.argv[1] !== undefined && pathToFileURL(process.argv[1]).href === import.meta.url) {
  type Adoption = Parameters<typeof adoptHttpsSiteForTest>[0];
  const input: Adoption | (Omit<Adoption, 'environment'> & {profilePath: string; packageDirectory: string}) =
    JSON.parse(await readFile(process.argv[2]!, 'utf8'));
  if ('environment' in input) {
    process.stdout.write(await adoptHttpsSiteForTest(input));
  } else {
    const environment = await withHttpsSiteSourceFixture(input, source => source.environmentWire);
    process.stdout.write(await adoptHttpsSiteForTest({...input, environment}));
  }
}
