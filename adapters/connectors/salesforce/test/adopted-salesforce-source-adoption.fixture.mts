import {copyFile, readFile, writeFile} from 'node:fs/promises';
import {basename, join} from 'node:path';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';

// Keep the installed Salesforce page, result and credential limits. Describe
// has one request and the same adopted resource as the following query.
const salesforceReadLimits = Object.freeze({
  maxResponseBytes: 4_000_000, maxTotalResponseBytes: 48_000_000,
  maxNodes: 400_000, maxDepth: 32, maxRows: 100, maxPages: 10, maxRequests: 11,
  perPage: 2000, maxCursorBytes: 2048, maxIdentityBytes: 4_000_000, maxTargetBytes: 24_000_000,
  maxValueNodes: 400_000, maxValueTextBytes: 4_000_000,
  maxRowsWireBytes: 4_000_000, maxRowsWireNodes: 400_000, maxRowsWireDepth: 32,
  maxDeclarationBytes: 4_000_000, maxDeclarationNodes: 400_000,
  maxSecretBytes: 65_536,
});

export const salesforceReadProfile = Object.freeze({limits: salesforceReadLimits, metadataResources: Object.freeze({})});

export async function adoptSalesforceReadSiteForTest(
  input: Parameters<typeof adoptHttpsSiteForTest>[0],
) {
  const configRoot = join(input.directory, 'source');
  const files = new Map<string, string>();
  const selected = (profile: object, siteFile: string) => {
    const original = (profile as {publicationPath: string}).publicationPath;
    const name = basename(original);
    files.set(name, original);
    return {...profile,
      siteProfilePath: join(configRoot, siteFile),
      publicationPath: join(configRoot, name)};
  };
  const siteFile = input.siteFile ?? 'installed-site.json';
  return adoptHttpsSiteForTest({...input, siteFile, sourceInOperatorConfig: input.sourceInOperatorConfig ?? true,
    profile: selected(input.profile, siteFile),
    additionalSources: input.additionalSources?.map(item => ({...item, profile: selected(item.profile, item.siteFile)})),
    async prepareOperator(source) {
      await input.prepareOperator?.(source);
      const configurationPath = join(source, 'config.json');
      const configuration = JSON.parse(await readFile(configurationPath, 'utf8'));
      for (const [name, original] of files) {
        const destination = join(source, name);
        if (destination !== original) await copyFile(original, destination);
        if (!configuration.native.local.installation_files.includes(name)) {
          configuration.native.local.installation_files.push(name);
        }
      }
      configuration.native.local.installation_files.sort();
      await writeFile(configurationPath, canonicalJson(configuration));
    },
  });
}
