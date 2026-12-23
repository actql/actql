import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import type {TestContext} from 'node:test';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {notionUsersConfiguration} from '../../../../scripts/fixtures/external-rest/notion-users.fixture.mjs';
import {residentSourceFixturePermission} from '../../../../scripts/test-native-local-source-result.mjs';
import {notionUsersEnvironment} from './notion-users-environment.fixture.mjs';

export async function installedNotionFixture(t: TestContext) {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-notion-site-', label: 'Installed Notion Site'});
  const cursor = 'opaque+/= cursor';
  const provider = await openHttpsExchangeFixture(t, {routes: [{method: 'GET', pathname: '/v1/users', handle(request) {
    assert(request.authorized);
    const terminal = request.query.start_cursor !== undefined;
    assert.equal(request.query.start_cursor, terminal ? cursor : undefined);
    return {body: {object: 'list', type: 'user', user: {},
      results: terminal ? [{object: 'user', id: 'U2', type: 'bot', bot: {}}] :
        [{object: 'user', id: 'U1', type: 'person', person: {email: 'one@example.test'}}],
      has_more: !terminal, next_cursor: terminal ? null : cursor}};
  }}]});
  const connection = 'notion:workspace';
  const sourceRead = residentSourceFixturePermission('notion-users', 'users', 'read');
  const accountConfigurationWire = JSON.stringify({version: 'actql-execution-account-config/0.1', account_id: 'fixture',
    entries: [{...sourceRead, principal: {any_of: ['operator']}, connection: {any_of: [connection]}}]});
  const credentialPrivateKeyPath = join(scratch.path, 'authority.key');
  const key = generateKeyPairSync('ed25519').privateKey;
  await writeFile(credentialPrivateKeyPath, key.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600, flag: 'wx'});
  const directory = join(scratch.path, 'public-state');
  const {files} = notionUsersConfiguration({
    accountConfigurationWire, paths: {project: join(directory, 'source'),
      credentialJournal: join(scratch.path, 'credential-journal'), state: directory},
    resourceHttps: provider, keys: {credentialAuthority: {privateKeyPath: credentialPrivateKeyPath}},
    scenario: {id: 'notion-users'},
  }, {connectorId: 'workspace'});
  const profile = files['notion-source.json'];
  Object.assign(profile.limits, {maxRows: 10, maxTotalRows: 20, pageSize: 10});
  const site = files['notion-site.json'];
  const environment = await notionUsersEnvironment(new URL('.', import.meta.resolve('@actql/local-node')), 'workspace');
  return {
    root: scratch.path, profile, site, siteFile: 'notion-site.json', environment,
    state: {secret: 'notion-fixture-secret', get requests() {
      return provider.seen().map(request => ({method: request.method, path: request.path,
        notionVersion: request.headers['notion-version']}));
    }},
    passed: () => scratch.passed(),
  };
}
