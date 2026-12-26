import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, readFile, rename, rm, writeFile} from 'node:fs/promises';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import * as commonMoon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {publishSource} from '@actql/local-node';
import {open} from '../../../../packages/node/index.mjs';
import {getSubmissionOutcome} from '../../../../packages/sdk/index.mjs';
import {scaffoldProject} from '../../../../packages/native-cli/lib/project-scaffold.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';
import {salesforceReadProfile} from './adopted-salesforce-source-adoption.fixture.mjs';
import {openSalesforceEffectSiteFixture} from './salesforce-effect-site.fixture.mjs';

const source = 'SELECT Id, Name, External_Key__c FROM crm.records ORDER BY Id';
type SeedRecord = {Id: string; Name: string; External_Key__c: string};
type InitializationRefusal = Error & {code?: string; cause?: {code?: string};
  cleanupHandle?: {retry(): Promise<{pending: boolean}>}};
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const seedText = (records: readonly SeedRecord[]) => JSON.stringify({'crm-main': {Test_Record__c: records}});
const seedCid = (body: string) => `sha256:${createHash('sha256').update(body).digest('hex')}`;

function seedStatus(stateDir: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = new DatabaseSync(join(stateDir, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const [record, extra] = journal.prepare('SELECT revision, body FROM actql_records WHERE namespace = ?')
      .all('client_mock_seed_revisions');
    assert.equal(extra, undefined);
    assert(record?.body instanceof Uint8Array);
    const runtime = commonMoon as typeof commonMoon & {clientProgramMockSeedRevisionStatus(body: Uint8Array): unknown};
    const status = checked(runtime.clientProgramMockSeedRevisionStatus(record.body));
    assert.equal(typeof status, 'string');
    return {revision: record.revision, status: JSON.parse(status as string)};
  } finally {journal.close();}
}

test('public Node Mock reads a published Salesforce Catalog and reopens the seed-backed Result offline', async t => {
  const provider = await openSalesforceEffectSiteFixture(t, {});
  const originalDirectory = process.cwd();
  const root = await mkdtemp(join(tmpdir(), 'actql-salesforce-mock-project-'));
  const publish = async (connectorId: string) => {
    const sourceProfilePath = join(root, connectorId + '.json');
    const publicationPath = join(root, connectorId + '-publication.json');
    const accountConfigurationWire = JSON.stringify({
      version: 'actql-execution-account-config/0.1',
      account_id: 'mock-source-publication',
      entries: [{entry_id: 'read-catalog', outcome: 'allow', exclusions: [],
        principal: {any_of: [userInfo().username]}, connection: {any_of: [`salesforce:${provider.orgId}`]},
        resource: {any_of: ['Test_Record__c']}, operation: {any_of: ['read']}}],
    });
    await writeFile(sourceProfilePath, JSON.stringify({
      version: 'actql-installed-salesforce-source/0.1', ...salesforceReadProfile, connectorId,
      siteProfilePath: provider.profilePath, publicationPath, resources: ['Test_Record__c'],
      accountConfigurationWire,
    }));
    await publishSource({directory: join(root, 'publication-state'), sourceProfilePath,
      resolveSourceSecret: async () => 'test-only-secret'});
    return JSON.parse(await readFile(publicationPath, 'utf8')) as Record<string, unknown>;
  };
  const project = join(root, 'project');
  const stateDir = join(project, '.actql');
  const seedFile = join(project, 'seed.json');
  const publicationFile = join(project, 'published.json');
  const configFile = join(project, 'actql.config.json');
  const connectorsFile = join(project, 'connectors.json');
  const initial = [{Id: 'a00000000000002', Name: 'From the Mock seed', External_Key__c: 'mock-original'}];
  let client: Awaited<ReturnType<typeof open>> | undefined;
  try {
    const generation = await publish('crm-main');
    const secondGeneration = await publish('crm-secondary');
    const providerRequests = provider.seen.length;
    assert.equal(await provider.close(), undefined);
    scaffoldProject(project);
    const projectConfig = {version: 'actql-config/0.1', connectors: './connectors.json',
      model_tasks: './model-tasks.json', state_dir: './.actql'};
    const plainConfig = JSON.stringify(projectConfig);
    const plainConnectors = JSON.stringify({version: 'actql-connectors/0.1', connections: {}});
    const mockConfig = JSON.stringify({...projectConfig, profile: 'mock', mock: {data: './seed.json'}});
    const mockConnection = {connector: 'salesforce', publicationPath: './published.json',
      resources: ['Test_Record__c'], query_aliases: [{name: 'crm.records', resource: 'Test_Record__c'}]};
    const mockConnectors = JSON.stringify({version: 'actql-connectors/0.1', connections: {'crm-main': mockConnection}});
    await writeFile(configFile, mockConfig);
    await writeFile(connectorsFile, mockConnectors);
    await writeFile(publicationFile, JSON.stringify(generation));
    await writeFile(seedFile, seedText(initial), {mode: 0o444});
    process.chdir(project);
    client = await open({stateDir, profile: 'mock'});
    const check = await client.check(source, {kind: 'text', scope: 'bound_input', format: 'aql-text'});
    assert(check.outcome === 'completed', JSON.stringify(check));
    assert.equal(check.report.verdict, 'verified');
    const first = await client.startSource(source, {format: 'aql-text', requestId: 'initial-seed'});
    const firstState = await first.wait({signal: AbortSignal.timeout(10000)});
    assert.equal(firstState.status, 'succeeded', JSON.stringify(firstState));
    assert.deepEqual(await first.result('main').all(), initial);
    const submission = getSubmissionOutcome(first);
    assert(submission?.kind === 'ready');
    await client.close();
    client = undefined;
    assert.equal(await readFile(seedFile, 'utf8'), seedText(initial));
    const saved = seedStatus(stateDir);
    assert.deepEqual(saved, {revision: 0, status: {digest: seedCid(seedText(initial)), has_writes: false}});

    await writeFile(configFile, plainConfig);
    await writeFile(connectorsFile, plainConnectors);
    client = await open({stateDir: join(project, '.actql-standard')});
    await assert.rejects(client.lookupSubmission(submission.submissionRef), {code: 'ClientConnectionDenied'});
    const standard = await client.startSource('SELECT 9 AS healthy', {format: 'aql-text', requestId: 'initial-seed'});
    assert.equal((await standard.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
    assert.deepEqual(await standard.result('main').all(), [{healthy: 9}]);
    const standardSubmission = getSubmissionOutcome(standard);
    assert(standardSubmission?.kind === 'ready');
    await client.close();
    client = undefined;
    assert.deepEqual(seedStatus(stateDir), saved);
    await writeFile(configFile, mockConfig);
    await writeFile(connectorsFile, mockConnectors);

    const changed = [{Id: 'a00000000000003', Name: 'Next seed revision', External_Key__c: 'mock-next'}];
    await writeFile(join(project, 'next-seed.json'), seedText(changed), {mode: 0o444});
    await rename(join(project, 'next-seed.json'), seedFile);
    client = await open({stateDir, profile: 'mock'});
    await assert.rejects(client.lookupSubmission(standardSubmission.submissionRef), {code: 'ClientConnectionDenied'});
    const replay = await client.startSource(source, {format: 'aql-text', requestId: 'initial-seed'});
    assert.deepEqual(replay.ref, first.ref);
    assert.deepEqual(await replay.result('main').all(), initial);
    const second = await client.startSource(source, {format: 'aql-text', requestId: 'next-seed'});
    const secondState = await second.wait({signal: AbortSignal.timeout(10000)});
    assert.equal(secondState.status, 'succeeded', JSON.stringify(secondState));
    assert.deepEqual(await second.result('main').all(), changed);
    assert.equal(await readFile(seedFile, 'utf8'), seedText(changed));
    await client.close();
    client = undefined;
    const updated = seedStatus(stateDir);
    assert.deepEqual(updated, {revision: 1, status: {digest: seedCid(seedText(changed)), has_writes: false}});
    await writeFile(join(project, 'published-secondary.json'), JSON.stringify(secondGeneration));
    for (const [name, connections] of [
      ['unknown field', {'crm-main': {...mockConnection, unexpected: true}}],
      ['unpublished alias target', {'crm-main': {...mockConnection,
        query_aliases: [{name: 'crm.records', resource: 'Unpublished__c'}]}}],
      ['duplicate alias across publications', {'crm-main': mockConnection,
        'crm-secondary': {...mockConnection, publicationPath: './published-secondary.json'}}],
    ] as const) await t.test(`refuses a Salesforce Mock catalog (${name})`, async () => {
      await writeFile(connectorsFile, JSON.stringify({version: 'actql-connectors/0.1', connections}));
      let cleanup: InitializationRefusal['cleanupHandle'];
      await assert.rejects(async () => {
        client = await open({stateDir, profile: 'mock'});
      }, (error: InitializationRefusal) => {
        cleanup = error.cleanupHandle;
        assert.equal(error.cause?.code ?? error.code, 'InvalidInstalledMockCatalog');
        return true;
      });
      if (cleanup !== undefined) assert.equal((await cleanup.retry()).pending, false);
      assert.deepEqual(seedStatus(stateDir), updated);
    });
    await writeFile(connectorsFile, mockConnectors);
    await writeFile(publicationFile, JSON.stringify({...generation, observation_cid: cid('0')}));
    let cleanup: InitializationRefusal['cleanupHandle'];
    await assert.rejects(async () => {client = await open({stateDir, profile: 'mock'});}, (error: InitializationRefusal) => {
      assert.equal(error.code, 'InstalledSourcePreparationCleanupPending');
      assert.equal(error.cause?.code, 'ForeignSalesforceNamedEvidence');
      cleanup = error.cleanupHandle;
      return true;
    });
    assert.equal((await cleanup?.retry())?.pending, false);
    assert.deepEqual(seedStatus(stateDir), updated);
    assert.equal(provider.seen.length, providerRequests);
  } catch (error) {
    try {await client?.close();}
    catch (cleanup) {throw new AggregateError([error, cleanup], 'Mock project and cleanup failed');}
    throw error;
  } finally {
    process.chdir(originalDirectory);
    await rm(root, {recursive: true, force: true});
  }
});
