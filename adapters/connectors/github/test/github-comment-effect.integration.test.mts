// Public Client acceptance of the GitHub Issue comment Effect on the standard
// installed HTTPS Host, against an independent HTTPS fixture that answers as
// the GitHub GraphQL API. Every expectation (subjects, bodies, comment count)
// is written by hand from the fixture's tables; nothing is derived from
// product output.
import assert from 'node:assert/strict';
import {execFileSync, fork} from 'node:child_process';
import {generateKeyPairSync, sign, verify, type KeyObject} from 'node:crypto';
import {once} from 'node:events';
import {mkdir, mkdtemp, readdir, readFile, rm, writeFile} from
  'node:fs/promises';
import {createServer} from 'node:https';
import {realpathSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';
import {userInfo} from 'node:os';
import {basename, isAbsolute, join, relative, sep} from 'node:path';
import test, {after, type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import type {AddressInfo} from 'node:net';
import type {FixtureModelPorts} from '../../../../scripts/fixtures/source-multi-infer-evidence.mjs';
import {providerBindingOriginals} from '../../../../scripts/fixtures/model-provider-binding-fixture.mjs';
import {configuration as modelConfiguration, expected as expectedModelRows, program as modelProgram} from
  '../../../../scripts/fixtures/installed-infer-fixture.mjs';
import {connect, type RunReference} from '../../../../packages/sdk/index.mjs';
import type {ColdSavedInput, ColdSavedReceipt} from './github-comment-saved-child.fixture.mjs';
import {observeHostSqlite} from '../../../host-node/fixtures/host-sqlite-observation.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {assertOneCommentAfterLostReply, githubCommentProgram, logicalCommentBody, loseCommentReply,
  openGithubCommentExchange, requireGithubCommentPreview, requireUnresolvedGithubComment,
  type GithubCommentRow} from './github-comment-exchange.fixture.mjs';
import {commentSends} from './github-graphql.fixture.mjs';
import {INSTALLED_GITHUB_SITE_VERSION} from
  '../host/installed-github-source.mjs';
const observer = new URL('../../../host-node/fixtures/sqlite-open-record.fixture.mjs', import.meta.url);
const {observeCombinedRunJournal, registerSqliteOpenRecorder, sqliteOpens} = await import(observer.href);
const sqliteRecorder = registerSqliteOpenRecorder();
after(() => sqliteRecorder.deregister());
const {openInstalledRemoteHttpHost, publishInstalledEffect} = await import('../../../host-node/embedded-local.mjs');
const INSTALLED_GITHUB_EFFECT_VERSION = 'actql-installed-github-effect/0.1';

type Client = Awaited<ReturnType<typeof connect>>;
type Execution = Awaited<ReturnType<Client['attach']>>;
type Installation = Awaited<ReturnType<typeof installation>>;
type Host = Awaited<ReturnType<Installation['openHost']>>;
type CommentExchange = Awaited<ReturnType<typeof openGithubCommentExchange>>;
type Api = CommentExchange['api'];
type Faults = Parameters<typeof openGithubCommentExchange>[1];
type Published = Awaited<ReturnType<ReturnType<typeof import('../host/github-effect-ports.mjs').bindEffect>['publish']>>;
type CommentPreview = ReturnType<typeof requireGithubCommentPreview>;
type Recorded = ReturnType<typeof commentSends>[number];

const repository = fileURLToPath(new URL('../../../../', import.meta.url));
const scratch = join(repository, '_build', 'github-comment-effect');
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'host.key', '-out', 'host.crt', '-days', '1',
  '-subj', '/CN=localhost',
  '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
{cwd: tlsRoot, stdio: 'ignore'});
const tlsKey = await readFile(join(tlsRoot, 'host.key'));
const tlsCertificate = await readFile(join(tlsRoot, 'host.crt'));
setDefaultCACertificates([...getCACertificates('default'),
  tlsCertificate.toString('utf8')]);
after(() => process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1'
  ? console.error(`GitHub Effect TLS fixture retained: ${tlsRoot}`)
  : rm(tlsRoot, {recursive: true, force: true}));

const owner = userInfo().username;
const secret = async () => 'test-only-token';
const tokens = new Map([['owner-token', owner],
  ['reviewer-token', 'reviewer-principal']]);
const reviewerKeys = generateKeyPairSync('ed25519');
const hostKeys = generateKeyPairSync('ed25519');
const pem = (key: KeyObject) => key.export({type: key.type === 'private' ? 'pkcs8'
  : 'spki', format: 'pem'});
const signer = {keyId: 'reviewer-key', reviewerId: 'reviewer',
  sign: (bytes: Uint8Array) => sign(null, bytes, reviewerKeys.privateKey)};

const entry = (entry_id: string, outcome: string, connection: string, resource: string, operation: string) => ({
  entry_id, outcome, exclusions: [], principal: {all: true},
  connection: {any_of: [connection]}, resource: {any_of: [resource]},
  operation: {any_of: [operation]}});
// The Effect installation's account: the common apply reads each member's
// Resource and the subject checks read Issues; the comment commit is
// delegated to the reviewer unless `commit` says otherwise.
const accountConfiguration = (connection: string, {commit = 'delegate', model = false} = {}) =>
  canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'github-comment-host', entries: [
      entry('comment-commit', commit, connection, 'issue_comments', 'effect'),
      {entry_id: 'host-result-read', outcome: 'allow', exclusions: [],
        principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
        resource: {any_of: ['result/answer']}, operation: {any_of: ['read']}},
      {entry_id: 'host-run', outcome: 'allow', exclusions: [],
        principal: {all: true}, connection: {all: true},
        resource: {all: true}, operation: {any_of: ['write']}},
      // The controller Run read does not grant any named Result read.
      entry('host-run-read', 'allow', 'actql-remote-host', 'run', 'read'),
      ...(model ? [{entry_id: 'model-infer', outcome: 'allow', exclusions: [],
        principal: {any_of: [owner]}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['infer']}}] : []),
      {...entry('target-read', 'allow', connection, 'issues', 'read'),
        resource: {any_of: ['issue_comments', 'issues']}}]});

const checkpointAuthorization = (accountConfiguration: string) => ({
  accountConfiguration,
  reviewers: [{keyId: 'reviewer-key', reviewerId: 'reviewer',
    principalId: 'reviewer-principal', publicKey: pem(reviewerKeys.publicKey)}],
  reviewReaders: ['reviewer-principal'],
  hostKey: {keyId: 'host-key', privateKey: pem(hostKeys.privateKey)},
  leaseMs: 10_000, resumeAfterAnswer: false});

async function savedModelHost(onCall: () => void) {
  const base = JSON.parse(await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8'));
  const {installation: modelInstallation, taskCid} = modelConfiguration(base);
  const checked = (value: {$tag: number; _0: unknown}) => {
    assert.equal(value.$tag, 1, 'the Model request has common physical admission');
    return value._0;
  };
  return {modelInstallation, hostCapacityPolicy: base.host_policy_profile.capacity, llm: {transport: (moon: FixtureModelPorts) => [{
    providerId: 'models/packed',
    bindingOriginals: providerBindingOriginals('models/packed', {selector: 'packed-risk-model'}),
    invoke() { throw new Error('UnpreparedModelCall'); },
    validatePrompt(actual: string, selector: string, wire: string) {
      return actual === taskCid && selector === 'packed-risk-model' &&
        JSON.parse(wire).format === 'packed-risk/0.1';
    },
    quantityCapacity: {limits: {tokens: 33n, costUnits: 0n, durationMs: 500n},
      perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}},
    observeEgress: () => ({_0: 'public', _1: 'fixture-region', _2: false, _3: false}),
    physicalPreflight: (request: unknown) => moon.clientProgramModelRequestPreflight(
      () => ({_0: true, _1: checked(moon.clientProgramModelPhysicalRequestPlan(request, 1000n, 33n, 0n,
        500n, () => {
          onCall();
          assert.equal(moon.clientProgramModelRequestInput(request, 'text'), '"urgent"');
          return moon.clientProgramModelResponse(request, '{"reason":null,"risk":"high"}',
            'packed-risk-model', 'packed-request', 1n, 2n, new Date().toISOString());
        }))}), () => true),
  }]}};
}

async function installation(t: TestContext, {faults = [], commit, existingCombined = false}:
  {faults?: Faults; commit?: string; existingCombined?: boolean} = {}) {
  const {state, api} = await openGithubCommentExchange(t, faults);
  const root = await mkdtemp(join(scratch, 'host-'));
  const closers: Array<() => unknown> = [];
  t.after(async () => {
    for (const close of closers.reverse()) await close();
    if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
      t.diagnostic(`Retained GitHub Effect Host fixture: ${root}`);
    } else await rm(root, {recursive: true, force: true});
  });
  const authority = generateKeyPairSync('ed25519');
  await writeFile(join(root, 'credential.key'), authority.privateKey.export({
    type: 'pkcs8', format: 'pem'}));
  const sitePath = join(root, 'github-site.json');
  await writeFile(sitePath, JSON.stringify({
    version: INSTALLED_GITHUB_SITE_VERSION, apiOrigin: api.origin,
    owner: 'octocat', repo: 'hello', namespaceId: 'namespace-a',
    environment: 'test', siteKey: 'github-site', siteGeneration: 1,
    credentialAuthorityId: 'host-credential-authority',
    credentialKeyId: 'host-credential-key',
    credentialPrivateKeyPath: join(root, 'credential.key'),
    journalRoot: join(root, 'credential-journal'),
    tokenEnvironment: 'ACTQL_TEST_GITHUB_TOKEN', caPath: api.caPath}));
  const connection = `github:${new URL(api.origin).host}/octocat/hello`;
  const configuration = accountConfiguration(connection, {commit, model: existingCombined});
  const effectProfilePath = join(root, 'effect-profile.json');
  await writeFile(effectProfilePath, JSON.stringify({
    version: INSTALLED_GITHUB_EFFECT_VERSION, siteProfilePath: sitePath,
    publicationPath: join(root, 'github-publication.json'),
    connectorId: 'gh-hello', accountConfigurationWire: configuration,
    writes: [{resource: 'issue_comments', sources: [
      {target: 'subject_id', field: 'node_id', null_behavior: 'reject'},
      {target: 'body', field: 'comment', null_behavior: 'reject'}]}]}));
  const hostRoot = join(root, 'state');
  let modelCalls = 0;
  const model = existingCombined ? await savedModelHost(() => modelCalls++) : undefined;
  const openHost = async (enableEffect = true, selectAuthorization?: (accountConfiguration: string) =>
      Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']) => {
    const host = await openInstalledRemoteHttpHost({directory: hostRoot,
      authenticate: header => tokens.get(header?.replace(/^Bearer /u, '') as string),
      ...(enableEffect ? {effectProfilePath, resolveEffectSecret: secret} : {}),
      ...model, authorization: (selectAuthorization ?? checkpointAuthorization)(configuration)});
    const server = createServer({key: tlsKey, cert: tlsCertificate},
      host.handler);
    await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
    let closed = false;
    const close = async () => {
      if (closed) return;
      closed = true;
      server.closeAllConnections?.();
      await new Promise(resolve => server.close(resolve));
      await host.close();
    };
    closers.push(close);
    const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
    const as = async (token: string) => {
      const client = await connect({mode: 'remote', endpoint, token,
        durability: 'durable'});
      closers.push(() => client.close());
      return client;
    };
    return {as, close};
  };
  let original: RunReference | undefined;
  let observeJournal: ReturnType<typeof observeCombinedRunJournal> | undefined;
  if (existingCombined) {
    await mkdir(hostRoot);
    observeJournal = observeCombinedRunJournal(hostRoot);
    const priorHost = await openHost(false);
    const client = await priorHost.as('owner-token');
    const execution = await client.start(modelProgram, {submissionRef: client.newSubmission({nonce: 'existing-combined-result'})});
    const saved = await execution.wait();
    assert.equal(saved.status, 'succeeded', JSON.stringify(saved));
    assert.equal(modelCalls, 1);
    assert.deepEqual(await execution.result('answer').all(), expectedModelRows);
    original = execution.ref;
    await client.close();
    await priorHost.close();
  }
  const published = await publishInstalledEffect({effectProfilePath,
    directory: hostRoot, resolveEffectSecret: secret, hostCapacityPolicy: model?.hostCapacityPolicy}) as Published;
  const [mapping] = published.mappings;
  // Alter the one durable Effect input body (named by the Store's
  // `effect-source` holding manifest) while the Host is stopped.
  const alterEffectInput = async () => {
    const objects: string[] = [];
    const walk = async (directory: string): Promise<void> => {
      for (const item of await readdir(directory, {withFileTypes: true})) {
        const path = join(directory, item.name);
        if (item.isDirectory()) await walk(path);
        else if (item.name.endsWith('.json') &&
            directory.includes('physical-holdings')) {
          const holding = JSON.parse(await readFile(path, 'utf8'));
          const store = directory.slice(0,
            directory.indexOf('physical-holdings'));
          if (holding.namespace === 'effect-source') {
            objects.push(...holding.objects.map((object: {cid: string}) =>
              join(store, 'objects', object.cid.slice(7))));
          }
        }
      }
    };
    await walk(hostRoot);
    assert.equal(objects.length, 1, 'one durable Effect input');
    const bytes = await readFile(objects[0]);
    bytes[bytes.length - 1] ^= 0x01;
    await writeFile(objects[0], bytes);
  };
  const coldSaved = (ref: RunReference, readResult: boolean, observeOwners = false) => readColdSaved({directory: hostRoot,
    effectProfilePath, authorization: checkpointAuthorization(configuration),
    key: tlsKey.toString('utf8'), cert: tlsCertificate.toString('utf8'),
    owner, ref, readResult, observeOwners, hostCapacityPolicy: model?.hostCapacityPolicy});
  return {api, state, mapping, hostRoot, openHost, coldSaved, alterEffectInput, original, observeJournal,
    program: (rows: readonly GithubCommentRow[]) => githubCommentProgram(mapping, rows)};
}

async function readColdSaved(input: ColdSavedInput) {
  const child = fork(fileURLToPath(new URL('./github-comment-saved-child.fixture.mjs',
    import.meta.url)), [], {execArgv: [], timeout: 20_000,
    stdio: ['ignore', 'inherit', 'inherit', 'ipc']});
  const closed = once(child, 'close');
  let receipt: ColdSavedReceipt | undefined;
  let sendFailure: Error | null | undefined;
  child.once('message', message => { receipt = message as ColdSavedReceipt; });
  child.send(input, error => { sendFailure = error; });
  const exit = await closed;
  if (sendFailure) throw sendFailure;
  assert.deepEqual(exit, [0, null], 'the cold reader and its Host returned');
  assert.equal(receipt?.pid, child.pid);
  assert.equal(receipt?.firstClose, true);
  return receipt!;
}

async function waitFor<T>(check: () => T | PromiseLike<T>, {attempts = 400} = {}) {
  for (let attempt = 0; attempt < attempts; attempt++) {
    const value = await check();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 25));
  }
  throw new Error('WaitForTimeout');
}

const terminal = ['succeeded', 'failed', 'needs_reconciliation', 'cancelled'];

// Submit and wait until the Run is held for approval or has ended.
async function submitted(setup: Installation, host: Host, requestId: string, rows: readonly GithubCommentRow[]) {
  const client = await host.as('owner-token');
  const execution = await client.startSource(setup.program(rows), {format: 'json',
    submissionRef: client.newSubmission({nonce: requestId})});
  const state = await waitFor(async () => {
    const current = await execution.status();
    return current.status === 'waiting_checkpoint' ||
      terminal.includes(current.status) ? current : undefined;
  });
  return {execution, state};
}

async function approve(host: Host, execution: Execution, expected?: CommentPreview) {
  const reviewer = await host.as('reviewer-token');
  const [checkpoint] = (await reviewer.checkpoints()).items;
  assert.equal(checkpoint?.kind, 'effect_set');
  if (expected !== undefined) {
    assert.equal(checkpoint.checkpointId, expected.checkpointId);
    assert.equal(checkpoint.checkpointCid, expected.checkpointCid);
    assert.ok(checkpoint.subject.kind === 'run_unit');
    assert.equal(checkpoint.subject.runId, expected.runId);
  }
  const answer = await reviewer.resolveCheckpoints([
    {checkpoint, decision: 'approved'}], {signer: {...signer,
    authorityScopeCid: execution.ref.authorityScopeCid}});
  assert.deepEqual(answer.results.map(item => item.status), ['committed']);
}

// Approve the held Set from a separate Host process and close it, so no Host
// is running when a test then changes the input or the provider; nothing
// has been sent at that point.
async function approvedAndStopped(setup: Installation, first: Host, execution: Execution, expected?: CommentPreview) {
  await first.close();
  const reviewer = await setup.openHost();
  await approve(reviewer, execution, expected);
  await reviewer.close();
  assert.equal(commentSends(setup.api).length, 0,
    'nothing is sent before the approved Set is resumed');
}

// Resume the Run in a new Host process and wait for its end.
async function resumed(setup: Installation, execution: Execution) {
  const host = await setup.openHost();
  const attached = await (await host.as('owner-token')).attach(execution.ref);
  const state = await waitFor(async () => {
    const current = await attached.status();
    return terminal.includes(current.status) ? current : undefined;
  });
  return {host, attached, state};
}

const subjectChecks = (api: Api) => api.seen()
  .filter(entry => entry.pathname === '/graphql')
  .map(entry => JSON.parse(entry.body) as Recorded)
  .filter(request => request.query.startsWith('query ActqlCommentSubject('));

const confirmationReads = (api: Api) => api.seen().filter(entry => entry.pathname === '/graphql')
  .map(entry => JSON.parse(entry.body) as Recorded)
  .filter(request => request.query.startsWith('query ActqlConfirmComment('));

function assertAppliedCommentHistory(saved: ColdSavedReceipt, ref: RunReference) {
  assert.ok(saved.observations);
  const {first, next, changed} = saved.observations;
  const observedEffect = (views: typeof first) => {
    assert.deepEqual(views.ref, ref);
    assert.ok(views.owners.some(view => view.owner === 'run' && view.kind === 'observed'));
    const effects = views.owners.filter(view => view.owner === 'effect');
    assert.equal(effects.length, 1);
    const effect = effects[0]!;
    assert.equal(effect.kind, 'observed');
    assert.ok('snapshot' in effect);
    assert.deepEqual(effect.snapshot, {revision: 3, value: {state: 'applied'}});
    return effect;
  };
  const page = observedEffect(first);
  assert.equal(page.history.kind, 'page');
  assert.deepEqual(page.history.entries.map(({revision, state}) => [revision, state]), [[1, 'prepared']]);
  const cursor = page.history.cursor;
  assert.ok(cursor);
  assert.deepEqual(cursor.owner, page.ownerRef);
  const fields = cursor.value.split('.');
  assert.equal(fields.length, 2);
  const [claim, signature] = fields;
  assert.ok(claim && signature);
  const preimage = Buffer.from(claim, 'base64url');
  assert.equal(verify(null, preimage, hostKeys.publicKey,
    Buffer.from(signature, 'base64url')), true);
  const signed = JSON.parse(preimage.toString('utf8'));
  assert.deepEqual(signed.ref, ref);
  assert.deepEqual(signed.owner, page.ownerRef);
  const continuation = observedEffect(next);
  assert.deepEqual(continuation.ownerRef, page.ownerRef);
  assert.equal(continuation.history.kind, 'page');
  assert.deepEqual(continuation.history.entries.map(({revision, state}) => [revision, state]),
    [[2, 'dispatching'], [3, 'applied']]);
  const refused = observedEffect(changed);
  assert.deepEqual(refused.ownerRef, page.ownerRef);
  assert.deepEqual(refused.history, {kind: 'cursor_mismatch'});
}

test('an existing combined Host publishes and observes a GitHub Effect with zero legacy SQLite opens', async t => {
  const setup = await installation(t, {existingCombined: true});
  assert.ok(setup.original);
  const host = await setup.openHost();
  const prior = await (await host.as('owner-token')).attach(setup.original);
  assert.deepEqual(prior.ref, setup.original);
  assert.equal((await prior.status()).status, 'succeeded');
  assert.deepEqual(await prior.result('answer').all(), expectedModelRows);
  t.diagnostic(`Retained Model Run attached after Effect publication: SQLite open/create attempts ${JSON.stringify(setup.observeJournal!())}`);
  const {execution, state} = await submitted(setup, host, 'comment-on-combined-root',
    [{node_id: 'I_7', comment: 'hello from actql'}]);
  assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(state));
  await approvedAndStopped(setup, host, execution);
  const {host: recovered, state: done} = await resumed(setup, execution);
  assert.equal(done.status, 'succeeded', JSON.stringify(done));
  await recovered.close();
  const priorRequests = setup.api.seen().length;
  const saved = await setup.coldSaved(execution.ref, true, true);
  assert.equal(saved.runId, done.run_id);
  assert.equal(saved.status, 'succeeded');
  assert.deepEqual(saved.rows, [{node_id: 'I_7', comment: 'hello from actql'}]);
  assertAppliedCommentHistory(saved, execution.ref);
  assert.equal(saved.journal?.legacy, 0);
  assert.ok(saved.journal.combined > 0);
  assert.equal(setup.api.seen().length, priorRequests);
  assert.deepEqual(commentSends(setup.api).map(request =>
    ({...request.variables, body: logicalCommentBody(request.variables.body)})),
  [{subjectId: 'I_7', body: 'hello from actql'}]);
  t.diagnostic(`SQLite open/create attempts: publisher and Hosts ${JSON.stringify(setup.observeJournal!())}, cold Host ${JSON.stringify(saved.journal)}`);
});

for (const existingCombined of [false, true]) {
  const rootKind = existingCombined ? 'a retained combined root' : 'a new Effect root';
  test(`${rootKind} rejects incomplete checkpoint options before opening the combined journal`, async t => {
    const setup = await installation(t, {existingCombined});
    const before = sqliteOpens.length;
    await assert.rejects(setup.openHost(true, accountConfiguration => ({
      accountConfiguration, reviewReaders: ['reviewer-principal'], leaseMs: 10_000, resumeAfterAnswer: false,
    })), (failure: unknown) => {
      const issue = failure as {code?: string; primaryFailure?: {code?: string}};
      assert.equal(issue.code, 'InstalledHostInitializationFailed');
      assert.equal(issue.primaryFailure?.code, 'InvalidCheckpointReviewers');
      return true;
    });
    assert.deepEqual(sqliteOpens.slice(before).filter((path: string) => basename(path) === 'client.sqlite3'), []);
    assert.deepEqual(commentSends(setup.api), []);
    t.diagnostic('InvalidCheckpointReviewers; combined SQLite opens=0; GitHub sends=0');
  });
}

for (const fullDatabaseId of ['7362838366', '9007199254740993']) {
  test(`an approved comment with ID ${fullDatabaseId} is sent once and survives a process restart`,
    async t => {
      const setup = await installation(t);
      setup.state.firstCommentDatabaseId = fullDatabaseId;
      const first = await setup.openHost();
      const {execution, state} = await submitted(setup, first, 'comment-once',
        [{node_id: 'I_7', comment: 'hello from actql'}]);
      assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(state));
      // Held: the subject was checked for the Preview and again by the apply
      // attempt that reached the commit decision; nothing was sent.
      assert.equal(subjectChecks(setup.api).length, 2);
      assert.equal(commentSends(setup.api).length, 0);
      await first.close();
      const second = await setup.openHost();
      await approve(second, execution);
      await second.close();
      const {host: third, state: done} = await resumed(setup, execution);
      assert.equal(done.status, 'succeeded', JSON.stringify(done));
      // Exactly one comment, on Issue 7, with the exact body.
      assert.deepEqual(setup.state.comments.map(comment => ({...comment,
        body: logicalCommentBody(comment.body)})), [{subjectId: 'I_7',
        body: 'hello from actql', fullDatabaseId}]);
      assert.deepEqual(commentSends(setup.api).map(request =>
        ({...request.variables, body: logicalCommentBody(request.variables.body)})),
      [{subjectId: 'I_7', body: 'hello from actql'}]);
      assert.match(commentSends(setup.api)[0]!.query, /node \{ id fullDatabaseId \}/u);
      const confirmations = confirmationReads(setup.api);
      assert.deepEqual(confirmations.map(request => request.variables), [{id: `IC_${fullDatabaseId}`}]);
      assert.match(confirmations[0]!.query, /IssueComment \{ id fullDatabaseId body/u);
      // The subject was checked again before the approved send.
      assert.equal(subjectChecks(setup.api).length, 3);
      await third.close();
      const priorRequests = setup.api.seen().length;
      const saved = await setup.coldSaved(execution.ref, true);
      assert.equal(saved.runId, done.run_id);
      assert.equal(saved.status, 'succeeded');
      assert.deepEqual(saved.rows, [{node_id: 'I_7', comment: 'hello from actql'}]);
      assert.equal(setup.api.seen().length, priorRequests);
      assert.equal(commentSends(setup.api).length, 1);
      assert.equal(setup.state.comments.length, 1);
    });
}

test('signed rejection cancels the original comment without a provider mutation', async t => {
  const setup = await installation(t);
  const host = await setup.openHost();
  const {execution, state} = await submitted(setup, host, 'comment-reject',
    [{node_id: 'I_7', comment: 'must not appear'}]);
  assert.equal(state.status, 'waiting_checkpoint');
  assert.equal(commentSends(setup.api).length, 0);
  const reviewer = await host.as('reviewer-token');
  const {items} = await reviewer.checkpoints({checkpointId: state.checkpoint!.id});
  assert.equal(items.length, 1);
  const [checkpoint] = items;
  assert.equal(checkpoint.kind, 'effect_set');
  assert.equal(checkpoint.checkpointCid, state.checkpoint!.checkpoint_cid);
  const answer = await reviewer.resolveCheckpoints([{checkpoint, decision: 'rejected'}],
    {signer: {...signer, authorityScopeCid: execution.ref.authorityScopeCid}});
  assert.deepEqual(answer.results.map(item => item.status), ['committed']);
  assert.equal(answer.signed.length, 1);
  const signed = JSON.parse(answer.signed[0].resolutionWire);
  assert.equal(signed.decision, 'rejected');
  assert.equal(signed.checkpoint_id, state.checkpoint!.id);
  assert.equal(signed.checkpoint_cid, state.checkpoint!.checkpoint_cid);
  assert.equal(signed.run_id, state.run_id);
  assert.equal(signed.run_definition_cid, execution.ref.runDefinitionCid);
  await host.close();

  const priorRequests = setup.api.seen().length;
  const saved = await setup.coldSaved(execution.ref, false);
  assert.equal(saved.runId, state.run_id);
  assert.equal(saved.status, 'cancelled');
  assert.equal(setup.api.seen().length, priorRequests);
  assert.deepEqual(setup.state.comments, []);
  assert.equal(commentSends(setup.api).length, 0);
});

test('the SQLite observer faults only the used ledger and its original close can be retried', async t => {
  const directory = await mkdtemp(join(scratch, 'ledger-observer-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const ledgerPath = join(realpathSync(directory), 'effect-ledger.sqlite3');
  const stalePath = join(realpathSync(directory), 'stale.sqlite3');
  const stale = new DatabaseSync(stalePath);
  const injected = new Error('InjectedLedgerCloseFailure');
  let attempts = 0;
  const read = observeHostSqlite(t, path => path === ledgerPath, close => {
    if (++attempts === 1) throw injected;
    close();
  });
  stale.prepare('SELECT 0').get();
  stale.close();
  assert.throws(() => read(prepare => prepare('SELECT 0').get()), /found none/);
  const ledger = new DatabaseSync(ledgerPath);
  ledger.exec("CREATE TABLE effect_ledger_entries(body TEXT); INSERT INTO effect_ledger_entries VALUES ('original')");
  ledger.prepare('SELECT 1').get();
  assert.equal(read(prepare => prepare('SELECT body FROM effect_ledger_entries').get()?.body), 'original');
  assert.throws(() => ledger.close(), error => error === injected);
  assert.equal(ledger.isOpen, true);
  ledger.close();
  assert.equal(attempts, 2);
  assert.equal(ledger.isOpen, false);
});

test('a recovered Ledger whose first close fails is retried by its Host owner, once',
  async t => {
    const setup = await installation(t);
    const first = await setup.openHost();
    const {execution} = await submitted(setup, first, 'comment-close-retry',
      [{node_id: 'I_7', comment: 'hello from actql'}]);
    await approvedAndStopped(setup, first, execution);
    // Interrupt the physical close of the ledger the resumed Host used.
    const root = realpathSync(setup.hostRoot);
    const counts = {attempts: 0, closes: 0};
    observeHostSqlite(t, path => {
      const fromRoot = relative(root, path);
      return !isAbsolute(fromRoot) && !fromRoot.split(sep).includes('..') &&
        basename(path) === 'effect-ledger.sqlite3';
    }, close => {
      counts.attempts++;
      if (counts.attempts === 1) throw new Error('InjectedLedgerCloseFailure');
      close();
      counts.closes++;
    });
    const {host, state} = await resumed(setup, execution);
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    await waitFor(async () => counts.closes === 1);
    await host.close();
    // Sent once; the handle was closed once, by a retry of the failed close.
    assert.equal(commentSends(setup.api).length, 1);
    assert.deepEqual(counts, {attempts: 2, closes: 1});
  });

test('a pull request or another repository\'s Issue is refused before any approval or send',
  async t => {
    for (const subject of ['PR_8', 'I_B1', 'I_GONE']) {
      const setup = await installation(t);
      const host = await setup.openHost();
      const {state} = await submitted(setup, host, `comment-${subject}`,
        [{node_id: subject, comment: 'hello'}]);
      assert.equal(state.status, 'failed', `${subject}: ${state.status}`);
      assert.equal(commentSends(setup.api).length, 0, subject);
      assert.equal(setup.state.comments.length, 0, subject);
    }
  });

test('a subject that stops being an Issue after approval is refused before the send',
  async t => {
    const setup = await installation(t);
    const first = await setup.openHost();
    const {execution} = await submitted(setup, first, 'comment-moved',
      [{node_id: 'I_7', comment: 'hello'}]);
    await approvedAndStopped(setup, first, execution);
    // After approval, the node now resolves into another repository.
    setup.state.subjects.set('I_7', {type: 'Issue', repository: 'R_other',
      number: 7});
    const {state} = await resumed(setup, execution);
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(commentSends(setup.api).length, 0);
    assert.equal(setup.state.comments.length, 0);
  });

test('a reply lost after the comment was created stays unknown and is never resent',
  async t => {
    const setup = await installation(t, {faults: [loseCommentReply]});
    const first = await setup.openHost();
    const {execution, state: held} = await submitted(setup, first, 'comment-lost',
      [{node_id: 'I_7', comment: 'hello'}]);
    const preview = requireGithubCommentPreview(held);
    await approvedAndStopped(setup, first, execution, preview);
    const {host: second, state} = await resumed(setup, execution);
    requireUnresolvedGithubComment(state, preview.runId);
    // The comment exists at the provider, and was sent exactly once.
    assert.equal(setup.state.comments.length, 1);
    assert.equal(commentSends(setup.api).length, 1);
    await second.close();
    const priorRequests = setup.api.seen().length;
    const saved = await setup.coldSaved(execution.ref, false);
    requireUnresolvedGithubComment({
      run_id: saved.runId, status: saved.status, next_action: saved.nextAction,
    }, preview.runId);
    assert.equal(setup.api.seen().length, priorRequests);
    const third = await setup.openHost();
    const reopened = await (await third.as('owner-token')).attach(execution.ref);
    const reconciled = await reopened.reconcile();
    requireUnresolvedGithubComment(reconciled, preview.runId);
    assertOneCommentAfterLostReply(setup, {subjectId: 'I_7', body: 'hello'});
  });

test('an absent original comment confirmation stays unresolved without another mutation after restart',
  async t => {
    const setup = await installation(t);
    setup.state.commentConfirmationAnswer = () => ({data: {node: null}}) as unknown as
      ReturnType<NonNullable<CommentExchange['state']['commentConfirmationAnswer']>>;
    const first = await setup.openHost();
    const {execution} = await submitted(setup, first, 'comment-unconfirmed',
      [{node_id: 'I_7', comment: 'hello'}]);
    await approvedAndStopped(setup, first, execution);
    const {host: second, state} = await resumed(setup, execution);
    assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
    assert.equal(commentSends(setup.api).length, 1);
    assert.equal(setup.state.comments.length, 1);
    assert.deepEqual(confirmationReads(setup.api).map(request => request.variables), [{id: 'IC_1000'}]);
    await second.close();
    const third = await setup.openHost();
    const again = await (await third.as('owner-token')).attach(execution.ref);
    assert.equal((await waitFor(async () => {
      const current = await again.status();
      return terminal.includes(current.status) ? current : undefined;
    })).status, 'needs_reconciliation');
    assert.equal(commentSends(setup.api).length, 1);
    assert.equal(setup.state.comments.length, 1);
  });

test('an account allow without approval sends nothing: the Mapping requires approval',
  async t => {
    const setup = await installation(t, {commit: 'allow'});
    const host = await setup.openHost();
    const {state} = await submitted(setup, host, 'comment-allow',
      [{node_id: 'I_7', comment: 'hello'}]);
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(commentSends(setup.api).length, 0);
    assert.equal(setup.state.comments.length, 0);
  });

test('an Effect input altered after approval is refused before any send',
  async t => {
    const setup = await installation(t);
    const first = await setup.openHost();
    const {execution} = await submitted(setup, first, 'comment-altered',
      [{node_id: 'I_7', comment: 'hello'}]);
    await approvedAndStopped(setup, first, execution);
    await setup.alterEffectInput();
    const {state} = await resumed(setup, execution);
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(commentSends(setup.api).length, 0);
    assert.equal(setup.state.comments.length, 0);
  });

// Several rows of one member: their canonical order may differ from the
// input order, and equal rows stay separate operations.
for (const [name, rows, bodies] of [
  ['two rows whose canonical order reverses the input',
    [{node_id: 'I_7', comment: 'first'}, {node_id: 'I_7', comment: 'second'}],
    ['first', 'second']],
  ['two equal rows',
    [{node_id: 'I_7', comment: 'same'}, {node_id: 'I_7', comment: 'same'}],
    ['same', 'same']],
] as const) {
  test(`${name}: held, restarted, approved, sent exactly once each`,
    async t => {
      const setup = await installation(t);
      const first = await setup.openHost();
      const {execution, state} = await submitted(setup, first,
        `comment-rows-${bodies.join('-')}`, rows);
      assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(state));
      assert.equal(commentSends(setup.api).length, 0);
      await first.close();
      const second = await setup.openHost();
      await approve(second, execution);
      await second.close();
      const {host: third, state: done} = await resumed(setup, execution);
      assert.equal(done.status, 'succeeded', JSON.stringify(done));
      const sent = () => commentSends(setup.api).map(request =>
        logicalCommentBody(request.variables.body)).sort();
      assert.deepEqual(sent(), bodies);
      assert.deepEqual(setup.state.comments.map(comment =>
        [comment.subjectId, logicalCommentBody(comment.body)]).sort(),
      bodies.map(body => ['I_7', body]));
      assert.equal(new Set(commentSends(setup.api).map(request =>
        /sha256:[0-9a-f]{64}/u.exec(request.variables.body)?.[0])).size, bodies.length);
      await third.close();
      // A further restart sends nothing more.
      const fourth = await setup.openHost();
      const again = await (await fourth.as('owner-token'))
        .attach(execution.ref);
      assert.equal((await again.status()).status, 'succeeded');
      assert.deepEqual(sent(), bodies);
    });
}
