import assert from 'node:assert/strict';
import {mkdtemp, readFile, rename, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {open} from '../../../../packages/node/index.mjs';
import {getSubmissionOutcome} from '../../../../packages/sdk/index.mjs';
import {scaffoldProject} from '../../../../packages/native-cli/lib/project-scaffold.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';

const source = 'SELECT Id, Name, External_Key__c FROM crm.records ORDER BY Id';
type SeedRecord = {Id: string; Name: string; External_Key__c: string};
const seedText = (records: readonly SeedRecord[]) =>
  JSON.stringify({'crm-main': {Test_Record__c: {key: ['Id'], rows: records}}});

// The adopted Mock reads a declared File. Its durable originals are the
// committed Results, not the old Node collector's seed revision records.
function savedResults(stateDir: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = new DatabaseSync(join(stateDir, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    return journal.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'committed_result' ORDER BY record_key").all();
  } finally {journal.close();}
}

test('public Node Mock reopens the original Salesforce Result offline after the seed changes', async () => {
  const originalDirectory = process.cwd();
  const root = await mkdtemp(join(tmpdir(), 'actql-salesforce-mock-project-'));
  const project = join(root, 'project');
  const stateDir = join(project, '.actql');
  const seedFile = join(project, 'seed.json');
  const configFile = join(project, 'actql.config.json');
  const connectorsFile = join(project, 'connectors.json');
  const initial = [{Id: 'a00000000000002', Name: 'From the Mock seed', External_Key__c: 'mock-original'}];
  let client: Awaited<ReturnType<typeof open>> | undefined;
  try {
    scaffoldProject(project);
    const projectConfig = {version: 'actql-config/0.1', connectors: './connectors.json',
      model_tasks: './model-tasks.json', state_dir: './.actql'};
    const plainConfig = JSON.stringify(projectConfig);
    const plainConnectors = JSON.stringify({version: 'actql-connectors/0.1', connections: {}});
    const mockConfig = JSON.stringify({...projectConfig, profile: 'mock',
      mock: {catalog: './mock/catalog.json', data: './seed.json'}});
    const mockConnectors = JSON.stringify({version: 'actql-connectors/0.1',
      connections: {'crm-main': {connector: 'salesforce'}}});
    const resource = 'Test_Record__c';
    const text = {type: 'string', nullable: false};
    await writeFile(join(project, 'mock/catalog.json'), JSON.stringify({connections: {'crm-main': {
      views: [{resource, resource_kind: 'record', data_classification: 'internal',
        schema: {Id: text, Name: text, External_Key__c: text}, facts: {relation_keys: {candidate_keys: [['Id']]}}}],
      query_aliases: [{name: 'crm.records', resource}],
      data: [{resource, items_path: ['crm-main', resource, 'rows'],
        key_path: ['crm-main', resource, 'key'], primary_identity: 'Id'}],
      writes: [],
    }}}));
    await writeFile(configFile, mockConfig);
    await writeFile(connectorsFile, mockConnectors);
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
    const saved = savedResults(stateDir);
    assert.equal(saved.length, 1);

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
    assert.deepEqual(savedResults(stateDir), saved);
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
    assert.deepEqual(savedResults(stateDir), saved);
    const second = await client.startSource(source, {format: 'aql-text', requestId: 'next-seed'});
    const secondState = await second.wait({signal: AbortSignal.timeout(10000)});
    assert.equal(secondState.status, 'succeeded', JSON.stringify(secondState));
    assert.deepEqual(await second.result('main').all(), changed);
    assert.equal(await readFile(seedFile, 'utf8'), seedText(changed));
    await client.close();
    client = undefined;
    const updated = savedResults(stateDir);
    assert.equal(updated.length, 2);
    assert.deepEqual(updated.filter(record => record.record_key === saved[0].record_key), saved);
  } catch (error) {
    try {await client?.close();}
    catch (cleanup) {throw new AggregateError([error, cleanup], 'Mock project and cleanup failed');}
    throw error;
  } finally {
    process.chdir(originalDirectory);
    await rm(root, {recursive: true, force: true});
  }
});
