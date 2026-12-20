// Packed acceptance of the public Client Checkpoint connection: a clean
// installation of the packed packages, the public Client in separate
// processes and the installed Remote Host as a separate, restarted process.
// Submissions use the current epoch-bound reference and the public result,
// replay and refusal controls.
// Applications use public @actql/node and @actql/sdk entries; they never
// open a journal or owner.
import assert from 'node:assert/strict';
import {spawn, spawnSync} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {once} from 'node:events';
import {mkdir, mkdtemp, readFile, readdir, realpath, rm, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {canonicalText} from './check-canonical-json.mjs';
import {packedClientPackage, packedNpmCache, pinnedDuckDBPackage} from './packed-client-packages.mjs';
import {adoptNativeLocalForTest} from './fixtures/native-local-adoption.mjs';
import {writeFiniteValuesOperatorFixture} from './test-native-local-source-result.mjs';

import type {KeyObject} from 'node:crypto';

const repository = fileURLToPath(new URL('../', import.meta.url));
const accountBoundaryOnly = process.argv.includes('--account-boundary-only');
const build = join(repository, '_build');
await mkdir(build, {recursive: true});
// The installed application must not resolve files from the source checkout.
const externalScratch = join(repository, '..', '.codex-scratch');
await mkdir(externalScratch, {recursive: true});
const root = await mkdtemp(join(externalScratch,
  'client-checkpoint-package-'));
const environment: NodeJS.ProcessEnv = {...process.env,
  npm_config_cache: packedNpmCache(root)};

function run(command: string, args: string[], cwd = root) {
  const result = spawnSync(command, args, {cwd, env: environment,
    encoding: 'utf8', timeout: command === 'npm' && args[0] === 'pack' ? 180000 : 60000});
  if (result.error || result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed:\n` +
      `${result.stdout}\n${result.stderr}`, {cause: result.error});
  }
  return result.stdout;
}

for (const name of ['client-wire', 'sdk', 'run-host-core', 'local-node',
  'node']) {
  await packedClientPackage({repository, name, destination: root,
    pack: () => run('npm', ['pack', '--pack-destination', root, '--json'],
      join(repository, 'packages', name))});
}
await writeFile(join(root, 'package.json'),
  '{"private":true,"type":"module"}\n');
run('npm', ['install', '--ignore-scripts', '--no-save', await pinnedDuckDBPackage(repository), ...[
  'client-wire', 'sdk', 'run-host-core', 'local-node', 'node'].map(name =>
  join(root, `actql-${name}-0.0.0-development.tgz`))]);
assert.deepEqual((await readdir(join(root, 'node_modules', '@actql'))).sort(),
  ['client-wire', 'local-node', 'node', 'run-host-core', 'sdk']);
// The light SDK carries no runtime, DuckDB or Store code.
const sdkFiles = (await readdir(join(root, 'node_modules/@actql/sdk'))).sort();
assert.deepEqual(sdkFiles.filter(name => /\.(m?js|json)$/u.test(name)),
  ['check-presentation.mjs', 'check-reason-catalog.generated.js', 'checkpoints.mjs',
    'connection-string.mjs', 'host-port.mjs', 'index.mjs', 'json-value-wire.generated.mjs',
    'loopback-http-unavailable.mjs', 'loopback-http.mjs', 'operation-formats.mjs',
    'operation-presentation.mjs', 'package.json', 'result-schema.mjs', 'source-query.mjs']);

run('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
  '-subj', '/CN=localhost',
  '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1']);
// Keep npm on the inherited trust configuration. Only now add the generated
// loopback certificate for child clients, retaining any inherited extra roots.
const inheritedCa = environment.NODE_EXTRA_CA_CERTS;
const clientCa = join(root, 'client-ca.pem');
await writeFile(clientCa, Buffer.concat([
  ...(inheritedCa ? [await readFile(inheritedCa), Buffer.from('\n')] : []),
  await readFile(join(root, 'remote.crt')),
]), {flag: 'wx'});
environment.NODE_EXTRA_CA_CERTS = clientCa;

const document = await readFile(join(repository,
  'packages/sdk/fixtures/values.json'), 'utf8');
await writeFile(join(root, 'values.json'), document);
// The Named Result is computed here from the submitted document itself,
// independently of the Host.
const expected = JSON.parse(document).stages[0].steps[0].values.rows;
await writeFile(join(root, 'expected.json'), JSON.stringify(expected));

for (const name of ['packed-account-host-boundary.mjs', 'packed-query-journal.mjs']) {
  await writeFile(join(root, name), await readFile(join(repository, 'scripts/fixtures', name)));
}
const runtime = await realpath(join(root, 'node_modules', '@actql', 'local-node', '_build', 'local-runtime'));
const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
for (const transport of ['local', 'https']) {
  for (const setting of ['omitted', 'empty', 'signing-only', 'allow']) {
    const directory = join(root, `account-boundary-${transport}-${setting}`);
    const configurationDirectory = await writeFiniteValuesOperatorFixture({
      artifactDirectory: runtime, artifact, directory, resultName: 'answer',
    });
    await adoptNativeLocalForTest({runtime, directory, configurationDirectory, environment});
  }
}
console.log(run(process.execPath, ['--test', 'packed-account-host-boundary.mjs']).trimEnd());
if (accountBoundaryOnly) {
  if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') console.error(`packed Account boundary scratch kept: ${root}`);
  else await rm(root, {recursive: true, force: true});
  process.exit(0);
}

// Retain one explicit policy from this exact installed package for both the
// published Source environment and every restarted Host installation.
const sourceBaseEnvironment: {host_policy_profile: {capacity: unknown}} = JSON.parse(await readFile(join(root, 'node_modules',
  '@actql', 'local-node', 'spec', 'local-check-environment.json'), 'utf8'));
const hostCapacityPolicy = sourceBaseEnvironment.host_policy_profile.capacity;

// The installed DuckDB source for Programs with real input: a real table,
// its checked Catalog view and the source's own read account.
await writeFile(join(root, 'source-program.json'), await readFile(join(
  repository, 'adapters/connectors/duckdb/node/examples/program.json')));
{
  const environment: Record<string, unknown> = JSON.parse(await readFile(join(repository,
    'adapters/host-node/fixtures/query-amount-environment.json'), 'utf8'));
  environment.host_policy_profile = sourceBaseEnvironment.host_policy_profile;
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = 'sha256:' + createHash('sha256')
    .update(canonicalText(environment)).digest('hex');
  const database = join(root, 'records.duckdb');
  const {DuckDBInstance} = createRequire(join(root, 'node_modules', '@actql',
    'local-node', 'package.json'))('@duckdb/node-api');
  const instance = await DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {
    await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
    await connection.run('INSERT INTO records VALUES (3,30),(1,NULL),' +
      '(2,20),(3,30)');
  } finally {
    connection.closeSync();
    instance.closeSync();
  }
  await writeFile(join(root, 'source-profile.json'), JSON.stringify({
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
    version: 'actql-installed-duckdb-source/0.1', database, schema: 'main',
    table: 'records', sourceRef: 'connector://crm/main/r#v',
    checkEnvironmentWire: canonicalText(environment),
    accountConfigurationWire: canonicalText({
      version: 'actql-execution-account-config/0.1',
      account_id: 'source-account', entries: [{entry_id: 'source-read',
        exclusions: [], operation: {any_of: ['read']}, outcome: 'allow',
        principal: {all: true}, connection: {all: true},
        resource: {all: true}}]}),
  }));
}

const pem = (key: KeyObject) => key.export({type: key.type === 'private' ? 'pkcs8'
  : 'spki', format: 'pem'});
const reviewer = generateKeyPairSync('ed25519');
const host = generateKeyPairSync('ed25519');
await writeFile(join(root, 'reviewer.pub'), pem(reviewer.publicKey));
await writeFile(join(root, 'host.key'), pem(host.privateKey), {mode: 0o600});

// The installed Remote Host process. The operator selects the account
// configuration; nothing defaults to allow. The event log records protected
// dispatches and Host decision calls for the assertions.
await writeFile(join(root, 'remote-host.mjs'), `
import assert from 'node:assert/strict';
import {appendFileSync, readFileSync} from 'node:fs';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {openInstalledRemoteHttpHost} from
  '@actql/local-node/http-host';
const mark = event => appendFileSync(process.env.EVENTS, event + '\\n');
const outcome = process.env.OUTCOME;
const canonical = value => Array.isArray(value)
  ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object'
    ? '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' +
      canonical(value[key])).join(',') + '}'
    : JSON.stringify(value);
const configuration = outcome === 'missing' ? undefined : canonical({
  version: 'actql-execution-account-config/0.1', account_id: 'remote-account',
  entries: [{entry_id: 'owner-run-result-read', exclusions: [],
      connection: {any_of: ['actql-remote-host']},
      operation: {any_of: ['read']}, outcome: 'allow',
      principal: {any_of: [userInfo().username]},
      resource: {any_of: process.env.ACQUIRED === '1'
        ? ['result/b', 'result/c', 'run'] : ['result/answer', 'run']}},
    {entry_id: 'run-acceptance', exclusions: [],
      connection: {any_of: ['actql-remote-host']},
      operation: {any_of: ['write']}, outcome, principal: {all: true},
      resource: {any_of: ['duckdb-acquired', 'source-free-values']}}]});
const tokens = new Map([['owner-token', userInfo().username],
  ['reviewer-token', 'reviewer-principal'],
  ['reader-token', 'reader-principal'],
  ['stranger-token', 'stranger-principal']]);
const decide = process.env.DECIDE === 'none' ? undefined : view => {
  mark('decide');
  return {decision: process.env.DECIDE, subject: view.subject,
    authority: 'host-policy'};
};
const installation = {
  directory: process.env.STATE,
  hostCapacityPolicy: ${JSON.stringify(hostCapacityPolicy)},
  ...(process.env.ACQUIRED === '1' ?
    {sourceProfilePath: new URL('source-profile.json',
      'file://' + process.cwd() + '/').pathname} : {}),
  authenticate: header => tokens.get(header?.replace(/^Bearer /u, '')),
  beforeDispatch() { mark('hook'); },
  authorization: {
    ...(configuration === undefined ? {} :
      {accountConfiguration: configuration}),
    reviewers: [{keyId: 'reviewer-key', reviewerId: 'reviewer',
      principalId: 'reviewer-principal',
      publicKey: readFileSync('reviewer.pub', 'utf8')}],
    reviewReaders: ['reader-principal'],
    hostKey: {keyId: 'host-key', privateKey: readFileSync('host.key', 'utf8')},
    ...(decide === undefined ? {} :
      {decide, answeringAuthorities: ['host-policy']}),
    faultInjection: mark,
  },
};
if (process.env.MISSING_ACCOUNT_SETTINGS === 'omitted') delete installation.authorization;
if (process.env.MISSING_ACCOUNT_SETTINGS === 'empty') installation.authorization = {};
if (process.env.CHECK_REVIEWER_REGISTRATION === '1') {
  const [reviewer] = installation.authorization.reviewers;
  await assert.rejects(async () => {
    const unexpected = await openInstalledRemoteHttpHost({...installation,
      directory: process.env.STATE + '.invalid-reviewer',
      authorization: {...installation.authorization, reviewers: [{...reviewer, keyId: 17}]}});
    await unexpected.close();
  }, error => {
    assert.equal((error.primaryFailure ?? error).code, 'InvalidCheckpointReviewers');
    assert.notEqual(error.cleanupPending, true);
    return true;
  });
  console.log('Reviewer registration refusal confirmed');
}
const host = await openInstalledRemoteHttpHost(installation);
const server = createServer({key: readFileSync('remote.key'),
  cert: readFileSync('remote.crt')}, host.handler);
server.listen(0, '127.0.0.1', () => {
  console.log('READY:' + server.address().port);
});
// Graceful stop: running work and retention settle before the owner exits.
process.on('SIGTERM', async () => {
  server.close();
  server.closeAllConnections();
  await host.close();
  process.exit(0);
});
`);

// One application step: a separate process using public Node/SDK entries.
await writeFile(join(root, 'client.mjs'), `
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {connect} from '@actql/node';
import {getSubmissionAttempt, getSubmissionOutcome} from '@actql/sdk';
const as = token => connect({mode: 'remote',
  endpoint: process.env.ENDPOINT, token, durability: 'durable'});
const document = readFileSync('values.json', 'utf8');
const expected = JSON.parse(readFileSync('expected.json', 'utf8'));
const save = (name, value) => writeFileSync(name + '.json',
  JSON.stringify(value));
const load = name => JSON.parse(readFileSync(name + '.json', 'utf8'));
const variant = id => {
  const value = JSON.parse(document);
  value.id = id;
  return JSON.stringify(value);
};
const step = process.argv[2];
const requestId = process.argv[3];
// A Program with real input reads the installed DuckDB source.
const acquired = process.env.ACQUIRED === '1';
const text = acquired ? readFileSync('source-program.json', 'utf8')
  : requestId === undefined ? document : variant(requestId);
const submitOptions = acquired ? {parameters: {minimum: 1}} : {};
const steps = {
  async allowed() {
    const owner = await as('owner-token');
    const execution = await owner.startSource(text, {format: 'json', ...submitOptions,
      submissionRef: owner.newSubmission({nonce: requestId})});
    assert.equal((await execution.wait()).status, 'succeeded');
    if (acquired) {
      assert.deepEqual((await execution.result('b').all()).map(row => row.id).sort(), [2, 3, 3]);
      assert.deepEqual((await execution.result('c').all()).map(row => row.id).sort(), [3, 3]);
    } else {
      assert.deepEqual(await execution.result('answer').all(), expected);
    }
    assert.deepEqual((await (await as('reviewer-token')).checkpoints())
      .items, []);
  },
  // The packed equivalent of the supported DCI-R8 producer replay control
  // in remote-checkpoint-host.test.mjs. This is separate from old-ID lookup.
  async replayed() {
    const owner = await as('owner-token');
    const submissionRef = owner.newSubmission({nonce: requestId});
    save('submitted-' + requestId, submissionRef);
    const first = await owner.startSource(text, {format: 'json', submissionRef});
    assert.equal((await first.wait()).status, 'succeeded');
    assert.deepEqual(await first.result('answer').all(), expected);
    const original = await owner.lookupSubmission(submissionRef);
    assert.equal(original.kind, 'ready');
    assert.deepEqual(original.admission.ref, first.ref);
    assert.deepEqual((await owner.startSource(text, {format: 'json', submissionRef})).ref, first.ref);
    const changed = JSON.parse(text);
    changed.stages[0].steps[0].values.rows = [{id: 999}];
    const real = globalThis.fetch;
    const responses = [];
    let submittedAttemptRef;
    globalThis.fetch = async (url, init) => {
      const path = new URL(url).pathname;
      if (path === '/actql/client/0.1/submit-intent') {
        assert.equal(submittedAttemptRef, undefined);
        submittedAttemptRef = JSON.parse(init.body).attemptRef;
      }
      const response = await real(url, init);
      responses.push({path, status: response.status});
      return response;
    };
    const attemptId = requestId + '-changed-intent';
    try {
      await assert.rejects(owner.startSource(JSON.stringify(changed), {format: 'json', submissionRef, attemptId}), error => {
        assert.equal(error.code, 'SubmissionConflict');
        assert.equal(error.cause, undefined);
        const attempt = getSubmissionAttempt(error);
        assert.equal(attempt.kind, 'conflict');
        assert.equal(attempt.reason, 'intent');
        assert.deepEqual(submittedAttemptRef, {operation: 'submit', attemptId});
        assert.deepEqual(attempt.attemptRef, submittedAttemptRef);
        assert.deepEqual(error.attemptRef, submittedAttemptRef);
        assert.deepEqual(attempt.submissionRef, submissionRef);
        assert.equal(getSubmissionOutcome(error), undefined);
        assert.deepEqual(error.submissionRef, submissionRef);
        return true;
      });
    } finally {globalThis.fetch = real;}
    // A validated invocation conflict is a typed reply, not a transport failure.
    assert.deepEqual(responses, [{path: '/actql/client/0.1/submit-intent', status: 200}]);
    assert.deepEqual(await owner.lookupSubmission(submissionRef), original);
    assert.deepEqual(await (await owner.attach(first.ref)).result('answer').all(), expected);
  },
  async refused() {
    const owner = await as('owner-token');
    const submissionRef = owner.newSubmission({nonce: requestId});
    let outcome;
    await assert.rejects(owner.startSource(text, {format: 'json', submissionRef}), error => {
      assert.equal(error.code, 'SubmissionPreparationFailed');
      outcome = getSubmissionOutcome(error);
      assert.equal(outcome.kind, 'preparation_failed');
      assert.equal(outcome.problem.code, process.env.CODE);
      assert.deepEqual(outcome.submissionRef, submissionRef);
      assert.equal(Object.hasOwn(outcome, 'admission'), false);
      return true;
    });
    assert.deepEqual(await owner.lookupSubmission(submissionRef), outcome);
    assert.deepEqual((await owner.checkpoints()).items, []);
  },
  async missingAccount() {
    const owner = await as('owner-token');
    const previous = load('submitted-epoch-replay');
    const real = globalThis.fetch;
    const submissions = [];
    globalThis.fetch = (url, init) => {
      const path = new URL(url).pathname;
      if (path.endsWith('/submit-intent')) submissions.push(path);
      return real(url, init);
    };
    try {
      const unavailable = {code: 'SubmissionEpochUnavailable'};
      assert.throws(() => owner.newSubmission({nonce: requestId}), unavailable);
      await assert.rejects(owner.startSource(text, {format: 'json'}), unavailable);
      await assert.rejects(owner.startSource(text, {format: 'json', submissionRef: previous}), unavailable);
    } finally {
      globalThis.fetch = real;
    }
    assert.deepEqual(submissions, []);
    await assert.rejects(owner.lookupSubmission(previous), {code: 'ClientConnectionDenied'});
    if (process.env.MISSING_ACCOUNT_SETTINGS === 'signing-only') {
      assert.deepEqual((await owner.checkpoints()).items, []);
    } else {
      await assert.rejects(owner.checkpoints(), {code: 'ClientConnectionDenied'});
    }
  },
};
await steps[step]();
`);

async function startHost(name: string, options: NodeJS.ProcessEnv) {
  const child = spawn(process.execPath, ['remote-host.mjs'], {cwd: root,
    env: {...environment, STATE: join(root, name), EVENTS: join(root,
      `${name}.events`), OUTCOME: 'delegate', DECIDE: 'none',
    RESUME_AFTER_ANSWER: '1', HOLD_DISPATCH: '0', ...options}});
  let output = '';
  const port = await new Promise<number>((resolve, reject) => {
    const timer = setTimeout(() => {
      child.kill('SIGKILL');
      reject(new Error(`Remote Host readiness timed out: ${output}`));
    }, 30000);
    child.stdout.setEncoding('utf8').on('data', chunk => {
      output += chunk;
      const ready = output.match(/READY:(\d+)/u);
      if (ready) {
        clearTimeout(timer);
        resolve(Number(ready[1]));
      }
    });
    child.stderr.setEncoding('utf8').on('data', chunk => { output += chunk; });
    child.on('exit', code => {
      clearTimeout(timer);
      reject(new Error(`Remote Host exited before ready (${code}): ${output}`));
    });
  });
  return {child, endpoint: `https://127.0.0.1:${port}/`, output: () => output};
}
type StartedHost = Awaited<ReturnType<typeof startHost>>;
async function stopHost(started: StartedHost, signal: NodeJS.Signals = 'SIGTERM') {
  if (started.child.exitCode !== null) return;
  const stopped = once(started.child, 'exit');
  started.child.kill(signal);
  await stopped;
}
function client(started: StartedHost, step: string, args: string[] = [], extra: NodeJS.ProcessEnv = {}) {
  const result = spawnSync(process.execPath, ['client.mjs', step, ...args], {
    cwd: root, encoding: 'utf8', timeout: 60000,
    env: {...environment, ENDPOINT: started.endpoint, ...extra}});
  if (result.status !== 0) {
    throw new Error(`client ${step} ${args.join(' ')} failed:\n` +
      `${result.stdout}\n${result.stderr}\nHost:\n${started.output()}`);
  }
}
async function events(name: string) {
  try {
    return (await readFile(join(root, `${name}.events`), 'utf8'))
      .split('\n').filter(Boolean);
  } catch (error) {
    if ((error as NodeJS.ErrnoException | null | undefined)?.code === 'ENOENT') return [];
    throw error;
  }
}
// Separate counts of each protected step: the Host decision call, the
// dispatch reservation, the pre-start hook, the physical start reservation
// and the completed computation.
const STEPS = ['decide', 'dispatch_reserved', 'hook',
  'physical_start_reserved', 'acquisition_started', 'acquisition_completed',
  'computed'];
async function counts(name: string) {
  const logged = await events(name);
  return Object.fromEntries(STEPS.map(step =>
    [step, logged.filter(item => item === step).length]));
}
const none = Object.fromEntries(STEPS.map(step => [step, 0]));
const ran = (extra: Record<string, number> = {}) => ({...none, dispatch_reserved: 1, hook: 1,
  physical_start_reserved: 1, computed: 1, ...extra});
async function withHost(name: string, options: NodeJS.ProcessEnv,
    work: (started: StartedHost) => void | Promise<void>) {
  const started = await startHost(name, options);
  try { return await work(started); }
  finally { await stopHost(started); }
}
// Allow executes without a Checkpoint. Denied or missing Accounts must not dispatch.
await withHost('allow', {OUTCOME: 'allow', DECIDE: 'permit', CHECK_REVIEWER_REGISTRATION: '1'}, started => {
  assert.match(started.output(), /Reviewer registration refusal confirmed/u);
  client(started, 'allowed', ['allow-a']);
});
assert.deepEqual(await counts('allow'), ran());
await withHost('epoch-replay', {OUTCOME: 'allow'}, started =>
  client(started, 'replayed', ['epoch-replay']));
assert.deepEqual(await counts('epoch-replay'), ran());
await withHost('deny', {OUTCOME: 'deny'}, started =>
  client(started, 'refused', ['deny-a'], {CODE: 'ACTQL_E_ACCOUNT_DENIED'}));
assert.deepEqual(await counts('deny'), none);
// Use the same root after a cold process restart for each missing-Account
// configuration. Replay a real reference previously issued by an Allow Host.
for (const settings of ['omitted', 'empty', 'signing-only']) {
  const name = `missing-account-${settings}`;
  for (const phase of ['initial', 'cold']) {
    await withHost(name, {OUTCOME: 'missing', MISSING_ACCOUNT_SETTINGS: settings}, started =>
      client(started, 'missingAccount', [`${name}-${phase}`],
        {MISSING_ACCOUNT_SETTINGS: settings}));
    assert.deepEqual(await counts(name), none);
    console.log(`packed missing Account: ${settings} (${phase})`);
  }
}

// Delegate can use an immediate Host permit or rejection.
await withHost('permit', {DECIDE: 'permit'}, started =>
  client(started, 'allowed', ['permit-a']));
assert.deepEqual(await counts('permit'), ran({decide: 1}));
await withHost('reject', {DECIDE: 'reject'}, started =>
  client(started, 'refused', ['reject-a'],
    {CODE: 'ACTQL_E_DELEGATION_REJECTED'}));
assert.deepEqual(await counts('reject'), {...none, decide: 1});

// Epoch-bound submission does not defer pre-Run work.
await withHost('new-epoch-deferred', {}, started =>
  client(started, 'refused', ['new-epoch-deferred'], {CODE: 'ACTQL_E_DELEGATION_UNAVAILABLE'}));
assert.deepEqual(await counts('new-epoch-deferred'), none);

await withHost('source-allow', {OUTCOME: 'allow', ACQUIRED: '1'}, started =>
  client(started, 'allowed', ['source-allow'], {ACQUIRED: '1'}));
assert.deepEqual(await counts('source-allow'),
  ran({acquisition_started: 1, acquisition_completed: 1}));
console.log('packed Checkpoint submission and refusal controls passed');
// A failed run keeps its installation, states and event logs for diagnosis.
if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
  console.error(`packed client Checkpoint scratch kept: ${root}`);
} else {
  await rm(root, {recursive: true, force: true});
}
