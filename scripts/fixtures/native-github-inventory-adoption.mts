import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {canonicalJson} from '../../adapters/host-node/local-account-config.mjs';
import {writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {adoptHttpsSiteForTest, withHttpsSiteSourceFixture} from './native-https-site-adoption.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';

export type GitHubInventoryAdoption = Readonly<{
  directory: string;
  packageDirectory: string;
  sourcePath: string;
  effectPath: string;
  sitePath: string;
  publicationPath: string;
}>;

type InstalledSite = Readonly<{apiOrigin: string; owner: string; repo: string}> &
  Readonly<Record<string, unknown>>;

// Both installations use the normal finite Operator setup and Native adopter.
async function adoptGitHubInventory({directory, packageDirectory, sourcePath, effectPath, sitePath,
  publicationPath}: GitHubInventoryAdoption) {
  const artifactDirectory = join(packageDirectory, '_build/local-runtime');
  const artifact = JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8'));
  const principal = 'operator';
  const connection = 'cli';
  const repository = JSON.parse(await readFile(sitePath, 'utf8')) as InstalledSite;
  const profile = JSON.parse(await readFile(sourcePath, 'utf8')) as object;
  const resolveSecret = () => {throw new Error('NoProviderCredentialAllowed');};
  const sourceEnvironment = await withHttpsSiteSourceFixture(
    {profilePath: sourcePath, packageDirectory, principalId: principal, resolveSecret},
    source => source.environmentWire);
  const sourceDirectory = join(directory, 'adopted-source');
  const sourceAccount = await adoptHttpsSiteForTest({
    directory: sourceDirectory, artifactDirectory, profile, site: repository,
    environment: sourceEnvironment, realization: 'row-source-acquired',
    sourceConnection: `github:${new URL(repository.apiOrigin).host}/${repository.owner}/${repository.repo}`,
    resources: ['issues'], results: ['issues'], principal, siteFile: 'site.json',
  });

  const effectDirectory = join(directory, 'adopted-effect');
  const effectCredentials = join(directory, 'effect-credential-journal');
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory, artifact, directory: effectDirectory});
  const configFile = join(source, 'config.json');
  const config = JSON.parse(await readFile(configFile, 'utf8'));
  const effectAccount = await readFile(join(source, 'account.json'), 'utf8');
  const declarations = {profile_file: 'github-effect.json', site_file: 'github-site.json',
    publication_file: 'github-publication.json'};
  config.native.local.effect_http_installation = declarations;
  config.native.local.installation_files = [
    ...config.native.local.installation_files, ...Object.values(declarations),
  ].sort();
  const effect = JSON.parse(await readFile(effectPath, 'utf8'));
  const publication = await readFile(publicationPath);
  await Promise.all([
    writeFile(configFile, canonicalJson(config)),
    writeFile(join(source, declarations.profile_file), canonicalJson({...effect,
      siteProfilePath: join(source, declarations.site_file),
      publicationPath: join(source, declarations.publication_file),
      accountConfigurationWire: effectAccount,
    })),
    writeFile(join(source, declarations.site_file), canonicalJson({...repository, journalRoot: effectCredentials})),
    writeFile(join(source, declarations.publication_file), publication),
  ]);
  await adoptNativeLocalForTest({runtime: artifactDirectory, directory: effectDirectory, configurationDirectory: source});
  return {principal, connection, sourceDirectory, effectDirectory, effectCredentials,
    sourceAccount: sourceAccount.toString('utf8'), effectAccount};
}

export type AdoptedGitHubInventory = Awaited<ReturnType<typeof adoptGitHubInventory>>;

const input = JSON.parse(process.argv[2]!) as GitHubInventoryAdoption;
process.stdout.write(JSON.stringify(await adoptGitHubInventory(input)));
