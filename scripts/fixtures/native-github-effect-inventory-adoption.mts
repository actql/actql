import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {canonicalJson} from '../../adapters/host-node/local-account-config.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';

export type EffectInventoryOriginal = Readonly<{name: string; sitePath: string; effectProfilePath: string; publicationPath: string}>;
export type EffectInventoryReviewer = Readonly<{principal: string; keyId: string; reviewerId: string;
  publicKey: string; mayResolve: boolean}>;
export type EffectInventoryAdoption = Readonly<{directory: string; artifactDirectory: string;
  sites: readonly EffectInventoryOriginal[]; reviewer?: EffectInventoryReviewer;
  reviewReaders?: readonly string[]; metadataReadPrincipals?: readonly string[]; reorder?: 'original' | 'reverse'}>;
export type EffectInventoryAdopted = Readonly<{operatorHome: string; directory: string; principal: string;
  connection: string; accountPath: string; selectedFiles: readonly string[]}>;

async function adoptNativeGitHubEffectInventorySite({directory, sites, artifactDirectory, reviewer, reviewReaders,
  metadataReadPrincipals, reorder}: EffectInventoryAdoption): Promise<EffectInventoryAdopted> {
  const artifact = JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8'));
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli, 'Supply the Native adopter from the selected Local runtime');
  assert.equal(createHash('sha256').update(await readFile(cli)).digest('hex'), artifact.binarySha256,
    'The Native adopter must match the selected Local package');
  const operatorHome = join(directory, 'operator');
  const principal = 'operator', connection = 'cli';
  const directoryForHost = join(directory, 'adopted');
  if (reorder !== undefined) {
    assert.equal(sites.length, 2);
    const source = join(directoryForHost, 'source'), configPath = join(source, 'config.json');
    const config = JSON.parse(await readFile(configPath, 'utf8'));
    const effects = config.native.local.effect_http_installation;
    assert(Array.isArray(effects));
    const byProfile = new Map(effects.map(effect => [effect.profile_file, effect]));
    const ordered = reorder === 'reverse' ? [...sites].reverse() : sites;
    config.native.local.effect_http_installation = ordered.map(site => {
      const effect = byProfile.get(site.name + '-effect.json');
      assert.ok(effect);
      return effect;
    });
    await writeFile(configPath, canonicalJson(config));
    await adoptNativeLocalForTest({runtime: artifactDirectory, directory: directoryForHost,
      configurationDirectory: source, environment: {...process.env, HOME: operatorHome}});
    return {operatorHome, directory: directoryForHost, principal, connection, accountPath: join(source, 'account.json'),
      selectedFiles: config.native.local.installation_files};
  }
  const operatorConfig = join(operatorHome, '.config', 'actql');
  await mkdir(operatorConfig, {recursive: true, mode: 0o700});
  await writeFile(join(operatorConfig, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory, artifact,
    directory: directoryForHost, configuredHttps: true, cancellation: true, resultName: 'answer'});
  const originals = await Promise.all(sites.map(async input => ({input,
    site: JSON.parse(await readFile(input.sitePath, 'utf8')),
    profile: JSON.parse(await readFile(input.effectProfilePath, 'utf8')),
    publication: await readFile(input.publicationPath),
  })));
  assert.ok(originals.length > 0);
  const {credentialAuthorityId} = originals[0].site;
  assert.ok(originals.every(original => original.site.credentialAuthorityId === credentialAuthorityId));
  const permission = residentSourceFixturePermission;
  const accountPath = join(source, 'account.json');
  const account = JSON.parse(await readFile(accountPath, 'utf8'));
  const providerAccess = originals.flatMap(({input, site}) => {
    const providerConnection = `github:${new URL(site.apiOrigin).host}/${site.owner}/${site.repo}`;
    const providerConnectionScope = {any_of: [providerConnection]};
    return [{...permission(`effect-write-${input.name}`, 'issue_comments', 'effect'), outcome: 'delegate', connection: providerConnectionScope},
      {...permission(`target-read-${input.name}`, 'issues', 'read'), connection: providerConnectionScope, resource: {any_of: ['issue_comments', 'issues']}}];
  });
  const reviewerAccess = reviewer === undefined ? [] : [{
    ...permission('inventory-reviewer-run', 'run', reviewer.mayResolve ? ['read', 'resolve'] : ['read']),
    principal: {any_of: [reviewer.principal]},
  }];
  const metadataAccess = metadataReadPrincipals === undefined ? [] : [{
    ...permission('inventory-metadata-run', 'run', 'read'),
    principal: {any_of: metadataReadPrincipals},
  }];
  const accountWire = canonicalJson({...account, entries: [...account.entries,
    permission('reviewer-run', 'run', 'resolve'),
    permission('host-attestation', 'key/initial-host-attestation', 'sign'),
    permission('effect-issuer', 'credential/' + credentialAuthorityId, 'issue'),
    ...providerAccess, ...reviewerAccess, ...metadataAccess,
  ].sort((left, right) => left.entry_id.localeCompare(right.entry_id))});
  const issuerFile = 'effect-issuer.json';
  await Promise.all([
    writeFile(accountPath, accountWire, {mode: 0o600}),
    writeFile(join(source, issuerFile), canonicalJson({version: 'actql-config/0.1',
      native: {credential_issuer: {enabled: true, issuer_authority: credentialAuthorityId,
        principal, connection, max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z'}}}), {mode: 0o600}),
  ]);
  const effects = await Promise.all(originals.map(async ({input, profile, site, publication}) => {
    const {name} = input;
    const documents = {profile_file: `${name}-effect.json`, site_file: `${name}-site.json`,
      publication_file: `${name}-publication.json`, issuer_file: issuerFile};
    const siteProfilePath = join(source, documents.site_file);
    const publicationPath = join(source, documents.publication_file);
    await Promise.all([
      writeFile(siteProfilePath, canonicalJson(site)),
      writeFile(publicationPath, publication),
      writeFile(join(source, documents.profile_file), canonicalJson({...profile, siteProfilePath,
        publicationPath, accountConfigurationWire: accountWire})),
    ]);
    return documents;
  }));
  const configPath = join(source, 'config.json');
  const config = JSON.parse(await readFile(configPath, 'utf8'));
  config.native.local.effect_http_installation = effects.length === 1 ? effects[0] : effects;
  config.native.local.initial_host_signing = {principal, connection, resource: 'key/initial-host-attestation'};
  if (reviewReaders !== undefined) config.native.local.effect_review_readers = reviewReaders;
  const selectedFiles = [...new Set<string>([...config.native.local.installation_files,
    ...effects.flatMap(effect => Object.values(effect)), 'host.json'])];
  if (reviewer !== undefined) {
    const reviewerFile = 'inventory-reviewer.json';
    assert.equal(effects.length, 1);
    config.native.local.reviewer_file = reviewerFile;
    selectedFiles.push(reviewerFile);
    await writeFile(join(source, reviewerFile), canonicalJson({version: 'actql-config/0.1',
      native: {effect_reviewer: {enabled: true, principal: reviewer.principal, connection,
        key_id: reviewer.keyId, reviewer_id: reviewer.reviewerId, public_key_pem: reviewer.publicKey}}}), {mode: 0o600});
  }
  selectedFiles.sort();
  assert.equal(selectedFiles.length, effects.length === 1 ? (reviewer === undefined ? 11 : 12) : 14);
  config.native.local.installation_files = selectedFiles;
  await writeFile(configPath, canonicalJson(config));
  await adoptNativeLocalForTest({runtime: artifactDirectory, directory: directoryForHost,
    configurationDirectory: source, initializeSigning: true, environment: {...process.env, HOME: operatorHome}});
  return {operatorHome, directory: directoryForHost, principal, connection, accountPath, selectedFiles};
}

assert(process.argv[2], 'Pass the authored GitHub originals and the selected packaged Local runtime');
process.stdout.write(JSON.stringify(await adoptNativeGitHubEffectInventorySite(JSON.parse(process.argv[2]))));
