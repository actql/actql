import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import type {TestContext} from 'node:test';
import {checked} from '../../../host-common/runtime-result.mjs';
import {channelListFixture} from './channel-list-read.fixture.mjs';
import {type slackListTransportFixture, userListFixture, userListReadLimits} from './user-list-read.fixture.mjs';

const local = new URL('.', import.meta.resolve('@actql/local-node'));
export const slackListResources = ['users', 'channels', 'conversations'] as const;
export type SlackListResource = typeof slackListResources[number];
const connectorId = 'workspace';
const slackResources = [...slackListResources, 'messages'] as const;
export type SlackSourceResource = typeof slackResources[number];

type Declaration = {views: {resource: string; source_ref: string}[]};
type Snapshot = {source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string};

async function sourceEnvironment() {
  const [common, views, publication, base] = await Promise.all([
    import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', local).href),
    readFile(new URL('./source-views.fixture.json', import.meta.url), 'utf8'),
    import(new URL('adapters/host-node/installed-row-source-environment.mjs', local).href),
    readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8'),
  ]);
  const declaration = checked(common.clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, 'slack', 'slack/0.1', views, undefined));
  const declared = JSON.parse(common.clientProgramRowSourceDeclarationJson(declaration)) as Declaration;
  const environment = publication.rowSourceCheckEnvironment(base.trimEnd(), declared).wire as string;
  const snapshots = (JSON.parse(environment) as {schema_snapshots: Snapshot[]}).schema_snapshots;
  const queryAliases = slackResources.map(resource => {
    const original = declared.views.find(view => view.resource === resource);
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
