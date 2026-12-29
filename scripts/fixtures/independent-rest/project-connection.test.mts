import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {access, readFile, stat, unlink, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import test, {type TestContext} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import type {RunReference, RunState, SubmissionReference} from '@actql/sdk';
import type {RestConnectorOptions} from '@actql/local-node';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../../adapters/site-node/https-exchange-fixture.mjs';
import {createOwnedScratch} from '../../owned-scratch.mjs';
import {inspectNamedResultManifest} from '../../test-native-local-source-result.mjs';
import localSqliteFormat from '../../local-sqlite-format.json' with {type: 'json'};
import {observeOwnScopedStateFds} from '../external-rest/conformance.mjs';
import {externalRestProvider, projectCustomersQuery} from '../external-rest/provider.fixture.mjs';
import {assertTimedRows, wallObservation} from '../external-rest/timed-inputs.fixture.mjs';
import {publishStandardRestBarrier} from '../external-rest/publish-barrier.mjs';
import {exerciseDecoderRefusals} from './decode-page-refusal.mjs';
import {loadInstalledRestProject} from './installed-project.mjs';
import {
  sampleRestRows as rows, sampleRestPath as listPath, sampleRestCursor as cursor,
  sampleRestTargets as targets, sampleRestQuery as entriesQuery, sampleRestLogicalResultCid, sampleRestPageBody, sampleRestToken,
} from './sample-http-pages.fixture.mjs';

const execute = promisify(execFile);

async function sampleProvider(t: TestContext, scratchPath: string, token: string, expected: typeof rows) {
  const tokenFile = `./${token}.token`;
  await writeFile(join(scratchPath, tokenFile), token, {mode: 0o600, flag: 'wx'});
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: `Bearer ${token}`},
    routes: [{method: 'GET', pathname: listPath, handle(request) {
      assert(request.authorized);
      assert.equal(request.query.limit, '1');
      assert.equal(request.body, '');
      if (request.query.after === undefined) {
        return {rawBody: Buffer.from(sampleRestPageBody(expected, 0))};
      }
      assert.equal(request.query.after, cursor);
      return {rawBody: Buffer.from(sampleRestPageBody(expected, 1))};
    }}],
  });
  return {
    connection: {
      connector: 'sample_http', definition: './sample-http.json', api_origin: provider.origin, ca_path: provider.caPath,
      credentials: {token: {path: tokenFile}},
    },
    targetsSeen: () => provider.seen().map(request => request.path),
  };
}

async function restProject() {
  const installation = process.env.ACTQL_CONNECTOR_ADDITION_PUBLIC_CONSUMER;
  assert(installation, 'Select the matching installed CLI and SDK');
  const consumer = resolve(installation);
  const {connect, publishSource} = await loadInstalledRestProject(consumer);
  const cli = join(consumer, 'node_modules', 'actql', 'bin', 'actql.mjs');

  const scratch = await createOwnedScratch({
    parent: join(process.cwd(), '_build', 'connector-addition-public'),
    prefix: 'rest-project-',
    label: 'Independent REST project adoption',
  });
  const directory = join(scratch.path, 'store');
  await Promise.all([
    writeFile(join(scratch.path, 'actql.config.json'), JSON.stringify({
      version: 'actql-config/0.1', state_dir: './store', connectors: './connectors.json',
    }), {mode: 0o600, flag: 'wx'}),
    readFile(new URL('./connector.json', import.meta.url)).then(wire =>
      writeFile(join(scratch.path, 'sample-http.json'), wire, {mode: 0o600, flag: 'wx'})),
  ]);

  const native = (...args: string[]) =>
    execute(process.execPath, [cli, '--mode', 'local', ...args], {
      cwd: scratch.path, timeout: 30_000, maxBuffer: 64 * 1024,
    });
  const openLocal = (restConnectors?: RestConnectorOptions) => connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, restConnectors}});
  const openValue = (project: Record<string, unknown>) => connect({mode: 'local', project,
    installation: {directory, restConnectors: {projectDirectory: scratch.path}}});
  type SampleConnection = Awaited<ReturnType<typeof sampleProvider>>['connection'];
  const selectConnections = (connections: Record<string, SampleConnection>) =>
    writeFile(join(scratch.path, 'connectors.json'), JSON.stringify({
      version: 'actql-connectors/0.1', connections,
    }), {mode: 0o600});
  const select = (alias: string, connection: SampleConnection) => selectConnections({[alias]: connection});
  const submit = async (query: string, nonce: string, expected: readonly object[], restConnectors?: RestConnectorOptions) => {
    await using client = await openLocal(restConnectors);
    const submission = client.newSubmission({nonce});
    const execution = await client.startSource(query, {format: 'sql', submissionRef: submission});
    const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await execution.result('entries').all(), expected);
    return {submission, run: execution.ref, pid: process.pid};
  };
  const submitViaCli = async (file: string, requestName?: string, requestId = 'independent-rest-native') => {
    const submissionFile = `${requestId}-submission.json`;
    const original = await native('new-submission', '--request-id', requestId);
    const submission: SubmissionReference = JSON.parse(original.stdout);
    await writeFile(join(scratch.path, submissionFile), original.stdout, {flag: 'wx'});
    const launch = (program = file, reference = submissionFile, nonce = requestId) =>
      native('run', '--program-file', program, '--format', 'sql', '--json',
        '--submission-ref-file', reference, '--request-id', nonce, '--operation-attempt-id', nonce,
        ...(requestName === undefined ? [] : ['--request-name', requestName]));
    const started = launch();
    const pid = started.child.pid;
    assert(pid !== undefined);
    const state: RunState = JSON.parse((await started).stdout);
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    const saved = await native('lookup-submission', '--submission-ref-file', submissionFile);
    const {ref}: {ref: RunReference} = JSON.parse(saved.stdout);
    assert(ref);
    return {submission, run: ref, state, pid, replay: launch};
  };
  const readCold = async ({submission, run, pid}: Awaited<ReturnType<typeof submit>>,
    attempt = 'independent-rest-cold', name = 'entries') => {
    const runFile = `${attempt}-run.json`;
    const submissionFile = `${attempt}-submission.json`;
    await Promise.all([
      writeFile(join(scratch.path, runFile), JSON.stringify(run), {flag: 'wx'}),
      writeFile(join(scratch.path, submissionFile), JSON.stringify(submission), {flag: 'wx'}),
    ]);
    const cold = native('read', '--ref-file', runFile, '--submission-ref-file', submissionFile,
      '--result-name', name, '--attempt-id', attempt, '--purpose', 'cli-read',
      '--format', 'jsonl', '--max-output-bytes', '65536');
    assert(cold.child.pid);
    assert.notEqual(cold.child.pid, pid);
    return (await cold).stdout.trimEnd().split('\n').map(line => JSON.parse(line));
  };

  const publish = () => publishSource({directory, projectDirectory: scratch.path});
  return {scratch, directory, consumer, native, openLocal, openValue, select, selectConnections,
    submit, submitViaCli, readCold, publish};
}

type CustomerProvider = ReturnType<typeof externalRestProvider>;

async function customerRestProject(t: TestContext, respond: (
  request: Parameters<CustomerProvider['handle']>[0], nextPage: boolean, root: string
) => ReturnType<CustomerProvider['handle']> | Promise<ReturnType<CustomerProvider['handle']>>) {
  const project = await restProject();
  const root = project.scratch.path;
  const token = 'customer-rest-fixture-token';
  const site = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: `Bearer ${token}`},
    routes: [{method: 'GET', pathname: '/v1/customers', async handle(request) {
      assert(request.authorized);
      assert.equal(request.body, '');
      assert(request.method && request.path);
      const reply = await respond({method: request.method, target: request.path}, request.query.after !== undefined, root);
      return {status: reply.statusCode, rawBody: Buffer.from(reply.body)};
    }}],
  });
  t.after(() => project.scratch.close());
  const definition = join(root, 'customers.json');
  const connection = {connector: 'acme', definition: './customers.json', api_origin: site.origin, ca_path: site.caPath,
    credentials: {token: {path: './customers.token'}}};
  await writeFile(definition, await readFile(new URL('./customers.json', import.meta.url)), {flag: 'wx'});
  await writeFile(join(root, 'customers.token'), token, {mode: 0o600, flag: 'wx'});
  return {project, root, site, definition, connection};
}

test('the public Project retains a two-page Run and cancels a later read at the held second page', async t => {
  const initial = externalRestProvider({pageSize: 2});
  const cancelled = externalRestProvider({pageSize: 2});
  const stop = new AbortController();
  let provider = initial;
  const {project, root, site, definition, connection} = await customerRestProject(t, async (request, nextPage, root) => {
    const reply = provider.handle(request);
    if (provider === cancelled && nextPage) {
      await publishStandardRestBarrier(join(root, 'page2-entered.json'), JSON.stringify({page: 2, replyHeld: true}));
      const signal = AbortSignal.any([stop.signal, AbortSignal.timeout(30_000)]);
      while (true) {
        try { await access(join(root, 'cancel-returned.json')); break; }
        catch (error) {
          if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;
          await delay(10, undefined, {signal});
        }
      }
    }
    return reply;
  });
  const descriptor = join(root, 'case.json');
  await writeFile(descriptor, JSON.stringify({family: 'rest', connection: 'crm', consumerRoot: project.consumer,
    installation: {directory: project.directory}, outputRoot: root, stateRoots: [project.directory]}), {flag: 'wx'});
  const run = async (phase: 'read' | 'saved' | 'cancel') => {
    const entry = phase === 'cancel' ? 'cancel-consumer.mjs' : 'consumer.mjs';
    const child = execute(process.execPath, [
      fileURLToPath(new URL(`../external-rest/${entry}`, import.meta.url)), descriptor, phase,
    ], {cwd: root, timeout: 45_000, maxBuffer: 64 * 1024});
    await child;
    assert(child.child.pid);
    return child.child.pid;
  };

  // The two valid bindings designate the same alias. Preserve both occurrences
  // in the input and require the Project reader to reject them before any GET.
  const binding = `"crm":${JSON.stringify(connection)}`;
  await writeFile(join(root, 'connectors.json'),
    `{"version":"actql-connectors/0.1","connections":{${binding},${binding}}}`, {mode: 0o600, flag: 'wx'});
  await assert.rejects(project.publish(), {code: 'InstalledSourceInitializationUnavailable'});
  assert(observeOwnScopedStateFds([project.directory]).scopedStateFd0);
  await project.select('crm', connection);
  await project.publish();
  await unlink(definition);
  assert.deepEqual(site.seen(), []);
  const pid = await run('read');
  initial.assertRequests();
  const saved = await run('saved');
  assert.notEqual(saved, pid);
  const reference = JSON.parse(await readFile(join(root, 'read', 'original-reference.json'), 'utf8'));
  const {input} = JSON.parse(await readFile(join(root, 'read', 'original-submission-input.json'), 'utf8'));
  const rows = await project.readCold({run: reference, submission: input.submissionRef, pid}, 'customer-cold', 'rows');
  initial.assertRows(rows);
  initial.assertRequests();
  assert.equal(site.seen().length, 2);

  provider = cancelled;
  try { await run('cancel'); }
  finally { stop.abort(); }
  const next = JSON.parse(await readFile(join(root, 'cancel', 'original-reference-before-cancel.json'), 'utf8'));
  assert.notDeepEqual(next, reference);
  cancelled.assertRequests();
  assert.equal(site.seen().length, 4);
  project.scratch.passed();
});

test('adopted REST retains one invocation timestamp across both pages and cold CLI and SDK reads', async t => {
  const sdkProvider = externalRestProvider({pageSize: 2});
  const cliProvider = externalRestProvider({pageSize: 2});
  let provider = sdkProvider;
  const {project, root, site, definition, connection} = await customerRestProject(t, request => provider.handle(request));
  await project.select('crm', connection);
  await project.publish();
  await unlink(definition);
  assert.deepEqual(site.seen(), []);

  const descriptor = join(root, 'timed-case.json');
  await writeFile(descriptor, JSON.stringify({requestKind: 'source', connection: 'crm',
    consumerRoot: project.consumer, installation: {directory: project.directory},
    outputRoot: root, stateRoots: [project.directory]}), {flag: 'wx'});
  const runSdk = async (phase: 'read' | 'saved') => {
    const child = execute(process.execPath, [
      fileURLToPath(new URL('../external-rest/timed-consumer.mjs', import.meta.url)), descriptor, phase,
    ], {cwd: root, timeout: 45_000, maxBuffer: 64 * 1024});
    await child;
    assert(child.child.pid);
    return child.child.pid;
  };
  const initial = await runSdk('read');
  sdkProvider.assertRequests();
  assert.notEqual(await runSdk('saved'), initial);
  sdkProvider.assertRequests();
  assert.equal(site.seen().length, 2);

  provider = cliProvider;
  await writeFile(join(root, 'timed-customers.sql'), projectCustomersQuery('crm', true), {flag: 'wx'});
  const before = wallObservation();
  const original = await project.submitViaCli('timed-customers.sql');
  assert.notDeepEqual(original.run, JSON.parse(await readFile(join(root, 'read', 'original-reference.json'), 'utf8')));
  const originalRows = await project.readCold(original, 'timed-cli-first-read', 'rows');
  assertTimedRows(originalRows, {requestKind: 'source', phase: 'read', before, after: wallObservation()});
  cliProvider.assertRequests();
  const beforeSaved = wallObservation();
  const savedRows = await project.readCold(original, 'timed-cli-saved-read', 'rows');
  assertTimedRows(savedRows, {requestKind: 'source', phase: 'saved',
    before: beforeSaved, after: wallObservation(), originalRows});
  cliProvider.assertRequests();
  assert.equal(site.seen().length, 4);
  project.scratch.passed();
});

test('REST response refusals use the saved Source diagnostic in Native CLI and Local SDK', async t => {
  const customer = {id: 'alpha', amount: 7, note: ''};
  const cases = [
    {name: 'cursor', requests: 2, code: 'ACTQL_E_SOURCE_INVALID_RESPONSE',
      message: 'The Source provider repeated a cursor'},
    {name: 'duplicate', requests: 1, code: 'ACTQL_E_SOURCE_INVALID_RESPONSE',
      message: 'The Source provider returned a duplicate key'},
    {name: 'shape', requests: 1, code: 'ACTQL_E_SOURCE_INVALID_RESPONSE',
      message: 'The Source response did not match its declaration'},
    {name: 'status', requests: 1, code: 'ACTQL_E_SOURCE_HTTP_REJECTED',
      message: 'The Source provider rejected the request with HTTP 429'},
  ] as const;
  let name: typeof cases[number]['name'] = 'cursor';
  const {project, root, site, connection} = await customerRestProject(t, (_, nextPage) => {
    const body = name === 'cursor' ? {data: [nextPage ? {...customer, id: 'beta'} : customer], next_cursor: 'again'}
      : name === 'duplicate' ? {data: [customer, customer], next_cursor: 'unused'}
      : name === 'shape' ? {data: [{...customer, amount: 'wrong'}], next_cursor: 'unused'} : {};
    return {statusCode: name === 'status' ? 429 : 200, body: JSON.stringify(body)};
  });
  await project.select('crm', connection);
  await project.native('adopt', '--json');
  const query = projectCustomersQuery('crm');
  await writeFile(join(root, 'diagnostic.sql'), query, {flag: 'wx'});

  const assertRefused = (state: RunState, code: string, message: string) => {
    assert.equal(state.status, 'failed');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    assert.equal(state.terminal_error?.code, code);
    assert.equal(state.terminal_error?.message, message);
  };
  for (const example of cases) {
    name = example.name;
    const count = site.seen().length;
    const request = 'source-diagnostic-' + name;
    const refFile = request + '-submission.json';
    const original = await project.native('new-submission', '--request-id', request);
    await writeFile(join(root, refFile), original.stdout, {flag: 'wx'});
    const started = project.native('run', '--program-file', 'diagnostic.sql', '--format', 'sql', '--json',
      '--submission-ref-file', refFile, '--operation-attempt-id', request);
    await assert.rejects(started, (error: Error & {stderr?: string}) =>
      error.stderr?.includes(example.code + ': ' + example.message) === true);
    assert.equal(site.seen().length, count + example.requests);

    const submitted = await project.native('lookup-submission', '--submission-ref-file', refFile);
    const saved = JSON.parse(submitted.stdout);
    assert.equal(saved.phase, 'ready');
    await using client = await project.openLocal();
    const lookup = await client.lookupSubmission(JSON.parse(original.stdout));
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, saved.ref);
    const retained = await client.attach(lookup.admission.ref);
    const observed = await retained.status();
    assertRefused(observed, example.code, example.message);
    const cold = project.native('status', observed.run_id, '--json');
    const state: RunState = JSON.parse((await cold).stdout);
    assert(cold.child.pid);
    assert.notEqual(cold.child.pid, started.child.pid);
    assert.equal(observed.run_id, state.run_id);
    assertRefused(state, example.code, example.message);
    await assert.rejects(retained.result('rows').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    assert.equal(site.seen().length, count + example.requests);

    const sdk = await client.startSource(query, {format: 'sql', submissionRef: client.newSubmission()});
    const sdkState = await sdk.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assertRefused(sdkState, example.code, example.message);
    assert.notEqual(sdkState.run_id, state.run_id);
    assert.equal(site.seen().length, count + 2 * example.requests);
  }
  project.scratch.passed();
});

test('a definition-only REST connection reads two pages through Native CLI and Local SDK', async t => {
  const project = await restProject();
  const provider = await sampleProvider(t, project.scratch.path, sampleRestToken, rows);
  t.after(() => project.scratch.close());
  const query = entriesQuery('sample_api');
  await project.select('sample_api', provider.connection);
  await writeFile(join(project.scratch.path, 'entries.sql'), query, {flag: 'wx'});

  await project.native('adopt', '--json');
  const check = await project.native('check', 'entries.sql', '--format', 'sql', '--json');
  assert.equal(JSON.parse(check.stdout).report.verdict, 'verified');
  assert.deepEqual(provider.targetsSeen(), [], 'Adoption and Check perform no Source requests');

  const original = await project.submit(query, 'independent-rest-project', rows);
  assert.deepEqual(provider.targetsSeen(), targets);
  assert.deepEqual(await project.readCold(original), rows);
  assert.deepEqual(provider.targetsSeen(), targets, 'Cold Result read issues no additional Source requests');

  const value = JSON.parse(await readFile(join(project.scratch.path, 'actql.config.json'), 'utf8'));
  await writeFile(join(project.scratch.path, 'different.json'), JSON.stringify({
    version: 'actql-connectors/0.1', connections: {another_api: provider.connection},
  }), {mode: 0o600, flag: 'wx'});
  await assert.rejects(project.openValue({...value, connectors: './different.json'}),
    {code: 'LocalAccountJournalOriginalChanged'});
  {
    await using client = await project.openValue(value);
    const saved = await client.attach(original.run);
    assert.deepEqual(await saved.result('entries').all(), rows);
  }
  assert.deepEqual(provider.targetsSeen(), targets, 'Project comparison and replay issue no Source requests');

  const native = await project.submitViaCli('entries.sql');
  assert.notDeepEqual(native.run, original.run);
  assert.deepEqual(provider.targetsSeen(), [...targets, ...targets]);
  assert.deepEqual(await project.readCold(native, 'independent-rest-native-cold'), rows);
  assert.deepEqual(provider.targetsSeen(), [...targets, ...targets], 'Cold Native Result read issues no additional Source requests');
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const journal = join(project.directory, stateDirectory, journalDatabaseFile);
  for (const ref of [original.run, native.run]) {
    const artifact = inspectNamedResultManifest(journal, ref.runDefinitionCid).results.entries;
    assert.equal(artifact?.logical_result_cid, sampleRestLogicalResultCid);
  }
  project.scratch.passed();
});

test('the first SDK installation issues one REST grant key and reuses it on explicit adoption', async t => {
  const project = await restProject();
  const provider = await sampleProvider(t, project.scratch.path, 'sdk-first-rest-token', rows);
  t.after(() => project.scratch.close());
  await project.select('dock', provider.connection);
  const source = join(project.scratch.path, 'sample-http.json');
  const definition = JSON.parse(await readFile(source, 'utf8'));
  await writeFile(source, JSON.stringify({...definition, transform: 'rows.mjs'}));
  const inputs: unknown[] = [];
  const options: RestConnectorOptions = {
    projectDirectory: project.scratch.path,
    decodePage: {dock(wire) {
      const page: typeof rows = JSON.parse(wire);
      inputs.push(page);
      return JSON.stringify(page.map(row => ({...row, label: row.label.toUpperCase()})));
    }},
  };
  const key = join(project.directory, 'state', 'local-source-grant-key.pem');
  const generation = async () => {
    const file = await stat(key, {bigint: true});
    assert(file.isFile());
    assert.equal(file.mode & 0o077n, 0n);
    return [file.dev, file.ino, file.ctimeNs];
  };
  await assert.rejects(access(project.directory), {code: 'ENOENT'});
  const transformed = rows.map(row => ({...row, label: row.label.toUpperCase()}));
  const saved = await project.submit(entriesQuery('dock'), 'sdk-first-rest', transformed, options);
  const original = await generation();
  assert.deepEqual(inputs, [[rows[0]], [rows[1]]]);
  assert.deepEqual(provider.targetsSeen(), targets);
  {
    await using client = await project.openLocal(options);
    const reopened = await client.attach(saved.run);
    assert.deepEqual(await reopened.result('entries').all(), transformed);
  }
  assert.deepEqual(await generation(), original);
  await unlink(key);
  await assert.rejects(project.openLocal(options), {code: 'InstalledSourceInitializationUnavailable'});
  await assert.rejects(access(key), {code: 'ENOENT'});
  await assert.rejects(access(`${key}.stage`), {code: 'ENOENT'});
  assert.deepEqual(inputs, [[rows[0]], [rows[1]]]);
  assert.deepEqual(provider.targetsSeen(), targets);
  project.scratch.passed();
});

test('explicit REST readoption preserves the old Run for a cold CLI and acquires only from the new Site', async t => {
  const project = await restProject();
  const replacementRows = [{id: 'three', label: 'third'}, {id: 'four', label: 'fourth'}];
  const originalSite = await sampleProvider(t, project.scratch.path, 'sample-rest-original', rows);
  const nextSite = await sampleProvider(t, project.scratch.path, 'sample-rest-replacement', replacementRows);
  t.after(() => project.scratch.close());
  const originalQuery = entriesQuery('sample_api');
  const nextQuery = entriesQuery('next_api');
  await project.select('sample_api', originalSite.connection);
  await Promise.all([
    writeFile(join(project.scratch.path, 'old.sql'), originalQuery, {flag: 'wx'}),
    writeFile(join(project.scratch.path, 'new.sql'), nextQuery, {flag: 'wx'}),
  ]);
  await project.native('adopt', '--json');
  const accountPath = join(project.directory, 'source', 'account.json');
  const account = await readFile(accountPath);
  const original = await project.submit(originalQuery, 'rest-before-readoption', rows);
  assert.deepEqual(originalSite.targetsSeen(), targets);
  assert.deepEqual(nextSite.targetsSeen(), []);

  await project.select('next_api', nextSite.connection);
  const before = await project.native('check', 'old.sql', '--format', 'sql', '--json');
  assert.equal(JSON.parse(before.stdout).report.verdict, 'verified');
  assert.match(before.stderr, /connections file has changed.*actql adopt/u);
  {
    await using client = await project.openLocal();
    const pending = await client.check(nextQuery, {kind: 'text', scope: 'bound_input', format: 'sql'});
    assert(pending.outcome !== 'completed' || pending.report.verdict !== 'verified',
      'Editing connections.json does not authorize the replacement alias');
  }
  assert.deepEqual(originalSite.targetsSeen(), targets);
  assert.deepEqual(nextSite.targetsSeen(), []);

  await project.native('adopt', '--json');
  assert.deepEqual(await readFile(accountPath), account, 'The adopted Account original is unchanged');
  const after = await project.native('check', 'new.sql', '--format', 'sql', '--json');
  assert.equal(JSON.parse(after.stdout).report.verdict, 'verified');
  assert.doesNotMatch(after.stderr, /connections file has changed/u);
  assert.deepEqual(await project.readCold(original), rows);
  assert.deepEqual(originalSite.targetsSeen(), targets, 'The original Site receives no additional requests');
  assert.deepEqual(nextSite.targetsSeen(), [], 'Reading the old Result does not contact the new Site');

  const replacement = await project.submit(nextQuery, 'rest-after-readoption', replacementRows);
  assert.notDeepEqual(replacement.run, original.run);
  assert.deepEqual(originalSite.targetsSeen(), targets);
  assert.deepEqual(nextSite.targetsSeen(), targets);
  project.scratch.passed();
});

test('external REST definitions use one adopted original in CLI and SDK and run transforms only during acquisition', async t => {
  const project = await restProject();
  const provider = await sampleProvider(t, project.scratch.path, 'external-rest-fixture-token', rows);
  t.after(() => project.scratch.close());
  const alias = 'dock';
  const source = 'external.json';
  const definitionPath = join(project.scratch.path, 'external-package', 'connector.json');
  const original = JSON.parse(await readFile(new URL('./connector.json', import.meta.url), 'utf8'));
  const definition = {...original, id: 'harbor'};
  const query = entriesQuery(alias);
  await project.select(alias, {...provider.connection, connector: 'harbor', definition: './external-package/connector.json'});
  await writeFile(join(project.scratch.path, 'external.sql'), `${query}\n${' '.repeat(65_536)}`, {flag: 'wx'});
  const authored = JSON.stringify(definition, null, 2) + '\n';
  await writeFile(join(project.scratch.path, source), authored, {flag: 'wx'});
  await writeFile(join(project.scratch.path, 'invalid-connector.json'), JSON.stringify({...definition, sources: {}}),
    {flag: 'wx'});
  await assert.rejects(project.native('connector', 'build', 'invalid-connector.json', 'invalid-package'),
    error => error instanceof Error && /InvalidRestConnectorDefinition/u.test(error.message));
  await assert.rejects(access(join(project.scratch.path, 'invalid-package')), {code: 'ENOENT'});
  const packaged = JSON.parse((await project.native('connector', 'build', source, 'external-package')).stdout);
  assert.equal(packaged.connector, 'harbor');
  assert.equal(await readFile(definitionPath, 'utf8'), authored);
  const metadata = JSON.parse(await readFile(join(project.scratch.path, 'external-package', 'package.json'), 'utf8'));
  assert.deepEqual(metadata.files, ['connector.json']);
  await assert.rejects(project.native('connector', 'build', source, 'external-package'));
  assert.equal(await readFile(definitionPath, 'utf8'), authored, 'Packaging preserves the existing original');
  await project.native('adopt', '--json');
  await project.publish();
  await unlink(definitionPath);
  assert.deepEqual(provider.targetsSeen(), []);

  const sdk = await project.submit(query, 'external-sdk', rows);
  const cli = await project.submitViaCli('external.sql', 'external-entries');
  assert.notEqual(sdk.pid, cli.pid);
  assert.deepEqual(provider.targetsSeen(), [...targets, ...targets]);

  const alternativeNonce = 'external-entries-alternative';
  const alternativeReference = 'external-entries-alternative.json';
  const alternative = await project.native('new-submission', '--request-id', alternativeNonce);
  await writeFile(join(project.scratch.path, alternativeReference), alternative.stdout, {flag: 'wx'});
  const replay = cli.replay('external.sql', alternativeReference, alternativeNonce);
  assert(replay.child.pid);
  assert.notEqual(replay.child.pid, cli.pid);
  const replayed: RunState = JSON.parse((await replay).stdout);
  assert.equal(replayed.run_id, cli.state.run_id);
  assert.equal(replayed.status, 'succeeded');

  await writeFile(join(project.scratch.path, 'changed.sql'), `${query}
`, {flag: 'wx'});
  await assert.rejects(cli.replay('changed.sql', alternativeReference, alternativeNonce),
    (error: Error & {stderr?: string}) => /LocalSubmissionIntentConflict/u.test(`${error.message}
${error.stderr ?? ''}`));

  const runFile = 'external-original-run.json';
  await writeFile(join(project.scratch.path, runFile), JSON.stringify(cli.run), {flag: 'wx'});
  const attach = project.native('attach', '--ref-file', runFile);
  assert(attach.child.pid);
  assert.notEqual(attach.child.pid, cli.pid);
  const admission = JSON.parse((await attach).stdout) as {ref: RunReference; durability: string; revision: number};
  assert.deepEqual(admission.ref, cli.run);
  assert.equal(admission.durability, 'durable');
  assert(Number.isSafeInteger(admission.revision) && admission.revision >= 0);

  const wait = project.native('wait', '--ref-file', runFile, '--until', 'terminal', '--since', '0');
  assert(wait.child.pid);
  assert.notEqual(wait.child.pid, cli.pid);
  const waited: RunState = JSON.parse((await wait).stdout);
  assert.equal(waited.run_id, cli.state.run_id);
  assert.equal(waited.status, 'succeeded');

  {
    await using client = await project.openLocal();
    const attached = await client.attach(cli.run);
    const observed = await attached.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assert.deepEqual(attached.ref, cli.run);
    assert.equal(observed.run_id, waited.run_id);
    assert.equal(observed.status, waited.status);
  }
  assert.deepEqual(await project.readCold(cli, 'external-cli-result'), rows);
  assert.deepEqual(provider.targetsSeen(), [...targets, ...targets]);

  const transformSource = 'external-transform.json';
  await writeFile(join(project.scratch.path, transformSource),
    JSON.stringify({...definition, transform: 'rows.mjs'}), {flag: 'wx'});
  await project.native('connector', 'build', transformSource, 'external-transform');
  await project.select(alias, {...provider.connection, connector: 'harbor', definition: './external-transform/connector.json'});
  await assert.rejects(project.native('adopt', '--json'), (error: Error & {stderr?: string; stdout?: string}) => {
    assert.match(`${error.stderr ?? ''}${error.stdout ?? ''}`, /connections\.dock\.definition requires SDK decodePage/u);
    return true;
  });
  assert.deepEqual(provider.targetsSeen(), [...targets, ...targets]);
  const transformed = rows.map(row => ({...row, label: row.label.toUpperCase()}));
  let pages = 0;
  const decodePage: RestConnectorOptions['decodePage'] = {dock(wire) {
    pages++;
    const originalRows: typeof rows = JSON.parse(wire);
    assert.equal(originalRows.length, 1);
    return JSON.stringify(originalRows.map(row => ({...row, label: row.label.toUpperCase()})));
  }};
  const transformedRun = await project.submit(query, 'external-sdk-transform', transformed, {
    projectDirectory: project.scratch.path,
    decodePage,
  });
  assert.equal(pages, 2);
  await unlink(join(project.scratch.path, 'external-transform', 'connector.json'));
  assert.deepEqual(await project.readCold(transformedRun, 'external-transformed-result'), transformed);
  assert.deepEqual(provider.targetsSeen(), [...targets, ...targets, ...targets]);
  await exerciseDecoderRefusals(project.openLocal, query, provider.targetsSeen, targets[0], rows[0]);
  project.scratch.passed();
});

test('one adopted external REST connection supports JOIN, WHERE, ordering and aggregation through CLI and SDK', async t => {
  const project = await restProject();
  const root = project.scratch.path;
  const token = 'harbor-shared-fixture-token';
  const original = JSON.parse(await readFile(new URL('./connector.json', import.meta.url), 'utf8'));
  const entries = original.sources.entries;
  const inspections = {
    ...entries,
    read: {method: 'GET', path: '/v1/inspections'},
    pagination: {kind: 'single', items: ['inspections']},
  };
  const definition = {...original, id: 'harbor', sources: {entries, inspections}};
  const authored = JSON.stringify(definition);
  await writeFile(join(root, 'harbor.json'), authored, {flag: 'wx'});
  await writeFile(join(root, 'harbor.token'), token, {mode: 0o600, flag: 'wx'});
  await writeFile(join(root, 'invalid-harbor.json'), JSON.stringify({
    ...definition, sources: {...definition.sources, inspections: {...inspections, uniqueKey: 'missing'}},
  }), {flag: 'wx'});
  await assert.rejects(project.native('connector', 'build', 'invalid-harbor.json', 'invalid-harbor'),
    (error: Error) => /InvalidRestConnectorDefinition/u.test(error.message));
  await assert.rejects(access(join(root, 'invalid-harbor')), {code: 'ENOENT'});
  await project.native('connector', 'build', 'harbor.json', 'harbor');
  const packaged = join(root, 'harbor', 'connector.json');
  assert.equal(await readFile(packaged, 'utf8'), authored);
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: `Bearer ${token}`},
    routes: [
      {method: 'GET', pathname: listPath, handle(request) {
        assert(request.authorized);
        assert.equal(request.query.limit, '1');
        if (request.query.after === undefined) {
          return {rawBody: Buffer.from(sampleRestPageBody(rows, 0))};
        }
        assert.equal(request.query.after, cursor);
        return {rawBody: Buffer.from(sampleRestPageBody(rows, 1))};
      }},
      {method: 'GET', pathname: '/v1/inspections', handle(request) {
        assert(request.authorized);
        assert.equal(request.path, '/v1/inspections');
        return {body: {inspections: [
          {id: 'discard-1', label: 'discarded'},
          {id: 'unknown', label: 'unmatched'},
          {id: 'held-1', label: 'held'},
          {id: 'discard-2', label: 'discarded'},
          {id: 'two', label: 'cleared'},
          {id: 'held-2', label: 'held'},
          {id: 'discard-3', label: 'discarded'},
        ]}};
      }},
    ],
  });
  t.after(() => project.scratch.close());
  await project.select('dock', {
    connector: 'harbor', definition: './harbor/connector.json', api_origin: provider.origin, ca_path: provider.caPath,
    credentials: {token: {path: './harbor.token'}},
  });
  const connectionsFile = join(root, 'connectors.json');
  const validConnections = await readFile(connectionsFile);
  await writeFile(join(root, 'transformed-harbor.json'),
    JSON.stringify({...definition, transform: 'rows.mjs'}), {flag: 'wx'});
  await assert.rejects(project.native('connector', 'build', 'transformed-harbor.json', 'transformed-harbor'),
    /InvalidRestConnectorDefinition: transform requires exactly one Source/u);
  await assert.rejects(access(join(root, 'transformed-harbor')), {code: 'ENOENT'});
  await project.select('dock', {
    connector: 'harbor', definition: './transformed-harbor.json', api_origin: provider.origin, ca_path: provider.caPath,
    credentials: {token: {path: './harbor.token'}},
  });
  const refusal = 'connections.dock.definition transform requires exactly one Source';
  await assert.rejects(project.native('adopt', '--json'),
    (error: Error & {stderr?: string; stdout?: string}) =>
      `${error.message}\n${error.stderr ?? ''}\n${error.stdout ?? ''}`.includes(refusal));
  let decoded = 0;
  await assert.rejects(async () => {
    const client = await project.openLocal({projectDirectory: root, decodePage: {dock(wire) {
      decoded++;
      return wire;
    }}});
    await client.close();
  }, {code: refusal});
  assert.equal(decoded, 0);
  assert.deepEqual(provider.seen(), []);
  await writeFile(connectionsFile, validConnections);
  await project.native('adopt', '--json');
  await project.publish();
  await unlink(packaged);
  assert.deepEqual(provider.seen(), []);

  const query = 'SELECT e.id AS id, i.label AS label FROM dock.entries AS e '
    + 'JOIN dock.inspections AS i ON e.id = i.id MAX_OUTPUT_ROWS 2 |> RESULT entries';
  const expected = [{id: 'two', label: 'cleared'}];
  const expectedTargets = [...targets, '/v1/inspections'].sort();
  const sdk = await project.submit(query, 'harbor-join-sdk', expected);
  assert.deepEqual(provider.seen().map(request => request.path).sort(), expectedTargets);
  await writeFile(join(root, 'harbor.sql'), query, {flag: 'wx'});
  const cli = await project.submitViaCli('harbor.sql', 'harbor-join-cli');
  assert.notEqual(cli.pid, sdk.pid);
  const afterRuns = provider.seen().map(request => request.path);
  assert.deepEqual(afterRuns.slice(expectedTargets.length).sort(), expectedTargets);
  assert.deepEqual(await project.readCold(sdk, 'harbor-sdk-cold'), expected);
  assert.deepEqual(await project.readCold(cli, 'harbor-cli-cold'), expected);
  assert.deepEqual(provider.seen().map(request => request.path), afterRuns);

  // The unfiltered payload would put discarded first. The second result
  // depends on label ordering because cleared and unmatched tie.
  const groupedQuery = "SELECT label, COUNT(*) AS n FROM dock.inspections WHERE label <> 'discarded' "
    + 'GROUP BY label ORDER BY n DESC, label ASC LIMIT 2 |> RESULT entries';
  const groupedRows = [{label: 'held', n: 2}, {label: 'cleared', n: 1}];
  const groupFile = 'harbor-group.sql';
  await writeFile(join(root, groupFile), groupedQuery, {flag: 'wx'});
  const sdkGroup = await project.submit(groupedQuery, 'harbor-group-sdk', groupedRows);
  assert.deepEqual(provider.seen().slice(afterRuns.length).map(request => request.path), ['/v1/inspections']);
  const cliGroup = await project.submitViaCli(groupFile, 'harbor-group-cli', 'harbor-group-cli');
  assert.notEqual(cliGroup.pid, sdkGroup.pid);
  const afterGroupedRuns = [...afterRuns, '/v1/inspections', '/v1/inspections'];
  assert.deepEqual(provider.seen().map(request => request.path), afterGroupedRuns);
  assert.deepEqual(await project.readCold(sdkGroup, 'harbor-sdk-group-cold'), groupedRows);
  assert.deepEqual(await project.readCold(cliGroup, 'harbor-cli-group-cold'), groupedRows);
  assert.deepEqual(provider.seen().map(request => request.path), afterGroupedRuns);
  assert.equal(decoded, 0);
  project.scratch.passed();
});

const reconnectMixedRestProject = `
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {once} from 'node:events';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {promisify} from 'node:util';
import {connect} from '@actql/node';

const [directory, originalsFile, mode, certificateRoot] = process.argv.slice(1);
const originals = JSON.parse(await readFile(originalsFile, 'utf8'));
const isFresh = mode.endsWith('-fresh');
async function checkSaved(options, changeAccount) {
  const client = await connect(options);
  try {
    const results = [];
    const savedResults = [];
    for (const {run} of originals) {
      const saved = await client.attach(run);
      assert.deepEqual(saved.ref, run);
      assert.equal((await saved.status()).status, 'succeeded');
      const result = saved.result('entries');
      savedResults.push({saved, result});
      results.push(await result.all());
    }
    if (changeAccount !== undefined) {
      changeAccount(false);
      for (const {saved, result} of savedResults) {
        await assert.rejects(result.all(), {code: 'ResultAccessDenied', rowsYielded: 0});
        assert.equal((await saved.status()).status, 'succeeded');
      }
      changeAccount(true);
      for (const [index, {result}] of savedResults.entries()) {
        assert.deepEqual(await result.all(), results[index]);
      }
    }
    return results;
  } finally { await client.close(); }
}
async function checkFresh(options) {
  const client = await connect(options);
  try {
    async function acquire(connection) {
      const submissionRef = client.newSubmission({nonce: 'mixed-' + mode + '-' + connection});
      const execution = await client.startSource('SELECT id, label FROM ' + connection + '.entries |> RESULT entries',
        {format: 'sql', submissionRef});
      const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
      assert.equal(state.control?.physical_stop, 'confirmed');
      return {execution, state};
    }
    const shop = await acquire('shop');
    assert.equal(shop.state.status, 'succeeded', JSON.stringify(shop.state));
    const second = await acquire('second');
    assert.notDeepEqual(second.execution.ref, shop.execution.ref);
    assert.equal(second.state.status, 'failed', JSON.stringify(second.state));
    assert.equal(second.state.terminal_error?.code, 'ACTQL_E_SOURCE_READ_UNAVAILABLE');
    assert.match(second.state.terminal_error?.message ?? '', /connections\\.second\\.definition requires SDK decodePage/u);
    assert.equal(second.state.result_available, false);
    return await shop.execution.result('entries').all();
  } finally { await client.close(); }
}
if (mode.startsWith('local')) {
  const options = {mode: 'local', owner: 'local', durability: 'durable', installation: {directory}};
  const results = isFresh ? await checkFresh(options) : await checkSaved(options);
  console.log(JSON.stringify({pid: process.pid, results}));
} else {
  const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
  const account = await readFile(join(directory, 'source', 'account.json'));
  const deniedResultRead = JSON.parse(account);
  const originalEntries = deniedResultRead.entries;
  deniedResultRead.entries = originalEntries.filter(({entry_id}) =>
    entry_id !== 'local-result-read' && entry_id !== 'local-result-original-read');
  assert.equal(deniedResultRead.entries.length, originalEntries.length - 1);
  const deniedAccount = Buffer.from(JSON.stringify(deniedResultRead));
  let activeAccount = account;
  const token = 'mixed-project-fixture-token';
  const principal = 'local-cli';
  const host = await openInstalledRemoteHttpHost({
    directory, workspaceId: 'mixed-rest-project',
    authenticate: header => header === 'Bearer ' + token ? principal : undefined,
    authorization: {principal, connection: 'local', realization: 'https-source-query',
      currentAccount: subject => subject === principal ? activeAccount : undefined},
  });
  const server = createServer({
    key: await readFile(join(certificateRoot, 'resource.key')),
    cert: await readFile(join(certificateRoot, 'resource.crt')),
  }, host.handler);
  try {
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const endpoint = 'https://127.0.0.1:' + server.address().port + '/';
    const options = {mode: 'remote', endpoint, token, durability: 'durable'};
    const results = isFresh ? await checkFresh(options) :
      await checkSaved(options, allowed => {activeAccount = allowed ? account : deniedAccount;});
    const python = process.env.ACTQL_CONNECTOR_ADDITION_PYTHON;
    let pythonResults;
    if (!isFresh && python !== undefined) {
      const script = [
        'import json, os, ssl, sys',
        'from actql_sdk import Client',
        'endpoint, token, ca, originals_path = sys.argv[1:]',
        'with open(originals_path, encoding="utf-8") as source:',
        '    originals = json.load(source)',
        'with Client.connect(endpoint, token, verify=ssl.create_default_context(cafile=ca)) as client:',
        '    results = []',
        '    for original in originals:',
        '        saved = client.attach(original["run"])',
        '        assert dict(saved.ref) == original["run"]',
        '        assert saved.status()["status"] == "succeeded"',
        '        results.append(saved.result("entries").all(max_rows=8))',
        'print(json.dumps(dict(pid=os.getpid(), results=results)))',
      ].join('\\n');
      const child = promisify(execFile)(python, [
        '-I', '-c', script, endpoint, token, join(certificateRoot, 'ca.crt'), originalsFile,
      ], {timeout: 20_000, maxBuffer: 64 * 1024});
      pythonResults = JSON.parse((await child).stdout);
      assert.equal(pythonResults.pid, child.child.pid);
    }
    console.log(JSON.stringify({pid: process.pid, results, pythonResults}));
  } finally {
    server.closeAllConnections();
    try {
      if (server.listening) {
        await new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      }
    } finally { await host.close(); }
  }
}
`;

test('a mixed adopted REST Project reopens both Results without its second decoder', async t => {
  const project = await restProject();
  t.after(() => project.scratch.close());
  const root = project.scratch.path;
  const shop = await sampleProvider(t, root, 'shop-project-token', rows);
  const rawSecondRows = rows.map(row => ({...row, label: 'second ' + row.label}));
  const second = await sampleProvider(t, root, 'second-project-token', rawSecondRows);
  const transformed = rawSecondRows.map(row => ({...row, label: row.label.toUpperCase()}));
  const definition = JSON.parse(await readFile(join(root, 'sample-http.json'), 'utf8'));
  await writeFile(join(root, 'second-http.json'), JSON.stringify({...definition, transform: 'decode-page.mjs'}), {flag: 'wx'});
  await project.selectConnections({
    shop: shop.connection,
    second: {...second.connection, definition: './second-http.json'},
  });
  const projectedPages: unknown[] = [];
  const decoders: RestConnectorOptions = {projectDirectory: root, decodePage: {
    second(wire) {
      const original: typeof rows = JSON.parse(wire);
      projectedPages.push(original);
      return JSON.stringify(original.map(row => ({...row, label: row.label.toUpperCase()})));
    },
  }};
  const originals = [
    await project.submit(entriesQuery('shop'), 'mixed-original-shop', rows, decoders),
    await project.submit(entriesQuery('second'), 'mixed-original-second', transformed, decoders),
  ];
  assert.deepEqual(projectedPages, rawSecondRows.map(row => [row]));
  assert.deepEqual(shop.targetsSeen(), targets);
  assert.deepEqual(second.targetsSeen(), targets);
  await Promise.all(['sample-http.json', 'second-http.json'].map(name => unlink(join(root, name))));
  const originalsFile = join(root, 'mixed-originals.json');
  await writeFile(originalsFile, JSON.stringify(originals), {flag: 'wx'});
  await fixtureCertificates(root);
  async function reconnect(mode: string) {
    const child = execute(process.execPath, [
      '--input-type=module', '-e', reconnectMixedRestProject, project.directory, originalsFile, mode, root,
    ], {cwd: project.consumer, timeout: 75_000, maxBuffer: 64 * 1024,
      env: {...process.env, NODE_EXTRA_CA_CERTS: join(root, 'ca.crt')}});
    assert(child.child.pid);
    const observed = JSON.parse((await child).stdout);
    assert.equal(observed.pid, child.child.pid);
    assert.notEqual(observed.pid, process.pid);
    return observed;
  }
  for (const mode of ['local', 'https']) {
    const observed = await reconnect(mode);
    assert.deepEqual(observed.results, [rows, transformed]);
    if (mode === 'https' && process.env.ACTQL_CONNECTOR_ADDITION_PYTHON !== undefined) {
      assert.notEqual(observed.pythonResults.pid, process.pid);
      assert.notEqual(observed.pythonResults.pid, observed.pid);
      assert.deepEqual(observed.pythonResults.results, [rows, transformed]);
    }
  }
  if (process.env.ACTQL_CONNECTOR_ADDITION_PYTHON === undefined) {
    t.diagnostic('Python Remote replay requires ACTQL_CONNECTOR_ADDITION_PYTHON with the installed SDK.');
  }
  assert.deepEqual(shop.targetsSeen(), targets);
  assert.deepEqual(second.targetsSeen(), targets);
  assert.deepEqual(projectedPages, rawSecondRows.map(row => [row]));

  for (const [index, mode] of ['local-fresh', 'https-fresh'].entries()) {
    assert.deepEqual((await reconnect(mode)).results, rows);
    assert.deepEqual(shop.targetsSeen(), Array.from({length: index + 2}, () => targets).flat());
    assert.deepEqual(second.targetsSeen(), targets);
    assert.deepEqual(projectedPages, rawSecondRows.map(row => [row]));
  }
  assert.deepEqual(await project.readCold(originals[0], 'mixed-cold-shop'), rows);
  assert.deepEqual(await project.readCold(originals[1], 'mixed-cold-second'), transformed);
  assert.deepEqual(shop.targetsSeen(), [...targets, ...targets, ...targets]);
  assert.deepEqual(second.targetsSeen(), targets);
  assert.deepEqual(projectedPages, rawSecondRows.map(row => [row]));
  project.scratch.passed();
});
