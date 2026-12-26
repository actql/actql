import {generateKeyPairSync} from 'node:crypto';
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {canonicalJson} from '../../../scripts/fixtures/configuration-wire.mjs';

// An unselected row Source must stay inert in a managed Source inventory.
export async function unusedNotionFixture(directory: string, name = 'unused-notion') {
  const siteProfilePath = join(directory, name + '-site.json');
  const privateKeyPath = join(directory, name + '-credential.pem');
  await writeFile(privateKeyPath, generateKeyPairSync('ed25519').privateKey.export({
    type: 'pkcs8', format: 'pem',
  }), {mode: 0o600});
  await writeFile(siteProfilePath, JSON.stringify({version: 'actql-installed-notion-site/0.1',
    apiOrigin: 'https://unused-notion.invalid',
    credentialAuthorityId: name, credentialKeyId: 'fixture-key', credentialPrivateKeyPath: privateKeyPath,
    environment: 'test', journalRoot: join(directory, name + '-journal'),
    namespaceId: name, siteGeneration: 1, siteKey: name}));
  const path = join(directory, name + '.json');
  await writeFile(path, JSON.stringify({
    version: 'actql-installed-notion-source/0.1', connectorId: name,
    siteProfilePath, accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1',
      account_id: name, entries: [{entry_id: 'read', outcome: 'allow', principal: {all: true},
        connection: {all: true}, resource: {all: true}, operation: {any_of: ['read']}, exclusions: []}]}),
    limits: {maxResponseBytes: 8192, maxTotalResponseBytes: 24576,
      maxNodes: 512, maxDepth: 16, maxRows: 20, maxPages: 4, maxRequests: 4,
      perPage: 10, maxCursorBytes: 128, maxIdentityBytes: 128, maxTargetBytes: 1024,
      maxValueNodes: 100, maxValueTextBytes: 4096, maxRowsWireBytes: 8192,
      maxRowsWireNodes: 200, maxRowsWireDepth: 8, maxDeclarationBytes: 4096,
      maxDeclarationNodes: 1000, maxSecretBytes: 128, maxCaBytes: 16384},
  }));
  return path;
}
