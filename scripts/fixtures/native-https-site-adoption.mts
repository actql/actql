import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {canonicalJson} from './configuration-wire.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';

type SiteSelection = Readonly<{
  profile: object; site: object; sourceConnection: string; siteFile: string; resources: readonly string[];
}>;
type EffectSelection = Readonly<{
  profile: Readonly<{accountConfigurationWire: string}>;
  publicationFile: string;
  issuer: string;
  reviewer?: Readonly<{principal: string; id: string; keyId: string; publicKey: string}>;
}>;

export async function adoptHttpsSiteForTest({directory, profile, site, environment, realization,
  sourceConnection, resources, results, resultBytes, storeObjects, cancellation = false, additionalSources = [],
  siteFile = 'installed-site.json', principal = 'operator', sourceInOperatorConfig = false, prepareOperator, requestMemory,
  initializeSigning = false, selectedConfiguration = {}, effect, adoptionEnvironment, configuredHttps,
  artifactDirectory = fileURLToPath(new URL('./_build/local-runtime', import.meta.resolve('@actql/local-node')))}: {
  directory: string; profile: object; site: object; environment: string; realization: string;
  sourceConnection: string; resources: readonly string[]; results: readonly string[]; resultBytes?: number;
  storeObjects?: number; cancellation?: boolean;
  siteFile?: string; additionalSources?: readonly SiteSelection[]; sourceInOperatorConfig?: boolean;
  requestMemory?: import('../test-native-local-source-result.mjs').FixtureRequestMemory;
  principal?: string; prepareOperator?: (configurationDirectory: string) => Promise<void>;
  initializeSigning?: boolean;
  selectedConfiguration?: Readonly<Record<string, string>>;
  effect?: EffectSelection;
  artifactDirectory?: string; adoptionEnvironment?: NodeJS.ProcessEnv; configuredHttps?: boolean;
}) {
  const artifact = JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8'));
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory, artifact, directory, resultBytes, storeObjects, requestMemory,
    configuredHttps: effect === undefined ? configuredHttps : true});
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
  if (effect !== undefined) {
    const {reviewer, issuer, publicationFile} = effect;
    assert(Object.hasOwn(selectedConfiguration, publicationFile), 'Select the original Effect publication');
    const authored = JSON.parse(effect.profile.accountConfigurationWire);
    account.account_id = authored.account_id;
    config.native.local.account_id = authored.account_id;
    const connection = 'cli', attestation = 'key/initial-host-attestation';
    const scope = (entry: ReturnType<typeof permission>, subject = principal) =>
      ({...entry, principal: {any_of: [subject]}});
    account.entries = [...account.entries, ...authored.entries,
      scope(permission('effect-owner-resolve', 'run', 'resolve')),
      ...(reviewer === undefined ? [] : [
        scope(permission('effect-peer-resolve', 'run', ['read', 'resolve']), reviewer.principal),
      ]),
      scope(permission('effect-host-attestation', attestation, 'sign')),
      scope(permission('effect-credential-issuer', 'credential/' + issuer, 'issue')),
    ].toSorted((left, right) => left.entry_id.localeCompare(right.entry_id));
    const files = {profile_file: 'effect-profile.json', site_file: siteFile,
      publication_file: publicationFile, issuer_file: 'effect-issuer.json'};
    const reviewerFile = 'effect-reviewer.json';
    Object.assign(config.native.local, {effect_http_installation: files,
      effect_review_readers: [reviewer?.principal ?? principal],
      initial_host_signing: {principal, connection, resource: attestation}});
    config.native.local.installation_files.push(files.profile_file, files.issuer_file, 'host.json');
    if (reviewer !== undefined) {
      config.native.local.reviewer_file = reviewerFile;
      config.native.local.installation_files.push(reviewerFile);
    }
    const native = (members: object) => ({version: 'actql-config/0.1', native: members});
    await Promise.all([
      write(files.profile_file, {...effect.profile, siteProfilePath: join(source, siteFile),
        publicationPath: join(source, publicationFile), accountConfigurationWire: canonicalJson(account)}),
      write(files.issuer_file, native({credential_issuer: {enabled: true, issuer_authority: issuer,
        principal, connection, max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z'}})),
      ...(reviewer === undefined ? [] : [
        write(reviewerFile, native({effect_reviewer: {enabled: true, principal: reviewer.principal,
          connection, key_id: reviewer.keyId, reviewer_id: reviewer.id, public_key_pem: reviewer.publicKey}})),
      ]),
    ]);
  }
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
  await adoptNativeLocalForTest({runtime: artifactDirectory, directory, configurationDirectory: source,
    environment: adoptionEnvironment, initializeSigning: initializeSigning || effect !== undefined});
  return readFile(join(source, 'account.json'));
}

// Keep adoption in a checkout subprocess when the test runs from a packed
// consumer. The consumer's explicit fixture environment crosses the boundary.
if (process.argv[1] !== undefined && pathToFileURL(process.argv[1]).href === import.meta.url) {
  type Adoption = Parameters<typeof adoptHttpsSiteForTest>[0];
  const input: Adoption = JSON.parse(await readFile(process.argv[2]!, 'utf8'));
  assert.equal(typeof input.environment, 'string', 'Select the retained Source environment before adoption');
  process.stdout.write(await adoptHttpsSiteForTest(input));
}
