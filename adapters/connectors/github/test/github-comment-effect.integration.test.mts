// Public Client acceptance of the GitHub Issue comment Effect on the standard
// installed HTTPS Host, against an independent HTTPS fixture that answers as
// the GitHub GraphQL API. Every expectation (subjects, bodies, comment count)
// is written by hand from the fixture's tables; nothing is derived from
// product output.
import assert from 'node:assert/strict';
import {execFileSync, fork} from 'node:child_process';
import {createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign, verify, type KeyObject} from 'node:crypto';
import {once} from 'node:events';
import {mkdir, mkdtemp, readFile, rm, writeFile} from
  'node:fs/promises';
import {createServer} from 'node:https';
import {registerHooks} from 'node:module';
import {realpathSync} from 'node:fs';
import {connect as connectLocal} from '@actql/node';
import {openInstalledRemoteHttpHost as openAdoptedHttpHost} from '@actql/local-node/http-host';
import {DatabaseSync} from 'node:sqlite';
import {userInfo} from 'node:os';
import {basename, join} from 'node:path';
import test, {after, type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import type {AddressInfo} from 'node:net';
import type {FixtureModelPorts} from '../../../../scripts/fixtures/source-multi-infer-evidence.mjs';
import {providerBindingOriginals} from '../../../../scripts/fixtures/model-provider-binding-fixture.mjs';
import {configuration as modelConfiguration, expected as expectedModelRows, program as modelProgram} from
  '../../../../scripts/fixtures/installed-infer-fixture.mjs';
import {observeEffectInput} from '../../../../scripts/fixtures/observe-effect-input-retirement.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from
  '../../../../scripts/test-native-local-source-result.mjs';
import type {RunReference} from '../../../../packages/sdk/index.mjs';
import type {ColdSavedInput, ColdSavedReceipt} from './github-comment-saved-child.fixture.mjs';
import {failFirstCombinedJournalClose} from '../../../site-node/combined-journal-close.fixture.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {assertOneCommentAfterLostReply, githubCommentProgram, logicalCommentBody, loseCommentReply,
  openGithubCommentExchange, requireGithubCommentPreview, requireUnresolvedGithubComment,
  type GithubCommentRow} from './github-comment-exchange.fixture.mjs';
import {commentSends, graphqlRoute} from './github-graphql.fixture.mjs';
import type {createInstalledRowEffectCommit} from '../../../host-node/installed-row-effect-commit.mjs';
import type {RunJournalRowDispatch} from '../../../host-node/installed-row-effect-physical-route.mjs';

type AdmitRow = ReturnType<typeof createInstalledRowEffectCommit>['admitRow'];
const admissionProbeKey = Symbol.for('actql.test.github-comment-claim');
const dispatchProbeKey = Symbol.for('actql.test.github-comment-reclaim');
const claimProbes = globalThis as typeof globalThis & {
  [admissionProbeKey]?: (admit: AdmitRow, input: Parameters<AdmitRow>[0]) => ReturnType<AdmitRow>;
  [dispatchProbeKey]?: (moon: unknown, dispatch: RunJournalRowDispatch,
    work: Parameters<RunJournalRowDispatch>[0]) => ReturnType<RunJournalRowDispatch>;
};
const commitUrl = new URL('../../../host-node/installed-row-effect-commit.mjs', import.meta.url);
const originalCommitUrl = new URL('?original', commitUrl).href;
const dispatchUrl = new URL('../../../host-node/installed-row-effect-physical-route.mjs', import.meta.url);
const originalDispatchUrl = new URL('?original', dispatchUrl).href;
// Submit and approve through the installed Host. Inject the alternate
// request at row admission and re-present the claim at the Journal boundary.
const commitProbeUrl = 'data:text/javascript,' + encodeURIComponent(`
  import {createInstalledRowEffectCommit as original} from ${JSON.stringify(originalCommitUrl)};
  export * from ${JSON.stringify(originalCommitUrl)};
  export function createInstalledRowEffectCommit(options) {
    const commit = original(options);
    return {...commit, admitRow(input) {
      const probe = globalThis[Symbol.for('actql.test.github-comment-claim')];
      return probe === undefined ? commit.admitRow(input) : probe(commit.admitRow, input);
    }};
  }
`);
const dispatchProbeUrl = 'data:text/javascript,' + encodeURIComponent(`
  import {bindRunJournalEffectRecovery as original} from ${JSON.stringify(originalDispatchUrl)};
  export * from ${JSON.stringify(originalDispatchUrl)};
  export function bindRunJournalEffectRecovery(...args) {
    const recovery = original(...args);
    return {...recovery, dispatch(recorded) {
      const dispatch = recovery.dispatch(recorded);
      return work => {
        const probe = globalThis[Symbol.for('actql.test.github-comment-reclaim')];
        return probe === undefined ? dispatch(work) : probe(args[0], dispatch, work);
      };
    }};
  }
`);
const claimProbeHooks = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  if (resolved.url === commitUrl.href) return {url: commitProbeUrl, shortCircuit: true};
  if (resolved.url === dispatchUrl.href) return {url: dispatchProbeUrl, shortCircuit: true};
  return resolved;
}});
after(() => claimProbeHooks.deregister());
const {connect} = await import('../../../../packages/sdk/index.mjs');
const {INSTALLED_GITHUB_SITE_VERSION} = await import('../host/installed-github-source.mjs');
const github = await import('../../../../_build/js/release/build/connectors/github/host_node/host_node.js');
const observer = new URL('../../../host-node/fixtures/sqlite-open-record.fixture.mjs', import.meta.url);
const {observeCombinedRunJournal, registerSqliteOpenRecorder, sqliteOpens} = await import(observer.href);
const sqliteRecorder = registerSqliteOpenRecorder();
after(() => sqliteRecorder.deregister());
const {openInstalledRemoteHttpHost} = await import('../../../host-node/embedded-local.mjs');
const {publishInstalledEffect} = await import('../../../host-node/installed-effect.mjs');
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

async function initializeAdoptedEffectOperator(t: TestContext, root: string) {
  const operatorHome = join(root, 'operator');
  const config = join(operatorHome, '.config');
  const actql = join(config, 'actql');
  for (const directory of [operatorHome, config, actql]) {
    await mkdir(directory, {mode: 0o700});
  }
  await writeFile(join(actql, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
  // The public Node Host and the Native adopter select the same operator file.
  const priorHome = process.env.HOME;
  process.env.HOME = operatorHome;
  t.after(() => {
    if (priorHome === undefined) delete process.env.HOME;
    else process.env.HOME = priorHome;
  });
}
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

async function installation(t: TestContext, {faults = [], commit, existingCombined = false, adopt = false,
  adoptedTransport = 'https'}: {faults?: Faults; commit?: string; existingCombined?: boolean;
    adopt?: boolean; adoptedTransport?: 'local' | 'https'} = {}) {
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
  const hostRoot = join(root, 'state');
  const adoptedPrincipal = 'operator', adoptedConnection = 'cli';
  const attestationResource = 'key/initial-host-attestation';
  if (adopt) await initializeAdoptedEffectOperator(t, root);
  const packageEntry = adopt ? import.meta.resolve('@actql/local-node') : undefined;
  const artifactDirectory = packageEntry === undefined ? undefined
    : realpathSync(fileURLToPath(new URL('./_build/local-runtime', packageEntry)));
  const source = artifactDirectory === undefined ? root : await writeFiniteValuesOperatorFixture({artifactDirectory,
    artifact: JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8')),
    directory: hostRoot, configuredHttps: adoptedTransport === 'https', resultName: 'answer'});
  const sitePath = join(source, 'github-site.json');
  const issuerFile = 'effect-issuer.json';
  const site = {
    version: INSTALLED_GITHUB_SITE_VERSION, apiOrigin: api.origin,
    owner: 'octocat', repo: 'hello', namespaceId: 'namespace-a',
    environment: 'test', siteKey: 'github-site', siteGeneration: 1,
    credentialAuthorityId: 'host-credential-authority',
    credentialKeyId: 'host-credential-key',
    credentialPrivateKeyPath: join(root, 'credential.key'),
    journalRoot: join(root, 'credential-journal'),
    tokenEnvironment: 'ACTQL_TEST_GITHUB_TOKEN', caPath: api.caPath};
  await writeFile(sitePath, (adopt ? canonicalJson : JSON.stringify)(site));
  const connection = `github:${new URL(api.origin).host}/octocat/hello`;
  const accountPath = join(source, 'account.json');
  let configuration = accountConfiguration(connection, {commit, model: existingCombined});
  if (adopt) {
    const account = JSON.parse(await readFile(accountPath, 'utf8'));
    const providerAccess = [entry('comment-commit', commit ?? 'delegate', connection, 'issue_comments', 'effect'),
      {...entry('target-read', 'allow', connection, 'issues', 'read'),
        resource: {any_of: ['issue_comments', 'issues']}}];
    const cancel = {...entry('original-run-cancel', 'allow', adoptedConnection, 'run', 'cancel'),
      principal: {any_of: [adoptedPrincipal]}};
    const review = residentSourceFixturePermission('reviewer-run', 'run', 'resolve');
    const attestation = residentSourceFixturePermission('host-attestation', attestationResource, 'sign');
    const issuer = residentSourceFixturePermission('effect-issuer', 'credential/' + site.credentialAuthorityId, 'issue');
    configuration = canonicalJson({...account, account_id: 'github-comment-host',
      entries: [...account.entries, ...providerAccess, cancel, review, attestation, issuer]
        .sort((left, right) => left.entry_id.localeCompare(right.entry_id))});
    await writeFile(accountPath, configuration, {mode: 0o600});
    await writeFile(join(source, issuerFile), canonicalJson({version: 'actql-config/0.1',
      native: {credential_issuer: {enabled: true, issuer_authority: site.credentialAuthorityId,
        principal: adoptedPrincipal, connection: adoptedConnection, max_uses: 1,
        expires_at: '2099-01-01T00:00:00.000Z'}}}), {mode: 0o600});
  }
  const effectProfilePath = join(source, 'effect-profile.json');
  const publicationPath = join(source, 'github-publication.json');
  const profile = {
    version: INSTALLED_GITHUB_EFFECT_VERSION, siteProfilePath: sitePath,
    publicationPath, connectorId: 'gh-hello', accountConfigurationWire: configuration,
    writes: [{resource: 'issue_comments', sources: [
      {target: 'subject_id', field: 'node_id', null_behavior: 'reject'},
      {target: 'body', field: 'comment', null_behavior: 'reject'}]}]};
  await writeFile(effectProfilePath, (adopt ? canonicalJson : JSON.stringify)(profile));
  const adoptedAuthorization = {principal: adoptedPrincipal, connection: adoptedConnection,
    realization: 'source-free-values'};
  let modelCalls = 0;
  const model = existingCombined ? await savedModelHost(() => modelCalls++) : undefined;
  const openHost = async (enableEffect = true, selectAuthorization?: (accountConfiguration: string) =>
      ReturnType<typeof checkpointAuthorization> | Omit<ReturnType<typeof checkpointAuthorization>, 'reviewers' | 'hostKey'>) => {
    const authenticate = (header: string | undefined) => {
      const token = header?.replace(/^Bearer /u, '');
      if (token === undefined) return undefined;
      return adopt && token === 'owner-token' ? adoptedPrincipal : tokens.get(token);
    };
    const account = adopt ? await readFile(accountPath) : undefined;
    const host = account !== undefined
      ? await openAdoptedHttpHost({directory: hostRoot, authenticate, resolveSourceSecret: secret, authorization: {
        ...adoptedAuthorization,
        currentAccount: principal => principal === adoptedPrincipal || principal === 'reviewer-principal'
          ? account : undefined,
      }})
      : await openInstalledRemoteHttpHost({directory: hostRoot, authenticate,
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
  let published: Published;
  if (packageEntry === undefined || artifactDirectory === undefined) {
    published = await publishInstalledEffect({effectProfilePath, directory: hostRoot,
      resolveEffectSecret: secret, hostCapacityPolicy: model?.hostCapacityPolicy}) as Published;
  } else {
    const runtimeUrl = new URL(import.meta.resolve('@actql/local-node/runtime'));
    const bindings: Pick<typeof import('../../../host-node/installed-effect.mjs'), 'publishInstalledEffectProfile'> =
      await import(new URL('./adapters/host-node/installed-effect.mjs', packageEntry).href);
    published = await bindings.publishInstalledEffectProfile(effectProfilePath, {
      root: hostRoot, principalId: adoptedPrincipal, moon: await import(runtimeUrl.href),
      runtimeUrl, resolveSecret: secret,
      baseEnvironmentWire: await readFile(new URL('./spec/local-check-environment.json', packageEntry), 'utf8'),
    }) as Published;
    const configFile = join(source, 'config.json');
    const config = JSON.parse(await readFile(configFile, 'utf8'));
    const originals = {profile_file: basename(effectProfilePath), site_file: basename(sitePath),
      publication_file: basename(publicationPath), issuer_file: issuerFile};
    config.native.local.account_id = 'github-comment-host';
    config.native.local.effect_http_installation = originals;
    config.native.local.initial_host_signing = {
      principal: adoptedPrincipal, connection: adoptedConnection, resource: attestationResource,
    };
    config.native.local.installation_files = [
      ...config.native.local.installation_files, ...Object.values(originals), 'host.json',
    ].sort();
    await writeFile(configFile, canonicalJson(config));
    await adoptNativeLocalForTest({runtime: artifactDirectory, directory: hostRoot,
      configurationDirectory: source, initializeSigning: true});
  }
  const [mapping] = published.mappings;
  const openLocal = async () => {
    const client = await connectLocal({mode: 'local', durability: 'durable',
      installation: {directory: hostRoot, resolveEffectSecret: secret}});
    const close = () => client.close();
    closers.push(close);
    return {as: async () => client, close};
  };
  // Alter the current generation of the held Effect input after the Host stops.
  const alterEffectInput = async () => {
    const input = observeEffectInput(hostRoot);
    assert.equal(input.state, 'sealed');
    const generation = join(hostRoot, 'results', 'payload-' + input.material.slice(7));
    const bytes = await readFile(generation);
    assert.ok(bytes.length > 0);
    bytes[bytes.length - 1]! ^= 0x01;
    await writeFile(generation, bytes);
  };
  const coldSaved = (ref: RunReference, readResult: boolean, observeOwners = false) => readColdSaved({directory: hostRoot,
    key: tlsKey.toString('utf8'), cert: tlsCertificate.toString('utf8'), ref, readResult, observeOwners,
    ...(adopt ? {adopted: {...adoptedAuthorization, accountPath, transport: adoptedTransport}}
      : {effectProfilePath, authorization: checkpointAuthorization(configuration), owner,
        hostCapacityPolicy: model?.hostCapacityPolicy})});
  return {api, state, mapping, hostRoot, openHost, openLocal, coldSaved, alterEffectInput, original, observeJournal,
    program: (rows: readonly GithubCommentRow[], options?: Parameters<typeof githubCommentProgram>[2]) =>
      githubCommentProgram(mapping, rows, options)};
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
async function submitted(setup: Installation, host: Host, requestId: string, rows: readonly GithubCommentRow[],
  options?: Parameters<Installation['program']>[1]) {
  const client = await host.as('owner-token');
  const execution = await client.startSource(setup.program(rows, options), {format: 'json',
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

async function resolveAdoptedComment(setup: Installation, reopened: Host, execution: Execution,
  preview: CommentPreview, transport: 'local' | 'https', decision: 'approved' | 'rejected') {
  const reviewer = await reopened.as('owner-token');
  const {items} = await reviewer.checkpoints({checkpointId: preview.checkpointId});
  assert.equal(items.length, 1);
  const [checkpoint] = items;
  assert.equal(checkpoint.checkpointCid, preview.checkpointCid);
  const answer = await (async () => {
    if (transport === 'local') {
      return decision === 'approved' ? reviewer.approve(preview.checkpointId) : reviewer.reject(preview.checkpointId);
    }
    const key = createPrivateKey(await readFile(join(setup.hostRoot, 'state', 'local-signing-key.pem')));
    const publicKey = createPublicKey(key).export({format: 'der', type: 'spki'}).subarray(-32);
    const keyId = 'sha256:' + createHash('sha256').update(canonicalJson({
      algorithm: 'ed25519', public_key: publicKey.toString('base64'),
      version: 'actql-local-signing-public-key/0.1',
    })).digest('hex');
    return reviewer.resolveCheckpoints([{checkpoint, decision}],
      {signer: {keyId, reviewerId: 'operator', authorityScopeCid: execution.ref.authorityScopeCid,
        sign: bytes => sign(null, bytes, key)}});
  })();
  assert.deepEqual(answer.results.map(item => item.status), ['committed']);
  return answer;
}

for (const adoptedTransport of ['local', 'https'] as const) {
  test(`a registered GitHub CREATE retains one approval checkpoint over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {adopt: true, adoptedTransport});
    const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
    const host = await open();
    const {execution, state} = await submitted(setup, host, 'adopted-waiting',
      [{node_id: 'I_7', comment: 'ready to review'}]);
    const preview = requireGithubCommentPreview(state);
    assert.equal(subjectChecks(setup.api).length, 1);
    assert.deepEqual(commentSends(setup.api), []);
    await host.close();

    const reopened = await open();
    const original = await (await reopened.as('owner-token')).attach(execution.ref);
    assert.deepEqual(original.ref, execution.ref);
    assert.deepEqual(requireGithubCommentPreview(await original.status()), preview);
    assert.equal(subjectChecks(setup.api).length, 1);
    assert.deepEqual(commentSends(setup.api), []);

    await resolveAdoptedComment(setup, reopened, execution, preview, adoptedTransport, 'rejected');
    const cancelled = await original.status();
    assert.equal(cancelled.status, 'cancelled');
    assert.equal(cancelled.run_id, preview.runId);
    assert.equal(subjectChecks(setup.api).length, 1);
    assert.deepEqual(commentSends(setup.api), []);
  });

  test(`a registered GitHub CREATE publishes the approved original over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {adopt: true, adoptedTransport});
    const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
    const host = await open();
    const rows = [{node_id: 'I_7', comment: 'approved after reopening'}];
    const {execution, state} = await submitted(setup, host, 'adopted-approve', rows);
    const preview = requireGithubCommentPreview(state);
    await host.close();

    const reopened = await open();
    const original = await (await reopened.as('owner-token')).attach(execution.ref);
    assert.deepEqual(original.ref, execution.ref);
    assert.deepEqual(requireGithubCommentPreview(await original.status()), preview);
    await resolveAdoptedComment(setup, reopened, execution, preview, adoptedTransport, 'approved');
    await waitFor(() => confirmationReads(setup.api).length === 1);
    const completed = await waitFor(async () => {
      const current = await original.status();
      return terminal.includes(current.status) ? current : undefined;
    });
    assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
    assert.equal(completed.run_id, preview.runId);
    assert.deepEqual(await original.result('answer').all(), rows);
    const [sent] = commentSends(setup.api);
    assert.equal(commentSends(setup.api).length, 1);
    assert.equal(sent.variables.subjectId, 'I_7');
    assert.equal(logicalCommentBody(sent.variables.body), rows[0].comment);
    assert.equal(subjectChecks(setup.api).length, 2);
    assert.deepEqual(confirmationReads(setup.api).map(read => read.variables), [{id: 'IC_1000'}]);
    await reopened.close();
    const beforeColdRead = setup.api.seen().length;
    const saved = await setup.coldSaved(execution.ref, true);
    assert.notEqual(saved.pid, process.pid);
    assert.equal(saved.runId, preview.runId);
    assert.equal(saved.status, 'succeeded');
    assert.deepEqual(saved.rows, rows);
    assert.equal(setup.api.seen().length, beforeColdRead);
  });

  test(`a registered GitHub CREATE refuses a moved Issue before the send over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {adopt: true, adoptedTransport});
    const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
    const first = await open();
    const {execution, state} = await submitted(setup, first, 'comment-moved',
      [{node_id: 'I_7', comment: 'hello'}]);
    const preview = requireGithubCommentPreview(state);
    assert.equal(subjectChecks(setup.api).length, 1);
    await first.close();

    const approving = await open();
    const original = await (await approving.as('owner-token')).attach(execution.ref);
    assert.deepEqual(requireGithubCommentPreview(await original.status()), preview);
    // The saved Preview still names the original repository.
    setup.state.subjects.set('I_7', {type: 'Issue', repository: 'R_other', number: 7});
    await resolveAdoptedComment(setup, approving, execution, preview, adoptedTransport, 'approved');
    await waitFor(() => subjectChecks(setup.api).length === 2);
    const failed = await waitFor(async () => {
      const current = await original.status();
      return terminal.includes(current.status) ? current : undefined;
    });
    assert.equal(failed.status, 'failed', JSON.stringify(failed));
    assert.equal(failed.run_id, preview.runId);
    assert.equal(subjectChecks(setup.api).length, 2);
    assert.deepEqual(commentSends(setup.api), []);
    assert.deepEqual(confirmationReads(setup.api), []);
    assert.equal(setup.state.comments.length, 0);
    assert.ok(failed.control);
    const cancellation = await original.cancel({...original.ref, cancelId: 'refused-target-cancel',
      expectedRevision: failed.control.revision});
    assert.ok(cancellation.kind === 'accepted' || cancellation.kind === 'already_satisfied');
    assert.equal(cancellation.cancellation.kind, 'already_terminal');
    assert.deepEqual(await original.status(), failed);
    await approving.close();

    const priorRequests = setup.api.seen().length;
    const saved = await setup.coldSaved(execution.ref, false);
    assert.notEqual(saved.pid, process.pid);
    assert.equal(saved.runId, preview.runId);
    assert.equal(saved.status, 'failed');
    assert.equal(setup.api.seen().length, priorRequests);
  });

  test(`a registered GitHub CREATE keeps an unknown reply without resending over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {adopt: true, adoptedTransport, faults: [loseCommentReply]});
    const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
    const first = await open();
    const {execution, state: held} = await submitted(setup, first, 'adopted-reply-lost',
      [{node_id: 'I_7', comment: 'hello'}]);
    const preview = requireGithubCommentPreview(held);
    await first.close();

    const approving = await open();
    const original = await (await approving.as('owner-token')).attach(execution.ref);
    await resolveAdoptedComment(setup, approving, execution, preview, adoptedTransport, 'approved');
    await waitFor(() => commentSends(setup.api).length === 1);
    const unknown = await waitFor(async () => {
      const current = await original.status();
      return terminal.includes(current.status) ? current : undefined;
    });
    requireUnresolvedGithubComment(unknown, preview.runId);
    assert.equal(setup.state.comments.length, 1);
    await approving.close();

    const priorRequests = setup.api.seen().length;
    const saved = await setup.coldSaved(execution.ref, false);
    assert.notEqual(saved.pid, process.pid);
    requireUnresolvedGithubComment({
      run_id: saved.runId, status: saved.status, next_action: saved.nextAction,
    }, preview.runId);
    assert.equal(setup.api.seen().length, priorRequests);

    const reopened = await open();
    const attached = await (await reopened.as('owner-token')).attach(execution.ref);
    requireUnresolvedGithubComment(await attached.reconcile(), preview.runId);
    assertOneCommentAfterLostReply(setup, {subjectId: 'I_7', body: 'hello'});
  });
}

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

function assertPublishedEffectAudit(directory: string, ref: RunReference, bindingCount: number) {
  const db = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const parsed = (row: {body?: unknown} | undefined) => {
      assert.ok(row?.body instanceof Uint8Array, 'the original audit record is retained');
      return JSON.parse(Buffer.from(row.body).toString('utf8'));
    };
    const saved = db.prepare(`SELECT body FROM actql_records WHERE namespace = 'public_index'
      AND json_extract(CAST(body AS TEXT), '$[1][1]') = ?
      AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?`).get(ref.authorityScopeCid, ref.runDefinitionCid);
    const [, [, , , indexCid, , manifestCid], receiptCid, captureCid, requestCid, attemptCid, , , , , , count]
      = parsed(saved);
    assert.equal(count, bindingCount);
    const contracts = db.prepare("SELECT body FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?");
    const read = (cid: string) => parsed(contracts.get(cid));
    const index = read(indexCid);
    const receipt = read(receiptCid);
    const capture = read(captureCid);
    assert.deepEqual([index.run_definition_cid, index.run_receipt_cid, index.captured_run_cid,
      index.result_manifest_cid, index.publication_request_cid, index.publication_attempt_cid],
    [ref.runDefinitionCid, receiptCid, captureCid, manifestCid, requestCid, attemptCid]);
    assert.equal(index.durable_result_binding_cids.length, bindingCount);
    assert.equal(Object.keys(read(manifestCid).results).length, bindingCount);
    assert.equal(read(attemptCid).publication_request_cid, requestCid);
    assert.equal(read(requestCid).run_definition_cid, ref.runDefinitionCid);
    assert.equal(receipt.captured_run_cid, capture.captured_run_cid);
    assert.match(receipt.effect_set_apply_receipt_cid, /^sha256:[0-9a-f]{64}$/);
    assert.deepEqual(Object.keys(capture.effect_context.effect_source_artifacts), ['comment']);
    const outcome = parsed(db.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_effect_row_receipt'
      AND json_extract(CAST(body AS TEXT), '$.effect_preview_cid') = ?`).get(receipt.effect_preview_cid));
    const ledger = parsed(db.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_effect_ledger_entries'
      AND json_extract(CAST(body AS TEXT), '$.outcome_receipt_cid') = ?`).get(outcome.receipt_cid));
    assert.equal(outcome.typed_outcome.state, 'applied');
    assert.equal(ledger.state, 'applied');
  } finally {
    db.close();
  }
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
  assertPublishedEffectAudit(setup.hostRoot, execution.ref, 1);
  assert.equal(saved.journal?.legacy, 0);
  assert.ok(saved.journal.combined > 0);
  assert.equal(setup.api.seen().length, priorRequests);
  assert.deepEqual(commentSends(setup.api).map(request =>
    ({...request.variables, body: logicalCommentBody(request.variables.body)})),
  [{subjectId: 'I_7', body: 'hello from actql'}]);
  t.diagnostic(`SQLite open/create attempts: publisher and Hosts ${JSON.stringify(setup.observeJournal!())}, cold Host ${JSON.stringify(saved.journal)}`);
});

for (const adoptedTransport of ['local', 'https'] as const) {
  test(`an adopted GitHub Effect without a Named Result sends once and reopens over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {adopt: true, adoptedTransport});
    const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
    const first = await open();
    const {execution, state} = await submitted(setup, first, 'adopted-comment-without-result',
      [{node_id: 'I_7', comment: 'command only'}], {publishResult: false});
    const preview = requireGithubCommentPreview(state);
    assert.deepEqual(commentSends(setup.api), []);
    await first.close();
    const second = await open();
    const run = await (await second.as('owner-token')).attach(execution.ref);
    await resolveAdoptedComment(setup, second, execution, preview, adoptedTransport, 'approved');
    await waitFor(() => confirmationReads(setup.api).length === 1);
    const done = await waitFor(async () => {
      const current = await run.status();
      return terminal.includes(current.status) ? current : undefined;
    });
    assert.equal(done.status, 'succeeded', JSON.stringify(done));
    assert.equal(done.result_available, false);
    assert.equal(subjectChecks(setup.api).length, 2);
    assert.deepEqual(confirmationReads(setup.api).map(read => read.variables), [{id: 'IC_1000'}]);
    await assert.rejects(run.result('answer').all(), {code: 'ResultAccessDenied', rowsYielded: 0});
    await second.close();

    const priorRequests = setup.api.seen().length;
    const saved = await setup.coldSaved(execution.ref, false);
    assert.equal(saved.runId, preview.runId);
    assert.equal(saved.status, 'succeeded');
    assert.equal(saved.resultAvailable, false);
    assert.equal(setup.api.seen().length, priorRequests);
    assert.deepEqual(commentSends(setup.api).map(({variables}) =>
      [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', 'command only']]);
  });
}

test('a combined GitHub Effect without a Named Result sends once and reopens as succeeded', async t => {
  const setup = await installation(t, {existingCombined: true});
  const first = await setup.openHost();
  const {execution, state} = await submitted(setup, first, 'comment-without-result',
    [{node_id: 'I_7', comment: 'command only'}], {publishResult: false});
  assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(state));
  assert.deepEqual(commentSends(setup.api), []);
  await approvedAndStopped(setup, first, execution);
  const {host, attached, state: done} = await resumed(setup, execution);
  assert.equal(done.status, 'succeeded', JSON.stringify(done));
  assert.equal(done.result_available, false);
  await assert.rejects(attached.result('answer').all(), {code: 'ResultAccessDenied', rowsYielded: 0});
  await host.close();

  const priorRequests = setup.api.seen().length;
  const saved = await setup.coldSaved(execution.ref, false, true);
  assert.equal(saved.runId, done.run_id);
  assert.equal(saved.status, 'succeeded');
  assert.equal(saved.resultAvailable, false);
  assertAppliedCommentHistory(saved, execution.ref);
  assertPublishedEffectAudit(setup.hostRoot, execution.ref, 0);
  assert.equal(saved.journal?.legacy, 0);
  assert.ok(saved.journal.combined > 0);
  assert.equal(setup.api.seen().length, priorRequests);
  assert.deepEqual(commentSends(setup.api).map(({variables}) =>
    [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', 'command only']]);
  assert.equal(setup.observeJournal!().legacy, 0);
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
      const setup = await installation(t, {adopt: true});
      setup.state.firstCommentDatabaseId = fullDatabaseId;
      const first = await setup.openHost();
      const {execution, state} = await submitted(setup, first, 'comment-once',
        [{node_id: 'I_7', comment: 'hello from actql'}]);
      const preview = requireGithubCommentPreview(state);
      assert.equal(subjectChecks(setup.api).length, 1);
      assert.equal(commentSends(setup.api).length, 0);
      await first.close();
      const second = await setup.openHost();
      const attached = await (await second.as('owner-token')).attach(execution.ref);
      assert.deepEqual(requireGithubCommentPreview(await attached.status()), preview);
      await resolveAdoptedComment(setup, second, execution, preview, 'https', 'approved');
      await waitFor(() => confirmationReads(setup.api).length === 1);
      const done = await attached.wait({until: 'terminal'});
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
      assert.equal(subjectChecks(setup.api).length, 2);
      await second.close();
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
  const setup = await installation(t, {adopt: true});
  const host = await setup.openHost();
  const {execution, state} = await submitted(setup, host, 'comment-reject',
    [{node_id: 'I_7', comment: 'must not appear'}]);
  assert.equal(state.status, 'waiting_checkpoint');
  assert.equal(commentSends(setup.api).length, 0);
  const preview = requireGithubCommentPreview(state);
  const answer = await resolveAdoptedComment(setup, host, execution, preview, 'https', 'rejected');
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

test('the Host retries the same Journal close after Effect recovery without resending',
  async t => {
    const setup = await installation(t);
    const first = await setup.openHost();
    const {execution} = await submitted(setup, first, 'comment-close-retry',
      [{node_id: 'I_7', comment: 'hello from actql'}]);
    await approvedAndStopped(setup, first, execution);
    const fault = failFirstCombinedJournalClose(realpathSync(setup.hostRoot), t.mock);
    const {host, attached, state} = await resumed(setup, execution);
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    await waitFor(async () => (await attached.status()).control?.physical_stop === 'confirmed');
    fault.arm();
    const unrelated = new DatabaseSync(join(setup.hostRoot, '..', 'unrelated-test.sqlite3'));
    unrelated.prepare('SELECT 1').get();
    unrelated.close();
    assert.equal(unrelated.isOpen, false);
    let cleanup: {retry(): Promise<unknown>} | undefined;
    await assert.rejects(host.close(), error => {
      const shutdown = error as {code?: string; cleanupHandle: {retry(): Promise<unknown>}};
      assert.equal(shutdown.code, 'InstalledHostCleanupPending');
      cleanup = shutdown.cleanupHandle;
      return true;
    });
    fault.assertPending();
    await cleanup!.retry();
    fault.assertClosed();
    assert.equal(commentSends(setup.api).length, 1);
  });

async function assertNativeEffectFailure(setup: Installation, state: Awaited<ReturnType<Execution['status']>>) {
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli);
  const artifactDirectory = fileURLToPath(new URL('./_build/local-runtime', import.meta.resolve('@actql/local-node')));
  const wire = execFileSync(cli, ['--mode', 'local', '--config-root', join(setup.hostRoot, 'source'),
    '--config-file', 'config.json', 'status', state.run_id, '--json'], {
    cwd: setup.hostRoot, encoding: 'utf8', timeout: 15_000,
    env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(artifactDirectory)},
  });
  const retained = JSON.parse(wire);
  assert.equal(retained.run_id, state.run_id);
  assert.equal(retained.status, 'failed');
  assert.equal(retained.control?.physical_stop, 'confirmed');
  assert.deepEqual(retained.terminal_error, state.terminal_error);
}

for (const adoptedTransport of ['local', 'https'] as const) {
  test(`an ineligible Issue target retains its failed Run over ${adoptedTransport}`, async t => {
    const setup = await installation(t, {adopt: true, adoptedTransport});
    const host = await (adoptedTransport === 'local' ? setup.openLocal() : setup.openHost());
    const client = await host.as('owner-token');
    const failed = [];
    for (const subject of ['PR_8', 'I_B1', 'I_GONE']) {
      const submissionRef = client.newSubmission({nonce: `comment-${subject}`});
      const run = await client.startSource(setup.program([{node_id: subject, comment: 'hello'}]),
        {format: 'json', submissionRef});
      const accepted = await client.lookupSubmission(submissionRef);
      assert.equal(accepted.kind, 'ready');
      assert.deepEqual(accepted.admission.ref, run.ref);
      const state = await run.status();
      assert.equal(state.status, 'failed', `${subject}: ${state.status}`);
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.checkpoint, undefined);
      assert.equal(state.result_available, false);
      assert.deepEqual(state.terminal_error, {code: 'ACTQL_E_EFFECT_TARGET_REFUSED', message: 'The Effect target was refused'}, subject);
      failed.push(state);
      assert.equal(commentSends(setup.api).length, 0, subject);
      assert.equal(setup.state.comments.length, 0, subject);
    }
    const requests = setup.api.seen().length;
    await host.close();
    for (const state of failed) await assertNativeEffectFailure(setup, state);
    assert.equal(setup.api.seen().length, requests);
  });
}

test('an absent original comment confirmation stays unresolved without another mutation after restart',
  async t => {
    const setup = await installation(t, {adopt: true});
    setup.state.commentConfirmationAnswer = () => ({data: {node: null}}) as unknown as
      ReturnType<NonNullable<CommentExchange['state']['commentConfirmationAnswer']>>;
    const first = await setup.openHost();
    const {execution, state: waiting} = await submitted(setup, first, 'comment-unconfirmed',
      [{node_id: 'I_7', comment: 'hello'}]);
    const preview = requireGithubCommentPreview(waiting);
    await first.close();
    const second = await setup.openHost();
    const original = await (await second.as('owner-token')).attach(execution.ref);
    assert.deepEqual(requireGithubCommentPreview(await original.status()), preview);
    await resolveAdoptedComment(setup, second, execution, preview, 'https', 'approved');
    await waitFor(() => confirmationReads(setup.api).length === 1);
    const state = await waitFor(async () => {
      const current = await original.status();
      return terminal.includes(current.status) ? current : undefined;
    });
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

for (const adoptedTransport of ['local', 'https'] as const) {
  test(`an account allow without approval sends nothing: the Mapping requires approval over ${adoptedTransport}`,
    async t => {
      const setup = await installation(t, {commit: 'allow', adopt: true, adoptedTransport});
      const open = adoptedTransport === 'local' ? setup.openLocal : setup.openHost;
      const host = await open();
      const {execution, state} = await submitted(setup, host, 'comment-allow',
        [{node_id: 'I_7', comment: 'hello'}]);
      assert.equal(state.status, 'failed', JSON.stringify(state));
      assert.equal(state.checkpoint, undefined);
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.deepEqual(state.terminal_error, {code: 'ACTQL_E_EFFECT_APPROVAL_REQUIRED', message: 'The Effect Mapping requires approval'});
      const requests = setup.api.seen().length;
      await host.close();
      await assertNativeEffectFailure(setup, state);

      const reopened = await open();
      const original = await (await reopened.as('owner-token')).attach(execution.ref);
      assert.deepEqual(original.ref, execution.ref);
      const cold = await original.status();
      assert.equal(cold.status, 'failed');
      assert.deepEqual(cold.terminal_error, state.terminal_error);
      assert.equal(setup.api.seen().length, requests);
      assert.equal(commentSends(setup.api).length, 0);
      assert.equal(setup.state.comments.length, 0);
      await reopened.close();
    });
}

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

test('a different comment body for the same submission leaves its only dispatch unchanged', async t => {
  const setup = await installation(t, {adopt: true});
  const first = await setup.openHost();
  const client = await first.as('owner-token');
  const submissionRef = client.newSubmission({nonce: 'comment-original-body'});
  const options = {format: 'json' as const, submissionRef};
  const body = 'caf\u00e9';
  const original = setup.program([{node_id: 'I_7', comment: body}]);
  const changed = setup.program([{node_id: 'I_7', comment: 'cafe\u0301'}]);
  const execution = await client.startSource(original, options);
  const held = await waitFor(async () => {
    const state = await execution.status();
    return state.status === 'waiting_checkpoint' ? state : undefined;
  });
  await assert.rejects(client.startSource(changed, options), {code: 'SubmissionConflict'});
  assert.equal(commentSends(setup.api).length, 0);
  const preview = requireGithubCommentPreview(held);
  await first.close();
  const host = await setup.openHost();
  const attached = await (await host.as('owner-token')).attach(execution.ref);
  await resolveAdoptedComment(setup, host, execution, preview, 'https', 'approved');
  await waitFor(() => confirmationReads(setup.api).length === 1);
  const done = await attached.wait({until: 'terminal'});
  assert.equal(done.status, 'succeeded', JSON.stringify(done));
  await host.close();

  function originalDispatches() {
    const db = new DatabaseSync(join(setup.hostRoot, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      return db.prepare(`SELECT body FROM actql_records WHERE namespace = 'client_effect_ledger_entries'
        AND json_extract(CAST(body AS TEXT), '$.state') = 'dispatching' ORDER BY record_key`)
        .all().map(({body}) => Buffer.from(body as Uint8Array));
    } finally { db.close(); }
  }
  const dispatches = originalDispatches();
  assert.equal(dispatches.length, 1);
  const reopened = await setup.openHost();
  const retry = await reopened.as('owner-token');
  const providerRequests = setup.api.seen().length;
  await assert.rejects(retry.startSource(changed, options), {code: 'SubmissionConflict'});
  const retained = await retry.startSource(original, options);
  assert.deepEqual(retained.ref, execution.ref);
  assert.equal((await retained.status()).status, 'succeeded');
  assert.deepEqual(await retained.result('answer').all(), [{node_id: 'I_7', comment: body}]);
  assert.equal(setup.api.seen().length, providerRequests);
  assert.deepEqual(commentSends(setup.api).map(({variables}) =>
    [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', body]]);
  assert.deepEqual(originalDispatches(), dispatches);
});

test('a normalization-distinct GitHub comment is refused at physical claim admission', async t => {
  const setup = await installation(t, {existingCombined: true});
  const first = await setup.openHost();
  const body = 'caf\u00e9';
  const {execution, state} = await submitted(setup, first, 'comment-physical-body',
    [{node_id: 'I_7', comment: body}]);
  assert.equal(state.status, 'waiting_checkpoint');
  await approvedAndStopped(setup, first, execution, requireGithubCommentPreview(state));

  const credentialUses = () => {
    const journal = new DatabaseSync(join(setup.hostRoot, '..', 'credential-journal',
      'credential-journal.sqlite3'), {readOnly: true});
    try {return journal.prepare('SELECT use_cid FROM credential_uses ORDER BY use_cid').all();}
    finally {journal.close();}
  };
  let refused = 0;
  let rejectedReplay = 0;
  let changedRequestCid: string;
  claimProbes[admissionProbeKey] = (admit, input) => {
    const {claim, entry} = input;
    const request = entry.request as {origin: string; subjectId: string; logicalBody: string; requestTag: string};
    assert.equal(request.logicalBody, body);
    assert.equal(entry.requestCid, claim.canonicalRequestCid);
    const changed = JSON.parse(github.githubFinalizeCommentRequestJson(
      request.origin, request.subjectId, body.normalize('NFD'), request.requestTag));
    assert.equal(typeof changed.requestCid, 'string');
    changedRequestCid = changed.requestCid;
    assert.notEqual(changed.requestCid, entry.requestCid);
    assert.equal(logicalCommentBody(JSON.parse(changed.body).variables.body), body.normalize('NFD'));
    const uses = credentialUses();
    const sends = commentSends(setup.api).length;
    const wrongRequest = {...request, logicalBody: body.normalize('NFD'), ...changed};
    assert.throws(() => admit({...input, entry: {...entry, request: wrongRequest, requestCid: changed.requestCid}}),
      {code: 'InvalidInstalledRowWrite'});
    assert.throws(() => admit({...input, entry: {...entry, requestCid: changed.requestCid}}),
      {code: 'ForeignInstalledRowEffectRequest'});
    assert.deepEqual(credentialUses(), uses);
    assert.equal(commentSends(setup.api).length, sends);
    refused++;
    return admit(input);
  };
  claimProbes[dispatchProbeKey] = async (moon, dispatch, work) => {
    const sent = await dispatch(work);
    assert.equal(sent.claimed, true);
    assert.ok(changedRequestCid);
    const journal = new DatabaseSync(join(setup.hostRoot, 'state', 'client.sqlite3'), {readOnly: true});
    const dispatchEntries = () => journal.prepare(
      "SELECT body FROM actql_records WHERE namespace = 'client_effect_ledger_entries' ORDER BY record_key")
      .all().map(({body}) => Buffer.from(body as Uint8Array));
    try {
      const original = dispatchEntries();
      const [record] = original.map(bytes => JSON.parse(bytes.toString('utf8')))
        .filter(entry => entry.state === 'dispatching');
      assert.equal(record?.canonical_request_cid, work.requestCid);
      const {scope, locator, key} = work.claim;
      const effect = runtimeCore(moon).effectApplicationControl;
      const basis = effect.ledgerBasis(scope, locator, key, record.unit_definition_cid,
        record.original_membership_cid, record.intent_fingerprint_cid, changedRequestCid,
        record.recovery_contract_cid, record.capability, record.reservation_evidence_cid,
        record.retention_contract_cid);
      const uses = credentialUses();
      const sends = commentSends(setup.api).length;
      let retried = false;
      const noSend = () => {
        retried = true;
        return assert.fail('A replay cannot obtain another physical send');
      };
      await assert.rejects(dispatch({...work, claim: {...work.claim, basis,
        canonicalRequestCid: changedRequestCid}, requestCid: changedRequestCid, send: noSend}),
      {code: 'MoonBitHostFailure'});
      assert.equal((await dispatch({...work, send: noSend})).claimed, false);
      assert.equal(retried, false);
      assert.deepEqual(dispatchEntries(), original);
      assert.deepEqual(credentialUses(), uses);
      assert.equal(commentSends(setup.api).length, sends);
      rejectedReplay++;
    } finally {
      journal.close();
    }
    return sent;
  };
  try {
    const {state: completed} = await resumed(setup, execution);
    assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
    assert.equal(refused, 1);
    assert.equal(rejectedReplay, 1);
    assert.deepEqual(commentSends(setup.api).map(({variables}) =>
      [variables.subjectId, logicalCommentBody(variables.body)]), [['I_7', body]]);
  } finally {
    delete claimProbes[admissionProbeKey];
    delete claimProbes[dispatchProbeKey];
  }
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
      const setup = await installation(t, {adopt: true});
      const first = await setup.openHost();
      const {execution, state} = await submitted(setup, first,
        `comment-rows-${bodies.join('-')}`, rows);
      assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(state));
      assert.equal(commentSends(setup.api).length, 0);
      const preview = requireGithubCommentPreview(state);
      await first.close();
      const second = await setup.openHost();
      const reopened = await (await second.as('owner-token')).attach(execution.ref);
      assert.deepEqual(requireGithubCommentPreview(await reopened.status()), preview);
      const release = Promise.withResolvers<void>();
      const confirmation = graphqlRoute(() => ({...setup.state, commentConfirmationAnswer: undefined}));
      setup.state.commentConfirmationAnswer = async (query, variables) => {
        await release.promise;
        return confirmation.handle({body: JSON.stringify({query, variables})});
      };
      try {
        await resolveAdoptedComment(setup, second, execution, preview, 'https', 'approved');
        await waitFor(() => confirmationReads(setup.api).length === 1);
        const active = await reopened.status();
        assert.equal(active.run_id, state.run_id);
        assert.equal(active.status, 'resuming', JSON.stringify(active));
        assert.equal(active.control?.physical_stop, 'unknown');
        assert.equal(active.result_available, false);
        assert.equal(commentSends(setup.api).length, 1);
      } finally { release.resolve(); }
      const done = await reopened.wait({until: 'terminal'});
      assert.equal(done.status, 'succeeded', JSON.stringify(done));
      const sent = () => commentSends(setup.api).map(request =>
        logicalCommentBody(request.variables.body)).sort();
      assert.deepEqual(sent(), bodies);
      assert.deepEqual(setup.state.comments.map(comment =>
        [comment.subjectId, logicalCommentBody(comment.body)]).sort(),
      bodies.map(body => ['I_7', body]));
      assert.equal(new Set(commentSends(setup.api).map(request =>
        /sha256:[0-9a-f]{64}/u.exec(request.variables.body)?.[0])).size, bodies.length);
      await second.close();
      const requests = setup.api.seen().length;
      const saved = await setup.coldSaved(execution.ref, true);
      assert.equal(saved.status, 'succeeded');
      assert.equal(saved.runId, done.run_id);
      const rowBodies = (value: unknown) => {
        assert.ok(Array.isArray(value));
        return value.map((row: GithubCommentRow) => [row.node_id, row.comment]).sort();
      };
      assert.deepEqual(rowBodies(saved.rows), rowBodies(rows));
      assert.equal(setup.api.seen().length, requests);
      assert.deepEqual(sent(), bodies);
    });
}
