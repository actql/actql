import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {performance} from 'node:perf_hooks';
import test, {type TestContext} from 'node:test';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {RunReference, RunState} from '@actql/sdk';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {residentSourceFixturePermission} from '../../../../scripts/test-native-local-source-result.mjs';
import {testAdoptedHttpSourceContract, type AdoptedHttpSourceProbe}
  from '../../../../scripts/fixtures/adopted-http-source-contract.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {notionUsersConfiguration, notionUsersProgram, notionUsersProvider}
  from '../../../../scripts/fixtures/external-rest/notion-users.fixture.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {notionUsersEnvironment} from './notion-users-environment.fixture.mjs';

const consumer = process.env.ACTQL_TEST_NOTION_CONSUMER;
assert(consumer);
const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(binary);
const runtime = dirname(dirname(binary));
const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const local = new URL('.', pathToFileURL(resolveInstalled('@actql/local-node')));
const {connect}: typeof import('@actql/node') = await import(pathToFileURL(resolveInstalled('@actql/node')).href);
const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
const invoke = promisify(execFile);
const connection = 'notion:workspace';

function assertSucceeded(state: RunState) {
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.terminal_error, undefined);
}

async function adoptNotion(t: TestContext, permitted: boolean, probe?: AdoptedHttpSourceProbe) {
  const [nativeArtifact, sdkArtifact, environment] = await Promise.all([
    readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
    readFile(new URL('_build/local-runtime/artifact.json', local), 'utf8').then(JSON.parse),
    notionUsersEnvironment(),
  ]);
  assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
  assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-notion-adopted-', label: 'Adopted Notion users'});
  const scans = [notionUsersProvider(), notionUsersProvider()] as const;
  const rateLimited: {path: string; at: number}[] = [];
  let finishedScans = 0;
  const provider = await openHttpsExchangeFixture(t, {credential: probe?.credential(), routes: [
    {method: 'GET', pathname: '/v1/users', handle(request) {
      assert(request.authorized);
      assert.equal(request.headers['notion-version'], '2026-03-11');
      const scan = scans[finishedScans];
      assert(request.path !== undefined && scan !== undefined);
      if (!probe && scan.requests().length === 1) {
        const rejected = rateLimited[finishedScans];
        if (rejected === undefined) {
          rateLimited.push({path: request.path, at: performance.now()});
          return {status: 429, headers: {'retry-after': '1'}, body: {object: 'error', code: 'rate_limited'}};
        }
        assert.equal(request.path, rejected.path);
        assert(performance.now() - rejected.at >= 950, 'the repeated cursor waited for Retry-After');
      }
      const target = request.path;
      const page = () => {
        const reply = scan.handle({method: 'GET', target});
        if (scan.requests().length === 2) finishedScans++;
        return {status: reply.statusCode, body: JSON.parse(reply.body)};
      };
      return probe ? probe.page('results', page) : page();
    }},
  ]});
  const assertScan = (index: 0 | 1) => {
    const [first, rejected, repeated] = provider.seen().slice(index * 3, (index + 1) * 3);
    assert(first && rejected && repeated);
    assert.equal(rejected.path, repeated.path);
    scans[index].assertRequests([first, repeated]);
  };
  const directory = join(scratch.path, 'host');
  const configuration = join(directory, 'source');
  const credentialPrivateKeyPath = join(scratch.path, 'authority.key');
  const credentialSecretPath = join(scratch.path, 'provider-secret');
  const key = generateKeyPairSync('ed25519').privateKey;
  await Promise.all([
    writeFile(credentialPrivateKeyPath, key.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600, flag: 'wx'}),
    writeFile(credentialSecretPath, 'notion-fixture-secret', {mode: 0o600, flag: 'wx'}),
  ]);
  const entry = residentSourceFixturePermission('users-read', 'users', 'read');
  const accountConfigurationWire = JSON.stringify({version: 'actql-execution-account-config/0.1',
    account_id: 'fixture', entries: [{...entry, principal: {any_of: ['operator']}, connection: {any_of: [connection]}}]});
  const {files} = notionUsersConfiguration({
    accountConfigurationWire, paths: {project: configuration,
      credentialJournal: join(scratch.path, 'credential-journal'), state: directory},
    resourceHttps: provider, keys: {credentialAuthority: {privateKeyPath: credentialPrivateKeyPath}},
    scenario: {id: 'adopted-notion'},
  }, {connectorId: 'workspace'});
  await adoptHttpsSiteForTest({directory, artifactDirectory: runtime, environment, profile: {...files['notion-source.json'], limits: {...files['notion-source.json'].limits,
      maxRequests: probe?.maxRequests ?? files['notion-source.json'].limits.maxRequests}},
    site: {...files['notion-site.json'], ...(probe?.siteCredential(credentialSecretPath) ?? {credentialSecretPath})}, siteFile: 'notion-site.json',
    realization: 'row-source-acquired', sourceConnection: connection, resources: permitted ? ['users'] : [], results: ['rows']});
  return {nativeArtifact, scratch, directory, configuration, provider, scans, assertScan};
}

const expectedProvider = notionUsersProvider();
testAdoptedHttpSourceContract({
  connector: 'Notion', connect, program: JSON.stringify(notionUsersProgram('workspace')),
  format: 'json', result: 'rows', secret: 'notion-fixture-secret', paths: expectedProvider.targets,
  firstPage: 0, secondPage: 1, assertRows: expectedProvider.assertRows,
  adopt: (t, probe) => adoptNotion(t, true, probe),
});

test('Adopted Notion users cannot dispatch an unregistered Database, Page or Property read', async t => {
  const {scratch, directory, provider} = await adoptNotion(t, true);
  {
    await using client = await connect({mode: 'local', owner: 'local', installation: {directory}});
    for (const resource of ['database', 'page', 'property']) {
      const program = notionUsersProgram('workspace');
      program.stages[0]!.inputs.users.resource = resource;
      const submissionRef = client.newSubmission({nonce: 'unregistered-' + resource});
      const checked = await client.check(program, {kind: 'program', scope: 'bound_input'});
      assert.ok('report' in checked);
      assert.equal(checked.report.verdict, 'undetermined');
      assert.deepEqual(checked.report.coverage.unresolved,
        [{boundary: 'source_resolution', reason: 'unresolved_protected'}]);
      assert.deepEqual(checked.report.reasons, []);
      assert.deepEqual(provider.seen(), []);
      // The public transport cannot attest a definitive refusal for a protected source.
      await assert.rejects(client.startSource(JSON.stringify(program), {format: 'json', submissionRef}),
        {code: 'SubmissionUnknown'});
      const observed = await client.lookupSubmission(submissionRef);
      assert.equal(observed.kind, 'unresolvable');
      assert.equal('ref' in observed, false);
      assert.deepEqual(provider.seen(), []);
    }
  }
  scratch.passed();
});

for (const permitted of [true, false]) {
  test(`Adopted Notion users ${permitted ? 'retries the same page on CLI and SDK and reads it after cold reopen' : 'refuses the missing grant on CLI and SDK before HTTP'}`, async t => {
    const {nativeArtifact, scratch, directory, configuration, provider, scans, assertScan} =
      await adoptNotion(t, permitted);
    const native = (...args: string[]) => invoke(process.execPath, [cli, '--mode', 'local',
      '--config-root', configuration, '--config-file', 'config.json', ...args],
    {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});
    const requestId = 'notion-cli';
    const original = await native('new-submission', '--request-id', requestId);
    await writeFile(join(configuration, 'cli-submission.json'), original.stdout, {flag: 'wx'});
    await writeFile(join(configuration, 'users.json'), JSON.stringify({...notionUsersProgram('workspace'), id: requestId}), {flag: 'wx'});
    const run = native('run', '--program-file', 'users.json', '--format', 'aql-json', '--json',
      '--submission-ref-file', 'cli-submission.json', '--request-id', requestId, '--operation-attempt-id', 'notion-cli-read');
    assert.notEqual(run.child.pid, process.pid);
    if (permitted) await run;
    else await assert.rejects(run, {code: 1});
    const lookup = JSON.parse((await native('lookup-submission', '--submission-ref-file', 'cli-submission.json')).stdout);
    assert.equal(lookup.phase, permitted ? 'ready' : 'preparation_failed');
    let sdkOriginal: {ref: RunReference; state: RunState} | undefined;
    {
      await using client = await connect({mode: 'local', owner: 'local', installation: {directory}});
      const sdkSubmission = client.newSubmission({nonce: 'notion-sdk'});
      const program = JSON.stringify({...notionUsersProgram('workspace'), id: 'notion-sdk'});
      if (permitted) {
        const cold = await client.attach(lookup.ref as RunReference);
        assert.deepEqual(cold.ref, lookup.ref);
        assertSucceeded(await cold.status());
        scans[0].assertRows(await cold.result('rows').all());
        assertScan(0);
        assert.equal(provider.seen().length, 3);

        const execution = await client.startSource(program, {format: 'json', submissionRef: sdkSubmission});
        const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
        assertSucceeded(state);
        sdkOriginal = {ref: execution.ref, state};
        scans[1].assertRows(await execution.result('rows').all());
        await writeFile(join(configuration, 'sdk-run.json'), JSON.stringify(execution.ref), {flag: 'wx'});
        await writeFile(join(configuration, 'sdk-submission.json'), JSON.stringify(sdkSubmission), {flag: 'wx'});
      } else {
        const problem = {code: 'ACTQL_E_ACCOUNT_NO_MATCH', classification: 'operation_failed'};
        assert.deepEqual(lookup.problem, problem);
        assert.equal(lookup.ref, undefined);
        const rejected = client.startSource(program, {format: 'json', submissionRef: sdkSubmission});
        await assert.rejects(rejected, {code: 'SubmissionPreparationFailed'});
        const observed = await client.lookupSubmission(sdkSubmission);
        assert.equal(observed.kind, 'preparation_failed');
        assert.deepEqual(observed.problem, problem);
      }
    }
    if (permitted) {
      const input = ['--ref-file', 'sdk-run.json', '--submission-ref-file', 'sdk-submission.json'];
      const cold = JSON.parse((await native('status', ...input, '--json')).stdout);
      assert(sdkOriginal);
      assert.deepEqual(cold.ref, sdkOriginal.ref);
      assert.equal(cold.state.run_id, sdkOriginal.state.run_id);
      assertSucceeded(cold.state);
      const delivery = await native('read', ...input, '--result-name', 'rows', '--attempt-id', 'notion-sdk-cold-read',
        '--purpose', 'inspection', '--format', 'jsonl', '--max-output-bytes', '65536');
      scans[1].assertRows(delivery.stdout.trimEnd().split('\n').map(line => JSON.parse(line)));
      assertScan(1);
      assert.equal(provider.seen().length, 6);
    } else assert.deepEqual(provider.seen(), []);
    scratch.passed();
  });
}

test('Notion adopts the documented connection and preserves its original Result for the CLI', async t => {
  const documentation = await readFile(new URL('../../../../docs/connectors/notion.md', import.meta.url), 'utf8');
  const setup = documentation.split('## Setup\n')[1]?.match(/```json\n([\s\S]+?)```/u);
  assert(setup);
  const {notion: connection} = JSON.parse(`{${setup[1]}}`);
  assert.equal(connection.connector, 'notion');
  const variable = connection.credentials.token.env;
  assert.equal(variable, 'NOTION_TOKEN');
  const token = 'notion-project-secret';
  const previous = process.env[variable];
  process.env[variable] = token;
  t.after(() => {
    if (previous === undefined) delete process.env[variable];
    else process.env[variable] = previous;
  });

  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-notion-project-',
    label: 'Notion documented connection'});
  const directory = join(scratch.path, 'store');
  const scan = notionUsersProvider([100, 100]);
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: `Bearer ${token}`},
    routes: [{method: 'GET', pathname: '/v1/users', handle(request) {
      assert(request.authorized && request.path);
      assert.equal(request.headers['notion-version'], '2026-03-11');
      const reply = scan.handle({method: 'GET', target: request.path});
      return {status: reply.statusCode, body: JSON.parse(reply.body)};
    }}],
  });
  t.after(() => scratch.close());
  await Promise.all([
    writeFile(join(scratch.path, 'actql.config.json'), JSON.stringify({
      version: 'actql-config/0.1', state_dir: './store', connectors: './connectors.json',
    }), {mode: 0o600, flag: 'wx'}),
    writeFile(join(scratch.path, 'connectors.json'), JSON.stringify({
      version: 'actql-connectors/0.1',
      connections: {notion: {...connection, api_origin: provider.origin, ca_path: provider.caPath}},
    }), {mode: 0o600, flag: 'wx'}),
  ]);
  const native = (...args: string[]) => invoke(process.execPath, [cli, '--mode', 'local', ...args],
    {cwd: scratch.path, timeout: 30_000, maxBuffer: 64 * 1024});
  await native('adopt');
  assert.deepEqual(provider.seen(), []);

  const result = 'users';
  let runId: string;
  {
    await using client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory}});
    const submissionRef = client.newSubmission({nonce: 'notion-project-users'});
    const execution = await client.startSource(
      'SELECT id, name, type, email FROM notion.users ORDER BY id |> RESULT users',
      {format: 'sql', submissionRef});
    const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assertSucceeded(state);
    assert(state.run_id);
    runId = state.run_id;
    scan.assertRows(await execution.result(result).all());
  }
  scan.assertRequests(provider.seen());
  const cold = native('result', runId, '--result', result, '--format', 'jsonl');
  assert(cold.child.pid);
  assert.notEqual(cold.child.pid, process.pid);
  scan.assertRows((await cold).stdout.trimEnd().split('\n').map(line => JSON.parse(line)));
  assert.equal(provider.seen().length, 2);
  scratch.passed();
});
