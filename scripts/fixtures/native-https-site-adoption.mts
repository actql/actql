import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {canonicalJson} from '../../adapters/host-node/local-account-config.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';

type SiteSelection = Readonly<{
  profile: object; site: object; sourceConnection: string; siteFile: string; resources: readonly string[];
}>;

export async function adoptHttpsSiteForTest({directory, profile, site, environment, realization,
  sourceConnection, resources, results, resultBytes, cancellation = false, additionalSources = [],
  siteFile = 'installed-site.json', principal = 'operator', sourceInOperatorConfig = false, prepareOperator,
  selectedConfiguration = {},
  artifactDirectory = fileURLToPath(new URL('./_build/local-runtime', import.meta.resolve('@actql/local-node')))}: {
  directory: string; profile: object; site: object; environment: string; realization: string;
  sourceConnection: string; resources: readonly string[]; results: readonly string[]; resultBytes?: number; cancellation?: boolean;
  siteFile?: string; additionalSources?: readonly SiteSelection[]; sourceInOperatorConfig?: boolean;
  principal?: string; prepareOperator?: (configurationDirectory: string) => Promise<void>;
  selectedConfiguration?: Readonly<Record<string, string>>;
  artifactDirectory?: string;
}) {
  const artifact = JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8'));
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory, artifact, directory, resultBytes});
  const read = async (name: string) => JSON.parse(await readFile(join(source, name), 'utf8'));
  const write = (name: string, document: object) => writeFile(join(source, name), canonicalJson(document));
  const configFile = 'config.json';
  const sourceFile = sourceInOperatorConfig ? configFile : 'source-installation.json';
  const config = await read(configFile);
  config.native.local.principal = principal;
  config.native.check_environment.evidence_bundle_cid = JSON.parse(environment).evidence_bundle_cid;
  config.native.local.source_file = sourceFile;
  const sites: readonly SiteSelection[] = [{profile, site, sourceConnection, siteFile, resources}, ...additionalSources];
  const siteDocuments = new Map<string, string>();
  const sourceReads = new Map<string, Readonly<{resource: string; connection: string}>>();
  for (const item of sites) {
    const document = canonicalJson(item.site);
    const prior = siteDocuments.get(item.siteFile);
    assert(prior === undefined || prior === document, 'Conflicting documents for one adopted Site file');
    siteDocuments.set(item.siteFile, document);
    for (const resource of item.resources) {
      const connection = item.sourceConnection;
      sourceReads.set(JSON.stringify([connection, resource]), {resource, connection});
    }
  }
  config.native.local.installation_files.push(...siteDocuments.keys());
  if (sourceFile !== configFile) config.native.local.installation_files.push(sourceFile);
  for (const [name, body] of Object.entries(selectedConfiguration)) {
    assert(/^[A-Za-z0-9][A-Za-z0-9_.-]*$/u.test(name) &&
      !config.native.local.installation_files.includes(name), 'Conflicting adopted fixture file');
    await writeFile(join(source, name), body, {flag: 'wx', mode: 0o600});
    config.native.local.installation_files.push(name);
  }
  config.native.local.installation_files.sort();
  const permission = residentSourceFixturePermission;
  const account = await read('account.json');
  account.entries = [permission('publish', 'run', ['publish', 'submit']), permission('run-read', 'run', 'read'),
    ...(cancellation ? [permission('cancel', 'run', 'cancel')] : []), permission('source-write', realization, 'write'),
    ...results.map((name, index) => permission(`result-${index}-read`, `result/${name}`, 'read')),
    ...Array.from(sourceReads.values(), ({resource, connection}, index) => ({
      ...permission(`vendor-${index}-read`, resource, 'read'), connection: {any_of: [connection]},
    }))].map(entry => ({...entry, principal: {any_of: [principal]}}))
    .toSorted((left, right) => left.entry_id.localeCompare(right.entry_id));
  const retained = await read('read-installation.json');
  retained.native.result_read.principal = principal;
  retained.native.result_read.result_names = [...results].sort();
  // Read only the effective policy bound to this committed Source Run.
  delete retained.native.result_read.data_policy_cids;
  retained.native.result_read.accepted_run_policy = true;
  // The provider wire can contain byte-exact values such as GCS object prefixes.
  const selected = sites.map(item => ({profile_wire: JSON.stringify(item.profile), site_file: item.siteFile}));
  const selection = {kind: 'https_site', ...(selected.length === 1 ? selected[0] : {sites: selected})};
  if (sourceFile === configFile) config.native.source = selection;
  else await writeFile(join(source, sourceFile),
    JSON.stringify({version: 'actql-config/0.1', native: {source: selection}}));
  await Promise.all([
    write(configFile, config), write('account.json', account),
    write('read-installation.json', retained),
    ...Array.from(siteDocuments, ([name, document]) => writeFile(join(source, name), document)),
    writeFile(join(source, 'environment.json'), environment),
  ]);
  await prepareOperator?.(source);
  await adoptNativeLocalForTest({runtime: artifactDirectory, directory, configurationDirectory: source});
  return readFile(join(source, 'account.json'));
}

type Source = typeof import('../../adapters/host-node/installed-source.mjs');
type InstalledSource = Awaited<ReturnType<Source['loadInstalledSource']>>;

type SiteFixture = Readonly<{
  profilePath: string; packageDirectory: string; principalId?: string; resolveSecret?: unknown;
}>;
type AdoptedSiteSource = Exclude<Parameters<Source['loadInstalledSource']>[0], string | undefined>;
type AdoptedSiteInput = Omit<AdoptedSiteSource, 'current'>;

export function withHttpsSiteSourceFixture<T>(input: SiteFixture & {adoptedSource?: AdoptedSiteInput},
  use: (source: NonNullable<InstalledSource>) => T | Promise<T>): Promise<T> {
  return withHttpsSiteFixture(input, parent => parent.source(input.adoptedSource ?? input.profilePath), use);
}

export function withHttpsSiteSourceInventoryFixture<T>(input: SiteFixture,
  additionalPaths: readonly string[],
  use: (source: NonNullable<Awaited<ReturnType<Source['loadInstalledSources']>>>) => T | Promise<T>): Promise<T> {
  return withHttpsSiteFixture(input, parent => parent.sources(additionalPaths), use);
}

// Borrow the package's own declaration and physical runtime for Native adoption.
async function withHttpsSiteFixture<Loaded, T>({profilePath, packageDirectory, principalId = 'operator',
  resolveSecret}: SiteFixture, load: (parent: {
  source(selection: string | AdoptedSiteInput): Promise<InstalledSource>;
  sources(additionalPaths: readonly string[]): ReturnType<Source['loadInstalledSources']>;
}) => Promise<Loaded | undefined>, use: (source: Loaded) => T | Promise<T>): Promise<T> {
  const {createInstalledLoaderParent} = await import('../../adapters/host-node/fixtures/installed-loader-parent-with-ports.fixture.mjs');
  type Ports = Parameters<typeof createInstalledLoaderParent>[0];
  const at = (path: string) => pathToFileURL(join(packageDirectory, path));
  const runtimeUrl = at('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const [moon, preparationAdapter, servicePorts, sourceModule, resourceRuntime]: [
    Ports['moon'] & Parameters<Source['loadInstalledSource']>[1]['moon'],
    NonNullable<Ports['preparation']>, NonNullable<Ports['servicePorts']>, Source,
    {default: NonNullable<Parameters<Ports['preparation']['openHostInitializationPreparation']>[5]>},
  ] = await Promise.all([
    import(runtimeUrl.href),
    import('../../adapters/local-node/request-preparation-adapter.mjs'),
    import(at('adapters/host-node/installed-host-services.mjs').href),
    import(at('adapters/host-node/installed-source.mjs').href),
    import(at('adapters/host-node/ordinary-node-resource-runtime.cjs').href),
  ]);
  // The fixture orchestrates preparation from the checkout. Admission and
  // cleanup use the same physical Resource instance as the packaged MoonBit.
  const preparation: Ports['preparation'] = {
    openHostInitializationPreparation(state, runtime, input, current, childrenPending) {
      return preparationAdapter.openHostInitializationPreparation(
        state, runtime, input, current, childrenPending, resourceRuntime.default);
    },
    closeHostInitializationPreparation: preparationAdapter.closeHostInitializationPreparation,
  };
  const root = dirname(profilePath);
  const baseEnvironmentWire = (await readFile(at('spec/local-check-environment.json'), 'utf8')).trimEnd();
  let current = true;
  const assertCurrent = () => {if (!current) throw new Error('ClosedSourceDeclarationFixture');};
  const parent = createInstalledLoaderParent({root, principalId, moon, preparation, servicePorts, assertCurrent});
  try {
    parent.open();
    const options = {root, principalId, moon, runtimeUrl, baseEnvironmentWire, resolveSecret};
    const source = await load({
      source(selection) {
        return parent.load(sourceModule.loadInstalledSource,
          typeof selection === 'string' ? selection : {...selection, current: assertCurrent}, options);
      },
      sources(additionalPaths) {
        return parent.load(sourceModule.loadInstalledSources, [profilePath, ...additionalPaths], options);
      },
    });
    if (source === undefined) throw new Error('Packed Source declaration unavailable');
    return await use(source);
  } finally { await parent.close(); current = false; }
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
