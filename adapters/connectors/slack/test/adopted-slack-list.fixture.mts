import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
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
const digest = (text: string) => 'sha256:' + createHash('sha256').update(text).digest('hex');

type Declaration = {views: {resource: string; source_ref: string}[]};
type Snapshot = {source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string};

async function sourceEnvironment() {
  const [common, slack, publication, base] = await Promise.all([
    import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', local).href),
    import(new URL('_build/js/release/build/connectors/slack/host_node/host_node.js', local).href),
    import(new URL('adapters/host-node/installed-row-source-environment.mjs', local).href),
    readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8'),
  ]);
  const views = (slack.slackListDeclarations() as readonly (readonly [string, string])[])
    .map(([resource, resource_kind]) => {
      const schema_wire = checked(slack.slackListSchemaWire(resource, 4096, 1000, 16)) as string;
      return {resource, resource_kind, schema_wire, schema_cid: digest(schema_wire),
        facts_wire: checked(slack.slackListRelationFactsWire(resource)) as string};
    });
  assert.deepEqual(views.map(view => view.resource), slackListResources);
  const declaration = checked(common.clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, 'slack', 'slack/0.1', JSON.stringify({views}), undefined));
  const declared = JSON.parse(common.clientProgramRowSourceDeclarationJson(declaration)) as Declaration;
  const environment = publication.rowSourceCheckEnvironment(base.trimEnd(), declared).wire as string;
  const snapshots = (JSON.parse(environment) as {schema_snapshots: Snapshot[]}).schema_snapshots;
  const queryAliases = slackListResources.map(resource => {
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
}: {
  directory?: string;
  resources?: readonly SlackListResource[];
  limits?: Partial<Record<keyof typeof userListReadLimits, number>>;
} = {}) {
  const {environment, queryAliases} = await sourceEnvironment();
  const siteFile = 'slack-site.json';
  const credentialSecretPath = join(fixture.root, 'provider-secret');
  await writeFile(credentialSecretPath, fixture.state.secret, {mode: 0o600, flag: 'wx'});
  const {maxRows, maxTotalRows, pageSize, ...limits} = {...userListReadLimits, ...overrides};
  return {...fixture, directory, environment, siteFile,
    profile: {version: 'actql-installed-slack-list-source/0.1', connectorId, queryAliases,
      workspaceId: fixture.workspaceId, siteProfilePath: join(directory, 'source', siteFile),
      accountConfigurationWire: JSON.stringify({version: 'actql-execution-account-config/0.1',
        account_id: 'installed', entries: [{entry_id: 'regular-lists', outcome: 'allow',
          principal: {any_of: ['operator']}, connection: {any_of: ['slack:workspace']},
          resource: {any_of: resources.toSorted()}, operation: {any_of: ['read']}, exclusions: []}]}),
      limits: {...limits, maxRows: maxTotalRows,
        perPage: Math.min(maxRows, pageSize), maxRequests: limits.maxPages + 1, maxRequestBytes: 2,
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
