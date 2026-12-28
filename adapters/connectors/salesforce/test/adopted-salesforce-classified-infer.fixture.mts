import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {once} from 'node:events';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import type {AddressInfo} from 'node:net';
import {tmpdir, userInfo} from 'node:os';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {Client, RunReference, RunState, SubmissionReference} from '@actql/sdk';
import {writeAdoptedModelAuthorization} from '../../../../scripts/fixtures/adopted-model-authorization.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {declaredSourceFixtureEnvironment, type FixtureSourceDeclaration} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {cid, configuration as modelConfiguration, instructions} from '../../../../scripts/fixtures/installed-acquired-infer-fixture.mjs';
import {packedInferHttpPeer} from '../../../../scripts/fixtures/packed-infer-http-peer.mjs';
import {configureModelTask} from '../../../../scripts/native-cli-model-scenario.mjs';
import {residentSourceFixturePermission as permit} from '../../../../scripts/test-native-local-source-result.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {adoptSalesforceReadSiteForTest, salesforceReadProfile} from './adopted-salesforce-source-adoption.fixture.mjs';
import {openSalesforceEffectSiteFixture} from './salesforce-effect-site.fixture.mjs';

const execute = promisify(execFile);
const consumer = process.env.ACTQL_TEST_MI1_SALESFORCE_CONSUMER;
const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(consumer && binary);
const runtime = dirname(dirname(binary));
const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const importInstalled = (name: string) => import(pathToFileURL(resolveInstalled(name)).href);
const principal = userInfo().username;
const connector = 'crm-main', resource = 'Test_Record__c';
const connection = 'cli', realization = 'salesforce-acquired';
const taskId = 'model-task:packed-acquired-risk.v1', model = 'packed-acquired-risk-model';
const secret = 'test-only-secret';
const records = [{Id: 'a00000000000001', Name: 'record-1', External_Key__c: 'key-1'},
  {Id: 'a00000000000002', Name: 'record-2', External_Key__c: 'key-2'}];
const expected = records.map(({Id, Name}) => ({Id, outcome: 'ok', value: {reason: Name, risk: 'high'}}));
const program = {
  version: 'actql/0.1', id: 'salesforce-classified-infer', stages: [{
    id: 'infer', inputs: {rows: {connector, resource, view: 'records'}},
    steps: [{filter: 'true'}, {select: ['Id', 'Name']}, {assert_rows: {unique_by: ['Id']}},
      {infer: {contract: taskId, key: 'Id', input: {text: {field: 'Name'}}}, as: 'answers'}],
    results: {rows: {from: 'answers', fields: ['Id', 'outcome', 'value']}},
  }], results: {answer: {from: {stage: 'infer', result: 'rows'}}},
};

type Snapshot = {
  source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string;
  source_data_policy_cid: string; data_classification: 'unknown' | 'internal';
};
type ColdRead = {
  directory: string; submission: SubmissionReference; ref: RunReference; state: RunState;
  remote?: {endpoint: string; token: string};
};
type Transport = 'cli' | 'local' | 'https';
type Classification = 'classified' | 'unclassified' | 'different-policy';

const readJson = async (name: string) => JSON.parse(await readFile(name, 'utf8'));
const writeJson = (name: string, value: unknown) => writeFile(name, canonicalJson(value), {mode: 0o600});
const sortedRows = (rows: readonly unknown[]) => [...rows].sort((left, right) =>
  String((left as {Id: string}).Id).localeCompare(String((right as {Id: string}).Id)));

async function openModel(t: TestContext, root: string) {
  const directory = join(root, 'model-tls');
  await mkdir(directory, {mode: 0o700});
  const tls = await fixtureCertificates(directory);
  const texts: string[] = [];
  const peer = packedInferHttpPeer(tls, text => {
    assert(records.some(record => record.Name === text));
    texts.push(text);
    return {id: 'salesforce-model-' + texts.length, risk: 'high', reason: text};
  }, {model, instructions});
  let posts = 0, connections = 0;
  peer.server.prependListener('request', () => posts++);
  peer.server.on('connection', () => connections++);
  const ready = once(peer.server, 'listening');
  peer.server.listen(0, '127.0.0.1');
  await ready;
  t.after(() => {
    const closed = once(peer.server, 'close');
    peer.server.close();
    peer.server.closeAllConnections();
    return closed;
  });
  return {endpoint: `https://127.0.0.1:${(peer.server.address() as AddressInfo).port}/v1/chat/completions`,
    caPath: tls.caPath, counts: () => ({posts, connections}), texts, assertHealthy: peer.assertHealthy};
}

async function adoptModel(source: string, peer: Awaited<ReturnType<typeof openModel>>,
  snapshot: Snapshot, runtimeSha256: string) {
  const environmentPath = join(source, 'environment.json');
  const {evidence_bundle_cid: _, ...environment} = await readJson(environmentPath);
  const {installation} = modelConfiguration(environment);
  const [original] = JSON.parse(installation.environmentWire).model_task_contracts;
  const prompt = {version: 'actql-model-prompt/0.1',
    payload: {format: 'actql.openai_chat_prompt/0.1', instructions}};
  const task = {...original, prompt_template_cid: cid(prompt), data_handling: {
    ...original.data_handling, allowed_regions: ['explicit-fixture-region'],
  }};
  assert.equal(task.task_id, taskId);
  const response = cid({version: 'actql-source-response-policy/0.1',
    classification: snapshot.data_classification, minimum_classification: null,
    source_data_policy_cid: snapshot.source_data_policy_cid, source_ref: snapshot.source_ref,
    source_view_contract_cid: snapshot.source_view_contract_cid});
  const dataPolicy = canonicalJson({version: 'actql-effective-data-policy/0.1',
    classification: 'unknown', unknown_provenance: true,
    source_data_policy_cids: [snapshot.source_data_policy_cid], source_response_policy_cids: [response]});
  const configured = await configureModelTask({project: source, endpoint: peer.endpoint, certPath: peer.caPath,
    dataPolicy, runtimeSha256, selection: {prefix: 'model', taskId, model, provider: task.connector_id,
      token: 'packed-infer-fixture-token', apiMode: 'chat-completions'},
    executionLimits: {attempts: 2, requestBytes: 1000, tokens: 66, durationMs: 500},
    itemCount: 2, projectRegistry: false, originalTask: {task, prompt: {...prompt, self_cid: cid(prompt)}},
  });
  environment.model_task_contracts = [configured.task];
  const authorization = await writeAdoptedModelAuthorization(source, principal, connection);
  const configPath = join(source, 'config.json'), accountPath = join(source, 'account.json');
  const config = await readJson(configPath), account = await readJson(accountPath);
  config.native.check_environment.evidence_bundle_cid = cid(environment);
  config.native.local.model_http_installations = [configured.installation];
  config.native.local.model_authorization_file = authorization.file;
  config.native.local.installation_files.push(...configured.files, ...authorization.files);
  config.native.local.installation_files.sort();
  const accountPrincipal = {any_of: [principal]};
  account.entries.push({...permit('model-issuer', `credential/${authorization.issuer}`, 'issue'), principal: accountPrincipal},
    {...permit('model-resolve', 'run', 'resolve'), principal: accountPrincipal},
    {...permit('model-attest', `key/${authorization.hostKey}`, 'sign'), principal: {any_of: [authorization.attester]}},
    ...['infer', 'model_raw_capture'].map(operation => ({
      ...permit(`model-${operation}`, configured.task.contract_cid!, operation),
      connection: {any_of: [task.connector_id]}, principal: accountPrincipal,
    })));
  account.entries.sort((a: {entry_id: string}, b: {entry_id: string}) => a.entry_id.localeCompare(b.entry_id));
  await Promise.all([writeJson(configPath, config), writeJson(accountPath, account),
    writeJson(environmentPath, {...environment, evidence_bundle_cid: config.native.check_environment.evidence_bundle_cid})]);
}

async function install(t: TestContext, classification: Classification) {
  const sdkRoot = dirname(resolveInstalled('@actql/local-node'));
  const nativeArtifact = await readJson(join(runtime, 'artifact.json'));
  const sdkArtifact = await readJson(join(sdkRoot, '_build/local-runtime/artifact.json'));
  assert.equal(nativeArtifact.sourceSha, process.env.ACTQL_TEST_MI1_SOURCE_SHA);
  assert.equal(sdkArtifact.sourceSha, nativeArtifact.sourceSha);
  assert.equal(nativeArtifact.platform, 'linux-x64-gnu');
  assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
  const root = await mkdtemp(join(tmpdir(), 'actql-salesforce-infer-'));
  const org = await openSalesforceEffectSiteFixture(t, {statefulRecords: true, storedRecords: records});
  const peer = await openModel(t, root);
  t.after(() => rm(root, {recursive: true, force: true}));
  assert.equal(new URL(org.origin).hostname, '127.0.0.1');
  const {cliAlias: _, cliUsername: _username, ...original} = await readJson(org.profilePath);
  const credentialSecretPath = join(root, 'salesforce.token');
  await writeFile(credentialSecretPath, secret, {mode: 0o600, flag: 'wx'});
  const site = {...original, credentialSecretPath, siteGeneration: 1, siteKey: 'salesforce-site',
    journalRoot: join(root, 'credential-journal'),
    ...(classification === 'unclassified' ? {} : {resourceClassifications: {[resource]: 'internal'}})};
  const siteFile = 'salesforce-site.json';
  const siteProfilePath = join(root, siteFile), profilePath = join(root, 'salesforce-profile.json');
  await writeJson(siteProfilePath, site);
  const sourceConnection = `salesforce:${org.orgId}`;
  const accountConfigurationWire = canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'salesforce-source-account', entries: [
      {entry_id: 'records-read', outcome: 'allow', exclusions: [], principal: {any_of: [principal]},
        resource: {any_of: [resource]}, operation: {any_of: ['read']}, connection: {any_of: [sourceConnection]}},
    ],
  });
  const profile = {...salesforceReadProfile, version: 'actql-installed-salesforce-source/0.1',
    siteProfilePath, publicationPath: join(root, 'salesforce-publication.json'),
    connectorId: connector, resources: [resource], accountConfigurationWire,
    limits: {...salesforceReadProfile.limits, maxResponseBytes: 32768, maxTotalResponseBytes: 65536,
      maxRows: 2, maxPages: 1, maxRequests: 2, maxNodes: 4096, maxValueNodes: 4096,
      maxDeclarationBytes: 65536, maxDeclarationNodes: 8192, maxTargetBytes: 4096,
      maxRowsWireBytes: 32768, maxRowsWireNodes: 4096, maxValueTextBytes: 65536},
  };
  await writeJson(profilePath, profile);
  const {publishSource} = await importInstalled('@actql/local-node') as typeof import('@actql/local-node');
  const {declared} = await publishSource({sourceProfilePath: profilePath, directory: join(root, 'publisher')}) as
    {declared: Omit<FixtureSourceDeclaration, 'view_bodies'> & {source_views: readonly string[]}};
  const [snapshot] = declared.evidence_schemas.map(wire => JSON.parse(wire) as Snapshot);
  assert(snapshot);
  assert.equal(snapshot.source_ref, `connector://${connector}/${resource}#records`);
  assert.equal(snapshot.data_classification, classification === 'unclassified' ? 'unknown' : 'internal');
  assert.match(snapshot.source_data_policy_cid, /^sha256:[a-f0-9]{64}$/u);
  assert.match(snapshot.source_view_contract_cid, /^sha256:[a-f0-9]{64}$/u);
  const traffic = () => org.seen.map(({method, path}) => ({method, path}));
  assert.deepEqual(traffic(), [{method: 'GET', path: '/services/data/v62.0/sobjects/Test_Record__c/describe'}]);
  const originalRequests = traffic().length;
  const requests = () => traffic().slice(originalRequests);
  t.diagnostic(JSON.stringify({sourceSha: nativeArtifact.sourceSha, runtimeSha256: nativeArtifact.localRuntime.sha256, snapshot}));
  const base = await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8');
  const environment = declaredSourceFixtureEnvironment(base, {...declared, view_bodies: declared.source_views}).wire;
  const directory = join(root, 'state');
  const configuration = join(directory, 'source');
  const selectedSite = classification === 'different-policy'
    ? {...site, resourceClassifications: {[resource]: 'restricted'}} : site;
  const adoptedProfile = {...profile, queryAliases: [{name: 'crm_main.Test_Record__c', sourceRef: snapshot.source_ref,
    sourceViewContractCid: snapshot.source_view_contract_cid, schemaContractCid: snapshot.carrier_schema_contract_cid}]};
  const adopt = () => adoptSalesforceReadSiteForTest({directory, profile: adoptedProfile, site: selectedSite, siteFile,
    environment, realization, sourceConnection, resources: [resource], results: ['answer'], principal,
    artifactDirectory: runtime, storeObjects: 32, initializeSigning: true,
    prepareOperator: source => adoptModel(source, peer, snapshot, nativeArtifact.localRuntime.sha256),
  });
  return {adopt, root, directory, configuration, snapshot, peer, requests};
}

async function local(directory: string) {
  const {connect} = await importInstalled('@actql/node') as typeof import('@actql/node');
  return connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
}

async function openHttps(fixture: Awaited<ReturnType<typeof install>>, account: Buffer) {
  const tlsDirectory = await mkdtemp(join(fixture.root, 'host-tls-'));
  const tls = await fixtureCertificates(tlsDirectory);
  const {openInstalledRemoteHttpHost} =
    await importInstalled('@actql/local-node/http-host') as typeof import('@actql/local-node/http-host');
  const token = 'salesforce-infer-fixture';
  const host = await openInstalledRemoteHttpHost({directory: fixture.directory,
    authenticate: value => value === `Bearer ${token}` ? principal : undefined,
    authorization: {principal, connection, realization,
      currentAccount: name => name === principal ? account : undefined}});
  const server = createServer({cert: tls.cert, key: tls.key}, host.handler);
  const ready = once(server, 'listening');
  server.listen(0, '127.0.0.1');
  try { await ready; } catch (cause) {await host.close(); throw cause;}
  const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
  return {endpoint, token, ca: tls.ca, caPath: tls.caPath, async close() {
    const closed = once(server, 'close');
    server.close();
    server.closeAllConnections();
    try {await closed;} finally {await host.close();}
  }};
}

async function remote(endpoint: string, token: string) {
  const {connect} = await importInstalled('@actql/node') as typeof import('@actql/node');
  return connect({mode: 'remote', endpoint, token, durability: 'durable'});
}

async function verifyCold(saved: ColdRead) {
  const client = saved.remote ? await remote(saved.remote.endpoint, saved.remote.token) : await local(saved.directory);
  try {
    const found = await client.lookupSubmission(saved.submission);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, saved.ref);
    const run = await client.attach(saved.ref);
    assert.deepEqual(run.ref, saved.ref);
    const read = await run.status();
    assert.equal(read.run_id, saved.state.run_id);
    const before = saved.state.result_availability?.answer;
    if (before?.reason === 'verification_pending') {
      assert.equal(saved.state.result_available, false);
      assert.equal(read.result_availability?.answer?.reason, 'confirmed_present');
      assert.equal(read.revision, saved.state.revision + 1);
    } else {
      assert.equal(read.revision, saved.state.revision);
    }
    assert.equal(read.result_available, true);
    assert.equal(read.status, 'succeeded');
    assert.equal(read.control?.physical_stop, 'confirmed');
    assert.deepEqual(sortedRows(await run.result('answer').all()), expected);
  } finally {
    await client.close();
  }
}

async function startSdk(client: Client, nonce: string, t: TestContext) {
  const checked = await client.check(program, {kind: 'program', scope: 'bound_input'});
  assert.equal(checked.outcome, 'completed');
  assert.equal(checked.report.runnable.verdict, 'yes', JSON.stringify(checked.report));
  const submission = client.newSubmission({nonce});
  const run = await client.start(program, {submissionRef: submission}).catch(async error => {
    const cause = error?.cause;
    t.diagnostic(JSON.stringify({phase: 'submit', code: error.code, cause: cause?.code ?? cause?.name,
      message: String(cause?.message ?? '').slice(0,400)}));
    throw error;
  });
  const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30000)});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.deepEqual(sortedRows(await run.result('answer').all()), expected);
  return {submission, ref: run.ref, state, pid: process.pid};
}

async function startCli(fixture: Awaited<ReturnType<typeof install>>, nonce: string) {
  const launcher = join(consumer!, 'node_modules/actql/bin/actql.mjs');
  const native = (...args: string[]) => execute(process.execPath, [launcher, '--mode', 'local',
    '--config-root', fixture.configuration, '--config-file', 'config.json', ...args],
  {cwd: fixture.configuration, timeout: 30000, maxBuffer: 128 * 1024});
  const issued = await native('new-submission', '--request-id', nonce);
  const submission: SubmissionReference = JSON.parse(issued.stdout);
  const sourceName = 'salesforce-infer.json', submissionName = 'salesforce-submission.json', runName = 'salesforce-run.json';
  await Promise.all([writeJson(join(fixture.configuration, sourceName), program),
    writeFile(join(fixture.configuration, submissionName), issued.stdout, {mode: 0o600, flag: 'wx'})]);
  const original = ['--submission-ref-file', submissionName];
  const checked = JSON.parse((await native('check', sourceName, '--format', 'aql-json', '--json')).stdout);
  assert.equal(checked.report.runnable.verdict, 'yes', JSON.stringify(checked.report));
  const started = native('run', '--program-file', sourceName, '--format', 'aql-json', '--json',
    ...original, '--request-id', nonce, '--operation-attempt-id', nonce);
  const pid = started.child.pid;
  await started;
  assert(pid !== undefined);
  const found = JSON.parse((await native('lookup-submission', ...original)).stdout);
  assert.deepEqual(found.submissionRef, submission);
  const ref: RunReference = found.ref;
  assert(ref);
  await writeJson(join(fixture.configuration, runName), ref);
  const observed = JSON.parse((await native('status', '--ref-file', runName, ...original, '--json')).stdout);
  assert.equal(observed.kind, 'local_saved_run_state');
  assert.deepEqual(observed.ref, ref);
  const state: RunState = observed.state;
  return {submission, ref, state, pid};
}

async function assertPositive(t: TestContext, transport: Transport) {
  const fixture = await install(t, 'classified');
  const account = await fixture.adopt();
  assert.deepEqual(fixture.requests(), []);
  assert.deepEqual(fixture.peer.counts(), {posts: 0, connections: 0});
  t.after(() => t.diagnostic(JSON.stringify({transport, sourceRequests: fixture.requests(), modelCounts: fixture.peer.counts()})));
  const nonce = `salesforce-classified-${transport}`;
  let started: Awaited<ReturnType<typeof startSdk>>;
  if (transport === 'cli') {
    started = await startCli(fixture, nonce);
  } else {
    const host = transport === 'https' ? await openHttps(fixture, account) : undefined;
    const priorCa = getCACertificates('default');
    try {
      if (host) setDefaultCACertificates([...priorCa, host.ca.toString('utf8')]);
      const client = host ? await remote(host.endpoint, host.token) : await local(fixture.directory);
      try {started = await startSdk(client, nonce, t);} finally {await client.close();}
    } finally {
      setDefaultCACertificates(priorCa);
      await host?.close();
    }
  }
  assert.equal(started.state.status, 'succeeded', JSON.stringify(started.state));
  assert.equal(started.state.control?.physical_stop, 'confirmed');
  const requests = fixture.requests();
  assert.equal(requests.length, 2);
  assert.deepEqual(requests[0], {method: 'GET', path: '/services/data/v62.0/sobjects/Test_Record__c/describe'});
  assert.equal(requests[1]?.method, 'GET');
  assert.match(requests[1]?.path ?? '', /^\/services\/data\/v62\.0\/query\?/u);
  const peerCounts = fixture.peer.counts();
  assert.equal(peerCounts.posts, records.length);
  assert.deepEqual([...fixture.peer.texts].sort(), records.map(row => row.Name));
  const host = transport === 'https' ? await openHttps(fixture, account) : undefined;
  try {
    const statePath = join(fixture.root, 'same-run.json');
    await writeJson(statePath, {directory: fixture.directory, submission: started.submission,
      ref: started.ref, state: started.state, ...(host ? {remote: {endpoint: host.endpoint, token: host.token}} : {})});
    const child = execute(process.execPath, [fileURLToPath(import.meta.url), '--cold', statePath],
      {timeout: 30000, env: {...process.env, ...(host ? {NODE_EXTRA_CA_CERTS: host.caPath} : {})}});
    assert.notEqual(child.child.pid, started.pid);
    assert.notEqual(child.child.pid, process.pid);
    assert.deepEqual(JSON.parse((await child).stdout), {pid: child.child.pid, runId: started.state.run_id});
  } finally {await host?.close();}
  assert.deepEqual(fixture.requests(), requests);
  assert.deepEqual(fixture.peer.counts(), peerCounts);
  fixture.peer.assertHealthy();
  t.diagnostic(JSON.stringify({transport, producerPid: started.pid, runId: started.state.run_id,
    sourceRequests: requests, modelPosts: peerCounts.posts, additionalSource: 0, additionalModel: 0}));
}

if (process.argv[2] === '--cold') {
  const saved: ColdRead = await readJson(process.argv[3]!);
  await verifyCold(saved);
  console.log(JSON.stringify({pid: process.pid, runId: saved.state.run_id}));
} else {
  for (const transport of ['cli', 'local', 'https'] as const) {
    test(`adopted Salesforce original reaches INFER through ${transport} and returns the same rows in another process`,
      t => assertPositive(t, transport));
  }
  test('an adopted Salesforce unknown View refuses Model egress before either provider', async t => {
    const fixture = await install(t, 'unclassified');
    await fixture.adopt();
    const client = await local(fixture.directory);
    try {
      const submission = client.newSubmission({nonce: 'salesforce-unknown-model'});
      await assert.rejects(client.start(program, {submissionRef: submission}), {code: 'SubmissionPreparationFailed'});
      const refused = await client.lookupSubmission(submission);
      assert.equal(refused.kind, 'preparation_failed');
      assert.deepEqual(refused.submissionRef, submission);
      assert.equal(refused.problem.code, 'ACTQL_E_EGRESS_PROVENANCE_UNKNOWN');
    } finally {await client.close();}
    assert.deepEqual(fixture.requests(), []);
    assert.deepEqual(fixture.peer.counts(), {posts: 0, connections: 0});
  });
  test('adopted Salesforce cannot send to a Model denied by the current HTTPS Account', async t => {
    const fixture = await install(t, 'classified');
    const originallyAllowed = JSON.parse((await fixture.adopt()).toString('utf8'));
    const original = originallyAllowed.entries.find((entry: {entry_id: string}) => entry.entry_id === 'model-infer');
    assert.equal(original?.outcome, 'allow');
    const current = Buffer.from(canonicalJson({...originallyAllowed, entries: originallyAllowed.entries.map(
      (entry: {entry_id: string}) => entry === original ? {...entry, outcome: 'deny'} : entry)}));
    const host = await openHttps(fixture, current);
    const priorCa = getCACertificates('default');
    try {
      setDefaultCACertificates([...priorCa, host.ca.toString('utf8')]);
      const client = await remote(host.endpoint, host.token);
      try {
        const submission = client.newSubmission({nonce: 'salesforce-current-model-denied'});
        const run = await client.start(program, {submissionRef: submission});
        const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30000)});
        t.diagnostic(JSON.stringify({
          observation: state.status, reason: state.terminal_error?.code,
          message: state.terminal_error?.message, physicalStop: state.control?.physical_stop,
          source: fixture.requests().length, model: fixture.peer.counts(),
        }));
        assert.equal(state.status, 'failed');
        assert.equal(state.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
        assert.equal(state.terminal_error?.message, 'The current Account refused Model activation');
        assert.equal(state.control?.physical_stop, 'confirmed');
        assert.equal(state.result_available, false);
      } finally {
        await client.close();
      }
    } finally {
      setDefaultCACertificates(priorCa);
      await host.close();
    }
    assert.deepEqual(fixture.peer.counts(), {posts: 0, connections: 0});
    fixture.peer.assertHealthy();
  });
  test('adopted Salesforce cannot open the original publication under a different Site policy', async t => {
    const fixture = await install(t, 'different-policy');
    await fixture.adopt();
    await assert.rejects(async () => {
      const client = await local(fixture.directory);
      await client.close();
    }, {code: 'InvalidInstalledSourceProfile'});
    assert.deepEqual(fixture.requests(), []);
    assert.deepEqual(fixture.peer.counts(), {posts: 0, connections: 0});
  });
}
