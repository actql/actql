import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath, pathToFileURL} from 'node:url';
import test, {type TestContext} from 'node:test';
import {promisify} from 'node:util';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {testAdoptedHttpSourceContract, type AdoptedHttpSourceProbe}
  from '../../../../scripts/fixtures/adopted-http-source-contract.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {readAuthoredCase} from '../../../../scripts/fixtures/record-approval/command.mjs';
import {checkReview} from '../../../../scripts/fixtures/record-approval/workflow.mjs';
import {kintoneApprovalInstallation} from '../../../../scripts/fixtures/kintone-approval/installed.fixture.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {residentSourceFixturePermission} from '../../../../scripts/test-native-local-source-result.mjs';
import {originalForm, record} from './kintone-records.fixture.mjs';
import {kintoneCheckEnvironment} from './kintone-check-environment.fixture.mjs';

const consumer = process.env.ACTQL_TEST_KINTONE_CONSUMER;
const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(consumer && binary);
const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const local = new URL('.', pathToFileURL(resolveInstalled('@actql/local-node')));
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
const invoke = promisify(execFile);
const runtime = dirname(dirname(binary));
const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
const [nativeArtifact, sdkArtifact] = await Promise.all([
  readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
  readFile(new URL('_build/local-runtime/artifact.json', local), 'utf8').then(JSON.parse),
]);
assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
const connection = 'kintone:kintone';
const token = 'kintone-test-api-token';
const tokenEnvironment = 'ACTQL_KINTONE_FIXTURE_TOKEN';
const sql = 'SELECT `$id`, Subject, Tags, RecordNumber FROM kintone.inquiries |> RESULT records';
const fields = ['$id', 'Subject', 'Tags', 'RecordNumber'] as const;
const contracts = {
  $id: {type: 'string', nullable: false},
  Subject: {type: 'string', nullable: false},
  Tags: {type: 'array', nullable: false, items: {type: 'string', nullable: false}},
  RecordNumber: {type: 'string', nullable: false},
};
const columns = fields.map(name => ({name, contract: contracts[name]}));
const ids = ['9007199254740992', '9007199254740993', '9007199254740994'];
const expected = ids.map((id, index) => ({
  $id: id, Subject: '東京\r\nnext', Tags: ['red', '東京', 'red'], RecordNumber: 'APP-' + (index + 7),
}));
const extra = record('9007199254740995', 'APP-10');

type ReadCase = 'exact' | 'form-denied' | 'records-denied' | 'form-drift' | 'duplicate-id' |
  'last-request' | 'last-page-full' | 'row-limit-empty' | 'row-limit-extra' | 'lost-page' |
  'provider-denied' | 'cancel-denied';

async function adopt(t: TestContext, scenario: ReadCase, guest = false, holdRecords?: () => Promise<void>,
  probe?: AdoptedHttpSourceProbe) {
  const scratch = await createOwnedScratch({parent: new URL('../../../../_build/', import.meta.url).pathname,
    prefix: 'adopted-kintone-', label: 'Adopted Kintone Source'});
  const env = await kintoneCheckEnvironment(local);
  const snapshots = JSON.parse(env).schema_snapshots as {
    source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string;
  }[];
  const selected = snapshots.find(snapshot => snapshot.source_ref === 'connector://kintone/inquiries#records');
  assert(selected);
  const prefix = guest ? '/k/guest/5/v1/' : '/k/v1/';
  const form = prefix + 'app/form/fields.json', records = prefix + 'records.json';
  let pageCount = 0, formCount = 0;
  const provider = await openHttpsExchangeFixture(t, {
    credential: probe?.credential('x-cybozu-api-token', ''),
    faults: scenario === 'lost-page' ? [{kind: 'lose-reply', method: 'POST', pathname: records}]
      : scenario === 'provider-denied' ? [{kind: 'reply', method: 'POST', pathname: records,
        reply: {status: 403, body: {code: 'CB_NO02', message: 'Permission denied.'}}}] : [],
    routes: [
      {method: 'POST', pathname: form, handle(request) {
        assert.equal(request.authorized, true);
        assert.equal(request.headers['x-http-method-override'], 'GET');
        assert.deepEqual(JSON.parse(request.body), {app: '12'});
        const drift = ++formCount === 2 && scenario === 'form-drift';
        return {body: drift ? {...originalForm, revision: '8'} : originalForm};
      }},
      {method: 'POST', pathname: records, async handle(request) {
        assert.equal(request.authorized, true);
        assert.equal(request.headers['x-http-method-override'], 'GET');
        const page = async () => {
          const parameters = JSON.parse(request.body);
          assert.equal(parameters.app, '12');
          assert.deepEqual(parameters.fields, ['$id', '$revision', 'RecordNumber', 'Subject', 'Tags']);
          pageCount++;
          assert.equal(parameters.query, pageCount === 1 ? 'order by $id asc limit 2'
            : (pageCount === 2 ? '$id > 9007199254740993' : '$id > 9007199254740995') + ' order by $id asc limit 2');
          await holdRecords?.();
          const raw = pageCount === 1
            ? scenario === 'form-drift' ? [record(ids[0])] : [record(ids[0]), record(ids[1], 'APP-8')]
            : pageCount === 2 ? scenario === 'duplicate-id' ? [record(ids[1])]
              : scenario === 'row-limit-empty' ? []
              : scenario === 'last-page-full' ? [record(ids[2]), extra] : [record(ids[2], 'APP-9')]
            : [];
          return {body: {records: raw, totalCount: '999999'}};
        };
        return probe ? probe.page('records', page) : page();
      }},
    ],
  });
  const directory = join(scratch.path, 'host'), configuration = join(directory, 'source');
  const credentialPrivateKeyPath = join(scratch.path, 'authority.key');
  const credentialSecretPath = join(scratch.path, 'provider-secret');
  if (probe !== undefined) {
    await writeFile(credentialSecretPath, token, {mode: 0o600, flag: 'wx'});
  }
  await writeFile(credentialPrivateKeyPath, generateKeyPairSync('ed25519').privateKey.export(
    {format: 'pem', type: 'pkcs8'}), {mode: 0o600, flag: 'wx'});
  const metadataFile = 'kintone-original.json', siteFile = 'kintone-site.json';
  const resources = ['form', 'inquiries'].filter(resource => scenario !== (resource === 'form' ? 'form-denied' : 'records-denied'));
  const maxRequests = scenario === 'last-request' ? 4 : 5;
  const profile = {
    version: 'actql-installed-kintone-source/0.1', connectorId: 'kintone', appId: '12',
    resource: 'inquiries', metadataResources: {'kintone:form:read': 'form'}, fieldCodes: fields.slice(1),
    metadataPath: join(configuration, metadataFile), siteProfilePath: join(configuration, siteFile),
    accountConfigurationWire: JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'fixture', entries: resources.map(resource => ({
        ...residentSourceFixturePermission(resource + '-read', resource, 'read'),
        principal: {any_of: ['operator']}, connection: {any_of: [connection]},
      }))}),
    queryAliases: [{name: 'kintone.inquiries', sourceRef: selected.source_ref,
      sourceViewContractCid: selected.source_view_contract_cid, schemaContractCid: selected.carrier_schema_contract_cid}],
    limits: {maxResponseBytes: 8192, maxTotalResponseBytes: 8192 * maxRequests, maxNodes: 2000, maxDepth: 20, maxFields: 16, maxNameUnits: 512,
      maxColumns: 8, maxCells: 64, maxTableRows: 16, maxValueNodes: 1000, maxValueDepth: 16,
      maxValueTextBytes: 8192, maxContractPairs: 100,
      maxCursorBytes: 4096, maxIdentityBytes: 8192, maxTargetBytes: 4096, maxRouteComponentBytes: 256,
      maxRowsWireBytes: 65536, maxRowsWireNodes: 2048, maxRowsWireDepth: 20, maxRequestBytes: 4096,
      maxRequests: probe?.maxRequests ?? maxRequests, maxPages: 2,
      perPage: 2, maxSecretBytes: 128,
      maxRows: scenario === 'row-limit-empty' || scenario === 'row-limit-extra' ? 2 : scenario === 'last-page-full' ? 4 : 3,
      maxDeclarationBytes: 200000, maxDeclarationNodes: 20000},
  };
  const account = await adoptHttpsSiteForTest({directory, artifactDirectory: runtime, environment: env, profile, siteFile,
    realization: 'row-source-acquired', sourceConnection: connection, resources, results: ['records'],
    cancellation: holdRecords !== undefined && scenario !== 'cancel-denied',
    site: {version: 'actql-installed-kintone-site/0.1', apiOrigin: provider.origin,
      credentialAuthorityId: 'kintone-fixture', credentialKeyId: 'key', credentialPrivateKeyPath,
      ...(probe?.siteCredential(credentialSecretPath) ?? {tokenEnvironment}), caPath: provider.caPath, environment: 'test',
      journalRoot: join(scratch.path, 'credential-journal'), namespaceId: 'kintone-fixture',
      siteGeneration: 1, siteKey: 'kintone-test', ...(guest ? {guestSpaceId: '5'} : {})},
    sourceInOperatorConfig: true,
    async prepareOperator(source) {
      const path = join(source, 'config.json');
      const config = JSON.parse(await readFile(path, 'utf8'));
      config.native.local.installation_files.push(metadataFile);
      config.native.local.installation_files.sort();
      await Promise.all([
        writeFile(path, canonicalJson(config)),
        writeFile(join(source, metadataFile), JSON.stringify({version: 'actql-kintone-record-metadata/0.1',
          connectorId: 'kintone', appId: '12', apiOrigin: provider.origin,
          formBody: Buffer.from(JSON.stringify(originalForm)).toString('base64')}), {flag: 'wx'}),
      ]);
    },
  });
  assert.deepEqual(provider.seen(), []);
  const observed = () => provider.seen().map(request => {
    assert.deepEqual(request.credentialHeaderNames, ['x-cybozu-api-token']);
    return request.pathname;
  });
  return {scratch, directory, configuration, account, observed, form, records, provider};
}

async function openSdk(directory: string, resolveSourceSecret = async () => token) {
  return connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, resolveSourceSecret}});
}

async function openHttpsSdk(t: TestContext, fixture: Awaited<ReturnType<typeof adopt>>,
  resolveSourceSecret = async () => token) {
  const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
    await import(pathToFileURL(resolveInstalled('@actql/local-node/http-host')).href);
  const tls = await fixtureCertificates(fixture.scratch.path);
  const previous = getCACertificates('default');
  const bearer = 'kintone-fixture-host-access';
  const host = await openInstalledRemoteHttpHost({directory: fixture.directory,
    authenticate: header => header === 'Bearer ' + bearer ? 'operator' : undefined,
    authorization: {principal: 'operator', connection: 'cli', realization: 'row-source-acquired',
      currentAccount: principal => principal === 'operator' ? fixture.account : undefined},
    resolveSourceSecret});
  const server = createServer({key: tls.key, cert: tls.cert}, host.handler);
  let stopped = false;
  const stop = async () => {
    if (stopped) return;
    try {
      if (server.listening) {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      }
      await host.close();
      stopped = true;
    } finally {
      setDefaultCACertificates(previous);
    }
  };
  t.after(stop);
  setDefaultCACertificates([...previous, tls.ca.toString('utf8')]);
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const endpoint = 'https://127.0.0.1:' + (server.address() as AddressInfo).port + '/';
  const client = await connect({mode: 'remote', endpoint, token: bearer, durability: 'durable'});
  return {client, stop, endpoint, bearer, tls};
}

function native(configuration: string, ...args: string[]) {
  return invoke(process.execPath, [cli,
    '--mode', 'local', '--config-root', configuration, '--config-file', 'config.json', ...args],
  {cwd: configuration, timeout: 30000, env: {...process.env, [tokenEnvironment]: token}});
}

testAdoptedHttpSourceContract({
  connector: 'Kintone', connect, program: sql, format: 'sql', result: 'records', secret: token,
  paths: ['/k/v1/app/form/fields.json', '/k/v1/records.json', '/k/v1/app/form/fields.json',
    '/k/v1/records.json', '/k/v1/app/form/fields.json'], firstPage: 1, secondPage: 3,
  assertRows: actual => assert.deepEqual(actual, expected),
  adopt: (t, probe) => adopt(t, 'exact', false, undefined, probe),
});

for (const {scenario, transport} of [
  {scenario: 'exact', transport: 'Local'},
  {scenario: 'exact', transport: 'HTTPS'},
  {scenario: 'row-limit-empty', transport: 'Local'},
] as const) {
  test(`Adopted Kintone ${transport} publishes ${scenario} rows and reads the same Run in a separate process`, async t => {
    const fixture = await adopt(t, scenario, scenario === 'row-limit-empty');
    const {directory, configuration, observed, form, records} = fixture;
    let resolutions = 0;
    const resolveSourceSecret = async () => ++resolutions === 1 ? token : 'foreign-app-token';
    const opened = transport === 'Local'
      ? {client: await openSdk(directory, resolveSourceSecret), stop: undefined}
      : await openHttpsSdk(t, fixture, resolveSourceSecret);
    const {client, stop} = opened;
    try {
      const before = await client.check(sql, {kind: 'text', scope: 'bound_input', format: 'sql'});
      assert(before.outcome === 'completed', JSON.stringify(before));
      assert.equal(before.report.verdict, 'verified');
      assert.deepEqual(observed(), []);
      assert.equal(resolutions, 0, 'opening and checking the adopted Source do not resolve credentials');
      const submission = client.newSubmission({nonce: 'kintone-adopted-sdk'});
      const execution = await client.startSource(sql, {format: 'sql', submissionRef: submission});
      const status = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30000)});
      assert.equal(status.status, 'succeeded', JSON.stringify(status));
      const result = execution.result('records');
      const wanted = scenario === 'exact' ? expected : expected.slice(0, 2);
      assert.deepEqual((await result.describe()).columns, columns);
      assert.deepEqual(await result.all(), wanted);
      assert.deepEqual(await result.all(), wanted);
      assert.deepEqual(observed(), [form, records, form, records, form]);
      const repeated = await client.startSource(sql, {format: 'sql', submissionRef: submission});
      assert.deepEqual(repeated.ref, execution.ref);
      assert.equal(resolutions, 1);
      await Promise.all([
        writeFile(join(configuration, 'sdk-run.json'), JSON.stringify(execution.ref), {flag: 'wx'}),
        writeFile(join(configuration, 'sdk-submission.json'), JSON.stringify(submission), {flag: 'wx'}),
      ]);
    } finally {
      try {await client.close();} finally {await stop?.();}
    }
    const running = native(configuration, 'read', '--ref-file', 'sdk-run.json', '--submission-ref-file', 'sdk-submission.json',
      '--result-name', 'records', '--attempt-id', 'kintone-sdk-cold-read', '--purpose', 'inspection',
      '--format', 'jsonl', '--max-output-bytes', '65536');
    assert.notEqual(running.child.pid, process.pid);
    const cold = await running;
    assert.deepEqual(cold.stdout.trimEnd().split('\n').map(line => JSON.parse(line)),
      scenario === 'exact' ? expected : expected.slice(0, 2));
    assert.deepEqual(observed(), [form, records, form, records, form]);
    fixture.scratch.passed();
  });
}

const rejected = [
  {scenario: 'form-denied', forms: 0, pages: 0},
  {scenario: 'form-drift', forms: 2, pages: 1, code: 'ACTQL_E_SOURCE_INVALID_RESPONSE'},
  {scenario: 'duplicate-id', forms: 2, pages: 2, code: 'ACTQL_E_SOURCE_INVALID_RESPONSE'},
  {scenario: 'last-request', forms: 2, pages: 2, code: 'ACTQL_E_EXECUTION_LIMIT'},
  {scenario: 'last-page-full', forms: 3, pages: 2, code: 'ACTQL_E_EXECUTION_LIMIT'},
  {scenario: 'row-limit-extra', forms: 2, pages: 2, code: 'ACTQL_E_SOURCE_ROW_LIMIT'},
  {scenario: 'lost-page', forms: 1, pages: 1, code: 'ACTQL_E_SOURCE_READ_UNAVAILABLE'},
  {scenario: 'provider-denied', forms: 1, pages: 1, code: 'ACTQL_E_SOURCE_HTTP_REJECTED'},
] as const;

for (const refusal of rejected) {
  const {scenario, forms, pages} = refusal;
  test(`Adopted Kintone refuses ${scenario} and stops the original read`, async t => {
    const {scratch, directory, observed, form, records} = await adopt(t, scenario);
    const client = await openSdk(directory);
    try {
      const submissionRef = client.newSubmission({nonce: 'kintone-adopted-refusal'});
      const execution = await client.startSource(sql, {format: 'sql', submissionRef});
      const status = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30000)});
      assert.equal(status.status, 'failed', JSON.stringify(status));
      assert.equal(status.result_available, false);
      assert.equal(status.control?.physical_stop, 'confirmed');
      if ('code' in refusal) assert.equal(status.terminal_error?.code, refusal.code);
      assert.equal(observed().filter(path => path === form).length, forms);
      assert.equal(observed().filter(path => path === records).length, pages);
      await assert.rejects(execution.result('records').all(), {code: 'ResultUnavailable'});
      const repeated = await client.startSource(sql, {format: 'sql', submissionRef});
      assert.deepEqual(repeated.ref, execution.ref);
      assert.deepEqual(await repeated.status(), status);
      assert.equal(observed().length, forms + pages);
    } finally {
      await client.close();
    }
    scratch.passed();
  });
}

test('Adopted Kintone returns the failed Run for an unresolved credential on first submission', async t => {
  const {scratch, directory, configuration, observed} = await adopt(t, 'exact');
  assert.equal(process.env[tokenEnvironment], undefined);
  const client = await connect({mode: 'local', durability: 'durable', installation: {directory}});
  const submissionRef = client.newSubmission({nonce: 'kintone-unresolved-credential'});
  let original: import('@actql/sdk').RunReference;
  try {
    const execution = await client.startSource(sql, {format: 'sql', submissionRef});
    original = execution.ref;
    const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30000)});
    assert.equal(state.status, 'failed');
    assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_CREDENTIAL_DENIED');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    const repeated = await client.startSource(sql, {format: 'sql', submissionRef});
    assert.deepEqual(repeated.ref, execution.ref);
    assert.deepEqual(await repeated.status(), state);
    await writeFile(join(configuration, 'submission.json'), JSON.stringify(submissionRef), {flag: 'wx'});
    await writeFile(join(configuration, 'run.json'), JSON.stringify(execution.ref), {flag: 'wx'});
  } finally {
    await client.close();
  }
  const cold = native(configuration, 'status', '--ref-file', 'run.json', '--submission-ref-file', 'submission.json', '--json');
  assert.notEqual(cold.child.pid, process.pid);
  const {ref, submissionRef: retained, state: saved} = JSON.parse((await cold).stdout);
  assert.deepEqual(ref, original);
  assert.deepEqual(retained, submissionRef);
  assert.equal(saved.status, 'failed');
  assert.equal(saved.terminal_error?.code, 'ACTQL_E_SOURCE_CREDENTIAL_DENIED');
  assert.equal(saved.control?.physical_stop, 'confirmed');
  assert.equal(saved.result_available, false);
  assert.deepEqual(observed(), []);
  scratch.passed();
});

test('Adopted Kintone refuses missing Records permission before Run admission', async t => {
  const {scratch, directory, configuration, observed} = await adopt(t, 'records-denied');
  const client = await openSdk(directory);
  const problem = {code: 'ACTQL_E_ACCOUNT_NO_MATCH', classification: 'operation_failed'};
  const submissionRef = client.newSubmission({nonce: 'kintone-records-denied'});
  try {
    const submit = () => client.startSource(sql, {format: 'sql', submissionRef});
    await assert.rejects(submit(), {code: 'SubmissionPreparationFailed'});
    const first = await client.lookupSubmission(submissionRef);
    assert.equal(first.kind, 'preparation_failed');
    assert.deepEqual(first.submissionRef, submissionRef);
    assert.deepEqual(first.problem, problem);
    assert.deepEqual(observed(), []);
    await assert.rejects(submit(), {code: 'SubmissionPreparationFailed'});
    assert.deepEqual(await client.lookupSubmission(submissionRef), first);
    await writeFile(join(configuration, 'denied-submission.json'), JSON.stringify(submissionRef), {flag: 'wx'});
  } finally {
    await client.close();
  }
  const running = native(configuration, 'lookup-submission', '--submission-ref-file', 'denied-submission.json');
  assert.notEqual(running.child.pid, process.pid);
  const cold = JSON.parse((await running).stdout);
  assert.equal(cold.phase, 'preparation_failed');
  assert.deepEqual(cold.problem, problem);
  assert.equal(cold.ref, undefined);
  assert.deepEqual(observed(), []);
  t.diagnostic(JSON.stringify({phase: cold.phase, problem: cold.problem, coldLookup: true, sends: observed().length}));
  scratch.passed();
});

test('Adopted Kintone cancels the held original Records page without publishing or requesting another page', async t => {
  const entered = Promise.withResolvers<void>(), release = Promise.withResolvers<void>();
  const fixture = await adopt(t, 'exact', false, async () => {
    entered.resolve();
    await release.promise;
  });
  const {directory, observed, form, records, scratch} = fixture;
  const client = await openSdk(directory);
  const signal = AbortSignal.timeout(30000);
  const submissionRef = client.newSubmission({nonce: 'kintone-adopted-cancel'});
  const submitted = client.startSource(sql, {format: 'sql', submissionRef, signal});
  try {
    await Promise.race([entered.promise, submitted.then(() => entered.promise),
      new Promise<never>((_, reject) => signal.addEventListener('abort', () => reject(signal.reason), {once: true}))]);
    const accepted = await client.lookupSubmission(submissionRef, {signal});
    assert.equal(accepted.kind, 'ready');
    const run = await client.attach(accepted.admission.ref, {signal});
    const active = await run.status({signal});
    assert.equal(active.status, 'running');
    assert.notEqual(active.control?.physical_stop, 'confirmed');
    assert.deepEqual(observed(), [form, records]);
    const cancellationStarted = performance.now();
    assert.equal((await run.cancel({signal})).kind, 'accepted');
    const cancellationAccepted = performance.now();
    const terminal = await run.wait({until: 'terminal', signal});
    t.diagnostic(JSON.stringify({cancelToAcceptedMs: cancellationAccepted - cancellationStarted,
      acceptedToPhysicalStopMs: performance.now() - cancellationAccepted,
      providerReplyStillHeld: true, requests: observed().length}));
    assert.equal(terminal.status, 'cancelled', JSON.stringify(terminal));
    assert.equal(terminal.control?.physical_stop, 'confirmed');
    assert.deepEqual((await submitted).ref, run.ref);
    await assert.rejects(run.result('records').all(), {code: 'ResultUnavailable'});
    assert.deepEqual(observed(), [form, records]);
  } finally {
    release.resolve();
    await Promise.allSettled([submitted]);
    await client.close();
  }
  scratch.passed();
});

for (const authorized of [true, false]) {
  test(`Adopted HTTPS Native CLI ${authorized ? 'cancels' : 'cannot cancel'} a held Kintone Records response`, async t => {
    const entered = Promise.withResolvers<void>(), release = Promise.withResolvers<void>();
    const fixture = await adopt(t, authorized ? 'exact' : 'cancel-denied', false, async () => {
      entered.resolve();
      await release.promise;
    });
    const {observed, form, records, scratch} = fixture;
    const {client, stop, endpoint, bearer, tls} = await openHttpsSdk(t, fixture);
    const directory = scratch.path;
    const signal = AbortSignal.timeout(30000);
    let submitted: ReturnType<typeof client.startSource> | undefined;
    let verifyContinuedRun: (() => Promise<void>) | undefined;
    try {
      const manifest = JSON.parse(await readFile(join(runtime, nativeArtifact.localRuntime.path), 'utf8')) as
        {libraries: {role: string; path: string}[]};
      const httpLibrary = manifest.libraries.find(library => library.role === 'model-http');
      assert(httpLibrary);
      await Promise.all([
        writeFile(join(directory, 'connection.json'), JSON.stringify({mode: 'remote', owner: 'remote',
          durability: 'durable', consentRefs: [], runners: []}), {flag: 'wx'}),
        writeFile(join(directory, 'bearer.txt'), bearer + '\n', {flag: 'wx', mode: 0o600}),
      ]);
      const connectionArgs = ['--mode', 'remote', '--endpoint', endpoint,
        '--connection-root', directory, '--connection-file', 'connection.json',
        '--token-root', directory, '--token-file', 'bearer.txt',
        '--http-library', join(runtime, httpLibrary.path), '--ca', tls.caPath,
        '--cert', join(directory, 'resource.crt'), '--key', join(directory, 'resource.key')];
      const command = (...args: string[]) =>
        invoke(process.execPath, [cli, ...connectionArgs, ...args], {cwd: directory, timeout: 12000, signal});
      const submissionRef = client.newSubmission({nonce: 'kintone-https-native-cancel'});
      const pending = client.startSource(sql, {format: 'sql', submissionRef, signal});
      submitted = pending;
      await Promise.race([entered.promise, pending.then(() => assert.fail('Records was not held')),
        new Promise<never>((_, reject) => signal.addEventListener('abort', () => reject(signal.reason), {once: true}))]);
      const accepted = await client.lookupSubmission(submissionRef, {signal});
      assert.equal(accepted.kind, 'ready');
      const run = await client.attach(accepted.admission.ref, {signal});
      const active = await run.status({signal});
      assert.equal(active.status, 'running');
      assert.equal(active.control?.physical_stop, 'unknown');
      assert(active.control);
      const refArgs = ['--ref-file', 'run.json'];
      await writeFile(join(directory, 'run.json'), JSON.stringify(run.ref), {flag: 'wx'});
      const liveStatus = command('status', ...refArgs);
      assert.notEqual(liveStatus.child.pid, process.pid);
      assert.equal(JSON.parse((await liveStatus).stdout).run_id, active.run_id);
      const cancelArgs = [...refArgs, '--cancel-id', 'kintone-native-cancel',
        '--expected-revision', String(active.control.revision)];
      const cancellation = command('cancel', ...cancelArgs, '--operation-attempt-id', 'kintone-native-attempt');
      assert.notEqual(cancellation.child.pid, liveStatus.child.pid);
      const reply = JSON.parse((await cancellation).stdout);
      if (authorized) {
        assert.equal(reply.kind, 'accepted');
        assert.equal(reply.cancellation.kind, 'accepted');
        assert.deepEqual(reply.cancellation.ref, run.ref);
        const terminal = await run.wait({until: 'terminal', signal});
        assert.equal(terminal.run_id, active.run_id);
        assert.equal(terminal.status, 'cancelled');
        assert.equal(terminal.control?.physical_stop, 'confirmed');
        assert.deepEqual((await pending).ref, run.ref);
        await assert.rejects(run.result('records').all(), {code: 'ResultUnavailable'});
        const lookup = JSON.parse((await command('lookup-cancellation', ...cancelArgs)).stdout);
        assert.equal(lookup.kind, 'found');
        assert.deepEqual(lookup.cancellation, reply.cancellation);
      } else {
        assert.equal(reply.kind, 'refused');
        assert.equal(reply.reason, 'authorization');
        assert.equal(reply.guarantee, 'attempt_uncommitted_unconsumed');
        const live = await run.status({signal});
        assert.equal(live.run_id, active.run_id);
        assert.equal(live.status, 'running');
        assert.deepEqual(live.control, active.control);
        assert.equal(live.result_available, false);
        verifyContinuedRun = async () => {
          assert.deepEqual((await pending).ref, run.ref);
          const terminal = await run.wait({until: 'terminal', signal});
          assert.equal(terminal.run_id, active.run_id);
          assert.equal(terminal.status, 'succeeded');
          assert.deepEqual(await run.result('records').all(), expected);
          assert.deepEqual(observed(), [form, records, form, records, form]);
        };
      }
      assert.deepEqual(observed(), [form, records]);
    } finally {
      release.resolve();
      try {
        if (verifyContinuedRun) await verifyContinuedRun();
        else if (submitted) await Promise.allSettled([submitted]);
      } finally {
        try {await client.close();} finally {await stop();}
      }
    }
    scratch.passed();
  });
}

test('Adopted Kintone Native Whole source publishes the same rows for cold SDK reads', async t => {
  const fixture = await adopt(t, 'exact');
  const {configuration, directory, observed, form, records} = fixture;
  const request = 'kintone-adopted-cli';
  const submission = await native(configuration, 'new-submission', '--request-id', request);
  const program = {version: 'actql/0.1', id: request,
    stages: [{id: 'read', inputs: {remote: {connector: 'kintone', resource: 'inquiries'}},
      steps: [{select: fields, as: 'selected'}],
      results: {records: {from: 'selected', fields}}}],
    results: {records: {from: {stage: 'read', result: 'records'}}}};
  await Promise.all([
    writeFile(join(configuration, 'cli-submission.json'), submission.stdout, {flag: 'wx'}),
    writeFile(join(configuration, 'kintone.json'), JSON.stringify(program), {flag: 'wx'}),
  ]);
  const started = native(configuration, 'run', '--program-file', 'kintone.json', '--format', 'aql-json',
    '--json', '--submission-ref-file', 'cli-submission.json', '--request-id', request,
    '--operation-attempt-id', 'kintone-cli-read');
  assert.notEqual(started.child.pid, process.pid);
  await started;
  const original = JSON.parse((await native(configuration, 'lookup-submission',
    '--submission-ref-file', 'cli-submission.json')).stdout);
  assert.equal(original.phase, 'ready');
  assert.deepEqual(observed(), [form, records, form, records, form]);
  const client = await openSdk(directory);
  try {
    const cold = await client.attach(original.ref);
    assert.deepEqual(cold.ref, original.ref);
    assert.equal((await cold.status()).status, 'succeeded');
    assert.deepEqual(await cold.result('records').all(), expected);
    assert.deepEqual(observed(), [form, records, form, records, form]);
  } finally {
    await client.close();
  }
  fixture.scratch.passed();
});

test('an adopted Kintone UPDATE uses the original approval and reads the saved Result in a separate CLI process', async t => {
  const authored = await readAuthoredCase(fileURLToPath(new URL(
    '../../../../scripts/fixtures/kintone-approval/case.json', import.meta.url)));
  assert(authored.fixture);
  const {provider, source: authoredSource, write, metadata} = kintoneApprovalInstallation(authored.fixture.seed);
  const scratch = await createOwnedScratch({parent: new URL('../../../../_build/', import.meta.url).pathname,
    prefix: 'adopted-kintone-effect-', label: 'Adopted Kintone UPDATE'});
  const home = join(scratch.path, 'operator');
  const homeConfiguration = join(home, '.config', 'actql');
  await mkdir(homeConfiguration, {recursive: true, mode: 0o700});
  await writeFile(join(homeConfiguration, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
  const previousHome = process.env.HOME;
  process.env.HOME = home;
  t.after(() => {
    if (previousHome === undefined) delete process.env.HOME;
    else process.env.HOME = previousHome;
  });
  const api = await openHttpsExchangeFixture(t, {credential: {name: 'x-cybozu-api-token', value: token},
    routes: provider.routes});
  // A failed scratch check can throw. Register it after the TLS server return.
  t.after(() => { scratch.close(); });
  const directory = join(scratch.path, 'host');
  const configuration = join(directory, 'source');
  const name = (file: string) => 'kintone-' + file + '.json';
  const file = (kind: string) => join(configuration, name(kind));
  const env = await kintoneCheckEnvironment(local, 'update');
  const view = JSON.parse(env).schema_snapshots.find((entry: {source_ref: string}) =>
    entry.source_ref === 'connector://kintone/inquiries#records');
  assert(view);
  const issuer = 'kintone-update-fixture-key';
  const principal = 'operator';
  const attestation = 'key/initial-host-attestation';
  const key = join(scratch.path, 'credential.key');
  await writeFile(key, generateKeyPairSync('ed25519').privateKey.export({format: 'pem', type: 'pkcs8'}),
    {mode: 0o600, flag: 'wx'});
  const {appId, resource, fieldCodes} = authoredSource;
  const profile = {
    version: 'actql-installed-kintone-source/0.1', connectorId: 'kintone', appId, resource, fieldCodes,
    siteProfilePath: file('site'), metadataPath: file('form'),
    metadataResources: {'kintone:form:read': 'form'}, accountConfigurationWire: '{}',
    queryAliases: [{name: 'kintone.inquiries', sourceRef: view.source_ref,
      sourceViewContractCid: view.source_view_contract_cid, schemaContractCid: view.carrier_schema_contract_cid}],
    // Bound the small mock form and row documents independently of the bulk source fixture.
    limits: {...authoredSource.limits, maxResponseBytes: 4096, maxNodes: 512,
      maxValueNodes: 512, maxValueTextBytes: 4096, maxDeclarationNodes: 512, maxDeclarationBytes: 8192,
      maxTotalResponseBytes: 98304, maxCursorBytes: 4096,
      maxIdentityBytes: 8192, maxTargetBytes: 4096, maxRouteComponentBytes: 256,
      maxRowsWireBytes: 65536, maxRowsWireNodes: 2048, maxRowsWireDepth: 32},
  };
  const originalFormWire = canonicalJson({...metadata, connectorId: 'kintone', apiOrigin: api.origin});
  await adoptHttpsSiteForTest({
    directory, artifactDirectory: runtime, environment: env, profile, siteFile: name('site'),
    sourceConnection: connection, principal, sourceInOperatorConfig: true, initializeSigning: true,
    realization: 'row-source-acquired', resources: ['form', resource], results: [authored.effect.resultName],
    site: {version: 'actql-installed-kintone-site/0.1', apiOrigin: api.origin, caPath: api.caPath,
      credentialAuthorityId: issuer, credentialKeyId: 'kintone-key', credentialPrivateKeyPath: key,
      namespaceId: 'kintone-approval', environment: 'test', siteGeneration: 1, siteKey: 'kintone-update',
      tokenEnvironment, journalRoot: join(scratch.path, 'credential-journal')},
    selectedConfiguration: {
      [name('form')]: originalFormWire,
      [name('effect-form')]: originalFormWire,
    },
    async prepareOperator(source) {
      const configPath = join(source, 'config.json'), accountPath = join(source, 'account.json');
      const [config, account] = await Promise.all([configPath, accountPath].map(path => readFile(path, 'utf8').then(JSON.parse)));
      const permission = residentSourceFixturePermission;
      account.entries = [...account.entries,
        {...permission('kintone-update', resource, 'effect'), connection: {any_of: [connection]}, outcome: 'delegate'},
        permission('effect-issuer', 'credential/' + issuer, 'issue'), permission('approve', 'run', 'resolve'),
        permission('host-attestation', attestation, 'sign')].sort((left, right) => left.entry_id.localeCompare(right.entry_id));
      const accountWire = canonicalJson(account);
      const readProfile = {...profile, accountConfigurationWire: accountWire};
      config.native.source.profile_wire = JSON.stringify(readProfile);
      const effectSource = JSON.stringify({...readProfile, metadataPath: file('effect-form')});
      const selection = config.native.local;
      selection.effect_http_installation = {profile_file: name('effect'), site_file: name('site'),
        publication_file: name('effect-form'), issuer_file: name('issuer')};
      selection.initial_host_signing = {principal, connection: 'cli', resource: attestation};
      selection.effect_review_readers = [principal];
      selection.installation_files.push(name('effect'), name('source'), name('issuer'), 'host.json');
      selection.installation_files.sort();
      const effect = {version: 'actql-installed-kintone-effect/0.1', connectorId: 'kintone',
        sourceProfilePath: file('source'), writes: [write]};
      const issue = {version: 'actql-config/0.1', native: {credential_issuer: {
        enabled: true, issuer_authority: issuer, principal, connection: 'cli',
        max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z',
      }}};
      await Promise.all([
        writeFile(accountPath, accountWire), writeFile(configPath, canonicalJson(config)),
        writeFile(file('source'), effectSource), writeFile(file('effect'), canonicalJson(effect)),
        writeFile(file('issuer'), canonicalJson(issue)),
      ]);
    },
  });
  assert.deepEqual(api.seen(), []);
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {
    directory, resolveSourceSecret: async () => token, resolveEffectSecret: async () => token,
  }});
  const submissionRef = client.newSubmission({nonce: 'adopted-kintone-update'});
  const {held, ref} = await (async () => {
    try {
      const {document, format, parameters, parameterDeclarations} = authored.effect;
      const execution = await client.startSource(document, {format, parameters, parameterDeclarations, submissionRef,
        stopBefore: 'commit'});
      const held = await execution.wait({signal: AbortSignal.timeout(15000)});
      assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
      assert.equal(held.checkpoint?.kind, 'effect_set');
      const requestsBeforeReview = api.seen().length;
      const {items} = await client.checkpoints({checkpointId: held.checkpoint!.checkpoint_id});
      assert.equal(items.length, 1);
      const review = await client.reviewCheckpoint(items[0]);
      checkReview(JSON.parse(Buffer.from(review.bytes).toString('utf8')), items[0], execution.ref, authored.review);
      assert.equal(api.seen().length, requestsBeforeReview);
      return {held, ref: execution.ref};
    } finally { await client.close(); }
  })();
  const signingRows = () => {
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      return database.prepare(`
        SELECT record_key, revision, namespace,
               json_extract(CAST(body AS TEXT), '$.run_id') AS run_id,
               json_extract(CAST(body AS TEXT), '$.checkpoint_id') AS checkpoint_id,
               json_extract(CAST(body AS TEXT), '$.decision') AS decision
        FROM actql_records
        WHERE namespace IN ('client_local_signing_candidate_originals', 'client_local_signing_result_originals')
        ORDER BY record_key, namespace
      `).all();
    } finally { database.close(); }
  };
  assert.deepEqual(signingRows(), []);
  const before = provider.snapshot();
  assert.equal(api.seen().filter(request => request.method === 'PUT').length, 0);
  assert.equal(before.writes, 0);
  assert.deepEqual({id: before.target?.id, name: before.target?.name}, authored.fixture.expected.before.target);
  const approval = native(configuration, 'approve', held.checkpoint!.checkpoint_id, '--wait', '--json');
  assert.ok(approval.child.pid);
  assert.notEqual(approval.child.pid, process.pid);
  const approved = JSON.parse((await approval).stdout);
  assert.equal(approved.run_id, held.run_id);
  assert.equal(approved.status, 'succeeded', JSON.stringify(approved));
  const signed = signingRows();
  const candidates = signed.filter(row => row.namespace === 'client_local_signing_candidate_originals');
  const results = signed.filter(row => row.namespace === 'client_local_signing_result_originals');
  assert.deepEqual(results.map(row => row.record_key), candidates.map(row => row.record_key));
  assert.deepEqual(candidates.filter(row => row.decision !== null)
    .map(row => [row.run_id, row.checkpoint_id, row.decision]), [[held.run_id, held.checkpoint!.checkpoint_id, 'approved']]);
  const sent = api.seen();
  assert.equal(sent.filter(request => request.method === 'PUT' && request.pathname === '/k/v1/records.json').length, 1);
  for (const request of sent) {
    assert.equal(request.authorized, true);
    assert.deepEqual(request.credentialHeaderNames, ['x-cybozu-api-token']);
  }
  const actual = provider.snapshot();
  assert.equal(actual.writes, 1);
  const expected = authored.fixture.expected.after;
  assert.deepEqual({id: actual.target?.id, name: actual.target?.name}, expected.target);
  assert.deepEqual({id: actual.control.id, name: actual.control.name}, expected.control);

  await Promise.all([
    writeFile(join(configuration, 'original-run.json'), canonicalJson(ref), {flag: 'wx'}),
    writeFile(join(configuration, 'original-submission.json'), canonicalJson(submissionRef), {flag: 'wx'}),
  ]);
  const cold = native(configuration, 'read', '--ref-file', 'original-run.json',
    '--submission-ref-file', 'original-submission.json', '--result-name', authored.effect.resultName,
    '--purpose', 'inspection', '--format', 'jsonl', '--attempt-id', 'kintone-update-cold-read', '--max-output-bytes', '65536');
  assert.ok(cold.child.pid);
  assert.notEqual(cold.child.pid, approval.child.pid);
  assert.notEqual(cold.child.pid, process.pid);
  assert.deepEqual((await cold).stdout.trimEnd().split('\n').map(line => JSON.parse(line)), authored.effect.expectedRows);
  assert.equal(api.seen().length, sent.length);
  assert.deepEqual(signingRows(), signed);
  scratch.passed();
});
