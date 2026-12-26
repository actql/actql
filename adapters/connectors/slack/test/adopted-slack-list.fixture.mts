import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import type {TestContext} from 'node:test';
import {declaredSourceFixtureEnvironment} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {channelListFixture} from './channel-list-read.fixture.mjs';
import {type slackListTransportFixture, userListFixture, userListReadLimits} from './user-list-read.fixture.mjs';
import declaration from './slack-read-declaration.fixture.json' with {type: 'json'};

export const slackListResources = ['users', 'channels', 'conversations'] as const;
export type SlackListResource = typeof slackListResources[number];
const connectorId = 'workspace';
const slackResources = [...slackListResources, 'messages'] as const;
export type SlackSourceResource = typeof slackResources[number];

type Snapshot = {source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string};

async function sourceEnvironment() {
  const base = await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8');
  const environment = declaredSourceFixtureEnvironment(base.trimEnd(), declaration).wire;
  const snapshots = (JSON.parse(environment) as {schema_snapshots: Snapshot[]}).schema_snapshots;
  const queryAliases = slackResources.map(resource => {
    const original = declaration.views.find(view => view.resource === resource);
    assert(original);
    const view = snapshots.find(snapshot => snapshot.source_ref === original.source_ref);
    assert(view);
    return {name: `slack.${resource}`, sourceRef: view.source_ref,
      sourceViewContractCid: view.source_view_contract_cid, schemaContractCid: view.carrier_schema_contract_cid};
  });
  return {environment, queryAliases};
}

type Transport = Awaited<ReturnType<typeof slackListTransportFixture>>;
export async function slackListAdoption(fixture: Transport, {
  directory = join(fixture.root, 'public-state'),
  resources = slackListResources,
  limits: overrides = {},
  maxRequests,
}: {
  directory?: string;
  resources?: readonly SlackSourceResource[];
  maxRequests?: number;
  limits?: Partial<Record<keyof typeof userListReadLimits, number>>;
} = {}) {
  const {environment, queryAliases} = await sourceEnvironment();
  const siteFile = 'slack-site.json';
  const credentialSecretPath = join(fixture.root, 'provider-secret');
  await writeFile(credentialSecretPath, fixture.state.secret, {mode: 0o600, flag: 'wx'});
  const {maxRows, maxTotalRows, pageSize, maxPages, ...limits} = {...userListReadLimits, ...overrides};
  return {...fixture, directory, environment, siteFile,
    profile: {version: 'actql-installed-slack-source/0.1', connectorId, queryAliases,
      workspaceId: fixture.workspaceId, siteProfilePath: join(directory, 'source', siteFile),
      accountConfigurationWire: JSON.stringify({version: 'actql-execution-account-config/0.1',
        account_id: 'installed', entries: [{entry_id: 'regular-lists', outcome: 'allow',
          principal: {any_of: ['operator']}, connection: {any_of: ['slack:workspace']},
          resource: {any_of: resources.toSorted()}, operation: {any_of: ['read']}, exclusions: []}]}),
      limits: {...limits, maxPages, maxRows: maxTotalRows,
        perPage: Math.min(maxRows, pageSize), maxRequests: maxRequests ?? maxPages + 1, maxRequestBytes: 2,
        maxDeclarationBytes: 4096, maxDeclarationNodes: 1000, maxSecretBytes: 128, maxCaBytes: 16384}},
    site: {version: 'actql-installed-slack-site/0.1', apiOrigin: fixture.scope.resourceOrigin,
      credentialAuthorityId: 'installed-slack', credentialKeyId: 'key', credentialSecretPath,
      credentialPrivateKeyPath: join(fixture.root, 'credential-authority.key'), environment: 'test',
      journalRoot: join(fixture.root, 'credential-journal'), namespaceId: 'installed-slack',
      siteGeneration: 1, siteKey: 'installed-slack', caPath: join(fixture.root, 'server.crt')}};
}

export async function slackListAdoptionFixture(t: TestContext, resource: SlackListResource,
  options: Omit<NonNullable<Parameters<typeof slackListAdoption>[1]>, 'resources'> = {}) {
  const fixture = await (resource === 'users' ? userListFixture(t) : channelListFixture(t));
  return slackListAdoption(fixture, {...options, resources: [resource]});
}
