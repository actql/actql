import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {RunReference, RunState, SubmissionReference} from '@actql/sdk';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {testAdoptedHttpSourceContract, unorderedSourceTarget, type AdoptedHttpSourceProbe}
  from '../../../../scripts/fixtures/adopted-http-source-contract.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';

const consumer = process.env.ACTQL_TEST_GMAIL_CONSUMER;
assert(consumer);
const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const local = new URL('.', pathToFileURL(resolveInstalled('@actql/local-node')));
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
const invoke = promisify(execFile);
const mailbox = 'support+box@example.test';
const item = 'a/+';
const subject = 'Original e\u0301';
const collection = '/gmail/v1/users/support%2Bbox%40example.test/threads';
const list = unorderedSourceTarget(`${collection}?maxResults=2&fields=threads%28id%2Csnippet%2ChistoryId%29%2CnextPageToken%2CresultSizeEstimate`);
const metadata = unorderedSourceTarget(`${collection}/a%2F%2B?format=metadata&metadataHeaders=Subject&metadataHeaders=Date&fields=id%2Cmessages%28id%2CthreadId%2ClabelIds%2CinternalDate%2Cpayload%28headers%28name%2Cvalue%29%29%29`);
const continuation = unorderedSourceTarget(`${list}&pageToken=opaque%2F%2B%20%3D`);
const rows = [{id: item, subject}];
const schemaWire = '{"id":{"nullable":false,"type":"string"},"labels":{"items":{"nullable":false,"type":"string"},"nullable":false,"type":"array"},"last_message_date":{"nullable":true,"type":"timestamp"},"message_count":{"nullable":false,"type":"int64"},"subject":{"nullable":true,"type":"string"}}';
const fields = ['id', 'subject'];
const resultName = 'threads';
const sdkSql = 'SELECT id, subject FROM gmail.threads';

function threadProgram(id: string) {
  return {
    version: 'actql/0.1', id, stages: [{id: 'scan',
      inputs: {inbox: {connector: 'mailbox', resource: 'threads', view: 'records'}},
      steps: [{filter: 'true', as: 'all'}, {select: fields, as: 'selected'}],
      results: {threads: {from: 'selected', fields}}}],
    results: {threads: {from: {stage: 'scan', result: 'threads'}}},
  };
}

function assertTerminal(state: RunState) {
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.terminal_error, undefined);
}

async function sourceEnvironment() {
  const [runtime, publication, base]: [
    typeof import('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js'),
    typeof import('../../../host-node/installed-row-source-environment.mjs'), string,
  ] = await Promise.all([
    import(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', local).href),
    import(new URL('adapters/host-node/installed-row-source-environment.mjs', local).href),
    readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8'),
  ]);
  const declaration = checked(runtime.clientProgramRowSourceRestoreRelationDeclaration(
    'mailbox', 'gmail', 'gmail/0.1', JSON.stringify({views: [{
      resource: 'threads', resource_kind: 'gmail_threads', schema_wire: schemaWire,
      schema_cid: 'sha256:' + createHash('sha256').update(schemaWire).digest('hex'),
      facts_wire: '{"relation_keys":{"candidate_keys":[["id"]]}}',
    }]}), undefined));
  return publication.rowSourceCheckEnvironment(base.trimEnd(),
    JSON.parse(runtime.clientProgramRowSourceDeclarationJson(declaration))).wire;
}

async function adoptGmail(t: TestContext, probe?: AdoptedHttpSourceProbe) {
  const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(binary);
  const runtime = dirname(dirname(binary));
  const [nativeArtifact, sdkArtifact] = await Promise.all([
    readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
    readFile(new URL('_build/local-runtime/artifact.json', local), 'utf8').then(JSON.parse),
  ]);
  assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
  assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-gmail-adopted-', label: 'Adopted Gmail threads'});
  const provider = await openHttpsExchangeFixture(t, {credential: probe?.credential(), routes: [
    {method: 'GET', pathname: collection, handle(request) {
      assert(request.authorized);
      const page = () => {
        const target = unorderedSourceTarget(request.path ?? '');
        if (target === continuation) return {body: {threads: []}};
        assert.equal(target, list);
        return {body: {threads: [{id: item}], nextPageToken: 'opaque/+ ='}};
      };
      return probe ? probe.page('threads', page) : page();
    }},
    {method: 'GET', pathname: `${collection}/a%2F%2B`, handle(request) {
      assert(request.authorized);
      assert.equal(unorderedSourceTarget(request.path ?? ''), metadata);
      return {body: {id: item, messages: [{id: 'message', threadId: item, internalDate: '0',
        payload: {headers: [{name: 'Subject', value: subject}]}}]}};
    }},
  ]});
  const directory = join(scratch.path, 'host');
  const configuration = join(directory, 'source');
  const connection = 'gmail:mailbox';
  const siteFile = 'gmail-site.json';
  const credentialPrivateKeyPath = join(scratch.path, 'authority.key');
  const credentialSecretPath = join(scratch.path, 'provider-secret');
  const key = generateKeyPairSync('ed25519').privateKey;
  await Promise.all([
    writeFile(credentialPrivateKeyPath, key.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600, flag: 'wx'}),
    writeFile(credentialSecretPath, 'gmail-fixture-secret', {mode: 0o600, flag: 'wx'}),
  ]);
  const environment = await sourceEnvironment();
  const sourceRef = 'connector://mailbox/threads#records';
  const snapshot = (JSON.parse(environment).schema_snapshots as {
    source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string;
  }[]).find(value => value.source_ref === sourceRef);
  assert(snapshot);
  const site = {
    version: 'actql-installed-gmail-site/0.1', apiOrigin: provider.origin,
    credentialAuthorityId: 'gmail-fixture', credentialKeyId: 'key', credentialPrivateKeyPath,
    ...(probe?.siteCredential(credentialSecretPath) ?? {credentialSecretPath}),
    environment: 'test', namespaceId: 'gmail-fixture', siteGeneration: 1, siteKey: 'gmail-fixture',
    caPath: provider.caPath, journalRoot: join(scratch.path, 'credential-journal'),
  };
  const profile = {
    version: 'actql-installed-gmail-source/0.1', connectorId: 'mailbox', mailbox, resource: 'threads',
    queryAliases: [{name: 'gmail.threads', sourceRef,
      sourceViewContractCid: snapshot.source_view_contract_cid, schemaContractCid: snapshot.carrier_schema_contract_cid}],
    siteProfilePath: join(configuration, siteFile),
    accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1', account_id: 'fixture',
      entries: [{entry_id: 'threads-read', outcome: 'allow', principal: {any_of: ['operator']},
        connection: {any_of: [connection]}, resource: {any_of: ['threads']},
        operation: {any_of: ['read']}, exclusions: []}]}),
    limits: {maxResponseBytes: 4096, maxTotalResponseBytes: 16384, maxNodes: 512, maxDepth: 16,
      perPage: 2, maxPages: 2, maxRows: 2, maxRequests: probe?.maxRequests ?? 4, maxRouteComponentBytes: 128, maxTargetBytes: 2048,
      maxIdentityBytes: 128, maxCursorBytes: 128, maxMessages: 4, maxLabels: 8, maxHeaders: 8,
      maxHeaderUnits: 128, maxCommentDepth: 4, maxValueNodes: 32, maxValueTextBytes: 4096,
      maxRowsWireBytes: 4096, maxRowsWireNodes: 128, maxRowsWireDepth: 16,
      maxDeclarationBytes: 4096, maxDeclarationNodes: 1000, maxSecretBytes: 128, maxCaBytes: 16384},
  };
  await adoptHttpsSiteForTest({directory, profile, site, siteFile, environment, artifactDirectory: runtime,
    realization: 'row-source-acquired', sourceConnection: connection, resources: ['threads'], results: ['main', resultName]});
  return {nativeArtifact, scratch, provider, directory, configuration};
}

testAdoptedHttpSourceContract({
  connector: 'Gmail', connect, program: JSON.stringify(threadProgram('gmail-contract')),
  format: 'json', result: resultName, secret: 'gmail-fixture-secret', paths: [list, metadata, continuation], unorderedQuery: true,
  firstPage: 0, secondPage: 2, assertRows: actual => assert.deepEqual(actual, rows), adopt: adoptGmail,
});

test('Adopted Gmail dispatches list and dependent metadata reads once through each public launcher', async t => {
  const {nativeArtifact, scratch, provider, directory, configuration} = await adoptGmail(t);
  const requests = () => provider.seen().map(request => unorderedSourceTarget(request.path ?? ''));
  const oneScan = [list, metadata, continuation];
  assert.deepEqual(requests(), []);
  const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
  const native = (...args: string[]) => invoke(process.execPath, [cli, '--mode', 'local',
    '--config-root', configuration, '--config-file', 'config.json', ...args],
  {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});

  const firstId = 'gmail-native';
  const reservation = await native('new-submission', '--request-id', firstId);
  await writeFile(join(configuration, 'native-submission.json'), reservation.stdout, {flag: 'wx'});
  await writeFile(join(configuration, 'threads.json'), JSON.stringify(threadProgram(firstId)), {flag: 'wx'});
  const checkedNative = await native('check', 'threads.json', '--format', 'aql-json', '--json');
  assert.equal(JSON.parse(checkedNative.stdout).report.verdict, 'verified');
  assert.deepEqual(requests(), []);
  const producer = native('run', '--program-file', 'threads.json', '--format', 'aql-json', '--json',
    '--submission-ref-file', 'native-submission.json', '--request-id', firstId, '--operation-attempt-id', 'gmail-native-read');
  assert.notEqual(producer.child.pid, process.pid);
  await producer;
  const first = await native('lookup-submission', '--submission-ref-file', 'native-submission.json');
  const {ref: nativeRef}: {ref: RunReference} = JSON.parse(first.stdout);
  assert.deepEqual(requests(), oneScan);

  let sdkRef: RunReference;
  let sdkSubmission: SubmissionReference;
  let sdkState: RunState;
  {
    await using client = await connect({mode: 'local', owner: 'local', installation: {directory}});
    const saved = await client.attach(nativeRef);
    assert.deepEqual(saved.ref, nativeRef);
    assertTerminal(await saved.status());
    assert.deepEqual(await saved.result(resultName).all(), rows);
    assert.deepEqual(requests(), oneScan);

    const check = await client.check(sdkSql, {kind: 'text', scope: 'bound_input', format: 'sql'});
    assert.equal(check.outcome, 'completed');
    assert.equal(check.report.verdict, 'verified');
    assert.deepEqual(requests(), oneScan);
    sdkSubmission = client.newSubmission({nonce: 'gmail-sdk'});
    const execution = await client.startSource(sdkSql, {format: 'sql', submissionRef: sdkSubmission});
    sdkRef = execution.ref;
    assert.notDeepEqual(sdkRef, nativeRef);
    sdkState = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assertTerminal(sdkState);
    assert.deepEqual(await execution.result('main').all(), rows);
  }
  const bothScans = [...oneScan, ...oneScan];
  assert.deepEqual(requests(), bothScans);
  await writeFile(join(configuration, 'sdk-run.json'), JSON.stringify(sdkRef), {flag: 'wx'});
  await writeFile(join(configuration, 'sdk-submission.json'), JSON.stringify(sdkSubmission), {flag: 'wx'});
  const original = ['--ref-file', 'sdk-run.json', '--submission-ref-file', 'sdk-submission.json'];
  const cold = JSON.parse((await native('status', ...original, '--json')).stdout);
  assert.deepEqual(cold.ref, sdkRef);
  assert.deepEqual(cold.submissionRef, sdkSubmission);
  assert.equal(cold.state.run_id, sdkState.run_id);
  assertTerminal(cold.state);
  const delivery = await native('read', ...original, '--result-name', 'main', '--attempt-id', 'gmail-sdk-cold-read',
    '--purpose', 'inspection', '--format', 'jsonl', '--max-output-bytes', '65536');
  assert.deepEqual(delivery.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
  assert.deepEqual(requests(), bothScans);
  t.diagnostic(JSON.stringify({requests: requests(), sources: nativeArtifact.sourceSha}));
  scratch.passed();
  scratch.close();
});
