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
import {openHttpsExchangeFixture} from '../../../adapters/site-node/https-exchange-fixture.mjs';
import {createOwnedScratch} from '../../owned-scratch.mjs';
import {observeOwnScopedStateFds} from '../external-rest/conformance.mjs';
import {externalRestProvider} from '../external-rest/provider.fixture.mjs';
import {publishStandardRestBarrier} from '../external-rest/publish-barrier.mjs';
import {exerciseDecoderRefusals} from './decode-page-refusal.mjs';
import {loadInstalledRestProject} from './installed-project.mjs';

const execute = promisify(execFile);
const rows = [{id: 'one', label: 'first'}, {id: 'two', label: 'second'}];
const listPath = '/v1/entries';
const cursor = 'opaque/+';
// The same two pages and encoded cursor as test/receipt_wbtest.mbt.
const targets = ['/v1/entries?limit=1', '/v1/entries?limit=1&after=opaque%2F%2B'];
const entriesQuery = (alias: string) => `SELECT id, label FROM ${alias}.entries |> RESULT entries`;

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
        return {body: {entries: [expected[0]], cursor}};
      }
      assert.equal(request.query.after, cursor);
      return {body: {entries: [expected[1]]}};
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
  const select = (alias: string, connection: Awaited<ReturnType<typeof sampleProvider>>['connection']) =>
    writeFile(join(scratch.path, 'connectors.json'), JSON.stringify({
      version: 'actql-connectors/0.1', connections: {[alias]: connection},
    }), {mode: 0o600});
  const submit = async (query: string, nonce: string, expected: typeof rows, restConnectors?: RestConnectorOptions) => {
    await using client = await openLocal(restConnectors);
    const submission = client.newSubmission({nonce});
    const execution = await client.startSource(query, {format: 'sql', submissionRef: submission});
    const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await execution.result('entries').all(), expected);
    return {submission, run: execution.ref, pid: process.pid};
  };
  const submitViaCli = async (file: string, requestName?: string) => {
    const requestId = 'independent-rest-native';
    const submissionFile = 'native-submission.json';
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
  return {scratch, directory, consumer, native, openLocal, openValue, select, submit, submitViaCli, readCold, publish};
}

test('the public Project retains a two-page Run and cancels a later read at the held second page', async t => {
  const project = await restProject();
  const root = project.scratch.path;
  const initial = externalRestProvider({pageSize: 2});
  const cancelled = externalRestProvider({pageSize: 2});
  const stop = new AbortController();
  let provider = initial;
  const token = 'customer-rest-fixture-token';
  const site = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: `Bearer ${token}`},
    routes: [{method: 'GET', pathname: '/v1/customers', async handle(request) {
      assert(request.authorized);
      assert.equal(request.body, '');
      assert(request.method && request.path);
      const reply = provider.handle({method: request.method, target: request.path});
      if (provider === cancelled && request.query.after !== undefined) {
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
      return {status: reply.statusCode, rawBody: Buffer.from(reply.body)};
    }}],
  });
  t.after(() => project.scratch.close());
  const descriptor = join(root, 'case.json');
  const definition = join(root, 'customers.json');
  const connection = {connector: 'acme', definition: './customers.json', api_origin: site.origin, ca_path: site.caPath,
    credentials: {token: {path: './customers.token'}}};
  await writeFile(definition, await readFile(new URL('./customers.json', import.meta.url)), {flag: 'wx'});
  await writeFile(join(root, 'customers.token'), token, {mode: 0o600, flag: 'wx'});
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

test('a definition-only REST connection reads two pages through Native CLI and Local SDK', async t => {
  const project = await restProject();
  const provider = await sampleProvider(t, project.scratch.path, 'sample-rest-fixture-token', rows);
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
